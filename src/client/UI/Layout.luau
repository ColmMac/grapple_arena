--!strict
--[[
	Where things go on the screen. Plain numbers in, plain numbers out: no services, so tests/ui.luau runs it alone.

	Everything is designed in units, not pixels. One root UIScale turns units into pixels:
	* roomy screens (desktop, tablet, console) see a canvas of at least 1280 x 720 units;
	* small ones (phones) see about 640 x 360 units and get their own, simpler arrangement ("compact").
]]
local Layout = {}

export type Rect = { x: number, y: number, w: number, h: number }
export type Canvas = {
	width: number, -- units
	height: number,
	scale: number, -- pixels per unit
	compact: boolean,
	touch: boolean,
	-- Roblox's own buttons at the top left, in units: they end at x = barLeft, and the bar is barHeight tall
	barLeft: number,
	barHeight: number,
	target: number, -- smallest side of anything that is tapped, in units
}

Layout.MIN_TARGET = 44 -- pixels
local MARGIN = { roomy = 20, compact = 12 }

-- width and height: the usable screen in pixels, notches already taken off
function Layout.canvas(width: number, height: number, touch: boolean, barLeft: number, barHeight: number): Canvas
	width, height = math.max(width, 1), math.max(height, 1)
	local scale = math.min(width / 1280, height / 720)
	local compact = height < 500 or scale < 0.7
	if compact then
		scale = math.min(width / 640, height / 360)
	end
	scale = math.clamp(scale, 0.5, 4)
	return {
		width = width / scale,
		height = height / scale,
		scale = scale,
		compact = compact,
		touch = touch,
		barLeft = barLeft / scale,
		barHeight = barHeight / scale,
		target = math.ceil(Layout.MIN_TARGET / scale),
	}
end

local function rect(x: number, y: number, w: number, h: number): Rect
	return { x = x, y = y, w = w, h = h }
end

--[[
	The corners a player's thumbs own on a touch screen: the stick on the left, the action buttons on the right.
	Nothing of ours goes there. The sizes follow Controllers/Animation/TouchLayout, which works in pixels because fingers do
	not scale with the screen; tests/ui.luau compares the two. touchScale: the player's setting, 1 unless given.
]]
function Layout.touchZones(canvas: Canvas, touchScale: number?): { stick: Rect, buttons: Rect }
	local w, h, s = canvas.width, canvas.height, canvas.scale
	local width, height = w * s, h * s
	local wish = math.clamp(touchScale or 1, 0.6, 1.6)
	local unit = math.min(math.max(math.clamp(height * 0.25, 72, 126) * wish, 64), (width * 0.5 - 10) / 2.2, (height * 0.92 - 10) / 2.2)
	local buttons = (unit * 2.2 + 10) / s
	local stick = math.min(math.clamp(height * 0.36, 100, 180) * wish, width * 0.36, height * 0.6)
	local stickWidth, stickHeight = (stick * 1.22 + 10) / s, (stick * 1.16 + 10) / s
	return {
		stick = rect(0, h - stickHeight, stickWidth, stickHeight),
		buttons = rect(w - buttons, h - buttons, buttons, buttons),
	}
end

export type Hud = {
	timer: Rect, -- placement, clock, score
	event: Rect, -- what the arena is doing
	menu: Rect,
	board: Rect,
	feed: Rect,
	health: Rect,
	dials: Rect?, -- special and dash; not on a touch screen, where the buttons themselves show it
	banner: Rect, -- announcements
	callout: Rect, -- what you just did
}

-- Every part of the display during a match. None of them overlap, so nothing has to be moved out of the way at run time.
function Layout.hud(canvas: Canvas): Hud
	local w, h = canvas.width, canvas.height
	local mid = w / 2
	if canvas.compact then
		local m = MARGIN.compact
		local target = math.max(canvas.target, 44)
		local boardWidth = 150
		local board = rect(w - m - boardWidth, 8, boardWidth, 5 * 17 + 6)
		local menu = rect(board.x - 8 - target, 6, target, target)
		-- the clock gives way to Roblox's buttons on the left and ours on the right
		local timerWidth = 156
		local timerX = math.max(math.min(mid - timerWidth / 2, menu.x - 8 - timerWidth), canvas.barLeft + 6)
		local timer = rect(timerX, 6, math.min(timerWidth, menu.x - 8 - timerX), 36)
		local event = rect(timer.x, 46, timer.w, 20)
		local healthY = math.max(canvas.barHeight + 4, 70)
		local columnWidth = 190
		local health = rect(m, healthY, columnWidth, 38)
		local side = columnWidth + m + 10 -- left and right of the middle column stay clear of the health and the board
		local bannerWidth = math.min(360, 2 * (mid - side), 2 * (board.x - 8 - mid))
		local bannerY = 72
		local dialsWidth, dialsHeight = 92, 42
		return {
			timer = timer,
			event = event,
			menu = menu,
			board = board,
			feed = rect(m, healthY + 44, columnWidth, 3 * 19 + 2),
			health = health,
			dials = if canvas.touch then nil else rect(mid - dialsWidth / 2, h - 10 - dialsHeight, dialsWidth, dialsHeight),
			banner = rect(mid - bannerWidth / 2, bannerY, bannerWidth, 42),
			callout = rect(mid - bannerWidth / 2, bannerY + 44, bannerWidth, 26),
		}
	end
	local m = MARGIN.roomy
	local boardWidth, target = 250, math.max(canvas.target, 48)
	local board = rect(w - m - boardWidth, 16, boardWidth, 5 * 27 + 10)
	local healthWidth, dialsWidth, low = 460, 148, 78
	local left = mid - (healthWidth + 18 + dialsWidth) / 2
	local health = rect(left, h - m - low, healthWidth, low)
	local bannerY = 122
	if canvas.touch then -- thumbs cover the bottom of a tablet, so health moves up to where a phone has it
		health = rect(m, math.max(canvas.barHeight + 8, 84), 430, low)
		bannerY = health.y + health.h + 12
	end
	return {
		timer = rect(mid - 150, 12, 300, 58),
		event = rect(mid - 170, 76, 340, 32),
		menu = rect(board.x - 12 - target, 16, target, target),
		board = board,
		feed = rect(w - m - 300, board.y + board.h + 12, 300, 5 * 32),
		health = health,
		dials = if canvas.touch then nil else rect(left + healthWidth + 18, h - m - low, dialsWidth, low),
		banner = rect(mid - 300, bannerY, 600, 118),
		callout = rect(mid - 220, h * 0.5 + 84, 440, 74),
	}
end

function Layout.overlap(a: Rect, b: Rect): boolean
	return a.x < b.x + b.w - 0.01 and b.x < a.x + a.w - 0.01 and a.y < b.y + b.h - 0.01 and b.y < a.y + a.h - 0.01
end

function Layout.inside(a: Rect, width: number, height: number): boolean
	return a.x >= -0.01 and a.y >= -0.01 and a.x + a.w <= width + 0.01 and a.y + a.h <= height + 0.01
end

-- How many columns of at least `min` fit, and how wide each then is
function Layout.columns(width: number, min: number, gap: number, most: number?): (number, number)
	local count = math.clamp(math.floor((width + gap) / (min + gap)), 1, most or math.huge)
	return count, (width - gap * (count - 1)) / count
end

-- How far a preview camera stands back so that something this tall and wide fits. fov in degrees, aspect = width / height.
function Layout.cameraDistance(height: number, width: number, fov: number, aspect: number): number
	local half = math.tan(math.rad(fov) / 2)
	return math.max(height / 2 / half, width / 2 / (half * math.max(aspect, 0.05)))
end

return Layout
