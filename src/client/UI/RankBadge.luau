--!strict
--[[
	The badge of a rank, drawn from frames like the icons. The higher the tier, the richer the shape: Bronze is a plain shield,
	then come a gem, a star, wings, spikes and a crown. The division stands on a plate at the bottom as I, II or III.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Maid = require(Shared.Util.Maid)
local Ranks = require(Shared.Util.Ranks)
local Icons = require(script.Parent.Icons)
local Kit = require(script.Parent.Kit)
local Layout = require(script.Parent.Layout)
local Theme = require(script.Parent.Theme)

local Color = Theme.Color

local RankBadge = {}

type Shapes = { Icons.Shape }
type Look = { rim: Color3, deep: Color3, face: Color3, gem: Color3, light: Color3 }

local rgb = Color3.fromRGB
local LOOKS: { [string]: Look } = {
	Unranked = {
		rim = rgb(138, 152, 180),
		deep = rgb(34, 44, 66),
		face = rgb(52, 66, 96),
		gem = rgb(172, 190, 222),
		light = rgb(255, 255, 255),
	},
	Bronze = {
		rim = rgb(222, 138, 78),
		deep = rgb(104, 50, 24),
		face = rgb(146, 76, 38),
		gem = rgb(255, 178, 112),
		light = rgb(255, 222, 184),
	},
	Silver = {
		rim = rgb(216, 228, 244),
		deep = rgb(70, 88, 120),
		face = rgb(106, 128, 164),
		gem = rgb(230, 240, 255),
		light = rgb(255, 255, 255),
	},
	Gold = {
		rim = rgb(255, 206, 58),
		deep = rgb(150, 74, 6),
		face = rgb(208, 118, 12),
		gem = rgb(255, 230, 96),
		light = rgb(255, 252, 214),
	},
	Platinum = {
		rim = rgb(172, 255, 230),
		deep = rgb(6, 84, 88),
		face = rgb(14, 134, 128),
		gem = rgb(70, 240, 200),
		light = rgb(226, 255, 246),
	},
	Diamond = {
		rim = rgb(176, 226, 255),
		deep = rgb(18, 50, 150),
		face = rgb(30, 92, 216),
		gem = rgb(84, 200, 255),
		light = rgb(232, 250, 255),
	},
	Master = {
		rim = rgb(232, 160, 255),
		deep = rgb(62, 12, 122),
		face = rgb(112, 30, 196),
		gem = rgb(255, 112, 236),
		light = rgb(255, 226, 255),
	},
	Legend = {
		rim = rgb(255, 214, 74),
		deep = rgb(122, 6, 30),
		face = rgb(208, 22, 44),
		gem = rgb(255, 128, 40),
		light = rgb(255, 246, 190),
	},
}

local function add(out: Shapes, ...: Icons.Shape)
	for _, shape in { ... } do
		table.insert(out, shape)
	end
end

-- A shield with its point down, w wide around the middle x = 12, from `top` on
local function shield(out: Shapes, top: number, w: number, color: Color3, flat: boolean?)
	local h = w * 0.56
	add(
		out,
		{ x = 12, y = top + h / 2, w = w, h = h, r = 0.8, c = color, flat = flat },
		{ x = 12, y = top + h, w = w * 0.707, h = w * 0.707, rot = 45, r = 0.5, c = color, flat = flat }
	)
end
-- The same, only its right half: the side in the shade
local function shade(out: Shapes, top: number, w: number, color: Color3)
	local h = w * 0.56
	add(
		out,
		{ x = 12, y = top + h * 0.25, w = w, h = h * 0.5, cut = 0, r = 0.8, c = color },
		{ x = 12, y = top + h, w = w * 0.707, h = w * 0.707, rot = 45, cut = -45, r = 0.5, c = color },
		{ x = 12 + w / 4, y = top + h * 0.66, w = w / 2, h = h * 0.66, r = 0, c = color, flat = true }
	)
end
local function wings(out: Shapes, y: number, count: number, look: Look)
	for i = 1, count do
		local lean, long = 72 - i * 17, 11.5 - i * 1.5
		for _, side in { -1, 1 } do
			add(out, {
				x = 12 + side * (9.2 - i * 0.5),
				y = y + (i - 1) * 3.1,
				w = 3,
				h = long,
				rot = side * lean,
				r = 1.4,
				c = if i % 2 == 1 then look.rim else look.gem,
			})
		end
	end
end
local function gem(out: Shapes, y: number, size: number, look: Look)
	add(
		out,
		{ x = 12, y = y, w = size, h = size, rot = 45, r = 0.6, c = look.gem, flat = true },
		{ x = 12, y = y, w = size, h = size, rot = 45, r = 0.6, cut = -45, c = look.gem:Lerp(look.deep, 0.4) },
		{ x = 12, y = y, w = size * 0.46, h = size * 0.46, rot = 45, r = 0.4, c = look.light, flat = true }
	)
end
local function star(out: Shapes, y: number, size: number, look: Look)
	for i = 0, 4 do -- five narrow points, each made of two bars leaning together
		local turn = i * 72
		local a = math.rad(turn)
		for _, lean in { -15, 15 } do
			local b = math.rad(turn + lean)
			add(out, {
				x = 12 + math.sin(a) * size * 0.5 - math.sin(b) * size * 0.27,
				y = y - math.cos(a) * size * 0.5 + math.cos(b) * size * 0.27,
				w = size * 0.2,
				h = size * 0.5,
				rot = turn + lean,
				r = 0.3,
				c = look.gem,
				flat = true,
			})
		end
	end
	add(out, { x = 12, y = y, w = size * 0.42, h = size * 0.42, r = 99, c = look.light, flat = true })
end
local function crown(out: Shapes, y: number, color: Color3)
	add(
		out,
		{ x = 7.9, y = y, w = 3.6, h = 3.6, rot = 45, r = 0.3, c = color },
		{ x = 12, y = y - 0.8, w = 4.8, h = 4.8, rot = 45, r = 0.3, c = color },
		{ x = 16.1, y = y, w = 3.6, h = 3.6, rot = 45, r = 0.3, c = color },
		{ x = 12, y = y + 1.7, w = 11.6, h = 2.8, r = 0.5, c = color }
	)
end

-- What lies behind the shield, and what stands on it
local BEHIND: { [string]: (Shapes, Look) -> () } = {
	Platinum = function(out, look)
		wings(out, 6.8, 2, look)
	end,
	Diamond = function(out, look)
		add(
			out,
			{ x = 12, y = 10.6, w = 15.4, h = 15.4, rot = 45, r = 0.4, c = look.gem },
			{ x = 4.4, y = 6, w = 4.6, h = 4.6, rot = 45, r = 0.3, c = look.light },
			{ x = 19.6, y = 6, w = 4.6, h = 4.6, rot = 45, r = 0.3, c = look.light }
		)
	end,
	Master = function(out, look)
		wings(out, 6, 3, look)
	end,
	Legend = function(out, look)
		add(out, { x = 12, y = 11.4, w = 15.6, h = 15.6, rot = 45, r = 0.4, c = look.gem })
		wings(out, 6.6, 3, look)
	end,
}
local EMBLEM: { [string]: (Shapes, Look) -> () } = {
	Bronze = function(out, look) -- a chevron
		add(
			out,
			{ x = 9.9, y = 9.6, w = 2.6, h = 7.4, rot = 45, r = 0.5, c = look.gem, flat = true },
			{ x = 14.1, y = 9.6, w = 2.6, h = 7.4, rot = -45, r = 0.5, c = look.gem, flat = true }
		)
	end,
	Silver = function(out, look) -- two
		for _, y in { 8, 12.2 } do
			add(
				out,
				{ x = 9.9, y = y, w = 2.6, h = 7.4, rot = 45, r = 0.5, c = look.gem, flat = true },
				{ x = 14.1, y = y, w = 2.6, h = 7.4, rot = -45, r = 0.5, c = look.gem, flat = true }
			)
		end
	end,
	Gold = function(out, look)
		star(out, 9.6, 11, look)
	end,
	Platinum = function(out, look)
		gem(out, 9.6, 6.6, look)
	end,
	Diamond = function(out, look)
		gem(out, 9.8, 7.6, look)
	end,
	Master = function(out, look)
		star(out, 10.4, 10.4, look)
		crown(out, 2.6, LOOKS.Gold.rim)
	end,
	Legend = function(out, look)
		star(out, 10.6, 11.4, look)
		crown(out, 2.4, look.rim)
	end,
}

local function shapes(rank: Ranks.Rank): Shapes
	local look = LOOKS[rank.tier]
	local out: Shapes = {}
	if BEHIND[rank.tier] then
		BEHIND[rank.tier](out, look)
	end
	local w = if rank.index == 0 or rank.tier == "Bronze" or rank.tier == "Silver" or rank.tier == "Gold" then 17.4 else 14.8
	local top = 2.6
	shield(out, top, w, look.rim)
	shield(out, top + 1.5, w - 3, look.face, true)
	shade(out, top + 1.5, w - 3, look.deep)
	if EMBLEM[rank.tier] then
		EMBLEM[rank.tier](out, look)
	end
	if rank.division > 0 then
		local plate = 5.4 + rank.division * 2.8
		add(
			out,
			{ x = 12, y = 20.3, w = plate, h = 6.4, r = 1.4, c = look.rim },
			{ x = 12, y = 20.3, w = plate - 1.8, h = 4.6, r = 0.8, c = look.deep, flat = true }
		)
		for i = 1, rank.division do
			add(out, { x = 12 + (i - (rank.division + 1) / 2) * 2.8, y = 20.3, w = 1.5, h = 3.4, r = 0.3, c = look.light, flat = true })
		end
	end
	return out
end

-- `size` units, square. props: any Frame property
function RankBadge.make(parent: Instance?, rank: Ranks.Rank, size: number, props: { [string]: any }?): Frame
	local badge = Icons.draw(parent, shapes(rank), size, rank.color, props)
	badge.Name = "RankBadge"
	if rank.index == 0 then
		Kit.heading(badge, "?", size * 0.44, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.42),
			Size = UDim2.fromScale(1, 0.6),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = Color.Text,
		})
	end
	return badge
end

local REVEAL = 3.4 -- seconds

-- A new rank fills the screen for a moment; a tap ends it sooner. calm: without the motion
function RankBadge.reveal(frame: Frame, canvas: Layout.Canvas, title: string, rank: Ranks.Rank, calm: boolean, maid: Maid.Maid)
	local compact = canvas.compact
	local size = if compact then 128 else 260
	local cover = Kit.new("TextButton", {
		Name = "RankReveal",
		Text = "",
		AutoButtonColor = false,
		Selectable = false,
		BackgroundColor3 = Color.Edge,
		BackgroundTransparency = 0.12,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 50,
	}, frame) :: TextButton
	maid:give(cover)
	local middle = UDim2.new(0.5, 0, 0.46, 0)
	Kit.glow(cover, size * 1.9, rank.color, 0.12, { Position = middle })
	local badge = RankBadge.make(cover, rank, size, { AnchorPoint = Vector2.new(0.5, 0.5), Position = middle })
	local function line(text: string, textSize: number, y: number, color: Color3)
		Kit.heading(cover, text, textSize, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 0.46, y),
			Size = UDim2.new(1, -20, 0, math.ceil(textSize * 1.25)),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = color,
		})
	end
	line(title, if compact then 20 else 38, -size * 0.5 - (if compact then 22 else 48), Color.Text)
	line(rank.name:upper(), if compact then 28 else 60, size * 0.5 + (if compact then 24 else 54), rank.color)
	if not calm then
		Kit.pop(badge, 1.7, 0.5)
	end
	Kit.sound("Reward")
	local function close()
		cover:Destroy()
	end
	maid:give(cover.Activated:Connect(close))
	maid:give(task.delay(REVEAL, close))
end

return RankBadge
