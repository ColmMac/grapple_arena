--[[ lune run tools/bake
	Turns build/assets (written by tools/blender/build_all.py) into the models Rojo puts in the place:
		assets/roblox/Meshes.rbxm   ServerStorage.Meshes: compressed geometry, one StringValue per mesh in a folder per group
		assets/roblox/Weapons.rbxm  ReplicatedStorage.Assets.Weapons: templates
		assets/roblox/Arena.rbxm      workspace.Arena, laid out as docs/ARCHITECTURE.md says
		assets/roblox/DuelArena.rbxm  ServerStorage.DuelArena, the same for duels
		assets/roblox/FlagIslands.rbxm  ServerStorage.FlagIslands, what capture the flag adds to the big arena
		assets/roblox/CityArena.rbxm    ServerStorage.CityArena, the map Blackwater
		assets/roblox/ParkArena.rbxm    ServerStorage.ParkArena, the map Hollowmere
		assets/roblox/DuelCityArena.rbxm  ServerStorage.DuelCityArena, a small piece of Blackwater for duels
		assets/roblox/DuelParkArena.rbxm  ServerStorage.DuelParkArena, a small piece of Hollowmere for duels

	A visual that is a mesh is a plain Part here, with the attribute Mesh = "Group/Name". src/server/Services/MeshStore.luau
	puts the real mesh in its place when the server starts. Other attributes on such a part:
		MeshOnly   the part is hidden until the mesh exists (its box would look wrong)
		MeshColor  colour of the finished mesh, when that differs from the stand-in's
	An invisible collision part with StandIn = "Group/Name" is shown if that mesh could not be made.

	The approach (geometry in StringValues, meshes made by the server) comes from the author's earlier game, Delivery Rush.
]]
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Pack = require("./lib_pack")
local Instance, CFrame, Vector3, Color3, Enum = roblox.Instance, roblox.CFrame, roblox.Vector3, roblox.Color3, roblox.Enum

local SOURCE, TARGET = "build/assets", "assets/roblox"
local weapons = serde.decode("json", fs.readFile(`{SOURCE}/weapons.json`))
local arena = serde.decode("json", fs.readFile(`{SOURCE}/arena.json`))
local city = serde.decode("json", fs.readFile(`{SOURCE}/city.json`))
local park = serde.decode("json", fs.readFile(`{SOURCE}/park.json`))

local function hex(h: string)
	return Color3.fromRGB(tonumber(h:sub(2, 3), 16), tonumber(h:sub(4, 5), 16), tonumber(h:sub(6, 7), 16))
end

local function sorted(t): { string }
	local names = {}
	for name in t do
		table.insert(names, name)
	end
	table.sort(names)
	return names
end

-- Geometry ----------------------------------------------------------------------------------------
local store = Instance.new("Folder")
store.Name = "Meshes"
local groups, bytes, count = {}, 0, 0
for i, source in { "weapons", "arena", "city", "park" } do
	local data = ({ weapons, arena, city, park })[i]
	local blob = fs.readFile(`{SOURCE}/{source}.bin`)
	for _, key in sorted(data.meshes) do
		local info = data.meshes[key]
		local group, name = key:match("^(.-)/(.+)$")
		if not groups[group] then
			groups[group] = Instance.new("Folder")
			groups[group].Name = group
			groups[group].Parent = store
		end
		local value = Instance.new("StringValue")
		value.Name = name
		value.Value = Pack.encode64(Pack.zstd(blob:sub(info.at + 1, info.at + info.length)))
		value.Parent = groups[group]
		bytes += #value.Value
		count += 1
	end
end
fs.writeFile(`{TARGET}/Meshes.rbxm`, roblox.serializeModel({ store }))
print(`{count} meshes, {bytes // 1024} KB packed`)

-- Weapons -------------------------------------------------------------------------------------------
-- Blender (x, y, z) -> Roblox (x, z, -y)
local function turned(p): any
	return Vector3.new(p[1], p[3], -p[2])
end

local function attachment(handle, name: string, position)
	local a = Instance.new("Attachment")
	a.Name = name
	a.CFrame = CFrame.new(position)
	a.Parent = handle
end

local function weapon(id: string, name: string, at)
	local def = weapons.weapons[id]
	local model = Instance.new("Model")
	model.Name = name
	model:SetAttribute("Weapon", id)
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Anchored = true
	handle.CanCollide, handle.CanTouch, handle.CanQuery, handle.Massless = false, false, false, true
	handle.CastShadow = false
	handle.Transparency = 1
	handle.Size = Vector3.new(0.3, 1, 0.3)
	handle.CFrame = at
	handle.Parent = model
	model.PrimaryPart = handle
	attachment(handle, "Base", turned(def.base))
	attachment(handle, "Tip", turned(def.tip))
	if def.left then
		attachment(handle, "LeftGrip", turned(def.left))
	end
	for _, partName in sorted(def.looks) do
		local key = `{id}/{partName}`
		local info = weapons.meshes[key]
		local neon = table.find(weapons.neon, partName) ~= nil
		local part = Instance.new("Part")
		part.Name = partName
		part.Anchored = true
		part.CanCollide, part.CanTouch, part.CanQuery, part.Massless = false, false, false, true
		part.Size = Vector3.new(table.unpack(info.size))
		part.CFrame = at * CFrame.new(table.unpack(info.centre))
		part.Color = hex(def.looks[partName])
		part.Material = if neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
		part.CastShadow = not neon
		part:SetAttribute("Mesh", key)
		if neon or partName == "Ribbon" then -- a box round these would hide the blade
			part.Transparency = 1
			part:SetAttribute("MeshOnly", true)
		end
		part.Parent = model
	end
	return model
end

local rack = Instance.new("Folder")
rack.Name = "Weapons"
for _, id in sorted(weapons.weapons) do
	local model = weapon(id, id, CFrame.new())
	if id == "DualDaggers" then -- shown side by side, edges outwards; WeaponService moves this one to the left hand
		weapon(id, "Offhand", CFrame.new(0, 0, 2) * CFrame.Angles(0, math.pi, 0)).Parent = model
	end
	model.Parent = rack
end
fs.writeFile(`{TARGET}/Weapons.rbxm`, roblox.serializeModel({ rack }))

-- Arena -----------------------------------------------------------------------------------------------
local arenas = {}
for _, source in { arena, city, park } do
	for name, spec in source.arenas do
		arenas[name] = { parts = spec.parts, groups = spec.groups, meshes = source.meshes }
	end
end
for name, spec in arenas do
	local root = Instance.new("Folder")
	root.Name = name
	local places = { [""] = root }

	local function place(path: string)
		if places[path] then
			return places[path]
		end
		local parent, name = path:match("^(.*)/([^/]+)$")
		local info = spec.groups[path] or { kind = "Folder" }
		local node = Instance.new(info.kind)
		node.Name = name or path
		for key, value in info.attributes or {} do
			node:SetAttribute(key, value)
		end
		places[path] = node
		node.Parent = place(parent or "")
		return node
	end

	local triangles, parts = 0, 0
	for _, path in sorted(spec.groups) do
		place(path)
	end
	for _, each in spec.parts do
		local part = Instance.new(each.cls)
		part.Name = each.name
		part.Anchored = true
		if each.shape == "Cylinder" then
			part.Shape = Enum.PartType.Cylinder
		end
		part.TopSurface, part.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
		part.Size = Vector3.new(table.unpack(each.size))
		part.CFrame = CFrame.new(table.unpack(each.cf))
		part.Color = hex(each.color)
		part.Material = Enum.Material[each.material]
		part.Transparency = each.transparency
		part.CastShadow = each.shadow == true
		if (each.reflectance or 0) > 0 then
			part.Reflectance = each.reflectance
		end
		part.CanCollide, part.CanTouch, part.CanQuery = each.collide == true, each.touch == true, each.query == true
		for key, value in each.attributes do
			part:SetAttribute(key, if key == "MeshColor" then hex(value) else value)
		end
		if each.light then
			local light = Instance.new("PointLight")
			light.Color, light.Range, light.Brightness, light.Shadows =
				hex(each.light.color), each.light.range, each.light.brightness, false
			light.Parent = part
		end
		local parent = place(each.path)
		part.Parent = parent
		if each.primary then
			-- the model's pivot is the middle of its top surface, so PivotTo(CFrame.new(layout position)) puts it in place
			part.PivotOffset = part.CFrame:Inverse() * CFrame.new(table.unpack(each.pivot))
			parent.PrimaryPart = part
		end
		parts += 1
		if each.attributes.Mesh then
			triangles += spec.meshes[each.attributes.Mesh].tris
		end
	end
	fs.writeFile(`{TARGET}/{name}.rbxm`, roblox.serializeModel({ root }))
	print(`{name}: {parts} parts, {triangles} triangles drawn`)
end
