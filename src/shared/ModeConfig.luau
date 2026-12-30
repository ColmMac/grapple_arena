--!strict
-- The kinds of match the main arena plays, and the numbers behind each. What happens in them: server/Services/ModeService.
local ModeConfig = {}

export type ModeId = "FFA" | "TDM" | "KOTH" | "CTF"
export type Mode = {
	id: ModeId,
	name: string,
	goal: string, -- one line, shown before the match
	teams: boolean,
	limit: number, -- team points that end the match early; 0: only the clock does
}

ModeConfig.Order = { "FFA", "TDM", "KOTH", "CTF" } :: { ModeId } -- the server picks at random, never the same twice in a row

ModeConfig.Modes = {
	FFA = { id = "FFA", name = "FREE FOR ALL", goal = "Most points wins", teams = false, limit = 0 },
	TDM = { id = "TDM", name = "TEAM DEATHMATCH", goal = "First team to 30 eliminations", teams = true, limit = 30 },
	KOTH = { id = "KOTH", name = "KING OF THE HILL", goal = "Hold the hill for 60 seconds", teams = true, limit = 60 },
	CTF = { id = "CTF", name = "CAPTURE THE FLAG", goal = "Bring their flag to yours 3 times", teams = true, limit = 3 },
} :: { [string]: Mode }

ModeConfig.Teams = {
	{ name = "Blue", color = Color3.fromRGB(72, 150, 255) },
	{ name = "Red", color = Color3.fromRGB(255, 84, 80) },
}

ModeConfig.Hill = {
	Radius = 14,
	Below = 2, -- studs under and over the ground that still count
	Above = 14,
	MoveEvery = 45, -- seconds; the first one is in the middle
	Points = 10, -- personal points a second for holding it
}

ModeConfig.Flag = {
	Distance = 122, -- from the middle of the arena: the far side of an outer island, clear of its vent
	Angles = { 45, 225 }, -- of the two islands, by team
	Reach = 7, -- studs at which a flag is taken or brought back
	Capture = 9, -- and at which one is brought home
	ReturnAfter = 15, -- seconds on the ground
	StandOff = 20, -- seconds with both flags away after which one can be brought home without the own flag there
	Again = 1.5, -- seconds before whoever dropped it can take it again
	CarrierSpeed = 68, -- studs per second on the rope; compare GameConfig.Grapple.MaxSpeed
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
