--!strict
-- Pure: damage, guard, stun and knockback arithmetic. No services, no state kept here, so the tests can run it alone.
local GameConfig = require(script.Parent.Parent.GameConfig)
local Types = require(script.Parent.Parent.Types)

local FIGHTER, GUARD, NET, RUSH, GRAPPLE = GameConfig.Fighter, GameConfig.Guard, GameConfig.Net, GameConfig.Rush, GameConfig.Grapple

local CombatRules = {}

-- How much the blade's direction bends a launch away from "straight out from the attacker". 1 would be an even mix.
CombatRules.BladePush = 0.95
CombatRules.RisingLift = 0.55 -- an upward swing lifts this much more
CombatRules.RisingPush = 0.2 -- and pushes this much less
CombatRules.FallingLift = 0.45 -- a downward one lifts this much less
-- Lift grows more slowly than push as health drops: growing both alike would make the distance explode
CombatRules.LiftShare = 0.5
CombatRules.SpinHold = 0.25 -- push of a spin's hits before its last one, so that the last one still connects
CombatRules.ShrugOff = 0.2 -- armour: a flinch shorter than this does not interrupt
CombatRules.MinRaise = 10 -- guard needed to start blocking
CombatRules.Interpolation = 0.08 -- how far behind other characters are drawn on a player's screen, on top of the ping
-- Share of the special's cooldown that is still left at the start of a life. Without it every respawn brought a fresh special
-- along, and most of the damage in a match came from people who had just come back.
CombatRules.SpecialAtSpawn = 0.5
CombatRules.LungeLead = 0.08 -- the step forward begins this long before the blade starts to cut
CombatRules.Feet = 3 -- from the middle of the root part down to the soles
CombatRules.ShockHeight = 4.5 -- jump higher than this over the ground and a shock ring passes underneath
CombatRules.ShockRim = 0.6 -- strength of a shock ring at its edge
-- A blow in passing is still a blow at full speed: all of it counts up to the first angle between flight and target, none from the second
local HEAD_ON, PAST = math.cos(math.rad(45)), math.cos(math.rad(100))
local PULL_MOST = 130 -- studs per second

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- Attacks -----------------------------------------------------------------------------------------
-- How strong a held heavy attack is: nil means it was only tapped, otherwise 0 to 1
function CombatRules.charge(held: number): number?
	if held < FIGHTER.ChargeStart then
		return nil
	end
	return math.clamp((held - FIGHTER.ChargeStart) / (FIGHTER.ChargeFull - FIGHTER.ChargeStart), 0, 1)
end

-- Which light attack of the combo comes next
function CombatRules.nextCombo(combo: number, openUntil: number, now: number): number
	return if combo >= 1 and combo < #FIGHTER.ComboDamage and now <= openUntil then combo + 1 else 1
end

function CombatRules.comboDamage(combo: number): number
	return FIGHTER.ComboDamage[math.clamp(combo, 1, #FIGHTER.ComboDamage)]
end

-- Specials that hit the ground always come down, whatever direction was asked for. The client predicts with the same rule.
function CombatRules.specialAngle(special: Types.SpecialDef, angle: number): number
	return if special.shock then -math.pi / 2 else angle
end

-- Wind-up the attacker has already watched while the request travelled. Some of it always stays, so that others can react.
function CombatRules.credit(asked: number?, windup: number): number
	local credit = asked or 0
	if credit ~= credit then
		return 0
	end
	return math.clamp(credit, 0, math.min(NET.MaxWindupCredit, windup * 0.7))
end

--[[
	How far back in time an attacker's targets are looked up. ping is the round trip. At the moment the server works out a part
	of the swing, the attacker saw that part (one way trip - credit) ago, and what was on the screen then had left the server
	one more trip and the drawing delay earlier. A swing that had to wait for the last one to end has a negative credit.
]]
function CombatRules.rewind(ping: number, credit: number): number
	if ping ~= ping then
		return 0
	end
	return math.clamp(ping - credit + CombatRules.Interpolation, 0, NET.MaxRewind)
end

-- Launches ----------------------------------------------------------------------------------------
--[[
	outward: from the attacker to the victim. blade: the way the blade was moving, length 1. Both in the world.
	A sideways swing carries the victim along with it, an upward one tosses, a downward one keeps them low.
]]
function CombatRules.launch(outward: Vector3, blade: Vector3, knockback: number, lift: number): Vector3
	local out = flat(outward)
	local side = flat(blade)
	if out.Magnitude < 1e-3 then
		out = side
	end
	out = if out.Magnitude > 1e-3 then out.Unit else Vector3.new(0, 0, -1)
	local push = out + side * CombatRules.BladePush
	-- a blade on its way back must not pull anybody towards the attacker
	if push:Dot(out) < 0.25 then
		push += out * (0.25 - push:Dot(out))
	end
	push = push.Unit
	local rise = math.clamp(blade.Y, -1, 1)
	local away = knockback * (1 - CombatRules.RisingPush * math.max(rise, 0))
	local up = lift * (1 + rise * (if rise > 0 then CombatRules.RisingLift else CombatRules.FallingLift))
	return Vector3.new(push.X * away, up, push.Z * away)
end

-- Running into the hit: 1 to 1 + MomentumBonus
function CombatRules.momentum(velocity: Vector3, outward: Vector3): number
	local out = flat(outward)
	if out.Magnitude < 1e-3 or velocity ~= velocity then
		return 1
	end
	local towards = flat(velocity):Dot(out.Unit) / GameConfig.Movement.Sprint
	return 1 + FIGHTER.MomentumBonus * math.clamp(towards, 0, 1)
end

-- Speed of a rope -----------------------------------------------------------------------------------
-- How much of the attacker's speed goes into a blow at somebody in that direction, in studs per second
function CombatRules.closing(velocity: Vector3, outward: Vector3): number
	local speed = velocity.Magnitude
	if speed ~= speed or speed < 1 then
		return 0
	elseif outward.Magnitude < 1e-3 then
		return speed
	end
	local toward = velocity:Dot(outward.Unit) / speed
	return speed * math.clamp((toward - PAST) / (HEAD_ON - PAST), 0, 1)
end

-- 0 to 1: how much of the bonus for speed a blow gets
function CombatRules.rush(speed: number): number
	return if speed == speed then math.clamp((speed - RUSH.From) / (RUSH.Full - RUSH.From), 0, 1) else 0
end

-- The speed that brings a body from one place to another in this time, under gravity
function CombatRules.pull(from: Vector3, to: Vector3, seconds: number, gravity: number): Vector3
	local velocity = (to - from) / seconds + Vector3.new(0, gravity * seconds / 2, 0)
	return if velocity.Magnitude > PULL_MOST then velocity.Unit * PULL_MOST else velocity
end

-- Seconds a pull over this distance takes
function CombatRules.pullTime(distance: number): number
	return math.clamp(distance / GRAPPLE.PullPace, GRAPPLE.PullQuickest, GRAPPLE.PullSlowest)
end

--[[
	Where a dive ends: the point on the ground, the share of its greatest height (the `charge` of the attack, from which
	WeaponConfig works out the rest) and the velocity on the way. Nil if there is no ground, or too little height.
	The player's device and the server both ask this, each with its own ray.
]]
function CombatRules.dive(
	position: Vector3,
	yaw: number,
	fall: Types.Fall,
	cast: (from: Vector3, way: Vector3) -> RaycastResult?
): (Vector3?, number, Vector3)
	local down = Vector3.new(0, -fall.speed, 0)
	local ahead = Vector3.new(-math.sin(yaw), 0, -math.cos(yaw)) * fall.drift
	-- forwards if there is ground, else straight down
	for _, velocity in { down + ahead, down } do
		local hit = cast(position, velocity * ((fall.height + CombatRules.Feet) / fall.speed))
		if hit and hit.Normal.Y > 0.7 then
			local height = position.Y - CombatRules.Feet - hit.Position.Y
			if height >= fall.least then
				return hit.Position, math.min(height / fall.height, 1), velocity
			end
		end
	end
	return nil, 0, Vector3.zero
end

function CombatRules.missingHealth(health: number): number
	return 1 + FIGHTER.KnockbackByMissingHealth * math.clamp(1 - health / FIGHTER.Health, 0, 1)
end

-- A launch made stronger or weaker
function CombatRules.scaled(velocity: Vector3, scale: number): Vector3
	local up = if scale > 1 then 1 + (scale - 1) * CombatRules.LiftShare else scale
	return Vector3.new(velocity.X * scale, velocity.Y * up, velocity.Z * scale)
end

--[[
	Where a launch over flat ground ends: distance and seconds in the air. resist: how hard the victim steers against it, in
	studs per second squared. For balance tables and bots.
]]
function CombatRules.flight(velocity: Vector3, gravity: number, resist: number?): (number, number)
	local time = math.max(0, 2 * velocity.Y / gravity)
	local speed = flat(velocity).Magnitude
	local braking = math.min(resist or 0, if time > 0 then speed / time else 0)
	return speed * time - braking * time * time / 2, time
end

-- Shock ring --------------------------------------------------------------------------------------
-- Strength of a shock ring for somebody `offset` away from its centre: nil if it misses. feet: height of the soles over the ring.
function CombatRules.shock(radius: number, offset: Vector3, feet: number, body: number): number?
	local distance = math.max(0, flat(offset).Magnitude - body)
	if distance > radius or feet > CombatRules.ShockHeight or feet < -CombatRules.ShockHeight then
		return nil
	end
	return 1 - (1 - CombatRules.ShockRim) * distance / radius
end

-- Guard -------------------------------------------------------------------------------------------
-- Does a defender who aims at `yaw` cover a blow from this side?
function CombatRules.covers(yaw: number, toAttacker: Vector3): boolean
	local away = flat(toAttacker)
	if away.Magnitude < 1e-3 then
		return true
	end
	local facing = Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))
	return facing:Dot(away.Unit) >= math.cos(math.rad(GUARD.Arc / 2))
end

-- Until when a block pressed now also parries. lastPress: when block was pressed before that; hammering the button only blocks.
function CombatRules.parryUntil(pressedAt: number, lastPress: number?): number
	if lastPress and pressedAt - lastPress < GUARD.ParryRetry then
		return -math.huge
	end
	return pressedAt + GUARD.ParryWindow
end

-- Guard left after a blow, and whether it broke
function CombatRules.guardHit(guard: number, damage: number): (number, boolean)
	local left = guard - damage
	return math.max(left, 0), left <= 0
end

-- Guard after `dt` seconds. rested: how long ago it was last used.
function CombatRules.guardTick(guard: number, dt: number, holding: boolean, rested: number): number
	if holding then
		return math.max(0, guard - GUARD.Drain * dt)
	elseif rested >= GUARD.RegenDelay then
		return math.min(GUARD.Max, guard + GUARD.Regen * dt)
	end
	return guard
end

-- Damage and stun ---------------------------------------------------------------------------------
-- Whole numbers, so that health never shows 0 for somebody who still stands
function CombatRules.damage(amount: number, blocked: boolean): number
	if amount ~= amount or amount <= 0 then
		return 0
	end
	return math.max(1, math.round(amount * (if blocked then GUARD.Damage else 1)))
end

-- Stun suffered without a break in between. `ends` is when the current stun is over.
export type Chain = { count: number, total: number, last: number, ends: number }

function CombatRules.newChain(): Chain
	return { count = 0, total = 0, last = -math.huge, ends = -math.huge }
end

--[[
	How long this hit stuns. Every hit in a row stuns less, and a chain never holds anybody for more than MaxStunChain seconds
	in all. Only time that is really added counts, so two hits at once are not paid for twice. forced: a parry or a broken guard,
	which always stuns in full but still counts towards the chain.
]]
function CombatRules.stun(chain: Chain, seconds: number, now: number, forced: boolean?): number
	if now - math.max(chain.last, math.min(chain.ends, now)) > FIGHTER.StunReset then
		chain.count, chain.total = 0, 0
	end
	local time = seconds
	if not forced then
		time *= FIGHTER.StunDecay ^ chain.count
		local already = math.max(chain.ends - now, 0)
		time = math.min(time, already + math.max(FIGHTER.MaxStunChain - chain.total, 0))
	end
	if seconds > 0 then
		chain.count += 1
		chain.last = now
	end
	if time < 0.05 then
		return 0
	end
	chain.total += math.max(0, now + time - math.max(chain.ends, now))
	chain.ends = math.max(chain.ends, now + time)
	return time
end

-- Armour takes its share of a stun; what is left either interrupts or is shrugged off (0)
function CombatRules.armoured(seconds: number, armour: number): number
	if armour <= 0 then
		return seconds
	end
	local left = seconds * (1 - armour)
	return if left < CombatRules.ShrugOff then 0 else left
end

return CombatRules
