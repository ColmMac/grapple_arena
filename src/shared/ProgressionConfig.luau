--!strict
--[[
	Currency, weapon mastery, challenges and cosmetics. Nothing here changes how anybody fights.
	Rules that use these numbers are in Util/ProgressionRules.luau.

	How long things take (worked out by tests/systems.luau, which fails if these lines stop being true). An ordinary match is
	6 eliminations, half of them bots, 3 assists and an average placing; with the pauses in between that is about 10 matches an hour.
	  an ordinary match     about 125 Shards, so 1300 an hour, and up to 280 a day more from challenges
	  first skin (350)      3 matches
	  everything for sale   about 25 hours
	  mastery level 5       4 matches with that weapon, level 10 about 12
	  mastery level 20      about 80 matches, 8 hours with one weapon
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
export type Challenge = {
	id: string,
	text: string,
	stat: string, -- counted by ProgressionService: see `Tally` there
	goal: number,
	reward: number,
	group: number, -- every day has one challenge from each group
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
	TeamWin = 50, -- in place of a placing, for everybody on the team that won
	PlacementShare = 0.5, -- placing and winning only count after playing at least this share of the match as long as it lasted
	LeastShare = 0.1, -- and this share of a whole one, so that a match that broke up at once counts for nothing
	LeaverShare = 0.5, -- what is left of the elimination and assist rewards for somebody who walks out
}

ProgressionConfig.Mastery =
	{ MaxLevel = 20, BaseXp = 100, Growth = 1.18, XpPerMatch = 40, XpPerElimination = 15, XpPerAssist = 6, XpPerWin = 60 }

local rgb = Color3.fromRGB
local function look(color: Color3, material: string, reflectance: number?): Look
	return { color = color, material = material, reflectance = reflectance }
end

local list: { Cosmetic } = {}
local function add(cosmetic: Cosmetic)
	table.insert(list, cosmetic)
end
local function skin(
	id: string,
	weapon: string,
	name: string,
	description: string,
	cost: { price: number?, level: number? },
	parts: { [string]: Look }
)
	add({
		id = id,
		kind = "Skin",
		name = name,
		description = description,
		weapon = weapon,
		price = cost.price,
		mastery = if cost.level then { weapon = weapon, level = cost.level } else nil,
		parts = parts,
	})
end

-- Skins: for each weapon three to buy and two to earn by using it ----------------------------------
skin("SkinOldCampaigner", "Greatsword", "Old Campaigner", "Rust is just experience.", { price = 350 }, {
	Blade = look(rgb(134, 98, 78), "CorrodedMetal"),
	Edge = look(rgb(196, 176, 156), "Metal"),
	Guard = look(rgb(92, 70, 58), "CorrodedMetal"),
	Grip = look(rgb(84, 58, 40), "Fabric"),
	Gem = look(rgb(190, 120, 60), "SmoothPlastic"),
})
skin("SkinGlacier", "Greatsword", "Glacier", "Keep it out of the sun.", { price = 1200 }, {
	Blade = look(rgb(150, 210, 240), "Ice", 0.15),
	Edge = look(rgb(225, 248, 255), "Neon"),
	Guard = look(rgb(70, 110, 150), "Metal", 0.1),
	Grip = look(rgb(46, 66, 92), "Fabric"),
	Gem = look(rgb(120, 230, 255), "Neon"),
})
skin("SkinMoltenCore", "Greatsword", "Molten Core", "Forged this morning. Still going.", { price = 2800 }, {
	Blade = look(rgb(44, 34, 34), "CrackedLava"),
	Edge = look(rgb(255, 122, 30), "Neon"),
	Guard = look(rgb(38, 32, 36), "Basalt"),
	Grip = look(rgb(60, 40, 36), "Fabric"),
	Gem = look(rgb(255, 180, 60), "Neon"),
})
skin("SkinKingsgold", "Greatsword", "Kingsgold", "For people who are used to being looked at.", { level = 8 }, {
	Blade = look(rgb(240, 196, 92), "Foil", 0.25),
	Edge = look(rgb(255, 240, 190), "Metal", 0.3),
	Guard = look(rgb(200, 146, 48), "Metal", 0.2),
	Grip = look(rgb(110, 30, 44), "Fabric"),
	Gem = look(rgb(220, 40, 70), "Glass", 0.2),
})
skin("SkinEventide", "Greatsword", "Eventide", "The last light of a long day.", { level = 16 }, {
	Blade = look(rgb(58, 44, 96), "Marble", 0.1),
	Edge = look(rgb(255, 150, 190), "Neon"),
	Guard = look(rgb(104, 74, 150), "Metal", 0.15),
	Grip = look(rgb(34, 28, 56), "Fabric"),
	Gem = look(rgb(255, 196, 130), "Neon"),
})

skin("SkinCopperhead", "DualDaggers", "Copperhead", "Small, bright and bad-tempered.", { price = 350 }, {
	Blade = look(rgb(198, 118, 74), "Metal", 0.15),
	Edge = look(rgb(240, 190, 150), "Metal", 0.2),
	Guard = look(rgb(110, 66, 44), "Metal"),
	Grip = look(rgb(70, 50, 38), "Fabric"),
	Gem = look(rgb(90, 200, 120), "Glass"),
})
skin("SkinMoonpetal", "DualDaggers", "Moonpetal", "Cuts like a rumour.", { price = 1200 }, {
	Blade = look(rgb(236, 214, 236), "Marble", 0.1),
	Edge = look(rgb(255, 176, 214), "Neon"),
	Guard = look(rgb(170, 150, 200), "Metal", 0.15),
	Grip = look(rgb(96, 70, 110), "Fabric"),
	Gem = look(rgb(255, 210, 235), "Neon"),
})
skin("SkinHotWire", "DualDaggers", "Hot Wire", "Do not hold by the bright end.", { price = 2800 }, {
	Blade = look(rgb(26, 28, 34), "DiamondPlate", 0.1),
	Edge = look(rgb(255, 60, 90), "Neon"),
	Guard = look(rgb(50, 54, 64), "Metal", 0.1),
	Grip = look(rgb(20, 20, 24), "SmoothPlastic"),
	Gem = look(rgb(80, 240, 255), "Neon"),
})
skin("SkinWasp", "DualDaggers", "Wasp", "Two stings are better than one.", { level = 8 }, {
	Blade = look(rgb(250, 200, 40), "Metal", 0.15),
	Edge = look(rgb(40, 36, 30), "Metal"),
	Guard = look(rgb(36, 32, 28), "SmoothPlastic"),
	Grip = look(rgb(250, 200, 40), "Fabric"),
	Gem = look(rgb(255, 120, 30), "Glass"),
})
skin("SkinNightglass", "DualDaggers", "Nightglass", "You will see it when it is too late.", { level = 16 }, {
	Blade = look(rgb(30, 34, 60), "Glass", 0.3),
	Edge = look(rgb(120, 140, 255), "Neon"),
	Guard = look(rgb(22, 24, 40), "Metal", 0.2),
	Grip = look(rgb(18, 18, 30), "Fabric"),
	Gem = look(rgb(180, 150, 255), "Neon"),
})

skin("SkinDriftwood", "Spear", "Driftwood", "Found on a beach. Improved.", { price = 350 }, {
	Blade = look(rgb(214, 204, 186), "Slate"),
	Edge = look(rgb(240, 234, 220), "Marble"),
	Guard = look(rgb(150, 130, 104), "Fabric"),
	Grip = look(rgb(142, 116, 88), "Wood"),
	Gem = look(rgb(110, 190, 190), "Glass"),
})
skin("SkinStormcaller", "Spear", "Stormcaller", "Please stand well away from tall people.", { price = 1200 }, {
	Blade = look(rgb(90, 104, 130), "Metal", 0.2),
	Edge = look(rgb(255, 240, 130), "Neon"),
	Guard = look(rgb(60, 70, 96), "Metal", 0.1),
	Grip = look(rgb(44, 50, 70), "Fabric"),
	Gem = look(rgb(150, 200, 255), "Neon"),
})
skin("SkinDeepCurrent", "Spear", "Deep Current", "It pulls a little to the left.", { price = 2800 }, {
	Blade = look(rgb(20, 90, 120), "Glass", 0.2),
	Edge = look(rgb(70, 255, 220), "Neon"),
	Guard = look(rgb(16, 56, 80), "Metal", 0.2),
	Grip = look(rgb(12, 36, 54), "Fabric"),
	Gem = look(rgb(120, 255, 200), "Neon"),
})
skin("SkinJadeReed", "Spear", "Jade Reed", "Bends for nobody.", { level = 8 }, {
	Blade = look(rgb(94, 180, 130), "Marble", 0.15),
	Edge = look(rgb(196, 240, 210), "Marble", 0.2),
	Guard = look(rgb(214, 176, 90), "Metal", 0.2),
	Grip = look(rgb(50, 92, 70), "Wood"),
	Gem = look(rgb(240, 214, 130), "Glass", 0.1),
})
skin("SkinSunpiercer", "Spear", "Sunpiercer", "Point towards enemy, not towards sky.", { level = 16 }, {
	Blade = look(rgb(255, 232, 170), "Foil", 0.2),
	Edge = look(rgb(255, 214, 90), "Neon"),
	Guard = look(rgb(240, 240, 236), "Marble"),
	Grip = look(rgb(232, 226, 214), "Fabric"),
	Gem = look(rgb(255, 150, 60), "Neon"),
})

skin("SkinLumberjack", "BattleAxe", "Lumberjack", "It was made for trees. Trees are slower.", { price = 350 }, {
	Blade = look(rgb(150, 156, 162), "Metal"),
	Edge = look(rgb(226, 230, 234), "Metal", 0.2),
	Guard = look(rgb(176, 52, 44), "SmoothPlastic"),
	Grip = look(rgb(166, 118, 70), "WoodPlanks"),
	Gem = look(rgb(60, 60, 64), "Metal"),
})
skin("SkinFrostbite", "BattleAxe", "Frostbite", "Leaves you numb, then leaves you.", { price = 1200 }, {
	Blade = look(rgb(180, 220, 236), "Ice", 0.1),
	Edge = look(rgb(240, 252, 255), "Neon"),
	Guard = look(rgb(88, 104, 124), "Slate"),
	Grip = look(rgb(196, 190, 182), "Fabric"),
	Gem = look(rgb(110, 200, 255), "Neon"),
})
skin("SkinMagmaSplitter", "BattleAxe", "Magma Splitter", "Both halves will be warm.", { price = 2800 }, {
	Blade = look(rgb(52, 38, 36), "Basalt"),
	Edge = look(rgb(255, 90, 40), "Neon"),
	Guard = look(rgb(70, 44, 38), "CrackedLava"),
	Grip = look(rgb(36, 28, 28), "Fabric"),
	Gem = look(rgb(255, 210, 90), "Neon"),
})
skin("SkinBrassBell", "BattleAxe", "Brass Bell", "Everybody hears when it lands.", { level = 8 }, {
	Blade = look(rgb(206, 164, 84), "Metal", 0.25),
	Edge = look(rgb(250, 226, 160), "Metal", 0.3),
	Guard = look(rgb(120, 86, 40), "Metal", 0.1),
	Grip = look(rgb(66, 40, 30), "Fabric"),
	Gem = look(rgb(70, 160, 150), "Glass", 0.1),
})
skin("SkinDragonTooth", "BattleAxe", "Dragon Tooth", "The dragon was not using it any more.", { level = 16 }, {
	Blade = look(rgb(236, 226, 204), "Marble"),
	Edge = look(rgb(120, 255, 130), "Neon"),
	Guard = look(rgb(48, 78, 56), "Slate"),
	Grip = look(rgb(56, 42, 34), "Fabric"),
	Gem = look(rgb(170, 255, 110), "Neon"),
})

-- Trails: the colours run from the newest part of the trail to the oldest -------------------------------
local function trail(
	id: string,
	name: string,
	description: string,
	price: number?,
	mastery: { weapon: string, level: number }?,
	colors: { Color3 }
)
	add({ id = id, kind = "Trail", name = name, description = description, price = price, mastery = mastery, colors = colors })
end
trail("TrailEmber", "Ember", "Warm and getting warmer.", 250, nil, { rgb(255, 214, 120), rgb(255, 96, 32) })
trail("TrailFrost", "Frost", "A cold line through the air.", 250, nil, { rgb(240, 252, 255), rgb(110, 190, 255) })
trail("TrailMeadow", "Meadow", "Smells faintly of cut grass.", 400, nil, { rgb(230, 255, 160), rgb(70, 200, 110) })
trail("TrailSunset", "Sunset", "Best seen on the way down.", 600, nil, { rgb(255, 200, 120), rgb(255, 100, 130), rgb(130, 80, 200) })
trail("TrailUltraviolet", "Ultraviolet", "Wear sun cream.", 900, nil, { rgb(230, 170, 255), rgb(130, 50, 255) })
trail("TrailThunderhead", "Thunderhead", "Dark cloud, bright edges.", 1400, nil, { rgb(255, 250, 190), rgb(90, 120, 200), rgb(40, 46, 80) })
trail(
	"TrailGilded",
	"Gilded",
	"Every swing worth its weight.",
	nil,
	{ weapon = "Greatsword", level = 12 },
	{ rgb(255, 246, 200), rgb(240, 180, 60) }
)
trail(
	"TrailGhost",
	"Ghost",
	"Hardly there at all.",
	nil,
	{ weapon = "DualDaggers", level = 12 },
	{ rgb(255, 255, 255), rgb(170, 230, 220) }
)

-- Elimination effects: `style` picks the effect, the colours tint it --------------------------------------
local function effect(
	style: string,
	name: string,
	description: string,
	price: number?,
	mastery: { weapon: string, level: number }?,
	colors: { Color3 }
)
	add({
		id = `Elim{style}`,
		kind = "ElimEffect",
		name = name,
		description = description,
		price = price,
		mastery = mastery,
		colors = colors,
		style = style,
	})
end
effect("Shatter", "Shatter", "They were more fragile than they looked.", 500, nil, { rgb(210, 235, 255), rgb(120, 170, 220) })
effect("Embers", "Embers", "Out like a campfire.", 500, nil, { rgb(255, 190, 80), rgb(255, 80, 30) })
effect("Petals", "Petals", "A gentle goodbye.", 900, nil, { rgb(255, 190, 215), rgb(255, 120, 170) })
effect("Frost", "Deep Freeze", "Chilled, then served.", 900, nil, { rgb(240, 252, 255), rgb(120, 200, 255) })
effect("Lightning", "Lightning", "It does strike twice.", nil, { weapon = "Spear", level = 12 }, { rgb(255, 250, 180), rgb(130, 170, 255) })
effect("Confetti", "Confetti", "Congratulations to you. Commiserations to them.", nil, { weapon = "BattleAxe", level = 12 }, {
	rgb(255, 90, 90),
	rgb(255, 210, 70),
	rgb(90, 220, 140),
	rgb(90, 160, 255),
})

-- Titles --------------------------------------------------------------------------------------------------
local function title(id: string, name: string, description: string, price: number?, mastery: { weapon: string, level: number }?)
	add({ id = id, kind = "Title", name = name, description = description, price = price, mastery = mastery })
end
title("TitleFreshLegs", "Fresh Legs", "Everybody starts somewhere.", 100)
title("TitleEdgeWalker", "Edge Walker", "Comfortable where others are not.", 300)
title("TitleCloudHopper", "Cloud Hopper", "Knows every launch pad by name.", 300)
title("TitleGiantFeller", "Giant Feller", "The bigger they are.", 600)
title("TitleStormChaser", "Storm Chaser", "Likes it when the wind picks up.", 800)
title("TitleImmovable", "Immovable", "Mostly true.", 1500)
title("TitleSwordmaster", "Greatsword Master", "Level 20 with the Greatsword.", nil, { weapon = "Greatsword", level = 20 })
title("TitleKnifemaster", "Dagger Master", "Level 20 with the Dual Daggers.", nil, { weapon = "DualDaggers", level = 20 })
title("TitleSpearmaster", "Spear Master", "Level 20 with the Spear.", nil, { weapon = "Spear", level = 20 })
title("TitleAxemaster", "Axe Master", "Level 20 with the Battle Axe.", nil, { weapon = "BattleAxe", level = 20 })

-- Inspect styles: `style` picks the animation ---------------------------------------------------------------
local function inspect(id: string, style: string, name: string, description: string, price: number)
	add({ id = id, kind = "Inspect", name = name, description = description, price = price, style = style })
end
inspect("InspectSpin", "Spin", "Spin", "A quick turn round the wrist.", 300)
inspect("InspectSalute", "Salute", "Salute", "Manners first.", 300)
inspect("InspectToss", "Toss", "Toss", "Up it goes. Catch it.", 600)
inspect("InspectFlourish", "Flourish", "Flourish", "Entirely unnecessary. Lovely.", 1000)

-- Badges next to the name: `style` is the symbol, drawn by the interface -------------------------------------
local function badge(
	id: string,
	style: string,
	name: string,
	description: string,
	color: Color3,
	price: number?,
	mastery: { weapon: string, level: number }?
)
	add({
		id = id,
		kind = "Badge",
		name = name,
		description = description,
		price = price,
		mastery = mastery,
		colors = { color },
		style = style,
	})
end
badge("BadgeSpark", "Spark", "Spark", "Small but bright.", rgb(255, 210, 90), 200)
badge("BadgeAnchor", "Anchor", "Anchor", "Not going anywhere.", rgb(120, 190, 255), 500)
badge("BadgeCrown", "Crown", "Crown", "Heavy, they say.", rgb(255, 196, 60), 2000)
badge("BadgeBlade", "Blade", "Blade", "Level 5 with the Greatsword.", rgb(255, 168, 64), nil, { weapon = "Greatsword", level = 5 })
badge("BadgeFang", "Fang", "Fang", "Level 5 with the Dual Daggers.", rgb(92, 240, 200), nil, { weapon = "DualDaggers", level = 5 })
badge("BadgePoint", "Point", "Point", "Level 5 with the Spear.", rgb(110, 178, 255), nil, { weapon = "Spear", level = 5 })
badge("BadgeCleaver", "Cleaver", "Cleaver", "Level 5 with the Battle Axe.", rgb(255, 92, 86), nil, { weapon = "BattleAxe", level = 5 })

ProgressionConfig.Cosmetics = {} :: { [string]: Cosmetic }
ProgressionConfig.CosmeticOrder = {} :: { string } -- ids in the order they are listed above, for the interface
for _, cosmetic in list do
	assert(not ProgressionConfig.Cosmetics[cosmetic.id], `two cosmetics are called {cosmetic.id}`)
	ProgressionConfig.Cosmetics[cosmetic.id] = cosmetic
	table.insert(ProgressionConfig.CosmeticOrder, cosmetic.id)
end

--[[
	Daily challenges. Everybody gets the same three each day, one from each group: something you do anyway, something that takes
	eliminations, something particular. Counted when a match ends.
]]
ProgressionConfig.Challenges = {
	{ id = "Matches3", text = "Finish 3 matches", stat = "matches", goal = 3, reward = 60, group = 1 },
	{ id = "Damage1500", text = "Deal 1,500 damage", stat = "damage", goal = 1500, reward = 60, group = 1 },
	{ id = "Assists6", text = "Get 6 assists", stat = "assists", goal = 6, reward = 60, group = 1 },
	{ id = "TopThree2", text = "Finish in the top three twice", stat = "topThree", goal = 2, reward = 70, group = 1 },
	{ id = "Damage3000", text = "Deal 3,000 damage", stat = "damage", goal = 3000, reward = 90, group = 1 },

	{ id = "Eliminate12", text = "Eliminate 12 opponents", stat = "eliminations", goal = 12, reward = 80, group = 2 },
	{ id = "RingOut5", text = "Knock 5 opponents off the arena", stat = "ringOuts", goal = 5, reward = 80, group = 2 },
	{ id = "Eliminate20", text = "Eliminate 20 opponents", stat = "eliminations", goal = 20, reward = 110, group = 2 },
	{ id = "RingOut8", text = "Knock 8 opponents off the arena", stat = "ringOuts", goal = 8, reward = 110, group = 2 },

	{ id = "Greatsword6", text = "Eliminate 6 with the Greatsword", stat = "Greatsword", goal = 6, reward = 70, group = 3 },
	{ id = "DualDaggers6", text = "Eliminate 6 with the Dual Daggers", stat = "DualDaggers", goal = 6, reward = 70, group = 3 },
	{ id = "Spear6", text = "Eliminate 6 with the Spear", stat = "Spear", goal = 6, reward = 70, group = 3 },
	{ id = "BattleAxe6", text = "Eliminate 6 with the Battle Axe", stat = "BattleAxe", goal = 6, reward = 70, group = 3 },
	{ id = "Streak2", text = "Eliminate 3 without falling, twice", stat = "streaks", goal = 2, reward = 80, group = 3 },
	{ id = "Double3", text = "Eliminate 2 in quick succession, 3 times", stat = "multiKills", goal = 3, reward = 80, group = 3 },
	{ id = "Win1", text = "Win a match", stat = "wins", goal = 1, reward = 80, group = 3 },
} :: { Challenge }

return ProgressionConfig
