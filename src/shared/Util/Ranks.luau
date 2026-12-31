--!strict
--[[
	Pure: the ranks of the duels. A rank is read off the rating, so it is never saved by itself. Whoever has not finished the
	placement duels has no rank yet. No services, so the tests can run it alone.
]]
local Ranks = {}

Ranks.Placements = 5 -- decided duels before the first rank

export type Rank = {
	index: number, -- 0 for Unranked, then counting up from the lowest
	tier: string,
	division: number, -- 1 to 3, 3 the best; 0 where a tier has none
	name: string,
	from: number, -- the rating it begins at
	color: Color3,
}

local STEP = 50 -- rating from one division to the next: about three wins against equals
local FIRST = 750 -- where the second division begins; everything below is the lowest rank
local NUMERALS = { "I", "II", "III" }

-- Lowest first
Ranks.Tiers = {
	{ name = "Bronze", color = Color3.fromRGB(226, 150, 92) },
	{ name = "Silver", color = Color3.fromRGB(206, 218, 234) },
	{ name = "Gold", color = Color3.fromRGB(255, 206, 74) },
	{ name = "Platinum", color = Color3.fromRGB(96, 240, 200) },
	{ name = "Diamond", color = Color3.fromRGB(110, 200, 255) },
	{ name = "Master", color = Color3.fromRGB(206, 120, 255) },
	{ name = "Legend", color = Color3.fromRGB(255, 96, 96), single = true },
} :: { { name: string, color: Color3, single: boolean? } }

Ranks.Unranked = {
	index = 0,
	tier = "Unranked",
	division = 0,
	name = "Unranked",
	from = 0,
	color = Color3.fromRGB(172, 190, 222),
} :: Rank

Ranks.List = {} :: { Rank }
for _, tier in Ranks.Tiers do
	for division = 1, if tier.single then 1 else 3 do
		local index = #Ranks.List + 1
		table.insert(Ranks.List, {
			index = index,
			tier = tier.name,
			division = if tier.single then 0 else division,
			name = if tier.single then tier.name else `{tier.name} {NUMERALS[division]}`,
			from = if index == 1 then 0 else FIRST + (index - 2) * STEP,
			color = tier.color,
		})
	end
end

function Ranks.of(rating: number): Rank
	for i = #Ranks.List, 2, -1 do
		if rating >= Ranks.List[i].from then
			return Ranks.List[i]
		end
	end
	return Ranks.List[1]
end

-- The rank to show for somebody with this rating after so many decided duels
function Ranks.shown(rating: number, games: number): Rank
	return if games < Ranks.Placements then Ranks.Unranked else Ranks.of(rating)
end

-- How far through a rank a rating is (0 to 1), the rank above and what is missing to it. At the top: 1 and nothing.
function Ranks.progress(rating: number): (number, Rank?, number)
	local rank = Ranks.of(rating)
	local above = Ranks.List[rank.index + 1]
	if not above then
		return 1, nil, 0
	end
	return math.clamp(1 - (above.from - rating) / STEP, 0, 1), above, above.from - rating
end

return Ranks
