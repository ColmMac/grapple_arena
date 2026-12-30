--!strict
--[[
	The things effects are made of: particle bursts, rings, shards, afterimages, bubbles, columns of light, lightning,
	wind streaks and body flashes. Every kind has a pool with a fixed size. When it is used up the oldest one is taken
	back, so no fight can ever make more than what is written in CAP.

	EffectsController calls step() once a frame; everything that moves is moved there.
]]
local Recipes = require(script.Parent.Recipes)

local Pieces = {}

local CAP = { Ring = 8, Shard = 48, Ghost = 5, Bubble = 10, Column = 6, Bolt = 2, Streak = 12, Flash = 3 }
Pieces.Cap = CAP

local folder: Folder
local random = Random.new()
local WHITE = Color3.new(1, 1, 1)
local HIDDEN = CFrame.new(0, -5000, 0)
local TAU = math.pi * 2

-- Setting a NumberSequence needs a new one each time; these are made once
local STEPS = 20
local FADE: { NumberSequence } = {} -- even transparency
local ENDS: { NumberSequence } = {} -- a line that is thin at both ends
local COMET: { NumberSequence } = {} -- a line that is strongest at its front
for i = 0, STEPS do
	local t = i / STEPS
	FADE[i] = NumberSequence.new(t)
	ENDS[i] = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.5, t),
		NumberSequenceKeypoint.new(1, 1),
	})
	COMET[i] = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, t) })
end
local function at(list: { NumberSequence }, transparency: number): NumberSequence
	return list[math.clamp(math.round(transparency * STEPS), 0, STEPS)]
end

local function part(name: string): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CFrame = HIDDEN
	return p
end

-- A pool: `make` builds one more until the cap is reached, then the one that started first is used again
type Pool<T> = { items: { T }, cap: number, make: () -> T }
local function pool<T>(cap: number, make: () -> T): Pool<T>
	return { items = {}, cap = cap, make = make }
end
local function take(from: any): any
	local oldest: any = nil
	for _, item in from.items do
		if not item.on then
			item.on = true
			item.age = 0
			return item
		end
		if not oldest or item.age > oldest.age then
			oldest = item
		end
	end
	if #from.items < from.cap then
		local item = from.make()
		item.on, item.age = true, 0
		table.insert(from.items, item)
		return item
	end
	oldest.on, oldest.age = true, 0
	return oldest
end

-- bursts --------------------------------------------------------------------------------------------------------------
type Head = { place: Attachment, emitters: { ParticleEmitter }, layers: { Recipes.Layer }, color: Color3? }
local heads: { [string]: { list: { Head }, next: number } } = {}
local holder: Part
Pieces.amount = 1 -- share of the particles; less when effects are reduced

local function makeHead(name: string): Head
	local recipe = Recipes[name]
	local place = Instance.new("Attachment")
	place.Name = name
	local emitters = {}
	for i, layer in recipe.layers do
		local emitter = Instance.new("ParticleEmitter")
		emitter.Enabled = false
		emitter.Rate = 0
		emitter.EmissionDirection = Enum.NormalId.Top
		for property, value in layer.props do
			(emitter :: any)[property] = value
		end
		emitter.Parent = place
		emitters[i] = emitter
	end
	place.Parent = holder
	return { place = place, emitters = emitters, layers = recipe.layers, color = nil }
end

local function facing(position: Vector3, up: Vector3): CFrame
	local side = if math.abs(up.X) < 0.9 then Vector3.xAxis else Vector3.zAxis
	local right = up:Cross(side).Unit
	return CFrame.fromMatrix(position, right, up)
end

-- direction: where the particles fly; up if left out
function Pieces.burst(name: string, position: Vector3, color: Color3?, direction: Vector3?, amount: number?)
	local recipe = Recipes[name]
	if not recipe or position ~= position then
		return
	end
	local set = heads[name]
	if not set then
		set = { list = {}, next = 1 }
		heads[name] = set
	end
	-- in turn: by the time a head comes round again its particles are gone
	local head = set.list[set.next]
	if not head then
		head = makeHead(name)
		set.list[set.next] = head
	end
	set.next = set.next % recipe.copies + 1
	local up = if direction and direction.Magnitude > 0.01 then direction.Unit else Vector3.yAxis
	head.place.WorldCFrame = facing(position, up)
	if color and head.color ~= color then
		head.color = color
		-- a white heart keeps coloured sparks bright in front of any background
		local tint = ColorSequence.new(color:Lerp(WHITE, 0.55), color)
		for i, emitter in head.emitters do
			if head.layers[i].tint then
				emitter.Color = tint
			end
		end
	end
	local share = Pieces.amount * (amount or 1)
	for i, emitter in head.emitters do
		emitter:Emit(math.max(1, math.round(head.layers[i].count * share)))
	end
end

-- rings -----------------------------------------------------------------------------------------------------------------
--[[
	Four quarter arcs. A Beam is a Bezier curve; with control points at 0.5523 of the radius it is as good as a circle.
	A plain ring opens and fades. A whirl keeps its size, turns, and each arc trails off behind its front.
]]
local QUARTER = 0.5523
local function makeRing(): any
	local base = part("Ring")
	base.Transparency = 1
	base.Size = Vector3.new(0.2, 0.2, 0.2)
	local corners, arcs = {}, {}
	for i = 1, 4 do
		local corner = Instance.new("Attachment")
		corner.Parent = base
		corners[i] = corner
	end
	for i = 1, 4 do
		local arc = Instance.new("Beam")
		arc.Attachment0 = corners[i]
		arc.Attachment1 = corners[i % 4 + 1]
		arc.FaceCamera = true
		arc.Segments = 14
		arc.LightEmission = 1
		arc.LightInfluence = 0
		arc.Brightness = 2
		arc.Enabled = false
		arc.Parent = base
		arcs[i] = arc
	end
	base.Parent = folder
	return { base = base, corners = corners, arcs = arcs }
end
local rings = pool(CAP.Ring, makeRing)

local function shapeRing(ring: any, radius: number, width: number)
	for i, corner in ring.corners do
		local angle = (i - 1) * TAU / 4
		local c, s = math.cos(angle), math.sin(angle)
		-- the attachment's X axis has to point along the circle
		corner.CFrame = CFrame.fromMatrix(Vector3.new(c * radius, 0, s * radius), Vector3.new(-s, 0, c), Vector3.yAxis)
	end
	for _, arc in ring.arcs do
		arc.CurveSize0 = radius * QUARTER
		arc.CurveSize1 = radius * QUARTER
		arc.Width0 = width
		arc.Width1 = width
	end
end

export type RingOptions = {
	at: CFrame,
	from: number,
	to: number,
	life: number,
	width: number,
	color: Color3,
	spin: number?, -- radians a second; makes it a whirl
	drift: Vector3?, -- how far a plain ring moves while it opens
	follow: BasePart?, -- stays round this part (at is then relative to its position)
}
function Pieces.ring(options: RingOptions)
	local ring = take(rings)
	ring.options = options
	ring.shown = -1
	ring.base.CFrame = options.at
	local color = ColorSequence.new(options.color:Lerp(WHITE, 0.35))
	for _, arc in ring.arcs do
		arc.Color = color
		arc.Enabled = true
	end
	shapeRing(ring, options.from, options.width)
end

local function hideRing(ring: any)
	ring.on = false
	ring.options = nil
	ring.base.CFrame = HIDDEN
	for _, arc in ring.arcs do
		arc.Enabled = false
	end
end

-- The whirl round a fighter ends when its attack does
function Pieces.calm(root: BasePart)
	for _, ring in rings.items do
		if ring.on and ring.options.follow == root then
			hideRing(ring)
		end
	end
end

local function stepRing(ring: any, dt: number)
	ring.age += dt
	local o = ring.options :: RingOptions
	local t = ring.age / o.life
	if t >= 1 or (o.follow and o.follow.Parent == nil) then
		hideRing(ring)
		return
	end
	local list, transparency
	if o.spin then
		-- comes and goes softly, turning all the time
		list = COMET
		transparency = 1 - math.min(1, t * 6, (1 - t) * 4) * 0.8
		ring.base.CFrame = o.at * CFrame.Angles(0, ring.age * o.spin, 0) + (if o.follow then o.follow.Position else Vector3.zero)
	else
		local out = 1 - (1 - t) ^ 3
		shapeRing(ring, o.from + (o.to - o.from) * out, o.width * (1 - t * 0.7))
		if o.drift then
			ring.base.CFrame = o.at + o.drift * out
		end
		list = FADE
		transparency = 0.1 + 0.9 * t * t
	end
	local step = math.round(transparency * STEPS)
	if step ~= ring.shown then
		ring.shown = step
		for _, arc in ring.arcs do
			arc.Transparency = list[step]
		end
	end
end

-- shards ------------------------------------------------------------------------------------------------------------------
-- Bits that fly in an arc and fade. Moved all at once: far cheaper than one by one.
type Shard = {
	part: Part,
	velocity: Vector3,
	spin: Vector3,
	frame: CFrame,
	age: number,
	life: number,
	on: boolean,
	fall: number,
	shown: number,
}
local shards: { Shard } = {}
local nextShard = 1
local movedParts: { BasePart } = {}
local movedFrames: { CFrame } = {}
local shardsOn = 0

function Pieces.shards(
	position: Vector3,
	count: number,
	colors: { Color3 },
	size: number,
	speed: number,
	life: number,
	fall: number?,
	push: Vector3?
)
	for i = 1, math.max(1, math.round(count * Pieces.amount)) do
		local shard = shards[nextShard]
		if not shard then
			local p = part("Shard")
			p.Parent = folder
			shard = {
				part = p,
				velocity = Vector3.zero,
				spin = Vector3.zero,
				frame = HIDDEN,
				age = 0,
				life = 0,
				on = false,
				fall = 0,
				shown = 0,
			}
			shards[nextShard] = shard
		end
		nextShard = nextShard % CAP.Shard + 1
		local way = random:NextUnitVector()
		way = Vector3.new(way.X, math.abs(way.Y) * 0.9 + 0.15, way.Z)
		shard.frame = CFrame.new(position + way * random:NextNumber(0.2, 1.4))
			* CFrame.Angles(random:NextNumber(0, TAU), random:NextNumber(0, TAU), 0)
		shard.velocity = way * speed * random:NextNumber(0.5, 1.15) + (push or Vector3.zero)
		shard.spin = Vector3.new(random:NextNumber(-9, 9), random:NextNumber(-9, 9), random:NextNumber(-9, 9))
		shard.age, shard.life, shard.fall = 0, life * random:NextNumber(0.7, 1.1), fall or 70
		shard.part.Size = Vector3.new(random:NextNumber(0.25, 0.6), random:NextNumber(0.7, 1.5), random:NextNumber(0.12, 0.3)) * size
		shard.part.Color = colors[(i - 1) % #colors + 1]
		shard.part.Transparency = 0
		shard.shown = 0
		if not shard.on then
			shard.on = true
			shardsOn += 1
		end
	end
end

local function stepShards(dt: number)
	if shardsOn == 0 then
		return
	end
	local n = 0
	for _, shard in shards do
		if shard.on then
			shard.age += dt
			if shard.age >= shard.life then
				shard.on = false
				shardsOn -= 1
				shard.frame = HIDDEN
			else
				shard.velocity -= Vector3.new(0, shard.fall * dt, 0)
				local spin = shard.spin * dt
				shard.frame = shard.frame * CFrame.Angles(spin.X, spin.Y, spin.Z) + shard.velocity * dt
				-- fades in five steps over its last third
				local step = math.floor(math.max(0, shard.age / shard.life - 0.66) * 15)
				if step ~= shard.shown then
					shard.shown = step
					shard.part.Transparency = step / 5
				end
			end
			n += 1
			movedParts[n] = shard.part
			movedFrames[n] = shard.frame
		end
	end
	for i = #movedParts, n + 1, -1 do
		movedParts[i] = nil
		movedFrames[i] = nil
	end
	workspace:BulkMoveTo(movedParts, movedFrames, Enum.BulkMoveMode.FireCFrameChanged)
end

-- afterimages --------------------------------------------------------------------------------------------------------------------
local LIMBS = {
	"Head",
	"UpperTorso",
	"LowerTorso",
	"LeftUpperArm",
	"LeftLowerArm",
	"RightUpperArm",
	"RightLowerArm",
	"LeftUpperLeg",
	"LeftLowerLeg",
	"RightUpperLeg",
	"RightLowerLeg",
}
local ghosts = pool(CAP.Ghost, function(): any
	local limbs = {}
	for i, name in LIMBS do
		local p = part("Ghost" .. name)
		p.Parent = folder
		limbs[i] = p
	end
	return { limbs = limbs }
end)

-- A copy of the body as it stands, that fades
function Pieces.ghost(model: Model, color: Color3, life: number, strength: number)
	local ghost = take(ghosts)
	ghost.life, ghost.strength, ghost.shown = life, strength, -1
	for i, name in LIMBS do
		local limb = model:FindFirstChild(name)
		local p = ghost.limbs[i]
		if limb and limb:IsA("BasePart") then
			p.Size = limb.Size * 0.96
			p.CFrame = limb.CFrame
			p.Color = color
			p.Transparency = 1 - strength
		else
			p.CFrame = HIDDEN
		end
	end
end

local function stepGhost(ghost: any, dt: number)
	ghost.age += dt
	local t = ghost.age / ghost.life
	if t >= 1 then
		ghost.on = false
		for _, p in ghost.limbs do
			p.CFrame = HIDDEN
		end
		return
	end
	local step = math.floor(t * 8)
	if step ~= ghost.shown then
		ghost.shown = step
		local transparency = 1 - ghost.strength * (1 - step / 8)
		for _, p in ghost.limbs do
			p.Transparency = transparency
		end
	end
end

-- bubbles ----------------------------------------------------------------------------------------------------------------------------
-- Spawn protection: a shimmering ball round the fighter for as long as `wanted` says so
type Bubble = { part: Part, root: BasePart?, seen: number }
local bubbles: { Bubble } = {}
local tick = 0

-- Call it again and again while the fighter is protected; the bubble goes away by itself when the calls stop
function Pieces.bubble(root: BasePart, color: Color3)
	local free: Bubble? = nil
	for _, bubble in bubbles do
		if bubble.root == root then
			bubble.seen = tick
			return
		elseif not bubble.root then
			free = bubble
		end
	end
	if not free and #bubbles < CAP.Bubble then
		local p = part("Bubble")
		p.Shape = Enum.PartType.Ball
		p.Material = Enum.Material.ForceField
		p.Size = Vector3.new(7.6, 7.6, 7.6)
		p.Parent = folder
		free = { part = p, root = nil, seen = 0 }
		table.insert(bubbles, free :: Bubble)
	end
	if free then
		free.root = root
		free.seen = tick
		free.part.Color = color
		free.part.Transparency = 0.15
	end
end

local function stepBubbles()
	tick += 1
	for _, bubble in bubbles do
		local root = bubble.root
		if root then
			if tick - bubble.seen > 14 or root.Parent == nil then
				bubble.root = nil
				bubble.part.CFrame = HIDDEN
			else
				bubble.part.CFrame = root.CFrame
			end
		end
	end
end

-- columns of light -----------------------------------------------------------------------------------------------------------------------
local columns = pool(CAP.Column, function(): any
	local base = part("Column")
	base.Transparency = 1
	base.Size = Vector3.new(0.2, 0.2, 0.2)
	local bottom, top = Instance.new("Attachment"), Instance.new("Attachment")
	bottom.Parent, top.Parent = base, base
	local beam = Instance.new("Beam")
	beam.Attachment0, beam.Attachment1 = bottom, top
	beam.FaceCamera = true
	beam.Segments = 1
	beam.LightEmission = 1
	beam.LightInfluence = 0
	beam.Brightness = 2
	beam.Enabled = false
	beam.Parent = base
	base.Parent = folder
	return { base = base, top = top, beam = beam }
end)

function Pieces.column(position: Vector3, height: number, width: number, color: Color3, life: number)
	local column = take(columns)
	column.life, column.width, column.shown = life, width, -1
	column.base.CFrame = CFrame.new(position)
	column.top.Position = Vector3.new(0, height, 0)
	column.beam.Color = ColorSequence.new(color:Lerp(WHITE, 0.5), color)
	column.beam.Enabled = true
end

local function stepColumn(column: any, dt: number)
	column.age += dt
	local t = column.age / column.life
	if t >= 1 then
		column.on = false
		column.beam.Enabled = false
		column.base.CFrame = HIDDEN
		return
	end
	-- opens fast, then narrows to a line
	local open = math.min(1, t * 8) * (1 - t) ^ 1.5
	column.beam.Width0 = column.width * open
	column.beam.Width1 = column.width * open * 0.6
	local step = math.round((0.25 + 0.75 * t) * STEPS)
	if step ~= column.shown then
		column.shown = step
		column.beam.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, step / STEPS),
			NumberSequenceKeypoint.new(1, 1),
		})
	end
end

-- lightning ----------------------------------------------------------------------------------------------------------------------------------
local JOINTS = 8
local bolts = pool(CAP.Bolt, function(): any
	local base = part("Bolt")
	base.Transparency = 1
	base.Size = Vector3.new(0.2, 0.2, 0.2)
	local joints, beams = {}, {}
	for i = 1, JOINTS do
		local joint = Instance.new("Attachment")
		joint.Parent = base
		joints[i] = joint
		if i > 1 then
			local beam = Instance.new("Beam")
			beam.Attachment0, beam.Attachment1 = joints[i - 1], joint
			beam.FaceCamera = true
			beam.Segments = 1
			beam.LightEmission = 1
			beam.LightInfluence = 0
			beam.Brightness = 5
			beam.Enabled = false
			beam.Parent = base
			beams[i - 1] = beam
		end
	end
	base.Parent = folder
	return { base = base, joints = joints, beams = beams }
end)

local function shake(bolt: any)
	for i, joint in bolt.joints do
		local k = (i - 1) / (JOINTS - 1)
		local loose = if i == 1 then 0 else 4.5 * (0.35 + 0.65 * k)
		joint.Position = Vector3.new(random:NextNumber(-loose, loose), bolt.height * k, random:NextNumber(-loose, loose))
	end
end

function Pieces.bolt(position: Vector3, height: number, color: Color3)
	local bolt = take(bolts)
	bolt.height, bolt.shaken = height, 0
	bolt.base.CFrame = CFrame.new(position)
	local paint = ColorSequence.new(color:Lerp(WHITE, 0.7))
	for i, beam in bolt.beams do
		beam.Color = paint
		beam.Width0, beam.Width1 = 0.5 + 0.1 * i, 0.6 + 0.1 * i
		beam.Transparency = FADE[0]
		beam.Enabled = true
	end
	shake(bolt)
end

local function stepBolt(bolt: any, dt: number)
	bolt.age += dt
	local t = bolt.age / 0.32
	if t >= 1 then
		bolt.on = false
		bolt.base.CFrame = HIDDEN
		for _, beam in bolt.beams do
			beam.Enabled = false
		end
		return
	end
	-- two more shapes while it lasts, like the flicker of a real one
	local turn = math.floor(t * 3)
	if turn ~= bolt.shaken then
		bolt.shaken = turn
		shake(bolt)
		for _, beam in bolt.beams do
			beam.Transparency = at(FADE, turn * 0.3)
		end
	end
end

-- wind streaks ----------------------------------------------------------------------------------------------------------------------------------
local streaks = pool(CAP.Streak, function(): any
	local base = part("Streak")
	base.Transparency = 1
	base.Size = Vector3.new(0.2, 0.2, 0.2)
	local tail, front = Instance.new("Attachment"), Instance.new("Attachment")
	tail.Parent, front.Parent = base, base
	local beam = Instance.new("Beam")
	beam.Attachment0, beam.Attachment1 = tail, front
	beam.FaceCamera = true
	beam.Segments = 8
	beam.LightEmission = 0.6
	beam.LightInfluence = 0
	beam.Color = ColorSequence.new(Color3.fromRGB(232, 244, 255))
	beam.Enabled = false
	beam.Parent = base
	base.Parent = folder
	return { base = base, tail = tail, front = front, beam = beam }
end)

function Pieces.streak(position: Vector3, velocity: Vector3, length: number, life: number)
	local streak = take(streaks)
	streak.velocity, streak.life, streak.position, streak.shown = velocity, life, position, -1
	local bend = random:NextNumber(-3, 3)
	-- the attachments look along +X, which is where the beam's curve starts
	streak.base.CFrame = facing(position, velocity.Unit) * CFrame.Angles(0, 0, math.pi / 2)
	streak.tail.Position, streak.front.Position = Vector3.new(-length / 2, 0, 0), Vector3.new(length / 2, bend, 0)
	streak.beam.CurveSize0, streak.beam.CurveSize1 = length * 0.3, length * 0.3
	streak.beam.Width0, streak.beam.Width1 = 0.1, 0.35
	streak.beam.Enabled = true
end

local function stepStreak(streak: any, dt: number)
	streak.age += dt
	local t = streak.age / streak.life
	if t >= 1 then
		streak.on = false
		streak.beam.Enabled = false
		streak.base.CFrame = HIDDEN
		return
	end
	streak.base.CFrame += streak.velocity * dt
	local step = math.round((1 - 0.55 * math.sin(t * math.pi)) * STEPS)
	if step ~= streak.shown then
		streak.shown = step
		streak.beam.Transparency = ENDS[step]
	end
end

-- a body that lights up for a moment ------------------------------------------------------------------------------------------------------------------
local flashes = pool(CAP.Flash, function(): any
	local highlight = Instance.new("Highlight")
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.OutlineTransparency = 1
	highlight.Enabled = false
	highlight.Parent = folder
	return { highlight = highlight }
end)

function Pieces.flash(model: Model, color: Color3, strength: number, life: number)
	local flash = take(flashes)
	flash.life, flash.strength = life, strength
	local highlight = flash.highlight
	highlight.FillColor = color
	highlight.FillTransparency = 1 - strength
	highlight.Adornee = model
	highlight.Enabled = true
end

local function stepFlash(flash: any, dt: number)
	flash.age += dt
	local t = flash.age / flash.life
	if t >= 1 then
		flash.on = false
		flash.highlight.Enabled = false
		flash.highlight.Adornee = nil
		return
	end
	flash.highlight.FillTransparency = 1 - flash.strength * (1 - t)
end

-- ------------------------------------------------------------------------------------------------------------------------------------------------------------
function Pieces.init()
	folder = Instance.new("Folder")
	folder.Name = "LocalEffects"
	holder = part("Bursts")
	holder.Transparency = 1
	holder.Size = Vector3.new(0.2, 0.2, 0.2)
	holder.CFrame = CFrame.identity
	holder.Parent = folder
	folder.Parent = workspace
end

function Pieces.folder(): Folder
	return folder
end

local MOVING: { { pool: any, step: (any, number) -> () } } = {
	{ pool = rings, step = stepRing },
	{ pool = ghosts, step = stepGhost },
	{ pool = columns, step = stepColumn },
	{ pool = bolts, step = stepBolt },
	{ pool = streaks, step = stepStreak },
	{ pool = flashes, step = stepFlash },
}

function Pieces.step(dt: number)
	for _, kind in MOVING do
		for _, item in kind.pool.items do
			if item.on then
				kind.step(item, dt)
			end
		end
	end
	stepShards(dt)
	stepBubbles()
end

return Pieces
