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
local Quality = require(script.Parent.Parent.Quality)
local State = require(script.Parent.Parent.State)
local TouchController = require(script.Parent.Parent.Controllers.TouchController)
local Format = require(script.Parent.Format)
local Kit = require(script.Parent.Kit)
local Layout = require(script.Parent.Layout)
local Parts = require(script.Parent.Parts)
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

function Settings.changeAll(values: { [string]: any })
	local new = table.clone(State.get("Settings"))
	for name, value in values do
		new[name] = value
	end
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

function Settings.change(name: string, value: any)
	Settings.changeAll({ [name] = value })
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
	read: ((settings: { [string]: any }) -> any)?, -- for a row that stands for several settings
	write: ((value: any) -> ())?,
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
		id = "Performance",
		text = "Performance",
		rows = {
			{
				name = "Quality",
				text = "Quality",
				note = "Sets everything below. Low is the fastest",
				kind = "Choice",
				items = { { id = "Low", text = "Low" }, { id = "Medium", text = "Medium" }, { id = "High", text = "High" } },
				read = Quality.of,
				write = function(id)
					Settings.changeAll(Quality.Presets[id])
				end,
			},
			{ name = "Shadows", text = "Shadows", kind = "Toggle" },
			{ name = "GlowEffects", text = "Glow and clouds", note = "Bloom, sun rays and clouds", kind = "Toggle" },
			{
				name = "MapLights",
				text = "Lamps",
				note = "How many are lit at once",
				kind = "Choice",
				items = { { id = "Few", text = "Few" }, { id = "Some", text = "Some" }, { id = "All", text = "All" } },
			},
			{
				name = "SceneryDistance",
				text = "Small scenery",
				note = "Up to where it is drawn",
				kind = "Choice",
				items = { { id = "Near", text = "Near" }, { id = "Medium", text = "Medium" }, { id = "Far", text = "Far" } },
			},
			{ name = "MapMotion", text = "Living maps", note = "Rain, smoke, mist and moving scenery", kind = "Toggle" },
			{ name = "FullEffects", text = "Full fight effects", note = "All particles, trails and flashes", kind = "Toggle" },
			{ name = "FarAnimation", text = "Smooth far fighters", note = "Off: they move in fewer steps", kind = "Toggle" },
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

-- Hides the menus while TouchController lets the buttons be dragged. It shows the bar with Reset and Done, and says through the
-- state key EditingTouch when the player has finished.
local editing = false
function Settings.editTouch()
	if editing then
		return
	end
	TouchController.editLayout(true)
	if State.get("EditingTouch") ~= true then
		return
	end
	editing = true
	Router.hold(true)
	local maid = Maid.new()
	local function finish()
		if not editing then
			return
		end
		editing = false
		maid:clean()
		if State.get("EditingTouch") then
			TouchController.editLayout(false)
		end
		-- so that a profile already on its way does not bring back the old places
		Settings.change("TouchLayout", State.setting("TouchLayout"))
		Router.hold(false)
	end
	maid:give(State.on("EditingTouch", function(on)
		if not on then
			finish()
		end
	end))
	-- the match may move on while the buttons are being placed
	maid:give(Router.Changed:Connect(function()
		if not Router.isHeld() then
			finish()
		end
	end))
end

function Settings.build(frame: Frame, canvas: Layout.Canvas, maid: Maid.Maid): GuiObject?
	local compact = canvas.compact
	local body, back, right = Parts.page(frame, canvas, "SETTINGS", "Settings")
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
	local width = math.min(Parts.pageWidth(canvas), 940)
	local column =
		Kit.frame(body, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromScale(0.5, 0), Size = UDim2.new(0, width, 1, 0) })
	local below = tabHeight + (if compact then 8 else 16)
	local panel = Kit.frame(column, { Name = "Rows", Position = UDim2.fromOffset(0, below), Size = UDim2.new(1, 0, 1, -below) })

	local setters: { [string]: (any) -> () } = {}
	local size = if compact then 13 else 18
	local controlWidth = if compact then math.min(290, width * 0.46) else 400
	local function show()
		local old = panel:FindFirstChild("List")
		if old then
			old:Destroy()
		end
		table.clear(setters)
		local list = Kit.scroll(panel, if compact then 7 else 12, { Name = "List" })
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
				local height = math.max(canvas.target + 4, if compact then 50 else 72)
				local line = Kit.panel(
					list,
					{ Name = row.name, Size = UDim2.new(1, 0, 0, height), LayoutOrder = order },
					{ radius = 8, well = true }
				)
				Kit.pad(line, if compact then 10 else 20, 0)
				Kit.text(line, row.text, size, {
					FontFace = Theme.Font.Strong,
					Size = UDim2.new(1, -controlWidth - 12, if row.note then 0.5 else 1, 0),
					Position = UDim2.fromOffset(0, if row.note then 1 else 0),
					TextYAlignment = if row.note then Enum.TextYAlignment.Bottom else Enum.TextYAlignment.Center,
				})
				if row.note then
					Kit.text(line, row.note, if compact then 10 else 14, {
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
				local read = row.read
				local value = if read then read(State.get("Settings")) else State.setting(row.name)
				local write = row.write or function(new: any)
					Settings.change(row.name, new)
				end
				if row.kind == "Slider" then
					local _, set = Kit.slider(line, {
						min = row.min or 0,
						max = if row.name == "TouchScale"
							then math.min(row.max or 1, math.floor(Layout.touchLimit(canvas) * 20) / 20) -- more has no effect on this screen
							else row.max or 1,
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
					local _, set = Kit.choice(line, row.items or {}, value, write, place)
					setters[row.name] = if read
						then function()
							set(read(State.get("Settings")))
						end
						else set
				else
					Kit.button(line, {
						text = "EDIT LAYOUT",
						style = "Blue",
						textSize = if compact then 15 else 20,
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
	end, { height = tabHeight, textSize = if compact then 13 else 18 })
	show()

	Kit.button(right, {
		text = "RESET ALL",
		style = "Orange",
		inset = if compact then 5 else 0,
		textSize = if compact then 12 else 16,
		onActivate = function()
			local new = table.clone(State.DefaultSettings)
			new.QualityAsked = State.setting("QualityAsked") -- not a preference: nobody is asked twice
			Settings.change("MasterVolume", new.MasterVolume) -- marks everything as unsaved
			unsaved = new
			State.set("Settings", new)
			show()
		end,
		props = {
			Name = "Reset",
			Size = UDim2.fromOffset(if compact then 108 else 150, if compact then canvas.target else math.max(canvas.target, 46)),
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
