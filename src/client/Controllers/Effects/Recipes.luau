--!strict
--[[
	What particle bursts look like. One recipe is one or more layers, each a ParticleEmitter that is asked for `count`
	particles at once. White layers with `tint` take the colour of the burst. All textures come with Roblox.
	The emitter looks along +Y of its attachment.
]]
local GLOW = "rbxasset://textures/particles/explosion01_implosion_main.dds" -- a soft dot
local RING = "rbxasset://textures/particles/explosion01_shockwave_main.dds" -- a soft thick ring
local HOOP = "rbxasset://textures/particles/forcefield_vortex_main.dds" -- a thin ring with glints
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local STAR = "rbxasset://textures/particles/sparkles_main.dds" -- eight rays
local SQUARE = "rbxasset://textures/particles/SquareParticle.png"

export type Layer = { count: number, tint: boolean?, props: { [string]: any } }
export type Recipe = { copies: number, seconds: number, layers: { Layer } }

local function seq(...: number): NumberSequence
	local list = { ... }
	if #list == 1 then
		return NumberSequence.new(list[1])
	end
	local points = {}
	for i, value in list do
		points[i] = NumberSequenceKeypoint.new((i - 1) / (#list - 1), value)
	end
	return NumberSequence.new(points)
end
local function range(a: number, b: number?): NumberRange
	return NumberRange.new(a, b or a)
end
local function paint(...: Color3): ColorSequence
	local list = { ... }
	if #list == 1 then
		return ColorSequence.new(list[1])
	end
	local points = {}
	for i, value in list do
		points[i] = ColorSequenceKeypoint.new((i - 1) / (#list - 1), value)
	end
	return ColorSequence.new(points)
end
local rgb = Color3.fromRGB

local TURN = range(0, 360)
local ALONG = Enum.ParticleOrientation.VelocityParallel
local FLAT = Enum.ParticleOrientation.VelocityPerpendicular

-- thin bright lines that fly apart
local function streaks(count: number, speed: NumberRange, size: number, spread: number, life: NumberRange): Layer
	return {
		count = count,
		tint = true,
		props = {
			Texture = GLOW,
			Orientation = ALONG,
			Squash = seq(1.6, 0.8),
			Size = seq(size, size * 0.7, 0),
			Transparency = seq(0, 0.1, 1),
			Lifetime = life,
			Speed = speed,
			SpreadAngle = Vector2.new(spread, spread),
			Drag = 5,
			LightEmission = 1,
			Brightness = 3,
		},
	}
end
-- one soft flash
local function flash(size: number, life: number, count: number?): Layer
	return {
		count = count or 1,
		tint = true,
		props = {
			Texture = GLOW,
			Size = seq(size * 0.6, size, size * 0.2),
			Transparency = seq(0.1, 0.35, 1),
			Lifetime = range(life),
			Speed = range(0),
			LightEmission = 1,
			Brightness = 2,
			ZOffset = 1,
		},
	}
end
-- one ring that opens; flat: lying on the ground
local function hoop(texture: string, size: number, life: number, flat: boolean): Layer
	return {
		count = 1,
		tint = true,
		props = {
			Texture = texture,
			Orientation = if flat then FLAT else Enum.ParticleOrientation.FacingCamera,
			Size = seq(size * 0.15, size * 0.8, size),
			Transparency = seq(0, 0.35, 1),
			Lifetime = range(life),
			Speed = range(if flat then 0.02 else 0),
			Rotation = TURN,
			LightEmission = 1,
			Brightness = 3,
			ZOffset = if flat then 0 else 0.5,
		},
	}
end
local function smoke(
	count: number,
	from: number,
	to: number,
	speed: NumberRange,
	spread: number,
	life: NumberRange,
	color: Color3,
	thin: number
): Layer
	return {
		count = count,
		props = {
			Texture = SMOKE,
			Color = paint(color),
			Size = seq(from, to),
			Transparency = seq(thin, thin + (1 - thin) * 0.4, 1),
			Lifetime = life,
			Speed = speed,
			SpreadAngle = Vector2.new(spread, spread),
			Drag = 4,
			Rotation = TURN,
			RotSpeed = range(-40, 40),
			LightInfluence = 1,
			LightEmission = 0,
		},
	}
end
local function flakes(
	count: number,
	colors: ColorSequence,
	size: number,
	speed: NumberRange,
	spread: number,
	life: NumberRange,
	fall: number
): Layer
	return {
		count = count,
		props = {
			Texture = SQUARE,
			Color = colors,
			Size = seq(size, size, size * 0.6),
			Transparency = seq(0, 0, 0.1, 1),
			Lifetime = life,
			Speed = speed,
			SpreadAngle = Vector2.new(spread, spread),
			Drag = 2.5,
			Acceleration = Vector3.new(0, fall, 0),
			Rotation = TURN,
			RotSpeed = range(-280, 280),
			LightInfluence = 0.4,
			LightEmission = 0.2,
		},
	}
end

local DUST, STONE = rgb(214, 199, 176), rgb(150, 138, 132)

local Recipes: { [string]: Recipe } = {
	-- hits: the flash says "landed", the streaks say where and which way
	Hit = { copies = 6, seconds = 0.45, layers = { streaks(9, range(20, 44), 0.9, 32, range(0.14, 0.3)), flash(3.4, 0.1) } },
	HitHeavy = {
		copies = 4,
		seconds = 0.6,
		layers = { streaks(18, range(26, 62), 1.25, 42, range(0.18, 0.42)), flash(6, 0.13), hoop(RING, 8, 0.24, false) },
	},
	Blocked = {
		copies = 4,
		seconds = 0.4,
		layers = { streaks(7, range(14, 30), 0.6, 60, range(0.1, 0.22)), hoop(HOOP, 4.5, 0.2, false) },
	},
	Parry = {
		copies = 3,
		seconds = 0.7,
		layers = {
			streaks(22, range(30, 64), 1.1, 180, range(0.2, 0.42)),
			hoop(RING, 13, 0.32, false),
			{
				count = 1,
				tint = true,
				props = {
					Texture = STAR,
					Size = seq(3, 9, 0),
					Transparency = seq(0, 0, 0.6),
					Lifetime = range(0.26),
					Speed = range(0),
					Rotation = TURN,
					RotSpeed = range(200),
					LightEmission = 1,
					Brightness = 5,
					ZOffset = 1.5,
				},
			},
		},
	},
	GuardBreak = {
		copies = 3,
		seconds = 0.7,
		layers = { streaks(16, range(18, 48), 1, 180, range(0.2, 0.4)), flash(7, 0.16), hoop(HOOP, 9, 0.3, false) },
	},
	-- the ground
	Dust = { copies = 5, seconds = 0.9, layers = { smoke(6, 1.2, 3.6, range(5, 13), 80, range(0.35, 0.75), DUST, 0.55) } },
	DustHeavy = {
		copies = 4,
		seconds = 1.3,
		layers = { smoke(14, 2, 6.5, range(10, 26), 84, range(0.5, 1.1), DUST, 0.45), hoop(RING, 13, 0.3, true) },
	},
	Slam = {
		copies = 3,
		seconds = 1.6,
		layers = {
			smoke(22, 2.5, 8, range(18, 44), 84, range(0.6, 1.3), DUST, 0.4),
			hoop(RING, 30, 0.42, true),
			streaks(14, range(24, 60), 1.2, 60, range(0.25, 0.5)),
			flash(9, 0.14),
		},
	},
	Rubble = { copies = 4, seconds = 1.4, layers = { smoke(9, 1.5, 5, range(3, 9), 70, range(0.7, 1.3), STONE, 0.5) } },
	Splinters = {
		copies = 5,
		seconds = 1.2,
		layers = {
			flakes(14, paint(rgb(196, 148, 92), rgb(122, 84, 52)), 0.45, range(10, 26), 70, range(0.5, 1), -60),
			smoke(4, 1, 3, range(2, 6), 80, range(0.4, 0.8), DUST, 0.6),
		},
	},
	-- moving
	DashLines = { copies = 5, seconds = 0.4, layers = { streaks(8, range(12, 34), 0.8, 24, range(0.14, 0.26)) } },
	-- the air is pushed down and out to the sides. The burst looks down.
	AirJump = {
		copies = 4,
		seconds = 0.6,
		layers = {
			smoke(12, 0.9, 2.9, range(9, 20), 85, range(0.28, 0.55), rgb(240, 245, 255), 0.35),
			streaks(8, range(16, 34), 0.8, 26, range(0.14, 0.28)),
			flash(3.2, 0.1),
		},
	},
	-- one puff of a slide; there is one every few hundredths of a second
	SlideDust = { copies = 12, seconds = 0.7, layers = { smoke(2, 0.7, 2.6, range(5, 13), 26, range(0.3, 0.65), DUST, 0.5) } },
	SlideSparks = { copies = 6, seconds = 0.3, layers = { streaks(3, range(16, 36), 0.5, 22, range(0.1, 0.24)) } },
	Hook = {
		copies = 4,
		seconds = 0.6,
		layers = { streaks(7, range(8, 22), 0.5, 70, range(0.12, 0.26)), smoke(3, 0.6, 2, range(2, 5), 60, range(0.25, 0.5), DUST, 0.5) },
	},
	Blink = {
		copies = 3,
		seconds = 0.5,
		layers = { hoop(HOOP, 7, 0.28, false), streaks(10, range(6, 22), 0.7, 180, range(0.18, 0.34)) },
	},
	Spawn = {
		copies = 3,
		seconds = 1.2,
		layers = {
			hoop(RING, 12, 0.5, true),
			{
				count = 14,
				tint = true,
				props = {
					Texture = STAR,
					Size = seq(0.3, 0.9, 0),
					Transparency = seq(0, 0.2, 1),
					Lifetime = range(0.6, 1.1),
					Speed = range(5, 13),
					SpreadAngle = Vector2.new(35, 35),
					Drag = 1.5,
					RotSpeed = range(-120, 120),
					LightEmission = 1,
					Brightness = 2,
				},
			},
		},
	},
	-- sparks that float up round whoever stands on a health pad
	Heal = {
		copies = 3,
		seconds = 1.5,
		layers = {
			hoop(RING, 11, 0.45, true),
			{
				count = 22,
				tint = true,
				props = {
					Texture = STAR,
					Size = seq(0.3, 0.8, 0),
					Transparency = seq(0, 0.1, 1),
					Lifetime = range(0.7, 1.4),
					Speed = range(4, 11),
					SpreadAngle = Vector2.new(28, 28),
					Drag = 1,
					Acceleration = Vector3.new(0, 5, 0),
					RotSpeed = range(-90, 90),
					LightEmission = 1,
					Brightness = 2,
				},
			},
		},
	},
	Pad = { copies = 3, seconds = 0.7, layers = { hoop(RING, 11, 0.35, true), streaks(12, range(26, 58), 1, 16, range(0.2, 0.42)) } },
	Steam = { copies = 4, seconds = 1.2, layers = { smoke(3, 0.8, 2.6, range(5, 10), 14, range(0.5, 1), rgb(236, 240, 250), 0.6) } },
	Eruption = {
		copies = 3,
		seconds = 1.6,
		layers = {
			smoke(24, 2, 7, range(36, 80), 12, range(0.5, 1.1), rgb(240, 238, 246), 0.35),
			streaks(18, range(50, 95), 1.2, 9, range(0.25, 0.5)),
			hoop(RING, 16, 0.35, true),
		},
	},
	-- eliminations
	Out = {
		copies = 3,
		seconds = 1.2,
		layers = { streaks(26, range(24, 70), 1.4, 180, range(0.3, 0.65)), hoop(RING, 20, 0.42, false), flash(11, 0.18) },
	},
	Embers = {
		copies = 2,
		seconds = 2.4,
		layers = {
			{
				count = 44,
				props = {
					Texture = GLOW,
					Color = paint(rgb(255, 226, 140), rgb(255, 128, 44), rgb(150, 28, 16)),
					Size = seq(0.7, 0.4, 0),
					Transparency = seq(0, 0, 1),
					Lifetime = range(0.9, 2.1),
					Speed = range(4, 15),
					SpreadAngle = Vector2.new(180, 180),
					Drag = 1.6,
					Acceleration = Vector3.new(0, 11, 0),
					LightEmission = 1,
					Brightness = 3,
				},
			},
			smoke(8, 2, 6, range(3, 9), 180, range(0.7, 1.3), rgb(70, 54, 58), 0.55),
		},
	},
	Petals = {
		copies = 2,
		seconds = 3,
		layers = { flakes(38, paint(rgb(255, 198, 220), rgb(255, 138, 178)), 0.55, range(7, 20), 180, range(1.4, 2.8), -5) },
	},
	Frost = {
		copies = 2,
		seconds = 2,
		layers = {
			smoke(14, 2, 6.5, range(5, 14), 180, range(0.7, 1.5), rgb(206, 236, 255), 0.5),
			{
				count = 20,
				props = {
					Texture = STAR,
					Color = paint(rgb(255, 255, 255), rgb(130, 206, 255)),
					Size = seq(0.9, 0.5, 0),
					Transparency = seq(0, 0.2, 1),
					Lifetime = range(0.6, 1.5),
					Speed = range(5, 17),
					SpreadAngle = Vector2.new(180, 180),
					Drag = 2.5,
					Acceleration = Vector3.new(0, -6, 0),
					RotSpeed = range(-90, 90),
					LightEmission = 0.9,
				},
			},
		},
	},
	Confetti = {
		copies = 2,
		seconds = 2.6,
		layers = {
			flakes(14, paint(rgb(255, 84, 112)), 0.5, range(18, 40), 60, range(1.2, 2.3), -20),
			flakes(14, paint(rgb(255, 208, 74)), 0.5, range(18, 40), 60, range(1.2, 2.3), -20),
			flakes(14, paint(rgb(84, 196, 255)), 0.5, range(18, 40), 60, range(1.2, 2.3), -20),
			flakes(14, paint(rgb(138, 232, 130)), 0.5, range(18, 40), 60, range(1.2, 2.3), -20),
		},
	},
}

return Recipes
