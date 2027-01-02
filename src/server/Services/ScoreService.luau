--!strict
-- Counts the match: points, streaks, the scoreboard everybody sees, the kill feed and the calls that go with it. Rules: Util/ScoreRules.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Shared
local GameConfig = require(Shared.GameConfig)
local Net = require(Shared.Net)
local ScoreRules = require(Shared.Util.ScoreRules)
local Types = require(Shared.Types)

local DamageService = require(script.Parent.DamageService)
local FighterService = require(script.Parent.FighterService)

local ScoreService = {}

local MULTI = { [2] = "Double elimination", [3] = "Triple elimination", [4] = "Quadruple elimination" }
local ENDED = 3 -- a streak this long is worth mentioning when it ends

local board = ScoreRules.board()
local counting = false
local changed = false -- since the last broadcast

local function now(): number
	return workspace:GetServerTimeNow()
end

local function publicRows(): { Types.ScoreRow }
	local rows: { Types.ScoreRow } = {}
	for _, row in ScoreRules.ranked(board) do
		table.insert(rows, ScoreRules.public(row))
	end
	return rows
end

-- By id, because somebody waiting to come back has no fighter
local function notify(id: number, notice: Types.Notice)
	local player = Players:GetPlayerByUserId(id)
	if player then
		Net.fire(player, "Notify", notice)
	end
end

local function announce(elimination: DamageService.Elimination, outcome: ScoreRules.Outcome)
	local killer, victim = elimination.killer, elimination.victim
	local names: { string } = {}
	for _, helper in elimination.assists do
		table.insert(names, helper.name)
	end
	Net.fireAll(
		"KillFeed",
		{
			killerId = if killer then killer.id else nil,
			killer = if killer then killer.name else nil,
			victimId = victim.id,
			victim = victim.name,
			weapon = elimination.weapon,
			cause = elimination.cause,
			assists = names,
			streak = outcome.streak,
			ended = outcome.ended,
			health = if not killer then nil elseif killer.alive then math.ceil(killer.humanoid.Health) else 0,
			killerTeam = if killer then killer.team else nil,
			victimTeam = victim.team,
		} :: Types.KillEntry
	)
	if not killer then
		return
	end

	-- one message for the killer, the most special that applies
	if outcome.bonus then
		notify(killer.id, { text = `Streak of {outcome.streak}`, style = "Big", detail = `+{GameConfig.Score.Streak}` })
	elseif outcome.multi > 1 then
		notify(killer.id, {
			text = MULTI[outcome.multi] or `{outcome.multi} in quick succession`,
			style = "Good",
			detail = `+{GameConfig.Score.MultiKill}`,
		})
	elseif outcome.first then
		notify(killer.id, { text = "First elimination", style = "Good" })
	end

	-- and one at most for everybody else
	local news: string? = nil
	if outcome.bonus then
		news = `{killer.name} is on a streak of {outcome.streak}`
	elseif outcome.ended >= ENDED then
		news = `{killer.name} ended {victim.name}'s streak of {outcome.ended}`
	elseif outcome.first then
		news = `{killer.name} got the first elimination`
	end
	if news then
		for _, row in board.rows do
			if not row.isBot and row.id ~= killer.id then
				notify(row.id, { text = news, style = "Info" })
			end
		end
	end
end

local function onEliminated(elimination: DamageService.Elimination)
	if not counting then
		return
	end
	local assists: { number } = {}
	for _, helper in elimination.assists do
		table.insert(assists, helper.id)
	end
	local killer = elimination.killer
	local outcome = ScoreRules.eliminate(board, {
		killer = if killer then killer.id else nil,
		victim = elimination.victim.id,
		assists = assists,
		ringOut = elimination.cause == "RingOut",
	}, now(), GameConfig.Score)
	if outcome then
		changed = true
		announce(elimination, outcome)
	end
end

function ScoreService.begin(participants: { Types.Participant })
	board = ScoreRules.board()
	for _, participant in participants do
		ScoreRules.join(board, participant, now())
	end
	counting, changed = true, true
end

function ScoreService.join(participant: Types.Participant)
	if counting then
		ScoreRules.join(board, participant, now())
		changed = true
	end
end

-- Points for the objective of the mode
function ScoreService.award(id: number, points: number)
	if counting and ScoreRules.award(board, id, points, now()) then
		changed = true
	end
end

-- The score is kept until the end of the match, in case the fighter comes back
function ScoreService.leave(id: number)
	if board.rows[id] and counting then
		ScoreRules.leave(board, id)
		changed = true
	end
end

-- Stops counting; best first
function ScoreService.finish(): { Types.ScoreRow }
	counting = false
	changed = true
	return publicRows()
end

-- The weapon the table shows, and that mastery is paid for
function ScoreService.setWeapon(id: number, weapon: Types.WeaponId)
	local row = board.rows[id]
	if row and row.weapon ~= weapon then
		row.weapon = weapon
		changed = true
	end
end

-- Who did most of what in this match
function ScoreService.honours(): { Types.Honour }
	return ScoreRules.honours(board)
end

function ScoreService.rows(): { Types.ScoreRow }
	return publicRows()
end

-- One row with everything the rules keep, for rewards. Also of somebody who has left this match.
function ScoreService.row(id: number): ScoreRules.Row?
	return board.rows[id] or board.gone[id]
end

function ScoreService.init()
	DamageService.Eliminated:Connect(onEliminated)
	DamageService.Damaged:Connect(function(victim: Types.Fighter, from: Types.Fighter?, dealt: number)
		if counting and from and from ~= victim then
			ScoreRules.hurt(board, from.id, dealt)
		end
	end)
	FighterService.Added:Connect(function(fighter: Types.Fighter)
		ScoreRules.back(board, fighter.id)
	end)
end

function ScoreService.start()
	task.spawn(function()
		while true do
			task.wait(1 / GameConfig.Net.ScoreboardRate)
			if changed then
				changed = false
				Net.fireAll("Scoreboard", publicRows())
			end
		end
	end)
end

return ScoreService
