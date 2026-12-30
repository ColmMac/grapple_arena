--!strict
--[[
	How special a cosmetic looks in the collection. Worked out from what it takes to get it, so nobody has to keep a second list:
	a new cosmetic gets its colour from its price or its mastery level. It is only a colour and a word; no rule depends on it.
	No Roblox services: tests/ui.luau runs it alone.
]]
local Rarity = {}

export type Tier = "Common" | "Rare" | "Epic" | "Legendary" | "Mythic"
Rarity.Order = { "Common", "Rare", "Epic", "Legendary", "Mythic" } :: { Tier }

-- the first tier whose limit is not exceeded; whatever costs more is Mythic
local PRICE = { 300, 700, 1300, 2200 }
local LEVEL = { 4, 7, 11, 15 }

function Rarity.of(price: number?, level: number?): Tier
	local value, limits = price, PRICE
	if level then
		value, limits = level, LEVEL
	end
	if value then
		for i, limit in limits do
			if value <= limit then
				return Rarity.Order[i]
			end
		end
		return "Mythic"
	end
	return "Legendary" -- neither sold nor earned by practice: given for something special
end

return Rarity
