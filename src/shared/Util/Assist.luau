--!strict
--[[
	Whom a blow from the rope is aimed at, and which way it has to go. On a rope the camera steers, so it cannot aim as well.
	Pure numbers. Only the player's own device asks this: what comes out is sent as the aim of the blow, and the server judges
	that like any other. Bots aim for themselves.
]]
local GameConfig = require(script.Parent.Parent.GameConfig)
local Swing = require(script.Parent.Swing)
local Types = require(script.Parent.Parent.Types)

local RULES = GameConfig.Assist

local Assist = {}

-- bend: how the velocity changes, in studs per second squared
export type Flight = { position: Vector3, velocity: Vector3, bend: Vector3, look: Vector3 }
export type Foe = { position: Vector3, velocity: Vector3 }

-- Moments of the cut at which somebody may be met, the best one first. The middle of an arc is where it is aimed.
local ARC = { 0.5, 0.45, 0.55, 0.4, 0.6 }
local THRUST = { 0.4, 0.5, 0.6 } -- later ones are too far ahead to tell on a curve
local CHEST = Vector3.new(0, Swing.CHEST_HEIGHT, 0)

local function angle(a: Vector3, b: Vector3): number
	return if a.Magnitude < 1e-3 or b.Magnitude < 1e-3 then 180 else math.deg(math.acos(math.clamp(a.Unit:Dot(b.Unit), -1, 1)))
end

-- The way from the chest to where they will be, and whether the blow should reach them. Nil if it is not even close.
local function meet(def: Types.AttackDef, own: Flight, foe: Foe): (Vector3?, boolean)
	local special = def :: Types.SpecialDef
	local way = foe.position - own.position
	local fall, drag, burst = special.fall, special.drag, special.burst
	if fall then
		-- it drifts towards them on the way down, and the ring does the rest
		local drop = -way.Y
		if drop < fall.least or drop > fall.height then
			return nil, false
		end
		local seconds = drop / fall.speed
		local aside = way + foe.velocity * seconds
		local ring = if special.shock then special.shock.radius * fall.weakest else def.range
		return if Vector3.new(aside.X, 0, aside.Z).Magnitude <= fall.drift * seconds + ring then aside else nil, true
	elseif drag then
		return if way.Magnitude <= drag.range then way else nil, true
	elseif burst then
		local speed = math.max(burst.speed, own.velocity.Magnitude)
		way += foe.velocity * (way.Magnitude / speed)
		return if way.Magnitude <= speed * (def.windup + def.active) + def.range then way else nil, true
	end
	local closest: Vector3?, least = nil, RULES.Near
	for _, share in if def.motion == "Thrust" then THRUST else ARC do
		local t = def.windup + def.active * share
		local there = foe.position + foe.velocity * t - (own.position + own.velocity * t + own.bend * (t * t / 2)) - CHEST
		local _, _, tip = Swing.blade(def, 0, share) -- a thrust is not all the way out yet at first
		local beyond = there.Magnitude - tip * RULES.Reach - def.radius
		if beyond <= 0 then
			return there, true
		elseif beyond < least then
			closest, least = there, beyond
		end
	end
	return closest, false
end

--[[
	The one the blow is for: whoever is closest to where the player looks or flies, among those it can reach. Returns their index,
	the way to go and whether it should land; those it should reach come first. kept: who it was a moment ago; they stay it unless
	somebody else is clearly closer, so the mark does not jump about. sees: is nothing solid in between? Asked only about somebody who would be chosen.
]]
function Assist.pick(
	def: Types.AttackDef,
	own: Flight,
	foes: { Foe },
	kept: number?,
	sees: ((index: number) -> boolean)?
): (number?, Vector3?, boolean)
	local special = def :: Types.SpecialDef
	local widest = if special.burst then RULES.BurstAngle elseif special.drag then RULES.DragAngle else RULES.Angle
	local best: number?, chosen: Vector3?, lands, least = nil, nil, false, math.huge
	for index, foe in foes do
		local off = angle(own.look, foe.position - own.position)
		if not special.burst and not special.drag then
			off = math.min(off, angle(own.velocity, foe.position - own.position) + RULES.FlightExtra)
		end
		local score = off - (if index == kept then RULES.Keep else 0)
		if off <= widest and (score < least or not lands) then
			local way, reached = meet(def, own, foe)
			if way and ((reached and not lands) or (reached == lands and score < least)) and (not sees or sees(index)) then
				best, chosen, lands, least = index, way, reached, score
			end
		end
	end
	if chosen and special.burst then
		-- this one takes the body along: never far from where the player wanted to go
		local off = angle(own.look, chosen)
		if off > RULES.BurstTurn then
			chosen = own.look.Unit:Lerp(chosen.Unit, RULES.BurstTurn / off).Unit
		end
	end
	return best, chosen, lands
end

--[[
	The aim to ask for so that the blow really goes that way. A blade follows only a share of the camera's tilt, so up and down
	need more than the angle itself; being dragged goes by the plain direction.
]]
function Assist.aim(def: Types.AttackDef, way: Vector3, yaw: number, pitch: number): (number, number)
	local special = def :: Types.SpecialDef
	local flat = math.sqrt(way.X ^ 2 + way.Z ^ 2)
	if flat > 0.5 then
		yaw = Swing.yawOf(way)
	end
	if special.fall then
		return yaw, pitch
	end
	local tilt = math.atan2(way.Y, flat)
	return yaw, if special.drag then tilt else math.clamp(tilt / Swing.PITCH_SHARE, -Swing.PITCH_MOST, Swing.PITCH_MOST)
end

return Assist
