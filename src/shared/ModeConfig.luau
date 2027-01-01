--!strict
-- The kinds of match the main arena plays, and the numbers behind each. What happens in them: server/Services/ModeService.
local ModeConfig = {}

export type ModeId = "FFA" | "TDM" | "KOTH" | "CTF" | "DUEL" | "TUTORIAL"
export type Mode = {
	id: ModeId,
	name: string,
	goal: string, -- one line, shown before the match
	teams: boolean,
	rounds: boolean?, -- nobody comes back before the next round; a point is a round won
	limit: number, -- team points that end the match early; 0: only the clock does
	-- What wins a match that is level when the clock runs out: a lead of so many points. Nil: no overtime
	overtime: { lead: number, goal: string }?,
}

ModeConfig.Order = { "FFA", "TDM", "KOTH", "CTF" } :: { ModeId } -- the server picks at random, never the same twice in a row

ModeConfig.Modes = {
	FFA = { id = "FFA", name = "FREE FOR ALL", goal = "Most points wins", teams = false, limit = 0 },
	TDM = {
		id = "TDM",
		name = "TEAM DEATHMATCH",
		goal = "First team to 30 eliminations",
		teams = true,
		limit = 30,
		overtime = { lead = 1, goal = "Next elimination wins" },
	},
	KOTH = {
		id = "KOTH",
		name = "KING OF THE HILL",
		goal = "Hold the hill for 60 seconds",
		teams = true,
		limit = 60,
		overtime = { lead = 5, goal = "Lead by 5 seconds to win" },
	},
	CTF = {
		id = "CTF",
		name = "CAPTURE THE FLAG",
		goal = "Bring their flag to yours 3 times",
		teams = true,
		limit = 3,
		overtime = { lead = 1, goal = "Next flag wins" },
	},
	-- only on servers for duels, see Place
	DUEL = { id = "DUEL", name = "DUEL", goal = "First to 3 rounds", teams = true, rounds = true, limit = 3 },
	-- the first match of a new player, see TutorialConfig
	TUTORIAL = { id = "TUTORIAL", name = "TUTORIAL", goal = "Learn the ropes", teams = false, limit = 0 },
} :: { [string]: Mode }

ModeConfig.Teams = {
	{ name = "Blue", color = Color3.fromRGB(72, 150, 255) },
	{ name = "Red", color = Color3.fromRGB(255, 84, 80) },
}

ModeConfig.Overtime = 60 -- seconds. When they are over any lead is enough; without one it is a draw

ModeConfig.Duel = {
	Round = 90, -- seconds; then the side with more fighters left wins, then the one with more health
	Countdown = 3, -- before every round after the first
	Pause = 3.5, -- after a round
	Settle = 0.35, -- somebody who goes down this soon after the last enemy still counts: then nobody won
	Results = 20, -- time to ask for a rematch
	MapVote = 10, -- at most; less once everybody has voted
	Arrive = 25, -- how long to wait for somebody who was matched but is not here yet
	Most = 9, -- rounds, however many were drawn
}

ModeConfig.Hill = {
	Radius = 14,
	Below = 2, -- studs under and over the ground that still count
	Above = 14,
	MoveEvery = 45, -- seconds; the first one is in the middle
	Points = 10, -- personal points a second for holding it
}

ModeConfig.Flag = {
	-- where the flags stand: `flagIslands` in Layouts/Main.json
	SpawnBeyond = 60, -- studs from the middle towards the own flag: on its island, or on the two in front of it
	Reach = 7, -- studs at which a flag is taken or brought back
	Capture = 9, -- and at which one is brought home
	ReturnAfter = 15, -- seconds on the ground
	Again = 1.5, -- seconds before whoever dropped it can take it again
	CarrierSpeed = 78, -- studs per second on the rope; compare GameConfig.Grapple.MaxSpeed
	CapturePoints = 200,
	ReturnPoints = 50,
}

-- The next mode. roll: 0 to 1
function ModeConfig.next(last: ModeId?, roll: number): ModeId
	local open: { ModeId } = {}
	for _, id in ModeConfig.Order do
		if id ~= last then
			table.insert(open, id)
		end
	end
	if #open == 0 then
		return last or "FFA"
	end
	return open[math.clamp(math.floor(roll * #open) + 1, 1, #open)]
end

-- The team that is ahead, nil for a draw
function ModeConfig.leader(scores: { number }): number?
	if scores[1] == scores[2] then
		return nil
	end
	return if scores[1] > scores[2] then 1 else 2
end

return ModeConfig
