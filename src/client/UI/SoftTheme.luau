--!strict
--[[
	The look of the menus: near-black over the darkened city, warm white words, and one amber that is used sparingly: for the button that
	goes on, for progress, and under what is chosen. The display of the match has its own (Theme.luau). Both have the same names, so a
	screen changes its look with its requires.
]]
local Theme = require(script.Parent.Theme)

local SoftTheme = {}

local rgb = Color3.fromRGB
SoftTheme.Color = {
	Edge = rgb(11, 14, 17),
	Ink = rgb(11, 14, 17),
	Surface = rgb(17, 21, 25),
	Raised = rgb(36, 41, 46),
	Bright = rgb(48, 53, 58), -- what is not filled yet
	Line = rgb(104, 109, 113),
	Text = rgb(236, 231, 220),
	Muted = rgb(163, 166, 166),
	Faint = rgb(112, 116, 118),
	Gold = rgb(242, 169, 59),
	GoldDeep = rgb(242, 169, 59),
	Good = rgb(134, 196, 112),
	Bad = rgb(232, 90, 76),
	Info = rgb(64, 186, 240),
	Guard = rgb(64, 186, 240),
	White = Color3.new(1, 1, 1),
	Black = Color3.new(0, 0, 0),
}

local function flat(color: Color3): Theme.Paint
	return { top = color, bottom = color, lip = color, line = color }
end
-- Rows of a table
SoftTheme.Paint = {
	Dark = flat(rgb(20, 24, 28)),
	Cyan = flat(rgb(58, 61, 63)), -- your own
} :: { [string]: Theme.Paint }

-- Roblox's own two families. Every weight of them lies on every device.
local SANS, WIDE = "rbxasset://fonts/families/BuilderSans.json", "rbxasset://fonts/families/BuilderExtended.json"
SoftTheme.Font = {
	Title = Font.new(WIDE, Enum.FontWeight.Bold), -- names of pages and things, in capitals: SoftKit.title
	Display = Font.new(SANS, Enum.FontWeight.Bold),
	Body = Font.new(SANS, Enum.FontWeight.Medium),
	Strong = Font.new(SANS, Enum.FontWeight.Bold),
}

SoftTheme.Time = Theme.Time
SoftTheme.Order = Theme.Order
SoftTheme.calm = Theme.calm

return SoftTheme
