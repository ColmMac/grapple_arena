--!strict
--[[
	Settings. A change works at once (State.Settings) and is sent to the server a moment after the last one.
	The rows are data: to add a setting, add its default to State.DefaultSettings and a row here.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Maid = require(Shared.Util.Maid)
local Net = require(Shared.Net)
local State = require(script.Parent.Parent.State)
local TouchController = require(script.Parent.Parent.Controllers.TouchController)
local Format = require(script.Parent.Format)
local Kit = require(script.Parent.Kit)
local Layout = require(script.Parent.Layout)
local Parts = require(script.Parent.Parts)
local Root = require(script.Parent.Root)
local Router = require(script.Parent.Router)
local Theme = require(script.Parent.Theme)

local Color = Theme.Color

local Settings = {}

local SAVE_AFTER = 1 -- seconds of quiet
local unsaved: { [string]: any }? = nil -- settings the server does not have yet
local saveThread: thread? = nil
local tab = "Controls"

local function save()
	if saveThread and saveThread ~= coroutine.running() then
		task.cancel(saveThread)
	end
	saveThread = nil
	if unsaved then
		unsaved = nil
		Net.send("SaveSettings", State.get("Settings"))
	end
end
Settings.save = save

function Settings.change(name: string, value: any)
	local new = table.clone(State.get("Settings"))
	new[name] = value
	unsaved = new
	State.set("Settings", new)
	if saveThread then
		task.cancel(saveThread)
	end
	saveThread = task.delay(SAVE_AFTER, function()
		saveThread = nil
		save()
	end)
end

type Row = {
	name: string,
	text: string,
	note: string?,
	kind: "Slider" | "Toggle" | "Choice" | "Button",
	min: number?,
	max: number?,
	step: number?,
	format: ((number) -> string)?,
	items: { { id: string, text: string } }?,
	press: (() -> ())?,
	touch: boolean?, -- only where there is a touch screen
}

local function times(value: number): string
	return string.format("%.2f", value)
end

local TABS: { { id: string, text: string, rows: { Row } } } = {
	{
		id = "Controls",
		text = "Controls",
		rows = {
			{ name = "Sensitivity", text = "Mouse sensitivity", kind = "Slider", min = 0.1, max = 3, step = 0.05, format = times },
			{
				name = "TouchSensitivity",
				text = "Touch sensitivity",
				kind = "Slider",
				min = 0.1,
				max = 3,
				step = 0.05,
				format = times,
				touch = true,
			},
			{ name = "InvertY", text = "Invert up and down", kind = "Toggle" },
			{ name = "AutoSprint", text = "Auto sprint", note = "Start sprinting after running for a moment", kind = "Toggle" },
			{
				name = "SwingMode",
				text = "Swing direction follows",
				note = "What decides the way your weapon travels",
				kind = "Choice",
				items = { { id = "Mouse", text = "Aim" }, { id = "Movement", text = "Movement" } },
			},
		},
	},
	{
		id = "Camera",
		text = "Camera",
		rows = {
			{ name = "FieldOfView", text = "Field of view", kind = "Slider", min = 55, max = 100, step = 1, format = Format.number },
			{ name = "CameraShake", text = "Camera shake", kind = "Slider", min = 0, max = 1, step = 0.05, format = Format.percent },
		},
	},
	{
		id = "Sound",
		text = "Sound",
		rows = {
			{ name = "MasterVolume", text = "Everything", kind = "Slider", min = 0, max = 1, step = 0.05, format = Format.percent },
			{ name = "EffectsVolume", text = "Fighting", kind = "Slider", min = 0, max = 1, step = 0.05, format = Format.percent },
			{ name = "MusicVolume", text = "Music", kind = "Slider", min = 0, max = 1, step = 0.05, format = Format.percent },
			{ name = "InterfaceVolume", text = "Menus", kind = "Slider", min = 0, max = 1, step = 0.05, format = Format.percent },
		},
	},
	{
		id = "Display",
		text = "Display",
		rows = {
			{ name = "DamageNumbers", text = "Damage numbers", kind = "Toggle" },
			{ name = "ReducedEffects", text = "Reduced effects", note = "Less movement and fewer particles", kind = "Toggle" },
		},
	},
	{
		id = "Touch",
		text = "Touch",
		rows = {
			{
				name = "TouchScale",
				text = "Button size",
				kind = "Slider",
				min = 0.7,
				max = 1.5,
				step = 0.05,
				format = Format.percent,
				touch = true,
			},
			{
				name = "TouchOpacity",
				text = "Button visibility",
				kind = "Slider",
				min = 0.2,
				max = 1,
				step = 0.05,
				format = Format.percent,
				touch = true,
			},
			{
				name = "Layout",
				text = "Button positions",
				note = "Drag the buttons to where your thumbs are",
				kind = "Button",
				touch = true,
				press = function()
					Settings.editTouch()
				end,
			},
		},
	},
}

-- Hides the menus, lets the buttons be dragged, and shows a bar with Reset and Done
local editing = false
function Settings.editTouch()
	if editing then
		return
	end
	editing = true
	Router.hold(true)
	local layer = Root.layer("TouchLayout", Theme.Order.Curtain)
	local maid = Maid.new()
	maid:give(layer.Parent)
	local function finish()
		if not editing then
			return
		end
		editing = false
		maid:clean()
		Root.forget(layer)
		TouchController.editLayout(false)
		-- the layout was written by TouchController; make sure it reaches the server
		Settings.change("TouchLayout", State.setting("TouchLayout"))
		Router.hold(false)
	end
	local bar: Frame? = nil
	local function draw()
		if bar then
			bar:Destroy()
		end
		local canvas = Root.canvas()
		local compact = canvas.compact
		local height = if compact then math.max(canvas.target, 44) else 64
		local new = Kit.panel(layer, {
			Name = "EditBar",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, math.max(canvas.barHeight, 10) + 4),
			Size = UDim2.fromOffset(if compact then 430 else 640, height + 16),
		})
		bar = new
		Kit.pad(new, 14, 8)
		Kit.text(
			new,
			"Drag the buttons to where you want them",
			if compact then 14 else 20,
			{ Size = UDim2.new(1, if compact then -196 else -290, 1, 0), TextWrapped = true }
		)
		local width = if compact then 90 else 134
		Kit.button(new, {
			text = "RESET",
			style = "Secondary",
			textSize = if compact then 17 else 22,
			onActivate = function()
				Settings.change("TouchLayout", {})
			end,
			props = {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -width - 8, 0.5, 0),
				Size = UDim2.fromOffset(width, height),
			},
		})
		Kit.button(new, {
			text = "DONE",
			style = "Primary",
			textSize = if compact then 17 else 22,
			sound = "UIConfirm",
			onActivate = finish,
			props = { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5), Size = UDim2.fromOffset(width, height) },
		})
	end
	draw()
	maid:give(Root.Changed:Connect(draw))
	-- the match may move on while the buttons are being placed
	maid:give(Router.Changed:Connect(function()
		if not Router.isHeld() then
			finish()
		end
	end))
	TouchController.editLayout(true)
end

function Settings.build(frame: Frame, canvas: Layout.Canvas, maid: Maid.Maid): GuiObject?
	local compact = canvas.compact
	local body, back, right = Parts.page(frame, canvas, "SETTINGS")
	local hasTouch = UserInputService.TouchEnabled
	local tabs = {}
	for _, entry in TABS do
		if entry.id ~= "Touch" or hasTouch then
			table.insert(tabs, { id = entry.id, text = entry.text })
		end
	end
	if not hasTouch and tab == "Touch" then
		tab = "Controls"
	end
	local tabHeight = if compact then canvas.target else math.max(canvas.target, 52)
	local width = math.min(canvas.width - 28, 860)
	local column =
		Kit.frame(body, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromScale(0.5, 0), Size = UDim2.new(0, width, 1, 0) })
	local panel = Kit.panel(column, {
		Name = "Rows",
		Position = UDim2.fromOffset(0, tabHeight + 8),
		Size = UDim2.new(1, 0, 1, -tabHeight - 8),
	}, { radius = if compact then 14 else 22 })
	Kit.pad(panel, if compact then 12 else 28, if compact then 6 else 18, if compact then 6 else 16)

	local setters: { [string]: (any) -> () } = {}
	local size = if compact then 15 else 20
	local controlWidth = if compact then math.min(290, width * 0.48) else 400
	local function show()
		local old = panel:FindFirstChild("List")
		if old then
			old:Destroy()
		end
		table.clear(setters)
		local list = Kit.scroll(panel, 0, { Name = "List" })
		for _, entry in TABS do
			if entry.id ~= tab then
				continue
			end
			local order = 0
			for _, row in entry.rows do
				if row.touch and not hasTouch then
					continue
				end
				order += 1
				local height = math.max(canvas.target + 4, if compact then 50 else 70)
				local line = Kit.frame(list, { Name = row.name, Size = UDim2.new(1, 0, 0, height), LayoutOrder = order })
				if order > 1 then
					Kit.frame(line, { BackgroundColor3 = Color.Line, BackgroundTransparency = 0.7, Size = UDim2.new(1, 0, 0, 1) })
				end
				Kit.text(line, row.text, size, {
					FontFace = Theme.Font.Strong,
					Size = UDim2.new(1, -controlWidth - 12, if row.note then 0.5 else 1, 0),
					Position = UDim2.fromOffset(0, if row.note then 2 else 0),
					TextYAlignment = if row.note then Enum.TextYAlignment.Bottom else Enum.TextYAlignment.Center,
				})
				if row.note then
					Kit.text(line, row.note, if compact then 12 else 16, {
						Position = UDim2.new(0, 0, 0.5, 3),
						Size = UDim2.new(1, -controlWidth - 12, 0, if compact then 14 else 19),
						TextColor3 = Color.Muted,
					})
				end
				local place = {
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.fromScale(1, 0.5),
					Size = UDim2.fromOffset(controlWidth, math.max(canvas.target, 44)),
				}
				local value = State.setting(row.name)
				if row.kind == "Slider" then
					local _, set = Kit.slider(line, {
						min = row.min or 0,
						max = row.max or 1,
						step = row.step or 0.1,
						value = value,
						format = row.format or tostring,
						onChange = function(new)
							Settings.change(row.name, new)
						end,
					}, place)
					setters[row.name] = set
				elseif row.kind == "Toggle" then
					local _, set = Kit.toggle(line, value == true, function(new)
						Settings.change(row.name, new)
					end, place)
					setters[row.name] = set
				elseif row.kind == "Choice" then
					local _, set = Kit.choice(line, row.items or {}, value, function(new)
						Settings.change(row.name, new)
					end, place)
					setters[row.name] = set
				else
					Kit.button(line, {
						text = "EDIT LAYOUT",
						style = "Secondary",
						textSize = if compact then 17 else 22,
						onActivate = row.press,
						props = place,
					})
				end
			end
		end
	end
	Kit.tabs(column, tabs, tab, function(id)
		tab = id
		show()
	end, { height = tabHeight, textSize = if compact then 16 else 22 })
	show()

	Kit.button(right, {
		text = "RESET ALL",
		style = "Quiet",
		textSize = if compact then 15 else 19,
		onActivate = function()
			local new = table.clone(State.DefaultSettings)
			Settings.change("MasterVolume", new.MasterVolume) -- marks everything as unsaved
			unsaved = new
			State.set("Settings", new)
			show()
		end,
		props = {
			Name = "Reset",
			Size = UDim2.fromOffset(if compact then 100 else 150, if compact then canvas.target else math.max(canvas.target, 52)),
		},
	})
	-- changed somewhere else, for example by the server's copy arriving
	maid:give(State.on("Settings", function(settings)
		for name, set in setters do
			set(settings[name])
		end
	end))
	maid:give(save) -- leaving the page saves at once
	return back.root
end

function Settings.init()
	-- A profile from the server carries the settings it knew. If there are newer ones here, those stand.
	State.on("Profile", function()
		if unsaved then
			State.set("Settings", unsaved)
		end
	end)
end

return Settings
