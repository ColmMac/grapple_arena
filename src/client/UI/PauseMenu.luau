--!strict
-- The small menu during a match: back to the fight, another weapon, settings, controls, leave. The match does not stop for it.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Maid = require(Shared.Util.Maid)
local Net = require(Shared.Net)
local State = require(script.Parent.Parent.State)
local Controls = require(script.Parent.Controls)
local Kit = require(script.Parent.SoftKit)
local Layout = require(script.Parent.Layout)
local Parts = require(script.Parent.Parts)
local Router = require(script.Parent.Router)
local Theme = require(script.Parent.SoftTheme)
local Tutorial = require(script.Parent.Tutorial)

local Color = Theme.Color

local PauseMenu = {}

function PauseMenu.build(frame: Frame, canvas: Layout.Canvas, _maid: Maid.Maid): GuiObject?
	local compact = canvas.compact
	local width = if compact then 300 else 400
	local height = if compact then math.max(canvas.target, 46) else 56
	local gap = if compact then 4 else 6
	local pad = if compact then 14 else 28
	local note = if compact then 24 else 38
	local window = Kit.window(frame, {
		Name = "Pause",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
	}, { title = "Menu", pad = pad, onClose = Router.closePages })
	local panel = window.body
	Kit.text(panel, "The match goes on while this is open", if compact then 13 else 18, { TextColor3 = Color.Muted })
	local first: GuiObject? = nil
	local sure = false
	local entries = {
		{ text = "Back to the fight", style = "Primary", press = Router.closePages },
		{
			text = "Settings",
			press = function()
				Router.push("Settings")
			end,
		},
		{
			text = "Controls",
			press = function()
				Router.push("Controls")
			end,
		},
		{ text = if Tutorial.on() then "Skip tutorial" else "Leave match", press = nil },
	}
	if not Tutorial.on() then -- its lessons go through with the weapon they began with
		table.insert(entries, 2, {
			text = "Change weapon",
			press = function()
				Router.push("ChangeWeapon")
			end,
		})
	end
	window.root.Size = UDim2.fromOffset(width, window.extra + note + #entries * height + (#entries - 1) * gap)
	for i, entry in entries do
		local button: Kit.Button
		button = Kit.button(panel, {
			text = entry.text,
			style = (entry.style or "Secondary") :: any,
			align = "Left",
			textSize = if compact then 17 else 22,
			onActivate = entry.press or function()
				if sure then
					Net.send("LeaveMatch")
					Router.closePages()
				else -- leaving gives up the place in the table, so it takes two presses
					sure = true
					button.setStyle("Danger")
					button.setText(if Tutorial.on() then "Press again to skip" else "Press again to leave")
				end
			end,
			props = {
				Position = UDim2.fromOffset(0, note + (i - 1) * (height + gap)),
				Size = UDim2.new(1, 0, 0, height),
			},
		})
		first = first or button.root
	end
	return first
end

function PauseMenu.buildControls(frame: Frame, canvas: Layout.Canvas, _maid: Maid.Maid): GuiObject?
	local compact = canvas.compact
	local body, back = Parts.page(frame, canvas, "Controls")
	local size = if compact then 14 else 19
	local width = math.min(Parts.pageWidth(canvas), 900)
	local list = Kit.scroll(body, 0, { Position = UDim2.fromOffset(-3, -3), Size = UDim2.new(0, width + 15, 1, 3) })
	local rows = Controls.rows(State.get("Device"))
	for i, row in rows do
		local line = Kit.frame(list, { Size = UDim2.new(1, 0, 0, math.floor(size * 2.1)), LayoutOrder = i })
		Kit.line(line)
		Kit.text(line, row[1], size, { Size = UDim2.fromScale(0.5, 1) })
		Kit.heading(line, row[2], size, { Position = UDim2.fromScale(0.5, 0), Size = UDim2.fromScale(0.5, 1) })
	end
	Kit.heading(list, "Good to know", if compact then 16 else 23, {
		Size = UDim2.new(1, 0, 0, if compact then 38 else 60),
		TextYAlignment = Enum.TextYAlignment.Center,
		LayoutOrder = 100,
	})
	for i, tip in Controls.Tips do
		local box = Kit.frame(list, { Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 100 + i })
		Kit.pad(box, 0, 0, 0, math.floor(size * 0.5))
		Kit.text(box, tip, size, {
			Size = UDim2.fromScale(1, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			TextWrapped = true,
			TextColor3 = Color.Text:Lerp(Color.Muted, 0.35),
		})
	end
	return back.root
end

return PauseMenu
