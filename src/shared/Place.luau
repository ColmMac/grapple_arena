--!strict
--[[
	What this server is for: the big arena ("Main") or duels ("Duel"). The attribute `Kind` of Workspace says so. It never changes
	while a server runs, so everything can read the layout and the rules once, at the start.
	For duels `TeamSize` (1, 2 or 3) says how many fight on each side.
]]
local Workspace = game:GetService("Workspace")

local Place = {}

function Place.isDuel(): boolean
	return Workspace:GetAttribute("Kind") == "Duel"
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
	GameConfig.Bots.FillTo = size * 2
	ModeConfig.Order = { "DUEL" }
	ModeConfig.Modes.DUEL.name = `{size}V{size} DUEL`
	ArenaConfig.Events.Enabled = false
end

return Place
