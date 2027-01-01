--!strict
--[[
	Icons drawn from plain frames, so nothing has to be uploaded and they stay sharp at any size. Like stickers: every one has a
	dark outline (the same shapes once more behind it, a little larger) and is lit from above.
	Each is a list of shapes on a 24 x 24 grid. A shape is a rectangle given by its centre:
	  rot    turned by this many degrees          r     corner radius (99 = round)
	  line   only an outline, this thick          cut   only half of it: the half facing this many degrees (0 = right, 90 = down)
	  dark   0 to 1, darker than the icon's colour
	  flat   not lit from above, for faces put together from several shapes
	  c      a colour of its own, whatever the icon is tinted
	  parts  a group: shapes that turn together around the middle of the grid
]]
local Theme = require(script.Parent.Theme)

local Icons = {}

export type Shape = {
	x: number?,
	y: number?,
	w: number?,
	h: number?,
	rot: number?,
	r: number?,
	line: number?,
	cut: number?,
	dark: number?,
	flat: boolean?,
	c: Color3?,
	parts: { Shape }?,
}

-- A point is made of two bars that lean against each other
local SWORD: { Shape } = {
	{ x = 12, y = 8, w = 3.6, h = 15, r = 0.3 },
	{ x = 11.5, y = -0.6, w = 1.6, h = 5.6, rot = 13, r = 0.3 },
	{ x = 12.5, y = -0.6, w = 1.6, h = 5.6, rot = -13, r = 0.3 },
	{ x = 12, y = 16.6, w = 11, h = 2.2, r = 1 },
	{ x = 12, y = 20.6, w = 2, h = 6, dark = 0.3 },
	{ x = 12, y = 24.4, w = 3.4, h = 3.4, r = 99 },
}
local DAGGER: { Shape } = {
	{ x = 12, y = 7.6, w = 3, h = 9.4, r = 0.3 },
	{ x = 11.6, y = 1.4, w = 1.4, h = 5, rot = 12, r = 0.3 },
	{ x = 12.4, y = 1.4, w = 1.4, h = 5, rot = -12, r = 0.3 },
	{ x = 12, y = 13.2, w = 7.4, h = 1.8, r = 0.9 },
	{ x = 12, y = 17, w = 2, h = 6, r = 1, dark = 0.3 },
}

local SHAPES: { [string]: { Shape } } = {
	Greatsword = { { rot = 45, parts = SWORD } },
	DualDaggers = { { rot = 38, parts = DAGGER }, { rot = -38, parts = DAGGER } },
	Spear = {
		{
			rot = 45,
			parts = {
				{ x = 12, y = 16, w = 1.9, h = 23, dark = 0.3, r = 0.9 },
				{ x = 10.8, y = -0.6, w = 2.4, h = 9, rot = 15, r = 0.4 },
				{ x = 13.2, y = -0.6, w = 2.4, h = 9, rot = -15, r = 0.4 },
				{ x = 12, y = 2.4, w = 4.4, h = 4.4, rot = 45, r = 0.4 },
				{ x = 12, y = 6, w = 7, h = 1.8, r = 0.8 },
			},
		},
	},
	BattleAxe = {
		{
			rot = 45,
			parts = {
				{ x = 12, y = 12.4, w = 2.1, h = 26, dark = 0.3, r = 1 },
				{ x = 12, y = 6, w = 9, h = 3.6 },
				{ x = 8.2, y = 6, w = 12, h = 12, r = 99, cut = 180 },
				{ x = 15.8, y = 6, w = 12, h = 12, r = 99, cut = 0 },
			},
		},
	},
	-- specials
	["Special:Greatsword"] = { -- Groundbreaker: the ground bursting upwards
		{ x = 12, y = 19.5, w = 20, h = 2.4, r = 1 },
		{ x = 12, y = 9.5, w = 3, h = 13, r = 1 },
		{ x = 5.4, y = 11.6, w = 2.6, h = 9, rot = -32, r = 1 },
		{ x = 18.6, y = 11.6, w = 2.6, h = 9, rot = 32, r = 1 },
	},
	["Special:DualDaggers"] = { -- Flashstep: afterimages catching up
		{ x = 5.5, y = 12, w = 2.4, h = 9, rot = 20, r = 1, dark = 0.45 },
		{ x = 11, y = 12, w = 3, h = 13, rot = 20, r = 1, dark = 0.2 },
		{ x = 17.5, y = 12, w = 3.8, h = 18, rot = 20, r = 1 },
	},
	["Special:Spear"] = { -- Cyclone: rings around the middle
		{ x = 12, y = 12, w = 19, h = 19, r = 99, line = 2.2 },
		{ x = 12, y = 12, w = 9.5, h = 9.5, r = 99, line = 2 },
		{ x = 12, y = 12, w = 3, h = 3, rot = 45 },
	},
	["Special:BattleAxe"] = { -- Executioner: the blade coming down
		{ x = 12, y = 7, w = 15, h = 15, r = 99, cut = 90 },
		{ x = 12, y = 4, w = 3, h = 7 },
		{ x = 12, y = 20.4, w = 19, h = 2.4, r = 1 },
	},
	-- how someone went out
	RingOut = {
		{ x = 5.5, y = 6, w = 9, h = 3, r = 1 },
		{ x = 16, y = 11, w = 2.8, h = 13, r = 1 },
		{ x = 13.2, y = 16, w = 2.8, h = 8, rot = -45, r = 1 },
		{ x = 18.8, y = 16, w = 2.8, h = 8, rot = 45, r = 1 },
	},
	Hazard = {
		{ x = 12, y = 12, w = 15, h = 15, rot = 45, r = 1.5, line = 2.2 },
		{ x = 12, y = 10.4, w = 2.6, h = 7, r = 1 },
		{ x = 12, y = 16.4, w = 2.6, h = 2.6, r = 99 },
	},
	Left = {
		{ x = 7, y = 12, w = 3, h = 18, r = 1 },
		{ x = 15, y = 12, w = 11, h = 2.8, r = 1 },
		{ x = 18, y = 9.4, w = 2.8, h = 8, rot = -45, r = 1 },
		{ x = 18, y = 14.6, w = 2.8, h = 8, rot = 45, r = 1 },
	},
	Health = {
		{ x = 12, y = 12, w = 3, h = 22, rot = 45, r = 1 },
		{ x = 12, y = 12, w = 3, h = 22, rot = -45, r = 1 },
	},
	-- interface
	Play = { { x = 8, y = 12, w = 14.4, h = 14.4, rot = 45, cut = -45, r = 0.6 } },
	Back = {
		{ x = 10.6, y = 7.9, w = 3, h = 12, rot = 45, r = 1.2 },
		{ x = 10.6, y = 16.1, w = 3, h = 12, rot = -45, r = 1.2 },
	},
	Check = {
		{ x = 7, y = 14.2, w = 3.2, h = 9, rot = -45, r = 1 },
		{ x = 14.6, y = 11.6, w = 3.2, h = 17, rot = 45, r = 1 },
	},
	Menu = {
		{ x = 12, y = 6, w = 18, h = 2.8, r = 1.4 },
		{ x = 12, y = 12, w = 18, h = 2.8, r = 1.4 },
		{ x = 12, y = 18, w = 18, h = 2.8, r = 1.4 },
	},
	Lock = {
		{ x = 12, y = 8.4, w = 8.6, h = 11, r = 4.3, line = 2.2 },
		{ x = 12, y = 15.6, w = 15, h = 11, r = 2 },
	},
	Settings = {
		{ x = 12, y = 12, w = 3.6, h = 22, r = 1 },
		{ x = 12, y = 12, w = 3.6, h = 22, rot = 60, r = 1 },
		{ x = 12, y = 12, w = 3.6, h = 22, rot = 120, r = 1 },
		{ x = 12, y = 12, w = 14.5, h = 14.5, r = 99 },
		{ x = 12, y = 12, w = 6, h = 6, r = 99, dark = 0.75 },
	},
	Stats = {
		{ x = 5, y = 16.5, w = 4.4, h = 9, r = 1 },
		{ x = 12, y = 13, w = 4.4, h = 16, r = 1 },
		{ x = 19, y = 9.8, w = 4.4, h = 22.4, r = 1 },
	},
	Cosmetics = {
		{ x = 10, y = 13, w = 11.5, h = 11.5, rot = 45, r = 1 },
		{ x = 19.4, y = 5.4, w = 5, h = 5, rot = 45, r = 0.6 },
		{ x = 20.4, y = 19.4, w = 3.2, h = 3.2, rot = 45, r = 0.4 },
	},
	Weapons = { { rot = 45, parts = SWORD }, { rot = -45, parts = SWORD } },
	Shard = { -- the currency: always the same crystal
		{ x = 12, y = 12, w = 14.6, h = 14.6, rot = 45, r = 1.6, c = Color3.fromRGB(52, 196, 255) },
		{ x = 12, y = 12, w = 14.6, h = 14.6, rot = 45, r = 1.6, cut = 45, c = Color3.fromRGB(24, 128, 236) },
		{ x = 12, y = 12, w = 6.4, h = 6.4, rot = 45, r = 0.6, c = Color3.fromRGB(206, 246, 255) },
	},
	Trophy = {
		{ x = 12, y = 7.4, w = 18.4, h = 7.4, r = 3.4, line = 2 },
		{ x = 12, y = 5.4, w = 12, h = 7, r = 0.8 },
		{ x = 12, y = 8.6, w = 12, h = 10.4, r = 5 },
		{ x = 12, y = 16, w = 2.8, h = 6, dark = 0.15 },
		{ x = 12, y = 20.4, w = 11, h = 3, r = 1 },
	},
	Dash = {
		{ x = 6.6, y = 8.4, w = 2.8, h = 10.4, rot = -45, r = 1, dark = 0.3 },
		{ x = 6.6, y = 15.6, w = 2.8, h = 10.4, rot = 45, r = 1, dark = 0.3 },
		{ x = 15.6, y = 8.4, w = 2.8, h = 10.4, rot = -45, r = 1 },
		{ x = 15.6, y = 15.6, w = 2.8, h = 10.4, rot = 45, r = 1 },
	},
	Grapple = { -- a claw on its way, the ring for the rope behind it
		{
			rot = 45,
			parts = {
				{ x = 12, y = 21.6, w = 6.4, h = 6.4, r = 99, line = 2, dark = 0.3 },
				{ x = 12, y = 10.6, w = 3, h = 17, r = 1 },
				{ x = 7.6, y = 5, w = 3, h = 11, rot = 54, r = 1.4 },
				{ x = 16.4, y = 5, w = 3, h = 11, rot = -54, r = 1.4 },
				{ x = 3.6, y = 9.6, w = 2.8, h = 5.4, rot = 8, r = 1.2 },
				{ x = 20.4, y = 9.6, w = 2.8, h = 5.4, rot = -8, r = 1.2 },
			},
		},
	},
	Heavy = { -- a blow that lands
		{ x = 12, y = 5, w = 7, h = 12, r = 1 },
		{ x = 12, y = 12, w = 9.9, h = 9.9, rot = 45, r = 1 },
		{ x = 4.4, y = 17, w = 2.8, h = 8, rot = 50, r = 1, dark = 0.2 },
		{ x = 19.6, y = 17, w = 2.8, h = 8, rot = -50, r = 1, dark = 0.2 },
		{ x = 12, y = 22, w = 2.8, h = 4.4, r = 1, dark = 0.2 },
	},
	Jump = {
		{ x = 12, y = 10.4, w = 3, h = 15, r = 1 },
		{ x = 8.6, y = 6.8, w = 3, h = 11, rot = 45, r = 1 },
		{ x = 15.4, y = 6.8, w = 3, h = 11, rot = -45, r = 1 },
		{ x = 12, y = 21.4, w = 15, h = 2.6, r = 1, dark = 0.3 },
	},
	Slide = { -- somebody on their hip, one leg ahead
		{ x = 6.4, y = 5.4, w = 5.8, h = 5.8, r = 99 },
		{ x = 7.6, y = 12.4, w = 3.6, h = 9.4, rot = -18, r = 1.4 },
		{ x = 15, y = 16.2, w = 12.4, h = 3.4, rot = 6, r = 1.4 },
		{ x = 12, y = 21.4, w = 20, h = 2.4, r = 1, dark = 0.3 },
	},
	Aim = { -- where a held attack goes
		{ x = 7, y = 12, w = 13, h = 3, r = 1 },
		{ x = 17, y = 8.6, w = 3, h = 11, rot = -45, r = 1 },
		{ x = 17, y = 15.4, w = 3, h = 11, rot = 45, r = 1 },
	},
	Shield = {
		{ x = 12, y = 6.6, w = 16, h = 8, r = 1.4 },
		{ x = 12, y = 12.4, w = 11.4, h = 11.4, rot = 45, r = 1.6 },
	},
	Bot = {
		{ x = 12, y = 13.6, w = 17, h = 13, r = 3 },
		{ x = 12, y = 4.6, w = 2, h = 5 },
		{ x = 8.4, y = 13, w = 3.2, h = 3.2, r = 99, dark = 0.75 },
		{ x = 15.6, y = 13, w = 3.2, h = 3.2, r = 99, dark = 0.75 },
	},
	People = {
		{ x = 12, y = 7, w = 8, h = 8, r = 99 },
		{ x = 12, y = 17.6, w = 16, h = 9, r = 4.4 },
	},
	Diamond = { { x = 12, y = 12, w = 15, h = 15, rot = 45, r = 1 } },
	Close = {
		{ x = 12, y = 12, w = 4.6, h = 23, rot = 45, r = 1 },
		{ x = 12, y = 12, w = 4.6, h = 23, rot = -45, r = 1 },
	},
	List = { -- three lines with a dot each
		{ x = 4, y = 5, w = 4, h = 4, r = 0.5 },
		{ x = 4, y = 12, w = 4, h = 4, r = 0.5 },
		{ x = 4, y = 19, w = 4, h = 4, r = 0.5 },
		{ x = 16, y = 5, w = 13, h = 2.4, r = 0.5 },
		{ x = 16, y = 12, w = 13, h = 2.4, r = 0.5 },
		{ x = 16, y = 19, w = 13, h = 2.4, r = 0.5 },
	},
	Challenges = { -- a clipboard with things to tick off
		{ x = 12, y = 13, w = 18, h = 21, r = 2.4 },
		{ x = 12, y = 14, w = 13.4, h = 15.4, r = 1, c = Color3.fromRGB(255, 250, 232) },
		{ x = 12, y = 3.4, w = 9, h = 4.6, r = 1.4, dark = 0.3 },
		{ x = 7.8, y = 10.6, w = 2.8, h = 2.8, r = 0.8, c = Color3.fromRGB(38, 190, 40) },
		{ x = 14, y = 10.6, w = 6.4, h = 1.9, r = 0.8, c = Color3.fromRGB(120, 130, 150) },
		{ x = 7.8, y = 14.4, w = 2.8, h = 2.8, r = 0.8, c = Color3.fromRGB(38, 190, 40) },
		{ x = 14, y = 14.4, w = 6.4, h = 1.9, r = 0.8, c = Color3.fromRGB(120, 130, 150) },
		{ x = 7.8, y = 18.2, w = 2.8, h = 2.8, r = 0.8, c = Color3.fromRGB(190, 196, 208) },
		{ x = 14, y = 18.2, w = 6.4, h = 1.9, r = 0.8, c = Color3.fromRGB(120, 130, 150) },
	},
	Controls = { -- a gamepad
		{ x = 6, y = 15.4, w = 9, h = 13, rot = 18, r = 4.4 },
		{ x = 18, y = 15.4, w = 9, h = 13, rot = -18, r = 4.4 },
		{ x = 12, y = 11.6, w = 17, h = 10, r = 4 },
		{ x = 7, y = 11.6, w = 6, h = 2, r = 0.6, dark = 0.75 },
		{ x = 7, y = 11.6, w = 2, h = 6, r = 0.6, dark = 0.75 },
		{ x = 18.6, y = 10.2, w = 2.8, h = 2.8, r = 99, dark = 0.75 },
		{ x = 15.6, y = 13.2, w = 2.8, h = 2.8, r = 99, dark = 0.75 },
	},
	-- badges beside a name (`style` in ProgressionConfig)
	Spark = {
		{ x = 12, y = 12, w = 3, h = 23, r = 1.5 },
		{ x = 12, y = 12, w = 23, h = 3, r = 1.5 },
		{ x = 12, y = 12, w = 9, h = 9, rot = 45, r = 1 },
	},
	Anchor = {
		{ x = 12, y = 4.2, w = 7, h = 7, r = 99, line = 2.2 },
		{ x = 12, y = 14, w = 3, h = 15, r = 1 },
		{ x = 12, y = 10, w = 11, h = 2.6, r = 1.2 },
		{ x = 7.8, y = 18.6, w = 3, h = 11, rot = -54, r = 1.4 },
		{ x = 16.2, y = 18.6, w = 3, h = 11, rot = 54, r = 1.4 },
	},
	Crown = {
		{ x = 12, y = 19.4, w = 19, h = 4, r = 1 },
		{ x = 12, y = 15, w = 17, h = 5 },
		{ x = 5.6, y = 12, w = 6, h = 6, rot = 45, r = 0.4 },
		{ x = 12, y = 11, w = 7.4, h = 7.4, rot = 45, r = 0.4 },
		{ x = 18.4, y = 12, w = 6, h = 6, rot = 45, r = 0.4 },
		{ x = 3.6, y = 7, w = 3, h = 3, r = 99 },
		{ x = 12, y = 4, w = 3.4, h = 3.4, r = 99 },
		{ x = 20.4, y = 7, w = 3, h = 3, r = 99 },
	},
}
SHAPES.Blade, SHAPES.Fang, SHAPES.Point, SHAPES.Cleaver = SHAPES.Greatsword, SHAPES.DualDaggers, SHAPES.Spear, SHAPES.BattleAxe

-- Shows the half behind the point `at` of the way along a gradient
local function half(at: number): NumberSequence
	return NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(at - 0.02, 1),
		NumberSequenceKeypoint.new(at + 0.02, 0),
		NumberSequenceKeypoint.new(1, 0),
	})
end
local HALF = half(0.5)
local LIGHT = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(184, 180, 196)) -- multiplied with the colour, top to bottom

local function shade(color: Color3, dark: number): Color3
	return if dark >= 0 then color:Lerp(Theme.Color.Edge, dark) else color:Lerp(Theme.Color.White, -dark)
end

-- grow: draws the outline instead: everything this much larger on every side (grid units) and in one dark colour
local function build(parent: Instance, shapes: { Shape }, k: number, color: Color3, turned: number, grow: number?)
	local more = grow or 0
	for _, shape in shapes do
		local part = Instance.new("Frame")
		part.BorderSizePixel = 0
		part.AnchorPoint = Vector2.new(0.5, 0.5)
		part.Rotation = shape.rot or 0
		local turn = turned + (shape.rot or 0)
		if shape.parts then
			part.BackgroundTransparency = 1
			part.Position = UDim2.fromScale(0.5, 0.5)
			part.Size = UDim2.fromScale(1, 1)
			build(part, shape.parts, k, color, turn, grow)
			part.Parent = parent
			continue
		end
		local w, h, dark = shape.w or 1, shape.h or 1, shape.dark or 0
		local tint = if grow then Theme.Color.Edge else shape.c or shade(color, dark)
		part.Position = UDim2.fromOffset((shape.x or 12) * k, (shape.y or 12) * k)
		part.Size = UDim2.fromOffset((w + 2 * more) * k, (h + 2 * more) * k)
		if grow then
			part:SetAttribute("Outline", true)
		elseif not shape.c then
			part:SetAttribute("Dark", dark)
		end
		-- a small radius on everything: Roblox only smooths the edges of turned frames that have a corner
		local corner = Instance.new("UICorner")
		corner.CornerRadius = if (shape.r or 0) >= 99 then UDim.new(0.5, 0) else UDim.new(0, (math.max(shape.r or 0, 0.3) + more) * k)
		corner.Parent = part
		-- the outline of a small ring closes over its hole, so that one is a filled circle
		if shape.line and w - 2 * (shape.line + more) > 0 then
			local inside = 2 * (shape.line + more)
			part.BackgroundTransparency = 1
			part.Size = UDim2.fromOffset(math.max(w - inside, 0.1) * k, math.max(h - inside, 0.1) * k)
			local stroke = Instance.new("UIStroke")
			stroke.Thickness = (shape.line + 2 * more) * k
			stroke.Color = tint
			stroke.Parent = part
		else
			part.BackgroundColor3 = tint
		end
		if shape.cut then
			local gradient = Instance.new("UIGradient")
			gradient.Rotation = shape.cut
			local long = (w + 2 * more) * (if shape.cut % 90 == 0 then 1 else math.sqrt(2))
			gradient.Transparency = if grow then half(0.5 - more / long) else HALF
			gradient.Parent = part
		elseif not grow and not shape.line and not shape.flat then
			local gradient = Instance.new("UIGradient")
			gradient.Name = "Light"
			gradient.Color = LIGHT
			gradient.Rotation = 90 - turn
			gradient.Parent = part
		end
		part.Parent = parent
	end
end

-- Draws any shapes; `make` does it for those in the list above
function Icons.draw(parent: Instance?, shapes: { Shape }, size: number, color: Color3, props: { [string]: any }?, plain: boolean?): Frame
	local icon = Instance.new("Frame")
	icon.Name = "Icon"
	icon.BackgroundTransparency = 1
	icon.BorderSizePixel = 0
	icon.Size = UDim2.fromOffset(size, size)
	icon:SetAttribute("Turned", "Inside") -- see hideAtEdges in Kit
	for key, value in props or {} do
		(icon :: any)[key] = value
	end
	local k = size / 24
	if not plain then
		build(icon, shapes, k, color, 0, math.max(1.5, 1.3 / k)) -- small icons need a relatively thicker one to show at all
	end
	build(icon, shapes, k, color, 0)
	icon.Parent = parent
	return icon
end

-- An icon of `size` units, square. props: any Frame property (Position, AnchorPoint, LayoutOrder...). plain: without the outline
function Icons.make(parent: Instance?, name: string, size: number, color: Color3, props: { [string]: any }?, plain: boolean?): Frame
	return Icons.draw(parent, SHAPES[name] or SHAPES.Diamond, size, color, props, plain)
end

function Icons.has(name: string): boolean
	return SHAPES[name] ~= nil
end

function Icons.tint(icon: Instance, color: Color3)
	for _, part in icon:GetDescendants() do
		if part:IsA("Frame") then
			local dark = part:GetAttribute("Dark")
			if typeof(dark) == "number" then
				part.BackgroundColor3 = shade(color, dark)
				local stroke = part:FindFirstChildOfClass("UIStroke")
				if stroke then
					stroke.Color = shade(color, dark)
				end
			end
		end
	end
end

-- transparency: 0 solid, 1 invisible
function Icons.fade(icon: Instance, transparency: number)
	for _, part in icon:GetDescendants() do
		if part:IsA("Frame") and part:FindFirstChildOfClass("UICorner") then -- groups have none and stay invisible
			local stroke = part:FindFirstChildOfClass("UIStroke")
			if stroke then
				stroke.Transparency = transparency
			else
				part.BackgroundTransparency = transparency
			end
		end
	end
end

return Icons
