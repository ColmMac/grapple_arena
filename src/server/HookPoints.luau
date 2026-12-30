--!strict
--[[
	The floating hook points over the gaps and the middle: a small rock with a glowing crystal under it, made from
	ArenaLayout.hooks. A `bare` one hangs in an arch and has no rock. Only the grapple hook notices them. Fighters, blades and the camera go through.
	The ball `Hit` is what the hook finds; it carries the attribute HookPoint.
]]
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ArenaMotion = require(ReplicatedStorage.Shared.Util.ArenaMotion)
local Layout = require(ReplicatedStorage.Shared.ArenaLayout) :: any

local HookPoints = {}

local GROUP = "Hooks"
local BALL = 5 -- studs across: easier to hit than the crystal looks
local CRYSTAL = Color3.fromRGB(255, 196, 84) -- the gold of the frame round the crosshair
local ROCK, ROCK_SIZE = Color3.fromRGB(159, 112, 68), Vector3.new(6.63, 9.44, 6.57)

local function part(name: string, size: Vector3, frame: CFrame, color: Color3, parent: Instance): Part
	local made = Instance.new("Part")
	made.Name = name
	made.Anchored = true
	made.CanCollide, made.CanTouch, made.CanQuery = false, false, false
	made.Size, made.CFrame, made.Color = size, frame, color
	made.Material = Enum.Material.SmoothPlastic
	made.TopSurface, made.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	made.Parent = parent
	return made
end

local function build(name: string, at: Vector3, bare: boolean, parent: Instance)
	local model = Instance.new("Model")
	model.Name = name
	local hit = part("Hit", Vector3.one * BALL, CFrame.new(at), CRYSTAL, model)
	hit.Shape = Enum.PartType.Ball
	hit.Transparency = 1
	hit.CastShadow = false
	hit.CanCollide, hit.CanQuery = true, true
	hit.CollisionGroup = GROUP
	hit:SetAttribute("HookPoint", true)
	model.PrimaryPart = hit

	local crystal = part("Crystal", Vector3.one * 2.3, CFrame.new(at) * CFrame.Angles(math.rad(45), 0, math.rad(35.26)), CRYSTAL, model)
	crystal.Material = Enum.Material.Neon
	crystal.CastShadow = false

	if bare then
		model.Parent = parent
		return
	end
	-- MeshStore puts the modelled rock here; without it only the crystal is seen
	local turn = CFrame.Angles(0, math.atan2(at.Z, at.X), 0)
	local rock = part("Rock", ROCK_SIZE, CFrame.new(at + Vector3.new(0, 1.2 + ROCK_SIZE.Y / 2, 0)) * turn, ROCK, model)
	rock.Transparency = 1
	rock:SetAttribute("Mesh", "Arena/Islet2")
	rock:SetAttribute("MeshOnly", true)
	rock:SetAttribute("MeshColor", ROCK)
	model.Parent = parent
end

-- Puts them into workspace.Arena. Before MeshStore starts, and after FighterService has made its collision group.
function HookPoints.add(arena: Instance)
	PhysicsService:RegisterCollisionGroup(GROUP)
	PhysicsService:CollisionGroupSetCollidable(GROUP, "Fighters", false)
	local folder = Instance.new("Folder")
	folder.Name = "Hooks"
	for _, place in Layout.hooks do
		build(place.name, ArenaMotion.vector(place.position), place.bare == true, folder)
	end
	folder.Parent = arena
end

return HookPoints
