--!strict
--[[
	Where the touch controls go. Pure numbers, so the tests can check every screen size.
	All positions are centres in pixels inside the safe area (no notch, no rounded corners); the caller passes its size.

	The attack button sits in the corner under the thumb. The rest lies on a ring around it, close enough to roll onto,
	with the special and the grapple hook further out where they are not hit by accident, and the slide
	beside the grapple hook and the jump: the thumb rolls onto it from either.
]]
local TouchLayout = {}

export type Spot = { x: number, y: number, size: number }
export type Layout = { width: number, height: number, unit: number, buttons: { [string]: Spot }, stick: Spot, stickArea: number }

TouchLayout.ORDER = { "Attack", "Jump", "Dash", "Heavy", "Block", "Special", "Grapple", "Slide" }

local MARGIN = 10
local SMALL = 0.62 -- size of the other buttons, compared with the attack button
local RING, FAR = 1.12, 1.74 -- distances from the attack button, in its size
local PLACES: { [string]: { angle: number, distance: number } } = {
	Jump = { angle = 188, distance = RING },
	Dash = { angle = 152.7, distance = RING },
	Heavy = { angle = 117.3, distance = RING },
	Block = { angle = 82, distance = RING },
	Special = { angle = 135, distance = FAR },
	Grapple = { angle = 170.4, distance = FAR },
	Slide = { angle = 187, distance = 2.06 },
}
local WIDE, HIGH = 2.94, 2.2 -- how many units the whole group takes

local function keepInside(spot: Spot, width: number, height: number)
	local half = spot.size / 2 + 2
	spot.x = math.clamp(spot.x, half, math.max(width - half, half))
	spot.y = math.clamp(spot.y, half, math.max(height - half, half))
end

-- custom: button name -> { x, y }, the centre as shares of the safe area (Settings.TouchLayout)
function TouchLayout.compute(width: number, height: number, scale: number, custom: { [string]: any }?): Layout
	-- at the smallest setting the small buttons are still wide enough for a thumb
	local wanted = math.max(math.clamp(height * 0.25, 72, 126) * math.clamp(scale, 0.6, 1.6), 64)
	-- never more than the right half of the screen, nor so tall that it reaches the top
	local unit = math.min(wanted, (width * 0.5 - MARGIN) / WIDE, (height * 0.92 - MARGIN) / HIGH)
	local centreX, centreY = width - MARGIN - unit * 0.56, height - MARGIN - unit * 0.56
	local buttons: { [string]: Spot } = { Attack = { x = centreX, y = centreY, size = unit } }
	for name, place in PLACES do
		local angle = math.rad(place.angle)
		buttons[name] = {
			x = centreX + math.cos(angle) * place.distance * unit,
			y = centreY - math.sin(angle) * place.distance * unit,
			size = unit * SMALL,
		}
	end
	for name, spot in buttons do
		local own = custom and custom[name]
		if typeof(own) == "table" then
			local x, y = own[1] or own.x, own[2] or own.y
			if typeof(x) == "number" and typeof(y) == "number" and x == x and y == y then
				spot.x, spot.y = x * width, y * height
			end
		end
		keepInside(spot, width, height)
	end
	local stick = math.min(math.clamp(height * 0.36, 100, 180) * math.clamp(scale, 0.6, 1.6), width * 0.36, height * 0.6)
	return {
		width = width,
		height = height,
		unit = unit,
		buttons = buttons,
		stick = { x = MARGIN + stick * 0.72, y = height - MARGIN - stick * 0.66, size = stick },
		stickArea = width * 0.42,
	}
end

-- The button under a finger. Fingers are wide, so a little outside still counts; the nearest wins.
function TouchLayout.hit(layout: Layout, x: number, y: number): string?
	local best, nearest = nil, math.huge
	for name, spot in layout.buttons do
		local distance = math.sqrt((x - spot.x) ^ 2 + (y - spot.y) ^ 2) - spot.size / 2
		if distance < math.max(spot.size * 0.12, 6) and distance < nearest then
			best, nearest = name, distance
		end
	end
	return best
end

function TouchLayout.overlaps(a: Spot, b: Spot): boolean
	return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) < (a.size + b.size) / 2
end

-- Moves a button as near to x, y as it can go without leaving the screen or lying on another. False if there is no room.
function TouchLayout.move(layout: Layout, name: string, x: number, y: number): boolean
	local spot = layout.buttons[name]
	local oldX, oldY = spot.x, spot.y
	spot.x, spot.y = x, y
	for _ = 1, 24 do
		keepInside(spot, layout.width, layout.height)
		local clear = true
		for other, there in layout.buttons do
			if other ~= name and TouchLayout.overlaps(spot, there) then
				clear = false
				local dx, dy = spot.x - there.x, spot.y - there.y
				local distance = math.sqrt(dx * dx + dy * dy)
				if distance < 1 then
					dx, dy, distance = -1, 0, 1
				end
				local need = (spot.size + there.size) / 2 + 1
				spot.x, spot.y = there.x + dx / distance * need, there.y + dy / distance * need
			end
		end
		if clear then
			return true
		end
	end
	spot.x, spot.y = oldX, oldY
	return false
end

-- What is saved for a button: its centre as shares of the screen, so it fits the next device too
function TouchLayout.share(layout: Layout, name: string): { number }
	local spot = layout.buttons[name]
	return { math.round(spot.x / layout.width * 1000) / 1000, math.round(spot.y / layout.height * 1000) / 1000 }
end

return TouchLayout
