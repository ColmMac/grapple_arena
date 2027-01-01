--!strict
-- Pure: points, streaks, order of the table. No services, no state kept here, so the tests can run it alone.
local Types = require(script.Parent.Parent.Types)

local ScoreRules = {}

-- Two fighters who take each other out at the same moment both count, whichever hit the server happens to handle first
local TRADE = 0.15
-- The same elimination reported twice is one elimination
local REPEAT = 0.5

export type Rules = {
	Elimination: number,
	RingOut: number,
	Assist: number,
	MultiKill: number,
	MultiKillWindow: number,
	Streak: number,
	StreakLength: number,
}
export type Row = Types.ScoreRow & {
	reachedAt: number, -- when the score last went up; earlier wins a tie
	lastAt: number, -- last elimination, for multi-kills
	multi: number, -- eliminations in the current chain
	multiKills: number, -- times a chain reached two
	streaks: number, -- streak bonuses earned
	bestStreak: number,
	damage: number, -- dealt to others
	outAt: number?, -- when the fighter was eliminated, nil while it is fighting
	streakAtOut: number,
}
export type Board = { rows: { [number]: Row }, gone: { [number]: Row }, first: boolean }
export type Event = { killer: number?, victim: number, assists: { number }, ringOut: boolean }
export type Outcome = {
	points: number, -- for the killer
	multi: number, -- 2 = second elimination in a row within the window
	streak: number,
	bonus: boolean, -- this one completed a streak
	first: boolean,
	ended: number, -- length of the victim's streak
}

function ScoreRules.board(): Board
	return { rows = {}, gone = {}, first = false }
end

-- Somebody who left this match and came back carries on with the score they had
function ScoreRules.join(
	board: Board,
	who: { id: number, name: string, isBot: boolean, weapon: Types.WeaponId?, team: number? },
	now: number
): Row
	local row = board.gone[who.id]
	if row then
		row.weapon = who.weapon
		row.streak = 0
	else
		row = {
			id = who.id,
			name = who.name,
			isBot = who.isBot,
			weapon = who.weapon,
			score = 0,
			eliminations = 0,
			ringOuts = 0,
			assists = 0,
			deaths = 0,
			streak = 0,
			reachedAt = now,
			lastAt = -math.huge,
			multi = 0,
			multiKills = 0,
			streaks = 0,
			bestStreak = 0,
			damage = 0,
			outAt = nil,
			streakAtOut = 0,
		}
	end
	row.team = who.team
	row.outAt = nil
	board.gone[who.id] = nil
	board.rows[who.id] = row
	return row
end

function ScoreRules.leave(board: Board, id: number): Row?
	local row = board.rows[id]
	board.rows[id] = nil
	board.gone[id] = row
	return row
end

-- The fighter is back in the arena
function ScoreRules.back(board: Board, id: number)
	local row = board.rows[id]
	if row then
		row.outAt = nil
	end
end

-- Counts an elimination. Returns nil if it should not count (unknown victim, or the same one twice).
function ScoreRules.eliminate(board: Board, event: Event, now: number, rules: Rules): Outcome?
	local victim = board.rows[event.victim]
	if not victim or (victim.outAt and now - victim.outAt < REPEAT) then
		return nil
	end
	local outcome: Outcome = { points = 0, multi = 0, streak = 0, bonus = false, first = false, ended = victim.streak }
	victim.deaths += 1
	victim.outAt = now
	victim.streakAtOut = victim.streak
	victim.streak = 0

	local killer = if event.killer and event.killer ~= event.victim then board.rows[event.killer] else nil
	if killer then
		killer.eliminations += 1
		if event.ringOut then
			killer.ringOuts += 1
		end
		killer.multi = if now - killer.lastAt <= rules.MultiKillWindow then killer.multi + 1 else 1
		killer.lastAt = now
		if killer.multi == 2 then
			killer.multiKills += 1
		end

		-- a streak needs a living fighter, except when both went at the same moment
		if not killer.outAt then
			killer.streak += 1
			outcome.streak = killer.streak
		elseif now - killer.outAt <= TRADE then
			killer.streakAtOut += 1
			outcome.streak = killer.streakAtOut
		end
		killer.bestStreak = math.max(killer.bestStreak, outcome.streak)
		outcome.bonus = outcome.streak > 0 and outcome.streak % rules.StreakLength == 0
		if outcome.bonus then
			killer.streaks += 1
		end

		outcome.multi = killer.multi
		outcome.points = (if event.ringOut then rules.RingOut else rules.Elimination)
			+ (if killer.multi > 1 then rules.MultiKill else 0)
			+ (if outcome.bonus then rules.Streak else 0)
		outcome.first = not board.first
		board.first = true
		killer.score += outcome.points
		killer.reachedAt = now
	end

	local paid: { [number]: boolean } = {}
	for _, id in event.assists do
		local helper = board.rows[id]
		if helper and helper ~= killer and helper ~= victim and not paid[id] then
			paid[id] = true
			helper.assists += 1
			helper.score += rules.Assist
			helper.reachedAt = now
		end
	end
	return outcome
end

-- Points for something other than fighting: holding the hill, bringing a flag home
function ScoreRules.award(board: Board, id: number, points: number, now: number): boolean
	local row = board.rows[id]
	if row then
		row.score += points
		row.reachedAt = now
	end
	return row ~= nil
end

-- Best first. A tie goes to whoever was eliminated less, then to whoever got to the score earlier.
function ScoreRules.order(a: Row, b: Row): boolean
	if a.score ~= b.score then
		return a.score > b.score
	elseif a.deaths ~= b.deaths then
		return a.deaths < b.deaths
	elseif a.reachedAt ~= b.reachedAt then
		return a.reachedAt < b.reachedAt
	end
	return a.id < b.id
end

function ScoreRules.ranked(board: Board): { Row }
	local rows: { Row } = {}
	for _, row in board.rows do
		table.insert(rows, row)
	end
	table.sort(rows, ScoreRules.order)
	return rows
end

-- Damage dealt. It gives no points, it is only remembered.
function ScoreRules.hurt(board: Board, id: number, amount: number)
	local row = board.rows[id]
	if row then
		row.damage += math.max(amount, 0)
	end
end

-- Who did most of what: at most MOST of them, and none for something everybody does. The better place wins a tie.
local MOST = 3
local LEAST = { Damage = 100, RingOuts = 2, Streak = 3, Assists = 2 }
function ScoreRules.honours(board: Board): { Types.Honour }
	local out: { Types.Honour } = {}
	local rows = ScoreRules.ranked(board)
	if #rows < 3 then
		return out -- of two people one is always the best
	end
	local function best(kind: any, value: (Row) -> number)
		local top: Row? = nil
		for _, row in rows do
			if value(row) >= LEAST[kind] and (not top or value(row) > value(top)) then
				top = row
			end
		end
		if top and #out < MOST then
			table.insert(out, { kind = kind, id = top.id, name = top.name, value = math.floor(value(top) + 0.5) })
		end
	end
	best("Damage", function(row)
		return row.damage
	end)
	best("RingOuts", function(row)
		return row.ringOuts
	end)
	best("Streak", function(row)
		return row.bestStreak
	end)
	best("Assists", function(row)
		return row.assists
	end)
	return out
end

-- Only what clients need to see
function ScoreRules.public(row: Row): Types.ScoreRow
	return {
		id = row.id,
		name = row.name,
		isBot = row.isBot,
		weapon = row.weapon,
		score = row.score,
		eliminations = row.eliminations,
		ringOuts = row.ringOuts,
		assists = row.assists,
		deaths = row.deaths,
		streak = row.streak,
		team = row.team,
	}
end

return ScoreRules
