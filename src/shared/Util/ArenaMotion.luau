--!strict
--[[
	Pure: the arithmetic of the arena. Where a moving platform is at a server time, how hard a launch pad has to throw, which
	event comes next, who is out of bounds. No services, no state kept here, so the tests can run it alone.

	Server and clients ask the same functions with the same clock, which is why a platform is in the same place for everybody.
]]
local ArenaMotion = {}

local TAU = math.pi * 2

export type Mover = { from: Vector3, to: Vector3, period: number, phase: number }
export type Bounds = { radius: number, floor: number }

-- [x, y, z] from ArenaLayout.luau
function ArenaMotion.vector(list: { number }): Vector3
	return Vector3.new(list[1], list[2], list[3])
end

-- phase is a share of the period, 0 to 1
function ArenaMotion.mover(entry: { from: { number }, to: { number }, period: number, phase: number }): Mover
	return { from = ArenaMotion.vector(entry.from), to = ArenaMotion.vector(entry.to), period = entry.period, phase = entry.phase }
end

-- There and back once per period, slowing down at both ends. Returns where it is and how fast it is going.
function ArenaMotion.sample(mover: Mover, time: number): (Vector3, Vector3)
	-- server times are huge numbers; taking the period off first keeps the sine precise
	local angle = TAU * ((time % mover.period) / mover.period + mover.phase)
	local path = mover.to - mover.from
	local done = (1 - math.cos(angle)) / 2
	local rate = math.sin(angle) / 2 * TAU / mover.period
	return mover.from + path * done, path * rate
end

-- How far gravity pulls something down in `time` seconds. Gravity may change to `nextGravity` after `changeIn` seconds.
function ArenaMotion.drop(gravity: number, time: number, changeIn: number?, nextGravity: number?): number
	if changeIn and nextGravity and changeIn < time then
		local before = math.max(changeIn, 0)
		local after = time - before
		return gravity * before * (time - before / 2) + nextGravity * after * after / 2
	end
	return gravity * time * time / 2
end

-- The velocity that carries something from one point to another in exactly `time` seconds
function ArenaMotion.launch(from: Vector3, to: Vector3, gravity: number, time: number, changeIn: number?, nextGravity: number?): Vector3
	local path = to - from
	local drop = ArenaMotion.drop(gravity, time, changeIn, nextGravity)
	return Vector3.new(path.X / time, (path.Y + drop) / time, path.Z / time)
end

-- Where it is after `time` seconds of flight
function ArenaMotion.flight(
	from: Vector3,
	velocity: Vector3,
	gravity: number,
	time: number,
	changeIn: number?,
	nextGravity: number?
): Vector3
	return from + velocity * time - Vector3.new(0, ArenaMotion.drop(gravity, time, changeIn, nextGravity), 0)
end

--[[
	Weaker gravity needs a longer flight. Stretching the time like this gives exactly the same curve through the air, so a
	jump that clears the edge of the platform on a normal day also clears it in low gravity.
]]
function ArenaMotion.flightTime(base: number, normalGravity: number, gravity: number): number
	return base * math.sqrt(normalGravity / math.max(gravity, 1))
end

function ArenaMotion.outside(bounds: Bounds, position: Vector3): boolean
	return position.Y < bounds.floor or position.X * position.X + position.Z * position.Z > bounds.radius * bounds.radius
end

-- Distance from a point to a box, 0 inside it
function ArenaMotion.boxDistance(frame: CFrame, size: Vector3, point: Vector3): number
	local at = frame:PointToObjectSpace(point)
	local x = math.max(math.abs(at.X) - size.X / 2, 0)
	local y = math.max(math.abs(at.Y) - size.Y / 2, 0)
	local z = math.max(math.abs(at.Z) - size.Z / 2, 0)
	return math.sqrt(x * x + y * y + z * z)
end

--[[
	Weighted choice of the next event. roll: 0 to 1. Leaves out the last one, and anything that would not be over before the
	match is. Returns nil when nothing fits.
]]
function ArenaMotion.chooseEvent<T>(
	list: { T & { id: string, weight: number, warning: number, duration: number } },
	last: string?,
	timeLeft: number,
	quiet: number,
	roll: number
): T?
	if timeLeft < quiet then
		return nil
	end
	local fitting, total = {}, 0
	for _, event in list do
		if event.id ~= last and event.warning + event.duration <= timeLeft then
			table.insert(fitting, event)
			total += event.weight
		end
	end
	local at = roll * total
	for _, event in fitting do
		at -= event.weight
		if at < 0 then
			return event
		end
	end
	return fitting[#fitting]
end

return ArenaMotion
