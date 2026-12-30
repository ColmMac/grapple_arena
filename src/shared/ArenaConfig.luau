--!strict
-- How the arena behaves. Where everything is: ArenaLayout.json.
local ArenaConfig = {}

ArenaConfig.Bridge = {
	PlankHealth = 90, -- heavy, charged and special attacks and shockwaves damage planks they pass; lights do not
	CrackAt = 0.5, -- share of health at which a plank looks cracked
	FallDelay = 0.35,
	RestoreAfter = 18,
}

ArenaConfig.Pad = { FlightTime = 1.05, Cooldown = 0.6 } -- the launch speed follows from the target and gravity

ArenaConfig.Vent = { Every = 13, Warning = 1.4, Active = 0.7, Damage = 9, Lift = 78, Push = 12 }

export type EventDef = {
	id: string,
	name: string,
	detail: string,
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
			detail = "Brace against the gust.",
			warning = 4,
			duration = 12,
			weight = 2,
			values = { push = 26 },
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
			values = {},
		},
	} :: { EventDef },
}

return ArenaConfig
