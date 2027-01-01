--!strict
--[[
	Where everything is in the arena people fight in now: Layouts/Main.json, City.json or Park.json, or one of the small ones for
	duels. A server can change its map between matches, and then these fields change with it. So read them when they are needed; what is
	worked out from them belongs in ArenaPlaces.watch.
]]
local Workspace = game:GetService("Workspace")
local Place = require(script.Parent.Place)

local LAYOUTS: { [string]: ModuleScript } = {
	Islands = script.Parent.Layouts.Main,
	City = script.Parent.Layouts.City,
	Park = script.Parent.Layouts.Park,
	Duel = script.Parent.Layouts.Duel,
	DuelCity = script.Parent.Layouts.DuelCity,
	DuelPark = script.Parent.Layouts.DuelPark,
}

local ArenaLayout = {}
local jobs: { () -> () } = {}
local shown = ""
local current: any = nil

-- "Islands", "City", "Duel", ... as in MapConfig
function ArenaLayout.id(): string
	return Place.map().id
end

-- The layout of one map, whether people are on it or not
function ArenaLayout.of(id: string): any
	return require(LAYOUTS[id]) :: any
end

-- Looks which map it is. The server calls this as soon as it has put another one in place; clients hear of it by themselves.
function ArenaLayout.refresh()
	local id = ArenaLayout.id()
	if id == shown then
		return
	end
	shown, current = id, ArenaLayout.of(id)
	for _, job in jobs do
		job()
	end
end

-- Calls `job` after every change, in the order in which they asked
function ArenaLayout.watch(job: () -> ())
	table.insert(jobs, job)
end

ArenaLayout.refresh()
Workspace:GetAttributeChangedSignal("Map"):Connect(ArenaLayout.refresh)

return setmetatable(ArenaLayout, {
	__index = function(_, field)
		return current[field]
	end,
}) :: any
