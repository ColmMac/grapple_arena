--!strict
--[[
	The look of the interface: a bright arcade game. Navy windows with thick black outlines, glossy buttons in loud colours,
	heavy white letters with a dark edge. Colours, fonts and timings live here and nowhere else.
]]
local GuiService = game:GetService("GuiService")
local State = require(script.Parent.Parent.State)

local Theme = {}

local rgb = Color3.fromRGB
Theme.Color = {
	Edge = rgb(6, 9, 18), -- the outline round everything
	Ink = rgb(11, 16, 29), -- wells: whatever lies deeper than its window
	Surface = rgb(22, 31, 51),
	Raised = rgb(36, 50, 80),
	Bright = rgb(56, 77, 120),
	Line = rgb(74, 98, 146),
	Text = rgb(255, 255, 255),
	Muted = rgb(172, 190, 222),
	Faint = rgb(120, 139, 176),
	Gold = rgb(255, 204, 41),
	GoldDeep = rgb(255, 138, 22),
	Good = rgb(70, 232, 62),
	Bad = rgb(255, 66, 70),
	Info = rgb(56, 200, 255),
	Guard = rgb(92, 190, 255),
	White = Color3.new(1, 1, 1),
	Black = Color3.new(0, 0, 0),
}

-- What glossy things are painted with: light at the top, full at the bottom, the lip under it, the bright line inside the outline
export type Paint = { top: Color3, bottom: Color3, lip: Color3, line: Color3 }
Theme.Paint = {
	Green = { top = rgb(96, 246, 74), bottom = rgb(26, 190, 24), lip = rgb(12, 118, 18), line = rgb(176, 255, 150) },
	Red = { top = rgb(255, 96, 92), bottom = rgb(226, 26, 40), lip = rgb(140, 10, 26), line = rgb(255, 172, 164) },
	Blue = { top = rgb(84, 142, 255), bottom = rgb(34, 72, 230), lip = rgb(18, 38, 142), line = rgb(164, 200, 255) },
	Cyan = { top = rgb(92, 224, 255), bottom = rgb(12, 152, 222), lip = rgb(6, 92, 146), line = rgb(188, 244, 255) },
	Purple = { top = rgb(206, 104, 255), bottom = rgb(134, 36, 226), lip = rgb(78, 16, 142), line = rgb(236, 186, 255) },
	Gold = { top = rgb(255, 222, 70), bottom = rgb(255, 158, 16), lip = rgb(168, 88, 6), line = rgb(255, 244, 176) },
	Orange = { top = rgb(255, 172, 66), bottom = rgb(246, 104, 14), lip = rgb(152, 54, 4), line = rgb(255, 220, 164) },
	Pink = { top = rgb(255, 124, 206), bottom = rgb(232, 36, 150), lip = rgb(142, 14, 92), line = rgb(255, 200, 236) },
	Navy = { top = rgb(54, 74, 116), bottom = rgb(34, 47, 76), lip = rgb(18, 26, 44), line = rgb(92, 118, 170) },
	Dark = { top = rgb(34, 46, 74), bottom = rgb(23, 32, 53), lip = rgb(13, 19, 33), line = rgb(58, 77, 116) },
	Slate = { top = rgb(128, 158, 184), bottom = rgb(78, 104, 132), lip = rgb(42, 60, 80), line = rgb(196, 218, 236) },
} :: { [string]: Paint }

-- A paint of any colour, for weapons and whatever else brings its own
function Theme.paint(color: Color3): Paint
	return {
		top = color:Lerp(Color3.new(1, 1, 1), 0.12),
		bottom = color:Lerp(Theme.Color.Edge, 0.3),
		lip = color:Lerp(Theme.Color.Edge, 0.62),
		line = color:Lerp(Color3.new(1, 1, 1), 0.55),
	}
end

-- One family that comes with Roblox, in weights that lie on every device, so nothing is downloaded
local FAMILY = "rbxasset://fonts/families/Montserrat.json"
Theme.Font = {
	Display = Font.new(FAMILY, Enum.FontWeight.Heavy), -- headings, numbers, buttons
	Body = Font.new(FAMILY, Enum.FontWeight.Medium),
	Strong = Font.new(FAMILY, Enum.FontWeight.Bold),
}

Theme.Time = { Quick = 0.12, Normal = 0.2, Slow = 0.3 }

-- Drawing order of the layers
-- (Touch: the buttons for thumbs; TouchEdit: the same while the player moves them about, above everything)
Theme.Order = { Backdrop = 5, Touch = 5, Hud = 10, Screens = 20, Notices = 30, TouchEdit = 40 }

-- Fewer moving things: the player's own setting, or the one of their device
function Theme.calm(): boolean
	local reduced = State.setting("ReducedEffects") == true
	if not reduced then
		local ok, value = pcall(function()
			return GuiService.ReducedMotionEnabled
		end)
		reduced = ok and value == true
	end
	return reduced
end

return Theme
