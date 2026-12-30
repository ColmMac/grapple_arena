--!strict
-- How the arena behaves. Where everything is: ArenaLayout.luau.
local ArenaConfig = {}

ArenaConfig.Bridge = {
	PlankHealth = 90, -- heavy, charged and special attacks and shockwaves damage planks they pass; lights do not
	CrackAt = 0.5, -- share of health at which a plank looks cracked
	FallDelay = 0.35,
	RestoreAfter = 18, -- later if somebody is in the way
}

ArenaConfig.Pad = {
	FlightTime = 1.05, -- at normal gravity; the launch speed follows from the target and gravity
	Cooldown = 0.6, -- per fighter; it also has to step off a pad before the same one throws it again
	Reach = 4.6, -- how far above the pad the middle of a body still counts as standing on it
}

-- Green circles that heal whoever is hurt and steps on one, and then have to recharge. Where: `healthPads` in the layouts.
ArenaConfig.HealthPad = {
	Heal = 25, -- of 100, at once
	Recharge = 25, -- seconds; each pad has its own
	Reach = 5, -- how far above it the middle of a body still counts: a low pass on the rope does, a high jump does not
	BotsBelow = 45, -- health at which a bot goes looking for one
	BotsWithin = 95, -- studs from which it does
}

-- Worn things that are taken off in the arena: a sword on the hip or a bag on the back hides which weapon somebody fights
-- with. Names of Enum.AccessoryType. An empty list leaves every avatar as it is.
ArenaConfig.HiddenAccessories = { "Back", "Waist", "Shoulder" }

ArenaConfig.Vent = {
	First = 9, -- seconds into the match; the vents take turns, a quarter of `Every` apart
	Every = 13,
	Warning = 1.4,
	Active = 0.7,
	Height = 9, -- how far up the blast reaches
	Damage = 9,
	Lift = 78,
	Push = 12,
}

ArenaConfig.Mover = { ServerRate = 15 } -- times a second the server moves its copy; clients do it every frame

export type EventDef = {
	id: string,
	name: string,
	detail: string, -- {direction} is filled in for the wind
	warning: number,
	duration: number,
	weight: number,
	values: { [string]: number },
}

ArenaConfig.Events = {
	Enabled = true,
	First = 50, -- seconds into the match
	Every = 55, -- from the end of one to the warning of the next
	QuietAtEnd = 15, -- no event starts this close to the end
	List = {
		{
			id = "LowGravity",
			name = "LOW GRAVITY",
			detail = "Jumps go further. So do you.",
			warning = 4,
			duration = 18,
			weight = 3,
			values = { gravity = 0.45 },
		},
		{
			id = "FallingPlatforms",
			name = "FALLING PLATFORMS",
			detail = "The high ground will not hold.",
			warning = 4,
			duration = 16,
			weight = 3,
			values = { shake = 2.5, stagger = 1.5 },
		},
		{
			id = "WindSurge",
			name = "WIND SURGE",
			detail = "A gale is blowing {direction}.",
			warning = 4,
			duration = 12,
			weight = 2,
			values = { push = 7, air = 11 }, -- studs a second it carries you on the ground and in the air; walking is 18
		},
		{
			id = "DoubleImpact",
			name = "DOUBLE IMPACT",
			detail = "Every hit launches harder.",
			warning = 3,
			duration = 15,
			weight = 2,
			values = { knockback = 1.6 },
		},
		{
			id = "CentralCollapse",
			name = "CENTRAL COLLAPSE",
			detail = "Get off the core!",
			warning = 5,
			duration = 15,
			weight = 2,
			values = { stagger = 0.12 }, -- the wedges shake through the warning, then go one after another
		},
	} :: { EventDef },
}

return ArenaConfig
