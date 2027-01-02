--!strict
--[[
	Settings. A change works at once (State.Settings) and is sent to the server a moment after the last one.
	The rows are data: to add a setting, add its default to State.DefaultSettings and a row here.
	One table, a hairline between the rows. The row under the mouse is lit, and its `note` stands beside the table, on a phone below it.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Maid = require(Shared.Util.Maid)
local Net = require(Shared.Net)
local Keys = require(script.Parent.Parent.Keys)
local Quality = require(script.Parent.Parent.Quality)
local State = require(script.Parent.Parent.State)
local TouchController = require(script.Parent.Parent.Controllers.TouchController)
local Format = require(script.Parent.Format)
local Kit = require(script.Parent.SoftKit)
local Layout = require(script.Parent.Layout)
local Parts = require(script.Parent.Parts)
local Router = require(script.Parent.Router)
local Theme = require(script.Parent.SoftTheme)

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
	note: string, -- what it does, for somebody who has never seen it
	kind: "Slider" | "Toggle" | "Choice" | "Button" | "Key",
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
			{
				name = "Sensitivity",
				text = "Mouse sensitivity",
				note = "How fast the camera turns when you move the mouse.",
				kind = "Slider",
				min = 0.1,
				max = 3,
				step = 0.05,
				format = times,
			},
			{
				name = "TouchSensitivity",
				text = "Touch sensitivity",
				note = "How fast the camera turns when you drag a finger.",
				kind = "Slider",
				min = 0.1,
				max = 3,
				step = 0.05,
				format = times,
				touch = true,
			},
			{ name = "InvertY", text = "Invert up and down", note = "Moving up looks down, and the other way round.", kind = "Toggle" },
			{
				name = "AutoSprint",
				text = "Auto sprint",
				note = "Your fighter starts to sprint after running for a moment.",
				kind = "Toggle",
			},
			{
				name = "SwingMode",
				text = "Swing direction follows",
				note = "Decides which way your weapon travels. Aim: the way you move the mouse, the stick or your finger. Movement: the way you are walking.",
				kind = "Choice",
				items = { { id = "Mouse", text = "Aim" }, { id = "Movement", text = "Movement" } },
			},
		},
	},
	{
		id = "Camera",
		text = "Camera",
		rows = {
			{
				name = "FieldOfView",
				text = "Field of view",
				note = "How much of the arena you see at once. With a wider view everything looks smaller.",
				kind = "Slider",
				min = 55,
				max = 100,
				step = 1,
				format = Format.number,
			},
			{
				name = "CameraShake",
				text = "Camera shake",
				note = "How strongly the camera shakes during a fight. 0% turns it off.",
				kind = "Slider",
				min = 0,
				max = 1,
				step = 0.05,
				format = Format.percent,
			},
		},
	},
	{
		id = "Sound",
		text = "Sound",
		rows = {
			{
				name = "MasterVolume",
				text = "Everything",
				note = "The volume of the whole game.",
				kind = "Slider",
				min = 0,
				max = 1,
				step = 0.05,
				format = Format.percent,
			},
			{
				name = "EffectsVolume",
				text = "Fighting",
				note = "Weapons, hits and everything else you hear in a fight.",
				kind = "Slider",
				min = 0,
				max = 1,
				step = 0.05,
				format = Format.percent,
			},
			{
				name = "MusicVolume",
				text = "Music",
				note = "How loud the music is.",
				kind = "Slider",
				min = 0,
				max = 1,
				step = 0.05,
				format = Format.percent,
			},
			{
				name = "InterfaceVolume",
				text = "Menus",
				note = "Clicks and the other sounds of the menus.",
				kind = "Slider",
				min = 0,
				max = 1,
				step = 0.05,
				format = Format.percent,
			},
		},
	},
	{
		id = "Display",
		text = "Display",
		rows = {
			{ name = "DamageNumbers", text = "Damage numbers", note = "Shows how much damage your hits do.", kind = "Toggle" },
			{
				name = "ReducedEffects",
				text = "Reduced effects",
				note = "Less movement on the screen and fewer particles.",
				kind = "Toggle",
			},
		},
	},
	{
		id = "Performance",
		text = "Performance",
		rows = {
			{
				name = "Quality",
				text = "Quality",
				note = "Sets everything below at once. Low is the fastest.",
				kind = "Choice",
				items = { { id = "Low", text = "Low" }, { id = "Medium", text = "Medium" }, { id = "High", text = "High" } },
				read = Quality.of,
				write = function(id)
					Settings.changeAll(Quality.Presets[id])
				end,
			},
			{ name = "Shadows", text = "Shadows", note = "The shadows of fighters and buildings.", kind = "Toggle" },
			{ name = "GlowEffects", text = "Glow and clouds", note = "Bloom, sun rays and clouds.", kind = "Toggle" },
			{
				name = "MapLights",
				text = "Lamps",
				note = "How many lamps are lit at once.",
				kind = "Choice",
				items = { { id = "Few", text = "Few" }, { id = "Some", text = "Some" }, { id = "All", text = "All" } },
			},
			{
				name = "SceneryDistance",
				text = "Small scenery",
				note = "Up to what distance small scenery is drawn.",
				kind = "Choice",
				items = { { id = "Near", text = "Near" }, { id = "Medium", text = "Medium" }, { id = "Far", text = "Far" } },
			},
			{ name = "MapMotion", text = "Living maps", note = "Rain, smoke, mist and moving scenery.", kind = "Toggle" },
			{ name = "FullEffects", text = "Full fight effects", note = "All particles, trails and flashes.", kind = "Toggle" },
			{
				name = "FarAnimation",
				text = "Smooth far fighters",
				note = "When this is off, fighters far away move in fewer steps.",
				kind = "Toggle",
			},
		},
	},
	{
		id = "Touch",
		text = "Touch",
		rows = {
			{
				name = "TouchScale",
				text = "Button size",
				note = "How large the buttons on the screen are.",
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
				note = "How clearly the buttons stand out from the arena.",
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
				note = "Drag the buttons to where your thumbs are.",
				kind = "Button",
				touch = true,
				press = function()
					Settings.editTouch()
				end,
			},
		},
	},
}

do
	local rows: { Row } = {}
	for _, action in Keys.Actions do
		table.insert(rows, {
			name = `Key{action.id}`,
			text = action.text,
			note = "Press the button, then the key you want. If something else has that key, the two change places.",
			kind = "Key",
			read = function()
				return Keys.label(Keys.of(action))
			end,
			write = function(key)
				Settings.change("Keys", Keys.changed(action.id, key))
			end,
		})
	end
	table.insert(TABS, 2, { id = "Keys", text = "Keys", rows = rows })
end

-- Waits for a key. Anything that is not one, or that cannot be had, leaves it as it was. Returns a function that stops waiting.
local choosing = 0
local function chooseKey(done: (key: string?) -> ()): () -> ()
	local connection: RBXScriptConnection
	local waiting = true
	choosing += 1
	local turn = choosing
	local function finish(key: string?)
		if waiting then
			waiting = false
			connection:Disconnect()
			-- a moment later: others who hear this press must still see that it is meant for here
			task.defer(function()
				if choosing == turn then -- else the next one waits already
					State.set("ChoosingKey", false)
				end
			end)
			done(key)
		end
	end
	State.set("ChoosingKey", true)
	connection = UserInputService.InputBegan:Connect(function(input: InputObject)
		local key = input.KeyCode.Name
		finish(if input.UserInputType == Enum.UserInputType.Keyboard and Keys.allowed(key) then key else nil)
	end)
	return finish
end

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
	local body, back, right = Parts.page(frame, canvas, "Settings")
	local hasTouch, hasKeys = UserInputService.TouchEnabled, UserInputService.KeyboardEnabled
	local tabs = {}
	for _, entry in TABS do
		if (entry.id ~= "Touch" or hasTouch) and (entry.id ~= "Keys" or hasKeys) then
			table.insert(tabs, { id = entry.id, text = entry.text })
		end
	end
	if not hasTouch and tab == "Touch" or not hasKeys and tab == "Keys" then
		tab = "Controls"
	end
	local width = Parts.pageWidth(canvas)
	local tabHeight = if compact then canvas.target else math.max(canvas.target, 44)
	local below = tabHeight + (if compact then 8 else 20)
	local size = if compact then 15 else 20
	-- beside the table there is room to explain the setting; on a phone that is a line below it
	local helpWidth = if compact then width else 344
	local helpHeight = if compact then 34 else 0
	local tableWidth = if compact then width else math.min(width - helpWidth - 40, 1000)
	local controlWidth = if compact then math.min(260, width * 0.44) else 320
	local rowHeight = math.max(canvas.target + (if compact then 2 else 6), if compact then 46 else 52)

	local top = Kit.frame(body, { Name = "Top", Size = UDim2.new(1, 0, 0, tabHeight) })
	Kit.line(top)
	local scrollRoom = 15 -- what Kit.scroll keeps free on both sides; it lies outside the table
	local panel = Kit.frame(body, {
		Name = "Rows",
		Position = UDim2.fromOffset(-3, below - 3),
		Size = UDim2.new(0, tableWidth + scrollRoom, 1, -below + 3 - helpHeight),
	})
	local help = Kit.frame(body, {
		Name = "Help",
		AnchorPoint = Vector2.new(0, if compact then 1 else 0),
		Position = if compact then UDim2.fromScale(0, 1) else UDim2.fromOffset(tableWidth + 40, below + 8),
		Size = UDim2.fromOffset(helpWidth, if compact then helpHeight - 4 else 300),
	})
	local helpTitle = if compact then nil else Kit.heading(help, "", 23, { Name = "Title", Size = UDim2.new(1, 0, 0, 26) })
	local helpText = Kit.text(help, "", if compact then 14 else 19, {
		Name = "Note",
		Position = UDim2.fromOffset(0, if compact then 0 else 34),
		Size = UDim2.new(1, 0, 1, if compact then 0 else -34),
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = if compact then Color.Muted else Color.Text:Lerp(Color.Muted, 0.35),
	})

	local stopChoosing: (() -> ())? = nil
	local setters: { [string]: (any) -> () } = {}
	local lit: Frame? = nil
	local function light(line: Frame, row: Row)
		if lit == line then
			return
		end
		for _, other in { lit or line, line } do
			local on = other == line
			other.BackgroundColor3 = if on then Color.Raised else Color.Ink
			other.BackgroundTransparency = if on then 0.2 else 0.3
			local mark = other:FindFirstChild("Mark") :: Frame?
			if mark then
				mark.Visible = on
			end
		end
		lit = line
		if helpTitle then
			helpTitle.Text = row.text
		end
		helpText.Text = row.note
	end
	local function makeRow(list: Instance, row: Row, order: number)
		local line = Kit.frame(list, {
			Name = row.name,
			BackgroundColor3 = Color.Ink,
			BackgroundTransparency = 0.3,
			Size = UDim2.new(1, 0, 0, rowHeight),
			LayoutOrder = order,
		})
		Kit.line(line)
		Kit.frame(line, { Name = "Mark", BackgroundColor3 = Color.Gold, Size = UDim2.new(0, 3, 1, 0), Visible = false })
		local function here()
			light(line, row)
		end
		line.MouseEnter:Connect(here)
		line.InputBegan:Connect(function(input: InputObject)
			if input.UserInputType == Enum.UserInputType.Touch then
				here()
			end
		end)
		local edge = if compact then 12 else 18
		Kit.text(line, row.text, size, {
			Position = UDim2.fromOffset(edge, 0),
			Size = UDim2.new(1, -controlWidth - 2 * edge, 1, 0),
		})
		local place = {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, if compact then -7 else -11, 0.5, 0),
			Size = UDim2.fromOffset(controlWidth, math.max(canvas.target, if compact then 40 else 44)),
		}
		local read = row.read
		local value = if read then read(State.get("Settings")) else State.setting(row.name)
		local write = row.write or function(new: any)
			Settings.change(row.name, new)
		end
		local function changed(new: any)
			here()
			write(new)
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
				onChange = changed,
			}, place)
			setters[row.name] = set
		elseif row.kind == "Toggle" then
			local _, set = Kit.toggle(line, value == true, changed, place)
			setters[row.name] = set
		elseif row.kind == "Choice" then
			local _, set = Kit.choice(line, row.items or {}, value, changed, place)
			setters[row.name] = if read
				then function()
					set(read(State.get("Settings")))
				end
				else set
		elseif row.kind == "Key" then
			local button
			local function label()
				if button and read then
					button.label.Text = read(State.get("Settings"))
				end
			end
			button = Kit.button(line, {
				text = value,
				inset = math.max(0, (place.Size.Y.Offset - (if compact then 32 else 36)) / 2),
				textSize = if compact then 15 else 18,
				onActivate = function()
					if stopChoosing then
						stopChoosing()
					end
					here()
					button.label.Text = "Press a key"
					stopChoosing = chooseKey(function(key)
						stopChoosing = nil
						if key then
							write(key)
						end
						label()
					end)
				end,
				props = place,
			})
			setters[row.name] = label
		else
			Kit.button(line, {
				text = "Edit layout",
				inset = math.max(0, (place.Size.Y.Offset - (if compact then 32 else 36)) / 2),
				textSize = if compact then 15 else 18,
				onActivate = row.press,
				props = place,
			})
		end
		-- a gamepad arrives at the controls
		for _, item in line:GetDescendants() do
			if item:IsA("TextButton") then
				item.SelectionGained:Connect(here)
			end
		end
		return here
	end
	local function show()
		if stopChoosing then
			stopChoosing()
		end
		local old = panel:FindFirstChild("List")
		if old then
			old:Destroy()
		end
		table.clear(setters)
		lit = nil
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
				local here = makeRow(list, row, order)
				if order == 1 then
					here()
				end
			end
		end
	end
	local resetWidth = if compact then 76 else 90
	Kit.tabs(top, tabs, tab, function(id)
		tab = id
		show()
	end, {
		height = tabHeight,
		textSize = if compact then 15 else 21,
		props = { Size = UDim2.new(1, if compact then 0 else -resetWidth - 20, 1, 0) },
	})
	show()

	local resetHeight = if compact then canvas.target else math.max(canvas.target, 40)
	local reset = Kit.button(if compact then right else top, {
		text = "Reset all",
		style = "Quiet",
		inset = if compact then 4 else 0,
		textSize = if compact then 15 else 18,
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
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(1, 0.5),
			Size = UDim2.fromOffset(resetWidth, resetHeight),
		},
	})
	reset.label.TextColor3 = Color.Muted
	-- changed somewhere else, for example by the server's copy arriving
	maid:give(State.on("Settings", function(settings)
		for name, set in setters do
			set(settings[name])
		end
	end))
	maid:give(save) -- leaving the page saves at once
	maid:give(function()
		if stopChoosing then
			stopChoosing()
		end
	end)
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
