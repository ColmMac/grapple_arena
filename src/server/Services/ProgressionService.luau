--!strict
-- Pays players after a match: Shards, weapon mastery, challenges, unlocks and lifetime stats. Rules: Util/ProgressionRules.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Shared
local ProgressionRules = require(Shared.Util.ProgressionRules)
local Types = require(Shared.Types)
local WeaponConfig = require(Shared.WeaponConfig)

local DamageService = require(script.Parent.DamageService)
local DataService = require(script.Parent.DataService)
local ScoreService = require(script.Parent.ScoreService)

local ProgressionService = {}

--[[
	What each player did in the running match, for things the scoreboard does not show. The keys are also what
	ProgressionConfig.Challenges can ask for: damage, botEliminations, a weapon's id (eliminations with it), and, added when the
	match ends, eliminations, ringOuts, assists, streaks, multiKills, matches, wins and topThree.
]]
type Tally = { [string]: number }
type Mine =
	{ placement: number, currency: number, breakdown: { { label: string, amount: number } }, masteryXp: number, unlocked: { string } }

local tallies: { [number]: Tally } = {}
local paid: { [number]: boolean } = {} -- rewards come once per match, whatever happens
local KINDS = {
	Skin = "skin",
	Trail = "trail",
	ElimEffect = "elimination effect",
	Title = "title",
	Inspect = "inspect style",
	Badge = "badge",
}

local function add(id: number, stat: string, amount: number)
	local tally = tallies[id]
	if not tally then
		tally = {}
		tallies[id] = tally
	end
	tally[stat] = (tally[stat] or 0) + amount
end

-- A new match: forget the last one
function ProgressionService.begin()
	table.clear(tallies)
	table.clear(paid)
end

local function pay(
	player: Player?,
	row: Types.ScoreRow,
	placement: number,
	fighters: number,
	share: number,
	attended: number,
	finished: boolean,
	teamWon: boolean?
): Mine?
	if not player or paid[row.id] then
		return nil
	end
	local mine: Mine? = nil
	DataService.update(player, function(profile)
		paid[row.id] = true
		local kept = ScoreService.row(row.id)
		local tally: Tally = table.clone(tallies[row.id] or {})
		local currency, breakdown, xp = ProgressionRules.payout({
			eliminations = row.eliminations,
			botEliminations = tally.botEliminations or 0,
			assists = row.assists,
			score = row.score,
			placement = placement,
			fighters = fighters,
			share = share,
			attended = attended,
			fought = (tally.damage or 0) > 0 or row.eliminations > 0,
			finished = finished,
			teamWon = teamWon,
		})
		ProgressionRules.earn(profile, currency)
		if row.weapon and profile.mastery[row.weapon] then
			profile.mastery[row.weapon].xp += xp
		end

		local whole = finished and (tally.damage or 0) > 0 and ProgressionRules.tookPart(share, attended)
		local placed = whole and row.score > 0 and placement < fighters
		tally.eliminations, tally.ringOuts, tally.assists = row.eliminations, row.ringOuts, row.assists
		tally.streaks, tally.multiKills = if kept then kept.streaks else 0, if kept then kept.multiKills else 0
		tally.matches = if whole then 1 else 0
		local won = if teamWon ~= nil then teamWon and whole and row.score > 0 else placed and placement == 1
		tally.wins = if won then 1 else 0
		tally.topThree = if placed and placement <= 3 then 1 else 0
		for _, challenge in ProgressionRules.advance(profile, tally) do
			currency += challenge.reward
			table.insert(breakdown, { label = `Challenge: {challenge.text}`, amount = challenge.reward })
		end

		local stats = profile.stats
		for _, stat in { "matches", "wins", "eliminations", "ringOuts", "assists" } do
			stats[stat] += tally[stat]
		end
		stats.deaths += row.deaths
		stats.damage += math.floor(tally.damage or 0)
		stats.bestStreak = math.max(stats.bestStreak, if kept then kept.bestStreak else 0)

		local unlocked: { string } = {}
		for _, cosmetic in ProgressionRules.unlock(profile) do
			table.insert(unlocked, `{cosmetic.name} ({KINDS[cosmetic.kind]})`)
		end
		mine = { placement = placement, currency = currency, breakdown = breakdown, masteryXp = xp, unlocked = unlocked }
	end)
	return mine
end

-- Pays everyone after a match. Returns Types.Results.mine by id.
-- share: how much of a match of full length each id played, 0 to 1. length: how much of one this match was.
function ProgressionService.award(
	rows: { Types.ScoreRow },
	share: { [number]: number },
	length: number,
	teams: boolean?,
	winnerTeam: number?
): { [number]: any }
	local results: { [number]: any } = {}
	for placement, row in rows do
		local player = if row.isBot then nil else Players:GetPlayerByUserId(row.id)
		local played = share[row.id] or 0
		results[row.id] = pay(
			player,
			row,
			placement,
			#rows,
			played,
			if length > 0 then math.min(played / length, 1) else 0,
			true,
			if teams then winnerTeam ~= nil and row.team == winnerTeam else nil
		)
	end
	return results
end

-- Somebody who walked out: part of what the fighting earned, nothing for taking part or placing. Returns the Shards paid.
function ProgressionService.leave(player: Player, row: Types.ScoreRow, share: number): number
	local mine = pay(player, row, math.huge, 0, share, 0, false)
	return if mine then mine.currency else 0
end

function ProgressionService.init()
	-- damage and eliminations only happen while a match is active, so there is nothing to switch on or off here
	DamageService.Damaged:Connect(function(_victim: Types.Fighter, from: Types.Fighter?, dealt: number)
		if from and from.player then
			add(from.id, "damage", dealt)
		end
	end)
	DamageService.Eliminated:Connect(function(elimination: DamageService.Elimination)
		local killer = elimination.killer
		if killer and killer.player and killer ~= elimination.victim then
			if not elimination.victim.player then
				add(killer.id, "botEliminations", 1)
			end
			local weapon = elimination.weapon or killer.weapon
			if WeaponConfig.Weapons[weapon] then
				add(killer.id, weapon, 1)
			end
		end
	end)
end

function ProgressionService.start()
	-- somebody who stays past midnight gets the new challenges without leaving
	task.spawn(function()
		while true do
			task.wait(30)
			local day = ProgressionRules.day(os.time())
			for _, player in Players:GetPlayers() do
				local profile = DataService.get(player)
				if profile and profile.challenges.day < day then
					DataService.update(player, function(current)
						ProgressionRules.rollDay(current, day)
					end)
				end
			end
		end
	end)
end

return ProgressionService
