--!strict
--[[
	The look of the interface: late afternoon over a floating island. Deep indigo and plum surfaces, gold for whatever
	matters most, cream text, and each weapon's own colour. Colours, fonts and timings live here and nowhere else.
]]
local GuiService = game:GetService("GuiService")
local State = require(script.Parent.Parent.State)

local Theme = {}

Theme.Color = {
	Ink = Color3.fromRGB(17, 11, 32), -- behind everything
	Surface = Color3.fromRGB(33, 23, 58),
	Raised = Color3.fromRGB(49, 35, 84),
	Bright = Color3.fromRGB(70, 51, 116), -- hover
	Plum = Color3.fromRGB(86, 42, 92),
	Line = Color3.fromRGB(98, 78, 146),
	Gold = Color3.fromRGB(255, 200, 87),
	GoldDeep = Color3.fromRGB(226, 137, 45),
	Cream = Color3.fromRGB(255, 244, 224),
	Muted = Color3.fromRGB(190, 175, 220),
	Faint = Color3.fromRGB(140, 122, 178),
	Good = Color3.fromRGB(122, 226, 140),
	Bad = Color3.fromRGB(255, 96, 92),
	Info = Color3.fromRGB(132, 190, 255),
	Guard = Color3.fromRGB(150, 205, 255),
	OnGold = Color3.fromRGB(48, 24, 22), -- text on gold
	White = Color3.new(1, 1, 1),
	Black = Color3.new(0, 0, 0),
}

-- Both families come with Roblox, in these weights, so nothing is downloaded
local DISPLAY, TEXT = "rbxasset://fonts/families/Oswald.json", "rbxasset://fonts/families/BuilderSans.json"
Theme.Font = {
	Display = Font.new(DISPLAY, Enum.FontWeight.Bold), -- headings, numbers, buttons: condensed and heavy
	Light = Font.new(DISPLAY, Enum.FontWeight.Regular),
	Body = Font.new(TEXT, Enum.FontWeight.Medium),
	Strong = Font.new(TEXT, Enum.FontWeight.Bold),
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

function Theme.mix(a: Color3, b: Color3, k: number): Color3
	return a:Lerp(b, k)
end

return Theme
