--!strict
--[[
	Things that could be sold for Robux. Cosmetic only: never damage, speed, Shards for sale or any other advantage.
	Switched off. An id of 0 means "not created yet": the shop hides it and the server ignores it. How to switch it on:
	docs/MONETIZATION.md.

	`grants` lists cosmetic ids from ProgressionConfig. An item with nothing to grant is a plan, not a product: the server
	refuses to sell it even with an id.
]]
export type Item = { key: string, id: number, name: string, description: string, grants: { string } }

local MonetizationConfig = {
	Enabled = false,

	-- Bought once, owned for good on every server
	GamePasses = {
		{
			key = "FoundersBundle",
			id = 0,
			name = "Founder's Bundle",
			description = "One skin for every weapon, the Thunderhead trail and the Crown badge.",
			grants = { "SkinGlacier", "SkinMoonpetal", "SkinStormcaller", "SkinFrostbite", "TrailThunderhead", "BadgeCrown" },
		},
		{
			key = "ForgeBundle",
			id = 0,
			name = "Forge Bundle",
			description = "The four hottest skins, one for every weapon, and the Embers effect.",
			grants = { "SkinMoltenCore", "SkinHotWire", "SkinDeepCurrent", "SkinMagmaSplitter", "ElimEmbers" },
		},
		{
			key = "EmotePack",
			id = 0,
			name = "Emote Pack",
			description = "Planned: needs an Emote kind in ProgressionConfig and animations first.",
			grants = {},
		},
		{
			key = "VictoryPosePack",
			id = 0,
			name = "Victory Pose Pack",
			description = "Planned: needs a VictoryPose kind in ProgressionConfig and a winner's scene first.",
			grants = {},
		},
	} :: { Item },

	-- Bought through ProcessReceipt
	Products = {
		{ key = "SkinMoltenCore", id = 0, name = "Molten Core", description = "A Greatsword skin.", grants = { "SkinMoltenCore" } },
		{ key = "SkinHotWire", id = 0, name = "Hot Wire", description = "A Dual Daggers skin.", grants = { "SkinHotWire" } },
		{ key = "SkinDeepCurrent", id = 0, name = "Deep Current", description = "A Spear skin.", grants = { "SkinDeepCurrent" } },
		{
			key = "SkinMagmaSplitter",
			id = 0,
			name = "Magma Splitter",
			description = "A Battle Axe skin.",
			grants = { "SkinMagmaSplitter" },
		},
		{
			key = "EffectPair",
			id = 0,
			name = "Petals and Deep Freeze",
			description = "Two elimination effects.",
			grants = { "ElimPetals", "ElimFrost" },
		},
		{
			key = "TrailPair",
			id = 0,
			name = "Sunset and Ultraviolet",
			description = "Two weapon trails.",
			grants = { "TrailSunset", "TrailUltraviolet" },
		},
	} :: { Item },
}

return MonetizationConfig
