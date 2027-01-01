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
local menus: Layout.Canvas = canvas -- what the menus are drawn on; differs in a small window of a computer
type Stage = { stage: Frame, scale: UIScale, menu: boolean }
local stages: { Stage } = {}
local probe: ScreenGui
local pending = false

function Root.canvas(): Layout.Canvas
	return canvas
end

function Root.menus(): Layout.Canvas
	return menus
end

local function measure(): (Layout.Canvas, Layout.Canvas)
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
	local touch = State.get("Device") == "Touch"
	return Layout.canvas(size.X, size.Y, touch, barLeft, barHeight), Layout.canvas(size.X, size.Y, touch, barLeft, barHeight, true)
end

local function fit(entry: Stage)
	local scale = if entry.menu then menus.scale else canvas.scale
	entry.scale.Scale = scale
	entry.stage.Size = UDim2.fromScale(1 / scale, 1 / scale) -- the scale brings it back to the whole layer
end

local function refresh()
	pending = false
	local new, newMenus = measure()
	local same = math.abs(new.width - canvas.width) < 1
		and math.abs(new.height - canvas.height) < 1
		and math.abs(new.scale - canvas.scale) < 0.002
		and new.touch == canvas.touch
		and math.abs(new.barLeft - canvas.barLeft) < 1
		and math.abs(new.barHeight - canvas.barHeight) < 1
	if same then
		return
	end
	canvas, menus = new, newMenus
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

-- A new layer; put things into the frame it returns, in units. menu: in those of Root.menus
function Root.layer(name: string, order: number, full: boolean?, menu: boolean?): Frame
	local gui = screenGui(name, order, full == true)
	local stage = Instance.new("Frame")
	stage.Name = "Stage"
	stage.BackgroundTransparency = 1
	stage.BorderSizePixel = 0
	local scale = Instance.new("UIScale")
	scale.Parent = stage
	local entry: Stage = { stage = stage, scale = scale, menu = menu == true }
	table.insert(stages, entry)
	fit(entry)
	stage.Parent = gui
	return stage
end

function Root.init()
	probe = screenGui("Canvas", 0, false)
	canvas, menus = measure()
	probe:GetPropertyChangedSignal("AbsoluteSize"):Connect(changed)
	pcall(function()
		GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(changed)
	end)
	State.on("Device", changed)
end

return Root
