--!strict
--[[
	What the air looks like during an arena event: streaks when the wind blows, motes that drift up when gravity is low,
	sparks when hits launch harder. It is made round the camera only, so it costs the same however large the arena is.
]]
local Pieces = require(script.Parent.Pieces)

local GLOW = "rbxasset://textures/particles/explosion01_implosion_main.dds"
local BOX = Vector3.new(130, 50, 130) -- motes appear in a box of this size round the camera
local WIND_SPEED = 95

local Weather = {}

local random = Random.new()
local air: Part?
local emitter: ParticleEmitter?
local active: string? = nil
local due = 0

local LOOKS: { [string]: { color: ColorSequence, rate: number, speed: NumberRange, size: number, light: number } } = {
	LowGravity = {
		color = ColorSequence.new(Color3.fromRGB(206, 190, 255), Color3.fromRGB(130, 214, 255)),
		rate = 46,
		speed = NumberRange.new(3, 8),
		size = 0.42,
		light = 1,
	},
	DoubleImpact = {
		color = ColorSequence.new(Color3.fromRGB(255, 176, 96), Color3.fromRGB(255, 70, 60)),
		rate = 34,
		speed = NumberRange.new(5, 12),
		size = 0.34,
		light = 1,
	},
	CentralCollapse = {
		color = ColorSequence.new(Color3.fromRGB(196, 178, 160)),
		rate = 26,
		speed = NumberRange.new(1, 4),
		size = 0.6,
		light = 0,
	},
}

local function prepare(): (Part, ParticleEmitter)
	if air and emitter then
		return air, emitter
	end
	local p = Instance.new("Part")
	p.Name = "Air"
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
	p.Transparency = 1
	p.Size = BOX
	local e = Instance.new("ParticleEmitter")
	e.Texture = GLOW
	e.Lifetime = NumberRange.new(2.5, 5)
	e.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.25, 0.25),
		NumberSequenceKeypoint.new(0.75, 0.4),
		NumberSequenceKeypoint.new(1, 1),
	})
	e.EmissionDirection = Enum.NormalId.Top
	e.SpreadAngle = Vector2.new(25, 25)
	e.Shape = Enum.ParticleEmitterShape.Box
	e.ShapeInOut = Enum.ParticleEmitterShapeInOut.InAndOut
	e.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	e.Enabled = false
	e.Parent = p
	p.Parent = Pieces.folder()
	air, emitter = p, e
	return p, e
end

-- nil: calm
function Weather.set(id: string?, reduced: boolean)
	if id == active then
		return
	end
	active = id
	local look = if id then LOOKS[id] else nil
	if look then
		local _, e = prepare()
		e.Color = look.color
		e.Rate = look.rate * (if reduced then 0.3 else 1)
		e.Speed = look.speed
		e.Size = NumberSequence.new(look.size)
		e.LightEmission = look.light
		e.Enabled = true
	elseif emitter then
		emitter.Enabled = false
	end
end

-- The way the wind blows. ArenaService may say so with the attribute Wind (a Vector3) on workspace.
local function wind(): Vector3
	local way = workspace:GetAttribute("Wind")
	if typeof(way) == "Vector3" and way.Magnitude > 0.01 then
		return way.Unit
	end
	return Vector3.xAxis
end

function Weather.step(dt: number, reduced: boolean)
	local camera = workspace.CurrentCamera
	if not active or not camera then
		return
	end
	local eye = camera.CFrame.Position
	if air and emitter and emitter.Enabled then
		air.CFrame = CFrame.new(eye)
	end
	if active == "WindSurge" then
		due -= dt
		if due <= 0 then
			due = if reduced then 0.4 else 0.09
			local way = wind()
			local side = way:Cross(Vector3.yAxis)
			-- ahead of the camera and upwind, so that they cross the picture
			local place = eye
				+ camera.CFrame.LookVector * random:NextNumber(12, 45)
				+ side * random:NextNumber(-26, 26)
				+ Vector3.new(0, random:NextNumber(-10, 12), 0)
				- way * random:NextNumber(10, 34)
			Pieces.streak(place, way * WIND_SPEED * random:NextNumber(0.8, 1.2), random:NextNumber(9, 20), random:NextNumber(0.4, 0.7))
		end
	end
end

return Weather
