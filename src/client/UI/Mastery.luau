--!strict
-- How far along a weapon is to its next mastery level. No services: tests/ui.luau runs it alone.
local Mastery = {}

export type Rules = { MaxLevel: number, BaseXp: number, Growth: number }

-- Experience it takes to leave this level
function Mastery.needed(rules: Rules, level: number): number
	return math.floor(rules.BaseXp * rules.Growth ^ (level - 1) + 0.5)
end

--[[
	Returns experience gained inside the current level and how much the level takes (0 at the highest one).
	The profile may count experience inside the level or in total; a total is always at least what the levels before it took.
]]
function Mastery.progress(rules: Rules, xp: number, level: number): (number, number)
	if level >= rules.MaxLevel then
		return 0, 0
	end
	local before = 0
	for past = 1, level - 1 do
		before += Mastery.needed(rules, past)
	end
	local inside = if xp >= before then xp - before else xp
	local need = Mastery.needed(rules, level)
	return math.clamp(inside, 0, need), need
end

return Mastery
