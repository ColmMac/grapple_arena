--!strict
-- The only server Script. Starts everything in two steps: init() prepares, start() begins. A part that fails does not stop the others.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Place = require(ReplicatedStorage.Shared.Place)
local DuelServers = require(script.DuelServers)
if DuelServers.reserved() then
	workspace:SetAttribute("Kind", "Pending") -- at once: nobody may see this server as the big arena
	local duel = DuelServers.read()
	workspace:SetAttribute("TeamSize", if duel then duel.size else 1)
	workspace:SetAttribute("Kind", if duel and duel.tutorial then "Tutorial" else "Duel")
end
-- Before anything reads a layout or looks for the arena
Place.apply()
if Place.isDuel() then
	local big = workspace:FindFirstChild("Arena")
	if big then
		big:Destroy()
	end
	local small = ServerStorage:FindFirstChild("DuelArena")
	if small then
		small.Name = "Arena"
		small.Parent = workspace
	end
	local islands = ServerStorage:FindFirstChild("FlagIslands") -- for the big arena only
	if islands then
		islands:Destroy()
	end
end
require(ReplicatedStorage.Shared.Net) -- makes the remotes before anything else

-- Earlier entries may be used by later ones during init
local ORDER = {
	"MeshStore",
	"DataService",
	"FighterService",
	"MovementService",
	"KnockbackService",
	"DamageService",
	"HitboxService",
	"CombatService",
	"GrappleService",
	"WeaponService",
	"CosmeticsService",
	"ArenaService",
	"SpawnService",
	"ScoreService",
	"ModeService",
	"BotService",
	"ProgressionService",
	"MonetizationService",
	"TravelService",
	"DuelService",
	"DuelQueue",
	"TutorialService",
	"MatchService",
	"DevService",
}

local parts: { { name: string, module: any } } = {}
for _, name in ORDER do
	local source = script.Services:FindFirstChild(name)
	if source then
		local ok, module = pcall(require, source)
		if ok then
			table.insert(parts, { name = name, module = module })
		else
			warn(`[Server] {name} did not load: {module}`)
		end
	else
		warn(`[Server] {name} is missing`)
	end
end

for _, step in { "init", "start" } do
	for _, part in parts do
		if part.module[step] then
			local ok, problem = pcall(part.module[step])
			if not ok then
				warn(`[Server] {part.name}.{step} failed: {problem}`)
			end
		end
	end
end
workspace:SetAttribute("ServerReady", true)
