--[[
	workspace.Arena as docs/ARCHITECTURE.md describes it, made of plain boxes from Layouts/Main.json. Used only while
	assets/roblox/Arena.rbxm is not part of the build, so that everything else can be tested without the models.
]]
local fs = require("@lune/fs")
local serde = require("@lune/serde") :: any
local Engine = require("../engine") :: any
local V, CF, E = Engine.Vector3.new, Engine.CFrame, Engine.Enum

return function()
	local layout = serde.decode("json", fs.readFile("src/shared/Layouts/Main.json"))
	local function folder(name, parent)
		local made = Engine.make("Folder", name)
		made.Parent = parent
		return made
	end
	local function box(name, size, cf, parent, visible)
		local part = Engine.make("Part", name)
		part.Size, part.CFrame, part.Anchored = size, cf, true
		part.Transparency = if visible then 0 else 1
		part.Parent = parent
		return part
	end
	local function model(name, parent, hit)
		local made = Engine.make("Model", name)
		hit.Parent = made
		made.PrimaryPart = hit
		made.Parent = parent
		return made
	end
	local function at(list, dy)
		return V(list[1], list[2] + (dy or 0), list[3])
	end
	local arena = folder("Arena", nil)
	local collision, core = folder("Collision", arena), folder("Core", arena)
	local bridges, high, pads = folder("Bridges", arena), folder("High", arena), folder("Pads", arena)
	local movers, vents, spawns = folder("Movers", arena), folder("Vents", arena), folder("Spawns", arena)
	folder("Static", arena)

	local slope = math.tan(math.pi / 8)
	-- a regular octagon is four boxes turned by 45 degrees each
	local function octagon(name, position, apothem, thickness, put)
		for i = 0, 3 do
			local cf = CF.new(at(position, -thickness / 2)) * CF.Angles(0, i * math.pi / 4, 0)
			put(box(`{name}_{i + 1}`, V(2 * apothem, thickness, 2 * apothem * slope), cf, nil), i)
		end
	end
	local centre = layout.centre
	for i = 0, 7 do
		local turn = CF.new(at(centre.position, -centre.thickness / 2)) * CF.Angles(0, -i * math.pi / 4, 0)
		local ring = centre.apothem - centre.core
		box(`Crown_{i + 1}`, V(ring, centre.thickness, 2 * centre.apothem * slope), turn * CF.new(centre.core + ring / 2, 0, 0), collision)
		local wedge = box("Hit", V(centre.core, centre.thickness, 2 * centre.core * slope), turn * CF.new(centre.core / 2, 0, 0), nil)
		model(`Core{i + 1}`, core, wedge)
	end
	for _, spec in layout.outer do
		octagon(spec.name, spec.position, spec.apothem, spec.thickness, function(part)
			part.Parent = collision
		end)
	end
	for _, spec in layout.elevated do
		local made
		octagon(spec.name, spec.position, spec.apothem, spec.thickness, function(part, i)
			if i == 0 then
				part.Name = "Hit"
				made = model(spec.name, high, part)
			else
				part.Parent = made
			end
		end)
	end
	for _, spec in layout.bridges do
		local bridge = folder(spec.name, bridges)
		local turn = math.rad(spec.angle)
		local out = V(math.cos(turn), 0, math.sin(turn))
		local long = (spec.to - spec.from) / spec.planks
		for i = 1, spec.planks do
			local middle = out * (spec.from + long * (i - 0.5)) + V(0, spec.top - spec.thickness / 2, 0)
			model(`Plank{i}`, bridge, box("Hit", V(spec.width, spec.thickness, long), CF.lookAt(middle, middle + out), nil, true))
		end
	end
	for _, spec in layout.pads do
		local pad = model(spec.name, pads, box("Hit", V(spec.radius * 2, 0.4, spec.radius * 2), CF.new(at(spec.position, 0.2)), nil, true))
		pad.PrimaryPart.CanCollide = false
		pad:SetAttribute("Target", spec.target)
	end
	for _, spec in layout.movers do
		model(
			spec.name,
			movers,
			box("Hit", V(spec.size[1], spec.size[2], spec.size[3]), CF.new(at(spec.from, -spec.size[2] / 2)), nil, true)
		)
	end
	for _, spec in layout.vents do
		local vent =
			model(spec.name, vents, box("Hit", V(spec.radius * 2, 0.4, spec.radius * 2), CF.new(at(spec.position, 0.1)), nil, true))
		vent.PrimaryPart.CanCollide = false
	end
	for _, spec in layout.pillars do
		local pillar = box(
			spec.name,
			V(spec.height, spec.radius * 2, spec.radius * 2),
			CF.new(at(spec.position, spec.height / 2)) * CF.Angles(0, 0, math.pi / 2),
			collision
		)
		pillar.Shape = E.PartType.Cylinder
	end
	for _, spec in layout.spawns do
		local p = at(spec.position, 3)
		local spawn = box(spec.name, V(4, 1, 4), CF.lookAt(p, V(0, p.Y, 0)), spawns)
		spawn.CanCollide, spawn.CanQuery = false, false
	end
	arena.Parent = Engine.service("Workspace")
	return arena
end
