--!strict
--[[
	Which way a swing goes, worked out from how the mouse has just moved. Pure logic without services, so it can be tested.

	A click uses the movement of the last moments if there was a clear one. If not, it waits a blink for the player to drag.
	If nothing comes, sides alternate, so plain clicking gives a natural left-right combo.
	Angles as everywhere: 0 = the blade travels right on screen, pi/2 = up. Mouse Y grows downwards, so it is turned round here.
]]
local SwingInput = {}

SwingInput.WINDOW = 0.13 -- seconds of movement that count
SwingInput.FADE = 0.05 -- newer movement counts more: weight falls to a third in this time
SwingInput.THRESHOLD = 7 -- pixels, weighted, before a movement counts as a direction
SwingInput.WAIT = 0.055 -- seconds a click waits for a drag
SwingInput.TILT = 0.3 -- plain clicks cut a little downwards: it looks better than a flat line

local SIZE = 48

export type Trail = { time: { number }, x: { number }, y: { number }, at: number }
export type Chooser = { last: number, pressed: number? }

function SwingInput.trail(): Trail
	return { time = table.create(SIZE, -1e9), x = table.create(SIZE, 0), y = table.create(SIZE, 0), at = 0 }
end

function SwingInput.push(trail: Trail, now: number, dx: number, dy: number)
	if dx == 0 and dy == 0 then
		return
	end
	local at = trail.at % SIZE + 1
	trail.at = at
	trail.time[at], trail.x[at], trail.y[at] = now, dx, dy
end

function SwingInput.clear(trail: Trail)
	for i = 1, SIZE do
		trail.time[i] = -1e9
	end
end

-- The direction of the latest movement and how clear it is. The angle is nil below the threshold.
function SwingInput.read(trail: Trail, now: number): (number?, number)
	local x, y = 0, 0
	for i = 1, SIZE do
		local age = now - trail.time[i]
		if age >= 0 and age <= SwingInput.WINDOW then
			local weight = math.exp(-age / SwingInput.FADE)
			x += trail.x[i] * weight
			y += trail.y[i] * weight
		end
	end
	local strength = math.sqrt(x * x + y * y)
	if strength < SwingInput.THRESHOLD then
		return nil, strength
	end
	return math.atan2(-y, x), strength
end

-- The other side from the previous swing
function SwingInput.alternate(previous: number): number
	if math.cos(previous) >= 0 then
		return -math.pi + SwingInput.TILT
	end
	return -SwingInput.TILT
end

-- From the walking keys or a stick: x to the right, y ahead. Nil when they are not held.
function SwingInput.fromKeys(x: number, y: number): number?
	if x * x + y * y < 0.04 then
		return nil
	end
	return math.atan2(y, x)
end

function SwingInput.chooser(): Chooser
	return { last = 0, pressed = nil } -- the first plain click goes left, the forehand of a right-handed fighter
end

-- A click. Returns the angle at once if it is clear; nil means: ask `waiting` every frame.
function SwingInput.press(chooser: Chooser, trail: Trail, now: number): number?
	local angle = SwingInput.read(trail, now)
	if angle then
		chooser.last, chooser.pressed = angle, nil
		return angle
	end
	chooser.pressed = now
	return nil
end

-- Resolves a waiting click: the drag, or the other side once the wait is over
function SwingInput.waiting(chooser: Chooser, trail: Trail, now: number): number?
	local pressed = chooser.pressed
	if not pressed then
		return nil
	end
	local angle = SwingInput.read(trail, now)
	if not angle and now - pressed >= SwingInput.WAIT then
		angle = SwingInput.alternate(chooser.last)
	end
	if angle then
		chooser.last, chooser.pressed = angle, nil
	end
	return angle
end

return SwingInput
