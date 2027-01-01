--!strict
--!native
--[[
	What a fighter's body does, moment by moment: standing, running, blocking, swinging, being hit. Pure functions that fill a
	Skeleton.Body from numbers; no instances, no services beyond finding the shared modules, so the tests can pose a rig without Roblox.

	During the active part of an attack the blade direction comes from Swing.blade and from nothing else. Everything the
	body does around it (twist, lean, step, hop) is decoration that must never bend the blade away from where it hits.
	Only the ground does: Skeleton keeps a blade above it that the hit check lets sink in.

	What makes a swing look strong is the order of things. The body coils against the cut, hips first; the weight goes to the
	back foot; then everything lets go from the ground up, hips, chest, arms, blade; and the blade runs on after the blow.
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

-- For poses without a special grip or stance
local function free(body: Body)
	body.slide, body.tipAt, body.bite, body.lean = 0, 0, 0, AHEAD
	body.rightTurn, body.leftTurn = 0, 0
end

-- Head looks where the fighter aims, whatever the torso does
local function look(body: Body, yaw: number, pitch: number, share: number)
	body.neckYaw = math.clamp(wrap(yaw - body.rootYaw - body.waistYaw), -1.15, 1.15) * share
	body.neckPitch = math.clamp(pitch - body.rootPitch - body.waistPitch, -0.7, 0.7) * share
	body.neckRoll = -(body.rootRoll + body.waistRoll) * 0.5 * share
end

-- How each weapon is carried ----------------------------------------------------------------------
type Carry = { main: CFrame, off: CFrame, left: number, slide: number }
type Style = {
	dual: boolean,
	twist: number, -- how far the torso is turned to the right at rest (left foot in front)
	crouch: number,
	stance: Vector3, -- feet at rest: how far apart sideways, how far the front one is ahead, how far the back one is behind
	hunch: number, -- lean of the back at rest; negative is forward
	pulse: number, -- breaths a second: heavy weapons breathe slowly, daggers never stand still
	bounce: number,
	heft: number, -- how much the body has to work to move the weapon
	grip: number, -- how far down the shaft it is held during a swing, 0 to 1
	ready: Carry,
	run: Carry,
	block: Carry,
	reach: number, -- distance of the hands from the chest during a swing; more than the arms are long means straight arms
}

local function mirrored(position: Vector3, dir: Vector3, edge: Vector3): CFrame
	local flip = Vector3.new(-1, 1, 1)
	return handle(position * flip, dir * flip, edge * flip)
end

local function carry(position: Vector3, dir: Vector3, edge: Vector3, left: number, slide: number?): Carry
	return { main = handle(position, dir, edge), off = mirrored(position, dir, edge), left = left, slide = slide or 0 }
end

-- The camera is behind the fighter, so at rest a weapon has to stand out from the body: up over the shoulder or out to the side,
-- and with its flat turned to the back.
local STYLES: { [string]: Style } = {
	Greatsword = {
		dual = false,
		twist = 0.5,
		crouch = 0.26,
		stance = Vector3.new(0.3, 0.62, 0.72),
		hunch = -0.06,
		pulse = 0.27,
		bounce = 0.05,
		heft = 1.15,
		grip = 0.45,
		-- upright beside the right shoulder
		ready = carry(Vector3.new(0.85, -0.35, -0.75), Vector3.new(0.5, 0.86, 0.14), Vector3.new(-0.9, 0.5, -0.36), 1, 0.2),
		-- low and trailing, the point behind the right hip
		run = carry(Vector3.new(1.05, -0.7, -0.1), Vector3.new(0.5, 0.1, 0.9), Vector3.new(0.35, -0.9, -0.1), 0, 0.1),
		block = carry(Vector3.new(0.8, -0.25, -1.15), Vector3.new(-0.9, 0.5, -0.05), Vector3.new(0, 0.3, -1), 0.9),
		reach = 2.3,
	},
	DualDaggers = {
		dual = true,
		twist = 0.22,
		crouch = 0.42,
		stance = Vector3.new(0.34, 0.6, 0.72),
		hunch = -0.2,
		pulse = 0.62,
		bounce = 0.07,
		heft = 0.8,
		grip = 0,
		-- wide and low, points out to both sides
		ready = carry(Vector3.new(1.3, -0.62, -0.75), Vector3.new(0.62, 0.5, -0.6), Vector3.new(0.35, -0.7, -0.6), 0),
		run = carry(Vector3.new(1.45, -0.75, 0.35), Vector3.new(0.6, -0.05, 0.8), Vector3.new(0.5, -1, 0), 0),
		block = carry(Vector3.new(0.35, 0.05, -1.25), Vector3.new(-0.68, 0.7, -0.15), Vector3.new(0, 0.2, -1), 0),
		reach = 2.3,
	},
	Spear = {
		dual = false,
		twist = 0.62,
		crouch = 0.3,
		stance = Vector3.new(0.3, 0.7, 0.8),
		hunch = -0.1,
		pulse = 0.36,
		bounce = 0.05,
		heft = 0.95,
		grip = 0.12,
		-- held out to the right in one hand, the end low in front of the left knee
		ready = carry(Vector3.new(1.15, -0.45, -0.85), Vector3.new(0.68, 0.7, -0.12), Vector3.new(0.7, -0.7, 0), 0, 0.3),
		-- one hand, the head trailing up behind the shoulder
		run = carry(Vector3.new(1.2, -0.7, -0.05), Vector3.new(0.46, 0.14, 0.86), Vector3.new(0.5, -1, 0), 0, 0.42),
		block = carry(Vector3.new(0.6, -0.45, -1.1), Vector3.new(-0.72, 0.68, -0.1), Vector3.new(0, 0.2, -1), 1, 0.1),
		reach = 2.2,
	},
	BattleAxe = {
		dual = false,
		twist = 0.44,
		crouch = 0.32,
		stance = Vector3.new(0.38, 0.6, 0.7),
		hunch = -0.12,
		pulse = 0.3,
		bounce = 0.055,
		heft = 1.3,
		grip = 0.4,
		-- the head hangs out to the right, ready to be thrown over
		ready = carry(Vector3.new(0.8, -0.55, -0.7), Vector3.new(0.82, 0.55, 0.1), Vector3.new(0.5, -0.8, 0.1), 1, 0.15),
		-- resting on the shoulder
		run = carry(Vector3.new(0.95, -0.15, -0.65), Vector3.new(0.4, 0.6, 0.72), Vector3.new(0.75, 0.3, -0.6), 0, 0.1),
		block = carry(Vector3.new(0.4, 0, -1.2), Vector3.new(-0.3, 0.95, -0.1), Vector3.new(0, 0.1, -1), 1),
		reach = 2.3,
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
	return if speed < 0.5 then 0 else 2 * math.pi * (0.9 + speed * 0.062)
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
	local breath = math.sin(time * 2 * math.pi * style.pulse)
	local sway = math.sin(time * 0.83)
	-- now and then the shoulders are rolled and the weapon is settled in the hands
	local shrug = math.sin(math.pi * math.clamp(time % 6.4 / 0.8, 0, 1)) * still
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
	local swing = math.cos(phase)
	local bob = math.abs(math.sin(phase)) * lerp(0.12, 0.26, run) * moving
	body.rootPos = Vector3.new(
		dirX * 0.12 * moving + 0.07 * sway * still,
		-style.crouch * lerp(1, 0.75, moving) - style.bounce * breath * still + bob - lerp(0.05, 0.14, run) * moving - motion.squash * 0.85,
		dirZ * lerp(0.1, 0.35, run) * moving + 0.1 * still
	)
	local lean = lerp(0.12, 0.36, run) * moving
	body.rootPitch = dirZ * lean * 0.6 - motion.squash * 0.25
	body.rootRoll = -dirX * lean * 0.6 + 0.05 * math.sin(phase) * moving
	body.rootYaw = hips - twist * 0.45 * still + lerp(0.12, 0.22, run) * swing * moving
	body.waistPitch = dirZ * lean * 0.7
		+ (style.hunch + 0.03 * breath) * still
		- motion.squash * 0.3
		+ math.clamp(motion.aimPitch, -0.6, 0.6) * 0.25
	body.waistRoll = -dirX * lean * 0.3 - 0.06 * math.sin(phase) * moving - 0.035 * sway * still
	body.waistYaw = aim * 0.7 - hips * 0.85 - twist * lerp(1, 0.55, still) - lerp(0.2, 0.42, run) * swing * moving + 0.03 * sway * still
	look(body, motion.aimYaw, motion.aimPitch, 0.9)

	-- feet
	local length, lift = lerp(0.8, 1.45, run) * moving, lerp(0.5, 0.9, run) * moving
	local right, rightToe = step(phase, dirX, dirZ, length, lift, run)
	local left, leftToe = step(phase + math.pi, dirX, dirZ, length, lift, run)
	local stance = style.stance
	body.rightFoot = right + Vector3.new(stance.X, 0, stance.Z) * still
	body.leftFoot = left + Vector3.new(-stance.X, 0, -stance.Y) * still
	body.rightToe, body.leftToe = rightToe, leftToe
	body.knees = hips - twist * 0.25 * still
	body.rightTurn, body.leftTurn = -0.55 * still, 0.12 * still

	-- weapon: carried at the ready, let down while sprinting
	local heave = Vector3.new(
		0.06 * swing * moving + 0.02 * sway * still,
		(0.07 * math.sin(phase * 2) * moving + (0.045 * breath + 0.2 * shrug) * still) * style.heft + 0.45 * motion.squash,
		0
	)
	local tilt = CFrame.Angles(
		(0.05 * math.sin(phase * 2 + 0.6) * moving + 0.025 * math.sin(time * 2 * math.pi * style.pulse - 0.9) * still) * style.heft,
		0,
		0
	)
	body.main = attach(body, (style.ready.main:Lerp(style.run.main, run) + heave) * tilt)
	body.off = attach(body, (style.ready.off:Lerp(style.run.off, run) + heave * Vector3.new(1, if style.dual then -1 else 1, 1)) * tilt)
	body.left = lerp(style.ready.left, style.run.left, run)
	body.slide = lerp(style.ready.slide, style.run.slide, run)
	body.tipAt, body.bite = 0, 0
	body.lean = AHEAD
	-- the free arm pumps against the legs
	body.leftHand =
		attach(body, CFrame.new(-1.2, -0.95 + 0.4 * run + 0.25 * run * math.max(-swing, 0), -0.35 - 1.05 * run * -swing)).Position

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
		body.rightTurn, body.leftTurn = body.rightTurn * (1 - k), body.leftTurn * (1 - k)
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
	body.rootPos = Vector3.new(0, -style.crouch - 0.3, 0.25)
	body.rootPitch, body.rootRoll = -0.08, 0
	body.rootYaw = aim * 0.3 - 0.12
	body.waistPitch, body.waistRoll = -0.12 + tremble + motion.aimPitch * 0.35, 0
	body.waistYaw = aim * 0.7 - (if style.dual then 0 else 0.18)
	look(body, motion.aimYaw, motion.aimPitch, 0.9)
	body.main = attach(body, style.block.main)
	body.off = attach(body, style.block.off)
	body.left = style.block.left
	body.slide, body.tipAt, body.bite, body.lean = style.block.slide, 0, 0, AHEAD
	body.rightFoot = Vector3.new(0.34, 0, 0.95)
	body.leftFoot = Vector3.new(-0.26, 0, -0.62)
	body.rightToe, body.leftToe = 0, 0
	body.knees, body.rightTurn, body.leftTurn = -0.1, -0.6, 0.1
end

-- Attacks -----------------------------------------------------------------------------------------
type Accent = {
	pull: number, -- how far past the start of the arc the weapon is drawn, radians
	follow: number, -- how far it runs on after the end
	twist: number, -- turn of the body when it is wound up and when it has let go
	crouch: number,
	step: number,
	hold: number, -- share of the recovery the pose is held before the body returns to its stance
}
local ACCENTS: { [string]: Accent } = {
	Light = { pull = 0.45, follow = 0.5, twist = 1.0, crouch = 0.3, step = 0.85, hold = 0.22 },
	Heavy = { pull = 0.75, follow = 0.8, twist = 1.3, crouch = 0.46, step = 1.15, hold = 0.36 },
	Charged = { pull = 0.85, follow = 0.95, twist = 1.4, crouch = 0.56, step = 1.3, hold = 0.42 },
	Special = { pull = 0.6, follow = 0.5, twist = 1.2, crouch = 0.6, step = 1.15, hold = 0.45 },
	Strike = { pull = 0.85, follow = 0.95, twist = 1.4, crouch = 0.4, step = 1.2, hold = 0.36 },
	RopeMove = { pull = 0.6, follow = 0.5, twist = 1.2, crouch = 0.6, step = 1.15, hold = 0.45 },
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
	-- a blade that went into the ground stays there for a moment and is then lifted out; any other runs on, slower and slower
	local ending = Swing.along(angle, half)
	local on = if ending.Y < -0.6
		then -0.9 * ramp(r, 0.4, 0.95)
		else math.min(accent.follow, 2.75 - half) * (1 - (1 - math.min(r / 0.45, 1)) ^ 2.4)
	return Swing.along(angle, half + on), 1, 0, 0
end

-- The cutting edge leads: square to the blade, in the plane the swing travels in
local function edgeOf(def: AttackDef, angle: number, dir: Vector3): Vector3
	local travel = if def.motion == "Spin" then Vector3.new(wayOf(angle), 0, 0) else Vector3.new(math.cos(angle), math.sin(angle), 0)
	return AHEAD:Cross(travel):Cross(dir)
end

-- Specials have an overhead wind-up of their own: how far the weapon is raised, 0 to 1
local function raised(attack: Attack, t: number): number
	if (attack.kind ~= "Special" and attack.kind ~= "RopeMove") or attack.def.motion ~= "Arc" then
		return 0
	end
	local k = math.clamp(t / attack.def.windup, 0, 1)
	-- only if the arc begins high; from below the weapon would have to race round the body
	local start = Swing.along(attack.angle, -math.rad(attack.def.arc) / 2)
	return ramp(k, 0, 0.35) * (1 - ramp(k, 0.72, 0.98)) * ramp(start.Y, 0, 0.7)
end

--[[
	How far the body is wound up at time t: -1 fully coiled against the cut, 1 let go completely.
	It is coiled when three quarters of the wind-up are over, and lets go before the blade does.
]]
local function coil(def: AttackDef, t: number): number
	local k = t / def.windup
	if k < 0 then
		return 0
	elseif k < 0.68 then
		return -ease(k / 0.68)
	elseif k < 1 then
		return -1 + 0.6 * ((k - 0.68) / 0.32) ^ 2
	end
	local s = (t - def.windup) / def.active
	if s < 1 then
		return 1 - 1.4 * (1 - s) ^ 1.9
	end
	-- swings a little too far and comes back
	local r = (t - def.windup - def.active) / def.recovery
	return 1 + 0.12 * math.sin(math.pi * math.clamp(r / 0.4, 0, 1))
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
	local k = math.clamp(t / def.windup, 0, 1)
	local s = math.clamp((t - def.windup) / def.active, 0, 1)
	local r = math.clamp((t - def.windup - def.active) / def.recovery, 0, 1)
	local spinning, thrusting = def.motion == "Spin", def.motion == "Thrust"

	local spin = -(turn + ahead)
	body.spin = wrap(spin)
	local facing = if spinning then CFrame.Angles(0, -spin, 0) * aim else aim

	local up = raised(attack, t)
	if up > 0 then
		dir = dir:Lerp(Vector3.new(0.15, 1, 0.6).Unit, up).Unit
	end
	local blade = facing:VectorToWorldSpace(dir)
	local edge = facing:VectorToWorldSpace(edgeOf(def, angle, dir))

	-- The hips let go first and the chest follows: seen together they whip
	local chest = coil(def, t)
	local hips = coil(def, t + math.min(def.windup, def.active) * 0.35)
	local wound, loose = math.max(-chest, 0), math.max(chest, 0)
	local going = (hips + 1) / 2 -- the weight: 0 on the back foot, 1 on the front foot
	local aimYaw = math.asin(math.clamp(-aim.LookVector.X, -1, 1))
	local twist = accent.twist * (0.75 + 0.25 * style.heft)
	local across, rise = math.cos(angle), math.sin(angle) -- which way the blade travels
	-- which foot is in front: the one on the side the blow comes from. Straight cuts alternate with the combo.
	local leading = if math.abs(across) > 0.35 then (if across > 0 then 1 else -1) elseif attack.combo % 2 == 0 then 1 else -1

	local hipYaw, chestYaw, pitch, roll
	local sink = accent.crouch + style.crouch * 0.6
	if thrusting then
		-- the striking shoulder goes back, then drives forward, and the body stretches out behind the point
		local striking = if hand == "Left" then -1 else 1
		local both = if hand == "Both" then 0.25 else 1
		leading = striking
		hipYaw = striking * hips * twist * 0.42 * both
		chestYaw = striking * chest * twist * 0.62 * both
		pitch = lerp(0.1, -0.42, out)
		roll = 0
		sink += 0.12 * wound + 0.18 * loose
	elseif spinning then
		hipYaw, chestYaw = -across * hips * 0.35, -across * chest * 0.45
		pitch, roll = -0.16, -across * 0.1
		sink += 0.1
	else
		hipYaw = -across * hips * twist * 0.5
		chestYaw = -across * chest * twist * 0.62
		-- As the blade passes the front the right shoulder has to lead, or the pommel would end up inside the chest
		local front = math.max(-dir.Z, 0) ^ 3
		chestYaw += (0.55 - 0.3 * math.max(-across * chest, 0)) * front * (0.45 + 0.55 * math.abs(across))
		pitch = if rise < 0 then rise * (0.34 * -wound + 0.62 * loose) * twist else rise * (0.42 * -wound + 0.34 * loose) * twist
		roll = -across * chest * 0.14 + across * rise * 0.2 * wound
		-- low for a cut from below, tall for one from above, and the other way round when it is over
		sink *= 1 + rise * (0.45 * wound - 0.4 * loose)
	end
	hipYaw += aimYaw * 0.35
	chestYaw = math.clamp(chestYaw + aimYaw * 0.4, -1.15, 1.15)
	body.rootYaw, body.waistYaw = math.clamp(hipYaw, -1, 1), chestYaw
	body.rootPitch, body.waistPitch = pitch * 0.35, pitch * 0.75
	body.rootRoll, body.waistRoll = roll * 0.4, roll * 0.7

	-- weight: back and to the drawn side, then through the front foot
	local shift = Vector3.new(
		if thrusting or spinning then 0 else across * hips * 0.26 * accent.step,
		-sink,
		lerp(0.42, -0.5, going) * accent.step * (if spinning then 0 else 1)
	)

	-- feet: the front one steps into the blow, the heel of the other comes off the ground
	local stepped = ramp(t, def.windup * 0.45, def.windup + def.active * 0.3)
	local reach = if thrusting then lerp(0.35, 1.45, stepped) else lerp(0.42, 1.12, stepped)
	local front = Vector3.new(leading * 0.3, 0.4 * math.sin(math.pi * stepped) * accent.step, -reach * accent.step)
	local back = Vector3.new(-leading * 0.4, 0.28 * loose, (if thrusting then 1.05 else 0.85) * math.min(accent.step, 1.15))
	local backToe, backTurn, frontTurn = -0.55 * loose, lerp(1, 0.3, loose), 0.1
	local hop = 0

	if spinning then
		-- on the toes, knees bent, turning with the weapon
		front = Vector3.new(leading * 0.45, 0.14 * math.sin(time * 26), -0.5)
		back = Vector3.new(-leading * 0.45, -0.14 * math.sin(time * 26), 0.55)
		backToe, backTurn = -0.3, 0.2
		if attack.weapon == "DualDaggers" then
			hop = 1 * math.sin(math.pi * math.clamp((t - def.windup * 0.7) / (def.active + def.windup * 0.5), 0, 1))
		end
	elseif attack.kind == "Special" then
		if attack.weapon == "Greatsword" then
			-- Groundbreaker: jumps with the sword overhead and comes down with it
			hop = 2.3 * math.sin(math.pi * math.clamp((t - def.windup * 0.22) / (def.windup * 0.78 + def.active * 0.4), 0, 1))
			shift += Vector3.new(0, -0.35 * ramp(s, 0.35, 0.8) * (1 - ramp(r, 0.35, 0.9)), 0)
			front += Vector3.new(0, 0.32 * hop, 0)
			back += Vector3.new(0, 0.42 * hop, 0.1 * hop)
		elseif attack.weapon == "BattleAxe" then
			-- Executioner: stands tall, front knee up, shaking with the strain, then folds over the blow
			local tremble = up * k * 0.04
			shift += Vector3.new(tremble * math.sin(time * 47), up * 0.75 - 0.3 * ramp(s, 0.3, 0.9) * (1 - ramp(r, 0.4, 1)), 0)
			body.waistPitch += 0.25 * up
			front += Vector3.new(0, 1 * up, 0.15 * up)
		elseif attack.weapon == "DualDaggers" then
			-- Flashstep: flat out, behind the points
			body.rootPitch -= 0.75 * out
			body.waistPitch -= 0.1 * out
			shift += Vector3.new(0, 0.2, 0)
			front = Vector3.new(-0.1, 0.55, 0.35)
			back = Vector3.new(0.1, 0.8, 1.2)
		end
	end
	local rise_ = Vector3.new(0, hop, 0)
	body.rootPos = shift + rise_
	local backSide = -leading
	local toe = if hop > 0.2 then -0.5 else 0
	if leading > 0 then
		body.rightFoot, body.leftFoot = front + rise_, back + rise_
		body.rightToe, body.leftToe = toe, math.min(toe, backToe)
		body.rightTurn, body.leftTurn = -frontTurn, -backSide * 0.75 * backTurn
	else
		body.rightFoot, body.leftFoot = back + rise_, front + rise_
		body.rightToe, body.leftToe = math.min(toe, backToe), toe
		body.rightTurn, body.leftTurn = -backSide * 0.75 * backTurn, frontTurn
	end
	body.knees = hipYaw * 0.3
	look(body, if spinning then 0 else aimYaw, math.asin(math.clamp(aim.LookVector.Y, -1, 1)) + (if up > 0 then 0.1 else 0), 0.9)

	-- hands
	local lift = Vector3.new(body.rootPos.X * 0.5, body.rootPos.Y * 0.8, body.rootPos.Z * 0.6)
	body.slide, body.tipAt, body.bite = style.grip, 0, 0.6
	-- a blade too low for the ground comes round the right side on its way up, and stays in front on its way down
	body.lean = facing:VectorToWorldSpace(if rise > 0 then Vector3.new(1, 0, -0.35) else AHEAD)
	if style.dual then
		local gap = 0.5
		local function dagger(sign: number): Vector3
			return lift + Vector3.new(sign * gap, -0.05, -0.2)
		end
		local main = if hand == "Left" then -1 else 1
		local position
		if thrusting then
			position = lift + Vector3.new(main * lerp(1.6, 0.25, out), lerp(-0.5, 0.05, out), lerp(0.6, -0.2, out)) + blade * (2.2 * out)
		else
			position = inFront(body, dagger(main) + blade * style.reach, 0.15)
		end
		local cutting = handle(position, blade, edge)
		local other
		if hand == "Both" then
			local flip = Vector3.new(-1, 1, 1)
			if thrusting then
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
			-- the idle hand is drawn back to balance the cut
			local guard = if main > 0 then style.ready.off else style.ready.main
			other = attach(body, guard + Vector3.new(main * -0.1, 0.25 * loose, 0.2 + 0.55 * loose))
		end
		if main > 0 then
			body.main, body.off = cutting, other
		else
			body.main, body.off = other, cutting
		end
		body.left = 0
	else
		local position
		if thrusting then
			-- drawn back beside the hip; then the shaft runs through the hand until the point is where it hits
			local drawnBack = attach(body, CFrame.new(1.6, -0.5, 0.6)).Position
			position = drawnBack:Lerp(lift + Vector3.new(0.45, -0.1, -0.2) + blade * 2.2, out)
			body.slide = lerp(0.05, style.grip, out)
			body.tipAt = def.range * math.clamp(out, 0, 1)
		else
			-- clear of the head when the weapon is overhead, a little to the right when it points ahead
			local high, straight = math.max(blade.Y, 0), math.max(-blade.Z, 0)
			position =
				inFront(body, lift + Vector3.new(0.12 + 0.55 * high * high + 0.3 * straight, -0.12, -0.15) + blade * style.reach, -0.4)
			body.tipAt = def.range * s
		end
		body.main = handle(position, blade, edge)
		-- a full lunge is longer with one hand: the left lets go as the thrust goes out
		body.left = if thrusting then lerp(1, 0, ramp(out, 0.3, 0.75)) else 1
	end
	-- and swings back for balance
	body.leftHand = attach(body, CFrame.new(-1.45, lerp(-0.7, 0.15, loose), lerp(-0.4, 0.75, loose))).Position

	-- how much of this to use: all of it until the blow is over, then less and less
	local weight = 1 - ramp(r, if spinning then 0.55 else accent.hold, 1)
	local planted = 1 - math.clamp((speed - 6) / 9, 0, 1)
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
	body.waistYaw = math.clamp(body.waistYaw * (1 + 0.18 * power), -1.2, 1.2)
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
	free(body)
end

-- Sliding along the ground: down on one hip, leaning back, one leg out ahead and the free hand near the ground behind.
-- dir: the way it goes, in the body's own space, length 1
function Poses.slide(weapon: string, dir: Vector3, speed: number, time: number, body: Body)
	local style = Poses.style(weapon)
	local fast = math.clamp((speed - 20) / 50, 0, 1)
	local rough = math.sin(time * 37) * 0.02 * (0.5 + fast)
	-- going backwards the body tips over its own weapon, so it stays more upright
	local back = math.clamp(dir.Z * 1.4, 0, 1)
	local lean = (0.62 + 0.24 * fast) * (1 - 0.3 * back)
	local straighten = 0.3 + 0.27 * back
	body.spin = 0
	body.rootPos = Vector3.new(-dir.X * 0.3, -1.25 + rough, -dir.Z * 0.3)
	body.rootPitch, body.rootRoll = -dir.Z * lean, dir.X * lean
	body.rootYaw = 0.35 * math.abs(dir.Z)
	body.waistPitch, body.waistRoll = dir.Z * lean * straighten, -dir.X * lean * straighten
	body.waistYaw = -0.2
	look(body, 0, 0, 0.8)
	-- the leg on the side it goes to leads, so they never cross
	local ahead = dir * (1.7 + 0.15 * fast) + Vector3.new(0, 0.1 + rough, 0)
	local under = dir * 0.3 + Vector3.new(0, 0.05, 0)
	if dir.X >= -0.3 then
		body.rightFoot, body.leftFoot = ahead, under - Vector3.new(0.2, 0, 0)
		body.rightToe, body.leftToe = 0.55, 0
	else
		body.rightFoot, body.leftFoot = under + Vector3.new(0.2, 0, 0), ahead
		body.rightToe, body.leftToe = 0, 0.55
	end
	body.knees = body.rootYaw * 0.5
	-- the weapon is held up and out of the way
	local up = Vector3.new(0.1, 0.55, 0)
	body.main = attach(body, style.run.main + up)
	body.off = attach(body, style.run.off + up * Vector3.new(-1, 1, 1))
	body.left = 0
	body.leftHand = attach(body, CFrame.new(-1.35, -0.95, 0.35 + 0.2 * fast)).Position
	free(body)
end

-- Curled up in the air, for a flip (Body.flip turns it)
function Poses.tuck(weapon: string, body: Body)
	local style = Poses.style(weapon)
	body.spin = 0
	body.rootPos = Vector3.new(0, 0.1, 0.15)
	body.rootPitch, body.rootYaw, body.rootRoll = -0.3, 0, 0
	body.waistPitch, body.waistYaw, body.waistRoll = -0.55, 0, 0
	body.neckPitch, body.neckYaw, body.neckRoll = -0.35, 0, 0
	body.rightFoot, body.leftFoot = Vector3.new(0.05, 1.6, -0.75), Vector3.new(-0.05, 1.45, -0.6)
	body.rightToe, body.leftToe, body.knees = -0.5, -0.5, 0
	body.main = attach(body, style.run.main)
	body.off = attach(body, style.run.off)
	body.left = 0
	body.leftHand = attach(body, CFrame.new(-0.75, -1.05, -0.95)).Position -- at the shin
	free(body)
end

-- Hanging on a rope by the left hand. to: towards the hook, length 1; velocity: both in the body's own space
function Poses.swing(weapon: string, to: Vector3, velocity: Vector3, time: number, body: Body)
	local style = Poses.style(weapon)
	local flat = Vector3.new(velocity.X, 0, velocity.Z)
	local speed = flat.Magnitude
	local drag = if speed > 1 then flat * (-math.min(speed / 45, 1) / speed) else Vector3.zero
	body.spin = 0
	body.rootPos = Vector3.zero
	-- the body hangs in line with the rope
	body.rootPitch, body.rootYaw, body.rootRoll = to.Z * 0.65, 0.15, -to.X * 0.65
	body.waistPitch, body.waistYaw, body.waistRoll = 0.12, 0.2, 0
	body.neckPitch, body.neckYaw, body.neckRoll = -to.Z * 0.35, -0.3, to.X * 0.3
	body.main = attach(body, style.run.main)
	local shoulder = attach(body, CFrame.new(-0.97, 0.6, 0)).Position
	local hand = inFront(body, shoulder + to * 1.4, 0.35)
	body.left = 0
	body.leftHand = hand
	body.off = handle(hand, (to * 0.3 + AHEAD).Unit, Vector3.yAxis) -- a second weapon stays in the hand that holds the rope
	-- legs trail behind the swing, one knee drawn up
	local kick = 0.08 * math.sin(time * 5)
	body.rightFoot = drag * 1.1 + Vector3.new(0.1, 0.35 + kick, 0.1)
	body.leftFoot = drag * 0.7 + Vector3.new(-0.1, 0.95 - kick, -0.35)
	body.rightToe, body.leftToe, body.knees = -0.55, -0.4, 0
	free(body)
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
	free(body)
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
	free(body)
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
	free(body)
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
	free(body)
end

Poses.INSPECT_TIME = 2.6

-- Both hands for an inspect: `position` and the way of the blade for the right one, the left one is its mirror image
local function show(body: Body, position: Vector3, dir: Vector3, edge: Vector3, turn: CFrame, mirror: CFrame)
	body.main = attach(body, handle(position, dir, edge) * turn)
	body.off = attach(body, mirrored(position, dir, edge) * mirror)
end

-- The inspects that can be bought, by the `style` of the cosmetic. k: 0 to 1 through it. The torso has to be set before the hands.
local INSPECTS: { [string]: (k: number, body: Body) -> () } = {
	-- Twice round the wrist beside the shoulder, quicker and quicker, then held still
	Spin = function(k, body)
		local round = 4 * math.pi * ramp(k, 0.14, 0.72)
		local brace = ramp(k, 0.08, 0.2) * (1 - ramp(k, 0.72, 0.86))
		body.rootPos = Vector3.new(0, -0.12 - 0.08 * brace, 0)
		body.waistYaw, body.waistRoll = -0.2 - 0.12 * brace, -0.05 * brace
		body.neckYaw = -0.25
		show(
			body,
			Vector3.new(1.05, 0.1, -1),
			Vector3.new(0.12, 1, -0.15),
			Vector3.new(0, 0, -1),
			CFrame.Angles(round, 0, 0),
			CFrame.Angles(round, 0, 0)
		)
	end,
	-- Upright in front of the face, a nod, then swept down and out to the side
	Salute = function(k, body)
		local sweep = ramp(k, 0.56, 0.74)
		local nod = ramp(k, 0.3, 0.42) * (1 - ramp(k, 0.5, 0.6))
		body.rootPos = Vector3.new(0, 0.02, 0)
		body.waistPitch, body.waistYaw = 0.05 - 0.22 * nod, -0.3 * sweep
		body.neckPitch, body.neckYaw = 0.08 - 0.35 * nod, 0.2 * sweep
		body.rightFoot, body.leftFoot = Vector3.new(0.06, 0, 0.05), Vector3.new(-0.06, 0, 0.05) -- heels together
		show(
			body,
			Vector3.new(0.3, 0.05, -1.15):Lerp(Vector3.new(1.55, -0.45, -0.65), sweep),
			Vector3.new(-0.04, 1, 0.02):Lerp(Vector3.new(0.75, -0.35, -0.6), sweep),
			Vector3.new(1, 0, 0),
			CFrame.identity,
			CFrame.identity
		)
	end,
	-- Down with the knees, up over the head with two turns, and caught low again
	Toss = function(k, body)
		local dip = ramp(k, 0.06, 0.2) * (1 - ramp(k, 0.2, 0.32)) + ramp(k, 0.62, 0.72) * (1 - ramp(k, 0.76, 0.9))
		local up = ramp(k, 0.2, 0.4) * (1 - ramp(k, 0.5, 0.7))
		local round = 4 * math.pi * ramp(k, 0.22, 0.68)
		body.rootPos = Vector3.new(0, -0.1 - 0.42 * dip + 0.1 * up, 0)
		body.waistPitch = -0.12 * dip + 0.14 * up
		body.neckPitch = 0.45 * up -- eyes on it
		show(
			body,
			Vector3.new(0.75, -0.55 - 0.3 * dip, -1.05):Lerp(Vector3.new(0.55, 1.55, -0.55), up),
			Vector3.new(0.2, 1, -0.25),
			Vector3.new(0, 0, -1),
			CFrame.Angles(round, 0, 0),
			CFrame.Angles(round, 0, 0)
		)
	end,
	-- A figure of eight across the body, three turns, ending with arms wide open
	Flourish = function(k, body)
		local through = ramp(k, 0.1, 0.72)
		local wide = ramp(k, 0.68, 0.82)
		local side = math.sin(through * 4 * math.pi) * (1 - wide)
		local round = 6 * math.pi * through
		body.rootPos = Vector3.new(0.1 * side, -0.2 + 0.1 * wide, 0)
		body.rootYaw = -0.1 - 0.25 * side
		body.waistYaw, body.waistRoll = -0.12 - 0.4 * side, -0.1 * side
		body.waistPitch = 0.12 * wide
		body.neckYaw, body.neckPitch = 0.45 * side, 0.15 * wide
		body.leftHand = attach(body, CFrame.new(-0.95 - 0.7 * wide, -0.8 + 0.85 * wide, -0.45)).Position
		show(
			body,
			Vector3.new(0.75 + 0.5 * side, 0, -1.15):Lerp(Vector3.new(1.6, 0.35, -0.5), wide),
			Vector3.new(0.35 * side, 1, -0.2):Lerp(Vector3.new(0.7, 0.7, -0.1), wide),
			Vector3.new(0.4 * side, 0, -1),
			CFrame.Angles(round, 0, 0) * CFrame.Angles(0, 0.5 * side, 0),
			CFrame.Angles(round, 0, 0) * CFrame.Angles(0, -0.5 * side, 0)
		)
	end,
}

-- Holds the weapon up, turns it in the light and gives it one twirl; or the one that was bought
function Poses.inspect(weapon: string, t: number, body: Body, bought: string?): number
	local style = Poses.style(weapon)
	local k = math.clamp(t / Poses.INSPECT_TIME, 0, 1)
	local other = if bought then INSPECTS[bought] else nil
	if other then
		body.spin = 0
		body.rootPitch, body.rootYaw, body.rootRoll = 0, -0.1, 0
		body.waistPitch, body.waistYaw, body.waistRoll = 0.02, -0.12, 0
		body.neckPitch, body.neckYaw, body.neckRoll = 0.02, 0, 0
		body.left = 0
		body.rightFoot, body.leftFoot = Vector3.new(0.25, 0, 0.2), Vector3.new(-0.2, 0, -0.25)
		body.rightToe, body.leftToe, body.knees = 0, 0, if style.dual then 0 else -0.1
		body.leftHand = attach(body, CFrame.new(-0.9, -0.95, -0.5)).Position
		other(k, body)
		free(body)
		return ramp(k, 0, 0.1) * (1 - ramp(k, 0.9, 1))
	end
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
	free(body)
	return ramp(k, 0, 0.12) * (1 - ramp(k, 0.9, 1))
end

return Poses
