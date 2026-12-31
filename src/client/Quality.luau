--!strict
--[[
	The settings that trade looks for speed, and the three presets of the Performance page. A preset is not saved: it is only a
	name for a set of values, so changing one of them by hand leaves it, and choosing them all by hand arrives at it.

	None of them may change what a fight looks like to the one who aims: haze, solid things, hook points and whatever is within reach
	of the hook stay the same for everybody.
]]
local Quality = {}

export type Values = { [string]: any }

Quality.Order = { "Low", "Medium", "High" }
Quality.Custom = "Custom" -- none of the presets

-- High is the same as State.DefaultSettings
Quality.Presets = {
	Low = {
		Shadows = false,
		GlowEffects = false,
		MapLights = "Few",
		SceneryDistance = "Near",
		MapMotion = false,
		FullEffects = false,
		FarAnimation = false,
	},
	Medium = {
		Shadows = true,
		GlowEffects = false,
		MapLights = "Some",
		SceneryDistance = "Medium",
		MapMotion = true,
		FullEffects = true,
		FarAnimation = false,
	},
	High = {
		Shadows = true,
		GlowEffects = true,
		MapLights = "All",
		SceneryDistance = "Far",
		MapMotion = true,
		FullEffects = true,
		FarAnimation = true,
	},
} :: { [string]: Values }

-- Which preset these settings are
function Quality.of(settings: Values): string
	for _, id in Quality.Order do
		local same = true
		for name, value in Quality.Presets[id] do
			same = same and settings[name] == value
		end
		if same then
			return id
		end
	end
	return Quality.Custom
end

-- Fewer particles, ribbons and flashes: to be faster, or because the player wants less movement
function Quality.lean(settings: Values): boolean
	return settings.ReducedEffects == true or settings.FullEffects == false
end

return Quality
