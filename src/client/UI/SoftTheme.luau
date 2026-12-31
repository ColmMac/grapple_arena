--!strict
--[[
	The look of the menus: calm and rounded, dark and see-through so that the city stays visible, one warm colour for what goes on.
	The display of the match has its own (Theme.luau). Both have the same names, so a screen changes its look with its requires.
]]
local Theme = require(script.Parent.Theme)

local SoftTheme = {}

local rgb = Color3.fromRGB
SoftTheme.Color = {
	Edge = rgb(14, 20, 26),
	Ink = rgb(14, 20, 26),
	Surface = rgb(26, 35, 45),
	Raised = rgb(42, 55, 69),
	Bright = rgb(58, 74, 91),
	Line = rgb(80, 97, 111),
	Text = rgb(245, 240, 230),
	Muted = rgb(169, 182, 194),
	Faint = rgb(124, 138, 151),
	Gold = rgb(255, 182, 64),
	GoldDeep = rgb(255, 182, 64),
	Good = rgb(111, 212, 95),
	Bad = rgb(255, 91, 80),
	Info = rgb(111, 208, 255),
	Guard = rgb(111, 208, 255),
	White = Color3.new(1, 1, 1),
	Black = Color3.new(0, 0, 0),
}

local function flat(color: Color3): Theme.Paint
	return { top = color, bottom = color, lip = color, line = color }
end
-- Rows of a table, and whatever else is filled
SoftTheme.Paint = {
	Dark = flat(rgb(30, 40, 51)),
	Cyan = flat(rgb(62, 82, 102)), -- your own
} :: { [string]: Theme.Paint }

-- Only Regular lies on every device; the heavier ones are loaded from Roblox (SoftKit.preload)
local FAMILY = "rbxasset://fonts/families/Nunito.json"
SoftTheme.Font = {
	Display = Font.new(FAMILY, Enum.FontWeight.Heavy),
	Body = Font.new(FAMILY, Enum.FontWeight.Bold),
	Strong = Font.new(FAMILY, Enum.FontWeight.ExtraBold),
}

SoftTheme.Time = Theme.Time
SoftTheme.Order = Theme.Order
SoftTheme.calm = Theme.calm

return SoftTheme
