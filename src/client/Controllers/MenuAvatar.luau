--!strict
--[[
	The player's own avatar behind the home screen, on the edge of a roof in the city, with their weapon and its skin in hand.
	Only this device has it. It moves with the same poses as a fighter in the match (Animation), so it needs no animation of its own.

	Shown while the state key Stage is "Avatar"; CameraController stands in front of it then. OwnAvatar fetches the model.
	Avatar and weapon keep the size they have in a match: whoever is taller stands further back.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local WeaponModels = require(Shared.WeaponModels)
local Poses = require(script.Parent.Animation.Poses)
local Rig = require(script.Parent.Animation.Rig)
local Skeleton = require(script.Parent.Animation.Skeleton)
local SceneController = require(script.Parent.SceneController)
local OwnAvatar = require(script.Parent.Parent.OwnAvatar)
local State = require(script.Parent.Parent.State)

local MenuAvatar = {}

local AWAY = 9.2 -- studs in front of the camera
local BELOW = 3.03 -- the roof, under the eye of the camera
local TURN = math.rad(12) -- a little aside, so that the weapon is seen
local USUAL = 5.4 -- studs tall; a taller avatar stands further back, or its head would leave the picture
local FURTHEST = 1.6 -- times as far

local holder: Folder
local avatar: Model? = nil
local rig: Rig.Rig? = nil
local readAt = 0
local held = "" -- weapon and skin in its hands
local placedAt: Vector3? = nil
local motion, body = Poses.motion(), Skeleton.body()

local function prepare(model: Model)
	model.Name = "MenuAvatar"
	for _, item in model:GetDescendants() do
		if item:IsA("LuaSourceContainer") then
			item:Destroy()
		elseif item:IsA("BasePart") then
			item.CanCollide, item.CanTouch, item.CanQuery = false, false, false
			item.Anchored = item.Name == "HumanoidRootPart"
		end
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		humanoid.EvaluateStateMachine = false
	end
end

-- From the sizes of the body alone. Hair and armour may still lie anywhere until the model is in the world.
local function heightOf(model: Model): number
	local root, head = model:FindFirstChild("HumanoidRootPart"), model:FindFirstChild("Head")
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if not humanoid or not (root and root:IsA("BasePart")) or not (head and head:IsA("BasePart")) then
		return USUAL
	end
	return humanoid.HipHeight + root.Size.Y + head.Size.Y
end

local function arm()
	local model = avatar
	local profile = State.get("Profile")
	if not profile or not WeaponModels.ready() then
		return -- better an empty hand for a moment than the wrong weapon or its plain stand-in
	end
	local weapon = State.get("Weapon") or "Greatsword"
	local skin = if profile and profile.equipped then profile.equipped["Skin:" .. weapon] else nil
	local wanted = `{weapon}/{skin or ""}`
	if model and held ~= wanted then
		held = wanted
		WeaponModels.arm(model, weapon, skin)
		rig, readAt = nil, 0
	end
end

-- The edge of the roof, and the avatar on it, facing the camera
local function place(stage: SceneController.Stage)
	if placedAt == stage.eye then
		return
	end
	local forward = ((stage.look - stage.eye) * Vector3.new(1, 0, 1)).Unit
	local model = avatar
	local back = if model then math.clamp(heightOf(model) / USUAL, 1, FURTHEST) else 1
	local feet = stage.eye + (forward * AWAY - Vector3.new(0, BELOW, 0)) * back
	local root = if model then model:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
	if model and root then
		local humanoid = model:FindFirstChildOfClass("Humanoid")
		local height = (if humanoid then humanoid.HipHeight else 2) + root.Size.Y / 2
		local at = feet + Vector3.new(0, height, 0)
		model:PivotTo(CFrame.lookAt(at, at - forward) * CFrame.Angles(0, TURN, 0) * root.CFrame:ToObjectSpace(model:GetPivot()))
		placedAt = stage.eye
	end
	local ledge = holder:FindFirstChild("Ledge") :: Model
	ledge:PivotTo(CFrame.lookAt(feet, feet + forward))
end

local function build()
	local ledge = Instance.new("Model")
	ledge.Name = "Ledge"
	local function slab(name: string, size: Vector3, at: Vector3, color: Color3): Part
		local part = Instance.new("Part")
		part.Name, part.Size, part.CFrame, part.Color = name, size, CFrame.new(at), color
		part.Material = Enum.Material.Slate
		part.Anchored, part.CanCollide, part.CanTouch, part.CanQuery = true, false, false, false
		part.TopSurface, part.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
		part.Parent = ledge
		return part
	end
	-- -Z points away from the camera; the top lies at zero
	local top = slab("Top", Vector3.new(70, 0.8, 6), Vector3.new(0, -0.4, -0.5), Color3.fromRGB(74, 80, 90))
	slab("Wall", Vector3.new(70, 12, 5.4), Vector3.new(0, -6.8, -0.5), Color3.fromRGB(48, 53, 62))
	ledge.PrimaryPart = top
	top.PivotOffset = CFrame.new(0, 0.4, 0.5)
	-- a warm lamp from the front, so that a face is seen at night
	local lamp = slab("Lamp", Vector3.new(0.2, 0.2, 0.2), Vector3.new(-4, 6, 6.5), Color3.new(1, 1, 1))
	lamp.Transparency, lamp.CastShadow = 1, false
	local light = Instance.new("PointLight")
	light.Color, light.Range, light.Brightness, light.Shadows = Color3.fromRGB(255, 214, 160), 16, 2.2, false
	light.Parent = lamp
	ledge.Parent = holder
end

local function show()
	local scene = SceneController.current()
	local stage = if scene and State.get("Stage") == "Avatar" then scene.stage else nil
	if stage then
		place(stage)
	end
	holder.Parent = if stage then workspace else nil
end

local function animate(dt: number)
	local model = avatar
	if not model or holder.Parent == nil then
		return
	end
	local now = os.clock()
	if now >= readAt then
		readAt = now + 2 -- parts of an avatar can arrive late
		rig = Rig.read(model)
	end
	local ready = rig
	if ready then
		motion.time += dt
		local weapon = State.get("Weapon") or "Greatsword"
		Poses.stand(weapon, motion, body)
		Skeleton.solve(ready.spec, body, Poses.style(weapon).dual, ready.transforms)
		Rig.apply(ready)
	end
end

function MenuAvatar.init()
	holder = Instance.new("Folder")
	holder.Name = "MenuAvatar"
	build()
end

function MenuAvatar.start()
	State.on("Stage", show)
	SceneController.Changed:Connect(show)
	State.on("Weapon", arm)
	State.on("Profile", arm)
	WeaponModels.whenReady(arm)
	RunService.PreSimulation:Connect(animate)
	show()
	OwnAvatar.on(function(model)
		if avatar then
			avatar:Destroy()
		end
		prepare(model)
		avatar, placedAt, held = model, nil, ""
		arm()
		model.Parent = holder
		show()
	end)
end

return MenuAvatar
