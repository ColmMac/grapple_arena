--!strict
--[[
	Makes the game's own meshes when the server starts, so nothing has to be uploaded to play.

	The shapes come from Blender (tools/blender, tools/bake.luau) and travel in the place file as packed geometry:
	ServerStorage.Meshes, one StringValue per mesh. In the world and in ReplicatedStorage.Assets.Weapons each of them is a
	plain Part with the attribute Mesh = "Group/Name". This module makes every mesh once and puts copies in place of
	those parts, a few at a time, without holding up the server.

	The new part keeps the name, place, look, attributes and children of the old one, but it IS a new part: look visuals
	up when you need them, or wait for ready(). Models and their `Hit` parts are never replaced.

	In a published game this needs "Allow Mesh / Image APIs" (Experience Settings > Security). If a mesh cannot be made,
	the collision part below it is shown instead and the game stays playable.

	First written for the author's earlier game, Delivery Rush.
]]
local AssetService = game:GetService("AssetService")
local EncodingService = game:GetService("EncodingService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local MapConfig = require(ReplicatedStorage.Shared.MapConfig)

local MeshStore = {}

-- "Group/Name" -> asset id of an uploaded copy. Loaded from Roblox instead of being made; empty as long as nothing is uploaded.
MeshStore.MeshIds = {} :: { [string]: number }

local AT_ONCE = 4 -- meshes in the making at the same time; a flood of them is hard on the engine
local AT_ONCE_FIRST = 8 -- until the weapons and the view of the home screen are there: people are waiting for those
local VIEW = { up = math.tan(math.rad(25)), across = math.tan(math.rad(25)) * 21 / 9 } -- the home camera on a wide screen
local FRAME_BUDGET = 0.012 -- seconds of unpacking before letting the server do something else
local GIVE_UP_AFTER = 4 -- failures without a single success: this place may not make meshes at all
local COPIED = {
	"Name",
	"Anchored",
	"CanCollide",
	"CanTouch",
	"CanQuery",
	"Massless",
	"CollisionGroup",
	"Size",
	"CFrame",
	"Material",
	"Reflectance",
	"CastShadow",
}

local done = false
local problem: string? = nil
local lastRest = os.clock()

local function rest()
	if os.clock() - lastRest > FRAME_BUDGET then
		task.wait()
		lastRest = os.clock()
	end
end

-- Reads one mesh as written by pack() in tools/blender/kit.py and hands it to the engine
local function build(data: buffer): Content
	local points, triangles, colours = buffer.readu32(data, 0), buffer.readu32(data, 4), buffer.readu32(data, 8)
	local size = Vector3.new(buffer.readf32(data, 24), buffer.readf32(data, 28), buffer.readf32(data, 32))
	local atPoint = 36
	local atNormal = atPoint + points * 6
	local atFace = atNormal + points * 3
	local atColour = atFace + triangles * 6
	local atIndex = atColour + colours * 3
	local wide = colours > 256

	local positions, normals = table.create(points), table.create(points)
	for i = 0, points - 1 do
		local p, n = atPoint + i * 6, atNormal + i * 3
		positions[i + 1] = Vector3.new(
			buffer.readu16(data, p) / 65535 - 0.5,
			buffer.readu16(data, p + 2) / 65535 - 0.5,
			buffer.readu16(data, p + 4) / 65535 - 0.5
		) * size
		normals[i + 1] = Vector3.new(buffer.readi8(data, n), buffer.readi8(data, n + 1), buffer.readi8(data, n + 2)).Unit
	end
	rest()

	local mesh = AssetService:CreateEditableMesh()
	local pointIds = mesh:BatchAdd(Enum.MeshAttribute.Vertex, positions)
	local normalIds = mesh:BatchAdd(Enum.MeshAttribute.Normal, normals)
	local colourIds = table.create(colours)
	for i = 0, colours - 1 do
		local c = atColour + i * 3
		colourIds[i + 1] = mesh:AddColor(Color3.fromRGB(buffer.readu8(data, c), buffer.readu8(data, c + 1), buffer.readu8(data, c + 2)), 1)
	end
	local faces, faceNormals, faceColours = table.create(triangles), table.create(triangles), table.create(triangles)
	for i = 0, triangles - 1 do
		local f = atFace + i * 6
		local a, b, c = buffer.readu16(data, f), buffer.readu16(data, f + 2), buffer.readu16(data, f + 4)
		faces[i + 1] = { pointIds[a + 1], pointIds[b + 1], pointIds[c + 1] }
		faceNormals[i + 1] = { normalIds[a + 1], normalIds[b + 1], normalIds[c + 1] }
		local function colourOf(point: number): number
			return colourIds[(if wide then buffer.readu16(data, atIndex + point * 2) else buffer.readu8(data, atIndex + point)) + 1]
		end
		faceColours[i + 1] = { colourOf(a), colourOf(b), colourOf(c) }
	end
	local faceIds = mesh:BatchAdd(Enum.MeshAttribute.Face, faces)
	mesh:BatchSetFaceAttributes(faceIds, faceNormals)
	local painted, message = pcall(function()
		mesh:BatchSetFaceAttributes(faceIds, faceColours)
	end)
	if not painted then -- the shape is still good without its shading
		warn(`[MeshStore] No vertex colours: {message}`)
	end
	local result, content = AssetService:CreateDataModelContentAsync(Content.fromObject(mesh))
	mesh:Destroy()
	assert(result == Enum.CreateContentResult.Success, tostring(result))
	return content
end

local function unpackGeometry(key: string): buffer
	local group, name = table.unpack(key:split("/"))
	local store = ServerStorage:FindFirstChild("Meshes")
	local folder = store and store:FindFirstChild(group)
	local value = folder and folder:FindFirstChild(name)
	assert(value and value:IsA("StringValue"), `no geometry called {key}`)
	local packed = EncodingService:Base64Decode(buffer.fromstring(value.Value))
	return EncodingService:DecompressBuffer(packed, Enum.CompressionAlgorithm.Zstd)
end

local function make(key: string): BasePart
	local options = { CollisionFidelity = Enum.CollisionFidelity.Box, RenderFidelity = Enum.RenderFidelity.Precise }
	local uploaded = MeshStore.MeshIds[key]
	if uploaded then
		local ok, part = pcall(function()
			return AssetService:CreateMeshPartAsync(Content.fromAssetId(uploaded), options)
		end)
		if ok then
			return part
		end
		warn(`[MeshStore] {key} did not load from Roblox, making it here: {part}`)
	end
	return AssetService:CreateMeshPartAsync(build(unpackGeometry(key)), options)
end

-- Puts a finished mesh where the placeholder is
local function replace(old: BasePart, new: BasePart)
	for _, property in COPIED do
		(new :: any)[property] = (old :: any)[property]
	end
	for name, value in old:GetAttributes() do
		if name ~= "MeshOnly" and name ~= "MeshColor" then
			new:SetAttribute(name, value)
		end
	end
	new.Color = old:GetAttribute("MeshColor") or old.Color
	new.Transparency = if old:GetAttribute("MeshOnly") then 0 else old.Transparency
	for _, child in old:GetChildren() do
		child.Parent = new
	end
	new.Parent = old.Parent
	old:Destroy()
end

-- How large a part is in the picture of the home screen; 0 if it is not in it
local function inView(part: BasePart, camera: CFrame): number
	local at, radius = camera:PointToObjectSpace(part.Position), part.Size.Magnitude / 2
	local depth = math.max(-at.Z, 0)
	if -at.Z < -radius or math.abs(at.X) > depth * VIEW.across + radius * 1.3 or math.abs(at.Y) > depth * VIEW.up + radius * 1.3 then
		return 0
	end
	return radius / math.max(depth, 1)
end

-- Sorts the meshes from `first` to the end: what the home screen shows comes before the rest, the largest at the front.
-- Gives back how many meshes the home screen needs altogether, counted from the start of the order.
local function viewFirst(order: { string }, first: number, waiting: { [string]: { BasePart } }): number
	local camera = CFrame.lookAt(MapConfig.Stage.eye, MapConfig.Stage.look)
	local seen: { [string]: number }, place: { [string]: number } = {}, {}
	local count = first - 1
	local keys = {}
	for index = first, #order do
		local key = order[index]
		local best = 0
		for _, part in waiting[key] do
			best = math.max(best, inView(part, camera))
		end
		seen[key], place[key] = best, index
		count += if best > 0 then 1 else 0
		table.insert(keys, key)
	end
	table.sort(keys, function(a, b)
		return if seen[a] == seen[b] then place[a] < place[b] else seen[a] > seen[b]
	end)
	table.move(keys, 1, #keys, first, order)
	return count
end

local function run()
	local began = os.clock()
	-- everything that waits for a mesh, by mesh
	local waiting: { [string]: { BasePart } } = {}
	local order: { string } = {}
	local covered: { [string]: { BasePart } } = {} -- collision parts, by the mesh that covers them
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local rack = assets and assets:FindFirstChild("Weapons")
	local weaponsLeft = 0 -- meshes of weapons that are still to come; they are the first in the order
	local viewLast = 0 -- the last mesh in the order that the home screen shows
	local roots: { Instance | false } = {
		rack or false,
		workspace:FindFirstChild("Arena") or false,
		ServerStorage:FindFirstChild("FlagIslands") or false,
	}
	-- the maps that wait come last: nobody is there yet. Only the one behind the menu is seen before that.
	local maps = ReplicatedStorage:FindFirstChild("Maps")
	for _, map in if maps then maps:GetChildren() else {} do
		if map:GetAttribute("MapId") == MapConfig.Menu then
			table.insert(roots, 3, map)
		else
			table.insert(roots, map)
		end
	end
	for _, root in roots do
		local before = #order
		for _, part in if root then root:GetDescendants() else {} do
			if part:IsA("BasePart") then
				local key, stand = part:GetAttribute("Mesh"), part:GetAttribute("StandIn")
				if typeof(key) == "string" and not part:IsA("MeshPart") then
					if not waiting[key] then
						waiting[key] = {}
						table.insert(order, key)
					end
					table.insert(waiting[key], part)
				end
				if typeof(stand) == "string" then
					covered[stand] = covered[stand] or {}
					table.insert(covered[stand], part)
				end
			end
		end
		if root and root == rack then
			weaponsLeft = #order
			viewLast = #order
		elseif root and root:GetAttribute("MapId") == MapConfig.Menu then
			viewLast = viewFirst(order, before + 1, waiting)
		end
	end

	local lastWeapon, viewLeft = weaponsLeft, viewLast
	local nextOne, made, failed, running = 1, 0, 0, AT_ONCE_FIRST
	local function worker(number: number)
		while
			nextOne <= #order
			and (number <= AT_ONCE or nextOne <= viewLast) -- the extra ones stop after the view
			and not (made == 0 and failed >= GIVE_UP_AFTER)
		do
			local index = nextOne
			local key = order[index]
			nextOne += 1
			local ok, part = pcall(make, key)
			if not ok and made > 0 then -- one bad moment should not cost a shape
				task.wait(0.5)
				ok, part = pcall(make, key)
			end
			if ok then
				made += 1
				local places = waiting[key]
				for i, old in places do
					if old.Parent then -- the arena may have been changed while the mesh was made
						replace(old, if i == #places then part else part:Clone())
					end
					rest()
				end
				waiting[key] = nil
			else
				failed += 1
				problem = `{key}: {part}`
			end
			if index <= viewLast then
				viewLeft -= 1
				if viewLeft == 0 then
					workspace:SetAttribute("ViewSeconds", os.clock() - began)
					if RunService:IsStudio() then
						print(string.format("[MeshStore] the view of the home screen after %.1f seconds", os.clock() - began))
					end
				end
			end
			if index <= lastWeapon then
				weaponsLeft -= 1
				if weaponsLeft == 0 and rack then
					rack:SetAttribute("Ready", true) -- a weapon in a hand need not wait for the maps
				end
			end
		end
		running -= 1
	end
	for number = 1, AT_ONCE_FIRST do
		task.spawn(worker, number)
	end
	while running > 0 do
		task.wait()
	end

	if next(waiting) then
		for key in waiting do
			for _, part in covered[key] or {} do
				part.Transparency = 0
			end
		end
		warn(
			`[MeshStore] {#order - made} of {#order} meshes could not be made, plain shapes stay in their place. `
				.. `In a published game, turn on "Allow Mesh / Image APIs" in Experience Settings > Security. Last reason: {problem}`
		)
	end
end

function MeshStore.init()
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	if assets then
		assets:SetAttribute("MeshesReady", false)
		local rack = assets:FindFirstChild("Weapons")
		if rack then
			rack:SetAttribute("Ready", false)
		end
	end
end

function MeshStore.start()
	task.spawn(function()
		local began = os.clock()
		local ok, message = xpcall(run, debug.traceback)
		if not ok then
			problem = tostring(message)
			warn(`[MeshStore] {message}`)
		end
		done = true
		workspace:SetAttribute("MeshSeconds", os.clock() - began)
		if RunService:IsStudio() then
			print(string.format("[MeshStore] everything after %.1f seconds", os.clock() - began))
		end
		-- WeaponModels waits for Ready on both sides, to improve models that were copied too early
		local assets = ReplicatedStorage:FindFirstChild("Assets")
		if assets then
			local rack = assets:FindFirstChild("Weapons")
			if rack then
				rack:SetAttribute("Ready", true) -- also when some could not be made: then the plain shapes are all there is
			end
			assets:SetAttribute("MeshesReady", true)
		end
	end)
end

-- True when every mesh was made or given up on
function MeshStore.ready(): boolean
	return done
end

function MeshStore.waitReady(timeout: number): boolean
	local limit = os.clock() + timeout
	while not done and os.clock() < limit do
		task.wait()
	end
	return done
end

-- Why meshes are missing, if any are
function MeshStore.problem(): string?
	return problem
end

return MeshStore
