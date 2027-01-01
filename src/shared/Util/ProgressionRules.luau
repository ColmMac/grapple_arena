--!strict
-- Pure: currency, mastery levels, challenges, what may be bought and worn. No services, no state kept here, so the tests can run it alone.
local GameConfig = require(script.Parent.Parent.GameConfig)
local Config = require(script.Parent.Parent.ProgressionConfig)

local ProgressionRules = {}

type Cosmetic = Config.Cosmetic
type Challenge = Config.Challenge

ProgressionRules.MAX_CURRENCY = 1e9

local function round(value: number): number
	return math.floor(value + 0.5)
end

-- Mastery ----------------------------------------------------------------------------------------

-- Experience from the start of a level to the next one
function ProgressionRules.xpFor(level: number): number
	return round(Config.Mastery.BaseXp * Config.Mastery.Growth ^ (level - 1))
end

-- Experience at which a level begins; level 1 begins at 0
function ProgressionRules.xpAt(level: number): number
	local total = 0
	for step = 1, level - 1 do
		total += ProgressionRules.xpFor(step)
	end
	return total
end

function ProgressionRules.level(xp: number): number
	local level, left = 1, xp
	while level < Config.Mastery.MaxLevel do
		left -= ProgressionRules.xpFor(level)
		if left < 0 then
			break
		end
		level += 1
	end
	return level
end

-- Rewards for a match ------------------------------------------------------------------------------

-- Were they there for enough of it that the result is theirs? A team that wins early has not played less of its match.
function ProgressionRules.tookPart(share: number, attended: number?): boolean
	return (attended or share) >= Config.Rewards.PlacementShare and share >= Config.Rewards.LeastShare
end

export type Line = { label: string, amount: number }
export type Played = {
	eliminations: number,
	botEliminations: number, -- of those, how many were bots
	assists: number,
	score: number,
	placement: number, -- 1 is best
	fighters: number,
	share: number, -- of a match of full length, 0 to 1
	attended: number?, -- of this match, which may have been decided early; nil: the same
	fought: boolean, -- did any damage at all; standing around is not taking part
	finished: boolean, -- false: walked out
	teamWon: boolean?, -- nil when everybody fought for themselves
}

local PLACES = { "1st place", "2nd place", "3rd place" }

function ProgressionRules.payout(played: Played): (number, { Line }, number)
	local rewards, xp = Config.Rewards, Config.Mastery
	local share = math.clamp(played.share, 0, 1)
	local bots = math.clamp(played.botEliminations, 0, played.eliminations)
	local worth = played.eliminations - bots + bots * GameConfig.Bots.RewardScale
	local keeps = if played.finished then 1 else rewards.LeaverShare
	local lines: { Line } = {}
	local function line(label: string, amount: number)
		if round(amount) > 0 then
			table.insert(lines, { label = label, amount = round(amount) })
		end
	end

	local experience = (played.eliminations * xp.XpPerElimination + played.assists * xp.XpPerAssist) * keeps
	if played.finished and played.fought then
		line("Taking part", rewards.Participation * share)
		experience += xp.XpPerMatch * share
	end
	line("Eliminations", worth * rewards.Elimination * keeps)
	line("Assists", played.assists * rewards.Assist * keeps)

	-- Placing needs points, a fair part of the match, and somebody below you. Together with `share` this makes it useless to
	-- drop in for the last minute.
	local earned = played.finished and played.score > 0 and ProgressionRules.tookPart(share, played.attended)
	local placed = earned and played.placement < played.fighters
	if played.teamWon ~= nil then
		if played.teamWon and earned then
			line("Team victory", rewards.TeamWin * share)
			experience += xp.XpPerWin * share
		end
	elseif placed and rewards.Placement[played.placement] then
		line(PLACES[played.placement], rewards.Placement[played.placement] * share)
		if played.placement == 1 then
			experience += xp.XpPerWin * share
		end
	end

	local total = 0
	for _, entry in lines do
		total += entry.amount
	end
	return total, lines, round(experience)
end

-- Challenges -----------------------------------------------------------------------------------------

function ProgressionRules.day(unix: number): number
	return math.floor(unix / 86400)
end

-- A random order that is the same on every server. Park and Miller's generator: its numbers stay small enough to be exact.
local function shuffled(count: number, seed: number): { number }
	local order: { number } = {}
	for i = 1, count do
		order[i] = i
	end
	local state = seed % 2147483646 + 1
	for i = count, 2, -1 do
		state = state * 16807 % 2147483647
		local j = 1 + state % i
		order[i], order[j] = order[j], order[i]
	end
	return order
end

-- Goes through a whole group before anything comes round again, and never shows the same one two days running
local function pick(list: { Challenge }, day: number, group: number): Challenge
	local count = #list
	local cycle, index = day // count, day % count + 1
	local order = shuffled(count, cycle * 31 + group * 7919)
	if count > 2 then
		local before = shuffled(count, (cycle - 1) * 31 + group * 7919)
		if order[1] == before[count] then
			order[1], order[2] = order[2], order[1]
		end
	end
	return list[order[index]]
end

function ProgressionRules.daily(day: number): { Challenge }
	local groups: { { Challenge } } = {}
	for _, challenge in Config.Challenges do
		groups[challenge.group] = groups[challenge.group] or {}
		table.insert(groups[challenge.group], challenge)
	end
	local today: { Challenge } = {}
	for group, members in groups do
		table.insert(today, pick(members, day, group))
	end
	return today
end

--[[
	Starts the new day's challenges if there is a new day. Returns true if anything changed.
	Two servers can disagree about the date for a moment around midnight, so it never goes back a day: that would pay twice.
]]
function ProgressionRules.rollDay(profile: any, day: number): boolean
	local saved = profile.challenges.day
	if saved == day or saved == day + 1 then
		return false
	end
	profile.challenges = { day = day, progress = {}, paid = {} }
	return true
end

-- Adds what happened in a match. Pays each finished challenge once and returns the ones finished now.
function ProgressionRules.advance(profile: any, tally: { [string]: number }): { Challenge }
	local state = profile.challenges
	local finished: { Challenge } = {}
	for _, challenge in ProgressionRules.daily(state.day) do
		local progress = math.min((state.progress[challenge.id] or 0) + math.max(tally[challenge.stat] or 0, 0), challenge.goal)
		if progress > 0 then
			state.progress[challenge.id] = progress
		end
		if progress >= challenge.goal and not state.paid[challenge.id] then
			state.paid[challenge.id] = true
			ProgressionRules.earn(profile, challenge.reward)
			table.insert(finished, challenge)
		end
	end
	return finished
end

export type ChallengeView = { id: string, text: string, progress: number, goal: number, reward: number, done: boolean }
function ProgressionRules.challengeView(profile: any): { ChallengeView }
	local views: { ChallengeView } = {}
	for _, challenge in ProgressionRules.daily(profile.challenges.day) do
		table.insert(views, {
			id = challenge.id,
			text = challenge.text,
			progress = math.floor(math.min(profile.challenges.progress[challenge.id] or 0, challenge.goal)),
			goal = challenge.goal,
			reward = challenge.reward,
			done = profile.challenges.paid[challenge.id] == true,
		})
	end
	return views
end

-- Currency and cosmetics --------------------------------------------------------------------------------

function ProgressionRules.earn(profile: any, amount: number)
	profile.currency = math.clamp(profile.currency + amount, 0, ProgressionRules.MAX_CURRENCY)
end

local function mastered(profile: any, cosmetic: Cosmetic): boolean
	local needs = cosmetic.mastery
	local mastery = needs and profile.mastery[needs.weapon]
	return needs ~= nil and mastery ~= nil and ProgressionRules.level(mastery.xp) >= needs.level
end

function ProgressionRules.owns(profile: any, id: string): boolean
	local cosmetic = Config.Cosmetics[id]
	return cosmetic ~= nil and (profile.owned[id] == true or mastered(profile, cosmetic))
end

-- Marks everything the mastery levels have unlocked as owned. Returns what is new.
function ProgressionRules.unlock(profile: any): { Cosmetic }
	local new: { Cosmetic } = {}
	for _, id in Config.CosmeticOrder do
		local cosmetic = Config.Cosmetics[id]
		if not profile.owned[id] and mastered(profile, cosmetic) then
			profile.owned[id] = true
			table.insert(new, cosmetic)
		end
	end
	return new
end

-- Checks only. The reason is shown to the player.
function ProgressionRules.canBuy(profile: any, id: string): (boolean, string?)
	local cosmetic = Config.Cosmetics[id]
	if not cosmetic then
		return false, "That is not in the shop"
	elseif ProgressionRules.owns(profile, id) then
		return false, "You already have this"
	elseif not cosmetic.price then
		return false, if cosmetic.mastery then `Reach level {cosmetic.mastery.level} to unlock this` else "This cannot be bought"
	elseif profile.currency < cosmetic.price then
		return false, `You need {cosmetic.price - profile.currency} more {Config.CurrencyName}`
	end
	return true, nil
end

function ProgressionRules.buy(profile: any, id: string): (boolean, string?)
	local ok, reason = ProgressionRules.canBuy(profile, id)
	if ok then
		profile.currency -= Config.Cosmetics[id].price or 0
		profile.owned[id] = true
	end
	return ok, reason
end

function ProgressionRules.equip(profile: any, id: string, on: boolean): (boolean, string?)
	local cosmetic = Config.Cosmetics[id]
	if not cosmetic then
		return false, "That does not exist"
	end
	local slot = Config.slotOf(cosmetic)
	if not on then
		if profile.equipped[slot] == id then
			profile.equipped[slot] = nil
		end
		return true, nil
	elseif not ProgressionRules.owns(profile, id) then
		return false, "You do not have this yet"
	end
	profile.equipped[slot] = id
	return true, nil
end

-- What is worn in a slot, if it really belongs to the player
function ProgressionRules.worn(profile: any, slot: string): string?
	local id = profile.equipped[slot]
	local cosmetic = if id then Config.Cosmetics[id] else nil
	if cosmetic and Config.slotOf(cosmetic) == slot and ProgressionRules.owns(profile, id) then
		return id
	end
	return nil
end

return ProgressionRules
