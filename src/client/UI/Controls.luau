--!strict
--[[
	How to play, for the pause menu. The keys here must match InputController; if that module offers a table
	`Help` ({ Keyboard = {{ "Light attack", "Left mouse" }}, Gamepad = ..., Touch = ... }), it is used instead.
]]
local Keys = require(script.Parent.Parent.Keys)
local InputController: any = require(script.Parent.Parent.Controllers.InputController)

local Controls = {}

local DEFAULT: { [string]: { { string } } } = {
	Keyboard = {
		{ "Light attack", "Left mouse" },
		{ "Heavy, hold to charge", "R" },
		{ "Block, tap to parry", "Right mouse" },
		{ "Dash", "Shift" },
		{ "Grapple, hold to swing", "E" },
		{ "Special", "Q" },
		{ "Jump, again in the air", "Space" },
		{ "Slide, hold", "C" },
		{ "Sprint", "Ctrl" },
		{ "Look at your weapon", "F" },
		{ "Scoreboard", "Tab" },
		{ "Menu", "M" },
	},
	Gamepad = {
		{ "Light attack", "RT" },
		{ "Heavy, hold to charge", "RB" },
		{ "Block, tap to parry", "LT" },
		{ "Dash", "B" },
		{ "Grapple, hold to swing", "LB" },
		{ "Special", "Y" },
		{ "Jump, again in the air", "A" },
		{ "Slide, hold", "Right stick, press" },
		{ "Sprint", "Left stick, press" },
		{ "Look at your weapon", "D-pad up" },
		{ "Scoreboard", "D-pad down" },
		{ "Menu", "View" },
	},
	Touch = {
		{ "Move", "Left thumb" },
		{ "Look", "Drag on the right" },
		{ "Light attack", "Tap, or swipe a direction" },
		{ "Heavy", "Hold, swipe, let go" },
		{ "Block, tap to parry", "Shield button" },
		{ "Grapple", "Hold the hook button" },
		{ "Slide", "Hold the slide button" },
		{ "Look at your weapon", "Tap your health" },
		{ "Scoreboard", "Tap the standings" },
	},
}

function Controls.rows(device: string): { { string } }
	local offered = InputController.Help
	local set = if typeof(offered) == "table" then offered[device] else nil
	set = set or DEFAULT[device] or DEFAULT.Keyboard
	if set ~= DEFAULT.Keyboard then
		return set
	end
	local rows = {}
	for i, row in set do
		rows[i] = { row[1], Keys.now(row[2]) }
	end
	return rows
end

Controls.Tips = {
	"Your weapon travels the way you swing. Up launches higher, sideways pushes further.",
	"The lower your health, the further you fly.",
	"Knocked off? Hook the edge or the rock below it, and the rope brings you back up.",
	"On the rope, look at the hook to fly in, look past it to swing round. Jump off for extra speed.",
	"Hold Slide as you land from the rope and the speed goes on. Jump out of it to keep it even longer.",
	"You can jump once more in the air. A new rope gives that jump back.",
	"Speed is power. Hold a heavy attack on the rope and let go as you fly past: the faster you are, the harder it hits.",
	"A fast hit or an elimination gives you the hook back at once.",
	"Hook a fighter to fly to them. If they are stunned or in the air, you pull them in instead.",
	"Your special changes while you are on the rope.",
	"Someone flying at you? Parry, and their own speed throws them back.",
	"Hit someone near the edge and let the drop do the rest.",
}

return Controls
