--!strict
--[[
	How to play, for the pause menu. The keys here must match InputController; if that module offers a table
	`Help` ({ Keyboard = {{ "Light attack", "Left mouse" }}, Gamepad = ..., Touch = ... }), it is used instead.
]]
local InputController: any = require(script.Parent.Parent.Controllers.InputController)

local Controls = {}

local DEFAULT: { [string]: { { string } } } = {
	Keyboard = {
		{ "Light attack", "Left mouse" },
		{ "Heavy, hold to charge", "Right mouse" },
		{ "Block, tap to parry", "F" },
		{ "Dash", "Q" },
		{ "Special", "E" },
		{ "Jump", "Space" },
		{ "Scoreboard", "Tab" },
		{ "Menu", "M" },
	},
	Gamepad = {
		{ "Light attack", "RT" },
		{ "Heavy, hold to charge", "RB" },
		{ "Block, tap to parry", "LT" },
		{ "Dash", "B" },
		{ "Special", "Y" },
		{ "Jump", "A" },
		{ "Scoreboard", "D-pad up" },
		{ "Menu", "View" },
	},
	Touch = {
		{ "Move", "Left stick" },
		{ "Light attack", "Swipe the attack button" },
		{ "Heavy", "Hold, then let go" },
		{ "Block, tap to parry", "Shield button" },
		{ "Dash and special", "Their own buttons" },
		{ "Look", "Drag the screen" },
	},
}

function Controls.rows(device: string): { { string } }
	local offered = InputController.Help
	local set = if typeof(offered) == "table" then offered[device] else nil
	return set or DEFAULT[device] or DEFAULT.Keyboard
end

Controls.Tips = {
	"Your weapon travels the way you swing. Up launches higher, sideways pushes further.",
	"The lower your health, the further you fly.",
	"Hit someone near the edge and let the drop do the rest.",
}

return Controls
