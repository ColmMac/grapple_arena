--!strict
-- The whole table, for as long as the key is held; on a touch screen it opens and closes with a tap. The mouse stays with the fight.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Maid = require(Shared.Util.Maid)
local Intents = require(script.Parent.Parent.Intents)
local State = require(script.Parent.Parent.State)
local Kit = require(script.Parent.Kit)
local Own = require(script.Parent.Own)
local Results = require(script.Parent.Results)
local Root = require(script.Parent.Root)
local Theme = require(script.Parent.Theme)

local Scoreboard = {}

local stage: Frame
local allowed = false
local current: { frame: Frame, maid: Maid.Maid }? = nil

local function hide()
	if current then
		current.maid:clean()
		current.frame:Destroy()
		current = nil
	end
end

local function show()
	hide()
	local canvas = Root.canvas()
	local compact = canvas.compact
	local maid = Maid.new()
	local rows = #State.get("Scoreboard")
	local height = if compact then 68 + rows * 27 else 118 + rows * 43
	-- ten rows need the whole height of a phone, so there it stands beside Roblox's buttons instead of below them
	local left = if compact then canvas.barLeft + 8 else 20
	local width = math.min(canvas.width - left - (if compact then 10 else 20), if compact then 470 else 860)
	local panel = Kit.panel(stage, {
		Name = "Scoreboard",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = if compact then UDim2.new(0, math.max(left + width / 2, canvas.width / 2), 0.5, 0) else UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(width, math.min(height, canvas.height - (if compact then 12 else canvas.barHeight + 20))),
	}, { radius = if compact then 14 else 24 })
	Kit.pad(panel, if compact then 10 else 28, if compact then 8 else 20, if compact then 6 else 18)
	current = { frame = panel, maid = maid }
	local size = if compact then 18 else 32
	Kit.section(panel, "SCOREBOARD", size)
	local top = size * 1.2 + (if compact then 2 else 10)
	local fill = Results.table(panel, compact, { Position = UDim2.fromOffset(0, top), Size = UDim2.new(1, 0, 1, -top) })
	maid:give(State.on("Scoreboard", function(scores)
		fill(scores, Own.id)
	end))
	if canvas.touch then
		-- outside the padding of the panel, so that every spot of it closes it
		local close = Kit.new("TextButton", {
			Name = "Close",
			Text = "",
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			AnchorPoint = panel.AnchorPoint,
			Position = panel.Position,
			Size = panel.Size,
			ZIndex = 5,
		}, stage) :: TextButton
		maid:give(close)
		maid:give(close.Activated:Connect(hide))
	end
	Kit.pop(panel, 0.96, 0.15)
end

-- For the small table of the HUD, which can be tapped
function Scoreboard.open()
	if allowed and not current then
		show()
	end
end

function Scoreboard.setActive(on: boolean)
	allowed = on
	if not on then
		hide()
	end
end

function Scoreboard.init()
	stage = Root.layer("Scoreboard", Theme.Order.Notices + 1) -- asked for by hand, so it covers announcements
	Intents.Scoreboard:Connect(function(on)
		if on and allowed then
			show()
		else
			hide()
		end
	end)
	Root.Changed:Connect(function()
		if current then
			show()
		end
	end)
end

return Scoreboard
