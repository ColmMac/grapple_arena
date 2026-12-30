--!strict
--[[
	Currency, weapon mastery, challenges and cosmetics. Nothing here changes how anybody fights.
	Rules that use these numbers are in Util/ProgressionRules.luau.
]]
local ProgressionConfig = {}

ProgressionConfig.CurrencyName = "Shards"

export type Look = { color: Color3?, material: string?, reflectance: number? }
export type Cosmetic = {
	id: string,
	kind: "Skin" | "Trail" | "ElimEffect" | "Title" | "Inspect" | "Badge",
	name: string,
	description: string,
	weapon: string?, -- skins and mastery rewards
	price: number?, -- in Shards; nil when it cannot be bought
	mastery: { weapon: string, level: number }?, -- unlocked at this level
	parts: { [string]: Look }?, -- skins: weapon part name (Blade, Edge, Guard, Grip, Gem) -> look
	colors: { Color3 }?, -- trails and effects
	style: string?, -- which effect or inspect animation to play
}

-- Where a cosmetic is worn. "Skin" slots are per weapon: "Skin:Spear". One cosmetic per slot.
ProgressionConfig.Slots =
	{ "Trail", "ElimEffect", "Title", "Inspect", "Badge", "Skin:Greatsword", "Skin:DualDaggers", "Skin:Spear", "Skin:BattleAxe" }

function ProgressionConfig.slotOf(cosmetic: Cosmetic): string
	return if cosmetic.kind == "Skin" then `Skin:{cosmetic.weapon}` else cosmetic.kind
end

ProgressionConfig.Rewards = {
	Participation = 40, -- scaled by the share of the match played
	Elimination = 10,
	Assist = 5,
	Placement = { 75, 45, 30 },
}

ProgressionConfig.Mastery =
	{ MaxLevel = 20, BaseXp = 100, Growth = 1.18, XpPerMatch = 40, XpPerElimination = 15, XpPerAssist = 6, XpPerWin = 60 }

ProgressionConfig.Cosmetics = {} :: { [string]: Cosmetic }
ProgressionConfig.Challenges = {} :: { { id: string, text: string, stat: string, goal: number, reward: number } }

return ProgressionConfig
