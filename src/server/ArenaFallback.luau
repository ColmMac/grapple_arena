--!strict
--[[
	A plain arena made of Parts, straight from ArenaLayout.json, with the structure docs/ARCHITECTURE.md describes.
	It fills in whatever `workspace.Arena` lacks, down to a single missing pad, so the game can always be played.
	Everything it makes sits exactly where the real models go.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ArenaMotion = require(ReplicatedStorage.Shared.Util.ArenaMotion)
local Layout = require(ReplicatedStorage.Shared.ArenaLayout)

local ArenaFallback = {}

local STONE, LIGHT, WOOD = Color3.fromRGB(126, 116, 138), Color3.fromRGB(172, 158, 178), Color3.fromRGB(150, 104, 70)
local PAD, VENT = Color3.fromRGB(90, 220, 255), Color3.fromRGB(255, 130, 60)
local SIDE = 2 * math.tan(math.rad(22.5)) -- side of an octagon, as a share of its apothem

local function part(name: string, size: Vector3, frame: CFrame, color: Color3, parent: Instance): Part
	local made = Instance.new("Part")
	made.Name = name
	made.Size = size
	made.CFrame = frame
	made.Color = color
	made.Material = Enum.Material.SmoothPlastic
	made.TopSurface = Enum.SurfaceType.Smooth
	made.BottomSurface = Enum.SurfaceType.Smooth
	made.Anchored = true
	made.Parent = parent
	return made
end

-- A frame `out` studs from a centre in direction `degrees` (x = cos, z = sin), its X axis pointing outwards
local function radial(centre: Vector3, degrees: number, out: number): CFrame
	return CFrame.new(centre) * CFrame.Angles(0, -math.rad(degrees), 0) * CFrame.new(out, 0, 0)
end

-- Four crossed slabs make an exact octagon
local function octagon(centre: Vector3, apothem: number, thickness: number, color: Color3, parent: Instance)
	for i = 0, 3 do
		local size = Vector3.new(apothem * 2, thickness, apothem * SIDE)
		part(if i == 0 then "Hit" else "Slab", size, radial(centre - Vector3.new(0, thickness / 2, 0), i * 45, 0), color, parent)
	end
end

local function disc(centre: Vector3, radius: number, color: Color3, parent: Instance)
	local made =
		part("Hit", Vector3.new(0.3, radius * 2, radius * 2), CFrame.new(centre) * CFrame.Angles(0, 0, math.rad(90)), color, parent)
	made.Shape = Enum.PartType.Cylinder
	made.Material = Enum.Material.Neon
	made.CanCollide, made.CanQuery = false, false -- people stand on the ground below it
end

local builders: { [string]: (place: any, parent: Instance) -> () } = {
	High = function(place, parent)
		octagon(ArenaMotion.vector(place.position), place.apothem, place.thickness, LIGHT, parent)
	end,
	Pads = function(place, parent)
		disc(ArenaMotion.vector(place.position), place.radius, PAD, parent)
		parent:SetAttribute("Target", place.target)
	end,
	Vents = function(place, parent)
		disc(ArenaMotion.vector(place.position), place.radius, VENT, parent)
	end,
	Movers = function(place, parent)
		local size = ArenaMotion.vector(place.size)
		part("Hit", size, CFrame.new(ArenaMotion.vector(place.from) - Vector3.new(0, size.Y / 2, 0)), WOOD, parent)
	end,
}

local function ground(parent: Instance)
	local centre = Layout.centre
	local middle = ArenaMotion.vector(centre.position)
	-- a ring round the core: one slab per side, from the edge of the core outwards
	local depth = centre.apothem - centre.core
	for i = 0, 7 do
		local frame = radial(middle - Vector3.new(0, centre.thickness / 2, 0), i * 45, centre.core + depth / 2)
		part("Crown", Vector3.new(depth, centre.thickness, centre.apothem * SIDE), frame, STONE, parent)
	end
	for _, place in Layout.outer do
		octagon(ArenaMotion.vector(place.position), place.apothem, place.thickness, STONE, parent)
	end
	for _, place in Layout.perches do
		octagon(ArenaMotion.vector(place.position), place.apothem, place.thickness, STONE, parent)
	end
	for _, place in Layout.arches do
		local frame = radial(Vector3.new(0, Layout.top, 0), place.angle, place.distance)
		for _, side in { -1, 1 } do
			local leg = Vector3.new(place.leg, place.under, place.leg)
			part("ArchLeg", leg, frame * CFrame.new(0, place.under / 2, side * place.half), LIGHT, parent)
		end
		local lintel = Vector3.new(place.leg, place.lintel, place.half * 2 + place.leg)
		part("ArchLintel", lintel, frame * CFrame.new(0, place.under + place.lintel / 2, 0), LIGHT, parent)
	end
	for _, place in Layout.pillars do
		local at = ArenaMotion.vector(place.position) + Vector3.new(0, place.height / 2, 0)
		local pillar = part(
			"Pillar",
			Vector3.new(place.height, place.radius * 2, place.radius * 2),
			CFrame.new(at) * CFrame.Angles(0, 0, math.rad(90)),
			LIGHT,
			parent
		)
		pillar.Shape = Enum.PartType.Cylinder
	end
end

-- Makes sure `parent` has a Model called `name` with a PrimaryPart. Returns the empty model if it had to be made.
local function needsModel(parent: Instance, name: string): Model?
	local found = parent:FindFirstChild(name)
	if found and found:IsA("Model") then
		local hit = found.PrimaryPart or found:FindFirstChild("Hit", true)
		if hit and hit:IsA("BasePart") then
			found.PrimaryPart = hit
			return nil
		end
	end
	if found then
		found:Destroy()
	end
	local model = Instance.new("Model")
	model.Name = name
	return model
end

local function finish(model: Model, parent: Instance)
	model.PrimaryPart = model:FindFirstChild("Hit") :: BasePart
	model.Parent = parent
end

-- Returns workspace.Arena, complete
function ArenaFallback.ensure(): Instance
	local arena: Instance = workspace:FindFirstChild("Arena") or Instance.new("Folder")
	arena.Name = "Arena"
	arena.Parent = workspace
	local built: { [string]: number } = {}
	local function folder(name: string): Instance
		local found = arena:FindFirstChild(name)
		if not found then
			found = Instance.new("Folder")
			found.Name = name
			found.Parent = arena
		end
		return found :: Instance
	end
	local function count(what: string)
		built[what] = (built[what] or 0) + 1
	end

	folder("Static")
	if not folder("Collision"):FindFirstChildWhichIsA("BasePart", true) then
		ground(folder("Collision"))
		count("Collision")
	end
	for group, places in
		{ High = Layout.elevated, Pads = Layout.pads, Vents = Layout.vents, Movers = Layout.movers } :: { [string]: { any } }
	do
		for _, place in places do
			local model = needsModel(folder(group), place.name)
			if model then
				builders[group](place, model)
				finish(model, folder(group))
				count(group)
			end
		end
	end
	local centre = Layout.centre
	for i = 1, 8 do
		local model = needsModel(folder("Core"), `Core{i}`)
		if model then
			local frame =
				radial(ArenaMotion.vector(centre.position) - Vector3.new(0, centre.thickness / 2, 0), (i - 1) * 45, centre.core / 2)
			part("Hit", Vector3.new(centre.core, centre.thickness, centre.core * SIDE), frame, LIGHT, model)
			finish(model, folder("Core"))
			count("Core")
		end
	end
	for _, bridge in Layout.bridges do
		local parent = folder("Bridges"):FindFirstChild(bridge.name)
		if not parent then
			parent = Instance.new("Folder")
			parent.Name = bridge.name
			parent.Parent = folder("Bridges")
		end
		local step = (bridge.to - bridge.from) / bridge.planks
		for i = 1, bridge.planks do
			local model = needsModel(parent :: Instance, `Plank{i}`)
			if model then
				local centreLine = Vector3.new(0, bridge.top - bridge.thickness / 2, 0)
				local frame = radial(centreLine, bridge.angle, bridge.from + (i - 0.5) * step)
				part("Hit", Vector3.new(step - 0.12, bridge.thickness, bridge.width), frame, WOOD, model)
				finish(model, parent :: Instance)
				count("Bridges")
			end
		end
	end
	for _, place in Layout.spawns do
		if not folder("Spawns"):FindFirstChild(place.name) then
			local at = ArenaMotion.vector(place.position)
			local spot = part(place.name, Vector3.new(4, 0.2, 4), CFrame.lookAt(at, Vector3.new(0, at.Y, 0)), LIGHT, folder("Spawns"))
			spot.Transparency = 1
			spot.CanCollide, spot.CanTouch, spot.CanQuery = false, false, false
			count("Spawns")
		end
	end

	if next(built) then
		local names = {}
		for name, number in built do
			table.insert(names, `{name} ({number})`)
		end
		table.sort(names)
		warn(`[Arena] no model for these, using plain parts: {table.concat(names, ", ")}`)
	end
	return arena
end

return ArenaFallback
