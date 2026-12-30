--!strict
-- The small menu during a match: back to the fight, settings, controls, leave. The match does not stop for it.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Maid = require(Shared.Util.Maid)
local Net = require(Shared.Net)
local State = require(script.Parent.Parent.State)
local Controls = require(script.Parent.Controls)
local Kit = require(script.Parent.Kit)
local Layout = require(script.Parent.Layout)
local Parts = require(script.Parent.Parts)
local Router = require(script.Parent.Router)
local Theme = require(script.Parent.Theme)

local Color = Theme.Color

local PauseMenu = {}

function PauseMenu.build(frame: Frame, canvas: Layout.Canvas, _maid: Maid.Maid): GuiObject?
	local compact = canvas.compact
	local width = if compact then 300 else 420
	local height = if compact then math.max(canvas.target, 48) else 62
	local gap = if compact then 7 else 12
	local head = if compact then 46 else 84
	local pad = if compact then 14 else 28
	local panel = Kit.panel(frame, {
		Name = "Pause",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, if compact then 8 else 0),
		Size = UDim2.fromOffset(width, head + 4 * height + 3 * gap + 2 * pad),
	}, { radius = if compact then 18 else 26 })
	Kit.pad(panel, pad)
	Kit.heading(panel, "MENU", if compact then 22 else 34, { TextXAlignment = Enum.TextXAlignment.Center })
	Kit.text(panel, "The match goes on while this is open", if compact then 13 else 17, {
		Position = UDim2.fromOffset(0, if compact then 25 else 42),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = Color.Muted,
	})
	local first: GuiObject? = nil
	local sure = false
	local entries = {
		{ text = "BACK TO THE FIGHT", style = "Primary", press = Router.closePages },
		{
			text = "SETTINGS",
			style = "Secondary",
			press = function()
				Router.push("Settings")
			end,
		},
		{
			text = "CONTROLS",
			style = "Secondary",
			press = function()
				Router.push("Controls")
			end,
		},
		{ text = "LEAVE MATCH", style = "Danger", press = nil },
	}
	for i, entry in entries do
		local button: Kit.Button
		button = Kit.button(panel, {
			text = entry.text,
			style = entry.style :: any,
			textSize = if compact then 19 else 26,
			onActivate = entry.press or function()
				if sure then
					Net.send("LeaveMatch")
					Router.closePages()
				else -- leaving gives up the place in the table, so it takes two presses
					sure = true
					button.setText("PRESS AGAIN TO LEAVE")
				end
			end,
			props = {
				Position = UDim2.fromOffset(0, head + (i - 1) * (height + gap)),
				Size = UDim2.new(1, 0, 0, height),
			},
		})
		first = first or button.root
	end
	return first
end

function PauseMenu.buildControls(frame: Frame, canvas: Layout.Canvas, _maid: Maid.Maid): GuiObject?
	local compact = canvas.compact
	local body, back = Parts.page(frame, canvas, "CONTROLS")
	local size = if compact then 15 else 20
	local width = math.min(canvas.width - 28, 980)
	local column = Kit.panel(body, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.new(0, width, 1, 0),
	}, { radius = if compact then 14 else 22 })
	Kit.pad(column, if compact then 12 else 28, if compact then 8 else 24, if compact then 6 else 20)
	local list = Kit.scroll(column, if compact then 5 else 10)
	local rows = Controls.rows(State.get("Device"))
	for i, row in rows do
		local line = Kit.frame(list, { Size = UDim2.new(1, 0, 0, size * 1.75), LayoutOrder = i })
		Kit.text(line, row[1], size, { Size = UDim2.fromScale(0.5, 1), TextColor3 = Color.Muted })
		local key = Kit.heading(line, row[2], size, {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(0, size * 1.6),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundColor3 = Color.Ink,
			BackgroundTransparency = 0.3,
		})
		Kit.pad(key, size * 0.6, 0)
		Kit.blade(key, size * 0.4)
		Kit.stroke(key, Color.Line, 1.5, 0.3)
	end
	Kit.section(list, "GOOD TO KNOW", if compact then 17 else 24, { LayoutOrder = 100 })
	for i, tip in Controls.Tips do
		Kit.text(list, tip, size, {
			Size = UDim2.fromScale(1, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			TextWrapped = true,
			LayoutOrder = 100 + i,
		})
	end
	return back.root
end

return PauseMenu
