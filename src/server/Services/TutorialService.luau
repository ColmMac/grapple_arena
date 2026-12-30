--!strict
--[[
	The first game of a new player. MatchService runs it like any other match, with the mode TUTORIAL; this module knows who still
	needs it, how far they are, and takes them to a server of their own, so that nobody else has to wait for them. Studio cannot
	do that: there it is played on the spot, by whoever is alone.

	The client says which step it has reached. It decides about nothing but the player's own lesson, so that is good enough.
	The attribute `Tutorial` of Workspace set to "Off" switches all of it off.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")
local Shared = ReplicatedStorage.Shared
local Net = require(Shared.Net)
local Place = require(Shared.Place)
local Signal = require(Shared.Util.Signal)
local Types = require(Shared.Types)
local TutorialConfig = require(Shared.TutorialConfig)

local ArenaService = require(script.Parent.ArenaService)
local BotService = require(script.Parent.BotService)
local DamageService = require(script.Parent.DamageService)
local DataService = require(script.Parent.DataService)
local DuelServers = require(script.Parent.Parent.DuelServers)
local FighterService = require(script.Parent.FighterService)
local GrappleService = require(script.Parent.GrappleService)
local ModeService = require(script.Parent.ModeService)
local MovementService = require(script.Parent.MovementService)
local SpawnService = require(script.Parent.SpawnService)
local TravelService = require(script.Parent.TravelService)

local TutorialService = {}
TutorialService.Stayed = Signal.new() -- (player): they could not be taken to a server of their own

local LOADING = 8 -- seconds to wait for a save
local RESCUE_EVERY = 0.7 -- until the player's own device knows that it was moved

local pupil: Player? = nil
local step = 1
local running = false
local hurtAt, rescuedAt = 0, 0
local finished: { [Player]: boolean } = {}
local stay: { [Player]: boolean } = {} -- plays with everybody else after all
local travelling: { [Player]: boolean } = {}

local function enabled(): boolean
	return not Place.isDuel() and workspace:GetAttribute("Tutorial") ~= "Off" and not ModeService.isForced()
end

-- Has this player never played?
function TutorialService.wanted(player: Player): boolean
	if not enabled() or finished[player] or stay[player] then
		return false
	end
	local profile = DataService.get(player)
	if Place.isTutorial() then
		return not (profile and profile.tutorial) -- the save may still be held by the server they came from
	end
	if RunService:IsStudio() and Place.map().id ~= "Islands" and not Place.votes() then
		return false -- its lessons are made for the islands, and this place file has another map only
	end
	-- without the real save nobody can say who is new
	return profile ~= nil and not profile.tutorial and (profile.saving or RunService:IsStudio())
end

-- Travelling -----------------------------------------------------------------------------------------------------------
local function giveUp(player: Player)
	travelling[player] = nil
	if player.Parent and not Place.isTutorial() then
		stay[player] = true
		TutorialService.Stayed:Fire(player)
	end
end

local function takeAway(player: Player)
	travelling[player] = true
	Net.fire(player, "Notify", { text = "Preparing your first game", style = "Info", seconds = 6 })
	local ok, code = pcall(function()
		local access, serverId = TeleportService:ReserveServer(game.PlaceId)
		DuelServers.write(serverId, { size = 1, teams = {}, parties = {}, tutorial = true })
		return access
	end)
	if ok then
		TravelService.send({ player }, code)
	else
		warn(`[Tutorial] no server: {code}`)
		giveUp(player)
	end
end

-- From a server for the tutorial to one with other people
function TutorialService.home(player: Player)
	if Place.isTutorial() and not travelling[player] then
		travelling[player] = true
		TravelService.send({ player })
	end
end

-- Somebody presses Play. True if they play somewhere else. May wait for their save.
function TutorialService.away(player: Player): boolean
	if travelling[player] then
		return true
	elseif not enabled() then
		return false
	end
	DataService.waitFor(player, LOADING)
	if not player.Parent or travelling[player] then
		return true
	end
	local wanted = TutorialService.wanted(player)
	if Place.isTutorial() then
		if not wanted then
			TutorialService.home(player)
		end
		return not wanted
	elseif wanted and not RunService:IsStudio() then
		takeAway(player)
		return true
	end
	return false
end

-- The lesson -------------------------------------------------------------------------------------------------------------
-- Fell off: back to where they last stood, instead of a ring-out
local function catch(fighter: Types.Fighter)
	local now = os.clock()
	if now - rescuedAt < RESCUE_EVERY then
		return
	end
	rescuedAt = now
	GrappleService.letGo(fighter)
	local safe = MovementService.safeSpot(fighter)
	MovementService.moveTo(fighter, if safe and ArenaService.isSafe(safe.Position) then safe else SpawnService.spot(fighter))
end

-- Health comes back by itself while nobody hits them
local function heal(dt: number)
	local fighter = if running and pupil then FighterService.ofPlayer(pupil) else nil
	if fighter and fighter.alive and os.clock() - hurtAt > TutorialConfig.HealAfter then
		local humanoid = fighter.humanoid
		if humanoid.Health > 0 and humanoid.Health < humanoid.MaxHealth then
			humanoid.Health = math.min(humanoid.Health + TutorialConfig.Heal * dt, humanoid.MaxHealth)
		end
	end
end

local function teach()
	local current = TutorialConfig.Steps[step]
	BotService.setLesson(if current then current.bots else "Away")
end

function TutorialService.begin(player: Player)
	pupil, step, running = player, 1, true
	DamageService.spare(player, catch)
	DamageService.setBotStrength(TutorialConfig.BotDamage, TutorialConfig.BotKnockback)
	teach()
end

function TutorialService.stop()
	if running then
		pupil, running = nil, false
		DamageService.setBotStrength(1, 1)
		DamageService.spare(nil)
		BotService.setLesson(nil)
	end
end

function TutorialService.active(): boolean
	return running
end

function TutorialService.pupil(): Player?
	return pupil
end

-- Has the last step been done?
function TutorialService.complete(): boolean
	return running and step > #TutorialConfig.Steps
end

local function mark(player: Player)
	DataService.update(player, function(profile)
		profile.tutorial = true
	end)
end

-- Done or skipped: from now on this player has ordinary matches
function TutorialService.finish()
	if pupil then
		finished[pupil] = true
		mark(pupil)
	end
end

-- Testing: the next match of this player is the tutorial
function TutorialService.again(player: Player)
	finished[player], stay[player] = nil, nil
	DataService.update(player, function(profile)
		profile.tutorial = false
	end)
end

function TutorialService.init()
	Net.on("TutorialStep", function(player: Player, reached: number)
		if running and player == pupil and reached == step + 1 and reached <= #TutorialConfig.Steps + 1 then
			step = reached
			teach()
		end
	end)
	DamageService.Damaged:Connect(function(victim: Types.Fighter)
		if victim.player and victim.player == pupil then
			hurtAt = os.clock()
		end
	end)
	-- the real save came after a stand-in: it has to know as well
	DataService.Loaded:Connect(function(player: Player)
		if finished[player] then
			mark(player)
		end
	end)
	TravelService.Failed:Connect(function(player: Player)
		if travelling[player] then
			giveUp(player)
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		finished[player], stay[player], travelling[player] = nil, nil, nil
	end)
end

function TutorialService.start()
	RunService.Heartbeat:Connect(heal)
end

return TutorialService
