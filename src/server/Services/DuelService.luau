--!strict
--[[
	The side of a duel that is not fighting: who was matched with whom, the ratings, the votes for a rematch and the way home.
	MatchService asks; nothing here changes a match. On the server of the big arena all of it stays idle.
	`live` is a real duel server. The place made by tools/duel_place is not: nobody can be sent anywhere from Studio.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Shared
local DuelRules = require(Shared.Util.DuelRules)
local Ranks = require(Shared.Util.Ranks)
local Net = require(Shared.Net)
local Place = require(Shared.Place)
local Types = require(Shared.Types)

local DataService = require(script.Parent.DataService)
local DuelServers = require(script.Parent.Parent.DuelServers)
local TravelService = require(script.Parent.TravelService)

local DuelService = {}
DuelService.botsCount = false -- only DevService changes this, to try the ranks alone in Studio

type Rated = { [number]: { player: Player?, team: number, rating: number } }
local rated: Rated? = nil -- the running duel, if it counts
local size = "1"
local voters: { [Player]: boolean } = {} -- true: wants another
local open = false

function DuelService.live(): boolean
	return Place.isDuel() and DuelServers.reserved()
end

-- Is everybody here who was matched for this duel?
function DuelService.complete(): boolean
	local duel = DuelServers.current
	if not DuelService.live() or not duel then
		return false
	end
	for id in duel.teams do
		if not Players:GetPlayerByUserId(tonumber(id) or 0) then
			return false
		end
	end
	return true
end

function DuelService.teamOf(id: number): number?
	local duel = DuelServers.current
	return if DuelService.live() and duel then duel.teams[tostring(id)] else nil
end

-- Ratings ------------------------------------------------------------------------------------------------------------
local function record(player: Player): any
	local profile = DataService.get(player)
	return if profile then profile.duels[size] else nil
end

-- A duel begins. It counts if there is a person in every place.
function DuelService.begin(participants: { Types.Participant })
	rated = nil
	if not Place.isDuel() then
		return
	end
	size = tostring(Place.teamSize())
	local list: Rated, count = {}, 0
	for _, who in participants do
		if who.team and (who.player or DuelService.botsCount) then
			local own = if who.player then record(who.player) else nil
			list[who.id] = { player = who.player, team = who.team, rating = if own then own.rating else DuelRules.Start }
			count += 1
		end
	end
	if count == Place.teamSize() * 2 then
		rated = list
	end
end

-- performance: see DuelRules.performance
local function settle(id: number, score: number, performance: number): Types.DuelResult?
	local list = rated
	local own = if list then list[id] else nil
	local player = if own then own.player else nil
	if not list or not own or not player then
		return nil
	end
	local sum, count = 0, 0
	for _, other in list do
		if other.team ~= own.team then
			sum += other.rating
			count += 1
		end
	end
	local result
	DataService.update(player, function(profile)
		local mine = profile.duels[size]
		local before = mine.wins + mine.losses
		local change = DuelRules.change(mine.rating, sum / math.max(count, 1), score, before, performance)
		mine.rating += change
		mine.wins += if score == 1 then 1 else 0
		mine.losses += if score == 0 then 1 else 0
		local games = mine.wins + mine.losses
		result = {
			rating = mine.rating,
			change = change,
			games = games,
			placed = before < Ranks.Placements and games >= Ranks.Placements,
		}
	end)
	return result
end

local settled: { [number]: boolean } = {}

-- Somebody walked out of a duel that was not decided: that is a loss
function DuelService.left(id: number)
	if rated and rated[id] and not settled[id] then
		settled[id] = true
		settle(id, 0, -1)
	end
end

-- The duel is over. Returns what it did to everybody's rating; empty if it did not count.
function DuelService.finish(winner: number?, rows: { Types.ScoreRow }): { [number]: Types.DuelResult }
	local out = {}
	local scores: { [number]: number }, everybody = {}, {}
	for _, row in rows do
		scores[row.id] = row.score
	end
	for id in rated or {} :: Rated do
		table.insert(everybody, id)
	end
	for id, own in rated or {} :: Rated do
		if not settled[id] then
			local score = if not winner then 0.5 elseif own.team == winner then 1 else 0
			local result = settle(id, score, DuelRules.performance(scores, everybody, id))
			if result then
				out[id] = result
			end
		end
	end
	rated = nil
	table.clear(settled)
	return out
end

-- Another one? ---------------------------------------------------------------------------------------------------------------
local function count(): (number, number, boolean)
	local yes, all, gone = 0, 0, false
	for player, wants in voters do
		all += 1
		yes += if wants then 1 else 0
		gone = gone or player.Parent == nil
	end
	return yes, all, gone
end

local function tell()
	local yes, all, gone = count()
	for player, wants in voters do
		if player.Parent then
			Net.fire(player, "RematchVotes", { open = open and not gone, yes = yes, all = all, mine = wants } :: Types.RematchInfo)
		end
	end
end

function DuelService.openVote(players: { Player })
	table.clear(voters)
	for _, player in players do
		voters[player] = false
	end
	open = true
	tell()
end

-- Has everybody asked for a rematch?
function DuelService.agreed(): boolean
	local yes, all, gone = count()
	return open and all > 0 and yes == all and not gone
end

function DuelService.closeVote(): boolean
	local result = DuelService.agreed()
	open = false
	tell()
	table.clear(voters)
	return result
end

-- Somebody goes back to the menu, or away: there will be no rematch
function DuelService.declined(player: Player)
	if open and voters[player] ~= nil then
		open = false
		tell()
	end
end

-- Back to the big arena, those of one team together. asked: they pressed a button for it and want to hear why nothing happens
function DuelService.home(players: { Player }, asked: boolean?)
	if not DuelService.live() then
		if asked and Place.isDuel() then
			for _, player in players do
				Net.fire(player, "Notify", {
					text = "Studio cannot teleport you",
					style = "Info",
					detail = "Open build/GrappleArena.rbxl for the other modes",
					seconds = 5,
				})
			end
		end
		return
	end
	local teams: { [number]: { Player } } = {}
	for _, player in players do
		local team = DuelService.teamOf(player.UserId) or 1
		teams[team] = teams[team] or {}
		table.insert(teams[team], player)
	end
	local duel = DuelServers.current
	for _, team in teams do
		-- a party stays one: DuelQueue on the other side forms it again if all of them say the same
		local parties: { [string]: { Player } } = {}
		for _, player in team do
			local key = (if duel then duel.parties[tostring(player.UserId)] else nil) or tostring(player.UserId)
			parties[key] = parties[key] or {}
			table.insert(parties[key], player)
		end
		for _, party in parties do
			local ids = {}
			for _, player in party do
				table.insert(ids, player.UserId)
			end
			TravelService.send(party, nil, if #ids > 1 then ids else nil)
		end
	end
end

function DuelService.init()
	Net.on("Rematch", function(player: Player)
		if open and voters[player] == false then
			voters[player] = true
			tell()
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		DuelService.declined(player)
	end)
end

return DuelService
