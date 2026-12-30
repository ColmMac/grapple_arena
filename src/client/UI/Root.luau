--!strict
--[[
	The canvas every screen is drawn on. Makes the ScreenGuis, keeps their scale right for the window, and tells screens to
	rebuild when the size or the device changes. Screens work in units (see Layout.luau) and never ask for pixels.

	Two kinds of layer: safe ones keep off notches and rounded corners; full ones cover the whole glass (dimming, flashes).
	Neither is pushed down by the Roblox top bar: Layout is told where Roblox's buttons are and works around them.
]]
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Signal = require(ReplicatedStorage:WaitForChild("Shared").Util.Signal)
local State = require(script.Parent.Parent.State)
local Layout = require(script.Parent.Layout)

local Root = {}
Root.Changed = Signal.new() -- (canvas): rebuild now

local canvas: Layout.Canvas = Layout.canvas(1280, 720, false, 0, 0)
local stages: { { stage: Frame, scale: UIScale } } = {}
local probe: ScreenGui
local pending = false

function Root.canvas(): Layout.Canvas
	return canvas
end

local function measure(): Layout.Canvas
	local size = probe.AbsoluteSize
	if size.X < 10 or size.Y < 10 then -- not laid out yet
		local camera = workspace.CurrentCamera
		size = if camera then camera.ViewportSize else Vector2.new(1280, 720)
	end
	local barLeft, barHeight = 0, 0
	local ok, inset = pcall(function()
		return GuiService.TopbarInset
	end)
	if ok and typeof(inset) == "Rect" then
		barLeft, barHeight = inset.Min.X, inset.Max.Y
	end
	return Layout.canvas(size.X, size.Y, State.get("Device") == "Touch", barLeft, barHeight)
end

local function fit(entry: { stage: Frame, scale: UIScale })
	entry.scale.Scale = canvas.scale
	entry.stage.Size = UDim2.fromScale(1 / canvas.scale, 1 / canvas.scale) -- the scale brings it back to the whole layer
end

local function refresh()
	pending = false
	local new = measure()
	local same = math.abs(new.width - canvas.width) < 1
		and math.abs(new.height - canvas.height) < 1
		and math.abs(new.scale - canvas.scale) < 0.002
		and new.touch == canvas.touch
		and math.abs(new.barLeft - canvas.barLeft) < 1
		and math.abs(new.barHeight - canvas.barHeight) < 1
	if same then
		return
	end
	canvas = new
	for _, entry in stages do
		fit(entry)
	end
	Root.Changed:Fire(canvas)
end

-- Dragging a window edge changes the size every frame; rebuilding waits until it rests
local function changed()
	if not pending then
		pending = true
		task.delay(0.15, refresh)
	end
end

local function screenGui(name: string, order: number, full: boolean): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.DisplayOrder = order
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = if full then Enum.ScreenInsets.None else Enum.ScreenInsets.DeviceSafeInsets
	gui.ClipToDeviceSafeArea = not full
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	return gui
end

-- A new layer; put things into the frame it returns, in units
function Root.layer(name: string, order: number, full: boolean?): Frame
	local gui = screenGui(name, order, full == true)
	local stage = Instance.new("Frame")
	stage.Name = "Stage"
	stage.BackgroundTransparency = 1
	stage.BorderSizePixel = 0
	local scale = Instance.new("UIScale")
	scale.Parent = stage
	local entry = { stage = stage, scale = scale }
	table.insert(stages, entry)
	fit(entry)
	stage.Parent = gui
	return stage
end

-- For a layer that has been destroyed
function Root.forget(stage: Frame)
	for i, entry in stages do
		if entry.stage == stage then
			table.remove(stages, i)
			return
		end
	end
end

function Root.init()
	probe = screenGui("Canvas", 0, false)
	canvas = measure()
	probe:GetPropertyChangedSignal("AbsoluteSize"):Connect(changed)
	pcall(function()
		GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(changed)
	end)
	State.on("Device", changed)
end

return Root
