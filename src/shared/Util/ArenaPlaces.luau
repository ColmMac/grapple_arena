--!strict
--[[
	Which places of the arena are there right now. Capture the flag adds islands to the big arena and takes a few things away to
	make room (`flagIslands` in Layouts/Main.json); ArenaService does that on the server and says so with an attribute of
	Workspace, which is what is read here. Whoever needs islands, bridges, perches or pads asks here instead of ArenaLayout.
	The whole map can change too, between matches: `watch` and `arena` tell.
]]
local Workspace = game:GetService("Workspace")
local Layout = require(script.Parent.Parent.ArenaLayout) :: any

local ArenaPlaces = {}

ArenaPlaces.Attribute = "FlagIslands"

local extended: { [string]: { any } } = {}
Layout.watch(function()
	table.clear(extended)
end)

-- Are the islands of capture the flag there?
function ArenaPlaces.extended(): boolean
	return Layout.flagIslands ~= nil and Workspace:GetAttribute(ArenaPlaces.Attribute) == true
end

-- Everything of one kind ("outer", "bridges", "perches", ...) that is there now
function ArenaPlaces.list(kind: string): { any }
	if not ArenaPlaces.extended() then
		return Layout[kind] or {}
	end
	local places = extended[kind]
	if not places then
		places = {}
		local extra = Layout.flagIslands
		local gone = extra.without[kind] or {}
		for _, place in Layout[kind] or {} do
			if not table.find(gone, place.name) then
				table.insert(places, place)
			end
		end
		for _, place in extra[kind] or {} do
			table.insert(places, place)
		end
		extended[kind] = places
	end
	return places
end

-- Everything of one kind that is ever there
function ArenaPlaces.all(kind: string): { any }
	local places = table.clone(Layout[kind] or {})
	local extra = Layout.flagIslands
	for _, place in if extra then extra[kind] or {} else {} do
		table.insert(places, place)
	end
	return places
end

-- Where the distances of a bridge or an arch are measured from (the middle of the arena unless it says otherwise), at height 0
function ArenaPlaces.origin(place: any): Vector3
	return if place.at then Vector3.new(place.at[1], 0, place.at[2]) else Vector3.zero
end

-- Calls `job` now, and again whenever the arena has grown or shrunk or is another one
function ArenaPlaces.watch(job: () -> ())
	job()
	Layout.watch(job)
	Workspace:GetAttributeChangedSignal(ArenaPlaces.Attribute):Connect(job)
end

-- Calls `job` with workspace.Arena once it is there and complete, and again with every other map that takes its place
function ArenaPlaces.arena(job: (arena: Instance) -> ())
	local function look()
		local id = Layout.id()
		task.spawn(function()
			while Layout.id() == id do
				local arena = Workspace:FindFirstChild("Arena")
				-- on a client the news can arrive before the map
				if arena and arena:GetAttribute("MapId") == id and arena:FindFirstChild("Hooks") then
					job(arena)
					return
				end
				task.wait()
			end
		end)
	end
	look()
	Layout.watch(look)
end

return ArenaPlaces
