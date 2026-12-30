--!strict
--[[
	The little pictures on the cards of the map vote. Drawn with frames, so that nothing has to be uploaded. A map without a
	picture here gets a plain one.
]]
local Kit = require(script.Parent.Kit)
local Theme = require(script.Parent.Theme)

local rgb = Color3.fromRGB
local MapArt = {}

type Pen = {
	-- x, y: the middle; sizes: all as shares of the picture, from the top left
	box: (x: number, y: number, w: number, h: number, color: Color3, radius: number?) -> Frame,
	-- size as a share of the height, so that it stays round
	disc: (x: number, y: number, size: number, color: Color3) -> Frame,
	gem: (x: number, y: number, size: number) -> (),
}

local HOOK = rgb(255, 196, 84)

local PICTURES: { [string]: (area: Frame, pen: Pen) -> () } = {
	Islands = function(area, pen)
		Kit.gradient(area, rgb(104, 118, 206), rgb(255, 190, 148))
		pen.disc(0.78, 0.4, 0.26, rgb(255, 232, 190))
		for _, cloud in { { 0.2, 0.3, 0.3 }, { 0.3, 0.35, 0.22 }, { 0.82, 0.62, 0.34 } } do
			pen.box(cloud[1], cloud[2], cloud[3], 0.045, rgb(255, 224, 214), 20).BackgroundTransparency = 0.35
		end
		local function island(x: number, y: number, wide: number)
			for i = 1, 3 do -- the rock gets narrower towards its tip
				pen.box(x, y + 0.03 + i * 0.075, wide * (1 - i * 0.24), 0.12, rgb(134 - i * 16, 108 - i * 13, 132 - i * 10), 6)
			end
			pen.box(x, y + 0.045, wide, 0.07, rgb(150, 128, 148), 5)
			pen.box(x, y, wide, 0.05, rgb(150, 190, 96), 5)
		end
		pen.box(0.5, 0.635, 0.5, 0.022, rgb(128, 88, 56))
		island(0.2, 0.62, 0.3)
		island(0.8, 0.62, 0.3)
		island(0.5, 0.36, 0.24)
		pen.box(0.46, 0.27, 0.025, 0.16, rgb(224, 208, 196), 2)
		pen.box(0.54, 0.27, 0.025, 0.16, rgb(224, 208, 196), 2)
		pen.box(0.5, 0.19, 0.13, 0.035, rgb(238, 224, 210), 2)
		pen.gem(0.33, 0.44, 0.075)
		pen.gem(0.68, 0.42, 0.075)
	end,
	City = function(area, pen)
		Kit.gradient(area, rgb(20, 27, 42), rgb(92, 108, 130))
		-- far away, only outlines
		for i, high in { 0.42, 0.56, 0.36, 0.5, 0.66, 0.4, 0.54, 0.46, 0.6 } do
			pen.box((i - 0.5) / 9, 1 - high / 2, 0.095, high, rgb(66, 80, 100))
		end
		-- the clock tower
		pen.box(0.5, 0.62, 0.17, 0.8, rgb(30, 37, 50))
		pen.box(0.5, 0.2, 0.21, 0.035, rgb(24, 30, 42))
		pen.box(0.5, 0.14, 0.1, 0.12, rgb(30, 37, 50))
		pen.box(0.5, 0.05, 0.02, 0.1, rgb(30, 37, 50))
		pen.disc(0.5, 0.33, 0.19, rgb(255, 190, 104))
		pen.box(0.5, 0.3, 0.008, 0.07, rgb(40, 34, 34))
		pen.box(0.515, 0.335, 0.034, 0.014, rgb(40, 34, 34))
		-- a crane, and houses with a few lit windows
		pen.box(0.87, 0.5, 0.016, 0.64, rgb(18, 22, 32))
		pen.box(0.78, 0.2, 0.34, 0.024, rgb(18, 22, 32))
		pen.box(0.66, 0.28, 0.005, 0.15, rgb(18, 22, 32))
		pen.disc(0.94, 0.2, 0.03, rgb(255, 70, 60))
		for _, house in { { 0.12, 0.5, 0.26 }, { 0.33, 0.38, 0.18 }, { 0.68, 0.42, 0.2 }, { 0.9, 0.32, 0.22 } } do
			local x, high, wide = house[1], house[2], house[3]
			pen.box(x, 1 - high / 2, wide, high, rgb(20, 25, 36))
			pen.box(x, 1 - high, wide + 0.02, 0.022, rgb(38, 46, 60))
			for i = 0, 5 do
				local lit = (i * 5 + math.floor(x * 100)) % 3 == 0
				pen.box(
					x + (i % 3 - 1) * wide * 0.28,
					1 - high + 0.09 + math.floor(i / 3) * 0.13,
					0.024,
					0.07,
					if lit then rgb(255, 164, 72) else rgb(40, 48, 62)
				)
			end
		end
		pen.gem(0.27, 0.36, 0.075)
		pen.gem(0.66, 0.38, 0.075)
	end,
}

-- Fills `parent` with the picture of a map; nil: of one that is still to come. width, height: of parent, in units.
function MapArt.draw(parent: Instance, id: string?, width: number, height: number): Frame
	local area =
		Kit.frame(parent, { Name = "Art", BackgroundColor3 = Theme.Color.White, Size = UDim2.fromScale(1, 1), ClipsDescendants = true })
	local pen = {} :: Pen
	function pen.box(x, y, w, h, color, radius)
		local made = Kit.frame(area, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(x, y),
			Size = UDim2.fromScale(w, h),
			BackgroundColor3 = color,
		})
		if radius then
			Kit.round(made, radius)
		end
		return made
	end
	function pen.disc(x, y, size, color)
		local made = pen.box(x, y, size * height / width, size, color)
		Kit.round(made)
		return made
	end
	function pen.gem(x, y, size)
		Kit.glow(area, size * height * 2.6, HOOK, 0.12, { Position = UDim2.fromScale(x, y) })
		Kit.diamond(area, size * height, HOOK, { Position = UDim2.fromScale(x, y) })
	end
	local picture = id and PICTURES[id]
	if picture then
		picture(area, pen)
	else
		Kit.gradient(area, Theme.Color.Surface, Theme.Color.Ink)
		if id then
			pen.gem(0.5, 0.5, 0.3)
		end
	end
	return area
end

return MapArt
