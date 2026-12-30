--!strict
--[[
	What a rope does to the body that hangs on it. Pure numbers: the own fighter swings by it, and the tests can too.
	There are two kinds. A hook high above the ground is something to swing on; one in the edge somebody has just fallen from is
	not, they would only swing about underneath, so that rope draws them straight up to it and over the ledge.
	A swinging rope only ever pulls. It takes away speed that leads out of its reach and leaves the rest alone, so a fall turns into a
	swing and the swing keeps its speed.
]]
local GameConfig = require(script.Parent.Parent.GameConfig)

local Rope = {}

local RULES = GameConfig.Grapple
local RETURN = 10 -- how eagerly a stretched rope draws back: studs per second for every stud
local RETURN_SPEED = 45

-- The next length. Whoever swings fast keeps a long rope; whoever only dangles is drawn up to the hook.
function Rope.reel(length: number, speed: number, dt: number): number
	local swinging = math.clamp((speed - RULES.ReelSlowFrom) / (RULES.ReelSlowTo - RULES.ReelSlowFrom), 0, 1)
	local reel = RULES.Reel + (RULES.ReelSwinging - RULES.Reel) * swinging
	return math.max(length - reel * dt, math.min(length, RULES.MinLength))
end

-- The velocity a body at `position` goes on with. wanted: where the keys lean, flat, length 0 to 1.
function Rope.pull(position: Vector3, velocity: Vector3, anchor: Vector3, length: number, wanted: Vector3, dt: number): Vector3
	local away = position - anchor
	local distance = away.Magnitude
	if distance < 0.1 then
		return velocity
	end
	local out = away / distance
	-- keys push along the swing, not along the rope
	local push = wanted - out * wanted:Dot(out)
	if push.Magnitude > 0.05 and velocity:Dot(push.Unit) < RULES.PushSpeed then
		velocity += push * (RULES.Push * dt)
	end
	local slack = length - distance
	local most = if slack > 0 then slack / dt else math.max(slack * RETURN, -RETURN_SPEED)
	local outward = velocity:Dot(out)
	if outward > most then
		-- not all at once: a fighter who was hit hard stretches the rope first
		velocity -= out * math.min(outward - most, RULES.Strength * dt)
	end
	local speed = velocity.Magnitude
	return if speed > RULES.MaxSpeed then velocity * (RULES.MaxSpeed / speed) else velocity
end

-- Drawn straight to the hook. Second result: there, time to let go.
function Rope.climb(position: Vector3, velocity: Vector3, anchor: Vector3, gravity: number, dt: number): (Vector3, boolean)
	local way = anchor - position
	local distance = way.Magnitude
	if distance <= RULES.MinLength + 1.5 then
		return velocity, true
	end
	local change = way * (RULES.ClimbSpeed / distance) - velocity
	local most = RULES.Strength * dt
	if change.Magnitude > most then
		change = change.Unit * most
	end
	return velocity + change + Vector3.new(0, gravity * dt, 0), false
end

-- The jump over the ledge at the end of a climb
function Rope.over(position: Vector3, anchor: Vector3): Vector3
	local way = Vector3.new(anchor.X - position.X, 0, anchor.Z - position.Z)
	local flat = if way.Magnitude > 0.1 then way.Unit * RULES.ClimbOver else Vector3.zero
	return flat + Vector3.new(0, RULES.LeastHop, 0)
end

-- The velocity after letting go. held: seconds on the rope. The jump that goes with it has to be earned by hanging on for a
-- moment, or a quick tap would be a second jump.
function Rope.leave(velocity: Vector3, held: number): Vector3
	local share = math.clamp(held / RULES.HopAfter, 0, 1)
	local up = math.max(velocity.Y + RULES.Hop * share, velocity.Y + (RULES.LeastHop - velocity.Y) * share)
	return Vector3.new(velocity.X, up, velocity.Z)
end

-- Is this point really on (or in) that part? at: in the part's own space.
function Rope.touches(size: Vector3, at: Vector3, slack: number): boolean
	return at == at
		and math.abs(at.X) <= size.X / 2 + slack
		and math.abs(at.Y) <= size.Y / 2 + slack
		and math.abs(at.Z) <= size.Z / 2 + slack
end

return Rope
