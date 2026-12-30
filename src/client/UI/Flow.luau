--!strict
--[[
	Which screen belongs on top right now. One pure function instead of flags spread over the screens, so that a message
	arriving late or in another order still ends on the right screen. No services: tests/ui.luau runs it alone.
]]
local Flow = {}

export type Root = "Home" | "WeaponSelect" | "Results" | "Hud"
export type Facts = {
	phase: string?, -- nil until the server has said anything
	inMatch: boolean,
	matchId: number,
	resultsReady: boolean, -- results have arrived that concern me and I have not closed them
	fighting: boolean, -- my character is in the arena
	settledFor: number?, -- the match I have already chosen a weapon for, or fought in
}

function Flow.root(facts: Facts): Root
	local phase = facts.phase
	if phase == nil then
		return "Home"
	end
	if facts.resultsReady and (phase == "Results" or phase == "Intermission" or phase == "Waiting") then
		return "Results"
	end
	if not facts.inMatch then
		return "Home"
	elseif phase == "WeaponSelect" then
		return "WeaponSelect"
	elseif phase == "Countdown" or phase == "Active" then
		-- someone who joined a match that was already running has not chosen a weapon yet
		return if facts.fighting or facts.settledFor == facts.matchId then "Hud" else "WeaponSelect"
	elseif phase == "Ending" then
		return "Hud"
	end
	return "Home"
end

-- What the countdown shows with this many seconds left. The last word, FIGHT, comes when the match becomes active.
function Flow.countdown(left: number): string
	local whole = math.ceil(left - 1e-3)
	if whole > 3 then
		return "GET READY"
	end
	return tostring(math.max(whole, 1))
end

local MULTI = { [2] = "DOUBLE", [3] = "TRIPLE", [4] = "QUADRUPLE" }
-- Words for several eliminations in quick succession, nil for one
function Flow.multi(count: number): string?
	return if count >= 5 then "RAMPAGE" else MULTI[count]
end

-- Words for eliminations in a row without falling; only at the steps, so that they stay special
function Flow.streak(count: number): string?
	if count == 3 then
		return "ON A ROLL"
	elseif count == 5 then
		return "UNSTOPPABLE"
	elseif count == 8 then
		return "RULING THE CROWN"
	elseif count > 8 and count % 4 == 0 then
		return "LEGENDARY"
	end
	return nil
end

return Flow
