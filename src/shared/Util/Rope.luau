--!strict
--[[
	What a rope does to the body that hangs on it. Pure numbers: the own fighter swings by it, and the tests can too.

	Speed is the point of it. The rope pulls towards the hook and speeds the body up, and hardly anything here slows it down: even
	where the rope runs out, most of the speed is turned round the hook instead of being lost. Where the player looks decides how: looking at the hook they are drawn straight in, looking past it the pull
	eases off and they swing round it that way. The rope gets shorter with them, but never so short that they cannot shoot past the
	hook and out on the other side.

	A hook that is not above the ground is nothing to swing on (somebody who has fallen would only swing about underneath), so
	that rope draws them in a straight line instead.

	`target` is not always the hook. If it is in the side of something with a top to stand on, it lies a little above that edge, so
	the speed carries them over it and not into the wall.
]]
local GameConfig = require(script.Parent.Parent.GameConfig)

local Rope = {}

local RULES = GameConfig.Grapple
local RETURN = 10 -- how eagerly a stretched rope draws back: studs per second for every stud
local RETURN_SPEED = 45
local EDGE_GRIP = 7 -- share a second of the sideways speed that somebody loses who is drawn to an edge
local STIFFER = 5 -- studs of stretch that add the rope's whole strength once more
local JERK = 12 -- a body that runs into the end of the rope faster than this is turned instead of stopped
local TURNED = 0.85 -- share of the speed it keeps then
local WALL_SPEED = 0.35 -- share of the speed left for somebody drawn to a wall without a top

-- The next length for a body this far from the target
function Rope.length(length: number, distance: number): number
	return math.max(math.min(length, distance), RULES.SwingLength)
end

local function capped(velocity: Vector3): Vector3
	local speed = velocity.Magnitude
	return if speed > RULES.MaxSpeed then velocity * (RULES.MaxSpeed / speed) else velocity
end

-- How much of the pull there is for somebody who looks that way: all of it straight at the hook, least looking away
function Rope.share(look: Vector3, toward: Vector3): number
	local k = math.clamp((look:Dot(toward) - RULES.LookAside) / (RULES.LookAt - RULES.LookAside), 0, 1)
	return RULES.PullAside + (1 - RULES.PullAside) * k * k * (3 - 2 * k)
end

--[[
	The velocity a body at `position` goes on with. look: where the camera points. wanted: where the keys lean, flat, length 0 to 1.
	edge: the target is one to be drawn over, not to swing round. Gravity acts on the body as always; this gives back the share the
	rope carries.
]]
function Rope.pull(
	position: Vector3,
	velocity: Vector3,
	target: Vector3,
	length: number,
	look: Vector3,
	wanted: Vector3,
	edge: boolean,
	gravity: number,
	dt: number
): Vector3
	local way = target - position
	local distance = way.Magnitude
	if distance < 0.1 then
		return velocity
	end
	local toward = way / distance

	-- towards the hook, less and less eagerly close to it: there the speed has to carry them past
	local fast = RULES.PullSpeed * (if edge then 1 else math.clamp((distance - RULES.Rest) / RULES.EaseIn, 0, 1))
	local inward = velocity:Dot(toward)
	local share = Rope.share(look, toward)
	if inward < fast then
		velocity += toward * math.min(RULES.Pull * share * dt, fast - inward)
	end
	local weight = RULES.Weight
	if edge then
		-- onto the line to the edge, or they would come in too low and hit the wall. Not for somebody who looks away to swing.
		local aimed = (share - RULES.PullAside) / (1 - RULES.PullAside)
		velocity -= (velocity - toward * velocity:Dot(toward)) * math.min(EDGE_GRIP * aimed * dt, 1)
		weight *= 1 - aimed
	end
	-- round it, where the player looks and leans
	local push = (look - toward * look:Dot(toward)) * RULES.Steer + (wanted - toward * wanted:Dot(toward)) * RULES.Push
	if push.Magnitude > 1 and velocity:Dot(push.Unit) < RULES.PushSpeed then
		velocity += push * dt
	end
	velocity += Vector3.new(0, gravity * (1 - weight) * dt, 0)

	-- the end of the rope takes away what leads out of its reach, not all at once
	local slack = length - distance
	local most = if slack > 0 then slack / dt else math.max(slack * RETURN, -RETURN_SPEED)
	local outward = -velocity:Dot(toward)
	if outward > most then
		local strength = RULES.Strength * (1 + math.max(-slack, 0) / STIFFER) -- the further it is stretched, the harder it holds
		local held = velocity + toward * math.min(outward - most, strength * dt)
		local before, after = velocity.Magnitude, held.Magnitude
		if outward > JERK and after > 1 and after < before then
			held *= (after + (before - after) * TURNED) / after
		end
		velocity = held
	end
	return capped(velocity)
end

-- In a straight line to the target. Gravity is given back altogether.
function Rope.zip(position: Vector3, velocity: Vector3, target: Vector3, gravity: number, dt: number): Vector3
	local way = target - position
	local distance = way.Magnitude
	if distance < 0.1 then
		return velocity
	end
	local change = way * (RULES.ZipSpeed / distance) - velocity
	local most = RULES.ZipPower * dt
	if change.Magnitude > most then
		change = change.Unit * most
	end
	return capped(velocity + change) + Vector3.new(0, gravity * dt, 0)
end

-- Is somebody drawn to an edge or a wall there? They are let go before they hit it.
function Rope.there(position: Vector3, target: Vector3): boolean
	return (target - position).Magnitude <= RULES.Arrive
end

-- The speed they go on with. inward: flat, over the edge. edge: there is something to land on.
function Rope.arrive(velocity: Vector3, inward: Vector3, edge: boolean): Vector3
	local flat = Vector3.new(velocity.X, 0, velocity.Z)
	if not edge then
		return flat * WALL_SPEED + Vector3.new(0, math.max(velocity.Y, RULES.OverMost), 0)
	end
	local over = flat:Dot(inward)
	if over < RULES.OverFlat then
		flat += inward * (RULES.OverFlat - over)
	end
	if flat.Magnitude > RULES.OverFlatMost then
		flat = flat.Unit * RULES.OverFlatMost
	end
	return flat + Vector3.new(0, math.clamp(velocity.Y, RULES.OverLeast, RULES.OverMost), 0)
end

-- The speed after letting go: all of it, and a jump on top. held: seconds on the rope; that jump has to be earned by hanging on
-- for a moment, or a quick tap would be a second jump. jumped: off the rope with the jump key, which gives more.
function Rope.leave(velocity: Vector3, held: number, jumped: boolean): Vector3
	local share = math.clamp(held / RULES.HopAfter, 0, 1)
	local flat = Vector3.new(velocity.X, 0, velocity.Z)
	if jumped then
		flat *= 1 + RULES.JumpFlat * share
	end
	local up = velocity.Y + (if jumped then RULES.JumpHop else RULES.Hop) * share
	return capped(flat + Vector3.new(0, math.min(up, math.max(velocity.Y, RULES.LeaveUp)), 0))
end

-- Is this point really on (or in) that part? at: in the part's own space.
function Rope.touches(size: Vector3, at: Vector3, slack: number): boolean
	return at == at
		and math.abs(at.X) <= size.X / 2 + slack
		and math.abs(at.Y) <= size.Y / 2 + slack
		and math.abs(at.Z) <= size.Z / 2 + slack
end

return Rope
