--!strict
--[[
	What this server is for: the big arena ("Main"), duels ("Duel"), or the first game of one new player ("Tutorial", in the big
	arena). The attribute `Kind` of Workspace says so. It never changes while a server runs, so everything can read the rules
	once, at the start; the map can change between matches (ArenaLayout). "Pending", for a moment: the server is still finding out.
	For duels `TeamSize` (1, 2 or 3) says how many fight on each side. `Map` says where (MapConfig): in the main game one of Order,
	in a duel one of Duels.
]]
local Workspace = game:GetService("Workspace")
local MapConfig = require(script.Parent.MapConfig)

local Place = {}

function Place.isDuel(): boolean
	return Workspace:GetAttribute("Kind") == "Duel"
end

function Place.isTutorial(): boolean
	return Workspace:GetAttribute("Kind") == "Tutorial"
end

-- The map people fight on now. The tutorial is always at home on the islands.
function Place.map(): MapConfig.Map
	local id = Workspace:GetAttribute("Map")
	if Place.isDuel() then
		return MapConfig.Maps[if table.find(MapConfig.Duels, id) then id else "Duel"]
	end
	local known = Workspace:GetAttribute("Kind") == "Main" and table.find(MapConfig.Order, id)
	return MapConfig.Maps[if known then id else "Islands"]
end

-- Do people choose the map before each match?
function Place.votes(): boolean
	return (Workspace:GetAttribute("Kind") == "Main" or Place.isDuel()) and Workspace:GetAttribute("MapVote") == true
end

-- What they can choose from, from left to right
function Place.choices(): { string }
	return if Place.isDuel() then MapConfig.Duels else MapConfig.Order
end

function Place.teamSize(): number
	local size = Workspace:GetAttribute("TeamSize")
	return if typeof(size) == "number" then math.clamp(math.floor(size), 1, 3) else 1
end

-- Puts the numbers of a duel into the configuration. Both sides call it before anything else reads those numbers.
function Place.apply()
	if not Place.isDuel() then
		return
	end
	local GameConfig = require(script.Parent.GameConfig)
	local ModeConfig = require(script.Parent.ModeConfig)
	local ArenaConfig = require(script.Parent.ArenaConfig)
	local size = Place.teamSize()
	local match = GameConfig.Match
	match.MaxPlayers, match.MinPlayers, match.Duration = size * 2, size * 2, ModeConfig.Duel.Round
	match.Intermission, match.Results = math.min(match.Intermission, 4), ModeConfig.Duel.Results
	match.MapVote = math.min(match.MapVote, ModeConfig.Duel.MapVote)
	GameConfig.Bots.FillTo = size * 2
	ModeConfig.Order = { "DUEL" }
	ModeConfig.Modes.DUEL.name = `{size}V{size} DUEL`
	ArenaConfig.Events.Enabled = false
end

return Place
