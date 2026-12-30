--!strict
--[[
	The health pads: a round plate with a green disc, a bar of segments round it and a cross floating above, made from
	`healthPads` in the layouts. They are built ready to use. Whoever uses one: ArenaService. How it recharges on screen:
	HealthPadController, which finds the parts by these names. Everything goes through them, also the hook.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ArenaMotion = require(ReplicatedStorage.Shared.Util.ArenaMotion)

local HealthPads = {}

local SEGMENTS = 24
local GREEN = Color3.fromRGB(60, 235, 115)
local PLATE = Color3.fromRGB(44, 48, 54)
local UPRIGHT = CFrame.Angles(0, 0, math.rad(90)) -- a cylinder lies along X
local CROSS = 3.6 -- studs above the ground, at the height of a chest

local function part(name: string, size: Vector3, frame: CFrame, color: Color3, material: Enum.Material, parent: Instance): Part
	local made = Instance.new("Part")
	made.Name = name
	made.Anchored = true
	made.CanCollide, made.CanTouch, made.CanQuery, made.CastShadow = false, false, false, false
	made.TopSurface, made.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	made.Size, made.CFrame, made.Color, made.Material = size, frame, color, material
	made.Parent = parent
	return made
end

-- A flat cylinder whose top is `top` above the ground
local function disc(name: string, at: Vector3, radius: number, top: number, color: Color3, material: Enum.Material, parent: Instance): Part
	local frame = CFrame.new(at + Vector3.new(0, top / 2, 0)) * UPRIGHT
	local made = part(name, Vector3.new(top, radius * 2, radius * 2), frame, color, material, parent)
	made.Shape = Enum.PartType.Cylinder
	return made
end

local function build(name: string, at: Vector3, radius: number, parent: Instance)
	local model = Instance.new("Model")
	model.Name = name
	-- high enough to clear the grass and the puddles, low enough to walk over
	model.PrimaryPart = disc("Hit", at, radius + 0.4, 0.3, PLATE, Enum.Material.Metal, model)
	local glow = disc("Disc", at, radius - 0.9, 0.4, GREEN, Enum.Material.Neon, model)

	local light = Instance.new("PointLight")
	light.Color = GREEN
	light.Range = 13
	light.Brightness = 1.4
	light.Shadows = false
	light.Parent = glow

	local ring = Instance.new("Folder")
	ring.Name = "Ring"
	ring.Parent = model
	local around = radius - 0.15
	local length = 2 * math.pi * around / SEGMENTS * 0.82 -- with a gap between them
	for i = 1, SEGMENTS do
		-- from the north, clockwise seen from above
		local angle = (i - 0.5) / SEGMENTS * 2 * math.pi
		local frame = CFrame.new(at + Vector3.new(0, 0.22, 0)) * CFrame.Angles(0, -angle, 0) * CFrame.new(0, 0, -around)
		part(tostring(i), Vector3.new(length, 0.44, 0.6), frame, GREEN, Enum.Material.Neon, ring)
	end

	local cross = CFrame.new(at + Vector3.new(0, CROSS, 0))
	part("CrossUp", Vector3.new(0.5, 1.7, 0.5), cross, GREEN, Enum.Material.Neon, model)
	part("CrossOver", Vector3.new(1.7, 0.5, 0.48), cross, GREEN, Enum.Material.Neon, model)
	model.Parent = parent
end

-- Puts them into a map; one without any gets an empty folder
function HealthPads.add(arena: Instance, places: { any })
	local folder = Instance.new("Folder")
	folder.Name = "HealthPads"
	for _, place in places do
		build(place.name, ArenaMotion.vector(place.position), place.radius, folder)
	end
	folder.Parent = arena
end

return HealthPads
