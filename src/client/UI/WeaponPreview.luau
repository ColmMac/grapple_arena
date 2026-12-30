--!strict
--[[
	A weapon turning slowly in a frame, to be dragged round by mouse, finger or stick. The camera moves instead of the weapon:
	one property a frame, however many parts the model has. Without a model (none made yet) a drawn icon stands in.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local WeaponConfig = require(Shared.WeaponConfig)
local WeaponModels = require(Shared.WeaponModels)
local Icons = require(script.Parent.Icons)
local Kit = require(script.Parent.Kit)
local Layout = require(script.Parent.Layout)
local Theme = require(script.Parent.Theme)

local FIELD_OF_VIEW = 24 -- narrow, so that long weapons are not distorted
local TURN = math.rad(32) -- a second

local WeaponPreview = {}

export type Preview = {
	root: Frame,
	set: (weapon: string, skin: string?) -> (),
	focus: (on: boolean) -> (), -- does the right stick of a gamepad turn this one?
}
type Live = {
	yaw: number,
	pitch: number,
	speed: number,
	rest: number, -- when it starts turning by itself again
	viewport: ViewportFrame,
	camera: Camera,
	centre: Vector3,
	model: Model?,
	lean: number, -- weapons are shown slanted: it fills the frame better
	length: number, -- of the weapon, and how far it reaches sideways
	across: number,
	focused: boolean,
}

local live: { [Live]: boolean } = {}
local loop: RBXScriptConnection? = nil
local sticks: RBXScriptConnection? = nil
local stick = 0 -- the right stick, left to right

local function aim(entry: Live)
	local size = entry.viewport.AbsoluteSize
	local aspect = if size.Y > 1 then size.X / size.Y else 1
	-- the wider the frame, the flatter the weapon lies in it
	entry.lean = -math.clamp(math.atan(aspect) - 0.12, math.rad(24), math.rad(66))
	local s, c = math.sin(-entry.lean), math.cos(entry.lean)
	local height, width = entry.length * c + entry.across * s, entry.length * s + entry.across * c
	local distance = Layout.cameraDistance(height * 1.06, width * 1.06, FIELD_OF_VIEW, aspect) + entry.across / 2
	local turn = CFrame.new(entry.centre) * CFrame.Angles(0, entry.yaw, 0) * CFrame.Angles(entry.pitch, 0, 0)
	entry.camera.CFrame = turn * CFrame.new(0, 0, distance) * CFrame.Angles(0, 0, entry.lean)
	-- the light turns with the camera, from the upper left, or the back of the weapon would be black
	entry.viewport.LightDirection = turn:VectorToWorldSpace(Vector3.new(0.6, -0.7, -0.8))
end

local function step(dt: number)
	local now = os.clock()
	for entry in live do
		if entry.model and entry.viewport.Visible then
			if entry.focused and math.abs(stick) > 0.2 then
				entry.rest = now + 1.6
				entry.speed = stick * 3.5
			end
			if now > entry.rest then
				entry.speed += (TURN - entry.speed) * math.min(1, dt * 3)
				entry.pitch *= 1 - math.min(1, dt * 2)
			elseif math.abs(stick) <= 0.2 then
				entry.speed *= 1 - math.min(1, dt * 4)
			end
			entry.yaw += entry.speed * dt
			aim(entry)
		end
	end
end

local function start(entry: Live)
	live[entry] = true
	if not loop then
		loop = RunService.RenderStepped:Connect(step)
		sticks = UserInputService.InputChanged:Connect(function(input: InputObject)
			if input.KeyCode == Enum.KeyCode.Thumbstick2 then
				stick = input.Position.X
			end
		end)
	end
end
local function stop(entry: Live)
	live[entry] = nil
	if next(live) == nil and loop then
		loop:Disconnect()
		loop = nil
		if sticks then
			sticks:Disconnect()
			sticks = nil
		end
		stick = 0
	end
end

-- The second dagger is built on the same spot as the first: spread them and let them lean apart
local function arrange(model: Model)
	local offhand = model:FindFirstChild("Offhand")
	if offhand and offhand:IsA("Model") and model.PrimaryPart then
		model:PivotTo(CFrame.new(0.75, 0, 0) * CFrame.Angles(0, 0, math.rad(-20)))
		offhand:PivotTo(CFrame.new(-0.75, 0, 0) * CFrame.Angles(0, 0, math.rad(20)))
	end
end

function WeaponPreview.new(parent: Instance?, props: { [string]: any }?, options: { drag: boolean?, icon: number? }?): Preview
	local want = options or {} :: any
	local root = Kit.frame(parent, { Name = "Preview", Size = UDim2.fromScale(1, 1) })
	Kit.set(root, props)
	-- a tall diamond behind the weapon in its colour
	local back = Kit.frame(root, {
		Name = "Back",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.5, 0.5),
		Rotation = 45,
		BackgroundColor3 = Theme.Color.White,
		BackgroundTransparency = 0.82,
	})
	Kit.new("UIAspectRatioConstraint", { AspectRatio = 1 }, back)
	Kit.round(back, 4)
	Kit.fade(back, 0, 1, -135)
	local backEdge = Kit.stroke(back, Theme.Color.White, 2, 0.45)
	Kit.fade(backEdge, 0, 1, -135)

	local viewport = Kit.new("ViewportFrame", {
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Ambient = Color3.fromRGB(150, 138, 176),
		LightColor = Color3.fromRGB(255, 236, 206),
		ZIndex = 2,
	}, root) :: ViewportFrame
	local camera = Instance.new("Camera")
	camera.FieldOfView = FIELD_OF_VIEW
	camera.Parent = viewport
	viewport.CurrentCamera = camera

	local entry: Live = {
		yaw = math.rad(-35),
		pitch = 0,
		speed = TURN,
		rest = 0,
		viewport = viewport,
		camera = camera,
		centre = Vector3.zero,
		model = nil,
		lean = 0,
		length = 6,
		across = 2,
		focused = want.drag == true,
	}
	local drawn: Frame? = nil

	local function set(weapon: string, skin: string?)
		if entry.model then
			entry.model:Destroy()
			entry.model = nil
		end
		if drawn then
			drawn:Destroy()
			drawn = nil
		end
		local def = (WeaponConfig.Weapons :: any)[weapon]
		local color = if def then def.color else Theme.Color.Gold
		back.BackgroundColor3 = color
		backEdge.Color = color
		local ok, model = pcall(WeaponModels.create, weapon :: any, skin)
		if ok and typeof(model) == "Instance" and model:IsA("Model") then
			arrange(model)
			local middle, size = model:GetBoundingBox()
			entry.model = model
			entry.centre = middle.Position
			entry.length, entry.across = size.Y, math.max(size.X, size.Z)
			model.Parent = viewport
			aim(entry)
		else
			local place = { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), ZIndex = 2 }
			drawn = Icons.make(root, weapon, want.icon or 110, color, place)
		end
	end

	if want.drag then
		viewport.Active = true
		Kit.drag(viewport, {
			moved = function(_, delta)
				entry.rest = os.clock() + 1.6
				entry.speed = 0
				entry.yaw -= delta.X * 0.012
				entry.pitch = math.clamp(entry.pitch - delta.Y * 0.008, -1.1, 1.1)
			end,
		})
	end
	start(entry)
	root.Destroying:Connect(function()
		stop(entry)
	end)
	return {
		root = root,
		set = set,
		focus = function(on: boolean)
			entry.focused = on
		end,
	}
end

return WeaponPreview
