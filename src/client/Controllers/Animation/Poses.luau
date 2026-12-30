--!strict
--!native
--[[
	What a fighter's body does, moment by moment: standing, running, blocking, swinging, being hit. Pure functions that fill a
	Skeleton.Body from numbers; no instances, no services beyond finding the shared modules, so the tests can pose a rig without Roblox.

	During the active part of an attack the blade direction comes from Swing.blade and from nothing else. Everything the
	body does around it (twist, lean, step, hop) is decoration that must never bend the blade away from where it hits.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Swing = require(Shared.Util.Swing)
local Types = require(Shared.Types)
local Skeleton = require(script.Parent.Skeleton)

type Body = Skeleton.Body
type AttackDef = Types.AttackDef

local Poses = {}

local ease = Swing.ease
local AHEAD = Vector3.new(0, 0, -1)

local function lerp(a: number, b: number, k: number): number
	return a + (b - a) * k
end

local function ramp(value: number, from: number, to: number): number
	return ease((value - from) / (to - from))
end

local function wrap(angle: number): number
	return (angle + math.pi) % (2 * math.pi) - math.pi
end

-- A handle at `position` with the blade along `dir` and its cutting edge as near to `edge` as that allows
local function handle(position: Vector3, dir: Vector3, edge: Vector3): CFrame
	local y = dir.Unit
	local z = y * edge:Dot(y) - edge
	if z.Magnitude < 1e-3 then
		z = y:Cross(Vector3.xAxis)
		if z.Magnitude < 1e-3 then
			z = y:Cross(Vector3.zAxis)
		end
	end
	z = z.Unit
	return CFrame.fromMatrix(position, y:Cross(z), y, z)
end

-- Something fixed to the torso: follows hips and waist as they are set in `body`
local function attach(body: Body, local_: CFrame): CFrame
	return CFrame.new(body.rootPos + Vector3.new(0, -1.4, 0))
		* CFrame.fromOrientation(body.rootPitch, body.rootYaw, body.rootRoll)
		* CFrame.new(0, 0.2, 0)
		* CFrame.fromOrientation(body.waistPitch, body.waistYaw, body.waistRoll)
		* CFrame.new(0, 1.2, 0)
		* local_
end

-- Keeps hands in front of the chest. Reaching far behind the back is where elbows flip over.
local function inFront(body: Body, position: Vector3, limit: number): Vector3
	local torso = attach(body, CFrame.new())
	local p = torso:PointToObjectSpace(position)
	return if p.Z > limit then torso * Vector3.new(p.X, p.Y, limit) else position
end

-- Head looks where the fighter aims, whatever the torso does
local function look(body: Body, yaw: number, pitch: number, share: number)
	body.neckYaw = math.clamp(wrap(yaw - body.rootYaw - body.waistYaw), -1.15, 1.15) * share
	body.neckPitch = math.clamp(pitch - body.rootPitch - body.waistPitch, -0.7, 0.7) * share
	body.neckRoll = -(body.rootRoll + body.waistRoll) * 0.5 * share
end

-- How each weapon is carried ----------------------------------------------------------------------
type Carry = { main: CFrame, off: CFrame, left: number }
type Style = {
	dual: boolean,
	twist: number, -- how far the torso is turned to the right at rest (left foot in front)
	crouch: number,
	ready: Carry,
	run: Carry,
	block: Carry,
	reach: number, -- distance of the hands from the chest during a swing
}

local function mirrored(position: Vector3, dir: Vector3, edge: Vector3): CFrame
	local flip = Vector3.new(-1, 1, 1)
	return handle(position * flip, dir * flip, edge * flip)
end

local function carry(position: Vector3, dir: Vector3, edge: Vector3, left: number): Carry
	return { main = handle(position, dir, edge), off = mirrored(position, dir, edge), left = left }
end

local STYLES: { [string]: Style } = {
	Greatsword = {
		dual = false,
		twist = 0.42,
		crouch = 0.2,
		ready = carry(Vector3.new(0.25, -0.5, -1.1), Vector3.new(0.22, 0.8, -0.55), Vector3.new(-0.3, 0.3, -1), 1),
		-- low and trailing, the point behind the right hip
		run = carry(Vector3.new(0.95, -0.85, -0.25), Vector3.new(0.35, -0.12, 0.95), Vector3.new(0, -1, 0), 0),
		block = carry(Vector3.new(0.75, -0.2, -1.15), Vector3.new(-0.93, 0.4, -0.05), Vector3.new(0, 0.3, -1), 0.9),
		reach = 1.75,
	},
	DualDaggers = {
		dual = true,
		twist = 0.2,
		crouch = 0.34,
		ready = carry(Vector3.new(0.75, -0.5, -1.05), Vector3.new(-0.35, 0.45, -0.85), Vector3.new(-0.6, -0.4, -0.5), 0),
		run = carry(Vector3.new(1.25, -0.95, 0.35), Vector3.new(0.3, -0.1, 0.95), Vector3.new(0.4, -1, 0), 0),
		block = carry(Vector3.new(0.35, -0.05, -1.2), Vector3.new(-0.68, 0.7, -0.15), Vector3.new(0, 0.2, -1), 0),
		reach = 1.7,
	},
	Spear = {
		dual = false,
		twist = 0.6,
		crouch = 0.24,
		ready = carry(Vector3.new(0.6, -0.75, -0.35), Vector3.new(-0.3, 0.2, -1), Vector3.new(0, -1, -0.2), 1),
		run = carry(Vector3.new(0.95, -0.75, -0.2), Vector3.new(-0.12, 0.3, -1), Vector3.new(0, -1, 0), 0),
		block = carry(Vector3.new(0.55, -0.55, -1.05), Vector3.new(-0.72, 0.68, -0.1), Vector3.new(0, 0.2, -1), 1),
		reach = 1.7,
	},
	BattleAxe = {
		dual = false,
		twist = 0.34,
		crouch = 0.22,
		ready = carry(Vector3.new(0.5, -0.3, -1), Vector3.new(0.45, 0.8, -0.3), Vector3.new(-0.5, 0.1, -1), 1),
		-- resting on the shoulder
		run = carry(Vector3.new(0.75, -0.2, -0.75), Vector3.new(0.18, 0.62, 0.78), Vector3.new(0, 0.8, -0.6), 0),
		block = carry(Vector3.new(0.35, 0.05, -1.2), Vector3.new(-0.22, 0.97, -0.1), Vector3.new(0, 0.1, -1), 1),
		reach = 1.75,
	},
}

function Poses.style(weapon: string): Style
	return STYLES[weapon] or STYLES.Greatsword
end

-- Standing, walking, running, in the air ----------------------------------------------------------
export type Motion = {
	time: number,
	velocity: Vector3, -- over the ground, in the body's own space
	speed: number,
	phase: number, -- of the steps, radians
	run: number, -- 0 walking, 1 sprinting
	air: number, -- 0 on the ground, 1 in the air
	rise: number, -- upward speed
	squash: number, -- knees giving in after a landing, 0 to 1
	aimYaw: number, -- where it aims, against the body: positive is left
	aimPitch: number,
}

function Poses.motion(): Motion
	return {
		time = 0,
		velocity = Vector3.zero,
		speed = 0,
		phase = 0,
		run = 0,
		air = 0,
		rise = 0,
		squash = 0,
		aimYaw = 0,
		aimPitch = 0,
	}
end

-- Radians of the step cycle per second
function Poses.cadence(speed: number): number
	return if speed < 0.5 then 0 else 2 * math.pi * (0.85 + speed * 0.047)
end

-- One foot through its cycle: forward in the air, back along the ground
local function step(phase: number, dirX: number, dirZ: number, length: number, lift: number, run: number): (Vector3, number)
	local along, up = -math.cos(phase), math.max(math.sin(phase), 0)
	-- while running the heel comes up behind before the knee drives forward
	local heel = run * 0.45 * math.max(math.sin(phase + 0.9), 0) * math.max(-along, 0)
	local toe = -0.55 * run * math.max(-along, 0) * math.max(math.sin(phase + 0.9), 0) + 0.25 * up * math.max(along, 0)
	return Vector3.new(dirX * along * length, up * lift + heel, dirZ * along * length), toe
end

function Poses.stand(weapon: string, motion: Motion, body: Body)
	local style = Poses.style(weapon)
	local time, speed = motion.time, motion.speed
	local moving = math.clamp(speed / 12, 0, 1)
	local run = motion.run * moving
	local dirX, dirZ = 0, 0
	if speed > 0.5 then
		dirX, dirZ = motion.velocity.X / speed, motion.velocity.Z / speed
	end
	local still = 1 - moving
	local breath = math.sin(time * 1.9)
	local phase = motion.phase

	-- Hips turn part of the way towards the walk; going backwards they turn towards its mirror image and step back
	local heading = if speed > 0.5 then math.atan2(dirX, -dirZ) else 0
	if math.abs(heading) > 1.85 then
		heading -= math.sign(heading) * math.pi
	end
	local hips = -heading * 0.6 * moving
	local aim = math.clamp(motion.aimYaw, -1.25, 1.25)
	local twist = style.twist * lerp(1, 0.35, run)

	body.spin = 0
	local bob = math.abs(math.sin(phase)) * lerp(0.1, 0.2, run) * moving
	body.rootPos = Vector3.new(
		dirX * 0.1 * moving,
		-style.crouch * lerp(1, 0.75, moving) - 0.012 * breath * still + bob - 0.06 * moving - motion.squash * 0.75,
		dirZ * lerp(0.1, 0.25, run) * moving
	)
	local lean = lerp(0.09, 0.26, run) * moving
	body.rootPitch = dirZ * lean * 0.6 - motion.squash * 0.25
	body.rootRoll = -dirX * lean * 0.6
	body.rootYaw = hips - twist * 0.45 * still + 0.1 * math.cos(phase) * moving
	body.waistPitch = dirZ * lean * 0.7 + 0.015 * breath * still - motion.squash * 0.2 + math.clamp(motion.aimPitch, -0.6, 0.6) * 0.25
	body.waistRoll = -dirX * lean * 0.3
	body.waistYaw = aim * 0.7 - hips * 0.85 - twist * lerp(1, 0.55, still) - 0.2 * math.cos(phase) * moving * lerp(0.6, 1, run)
	look(body, motion.aimYaw, motion.aimPitch, 0.9)

	-- feet
	local rest = 0.55 * still
	local length, lift = lerp(0.75, 1.3, run) * moving, lerp(0.45, 0.75, run) * moving
	local right, rightToe = step(phase, dirX, dirZ, length, lift, run)
	local left, leftToe = step(phase + math.pi, dirX, dirZ, length, lift, run)
	body.rightFoot = right + Vector3.new(0.22 * still, 0, rest)
	body.leftFoot = left + Vector3.new(-0.12 * still, 0, -rest * 1.1)
	body.rightToe, body.leftToe = rightToe, leftToe
	body.knees = hips - twist * 0.35 * still

	-- weapon: carried at the ready, let down while sprinting
	local sway = Vector3.new(0.05 * math.cos(phase) * moving, 0.05 * math.sin(phase * 2) * moving + 0.02 * breath * still, 0)
	local main = style.ready.main:Lerp(style.run.main, run)
	body.main = attach(body, main + sway)
	body.off = attach(body, style.ready.off:Lerp(style.run.off, run) + sway)
	body.left = lerp(style.ready.left, style.run.left, run)
	body.leftHand = attach(body, CFrame.new(-1.05, -0.95 + 0.15 * run, -0.35 - 0.75 * run * math.cos(phase))).Position

	if motion.air > 0 then
		local k = motion.air
		local up = math.clamp(motion.rise / 40, -1, 1)
		local rising, falling = math.max(up, 0), math.max(-up, 0)
		-- going up: one knee drives; coming down: legs reach for the ground, arms spread
		local flutter = math.sin(time * 9) * 0.12 * falling
		body.rightFoot = body.rightFoot:Lerp(Vector3.new(0.05, 1.05 * rising + 0.25 + flutter, -0.55 + 0.35 * falling), k)
		body.leftFoot = body.leftFoot:Lerp(Vector3.new(-0.05, 0.35 * rising + 0.3 - flutter, 0.6 - 0.5 * falling), k)
		body.rightToe = lerp(body.rightToe, -0.35, k)
		body.leftToe = lerp(body.leftToe, -0.6, k)
		body.rootPitch = lerp(body.rootPitch, dirZ * 0.18 * moving - 0.05 * rising, k)
		body.waistPitch = lerp(body.waistPitch, 0.1 * falling - 0.12 * rising, k)
		body.rootPos = body.rootPos:Lerp(Vector3.new(0, -0.05, 0), k)
		local spread = Vector3.new(0.25, 0.45 * falling + 0.15 * rising, 0) * k
		body.main += spread
		body.off += spread * Vector3.new(-1, 1, 1)
		body.leftHand = body.leftHand:Lerp(Vector3.new(-1.75, 0.1 + 0.5 * falling, -0.35), k)
		body.left *= 1 - 0.7 * k * falling
	end
end

-- Guarding. The weapon is held between the fighter and where it aims.
function Poses.block(weapon: string, motion: Motion, body: Body)
	local style = Poses.style(weapon)
	local aim = math.clamp(motion.aimYaw, -1.4, 1.4)
	local tremble = math.sin(motion.time * 2.3) * 0.01
	body.spin = 0
	body.rootPos = Vector3.new(0, -style.crouch - 0.22, 0.12)
	body.rootPitch, body.rootRoll = -0.08, 0
	body.rootYaw = aim * 0.3 - 0.12
	body.waistPitch, body.waistRoll = -0.12 + tremble + motion.aimPitch * 0.35, 0
	body.waistYaw = aim * 0.7 - (if style.dual then 0 else 0.18)
	look(body, motion.aimYaw, motion.aimPitch, 0.9)
	body.main = attach(body, style.block.main)
	body.off = attach(body, style.block.off)
	body.left = style.block.left
	body.rightFoot = Vector3.new(0.3, 0, 0.6)
	body.leftFoot = Vector3.new(-0.22, 0, -0.5)
	body.rightToe, body.leftToe = 0, 0
	body.knees = -0.15
end

-- Attacks -----------------------------------------------------------------------------------------
type Accent = {
	pull: number, -- how far past the start of the arc the weapon is drawn, radians
	follow: number, -- how far it runs on after the end
	twist: number, -- turn of the torso
	crouch: number,
	step: number,
	hold: number, -- share of the recovery the pose is held before the body returns to its stance
}
local ACCENTS: { [string]: Accent } = {
	Light = { pull = 0.35, follow = 0.22, twist = 0.85, crouch = 0.16, step = 0.7, hold = 0.18 },
	Heavy = { pull = 0.7, follow = 0.34, twist = 1.12, crouch = 0.34, step = 1.05, hold = 0.32 },
	Charged = { pull = 0.8, follow = 0.4, twist = 1.2, crouch = 0.44, step = 1.25, hold = 0.4 },
	Special = { pull = 0.55, follow = 0.25, twist = 1.05, crouch = 0.5, step = 1, hold = 0.45 },
}

export type Attack = {
	weapon: string,
	kind: string, -- Types.AttackKind
	def: AttackDef,
	angle: number,
	combo: number,
	hand: string, -- "Right", "Left" or "Both": which dagger cuts; always "Right" for other weapons
}

--[[
	Which dagger makes a cut. A cut to the left starts on the right, where the right hand is, and the other way round.
	Steep cuts alternate with the combo. The third cut of a combo and everything bigger use both.
]]
function Poses.hand(weapon: string, kind: string, angle: number, combo: number): string
	if not Poses.style(weapon).dual then
		return "Right"
	elseif kind ~= "Light" or combo % 3 == 0 then
		return "Both"
	end
	local sideways = math.cos(angle)
	if math.abs(sideways) > 0.3 then
		return if sideways < 0 then "Right" else "Left"
	end
	return if combo % 2 == 0 then "Left" else "Right"
end

function Poses.newAttack(weapon: string, kind: string, def: AttackDef, angle: number, combo: number): Attack
	return { weapon = weapon, kind = kind, def = def, angle = angle, combo = combo, hand = Poses.hand(weapon, kind, angle, combo) }
end

local function wayOf(angle: number): number
	return if math.cos(angle) >= 0 then 1 else -1 -- the same choice as Swing.blade makes for spins
end

-- Where the blade points at time t of an attack, in aim space, and how far a thrust is out (0 to 1).
-- For spins also the angle the weapon has turned, and how far the body is ahead of it.
local function path(attack: Attack, accent: Accent, t: number): (Vector3, number, number, number)
	local def, angle = attack.def, attack.angle
	local half = math.rad(def.arc) / 2
	local k = math.clamp(t / def.windup, 0, 1)
	-- drawn back by the time three quarters of the wind-up are over, already on its way when the arc begins
	local drawn = if k < 0.74 then ease(k / 0.74) else 1 - ((k - 0.74) / 0.26) ^ 2
	local s = (t - def.windup) / def.active
	local r = math.clamp((t - def.windup - def.active) / def.recovery, 0, 1)

	if def.motion == "Spin" then
		local way = wayOf(angle)
		local full = math.rad(def.arc)
		local slope = 0.18 * math.sin(angle) -- as in Swing.blade, so the pose runs into and out of the spin without a jolt
		if s < 0 then
			local coil = -way * (accent.pull + 0.35) * drawn
			return Vector3.new(math.sin(coil), slope * math.cos(coil), -math.cos(coil)).Unit, 1, 0, 0
		elseif s <= 1 then
			return (Swing.blade(def, angle, s)), 1, way * full * s, way * 0.75 * math.min(s / 0.12, 1)
		end
		-- carry on to the next whole turn, so the body ends up facing the way it began
		local rest = math.ceil(def.arc / 360 - 1e-6) * 2 * math.pi - full
		local on = 1 - (1 - math.min(r / 0.55, 1)) ^ 2
		local turn = way * (full + rest * on)
		return Vector3.new(math.sin(turn), slope * math.cos(turn), -math.cos(turn)).Unit, 1, turn, way * 0.75 * (1 - on)
	elseif def.motion == "Thrust" then
		if s < 0 then
			local out = if k < 0.74 then 0.25 * (1 - ease(k / 0.74)) else 0.25 * ((k - 0.74) / 0.26) ^ 2
			return (Swing.blade(def, angle, 0)), out, 0, 0
		elseif s <= 1 then
			local dir, inner, outer = Swing.blade(def, angle, s)
			return dir, (outer - inner) / math.max(def.range - inner, 0.1), 0, 0
		end
		return (Swing.blade(def, angle, 1)), 1 - 0.7 * ramp(r, 0.2, 0.7), 0, 0
	end

	if s < 0 then
		return Swing.along(angle, -half - math.min(accent.pull, 2.7 - half) * drawn), 1, 0, 0
	elseif s <= 1 then
		return (Swing.blade(def, angle, s)), 1, 0, 0
	end
	-- a blade that went down is lifted out of the ground; any other runs on a little
	local ending = Swing.along(angle, half)
	local on = if ending.Y < -0.6 then -0.8 * ramp(r, 0.08, 0.7) else math.min(accent.follow, 2.7 - half) * ramp(r, 0, 0.35)
	return Swing.along(angle, half + on), 1, 0, 0
end

-- The cutting edge leads: square to the blade, in the plane the swing travels in
local function edgeOf(def: AttackDef, angle: number, dir: Vector3): Vector3
	local travel = if def.motion == "Spin" then Vector3.new(wayOf(angle), 0, 0) else Vector3.new(math.cos(angle), math.sin(angle), 0)
	return AHEAD:Cross(travel):Cross(dir)
end

-- Specials have an overhead wind-up of their own: how far the weapon is raised, 0 to 1
local function raised(attack: Attack, t: number): number
	if attack.kind ~= "Special" or attack.def.motion ~= "Arc" then
		return 0
	end
	local k = math.clamp(t / attack.def.windup, 0, 1)
	-- only if the arc begins high; from below the weapon would have to race round the body
	local start = Swing.along(attack.angle, -math.rad(attack.def.arc) / 2)
	return ramp(k, 0, 0.35) * (1 - ramp(k, 0.72, 0.98)) * ramp(start.Y, 0, 0.7)
end

--[[
	The pose at time t (seconds since the wind-up began).
	aim: rotation from aim space to the body's space. Returns how much of this pose to use, for the upper body and for the legs.
]]
function Poses.attack(attack: Attack, t: number, time: number, aim: CFrame, speed: number, body: Body): (number, number)
	local def, angle, hand = attack.def, attack.angle, attack.hand
	local style = Poses.style(attack.weapon)
	local accent = ACCENTS[attack.kind] or ACCENTS.Light
	local dir, out, turn, ahead = path(attack, accent, t)
	-- hips and shoulders are a moment ahead of the blade: that is what makes a swing look strong
	local soon = path(attack, accent, t + math.min(def.windup, def.active) * 0.3)
	local k = math.clamp(t / def.windup, 0, 1)
	local s = math.clamp((t - def.windup) / def.active, 0, 1)
	local r = math.clamp((t - def.windup - def.active) / def.recovery, 0, 1)
	local spinning = def.motion == "Spin"

	local spin = -(turn + ahead)
	body.spin = wrap(spin)
	local facing = if spinning then CFrame.Angles(0, -spin, 0) * aim else aim

	local up = raised(attack, t)
	if up > 0 then
		local high = Vector3.new(0.12, 1, 0.25).Unit
		dir, soon = dir:Lerp(high, up).Unit, soon:Lerp(high, up).Unit
	end
	local blade = facing:VectorToWorldSpace(dir)
	local lead = facing:VectorToWorldSpace(soon)
	local edge = facing:VectorToWorldSpace(edgeOf(def, angle, dir))

	-- torso
	local aimYaw = math.asin(math.clamp(-aim.LookVector.X, -1, 1))
	local side = lead.X * (1 + 0.4 * math.max(lead.Z, 0))
	local yaw, pitch = -side * accent.twist, 0
	if def.motion == "Thrust" then
		-- the striking shoulder goes back, then drives forward
		local striking = if hand == "Left" then -1 else 1
		yaw = aimYaw + (if hand == "Both" then 0.15 else striking) * lerp(-0.75, 0.85, out) * accent.twist * 0.8
		pitch = lerp(0.1, -0.32, out)
	else
		pitch = if lead.Y > 0 then lead.Y * 0.3 else lead.Y * 0.42 * accent.twist
	end
	yaw = math.clamp(yaw, -1.3, 1.3)
	local crouch = accent.crouch * (0.45 + 0.55 * math.max(ease(k), 0)) * (1 - 0.5 * ramp(r, 0.4, 1)) + style.crouch * 0.6
	local sink = Vector3.new(0, -crouch, lerp(0.22 * ease(k), -0.3 * accent.step, ease(s)))
	body.rootYaw, body.waistYaw = yaw * 0.38, yaw * 0.62
	body.rootPitch, body.waistPitch = pitch * 0.35, pitch * 0.75
	body.rootRoll, body.waistRoll = 0, -side * 0.07

	-- feet: the front one steps into the blow; which one is in front changes with every cut of a combo
	local leading = if attack.kind == "Light" and attack.combo % 2 == 0 then 1 else -1
	local strideOut = lerp(0.35, 0.8, ease(math.max(s, k * 0.4))) * accent.step
	local lifting = 0.35 * accent.step * math.sin(math.pi * ramp(t, def.windup * 0.55, def.windup + def.active * 0.6))
	local front = Vector3.new(leading * 0.16, lifting, -strideOut)
	local back = Vector3.new(-leading * 0.24, 0, 0.5 * accent.step)
	local hop = 0

	if spinning then
		-- on the toes, knees bent, turning with the weapon
		front = Vector3.new(leading * 0.3, 0.12 * math.sin(time * 26), -0.25)
		back = Vector3.new(-leading * 0.3, -0.12 * math.sin(time * 26), 0.3)
		if attack.weapon == "DualDaggers" then
			hop = 0.7 * math.sin(math.pi * math.clamp((t - def.windup * 0.7) / (def.active + def.windup * 0.5), 0, 1))
		else
			body.rootPitch -= 0.1
		end
	elseif attack.kind == "Special" then
		if attack.weapon == "Greatsword" then
			-- Groundbreaker: jumps with the sword overhead and comes down with it
			hop = 1.5 * math.sin(math.pi * math.clamp((t - def.windup * 0.25) / (def.windup * 0.75 + def.active * 0.45), 0, 1))
			sink += Vector3.new(0, -0.45 * ramp(s, 0.4, 0.9) * (1 - ramp(r, 0.35, 0.9)), 0)
			front += Vector3.new(0, 0.5 * hop * 0.4, 0)
			back += Vector3.new(0, 0.5 * hop * 0.7, 0.2 * hop)
		elseif attack.weapon == "BattleAxe" then
			-- Executioner: stands tall, front knee up, shaking with the strain, then folds over the blow
			local tremble = up * k * 0.035
			sink += Vector3.new(tremble * math.sin(time * 47), up * 0.35 - 0.35 * ramp(s, 0.3, 0.9) * (1 - ramp(r, 0.4, 1)), 0)
			body.waistPitch += 0.22 * up
			front += Vector3.new(0, 0.85 * up, 0.25 * up)
		elseif attack.weapon == "DualDaggers" then
			-- Flashstep: flat out, behind the points
			body.rootPitch -= 0.7 * out
			body.waistPitch -= 0.1 * out
			sink += Vector3.new(0, 0.1, 0)
			front = Vector3.new(-0.1, 0.5, 0.35)
			back = Vector3.new(0.1, 0.75, 1.1)
		end
	end
	body.rootPos = sink + Vector3.new(0, hop, 0)
	body.rightFoot = (if leading > 0 then front else back) + Vector3.new(0, hop, 0)
	body.leftFoot = (if leading > 0 then back else front) + Vector3.new(0, hop, 0)
	body.rightToe = if hop > 0.2 then -0.5 else (if leading > 0 then 0 else -0.25 * s)
	body.leftToe = if hop > 0.2 then -0.5 else (if leading > 0 then -0.25 * s else 0)
	body.knees = yaw * 0.25
	look(body, if spinning then 0 else aimYaw, math.asin(math.clamp(aim.LookVector.Y, -1, 1)) + (if up > 0 then 0.1 else 0), 0.85)

	-- hands
	local lift = Vector3.new(0, body.rootPos.Y * 0.8, body.rootPos.Z * 0.6)
	if style.dual then
		local gap = 0.42
		local function dagger(sign: number): Vector3
			return lift + Vector3.new(sign * gap, -0.05, -0.25)
		end
		local main = if hand == "Left" then -1 else 1
		local position
		if def.motion == "Thrust" then
			position = lift
				+ Vector3.new(main * lerp(0.95, 0.25, out), lerp(-0.45, 0.05, out), lerp(0.25, -0.2, out))
				+ blade * (1.55 * out)
		else
			position = inFront(body, dagger(main) + blade * style.reach, -0.1)
		end
		local cutting = handle(position, blade, edge)
		local other
		if hand == "Both" then
			local flip = Vector3.new(-1, 1, 1)
			if def.motion == "Thrust" then
				-- both points close in on the same spot
				local way = aim:VectorToWorldSpace(dir * flip)
				other = handle(position * flip, way, edge * flip)
			elseif spinning then
				local far = Vector3.new(-blade.X, blade.Y, -blade.Z)
				other = handle(dagger(-1) + far * style.reach, far, -edge)
			else
				-- follows a moment behind the first
				local late = facing:VectorToWorldSpace((path(attack, accent, math.max(t - def.active * 0.35, 0))))
				other = handle(dagger(-1) + late * style.reach * 0.95, late, facing:VectorToWorldSpace(edgeOf(def, angle, dir)))
			end
		else
			-- the idle hand keeps its guard, drawn back to balance the cut
			local guard = if main > 0 then style.ready.off else style.ready.main
			other = attach(body, guard + Vector3.new(-main * 0.15, 0.1, 0.35))
		end
		if main > 0 then
			body.main, body.off = cutting, other
		else
			body.main, body.off = other, cutting
		end
		body.left = 0
	else
		local position
		if def.motion == "Thrust" then
			local drawnBack = attach(body, CFrame.new(0.55, -0.35, 0.45)).Position
			position = drawnBack:Lerp(lift + Vector3.new(0.25, -0.05, -0.2) + blade * 1.75, out)
		else
			position = inFront(body, lift + Vector3.new(0.12, -0.12, -0.3) + blade * style.reach, -0.5)
		end
		body.main = handle(position, blade, edge)
		-- a full lunge is longer with one hand: the left lets go as the thrust goes out
		body.left = if def.motion == "Thrust" then lerp(1, 0.1, ramp(out, 0.35, 0.9)) else 1
	end
	body.leftHand = attach(body, CFrame.new(-1.2, -0.7, -0.4)).Position

	-- how much of this to use: all of it until the blow is over, then less and less
	local weight = 1 - ramp(r, if spinning then 0.55 else accent.hold, 1)
	local planted = 1 - math.clamp((speed - 5) / 8, 0, 1)
	if spinning or hop > 0 or attack.kind == "Special" then
		planted = 1
	end
	return weight, weight * planted
end

-- Holding a heavy attack back: drawn to the limit, trembling more the longer it is held
function Poses.hold(attack: Attack, held: number, time: number, aim: CFrame, speed: number, body: Body)
	local power = math.clamp(held / 1.1, 0, 1)
	Poses.attack(attack, attack.def.windup * 0.74, time, aim, speed, body)
	local shake = 0.012 + 0.035 * power * power
	local tremble = Vector3.new(math.sin(time * 53), math.sin(time * 61 + 1), math.sin(time * 47 + 2)) * shake
	body.rootPos += Vector3.new(0, -0.16 * power, 0.12 * power) + tremble * 0.4
	body.main += tremble
	body.off += tremble
	body.waistYaw *= 1 + 0.18 * power
end

-- The time at which an attack is over
function Poses.duration(def: AttackDef): number
	return def.windup + def.active + def.recovery
end

-- Reactions ---------------------------------------------------------------------------------------
-- dir: the way of the dash in the body's own space
function Poses.dash(weapon: string, dir: Vector3, k: number, body: Body)
	local style = Poses.style(weapon)
	local lean = 0.75 * (1 - 0.6 * ramp(k, 0.65, 1))
	body.spin = 0
	body.rootPos = Vector3.new(dir.X * 0.35, -0.5, dir.Z * 0.35)
	body.rootPitch, body.rootRoll = dir.Z * lean * 0.7, -dir.X * lean * 0.7
	body.rootYaw = -dir.X * 0.35
	body.waistPitch, body.waistRoll = dir.Z * lean * 0.45, -dir.X * lean * 0.35
	body.waistYaw = dir.X * 0.2
	look(body, 0, 0, 0.8)
	-- one leg reaches ahead, the other pushes off; the weapon trails
	body.rightFoot = Vector3.new(0.1 - dir.X * 1.1, 0.35, -dir.Z * 1.15)
	body.leftFoot = Vector3.new(-0.1 + dir.X * 0.9, 0.12, dir.Z * 0.85)
	body.rightToe, body.leftToe = -0.7, 0.1
	body.knees = body.rootYaw
	local trail = Vector3.new(-dir.X * 0.25, 0.05, -dir.Z * 0.35)
	body.main = attach(body, style.run.main + trail)
	body.off = attach(body, style.run.off + trail)
	body.left = 0
	body.leftHand = attach(body, CFrame.new(-1.45 - dir.X * 0.3, -0.6, -dir.Z * 0.8)).Position
end

function Poses.stun(weapon: string, time: number, body: Body)
	local style = Poses.style(weapon)
	local sway = math.sin(time * 3.1)
	body.spin = 0
	body.rootPos = Vector3.new(0.08 * sway, -0.42, 0.15)
	body.rootPitch, body.rootYaw, body.rootRoll = -0.12, 0, 0.07 * sway
	body.waistPitch, body.waistYaw, body.waistRoll = -0.32, -0.15 + 0.1 * math.sin(time * 2.3), 0.09 * sway
	body.neckPitch, body.neckYaw, body.neckRoll = -0.42, 0.12 * sway, 0.14 * sway
	-- the weapon hangs, its point near the ground
	body.main = attach(body, handle(Vector3.new(1, -1.1, -0.45), Vector3.new(0.3, 0.12, -0.95), Vector3.new(0, -1, 0)))
	body.off = attach(body, mirrored(Vector3.new(1, -1.1, -0.45), Vector3.new(0.3, 0.12, -0.95), Vector3.new(0, -1, 0)))
	body.left = 0
	body.leftHand = attach(body, CFrame.new(-0.55, -0.35, -0.95)).Position
	body.rightFoot, body.leftFoot = Vector3.new(0.35, 0, 0.35), Vector3.new(-0.3, 0, -0.35)
	body.rightToe, body.leftToe, body.knees = 0, 0, if style.dual then 0 else -0.1
end

-- Flying from a hit. velocity: in the body's own space. tumble: how wildly, 0 to 1.
function Poses.launched(velocity: Vector3, tumble: number, time: number, body: Body)
	local flat = Vector3.new(velocity.X, 0, velocity.Z)
	local speed = flat.Magnitude
	local dir = if speed > 1 then flat / speed else Vector3.zAxis
	-- head first the way it flies, limbs dragging behind
	local tilt = math.clamp(speed / 50, 0.25, 1) * (0.85 + 0.45 * tumble)
	local flail = math.sin(time * 13)
	local other = math.sin(time * 11 + 1.7)
	body.spin = 0
	body.rootPos = Vector3.new(0, 0.1, 0)
	body.rootPitch, body.rootRoll = dir.Z * tilt, -dir.X * tilt
	body.rootYaw = 0.35 * tumble * math.sin(time * 4)
	body.waistPitch, body.waistYaw, body.waistRoll = -dir.Z * 0.3 - 0.15, 0.25 * other * tumble, dir.X * 0.25
	body.neckPitch, body.neckYaw, body.neckRoll = -dir.Z * 0.35, 0, dir.X * 0.25
	local drag = -dir
	body.main = attach(
		body,
		handle(Vector3.new(1.45, 0.15 + 0.3 * flail, 0) + drag * 0.7, (drag + Vector3.new(0.35, 0.3 * other + 0.2, 0)).Unit, Vector3.yAxis)
	)
	body.off = attach(
		body,
		handle(
			Vector3.new(-1.45, 0.15 + 0.3 * other, 0) + drag * 0.7,
			(drag + Vector3.new(-0.35, 0.3 * flail + 0.2, 0)).Unit,
			Vector3.yAxis
		)
	)
	body.left = 0
	body.leftHand = attach(body, CFrame.new(Vector3.new(-1.5, 0.2 + 0.35 * other, 0) + drag * 0.7)).Position
	-- the legs trail on the side the hit came from
	body.rightFoot = drag * (1.55 + 0.2 * flail) + Vector3.new(0.25, 1.2 + 0.4 * flail, 0)
	body.leftFoot = drag * (1.4 - 0.2 * flail) + Vector3.new(-0.25, 1.35 - 0.4 * flail, 0)
	body.rightToe, body.leftToe, body.knees = -0.5, -0.5, 0
end

-- Going down for good. dir: the way it falls, in the body's own space. drop: from the hips to the ground, in studs.
-- Used where a physical ragdoll is not possible.
function Poses.fallen(dir: Vector3, k: number, drop: number, body: Body)
	local down = ease(math.min(k / 0.75, 1))
	local bounce = 0.35 * math.sin(math.pi * math.clamp((k - 0.75) / 0.25, 0, 1)) * (if k < 1 then 1 else 0)
	local flat = 1.45 * down
	body.spin = 0
	body.rootPos = dir * 1.1 * down + Vector3.new(0, -math.max(drop - 0.55, 0) * down * down + bounce, 0)
	body.rootPitch, body.rootRoll, body.rootYaw = dir.Z * flat, -dir.X * flat, 0.25 * down
	body.waistPitch, body.waistYaw, body.waistRoll = 0.12 * down * dir.Z, 0.3 * down, 0
	body.neckPitch, body.neckYaw, body.neckRoll = 0.1 * down, 0.5 * down, 0.2 * down
	body.main = attach(body, handle(Vector3.new(1.7, 0.4 * down, 0.1), Vector3.new(0.75, 0.6, -0.2), Vector3.new(0, 0, -1)))
	body.off = attach(body, handle(Vector3.new(-1.7, 0.1, 0.1), Vector3.new(-0.9, -0.2, -0.3), Vector3.new(0, 0, -1)))
	body.left = 0
	body.leftHand = attach(body, CFrame.new(-1.7, 0.3 * down, 0.05)).Position
	-- The feet lie out along the ground, on the side it did not fall to
	local out = -dir * 1.35 * down
	body.rightFoot = out + Vector3.new(0.45 * down, 0.35 * down, 0)
	body.leftFoot = out + Vector3.new(-0.35 * down, 0.3 * down, 0) - dir * 0.2
	body.rightToe, body.leftToe, body.knees = -0.6 * down, -0.4 * down, 0
end

-- Flourishes --------------------------------------------------------------------------------------
function Poses.victory(weapon: string, time: number, body: Body)
	local style = Poses.style(weapon)
	local beat = math.sin(time * 3.4)
	local pump = math.max(beat, 0)
	body.spin = 0
	body.rootPos = Vector3.new(0, -0.1 - 0.08 * pump, 0)
	body.rootPitch, body.rootYaw, body.rootRoll = 0.05, 0.12, 0
	body.waistPitch, body.waistYaw, body.waistRoll = 0.16, 0.12, 0.05
	body.neckPitch, body.neckYaw, body.neckRoll = 0.18, -0.15, 0
	body.main = attach(body, handle(Vector3.new(1.1, 1.35 + 0.2 * pump, -0.35), Vector3.new(0.08, 1, -0.12), Vector3.new(-1, 0, -0.4)))
	body.off = attach(body, handle(Vector3.new(-1.1, 1.35 + 0.2 * pump, -0.35), Vector3.new(-0.08, 1, -0.12), Vector3.new(1, 0, -0.4)))
	body.left = 0
	body.leftHand = attach(body, CFrame.new(-1.15, -0.85, 0.25)).Position -- fist at the hip
	body.rightFoot, body.leftFoot = Vector3.new(0.35, 0, 0.1), Vector3.new(-0.35, 0, -0.15)
	body.rightToe, body.leftToe, body.knees = 0, 0, if style.dual then 0 else 0.05
end

Poses.INSPECT_TIME = 2.6

-- Holds the weapon up, turns it in the light and gives it one twirl
function Poses.inspect(weapon: string, t: number, body: Body): number
	local style = Poses.style(weapon)
	local k = math.clamp(t / Poses.INSPECT_TIME, 0, 1)
	local roll = math.rad(200) * ramp(k, 0.15, 0.55)
	local twirl = 2 * math.pi * ramp(k, 0.62, 0.9)
	body.spin = 0
	body.rootPos = Vector3.new(0, -0.06, 0)
	body.rootPitch, body.rootYaw, body.rootRoll = 0, -0.1, 0
	body.waistPitch, body.waistYaw, body.waistRoll = 0.02, -0.12, 0
	body.neckPitch, body.neckYaw, body.neckRoll = 0.02, -0.25, -0.08
	local held = handle(Vector3.new(0.55, 0.05, -1.25), Vector3.new(-0.35, 0.92, -0.1), Vector3.new(-0.5, 0, -1))
	body.main = attach(body, held * CFrame.Angles(0, roll, 0) * CFrame.Angles(twirl, 0, 0))
	local second = handle(Vector3.new(-0.7, -0.2, -1.1), Vector3.new(0.35, 0.9, -0.2), Vector3.new(0.5, 0, -1))
	body.off = attach(body, second * CFrame.Angles(0, -roll, 0) * CFrame.Angles(twirl, 0, 0))
	body.left = 0
	body.leftHand = attach(body, CFrame.new(-0.9, -0.95, -0.5)).Position
	body.rightFoot, body.leftFoot = Vector3.new(0.25, 0, 0.2), Vector3.new(-0.2, 0, -0.25)
	body.rightToe, body.leftToe, body.knees = 0, 0, if style.dual then 0 else -0.1
	return ramp(k, 0, 0.12) * (1 - ramp(k, 0.9, 1))
end

return Poses
