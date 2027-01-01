--[[ rojo build -o build/GrappleArena.rbxl && lune run tests/assets
	Opens the built place and checks everything the asset pipeline promises: the arena is complete and at the right
	heights, every mesh has sound geometry that faces outwards, the weapons can be held, and nothing is over budget.
	Positions are worked out here from src/shared/Layouts again, not taken from the tools that built the arena.
]]
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Pack = require("../tools/lib_pack")
local Vector3 = roblox.Vector3

local PLACE = "build/GrappleArena.rbxl"
local BUDGET = { drawn = 120000, parts = 900, mesh = 20000, points = 60000, flags = 60000, weapon = { 600, 2500 }, weaponTotal = 10000 }

local failures, checks = 0, 0
local function check(ok, what: string)
	checks += 1
	if not ok then
		failures += 1
		print("FAIL " .. what)
	end
	return ok
end
local function near(a: number, b: number, slack: number?)
	return math.abs(a - b) <= (slack or 0.02)
end

local game = roblox.deserializePlace(fs.readFile(PLACE))
local workspace, storage = game:GetService("Workspace"), game:GetService("ServerStorage")
local replicated = game:GetService("ReplicatedStorage")

local function find(root, path: string)
	local node = root
	for name in path:gmatch("[^/]+") do
		node = node and node:FindFirstChild(name)
	end
	return node
end

-- Highest point of a part, whichever way it is turned
local function topOf(part): number
	local cf, s = part.CFrame, part.Size
	if part.ClassName == "Part" and part.Shape == roblox.Enum.PartType.Cylinder then
		local axis = math.abs(cf.RightVector.Y)
		return cf.Position.Y + axis * s.X / 2 + math.sqrt(math.max(0, 1 - axis * axis)) * s.Y / 2
	end
	return cf.Position.Y + (math.abs(cf.RightVector.Y) * s.X + math.abs(cf.UpVector.Y) * s.Y + math.abs(cf.LookVector.Y) * s.Z) / 2
end

-- Geometry ------------------------------------------------------------------------------------------------------
local meshes = {}
local here = {} -- the meshes a server with the big arena needs
local store = storage:FindFirstChild("Meshes")
check(store, "ServerStorage.Meshes exists")
for _, value in store:GetDescendants() do
	if value.ClassName == "StringValue" then
		local key = `{value.Parent.Name}/{value.Name}`
		local data = buffer.fromstring(Pack.unzstd(Pack.decode64(value.Value)))
		local points, triangles, colours = buffer.readu32(data, 0), buffer.readu32(data, 4), buffer.readu32(data, 8)
		local size = Vector3.new(buffer.readf32(data, 24), buffer.readf32(data, 28), buffer.readf32(data, 32))
		local centre = Vector3.new(buffer.readf32(data, 12), buffer.readf32(data, 16), buffer.readf32(data, 20))
		local faceAt = 36 + points * 9
		check(
			buffer.len(data) == faceAt + triangles * 6 + colours * 3 + points * (if colours > 256 then 2 else 1),
			`{key}: no bytes missing or left over`
		)
		check(triangles > 0 and triangles < BUDGET.mesh and points < BUDGET.points, `{key}: {triangles} triangles, {points} points`)

		local place, normal = table.create(points), table.create(points)
		local lo, hi = Vector3.new(1, 1, 1) * math.huge, Vector3.new(1, 1, 1) * -math.huge
		for i = 0, points - 1 do
			local p, n = 36 + i * 6, 36 + points * 6 + i * 3
			local at = Vector3.new(
				(buffer.readu16(data, p) / 65535 - 0.5) * size.X,
				(buffer.readu16(data, p + 2) / 65535 - 0.5) * size.Y,
				(buffer.readu16(data, p + 4) / 65535 - 0.5) * size.Z
			)
			place[i], normal[i] = at, Vector3.new(buffer.readi8(data, n), buffer.readi8(data, n + 1), buffer.readi8(data, n + 2))
			lo, hi = lo:Min(at), hi:Max(at)
		end
		check((hi - lo - size).Magnitude < 0.01 + size.Magnitude * 1e-4, `{key}: the points fill the stated size`)

		-- Faces must wind the way their normals point. Edges that are used once mean the shape is open somewhere.
		local volume, against, edges, open = 0, 0, {}, 0
		local ids, known = {}, 0
		local function weld(i: number): number
			local p = place[i]
			local k = `{math.round(p.X * 500)},{math.round(p.Y * 500)},{math.round(p.Z * 500)}`
			if not ids[k] then
				known += 1
				ids[k] = known
			end
			return ids[k]
		end
		for i = 0, triangles - 1 do
			local f = faceAt + i * 6
			local a, b, c = buffer.readu16(data, f), buffer.readu16(data, f + 2), buffer.readu16(data, f + 4)
			local p, q, r = place[a], place[b], place[c]
			if not (p and q and r) then
				check(false, `{key}: triangle {i} uses a point that is not there`)
				break
			end
			volume += p:Dot(q:Cross(r)) / 6
			local way = (q - p):Cross(r - p)
			if way.Magnitude > 1e-5 * size.Magnitude and way.Unit:Dot((normal[a] + normal[b] + normal[c]).Unit) < -0.05 then
				against += 1 -- slivers are left out: rounding alone can turn them
			end
			local x, y, z = weld(a), weld(b), weld(c)
			for _, e in { { x, y }, { y, z }, { z, x } } do
				if e[1] ~= e[2] then
					local there, back = e[1] * 1e6 + e[2], e[2] * 1e6 + e[1]
					if (edges[back] or 0) > 0 then
						edges[back] -= 1
						open -= 1
					else
						edges[there] = (edges[there] or 0) + 1
						open += 1
					end
				end
			end
		end
		check(against <= triangles * 0.005, `{key}: {against} of {triangles} triangles face against their normals`)
		if open == 0 then
			check(volume > -1e-5, `{key} is inside out (volume {volume})`)
		end
		meshes[key] = { triangles = triangles, size = size, centre = centre, closed = open == 0, used = 0 }
	end
end

-- Every placeholder has a mesh of its own shape
local function checkPlaceholder(part, where: string)
	local key = part:GetAttribute("Mesh")
	local mesh = meshes[key]
	if check(mesh, `{where}: there is no geometry called {key}`) then
		mesh.used += 1
		here[key] = here[key] or not where:find("Duel ", 1, true) or nil
		local k = Vector3.new(part.Size.X / mesh.size.X, part.Size.Y / mesh.size.Y, part.Size.Z / mesh.size.Z)
		check(k.X > 0 and near(k.X, k.Z, 0.02 * k.X), `{where}: {key} is squashed sideways ({k})`)
		return mesh.triangles, k
	end
	return 0, Vector3.new(1, 1, 1)
end

-- Arena ---------------------------------------------------------------------------------------------------------------
for _, each in
	{
		{ file = "Main", arena = workspace:FindFirstChild("Arena") },
		{ file = "Duel", arena = storage:FindFirstChild("DuelArena") },
		{ file = "Main", block = "flagIslands", arena = storage:FindFirstChild("FlagIslands") },
	}
do
	local layout, arena = serde.decode("json", fs.readFile(`src/shared/Layouts/{each.file}.json`)), each.arena
	if not check(arena, `the arena {each.file} {each.block or ""} exists`) then
		continue
	end
	local flags = each.block ~= nil -- what capture the flag adds: no middle, no moving things
	if flags then
		local whole = layout
		layout = table.clone(whole[each.block])
		layout.top, layout.centre, layout.elevated = whole.top, whole.centre, {}
		layout.vents, layout.movers, layout.pillars = {}, {}, {}
	end
	local parts, drawn = 0, 0
	for _, part in arena:GetDescendants() do
		if part:IsA("BasePart") then
			parts += 1
			local where = `{part.Parent.Name}/{part.Name}`
			check(part.Anchored, `{where} is anchored`)
			if part:GetAttribute("Mesh") then
				drawn += (checkPlaceholder(part, if each.file == "Duel" then "Duel " .. where else where))
				check(not part.CanCollide and not part.CanTouch and not part.CanQuery, `{where} is only for looks and must not collide`)
				check(
					part.Transparency == 1 or not part:GetAttribute("MeshOnly"),
					`{where}: MeshOnly parts stay hidden until the mesh exists`
				)
			elseif part:GetAttribute("StandIn") then
				check(meshes[part:GetAttribute("StandIn")], `{where}: covered by a mesh that exists`)
				check(part.Transparency == 1, `{where} is invisible`)
			end
		end
	end
	check(parts <= BUDGET.parts, `arena has {parts} parts`)
	check(drawn <= (if flags then BUDGET.flags else BUDGET.drawn), `arena draws {drawn} triangles`)

	local folders = { "Static", "Collision", "Bridges", "Pads", "Spawns" }
	if not flags then
		table.move({ "Core", "High", "Movers", "Vents" }, 1, 4, 6, folders)
	end
	for _, name in folders do
		check(find(arena, name), `Arena.{name} exists`)
	end

	-- A model with a colliding PrimaryPart called Hit, whose pivot is the given point
	local function model(path: string, top: number, pivot: { number }?)
		local m = find(arena, path)
		if not check(m and m.ClassName == "Model", `Arena.{path} is a Model`) then
			return nil
		end
		local hit = m.PrimaryPart
		if check(hit and hit.Name == "Hit", `{path}: PrimaryPart is Hit`) then
			check(near(topOf(hit), top), `{path}: top at {topOf(hit)}, should be {top}`)
			check(hit.CanCollide, `{path}: Hit collides`)
			if pivot then
				local at = (hit.CFrame * hit.PivotOffset).Position
				check((at - Vector3.new(table.unpack(pivot))).Magnitude < 0.02, `{path}: pivot at {at}`)
			end
		end
		return m
	end

	-- Is this point on the floor? Walks over all collision boxes and wedges under a list of parents.
	local function standing(x: number, z: number, top: number, parents): boolean
		for _, parent in parents do
			for _, part in if parent:IsA("BasePart") then { parent } else parent:GetChildren() do
				if part:IsA("BasePart") and part.CanCollide then
					local at = part.CFrame:PointToObjectSpace(Vector3.new(x, top - 0.05, z))
					local h = part.Size / 2
					if math.abs(at.X) <= h.X and math.abs(at.Y) <= h.Y and math.abs(at.Z) <= h.Z then
						-- the sloping side of a wedge rises from -Z to +Z
						if part.ClassName ~= "WedgePart" or at.Y / h.Y <= at.Z / h.Z + 1e-3 then
							return true
						end
					end
				end
			end
		end
		return false
	end

	local function inOctagon(x: number, z: number, apothem: number): boolean
		for k = 0, 7 do
			local a = k * math.pi / 4
			if x * math.cos(a) + z * math.sin(a) > apothem then
				return false
			end
		end
		return true
	end

	-- Compares the ground with the octagon it should be, on a grid
	local function checkOctagon(name: string, position, apothem: number, parents, hole: number?)
		local wrong, tested = 0, 0
		for i = -22, 22 do
			for j = -22, 22 do
				local x, z = (i + 0.31) * apothem / 20, (j + 0.17) * apothem / 20
				local slack = 0.05
				local inside = inOctagon(x, z, apothem - slack) and not (hole and inOctagon(x, z, hole + slack))
				local outside = not inOctagon(x, z, apothem + slack) or (hole ~= nil and inOctagon(x, z, hole - slack))
				if inside or outside then
					tested += 1
					if standing(position[1] + x, position[3] + z, position[2], parents) ~= inside then
						wrong += 1
					end
				end
			end
		end
		check(wrong == 0, `{name}: the ground differs from the octagon at {wrong} of {tested} points`)
	end

	local collision = find(arena, "Collision")
	local function named(prefix: string)
		local list = {}
		for _, part in collision:GetChildren() do
			if part.Name:sub(1, #prefix) == prefix then
				table.insert(list, part)
			end
		end
		return list
	end
	if not flags then
		local ring = named("Ring")
		check(#ring == 24, `the ring round the core is 8 boxes and 16 wedges, not {#ring} parts`)
		for _, part in ring do
			check(near(topOf(part), layout.centre.position[2]), `{part.Name}: top at {topOf(part)}`)
		end
		checkOctagon("Centre", layout.centre.position, layout.centre.apothem, ring, layout.centre.core)
	end
	for _, o in layout.outer do
		local floor = {}
		for k = 1, 4 do
			local part = find(collision, `{o.name}{k}`)
			if check(part, `Collision.{o.name}{k} exists`) then
				check(near(topOf(part), o.position[2]), `{o.name}{k}: top at {topOf(part)}`)
				table.insert(floor, part)
			end
		end
		checkOctagon(o.name, o.position, o.apothem, floor)
	end

	local wedges = {}
	for k = 1, if flags then 0 else 8 do
		local m = model(`Core/Core{k}`, layout.centre.position[2])
		if m then
			table.insert(wedges, m)
			check(m:FindFirstChild("Stone") and m:FindFirstChild("Glow"), `Core{k} has Stone and Glow`)
		end
	end
	if not flags then
		checkOctagon("Core", layout.centre.position, layout.centre.core, wedges)
	end

	for _, h in layout.elevated do
		local m = model(`High/{h.name}`, h.position[2], h.position)
		if m then
			checkOctagon(h.name, h.position, h.apothem, { m })
		end
	end
	for _, b in layout.bridges do
		local a, step = math.rad(b.angle), (b.to - b.from) / b.planks
		local ox, oz = if b.at then b.at[1] else 0, if b.at then b.at[2] else 0
		local planks = {}
		for i = 1, b.planks do
			local d = b.from + step * (i - 0.5)
			local m = model(`Bridges/{b.name}/Plank{i}`, b.top, { ox + math.cos(a) * d, b.top, oz + math.sin(a) * d })
			table.insert(planks, m)
		end
		for d = b.from + 0.1, b.to - 0.1, 0.5 do
			for _, side in { -b.width / 2 + 0.1, 0, b.width / 2 - 0.1 } do
				local x, z = ox + math.cos(a) * d - math.sin(a) * side, oz + math.sin(a) * d + math.cos(a) * side
				check(standing(x, z, b.top, planks), `{b.name} has a hole at {d}`)
			end
		end
	end
	for _, q in layout.pads do
		local m = model(`Pads/{q.name}`, q.position[2], q.position)
		if m then
			check(m:GetAttribute("Target") == q.target, `{q.name}: Target`)
			check(m:FindFirstChild("Glow"), `{q.name} has a Glow`)
			check(near(m.PrimaryPart.Size.Y, q.radius * 2), `{q.name}: radius`)
		end
	end
	for _, q in layout.vents do
		local m = model(`Vents/{q.name}`, q.position[2], q.position)
		if m then
			check(near(m.PrimaryPart.Size.Y, q.radius * 2), `{q.name}: radius`)
		end
	end
	for _, q in layout.movers do
		local m = model(`Movers/{q.name}`, q.from[2], q.from)
		if m then
			check((m.PrimaryPart.Size - Vector3.new(table.unpack(q.size))).Magnitude < 0.01, `{q.name}: size`)
		end
	end
	for _, q in layout.perches do
		local floor = {}
		for k = 1, 4 do
			local part = find(collision, `{q.name}{k}`)
			if check(part, `Collision.{q.name}{k} exists`) then
				check(near(topOf(part), q.position[2]), `{q.name}{k}: top at {topOf(part)}`)
				table.insert(floor, part)
			end
		end
		checkOctagon(q.name, q.position, q.apothem, floor)
	end
	for _, q in layout.arches do
		local legA, legB, lintel = find(collision, `{q.name}LegA`), find(collision, `{q.name}LegB`), find(collision, `{q.name}Lintel`)
		if check(legA and legB and lintel, `{q.name} has two legs and a lintel`) then
			check(
				near(topOf(legA), layout.top + q.under) and near(topOf(legB), layout.top + q.under),
				`{q.name}: the legs reach the lintel`
			)
			check(near(topOf(lintel), layout.top + q.under + q.lintel), `{q.name}: height`)
			check(near((legA.CFrame.Position - legB.CFrame.Position).Magnitude, 2 * q.half), `{q.name}: width`)
		end
	end
	for _, q in layout.pillars do
		local part = find(collision, q.name)
		if check(part, `Collision.{q.name} exists`) then
			check(near(topOf(part), q.position[2] + q.height), `{q.name}: height`)
			check(near(part.CFrame.Position.X, q.position[1]) and near(part.CFrame.Position.Z, q.position[3]), `{q.name}: position`)
		end
	end
	for _, q in layout.spawns do
		local part = find(arena, `Spawns/{q.name}`)
		if check(part, `Spawns.{q.name} exists`) then
			local at = Vector3.new(table.unpack(q.position))
			check((part.CFrame.Position - at).Magnitude < 0.02, `{q.name}: position`)
			check(part.CFrame.LookVector:Dot((Vector3.new(0, at.Y, 0) - at).Unit) > 0.999, `{q.name} faces the centre`)
			check(not part.CanCollide and part.Transparency == 1, `{q.name} is only a marker`)
		end
	end
	-- Floors people see are where they stand
	for name, top in
		{
			RingRoad = 100,
			RingPad = 100,
			Core1 = 100,
			Core2 = 100,
			HighTop = if flags then 124 else layout.elevated[1].position[2],
			Mover = 100,
			Plank1 = 100,
			Plank2 = 100,
			Plank3 = 100,
		}
	do
		for _, part in arena:GetDescendants() do
			if part:IsA("BasePart") and part:GetAttribute("Mesh") == `Arena/{name}` then
				check(near(topOf(part), top, 0.13), `{name}: seen at {topOf(part)}, walked on at {top}`)
				break
			end
		end
	end
	print(`{each.file} {each.block or ""}: {parts} parts, {drawn} triangles drawn`)
end

-- Weapons ---------------------------------------------------------------------------------------------------------------
local reach = { Greatsword = 7.5, DualDaggers = 3.2, Spear = 10.4, BattleAxe = 7 } -- from the grip to the tip
local weaponTotal = 0
for id, tipAt in reach do
	local template = find(replicated, `Assets/Weapons/{id}`)
	if not check(template and template.ClassName == "Model", `Weapons.{id} exists`) then
		continue
	end
	local both = { template }
	if id == "DualDaggers" and check(template:FindFirstChild("Offhand"), "DualDaggers has an Offhand") then
		table.insert(both, template:FindFirstChild("Offhand"))
	end
	for _, m in both do
		local label = if m == template then id else `{id}.Offhand`
		local handle = m.PrimaryPart
		if not check(handle and handle.Name == "Handle", `{label}: PrimaryPart is Handle`) then
			continue
		end
		check(handle.Transparency == 1, `{label}: Handle is invisible`)
		local base, tip = handle:FindFirstChild("Base"), handle:FindFirstChild("Tip")
		if check(base and tip, `{label} has Base and Tip`) then
			check(tip.CFrame.Position.Y > base.CFrame.Position.Y + 1, `{label}: the blade points along +Y`)
		end
		if id ~= "DualDaggers" then
			check(handle:FindFirstChild("LeftGrip"), `{label} has LeftGrip`)
		end
		local triangles, low, high = 0, math.huge, -math.huge
		for _, name in { "Blade", "Edge", "Guard", "Grip", "Gem" } do
			check(m:FindFirstChild(name), `{label} has {name}`)
		end
		for _, part in m:GetChildren() do
			if part:IsA("BasePart") and part ~= handle then
				triangles += (checkPlaceholder(part, `{label}/{part.Name}`))
				check(not part.CanCollide and part.Massless, `{label}/{part.Name} has no weight and does not collide`)
				local at = handle.CFrame:ToObjectSpace(part.CFrame).Position
				low, high = math.min(low, at.Y - part.Size.Y / 2), math.max(high, at.Y + part.Size.Y / 2)
			end
		end
		check(triangles >= BUDGET.weapon[1] and triangles <= BUDGET.weapon[2], `{label} has {triangles} triangles`)
		check(near(high, tipAt, 0.25), `{label}: the tip is {high} studs from the grip, should be {tipAt}`)
		check(low < -0.4 and high > 0, `{label}: the grip is at the origin`)
		if m == template then
			print(string.format("%-12s %5d triangles, %.1f studs in all, %.1f from grip to tip", id, triangles, high - low, high))
			weaponTotal += triangles
		end
	end
end
-- The big half of the axe and the belly of the dagger are on the cutting side, -Z: catches a mirrored export
for id, part in { BattleAxe = "Edge", DualDaggers = "Edge" } do
	local edge = meshes[`{id}/{part}`]
	check(edge and edge.centre.Z < -0.05, `{id}: the cutting edge is towards -Z`)
end
check(weaponTotal <= BUDGET.weaponTotal, `weapons have {weaponTotal} triangles in all`)

-- The city and the park, and the small ones for duels: their pieces may be stretched, so only that each has a shape. The rest of them is in tests/city.
for _, name in { "CityArena", "ParkArena", "DuelCityArena", "DuelParkArena" } do
	local model = storage:FindFirstChild(name)
	if check(model, `ServerStorage.{name} exists`) then
		for _, part in model:GetDescendants() do
			local key = part:GetAttribute("Mesh")
			if key and check(meshes[key], `{part.Name} in {name}: there is no geometry called {key}`) then
				meshes[key].used += 1
			end
		end
	end
end

local closed, total, unused = 0, 0, {}
for key, mesh in meshes do
	total += 1
	closed += if mesh.closed then 1 else 0
	if mesh.used == 0 then
		table.insert(unused, key)
	end
end
check(#unused == 0, `meshes nobody uses: {table.concat(unused, ", ")}`)
print(`{total} meshes, {closed} of them closed`)

-- In the running game ---------------------------------------------------------------------------------------------------
-- The real server in the imitated engine: do placeholders turn into meshes, and do fighters hold their weapons?
local H = require("./harness") :: any
local Engine = H.Engine
local Instances = require("./engine/instance") :: any
local Enum = Engine.Enum
-- What MeshStore uses and the imitation does not know yet, as described in Roblox's documentation
local made = { faces = 0, bad = 0 }
Instances.method("EditableMesh", "BatchAdd", function(self, kind, items)
	local data = self[1].mesh
	local list = if kind == Enum.MeshAttribute.Vertex
		then data.vertices
		elseif kind == Enum.MeshAttribute.Normal then data.normals
		else data.faces
	local ids = table.create(#items)
	for _, item in items do
		if list == data.faces then
			made.faces += 1
			made.bad += if data.vertices[item[1]] and data.vertices[item[2]] and data.vertices[item[3]] then 0 else 1
		end
		table.insert(list, item)
		table.insert(ids, #list)
	end
	return ids
end)
Instances.method("EditableMesh", "BatchSetFaceAttributes", function(self, faces, values)
	made.bad += if #faces == #values and #faces == #self[1].mesh.faces then 0 else 1
end)
local released = 0
Instances.method("EditableMesh", "Destroy", function()
	released += 1 -- the content made from it lives on
end)
Instances.method("AssetService", "CreateDataModelContentAsync", function(_, content)
	Engine.task.wait()
	return Enum.CreateContentResult.Success, content
end)

H.boot({ fast = false, map = "Islands" }) -- naming the map keeps the city, which waits for the menu
local rack = Engine.service("ReplicatedStorage").Assets.Weapons
check(
	Engine.untilTrue(60, function()
		return rack:GetAttribute("Ready") == true
	end),
	"the weapons are ready"
)
check(rack.Parent:GetAttribute("MeshesReady") == false, "long before the maps")
for _, part in rack:GetDescendants() do
	check(not part:GetAttribute("Mesh") or part:IsA("MeshPart"), `{part.Name} has its shape`)
end
local World = Engine.service("Workspace")
local Assets = Engine.service("ReplicatedStorage").Assets
-- the home screen: nothing in its picture may still be missing when the server says so, and that must be well before the end
check(
	Engine.untilTrue(60, function()
		return World:GetAttribute("ViewSeconds") ~= nil
	end),
	"the view of the home screen is ready"
)
do
	local Config = Engine.require(H.Shared.MapConfig)
	local camera = Engine.CFrame.lookAt(Config.Stage.eye, Config.Stage.look)
	local missing, later = 0, 0
	local maps = Engine.service("ReplicatedStorage"):FindFirstChild("Maps")
	local city = if World.Arena:GetAttribute("MapId") == Config.Menu then World.Arena else maps:FindFirstChild(Config.Menu)
	check(city ~= nil, "the city is there")
	for _, part in city:GetDescendants() do
		if part:IsA("BasePart") and part:GetAttribute("Mesh") and not part:IsA("MeshPart") then
			local at = camera:PointToObjectSpace(part.Position)
			local up = -at.Z * math.tan(math.rad(25))
			if at.Z < 0 and math.abs(at.Y) < up and math.abs(at.X) < up * 16 / 9 then
				missing += 1
			else
				later += 1
			end
		end
	end
	check(missing == 0, `{missing} parts in the picture of the home screen are still plain`)
	check(later > 0, "what is not in the picture comes later")
	check(Assets:GetAttribute("MeshesReady") == false, "the view is there before the other maps")
end
check(
	Engine.untilTrue(120, function()
		return Assets:GetAttribute("MeshesReady") == true
	end),
	"MeshStore finishes"
)
local MeshStore = H.S.MeshStore
check(MeshStore.ready() and MeshStore.problem() == nil, `every mesh is made ({MeshStore.problem()})`)
check(made.faces > 0 and made.bad == 0, `{made.bad} faces use points that do not exist`)
local waiting, meshParts, hidden = 0, 0, 0
for _, root in { World.Arena, Assets.Weapons, Engine.service("ServerStorage").FlagIslands } do
	for _, part in root:GetDescendants() do
		if part:IsA("BasePart") and part:GetAttribute("Mesh") then
			waiting += if part:IsA("MeshPart") then 0 else 1
			meshParts += 1
			hidden += if part.Transparency == 1 then 1 else 0
		end
	end
end
local city = Engine.service("ReplicatedStorage").Maps:FindFirstChild("City")
for _, part in city:GetDescendants() do
	local key = part:GetAttribute("Mesh")
	if key then
		here[key] = true -- it waits there for the menu, and needs shapes of its own
		waiting += if part:IsA("MeshPart") then 0 else 1
	end
end
local needed = 0
for _ in here do
	needed += 1
end
check(released == needed, `{released} EditableMeshes were made and removed again, not {needed}`)
check(waiting == 0, `{waiting} placeholders were not replaced`)
check(hidden == 0, `{hidden} meshes stayed invisible`)
for _, path in { "Pads", "Vents", "High", "Core", "Movers" } do
	for _, m in World.Arena[path]:GetChildren() do
		check(m.PrimaryPart and m.PrimaryPart.Name == "Hit" and m.PrimaryPart.Transparency == 1, `{path}/{m.Name}: Hit is left alone`)
	end
end

local fighters = 0
H.join("Ann")
for i, id in H.Weapons.Order do
	local fighter = H.bare(500 + i, i * 6, 20, id)
	local look = nil
	for name, cosmetic in H.Progression.Cosmetics do
		if cosmetic.kind == "Skin" and cosmetic.weapon == id and cosmetic.parts.Blade and cosmetic.parts.Blade.color then
			look = name
			break
		end
	end
	Engine.call(function()
		H.S.Weapon.equip(fighter, look)
		H.S.Weapon.equip(fighter, look) -- again: must not leave two
	end)
	Engine.run(0.1)
	fighters += 1
	local body, count = fighter.model, 0
	for _, child in body:GetChildren() do
		count += if child.Name == "Weapon" then 1 else 0
	end
	check(count == 1, `{id}: {count} weapons in the character`)
	local weapon, joint = body:FindFirstChild("Weapon"), body.RightHand:FindFirstChild("WeaponGrip")
	if not check(weapon and joint and joint.Part1 == weapon.PrimaryPart, `{id}: WeaponGrip joins the Handle to the right hand`) then
		continue
	end
	local handle = weapon.PrimaryPart
	check((handle.Position - body.RightHand.Position).Magnitude < 0.5, `{id}: the grip is in the hand`)
	check(near((handle.Tip.WorldPosition - handle.Position).Magnitude, reach[id], 0.35), `{id}: Tip is where the blade ends`)
	-- arms hanging down, every weapon points ahead and up
	local ahead = body.HumanoidRootPart.CFrame.LookVector
	local blade = (handle.Tip.WorldPosition - handle.Position).Unit
	check(blade:Dot(ahead) > 0.5 and blade.Y > 0, `{id}: held pointing forward, not {blade}`)
	for _, part in weapon:GetDescendants() do
		if part:IsA("BasePart") then
			check(not part.Anchored and part.Massless and not part.CanCollide, `{id}/{part.Name} hangs loose on the hand`)
		end
	end
	local offhand = body.LeftHand:FindFirstChild("OffhandGrip")
	check((offhand ~= nil) == (id == "DualDaggers"), `{id}: something in the left hand: {offhand ~= nil}`)
	if offhand then
		check((offhand.Part1.Position - body.LeftHand.Position).Magnitude < 0.5, `{id}: the second one is in the left hand`)
	end
	if check(look, `{id} has a skin that colours the blade`) then
		local want = H.Progression.Cosmetics[look].parts.Blade.color
		check(weapon.Blade.Color == want and weapon.Blade:IsA("MeshPart"), `{id}: {look} colours the blade`)
	end
end
print(`running: {meshParts} parts became meshes, {fighters} weapons held`)
checks += H.passed + H.failed
failures += H.failed

print(`{checks - failures} of {checks} checks passed`)
if failures > 0 then
	process.exit(1)
end
