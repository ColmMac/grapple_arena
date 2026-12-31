--[[ lune run tools/map_place [City|Park|Islands]
	Turns build/GrappleArena.rbxl into build/GrappleCity.rbxl (or GrapplePark.rbxl, GrappleIslands.rbxl): the same game, but its server always has that map.
	It holds no vote. In GrappleArena.rbxl itself people vote before every match.
]]
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local map = process.args[1] or "City"
assert(table.find({ "City", "Park", "Islands" }, map), "which map? City, Park or Islands")
local game = roblox.deserializePlace(fs.readFile("build/GrappleArena.rbxl"))
game:GetService("Workspace"):SetAttribute("Map", map)
fs.writeFile(`build/Grapple{map}.rbxl`, roblox.serializePlace(game))
print(`build/Grapple{map}.rbxl: always {map}`)
