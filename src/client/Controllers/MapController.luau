--!strict
--[[
	What the scene on this screen (SceneController) does by itself: rain round the camera, steam, smoke, mist on the water, lamps that flicker, warning lights, the turning
	beams, rides that still turn, balloons in the wind, and once in a while a far-off flash. Nothing here matters to the game, and all of it gets less with Reduced effects.

	The model says where: a part with the attribute Life = "Flicker", "Pulse", "Sweep", "Steam", "Smoke", "Mist", "Spin" or "Sway" (tools/blender/city_plan.py, park_plan.py).
	Lamps also cost: of all the lights in the arena only the nearest ones are on.
]]
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local MapConfig = require(ReplicatedStorage.Shared.MapConfig)
local SceneController = require(script.Parent.SceneController)
local State = require(script.Parent.Parent.State)

local DOT = "rbxasset://textures/particles/explosion01_implosion_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local RING = "rbxasset://textures/particles/explosion01_shockwave_main.dds"

local LIGHTS, FEW_LIGHTS = 40, 20 -- lit at the same time
local SEEN = { Steam = 190, Smoke = 900, Mist = 240 } -- studs from which on an emitter rests
local SLOW, QUICK = 0.4, 0.05 -- seconds between looks at what is near, and between steps of the lamps
local RAIN_OVER = 34 -- studs above the camera where the drops begin
local SHELTERED = 0.2 -- of the rain is left under a roof
local MOVES = { Spin = 260, Sway = 130 } -- studs up to which these are seen to move
local SPIN, LEAN = math.rad(7), math.rad(5) -- a second; and how far the wind pushes
local BEAM_LENGTH, BEAM_TURN = 260, math.rad(14) -- studs, and per second

local MapController = {}

type Lamp = { part: BasePart, light: PointLight?, colour: Color3, brightness: number, phase: number }
type Cloud = { part: BasePart, emitter: ParticleEmitter, seen: number, rate: number }
type Loose = { part: BasePart, home: CFrame, foot: CFrame, spins: boolean, phase: number, near: boolean }
type Turning = { a: Attachment, b: Attachment, at: Vector3, beam: Beam }

local lights: { [PointLight]: BasePart } = {}
local lamps: { [BasePart]: Lamp } = {}
local pulses: { [BasePart]: Lamp } = {}
local clouds: { [BasePart]: Cloud } = {}
local beams: { Turning } = {}
local loose: { [BasePart]: Loose } = {}
local links: { RBXScriptConnection } = {}
local map: MapConfig.Map? = nil -- the one on this screen, if it has weather
local random = Random.new()
local folder: Folder
local rain: ParticleEmitter?
local splash: ParticleEmitter?
local rainPart: Part?
local splashPart: Part?
local rays = RaycastParams.new()

local function ghost(name: string, size: Vector3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch, part.CastShadow = true, false, false, false, false
	part.Transparency = 1
	part.Size = size
	part.Parent = folder
	return part
end

local function lamp(part: BasePart): Lamp
	local light = part:FindFirstChildOfClass("PointLight")
	return {
		part = part,
		light = light,
		colour = part.Color,
		brightness = if light then light.Brightness else 0,
		phase = random:NextNumber(0, 10),
	}
end

local function cloud(part: BasePart, kind: string)
	local e = Instance.new("ParticleEmitter")
	e.Texture = SMOKE
	e.EmissionDirection = Enum.NormalId.Top
	e.LightInfluence = 1
	e.Rotation = NumberRange.new(0, 360)
	e.RotSpeed = NumberRange.new(-14, 14)
	if kind == "Steam" then
		e.Color = ColorSequence.new(Color3.fromRGB(150, 160, 170))
		e.Rate = 5
		e.Lifetime = NumberRange.new(2.5, 4)
		e.Speed = NumberRange.new(4, 7)
		e.SpreadAngle = Vector2.new(9, 9)
		e.Size = NumberSequence.new(1.2, 7)
		-- thin, so that nobody can hide in it
		e.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.15, 0.82),
			NumberSequenceKeypoint.new(1, 1),
		})
	elseif kind == "Mist" then -- wide, slow and thin: it hides the water, not people
		e.Shape = Enum.ParticleEmitterShape.Box
		e.Color = ColorSequence.new(part.Color)
		e.Rate = 1.2
		e.Lifetime = NumberRange.new(9, 13)
		e.Speed = NumberRange.new(0.3, 0.9)
		e.SpreadAngle = Vector2.new(80, 80)
		e.RotSpeed = NumberRange.new(-4, 4)
		e.Size = NumberSequence.new(16, 30)
		e.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.35, 0.9),
			NumberSequenceKeypoint.new(1, 1),
		})
	else
		e.Color = ColorSequence.new(Color3.fromRGB(58, 62, 68))
		e.Rate = 3
		e.Lifetime = NumberRange.new(9, 13)
		e.Speed = NumberRange.new(6, 9)
		e.SpreadAngle = Vector2.new(6, 6)
		e.Acceleration = Vector3.new(1.6, 0, 0.8)
		e.Size = NumberSequence.new(5, 26)
		e.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.1, 0.55),
			NumberSequenceKeypoint.new(1, 1),
		})
	end
	local rate = e.Rate
	e.Enabled = false
	e.Parent = part
	clouds[part] = { part = part, emitter = e, seen = (SEEN :: any)[kind], rate = rate }
end

local function sweep(part: BasePart)
	local stand = ghost("Beam", Vector3.one)
	stand.CFrame = CFrame.new(part.Position)
	local a, b = Instance.new("Attachment"), Instance.new("Attachment")
	a.Parent, b.Parent = stand, stand
	local beam = Instance.new("Beam")
	beam.Attachment0, beam.Attachment1 = a, b
	beam.Width0, beam.Width1 = 3, 44
	beam.FaceCamera = true
	beam.LightInfluence, beam.LightEmission = 0, 0.6
	beam.Color = ColorSequence.new(part.Color)
	beam.Transparency = NumberSequence.new(0.86, 1)
	beam.Parent = stand
	table.insert(beams, { a = a, b = b, at = part.Position, beam = beam })
end

local function add(thing: Instance)
	if thing:IsA("PointLight") and thing.Parent and thing.Parent:IsA("BasePart") then
		lights[thing] = thing.Parent :: BasePart
		return
	elseif not thing:IsA("BasePart") then
		return
	end
	local life = thing:GetAttribute("Life")
	-- a placeholder is about to be replaced by its mesh, which comes with the same attributes
	if life == nil or thing:GetAttribute("MeshOnly") then
		return
	elseif life == "Flicker" then
		lamps[thing] = lamp(thing)
	elseif life == "Pulse" then
		pulses[thing] = lamp(thing)
	elseif life == "Sweep" then
		sweep(thing)
	elseif (life == "Spin" or life == "Sway") and not loose[thing] then
		local foot = CFrame.new(0, -thing.Size.Y / 2, 0)
		loose[thing] =
			{ part = thing, home = thing.CFrame, foot = foot, spins = life == "Spin", phase = random:NextNumber(0, 6), near = false }
	elseif (life == "Steam" or life == "Smoke" or life == "Mist") and not clouds[thing] then
		cloud(thing, life)
	end
end

local function remove(thing: Instance)
	if thing:IsA("PointLight") then
		lights[thing] = nil
	elseif thing:IsA("BasePart") then
		lamps[thing], pulses[thing], clouds[thing], loose[thing] = nil, nil, nil, nil
	end
end

-- What is near enough to be worth its cost
local function choose(eye: Vector3, reduced: boolean)
	local near: { { light: PointLight, away: number } } = {}
	for light, part in lights do
		if part.Parent then
			table.insert(near, { light = light, away = (part.Position - eye).Magnitude })
		end
	end
	table.sort(near, function(a, b)
		return a.away < b.away
	end)
	local most = if reduced then FEW_LIGHTS else LIGHTS
	for i, each in near do
		local on = i <= most
		if each.light.Enabled ~= on then
			each.light.Enabled = on
		end
	end
	for _, each in clouds do
		each.emitter.Enabled = (each.part.Position - eye).Magnitude < each.seen
		each.emitter.Rate = each.rate * (if reduced then 0.4 else 1)
	end
	for _, each in beams do
		each.beam.Enabled = not reduced
	end
	for _, each in loose do
		each.near = not reduced and (each.home.Position - eye).Magnitude < (if each.spins then MOVES.Spin else MOVES.Sway)
	end
end

-- Turns what still turns, and lets the wind have the rest. Only looks: none of these can be stood on or hooked.
local function move(now: number)
	for part, each in loose do
		if each.near then
			if each.spins then
				part.CFrame = each.home * CFrame.Angles(0, now * SPIN % (math.pi * 2), 0)
			else
				local x, z = math.sin(now * 0.8 + each.phase), math.cos(now * 0.57 + each.phase * 2)
				part.CFrame = each.home * each.foot * CFrame.Angles(x * LEAN, 0, z * LEAN) * each.foot:Inverse()
			end
		end
	end
end

-- Rain ------------------------------------------------------------------------------------------------------------------
local function makeRain()
	local over = ghost("Rain", Vector3.new(96, 1, 96))
	local drops = Instance.new("ParticleEmitter")
	drops.Texture = DOT
	drops.EmissionDirection = Enum.NormalId.Bottom
	drops.Orientation = Enum.ParticleOrientation.VelocityParallel
	drops.Lifetime = NumberRange.new(0.55, 0.7)
	drops.Speed = NumberRange.new(92, 112)
	drops.SpreadAngle = Vector2.new(2, 2)
	drops.Size = NumberSequence.new(0.5)
	drops.Squash = NumberSequence.new(3)
	drops.Color = ColorSequence.new(Color3.fromRGB(150, 172, 196))
	drops.Transparency = NumberSequence.new(0.62)
	drops.LightInfluence = 0.5
	drops.Rate = 0
	drops.Parent = over
	local ground = ghost("Splash", Vector3.new(60, 0.2, 60))
	local rings = Instance.new("ParticleEmitter")
	rings.Texture = RING
	rings.EmissionDirection = Enum.NormalId.Top
	rings.Orientation = Enum.ParticleOrientation.VelocityPerpendicular
	rings.Lifetime = NumberRange.new(0.25, 0.4)
	rings.Speed = NumberRange.new(0.05)
	rings.Size = NumberSequence.new(0.1, 0.9)
	rings.Color = ColorSequence.new(Color3.fromRGB(160, 180, 200))
	rings.Transparency = NumberSequence.new(0.65, 1)
	rings.Rate = 0
	rings.Parent = ground
	rain, rainPart, splash, splashPart = drops, over, rings, ground
end

local function weather(eye: Vector3, rate: number)
	if not (rain and splash and splashPart) then
		return
	end
	local roof = workspace:Raycast(eye, Vector3.new(0, 90, 0), rays)
	rain.Rate = rate * (if roof then SHELTERED else 1)
	local floor = workspace:Raycast(eye, Vector3.new(0, -30, 0), rays)
	splash.Rate = if floor and not roof then rate * 0.2 else 0
	if floor then
		splashPart.CFrame = CFrame.new(floor.Position + Vector3.new(0, 0.15, 0))
	end
end

-- A flash behind the clouds: soft and slow, and never without a long pause
local function flash(storm: ColorCorrectionEffect)
	local up = TweenService:Create(storm, TweenInfo.new(0.12), { Brightness = 0.07 })
	up:Play()
	up.Completed:Once(function()
		TweenService:Create(storm, TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Brightness = 0 }):Play()
	end)
end

-- Everything as the model has it, so that it can be shown again later
local function leave()
	for _, link in links do
		link:Disconnect()
	end
	table.clear(links)
	for _, list in { lamps, pulses } do
		for part, each in list do
			part.Color = each.colour
			if each.light then
				each.light.Brightness = each.brightness
			end
		end
	end
	for part, each in loose do
		part.CFrame = each.home
	end
	for _, each in clouds do
		each.emitter:Destroy()
	end
	for _, each in beams do
		each.beam.Parent:Destroy()
	end
	for _, list in { lights, lamps, pulses, clouds, beams, loose } :: { any } do
		table.clear(list)
	end
	if rain and splash then
		rain.Rate, splash.Rate = 0, 0
		rain:Clear()
		splash:Clear()
	end
end

local function enter(scene: SceneController.Scene)
	leave()
	map = if scene.map and scene.map.rain then scene.map else nil
	if not map then
		return -- the islands live by themselves
	end
	links = { scene.root.DescendantAdded:Connect(add), scene.root.DescendantRemoving:Connect(remove) }
	for _, thing in scene.root:GetDescendants() do
		add(thing)
	end
end

function MapController.start()
	folder = Instance.new("Folder")
	folder.Name = "MapEffects"
	folder.Parent = workspace
	rays.RespectCanCollide = true
	rays.FilterDescendantsInstances = { folder }
	makeRain()
	local storm = Instance.new("ColorCorrectionEffect")
	storm.Name = "Storm"
	storm.Parent = Lighting
	SceneController.Changed:Connect(enter)
	local scene = SceneController.current()
	if scene then
		enter(scene)
	end

	local slow, quick, flashIn = 0, 0, random:NextNumber(15, 40)
	RunService.Heartbeat:Connect(function(dt: number)
		local camera = workspace.CurrentCamera
		if not camera or not map then
			return
		end
		local eye = camera.CFrame.Position
		local reduced = State.setting("ReducedEffects") == true
		if rainPart then
			-- a little ahead, where they look and where they fly
			local look = camera.CFrame.LookVector
			rainPart.CFrame = CFrame.new(eye + Vector3.new(look.X * 22, RAIN_OVER, look.Z * 22))
		end
		move(workspace:GetServerTimeNow())
		slow -= dt
		if slow <= 0 then
			slow = SLOW
			choose(eye, reduced)
			weather(eye, (map.rain :: number) * (if reduced then 0.3 else 1))
		end
		quick -= dt
		if quick > 0 then
			return
		end
		quick = QUICK
		local now = os.clock()
		if not reduced and (map.rain :: number) > 0 then -- no storm without rain
			flashIn -= QUICK
			if flashIn <= 0 then
				flashIn = random:NextNumber(35, 80)
				flash(storm)
			end
		end
		for part, each in lamps do
			-- mostly on; now and then a short stutter
			local wave = math.noise(now * 7, each.phase) + math.noise(now * 0.35, each.phase + 50)
			local on = if reduced or wave < 0.42 then 1 else 0.25
			part.Color = each.colour:Lerp(Color3.new(), 1 - on)
			if each.light then
				each.light.Brightness = each.brightness * on
			end
		end
		for part, each in pulses do
			local on = if reduced then 0.7 else 0.25 + 0.75 * math.max(0, math.sin(now * 1.9 + each.phase)) ^ 2
			part.Color = each.colour:Lerp(Color3.new(), 1 - on)
		end
		for i, each in beams do
			if each.beam.Enabled then
				local a = now * BEAM_TURN * (if i % 2 == 0 then -1 else 1) + i * 2
				each.b.Position = Vector3.new(math.cos(a), 0.05, math.sin(a)) * BEAM_LENGTH
			end
		end
	end)
end

return MapController
