--!strict
-- Pure: who a finished match belongs to, and the words for it. The banner, the results and the sounds all ask here.
local Types = require(script.Parent.Parent.Types)

local Verdict = {}

export type Side = "Won" | "Lost" | "Drawn" | "Placed" -- Placed: everybody for themselves, and somebody else came first
export type Words = { text: string, detail: string?, style: "Big" | "Lost" }

-- team: of whoever asks, nil where everybody fights alone
function Verdict.side(id: number, team: number?, winnerId: number?, winnerTeam: number?): Side
	if team then
		return if not winnerTeam then "Drawn" elseif winnerTeam == team then "Won" else "Lost"
	end
	return if winnerId == id then "Won" else "Placed"
end

-- The same for the results of a match. Nil for somebody who is not in the table.
function Verdict.ofResults(results: Types.Results, id: number): Side?
	for _, row in results.rows do
		if row.id == id then
			return Verdict.side(id, if results.scores then row.team else nil, results.winnerId, results.winnerTeam)
		end
	end
	return nil
end

-- How it stands for somebody while it is still going on. place: nil before they have one
function Verdict.standing(team: number?, scores: { number }?, place: number?, ordinal: string?): string?
	if team and scores then
		local own, other = scores[team], scores[3 - team]
		return if own > other then "Your team is ahead" elseif own < other then "Your team is behind" else "It is level"
	elseif place == 1 then
		return "You are in the lead"
	end
	return if ordinal then `You are {ordinal}` else nil
end

-- What stands across the screen when it is over. place: as people read it, "3rd"
function Verdict.words(outcome: Types.Outcome, id: number, place: string?): Words
	local team, scores = outcome.team, outcome.scores
	local side = Verdict.side(id, team, outcome.winnerId, outcome.winnerTeam)
	if team and scores then
		local detail = `{scores[team]} - {scores[3 - team]}`
		if outcome.why == "Left" and side == "Won" then
			detail = "They left"
		elseif outcome.why == "Time" then
			detail = `Time is up, {detail}`
		elseif outcome.why == "Overtime" then
			detail = `In overtime, {detail}`
		end
		return {
			text = if side == "Won" then "VICTORY" elseif side == "Lost" then "DEFEAT" else "DRAW",
			detail = detail,
			style = if side == "Lost" then "Lost" else "Big",
		}
	elseif side == "Won" then
		return { text = "VICTORY", detail = "Nobody did better", style = "Big" }
	end
	local detail = "That was the match"
	if outcome.winner then
		detail = `{outcome.winner} wins` .. if place then `, you came {place}` else ""
	end
	return { text = "TIME", detail = detail, style = "Big" }
end

return Verdict
