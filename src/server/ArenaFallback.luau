--!strict
--[[
	A plain arena made of Parts, straight from ArenaLayout.luau, with the structure docs/ARCHITECTURE.md describes.
	It fills in whatever the model of a map lacks, down to a single missing pad, so the game can always be played.
	Everything it makes sits exactly where the real models go. The islands of capture the flag are done in the same way, in
	ServerStorage.FlagIslands, where ArenaService fetches them for such a match.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local ArenaPlaces = require(ReplicatedStorage.Shared.Util.ArenaPlaces)
local ArenaMotion = require(ReplicatedStorage.Shared.Util.ArenaMotion)

local Layout: any = nil -- of the map in the making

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

-- Four crossed slabs make an exact octagon. name: of ground, which is numbered as in the real model
local function octagon(centre: Vector3, apothem: number, thickness: number, color: Color3, parent: Instance, name: string?)
	for i = 0, 3 do
		local size = Vector3.new(apothem * 2, thickness, apothem * SIDE)
		local called = if name then `{name}{i + 1}` elseif i == 0 then "Hit" else "Slab"
		part(called, size, radial(centre - Vector3.new(0, thickness / 2, 0), i * 45, 0), color, parent)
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

local function crown(parent: Instance)
	local centre = Layout.centre
	local middle = ArenaMotion.vector(centre.position)
	-- a ring round the core: one slab per side, from the edge of the core outwards
	local depth = centre.apothem - centre.core
	for i = 0, 7 do
		local frame = radial(middle - Vector3.new(0, centre.thickness / 2, 0), i * 45, centre.core + depth / 2)
		part("Crown", Vector3.new(depth, centre.thickness, centre.apothem * SIDE), frame, STONE, parent)
	end
end

-- Three-cornered ground is a wedge on its side. The size along x and z has a sign: where the sides go from the right angle.
local function corner(box: { number }): (Vector3, CFrame)
	local along, away = Vector3.new(math.sign(box[4]), 0, 0), Vector3.new(0, 0, -math.sign(box[6]))
	return Vector3.new(box[5], math.abs(box[4]), math.abs(box[6])),
		CFrame.fromMatrix(Vector3.new(box[1], box[2], box[3]), along:Cross(away), along, away)
end

-- A city or a park: every solid thing is in the list as x, y, z, size x, y, z, yaw, shape, and how much it leans if it does
local GREY = { Color3.fromRGB(72, 78, 86), Color3.fromRGB(88, 92, 98), Color3.fromRGB(62, 70, 80) }
local function boxes(list: { { number } }, parent: Instance)
	for i, box in list do
		local size, shape = Vector3.new(box[4], box[5], box[6]), box[8]
		local frame = CFrame.new(box[1], box[2], box[3])
			* CFrame.Angles(0, math.rad(box[7]), 0)
			* CFrame.Angles(0, 0, math.rad(box[9] or 0))
		if shape == 2 then
			frame *= CFrame.Angles(0, 0, math.rad(90))
		elseif shape == 4 then
			size, frame = corner(box)
		end
		local made: BasePart = part("Box", size, frame, GREY[i % #GREY + 1], parent)
		if shape == 1 or shape == 4 then
			local wedge = Instance.new("WedgePart")
			wedge.Name, wedge.Anchored, wedge.Size, wedge.CFrame, wedge.Color = "Box", true, size, frame, made.Color
			wedge.Material = made.Material
			made:Destroy()
			wedge.Parent = parent
		elseif shape >= 2 then -- a cylinder
			(made :: Part).Shape = Enum.PartType.Cylinder
		end
	end
end

local function ground(places: any, parent: Instance)
	if places.boxes then
		boxes(places.boxes, parent)
		return
	end
	for _, list in { places.outer, places.perches } do
		for _, place in list do
			octagon(ArenaMotion.vector(place.position), place.apothem, place.thickness, STONE, parent, place.name)
		end
	end
	for _, place in places.arches do
		local frame = radial(ArenaPlaces.origin(place) + Vector3.new(0, Layout.top, 0), place.angle, place.distance)
		for _, side in { -1, 1 } do
			local leg = Vector3.new(place.leg, place.under, place.leg)
			part("ArchLeg", leg, frame * CFrame.new(0, place.under / 2, side * place.half), LIGHT, parent)
		end
		local lintel = Vector3.new(place.leg, place.lintel, place.half * 2 + place.leg)
		part("ArchLintel", lintel, frame * CFrame.new(0, place.under + place.lintel / 2, 0), LIGHT, parent)
	end
	for _, place in places.pillars or {} do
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

-- Fills in what `arena` lacks of these places (Layout, or its part for capture the flag)
local function complete(arena: Instance, places: any)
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

	for _, name in { "Static", "High", "Core", "Bridges", "Pads", "Vents", "Movers" } do
		folder(name) -- clients wait for these, also where there is nothing in them
	end
	if not folder("Collision"):FindFirstChildWhichIsA("BasePart", true) then
		if places.centre and places.centre.core then
			crown(folder("Collision"))
		end
		ground(places, folder("Collision"))
		count("Collision")
	end
	for group, list in { High = places.elevated, Pads = places.pads, Vents = places.vents, Movers = places.movers } :: { [string]: { any } } do
		for _, place in list do
			local model = needsModel(folder(group), place.name)
			if model then
				builders[group](place, model)
				finish(model, folder(group))
				count(group)
			end
		end
	end
	local centre = places.centre
	for i = 1, if centre and centre.core then 8 else 0 do
		local model = needsModel(folder("Core"), `Core{i}`)
		if model then
			local frame =
				radial(ArenaMotion.vector(centre.position) - Vector3.new(0, centre.thickness / 2, 0), (i - 1) * 45, centre.core / 2)
			part("Hit", Vector3.new(centre.core, centre.thickness, centre.core * SIDE), frame, LIGHT, model)
			finish(model, folder("Core"))
			count("Core")
		end
	end
	for _, bridge in places.bridges do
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
				local centreLine = ArenaPlaces.origin(bridge) + Vector3.new(0, bridge.top - bridge.thickness / 2, 0)
				local frame = radial(centreLine, bridge.angle, bridge.from + (i - 0.5) * step)
				part("Hit", Vector3.new(step - 0.12, bridge.thickness, bridge.width), frame, WOOD, model)
				finish(model, parent :: Instance)
				count("Bridges")
			end
		end
	end
	for _, place in places.spawns do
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
		warn(`[Arena] no model for these in {arena.Name}, using plain parts: {table.concat(names, ", ")}`)
	end
end

local function root(name: string, parent: Instance): Instance
	local found: Instance = parent:FindFirstChild(name) or Instance.new("Folder")
	found.Name = name
	found.Parent = parent
	return found
end

-- Completes the model of a map
function ArenaFallback.ensure(arena: Instance, layout: any)
	Layout = layout
	complete(arena, layout)
end

-- Returns ServerStorage.FlagIslands, complete
function ArenaFallback.islands(layout: any): Instance
	Layout = layout
	local islands = root("FlagIslands", ServerStorage)
	complete(islands, layout.flagIslands)
	return islands
end

return ArenaFallback
