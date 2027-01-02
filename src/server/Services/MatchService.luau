--!strict
--[[
	Runs the match: Waiting -> MapVote -> WeaponSelect -> Countdown -> Active -> Ending -> Results -> MapVote ...
	Where nobody can choose the map (duels, a place file with a map of its own) there is an Intermission instead of the vote.

	One thread goes through the phases and is the only one that changes them. Everything else (joining, leaving, choosing a
	weapon, being eliminated) only edits the entries below, which the thread looks at ten times a second. So it does not matter
	when somebody leaves, and an error inside a phase ends that match, never the game.

	On a public server this goes on by itself (see `nonstop`): people press Play and drop into what is running, and when they
	leave it runs on without them. Duels and the tutorial only play when somebody is there.

	What a player is told can differ from the server's phase (see `info`): somebody who joins a running match sees
	"WeaponSelect" with a clock of their own until they have chosen, and somebody who signed up too late for this one sees
	"Intermission" until the next begins.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Shared = ReplicatedStorage.Shared
local GameConfig = require(Shared.GameConfig)
local MapConfig = require(Shared.MapConfig)
local ModeConfig = require(Shared.ModeConfig)
local Net = require(Shared.Net)
local Place = require(Shared.Place)
local ProgressionConfig = require(Shared.ProgressionConfig)
local Signal = require(Shared.Util.Signal)
local TutorialConfig = require(Shared.TutorialConfig)
local Types = require(Shared.Types)
local WeaponConfig = require(Shared.WeaponConfig)

local ArenaService = require(script.Parent.ArenaService)
local BotService = require(script.Parent.BotService)
local CombatService = require(script.Parent.CombatService)
local DamageService = require(script.Parent.DamageService)
local DataService = require(script.Parent.DataService)
local DuelService = require(script.Parent.DuelService)
local FighterService = require(script.Parent.FighterService)
local ModeService = require(script.Parent.ModeService)
local ProgressionService = require(script.Parent.ProgressionService)
local ScoreService = require(script.Parent.ScoreService)
local SpawnService = require(script.Parent.SpawnService)
local TutorialService = require(script.Parent.TutorialService)

local MatchService = {}
MatchService.PhaseChanged = Signal.new() -- (phase)

local Match, Bots = GameConfig.Match, GameConfig.Bots
local TICK = 0.1
local BOT_IDS = 1000 -- taken off a bot's id: Studio numbers its test players -1, -2, ... just as BotService does
local LOST_AFTER = 1 -- seconds without a living fighter before the match looks into it

-- Somebody signed up: a person who pressed Play, or a bot filling a place
type Entry = {
	who: Types.Participant,
	out: boolean, -- eliminated in this round of a duel
	fielded: boolean, -- takes part in the match that is running
	pickBy: number?, -- joined a running match and is still choosing a weapon, until this time
	since: number?, -- playing the active phase since then
	played: number, -- seconds of it before that, if they left and came back
	spawning: boolean,
	ticket: number, -- a new one cancels the spawn that was planned before
	lostAt: number?, -- when the fighter went missing
	nextWeapon: Types.WeaponId?, -- chosen during the match, for the next time they come back
	held: { [string]: number }, -- seconds of this match with each weapon
	heldSince: number,
}
-- Walked out of the running match but still on the server: paid at the end, unless they come back first
type Gone = { player: Player, row: Types.ScoreRow, played: number }

local phase: Types.MatchPhase = "Waiting"
local endsAt: number? = nil
local matchId = 0
local skipping = false
local overtime = false -- the clock has run out once already
local fought = 0 -- seconds this match has been active, all rounds of a duel together
local outcome: Types.Outcome? = nil -- of the match that is over, until the next one
local filling = false -- bots may take empty places
local entries: { [number]: Entry } = {}
local order: { Entry } = {} -- in the order they joined
local gone: { [number]: Gone } = {}
local preferred: { [number]: Types.WeaponId } = {} -- last weapon looked at, for people who have not signed up yet
local ballots: { [number]: string } = {} -- who wants which map
local places: { [number]: number } = {} -- where everybody came, by id
local elected: string? = nil -- by the vote, once it is over
local random = Random.new()

local function now(): number
	return workspace:GetServerTimeNow()
end

-- Calls into another system. A failure there is reported and goes no further.
local function safely(what: string, job: (...any) -> ...any, ...: any): (boolean, any)
	local ok, result = xpcall(job, function(problem)
		return debug.traceback(tostring(problem), 2)
	end, ...)
	if not ok then
		warn(`[Match] {what} failed: {result}`)
		return false, nil
	end
	return true, result
end

local function people(): number
	local count = 0
	for _, entry in order do
		if not entry.who.isBot then
			count += 1
		end
	end
	return count
end

-- The only one signed up, if this is their first game
local function learner(): Player?
	if not (Place.isTutorial() or RunService:IsStudio()) then
		return nil -- in the live game it has a server of its own
	end
	local found: Player? = nil
	for _, entry in order do
		local player = entry.who.player
		if player and found then
			return nil
		end
		found = player or found
	end
	return if found and TutorialService.wanted(found) then found else nil
end

-- Does this server play on whether or not somebody has signed up?
local function nonstop(): boolean
	return Bots.Enabled and Bots.KeepPlaying and not Place.isDuel() and not Place.isTutorial()
end

-- In Studio the tutorial is played on the spot, so the match that is running gives way to somebody who needs it
local function lessonWaits(): boolean
	return nonstop() and not TutorialService.active() and learner() ~= nil
end

-- Taking part in the running match, people still choosing a weapon included
local function inField(onlyPeople: boolean): number
	local count = 0
	for _, entry in order do
		if (entry.fielded or entry.pickBy) and not (onlyPeople and entry.who.isBot) then
			count += 1
		end
	end
	return count
end

-- Is there no reason to go on with the match that is running?
local function deserted(): boolean
	return inField(true) == 0 and (not nonstop() or TutorialService.active() or lessonWaits())
end

local function fighting(): boolean
	return phase == "Countdown" or phase == "Active"
end

-- From the countdown to the end of the results, the match belongs to those who were in it
local function underWay(): boolean
	return fighting() or phase == "Ending" or phase == "Results"
end

-- Between matches, while people can still come and go freely
local function gathering(): boolean
	return phase == "Intermission" or phase == "MapVote" or phase == "WeaponSelect"
end

-- Telling clients ----------------------------------------------------------------------------------------------

local function nextMatchAt(): number?
	if not endsAt then
		return nil
	end
	local after = endsAt + (if Place.votes() then Match.MapVote + Match.MapShow else Match.Intermission)
	if inField(true) == 0 then -- nobody looks at the results then, see `round`
		after += if phase == "Countdown" then Match.Duration else 0
	elseif phase ~= "Results" then
		after += Match.Results
		if phase ~= "Ending" then
			after += Match.Ending
			if phase ~= "Active" then
				after += Match.Duration
			end
		end
	end
	return after
end

function MatchService.info(player: Player): Types.MatchInfo
	local entry = entries[player.UserId]
	local info: Types.MatchInfo = {
		phase = phase,
		endsAt = endsAt,
		joined = if underWay() then inField(false) else #order,
		needed = if Bots.Enabled then Bots.FillTo else Match.MinPlayers,
		inMatch = entry ~= nil,
		matchId = matchId,
		mode = if phase == "Waiting" then nil else ModeService.current().id,
	}
	if phase == "MapVote" then
		local counts: { [string]: number } = {}
		for _, map in ballots do
			counts[map] = (counts[map] or 0) + 1
		end
		info.vote = { counts = counts, mine = ballots[player.UserId], winner = elected }
	end
	if entry and entry.fielded and outcome then
		local mine = table.clone(outcome)
		mine.team = if outcome.scores then entry.who.team else nil
		mine.place = places[entry.who.id]
		info.outcome = mine
	end
	if entry and not entry.fielded and underWay() then
		if entry.pickBy then
			info.phase, info.endsAt = "WeaponSelect", entry.pickBy
		else
			info.phase, info.endsAt = "Intermission", nextMatchAt()
			info.joined = people()
			info.mode = nil -- not picked yet
		end
	end
	return info
end

local function broadcast()
	for _, player in Players:GetPlayers() do
		Net.fire(player, "Match", MatchService.info(player))
	end
end

local function notify(player: Player, text: string, style: string, detail: string?)
	Net.fire(player, "Notify", { text = text, style = style, detail = detail })
end

local function setPhase(new: Types.MatchPhase, seconds: number?)
	phase = new
	endsAt = if seconds then now() + seconds else nil
	skipping = false
	broadcast()
	MatchService.PhaseChanged:Fire(new)
end

-- Weapons --------------------------------------------------------------------------------------------------------

-- Their weapon from now on, also the next time they join
local function remember(player: Player, weapon: Types.WeaponId)
	local profile = DataService.get(player)
	if profile and profile.lastWeapon ~= weapon then
		DataService.update(player, function(current)
			current.lastWeapon = weapon
		end)
	end
end

-- What they chose or had highlighted, else what they used last, else anything
local function settleWeapon(who: Types.Participant)
	local profile = if who.player then DataService.get(who.player) else nil
	if not who.weapon and profile then
		who.weapon = profile.lastWeapon
	end
	who.weapon = who.weapon or WeaponConfig.Order[random:NextInteger(1, #WeaponConfig.Order)]
	who.confirmed = true
	if who.player then
		remember(who.player, who.weapon)
	end
end

-- Another weapon from this moment on, in the table as well
local function rearm(entry: Entry, weapon: Types.WeaponId)
	local time = now()
	local old = entry.who.weapon
	if old then
		entry.held[old] = (entry.held[old] or 0) + time - entry.heldSince
	end
	entry.heldSince, entry.nextWeapon = time, nil
	entry.who.weapon = weapon
	ScoreService.setWeapon(entry.who.id, weapon)
end

-- At the end everything that is paid for a weapon goes to the one they fought with longest, not to the last one they took
local function mainWeapon(entry: Entry)
	local last = entry.who.weapon
	if not last or next(entry.held) == nil then
		return
	end
	rearm(entry, last) -- adds up the time until now
	local best: string = last
	for weapon, seconds in entry.held do
		if seconds > entry.held[best] then
			best = weapon
		end
	end
	ScoreService.setWeapon(entry.who.id, best :: Types.WeaponId)
end

-- Spawning ---------------------------------------------------------------------------------------------------------
local function planSpawn(entry: Entry, delay: number)
	entry.ticket += 1
	entry.spawning = true
	entry.lostAt = nil
	local ticket, match = entry.ticket, matchId
	local function valid(): boolean
		return entries[entry.who.id] == entry and entry.ticket == ticket and entry.fielded and matchId == match and fighting()
	end
	task.delay(delay, function()
		if valid() then
			if entry.nextWeapon then
				rearm(entry, entry.nextWeapon)
			end
			safely(`spawning {entry.who.name}`, SpawnService.spawn, entry.who)
			-- the match may have ended, or the player left, while the character was loading
			if not valid() and entry.ticket == ticket then
				SpawnService.despawn(entry.who.id)
			end
		end
		if entry.ticket == ticket then
			entry.spawning = false
		end
	end)
end

--[[
	Everybody in the match has a living fighter or is about to get one. Normally that follows from eliminations; this catches
	the rest: a character that failed to load, was reset from the menu, or was destroyed by something nobody thought of.
]]
local function lookAfter(entry: Entry, time: number)
	if entry.spawning or entry.out then
		return
	end
	local fighter = FighterService.get(entry.who.id)
	if fighter and fighter.alive and fighter.model:IsDescendantOf(workspace) and fighter.humanoid.Health > 0 then
		entry.lostAt = nil
	elseif not entry.lostAt then
		entry.lostAt = time
	elseif time - entry.lostAt >= LOST_AFTER then
		if fighter and fighter.alive then
			safely("eliminating a lost fighter", DamageService.eliminate, fighter, "Health")
		end
		if not entry.spawning and not entry.out then
			planSpawn(entry, 0)
		end
	end
end

-- Puts somebody into the match that is starting or running
local function field(entry: Entry)
	settleWeapon(entry.who)
	entry.nextWeapon, entry.heldSince = nil, now()
	entry.fielded, entry.out = true, false
	entry.pickBy = nil
	entry.since = if phase == "Active" then now() else nil
	planSpawn(entry, 0)
end

-- Bots and places -----------------------------------------------------------------------------------------------------
local function remove(entry: Entry)
	local id = entry.who.id
	entries[id] = nil
	local at = table.find(order, entry)
	if at then
		table.remove(order, at)
	end
	entry.ticket += 1 -- cancels a planned spawn
	safely("clearing the arena", SpawnService.despawn, id)
end

-- The bot that will be missed least, of one team if that matters
local function dropBot(team: number?): boolean
	local worst: Entry? = nil
	local worstScore = math.huge
	for _, entry in order do
		if entry.who.isBot and (not team or entry.who.team == team) then
			local row = if fighting() then ScoreService.row(entry.who.id) else nil
			local score = if row then row.score else 0
			if score <= worstScore then
				worst, worstScore = entry, score
			end
		end
	end
	if worst then
		if fighting() then
			ScoreService.leave(worst.who.id)
		end
		remove(worst)
	end
	return worst ~= nil
end

local function newEntry(who: Types.Participant): Entry
	local entry: Entry = {
		who = who,
		out = false,
		fielded = false,
		pickBy = nil,
		since = nil,
		played = 0,
		spawning = false,
		ticket = 0,
		lostAt = nil,
		nextWeapon = nil,
		held = {},
		heldSince = 0,
	}
	entries[who.id] = entry
	table.insert(order, entry)
	return entry
end

local function newBot(): Entry?
	local ok, who = safely("making a bot", BotService.newParticipant)
	if not ok then
		return nil
	end
	who.id -= BOT_IDS
	local entry = newEntry(who)
	safely("preparing a bot", SpawnService.prepare, who)
	return entry
end

-- Between matches: as many bots as there are places to fill, and no more
local function balanceBots()
	local humans = people()
	local wanted = 0
	if Bots.Enabled and filling and (humans > 0 or nonstop()) then
		wanted = math.clamp(Bots.FillTo - humans, 0, math.max(Match.MaxPlayers - humans, 0))
		if ModeService.current().teams and (humans + wanted) % 2 == 1 and humans + wanted < Match.MaxPlayers then
			wanted += 1 -- two teams of the same size
		end
	end
	if TutorialService.active() then
		wanted = if humans > 0 then TutorialConfig.Bots else 0
	end
	local have = #order - humans
	while have > wanted and dropBot() do
		have -= 1
	end
	while have < wanted do
		if not newBot() then
			break
		end
		have += 1
	end
end

-- Teams ------------------------------------------------------------------------------------------------------------------
-- Everybody in each team, and how many of them are people
local function sizes(): ({ number }, { number })
	local all, persons = { 0, 0 }, { 0, 0 }
	for _, entry in order do
		local team = entry.who.team
		if team and entry.fielded then
			all[team] += 1
			persons[team] += if entry.who.isBot then 0 else 1
		end
	end
	return all, persons
end

-- For a new match: people are spread evenly by chance, then bots make up the numbers
local function makeTeams()
	local teams = ModeService.current().teams
	local persons: { Entry }, bots: { Entry } = {}, {}
	for _, entry in order do
		entry.who.team = nil
		table.insert(if entry.who.isBot then bots else persons, entry)
	end
	if not teams then
		return
	end
	random:Shuffle(persons)
	local first = random:NextInteger(0, 1)
	local count = { 0, 0 }
	local function place(entry: Entry, wanted: number?)
		local team = wanted or (if count[1] == count[2] then first + 1 elseif count[1] < count[2] then 1 else 2)
		entry.who.team = team
		count[team] += 1
	end
	local rest = {}
	for _, entry in persons do
		local wanted = DuelService.teamOf(entry.who.id) -- a duel is matched before anybody arrives
		if wanted then
			place(entry, wanted)
		else
			table.insert(rest, entry)
		end
	end
	for _, list in { rest, bots } do
		for _, entry in list do
			place(entry)
		end
	end
end

-- Somebody comes into a running team match: into the smaller team, or in place of a bot
local function joinTeam(entry: Entry)
	if not ModeService.current().teams then
		entry.who.team = nil
		return
	end
	local all, persons = sizes()
	if all[1] ~= all[2] then
		entry.who.team = if all[1] < all[2] then 1 else 2
		return
	end
	local team = if persons[1] <= persons[2] then 1 else 2
	dropBot(team)
	entry.who.team = team
end

-- Somebody new comes into a match without teams when it has become too empty. Not the same moment, that would look odd.
local FOLLOW = NumberRange.new(2, 7)
local function topUp()
	local match = matchId
	task.delay(random:NextNumber(FOLLOW.Min, FOLLOW.Max), function()
		if matchId == match and fighting() and nonstop() and not TutorialService.active() and inField(false) < Bots.FillTo then
			local entry = newBot()
			if entry then
				ScoreService.join(entry.who)
				field(entry)
				broadcast()
			end
		end
	end)
end

-- Somebody left a running match: a bot takes over
local function fillTeams()
	if not ModeService.current().teams then
		topUp()
		return
	end
	if not (Bots.Enabled and fighting() and (people() > 0 or nonstop())) then
		return
	end
	local all = sizes()
	if all[1] ~= all[2] and all[1] + all[2] < Match.MaxPlayers then
		local entry = newBot()
		if entry then
			entry.who.team = if all[1] < all[2] then 1 else 2
			ScoreService.join(entry.who)
			field(entry)
		end
	end
end

-- Joining and leaving ------------------------------------------------------------------------------------------------------
local function join(player: Player)
	local id = player.UserId
	-- (away may wait, so it comes before everything is looked at)
	if (not entries[id] and TutorialService.away(player)) or entries[id] or not player.Parent then
		broadcast()
		return
	end
	if people() >= Match.MaxPlayers then
		notify(player, "The arena is full", "Bad", "Try again in a moment")
		return
	end
	local entry =
		newEntry({ id = id, name = player.DisplayName, player = player, isBot = false, weapon = preferred[id], confirmed = false })

	if fighting() then
		local left = if overtime then 0 elseif phase == "Active" and endsAt then endsAt - now() else math.huge
		local rounds = ModeService.current().rounds
		if
			not rounds
			and not TutorialService.active()
			and not lessonWaits()
			and left >= Match.JoinUntilLeft
			and (inField(false) < Match.MaxPlayers or dropBot())
		then
			entry.pickBy = now() + Match.WeaponSelect
			local before = gone[id]
			if before then
				entry.played = before.played
				gone[id] = nil
			end
		elseif not lessonWaits() then
			notify(
				player,
				"You are in the next match",
				"Info",
				if rounds
					then "A duel is running"
					elseif TutorialService.active() then "A tutorial is running"
					else "This one is nearly over"
			)
		end
	elseif gathering() then
		balanceBots()
	end
	broadcast()
end

local function playedShare(entry: Entry): number
	local seconds = entry.played + (if entry.since then now() - entry.since else 0)
	return math.clamp(seconds / Match.Duration, 0, 1)
end

local function payLeaver(left: Gone): number
	local _, amount = safely("paying a leaver", ProgressionService.leave, left.player, left.row, left.played / Match.Duration)
	return amount or 0
end

-- offServer: the player is not just back in the menu but gone from the server
local function leave(id: number, offServer: boolean)
	local entry = entries[id]
	local before = gone[id]
	if before and offServer then
		gone[id] = nil
		payLeaver(before)
	end
	if not entry then
		return
	end
	if entry.fielded and phase == "Active" then
		-- walking out does not save anybody from being eliminated: whoever hit them last gets the point
		local fighter = FighterService.get(id)
		if fighter and fighter.alive then
			safely("a fighter leaving", DamageService.eliminate, fighter, "Left")
		end
		mainWeapon(entry)
		local row = ScoreService.row(id)
		if row and entry.who.player and not TutorialService.active() then -- or it could be left and played again for Shards
			local left: Gone = { player = entry.who.player, row = row, played = playedShare(entry) * Match.Duration }
			if offServer then
				payLeaver(left)
			else
				gone[id] = left
			end
		end
	end
	if entry.fielded and fighting() then
		ScoreService.leave(id)
		if not ModeService.decided() then
			DuelService.left(id)
		end
	end
	if entry.who.player then
		DuelService.declined(entry.who.player)
	end
	remove(entry)
	if entry.fielded and not entry.who.isBot then
		local team = entry.who.team
		if not (team and ModeService.current().rounds) then
			fillTeams()
		elseif fighting() then
			local _, persons = sizes()
			if persons[team] == 0 and persons[3 - team] > 0 then
				ModeService.forfeit(3 - team) -- otherwise a bot takes the place in the next round
			end
		end
	end
	ballots[id] = nil
	if gathering() then
		balanceBots()
	end
	broadcast()
end

-- In the middle of a match: at once while everybody still waits for the start, otherwise when they next come back. Nobody
-- changes weapons in the middle of a fight.
local function changeWeapon(entry: Entry, weapon: Types.WeaponId)
	local player = entry.who.player :: Player
	preferred[player.UserId] = weapon
	remember(player, weapon)
	if weapon == entry.who.weapon then
		entry.nextWeapon = nil
		return
	end
	local fighter = FighterService.get(entry.who.id)
	if phase == "Countdown" and fighter and fighter.alive then
		rearm(entry, weapon)
		safely("changing a weapon", SpawnService.rearm, fighter, weapon)
		return
	end
	entry.nextWeapon = weapon
	notify(
		player,
		WeaponConfig.Weapons[weapon].name,
		"Good",
		if ModeService.current().rounds then "Yours from the next round" else "Yours when you next come back"
	)
end

local function selectWeapon(player: Player, weapon: string, confirmed: boolean)
	if not (WeaponConfig.Weapons :: any)[weapon] then
		return
	end
	local id = weapon :: Types.WeaponId
	local entry = entries[player.UserId]
	if not entry then
		preferred[player.UserId] = id
		remember(player, id)
		return
	end
	if entry.fielded and underWay() then
		if confirmed and fighting() and not TutorialService.active() then
			changeWeapon(entry, id)
		end
		return
	end
	entry.who.weapon = id
	preferred[player.UserId] = id
	remember(player, id)
	if phase == "WeaponSelect" then
		entry.who.confirmed = confirmed
	elseif entry.pickBy and confirmed then
		entry.pickBy = now() -- the phase thread lets them in on its next look
	end
end

-- Phases ----------------------------------------------------------------------------------------------------------------------

-- Waits for the end of the phase, for skip(), or for `stop` to say so. Looks after latecomers and lost fighters on the way.
local function hold(stop: (() -> boolean)?)
	while endsAt and now() < endsAt and not skipping do
		if stop and stop() then
			return
		end
		if fighting() then
			local time = now()
			for _, entry in table.clone(order) do
				if entry.pickBy and time >= entry.pickBy then
					settleWeapon(entry.who)
					joinTeam(entry)
					ScoreService.join(entry.who)
					field(entry)
					broadcast()
				elseif entry.fielded then
					lookAfter(entry, time)
				end
			end
		end
		task.wait(TICK)
	end
end

local function enoughPeople(): boolean
	if nonstop() then
		return not lessonWaits() -- else back to the start, where the tutorial begins
	end
	return people() >= (if Bots.Enabled then 1 else Match.MinPlayers)
end

local function waiting()
	filling = false
	setPhase("Waiting")
	if nonstop() then
		filling = true
		return
	end
	balanceBots()
	local fillAt: number? = nil
	while true do
		local count = people()
		if Bots.Enabled then
			if count >= Bots.FillTo or DuelService.complete() or learner() then
				break
			elseif count == 0 then
				fillAt = nil
			else
				fillAt = fillAt
					or now()
						+ (if DuelService.live()
							then ModeConfig.Duel.Arrive
							elseif RunService:IsStudio() then Bots.WaitInStudio
							else Bots.WaitBeforeFill)
				if skipping or now() >= fillAt :: number then
					break
				end
			end
		elseif count >= Match.MinPlayers then
			break
		end
		skipping = false
		if endsAt ~= fillAt then
			endsAt = fillAt
			broadcast()
		end
		task.wait(TICK)
	end
	filling = true
	balanceBots()
end

local function intermission()
	ModeService.choose()
	setPhase("Intermission", Match.Intermission)
	balanceBots()
	broadcast()
	hold(function()
		return not enoughPeople()
	end)
end

-- The rest of a phase in which everybody has something to choose. Once all have, only `short` seconds are left on the clock;
-- the full time comes back if somebody changes their mind.
local function choosing(short: number, chosen: (Entry) -> boolean)
	local full = endsAt :: number
	local early: number? = nil
	hold(function()
		if not enoughPeople() then
			return true
		end
		local everybody = true
		for _, entry in order do
			everybody = everybody and chosen(entry)
		end
		early = if everybody then early or now() + short else nil
		local ends = if early then math.min(full, early) else full
		if ends ~= endsAt then
			endsAt = ends
			broadcast()
		end
		return false
	end)
end

local function voteMap(player: Player, map: string)
	if phase ~= "MapVote" or elected or not entries[player.UserId] or not table.find(Place.choices(), map) then
		return
	end
	if ballots[player.UserId] ~= map then
		ballots[player.UserId] = map
		broadcast()
	end
end

-- Everybody has one vote and may change it until the clock runs out. Bots do not vote.
local function mapVote()
	ModeService.choose()
	table.clear(ballots)
	elected = nil
	setPhase("MapVote", Match.MapVote)
	balanceBots()
	broadcast()
	choosing(Match.MapVoteShort, function(entry)
		return entry.who.isBot or ballots[entry.who.id] ~= nil
	end)
	if not enoughPeople() then
		return
	end
	local counts: { [string]: number } = {}
	for _, map in ballots do
		counts[map] = (counts[map] or 0) + 1
	end
	local best
	if Place.isDuel() and next(counts) == nil then -- nobody cares: then at least somewhere else than last time
		best = MapConfig.draw(Place.map().id, random:NextNumber())
	else
		best = MapConfig.winner(counts, random:NextNumber(), Place.choices())
	end
	elected, endsAt, skipping = best, now() + Match.MapShow, false
	broadcast()
	safely("changing the map", ArenaService.change, best)
	hold(function()
		return not enoughPeople()
	end)
end

local function weaponSelect()
	matchId += 1
	for _, entry in order do
		entry.who.confirmed = entry.who.isBot
		if entry.who.isBot then
			safely("preparing a bot", SpawnService.prepare, entry.who)
		end
	end
	setPhase("WeaponSelect", if TutorialService.active() then TutorialConfig.WeaponSelect else Match.WeaponSelect)
	choosing(Match.WeaponSelectShort, function(entry)
		return entry.who.confirmed
	end)
end

local function countdown()
	safely("resetting the arena", ArenaService.reset)
	safely("switching combat off", CombatService.setEnabled, false)
	SpawnService.hold(true)
	table.clear(gone)
	makeTeams()
	safely("setting up the mode", ModeService.begin)
	fought, outcome = 0, nil
	local participants = {}
	for _, entry in order do
		settleWeapon(entry.who)
		entry.played, entry.since = 0, nil
		table.clear(entry.held)
		table.insert(participants, entry.who)
	end
	safely("starting the rewards", ProgressionService.begin)
	safely("starting the rating", DuelService.begin, participants)
	safely("starting the score", ScoreService.begin, participants)
	phase = "Countdown" -- before anybody spawns: planSpawn only works during a match
	for _, entry in order do
		field(entry)
	end
	setPhase("Countdown", Match.Countdown)
	local mode = ModeService.current()
	for _, entry in order do
		if entry.who.player then
			local team = if entry.who.team then `You are {string.upper(ModeConfig.Teams[entry.who.team].name)}. ` else ""
			notify(entry.who.player, mode.name, "Event", team .. mode.goal)
		end
	end
	hold(deserted)
end

-- How many of each team are still in this round, and the health they have left
local function standing(): ({ number }, { number })
	local count, health = { 0, 0 }, { 0, 0 }
	for _, entry in order do
		local team = entry.who.team
		if team and entry.fielded and not entry.out then
			local fighter = FighterService.get(entry.who.id)
			count[team] += 1
			health[team] += if fighter and fighter.alive then fighter.humanoid.Health else 0
		end
	end
	return count, health
end

local function active()
	local lesson = TutorialService.active()
	setPhase("Active", if lesson then TutorialConfig.Duration else Match.Duration)
	local time = now()
	if not lesson then -- there the ground stays where it is
		safely("starting the arena", function()
			ArenaService.setMatchEnd(endsAt)
			ArenaService.setRunning(true)
		end)
	end
	SpawnService.hold(false)
	for _, entry in order do
		if entry.fielded then
			entry.since = time
			local fighter = FighterService.get(entry.who.id)
			if fighter then
				safely("protecting a fighter", FighterService.protect, fighter, Match.SpawnProtection)
			end
		end
	end
	safely("switching combat on", CombatService.setEnabled, true)
	safely("starting the mode", ModeService.setRunning, true)
	local function over(): boolean
		-- only bots are in it, and somebody waits for the next one: let them not wait for bots
		if nonstop() and not lesson and inField(true) == 0 and people() > 0 and endsAt and (endsAt :: number) - now() > Match.HurryUp then
			endsAt = now() + Match.HurryUp
			safely("bringing the end forward", ArenaService.setMatchEnd, endsAt)
			broadcast()
		end
		-- nobody to play for, or nobody to play against
		if ModeService.current().rounds then
			local count = standing()
			if count[1] == 0 or count[2] == 0 then
				return true
			end
		end
		return deserted() or (inField(false) < 2 and not nonstop()) or ModeService.decided() or TutorialService.complete()
	end
	hold(over)
	if not skipping and not over() and ModeService.extraTime() then
		overtime = true
		endsAt = now() + ModeConfig.Overtime
		ArenaService.setMatchEnd(endsAt)
		broadcast()
		hold(over)
		overtime = false
	end
	fought += now() - time
end

-- After the first round of a duel has been fought: counts it, and goes on until somebody has won
local function moreRounds()
	while inField(true) > 0 and not ModeService.decided() do
		local rush = skipping
		if not rush then
			task.wait(ModeConfig.Duel.Settle)
		end
		local count, health = standing()
		local winner: number? = ModeConfig.leader(count)
		if count[1] == count[2] and math.abs(health[1] - health[2]) >= 1 then
			winner = ModeConfig.leader(health)
		end
		ModeService.endRound(winner)
		local time = now()
		for _, entry in order do
			if entry.since then
				entry.played += time - entry.since
				entry.since = nil
			end
		end
		if ModeService.decided() or ModeService.round() >= ModeConfig.Duel.Most then
			return
		end
		endsAt, skipping = time + ModeConfig.Duel.Pause, false
		while endsAt and now() < endsAt and not skipping and inField(true) > 0 and not ModeService.decided() do
			task.wait(TICK)
		end
		if inField(true) == 0 or ModeService.decided() then
			return
		end

		safely("switching combat off", CombatService.setEnabled, false)
		safely("stopping the arena", ArenaService.setRunning, false)
		safely("resetting the arena", ArenaService.reset)
		SpawnService.hold(true)
		phase = "Countdown"
		for _ = 1, Match.MaxPlayers do -- every place somebody left empty
			fillTeams()
		end
		ModeService.nextRound()
		for _, entry in order do
			if entry.fielded then
				entry.out = false
				planSpawn(entry, 0)
			end
		end
		setPhase("Countdown", ModeConfig.Duel.Countdown)
		hold(function()
			return inField(true) == 0 or ModeService.decided()
		end)
		if inField(true) == 0 or ModeService.decided() then
			return
		end
		active()
	end
end

local function finish(): Types.Results
	safely("stopping the mode", ModeService.setRunning, false)
	if inField(true) > 0 then
		TutorialService.finish()
	end
	local mode, scores = ModeService.current(), ModeService.scores()
	local winnerTeam = if mode.teams then ModeConfig.leader(scores) else nil
	safely("switching combat off", CombatService.setEnabled, false)
	safely("stopping the arena", ArenaService.setRunning, false)
	local shares: { [number]: number } = {}
	local length = math.clamp(fought / Match.Duration, 0, 1)
	for _, entry in order do
		if entry.fielded then
			shares[entry.who.id] = playedShare(entry)
			mainWeapon(entry)
		end
		entry.since = nil
	end
	local _, rows = safely("adding up the score", ScoreService.finish)
	rows = rows or {}
	local _, honours = safely("finding who did most", ScoreService.honours)
	local _, rewards = safely("paying rewards", ProgressionService.award, rows, shares, length, mode.teams, winnerTeam)
	local _, ratings = safely("rating a duel", DuelService.finish, winnerTeam, rows)
	for _, left in gone do
		local amount = payLeaver(left)
		if amount > 0 then
			notify(left.player, `+{amount} {ProgressionConfig.CurrencyName}`, "Info", "For the match you left")
		end
	end
	table.clear(gone)
	local best = rows[1]
	if mode.teams then
		best = nil
		for _, row in rows do
			if row.team == winnerTeam and winnerTeam then
				best = row -- the best of the winners
				break
			end
		end
	end
	if best and best.score <= 0 then
		best = nil
	end
	table.clear(places)
	for place, row in rows do
		places[row.id] = place
	end
	outcome = {
		why = ModeService.why(),
		winnerId = if best then best.id else nil,
		winner = if best then best.name else nil,
		winnerTeam = winnerTeam,
		scores = if mode.teams then scores else nil,
	}
	setPhase("Ending", Match.Ending)
	return {
		matchId = matchId,
		rows = rows,
		winnerId = if best then best.id else nil,
		mine = rewards or {},
		mode = mode.id,
		scores = if mode.teams then scores else nil,
		winnerTeam = winnerTeam,
		ratings = ratings or {},
		honours = honours,
	} :: any
end

local function clearField()
	for _, entry in order do
		entry.ticket += 1
		entry.spawning, entry.fielded, entry.since, entry.pickBy = false, false, nil, nil
		if entry.nextWeapon then -- they never came back in this one
			entry.who.weapon, entry.nextWeapon = entry.nextWeapon, nil
		end
		safely("clearing the arena", SpawnService.despawn, entry.who.id)
	end
end

local function results(all: any)
	-- a copy of who took part: `fielded` is about to be cleared
	for _, entry in order do
		local player = entry.who.player
		if player and entry.fielded then
			Net.fire(
				player,
				"Results",
				{
					matchId = all.matchId,
					rows = all.rows,
					winnerId = all.winnerId,
					mine = all.mine[entry.who.id],
					mode = all.mode,
					scores = all.scores,
					winnerTeam = all.winnerTeam,
					honours = all.honours,
					duel = all.ratings[entry.who.id],
				} :: Types.Results
			)
		end
	end
	setPhase("Results", Match.Results)
	for _, entry in order do
		entry.ticket += 1
		entry.spawning = false
		safely("clearing the arena", SpawnService.despawn, entry.who.id)
	end
	if TutorialService.active() then
		local player = TutorialService.pupil()
		hold(function()
			return people() == 0
		end)
		if player and Place.isTutorial() then
			leave(player.UserId, false)
			TutorialService.home(player)
		end
		return
	elseif not ModeService.current().rounds then
		hold()
		return
	end
	-- a duel: another one if everybody wants it, otherwise back to where they came from
	local players = {}
	for _, entry in order do
		if entry.who.player and entry.fielded then
			table.insert(players, entry.who.player)
		end
	end
	DuelService.openVote(players)
	hold(function()
		return DuelService.agreed() or people() == 0
	end)
	if not DuelService.closeVote() then
		for _, player in players do
			leave(player.UserId, false)
		end
		DuelService.home(players)
	end
end

-- From one intermission to the end of the results. Returns early whenever there is nobody left to play.
local function round()
	local pupil = learner()
	if pupil then
		if Place.votes() then
			safely("changing the map", ArenaService.change, "Islands") -- its lessons are made for them
		end
		TutorialService.begin(pupil)
		ModeService.choose("TUTORIAL")
		balanceBots()
	elseif Place.votes() then
		mapVote()
	else
		intermission()
	end
	if not enoughPeople() then
		return
	end
	weaponSelect()
	if pupil and people() > 1 then -- somebody else came along: then it is an ordinary match
		TutorialService.stop()
		ModeService.choose()
		balanceBots()
	end
	if not enoughPeople() then
		return
	end
	countdown()
	if deserted() then
		return
	end
	active()
	if ModeService.current().rounds then
		safely("the rounds of a duel", moreRounds)
	end
	local all = finish()
	if inField(true) == 0 then
		return -- nobody was in it at the end; whoever is waiting for the next match need not sit through the results
	end
	hold()
	results(all)
end

-- Leaves nothing behind, whatever happened to the round
local function cleanUp()
	overtime = false
	outcome = nil
	safely("switching combat off", CombatService.setEnabled, false)
	safely("stopping the arena", ArenaService.setRunning, false)
	safely("clearing the mode", ModeService.clear)
	safely("ending the tutorial", TutorialService.stop)
	safely("resetting the arena", ArenaService.reset)
	safely("letting go", SpawnService.hold, false)
	clearField()
end

local function run()
	while true do
		local ok = true
		if not enoughPeople() or not filling then
			ok = safely("waiting for players", waiting)
		end
		ok = ok and safely("the match", round)
		cleanUp()
		if not ok then
			task.wait(1) -- an error that comes back every time must not spin
		end
	end
end

-- Interface --------------------------------------------------------------------------------------------------------------------
function MatchService.phase(): Types.MatchPhase
	return phase
end

-- Those in the running match, or everybody signed up for the next while none is running
function MatchService.participants(): { Types.Participant }
	local list = {}
	for _, entry in order do
		if entry.fielded or not underWay() then
			table.insert(list, entry.who)
		end
	end
	return list
end

-- Ends the current phase now (testing)
function MatchService.skip()
	skipping = true
end

function MatchService.init()
	Net.on("JoinMatch", join)
	Net.on("LeaveMatch", function(player: Player)
		if player == TutorialService.pupil() and fighting() then
			TutorialService.finish() -- skipped
		end
		leave(player.UserId, false)
		DuelService.home({ player }, true)
		TutorialService.home(player)
	end)
	Net.on("SelectWeapon", selectWeapon)
	Net.on("VoteMap", voteMap)
	Net.handle("Snapshot", function(player: Player)
		return {
			match = MatchService.info(player),
			scoreboard = ScoreService.rows(),
			objective = ModeService.info(),
			arenaEvent = ArenaService.currentEvent(),
		}
	end)
	TutorialService.Stayed:Connect(join)
	DamageService.Eliminated:Connect(function(elimination: DamageService.Elimination)
		local entry = entries[elimination.victim.id]
		if entry and entry.fielded and ModeService.current().rounds then
			entry.out = true
		elseif entry and entry.fielded and phase == "Active" and elimination.cause ~= "Left" then
			planSpawn(entry, Match.RespawnDelay)
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		leave(player.UserId, true)
		preferred[player.UserId] = nil
		SpawnService.forget(player.UserId)
	end)
end

function MatchService.start()
	local function welcome(player: Player)
		Net.fire(player, "Match", MatchService.info(player))
		Net.fire(player, "Scoreboard", ScoreService.rows())
		Net.fire(player, "Objective", ModeService.info())
		local event = ArenaService.currentEvent()
		if event then
			Net.fire(player, "ArenaEvent", event)
		end
		if DuelService.live() or Place.isTutorial() then
			task.spawn(join, player)
		end
	end
	Players.PlayerAdded:Connect(welcome)
	for _, player in Players:GetPlayers() do
		welcome(player)
	end
	task.spawn(run)
end

return MatchService
