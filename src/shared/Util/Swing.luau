--!strict
--[[
	Where a blade is during an attack. Hit detection (server), animation and trails (client) all ask this module, so what
	a player sees is what hits. No services, no state: it also runs in the tests.

	Aim space: the chest is the origin, -Z is where the fighter aims, +X right, +Y up.
	`angle` is the direction the blade travels on screen, any value: 0 = to the right, pi/2 = up, pi = left, -pi/2 = down.
	`s` runs from 0 to 1 over the active phase.
]]
local GameConfig = require(script.Parent.Parent.GameConfig)
local Types = require(script.Parent.Parent.Types)
type AttackDef = Types.AttackDef

local Swing = {}

Swing.CHEST_HEIGHT = 0.6 -- above the root part's centre
Swing.PITCH_SHARE = 0.65 -- how much of the camera's tilt the swing follows
Swing.PITCH_MOST = math.pi / 2 / Swing.PITCH_SHARE -- the tilt that makes it go straight up or down
Swing.BODY_RADIUS = 1.35 -- a fighter's body for hits: an upright capsule
Swing.BODY_HALF = 1.6

local STEP = 0.8 -- longest distance the tip may move between two checks, in studs
local GLANCE = 0.45 -- a thrust drives forwards; this much of its sideways travel still shows in where it pushes

function Swing.yawOf(look: Vector3): number
	return math.atan2(-look.X, -look.Z)
end

-- The aim space of a fighter standing at `position` (its root part's centre)
function Swing.frame(position: Vector3, yaw: number, pitch: number): CFrame
	return CFrame.new(position + Vector3.new(0, Swing.CHEST_HEIGHT, 0)) * CFrame.fromOrientation(pitch * Swing.PITCH_SHARE, yaw, 0)
end

-- Speeds up, then slows down a little: 0 -> 0, 1 -> 1
function Swing.ease(s: number): number
	s = math.clamp(s, 0, 1)
	return s * s * (3 - 2 * s)
end

-- Direction of the blade when it is turned `phi` radians away from straight ahead, along a swing with this angle
function Swing.along(angle: number, phi: number): Vector3
	local side = math.sin(phi)
	return Vector3.new(math.cos(angle) * side, math.sin(angle) * side, -math.cos(phi))
end

-- Blade in aim space at s: its direction from the chest, and how far out it starts and ends
function Swing.blade(def: AttackDef, angle: number, s: number): (Vector3, number, number)
	local e = Swing.ease(s)
	if def.motion == "Spin" then
		-- turns round the body, the way the swing points, tilted by its slope
		local way = if math.cos(angle) >= 0 then 1 else -1
		local turn = way * math.rad(def.arc) * s
		local tilt = 0.18 * math.sin(angle) * math.cos(turn)
		return Vector3.new(math.sin(turn), tilt, -math.cos(turn)).Unit, def.inner, def.range
	elseif def.motion == "Thrust" then
		-- starts drawn back on the far side and drives through the middle
		local out = Swing.ease(math.min(s / 0.6, 1))
		local dir = Swing.along(angle, math.rad(def.arc) * 0.5 * (e - 0.5))
		return dir, def.inner, def.inner + (def.range - def.inner) * math.max(out, 0.25)
	end
	local half = math.rad(def.arc) / 2
	return Swing.along(angle, half * (2 * e - 1)), def.inner, def.range
end

-- Closest approach of the segments p1-q1 and p2-q2: distance, and the point on the first
function Swing.segments(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3): (number, Vector3)
	local d1, d2, r = q1 - p1, q2 - p2, p1 - p2
	local a, e, f = d1:Dot(d1), d2:Dot(d2), d2:Dot(r)
	local s, t = 0, 0
	if a > 1e-6 then
		local c = d1:Dot(r)
		if e > 1e-6 then
			local b = d1:Dot(d2)
			local denom = a * e - b * b
			s = if denom > 1e-6 then math.clamp((b * f - c * e) / denom, 0, 1) else 0
			t = (b * s + f) / e
			if t < 0 then
				t, s = 0, math.clamp(-c / a, 0, 1)
			elseif t > 1 then
				t, s = 1, math.clamp((b - c) / a, 0, 1)
			end
		else
			s = math.clamp(-c / a, 0, 1)
		end
	elseif e > 1e-6 then
		t = math.clamp(f / e, 0, 1)
	end
	local on1 = p1 + d1 * s
	return (on1 - (p2 + d2 * t)).Magnitude, on1
end

-- Which way the blade is moving at s, in aim space, length 1
function Swing.travel(def: AttackDef, angle: number, s: number): Vector3
	local ahead = Swing.blade(def, angle, math.min(s + 0.02, 1))
	local behind = Swing.blade(def, angle, math.max(s - 0.02, 0))
	local moving = ahead - behind
	local way = if moving.Magnitude > 1e-4 then moving.Unit else Vector3.zero
	if def.motion == "Thrust" then
		return ((Swing.blade(def, angle, s)) + way * GLANCE).Unit
	end
	return if way ~= Vector3.zero then way else Swing.along(angle, math.pi / 2)
end

-- What a swing has already hit: fighter id -> when it last did (seconds into the active phase) and how many times
export type HitLog = { [number]: { at: number, count: number } }

-- How many times one swing may hit the same target
function Swing.maxHits(def: AttackDef): number
	return if def.rehit then math.max(1, math.floor(def.active / def.rehit + 0.01)) else 1
end

--[[
	Whether a touch counts as a hit: once per swing, or again after `rehit`. Notes it down when it does.
	`last` is true for the last hit the target can get from this swing: spins hold people close until then and throw them with it.
	Time is measured along the swing, not by the clock, so it does not depend on the frame rate.
]]
function Swing.counts(def: AttackDef, log: HitLog, id: number, s: number): (boolean, boolean)
	local time = s * def.active
	local entry = log[id]
	local rehit = def.rehit
	if not entry then
		log[id] = { at = time, count = 1 }
		return true, rehit == nil or Swing.maxHits(def) == 1 or def.active - time < rehit
	end
	if not rehit or entry.count >= Swing.maxHits(def) or time - entry.at < rehit then
		return false, false
	end
	entry.at = time
	entry.count += 1
	return true, entry.count >= Swing.maxHits(def) or def.active - time < rehit
end

-- Into how many equal parts of s a swing is cut for checking. Depends on the attack alone, see Swing.sweep.
function Swing.steps(def: AttackDef): number
	local travel
	if def.motion == "Spin" then
		travel = math.rad(def.arc) * def.range
	else
		-- an eased swing is half as fast again in the middle as on average; a thrust pushes its tip out within 0.6 of s
		travel = math.rad(def.arc) * def.range * 1.5
		if def.motion == "Thrust" then
			travel += (def.range - def.inner) * 2.5
		end
	end
	local dash = (def :: any).dash -- specials only
	local speed = if dash then dash.speed elseif def.fast then GameConfig.Grapple.MaxSpeed else GameConfig.Movement.Sprint + def.lunge
	return math.ceil((travel + speed * def.active) / STEP)
end

export type Contact = { index: number, point: Vector3, direction: Vector3, s: number, last: boolean }

--[[
	Everybody the blade hits between two moments of a swing, in the order it reaches them.
	from, to: the attacker's aim space at s0 and s1. bodies, moved: root positions of the possible targets at s0 and s1.
	ids, log: who they are and what this swing has hit so far. sees: is nothing solid in between? Asked only after a touch.
	`direction` is the way the blade was moving; `last` as in Swing.counts.

	The blade is checked at fixed points of the swing, the same ones however long a frame is. That is why it hits the same
	people at 30 and at 144 frames a second. A frame checks the points it has passed: after s0, up to and including s1.
]]
function Swing.sweep(
	def: AttackDef,
	angle: number,
	from: CFrame,
	to: CFrame,
	s0: number,
	s1: number,
	bodies: { Vector3 },
	moved: { Vector3 }?,
	ids: { number }?,
	log: HitLog?,
	sees: ((index: number) -> boolean)?
): { Contact }
	local contacts: { Contact } = {}
	local seen: HitLog = log or {}
	local ends = moved or bodies
	local steps = Swing.steps(def)
	local reach = def.radius + Swing.BODY_RADIUS
	local up = Vector3.new(0, Swing.BODY_HALF, 0)
	local first = if s0 <= 0 then 0 else math.floor(s0 * steps + 1e-6) + 1
	for i = first, math.floor(s1 * steps + 1e-6) do
		local s = i / steps
		local k = if s1 > s0 then math.clamp((s - s0) / (s1 - s0), 0, 1) else 1
		local frame = from:Lerp(to, k)
		local dir, inner, outer = Swing.blade(def, angle, s)
		local world = frame:VectorToWorldSpace(dir)
		local base, tip = frame.Position + world * inner, frame.Position + world * outer
		for index, start in bodies do
			local body = start:Lerp(ends[index], k)
			local distance, point = Swing.segments(base, tip, body - up, body + up)
			if distance <= reach and (not sees or sees(index)) then
				local counts, last = Swing.counts(def, seen, if ids then ids[index] else index, s)
				if counts then
					table.insert(contacts, {
						index = index,
						point = point,
						direction = frame:VectorToWorldSpace(Swing.travel(def, angle, s)),
						s = s,
						last = last,
					})
				end
			end
		end
	end
	return contacts
end

return Swing
