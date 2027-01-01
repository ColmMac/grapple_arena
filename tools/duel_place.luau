--[[ lune run tools/duel_place [1|2|3] [Islands|City|Park]
	Turns build/GrappleArena.rbxl into build/GrappleDuel.rbxl: the same game, but its server plays duels of that size.
	For testing in Studio, where nobody can be sent to a server of their own. Without a map people vote for one before every duel, as in the game.
]]
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local size = math.clamp(tonumber(process.args[1]) or 1, 1, 3)
local MAPS = { Islands = "Duel", City = "DuelCity", Park = "DuelPark" }
local map = process.args[2]
assert(map == nil or MAPS[map], "which map? Islands, City or Park")
local game = roblox.deserializePlace(fs.readFile("build/GrappleArena.rbxl"))
local workspace = game:GetService("Workspace")
workspace:SetAttribute("Kind", "Duel")
workspace:SetAttribute("TeamSize", size)
workspace:SetAttribute("Map", if map then MAPS[map] else "Vote")
fs.writeFile("build/GrappleDuel.rbxl", roblox.serializePlace(game))
print(`build/GrappleDuel.rbxl: {size} against {size}, {map or "a vote before every duel"}`)
