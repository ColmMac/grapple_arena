--!strict
--[[
	Asks once, the first time somebody comes into the game, how good it should look. It lies over the home screen, so the city behind
	it is there to judge by. Until they answer everything is as on High. The answer is the setting QualityAsked, which is saved like any
	other; whoever goes back without choosing (B on a gamepad) is asked again the next time they join.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Maid = require(Shared.Util.Maid)
local Place = require(Shared.Place)
local Quality = require(script.Parent.Parent.Quality)
local State = require(script.Parent.Parent.State)
local Kit = require(script.Parent.SoftKit)
local Layout = require(script.Parent.Layout)
local Router = require(script.Parent.Router)
local Settings = require(script.Parent.Settings)
local Theme = require(script.Parent.SoftTheme)

local FirstQuality = {}

local CHOICES = {
	{ id = "High", style = "Primary", note = "The full look" },
	{ id = "Medium", style = "Secondary", note = "Less glow, fewer lamps" },
	{ id = "Low", style = "Secondary", note = "The fastest, for older devices" },
}
local offered = false -- in this session

local function choose(id: string)
	local values = table.clone(Quality.Presets[id])
	values.QualityAsked = true
	Settings.changeAll(values)
	Settings.save()
	Router.back()
end

function FirstQuality.build(frame: Frame, canvas: Layout.Canvas, _maid: Maid.Maid): GuiObject?
	local compact = canvas.compact
	local width = if compact then 400 else 560
	local height = if compact then math.max(canvas.target, 46) else 56
	local gap = if compact then 4 else 6
	local line = if compact then 24 else 40
	local buttonWidth = if compact then 130 else 180
	local window = Kit.window(frame, {
		Name = "FirstQuality",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
	}, { title = "Graphics", pad = if compact then 14 else 28 })
	window.root.Size = UDim2.fromOffset(width, window.extra + 2 * line + #CHOICES * (height + gap))
	local panel = window.body
	Kit.text(panel, "How should the game look on this device?", if compact then 15 else 20, {
		Size = UDim2.new(1, 0, 0, line - 4),
	})
	local first: GuiObject? = nil
	for i, choice in CHOICES do
		local y = line + (i - 1) * (height + gap)
		local button = Kit.button(panel, {
			text = choice.id,
			style = choice.style :: any,
			textSize = if compact then 17 else 22,
			onActivate = function()
				choose(choice.id)
			end,
			props = { Name = choice.id, Position = UDim2.fromOffset(0, y), Size = UDim2.fromOffset(buttonWidth, height) },
		})
		first = first or button.root
		Kit.text(panel, choice.note, if compact then 14 else 19, {
			Position = UDim2.fromOffset(buttonWidth + 16, y),
			Size = UDim2.new(1, -buttonWidth - 16, 0, height),
			TextYAlignment = Enum.TextYAlignment.Center,
		})
	end
	Kit.text(panel, "You can change this at any time in Settings > Performance", if compact then 13 else 17, {
		Position = UDim2.new(0, 0, 1, -line + 8),
		Size = UDim2.new(1, 0, 0, line - 8),
		TextColor3 = Theme.Color.Muted,
		TextYAlignment = Enum.TextYAlignment.Center,
	})
	return first
end

-- Only over the bare home screen, and only when the save has said that they were never asked
local function offer()
	if offered or Router.top() ~= "Home" or not State.get("Profile") or State.setting("QualityAsked") == true then
		return
	end
	if Place.isDuel() or Place.isTutorial() then
		return -- they came from a server that has asked, and whose save may not be here yet
	end
	offered = true
	Router.push("FirstQuality")
end

function FirstQuality.start()
	State.on("Profile", offer)
	Router.Changed:Connect(function()
		task.defer(offer) -- the router is still busy with the screen it just built
	end)
end

return FirstQuality
