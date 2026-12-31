--!strict
--[[
	The building blocks of the menus. Same names and arguments as Kit, which it falls back on for everything that has no look of
	its own (lists, dragging, movement, sounds). No outlines: things stand out by being lighter, and what is chosen gets a warm ring.
	Kit itself belongs to the display of the match.
]]
local ContentProvider = game:GetService("ContentProvider")

local State = require(script.Parent.Parent.State)
local Icons = require(script.Parent.SoftIcons)
local Kit = require(script.Parent.Kit)
local Root = require(script.Parent.Root)
local Theme = require(script.Parent.SoftTheme)

local Color, Font, Time = Theme.Color, Theme.Font, Theme.Time

export type Props = Kit.Props
export type ButtonStyle = Kit.ButtonStyle
export type Button = Kit.Button
export type Window = Kit.Window
export type Bar = Kit.Bar
export type Tabs = Kit.Tabs
export type SliderOptions = Kit.SliderOptions

local SoftKit = table.clone(Kit)

-- Words -----------------------------------------------------------------------------------------------
function SoftKit.text(parent: Instance?, text: string, size: number, props: Props?): TextLabel
	local all: Props = { FontFace = Font.Body, TextColor3 = Color.Text }
	for key, value in props or {} do
		all[key] = value
	end
	return Kit.text(parent, text, size, all)
end

function SoftKit.heading(parent: Instance?, text: string, size: number, props: Props?): TextLabel
	local all: Props = { FontFace = if size >= 26 then Font.Display else Font.Strong }
	for key, value in props or {} do
		all[key] = value
	end
	return SoftKit.text(parent, text, size, all)
end

-- The heavier letters are not on the device. Asked for at the start, they are there before the first page is opened.
function SoftKit.preload()
	local labels: { Instance } = {}
	for _, face in Font :: { [string]: Font } do
		local label = Instance.new("TextLabel")
		label.FontFace = face
		label.Text = "Aa"
		table.insert(labels, label)
	end
	pcall(function()
		ContentProvider:PreloadAsync(labels)
	end)
	for _, label in labels do
		label:Destroy()
	end
end

-- Surfaces ----------------------------------------------------------------------------------------------
-- A border in the colour of the edge is one that the other look needs; here there is none
function SoftKit.stroke(parent: Instance, color: Color3?, thickness: number?, transparency: number?): UIStroke
	local none = color == nil or color == Color.Edge
	return Kit.stroke(parent, color or Color.Edge, if none then 0 else thickness or 2, if none then 1 else transparency)
end

function SoftKit.panel(parent: Instance?, props: Props?, options: { radius: number?, well: boolean? }?): Frame
	local want = options or {} :: any
	local compact = Root.canvas().compact
	local panel = Kit.frame(parent, {
		BackgroundColor3 = Color.Surface,
		BackgroundTransparency = if want.well then 0.3 else 0.08,
	})
	Kit.round(panel, math.max(want.radius or 0, if compact then 12 else 20))
	Kit.set(panel, props)
	return panel
end

function SoftKit.section(parent: Instance?, text: string, size: number, props: Props?, _icon: string?): Frame
	local row = Kit.frame(parent, { Size = UDim2.new(1, 0, 0, math.ceil(size * 1.3)) })
	Kit.set(row, props)
	SoftKit.heading(row, text, size, { Name = "Title", Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X })
	return row
end

function SoftKit.chip(parent: Instance?, text: string, size: number, color: Color3, props: Props?): TextLabel
	local chip = SoftKit.text(parent, text, size, {
		FontFace = Font.Strong,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = color:Lerp(Color.White, 0.35),
		BackgroundColor3 = color:Lerp(Color.Ink, 0.72),
		BackgroundTransparency = 0,
		Size = UDim2.fromOffset(0, math.ceil(size * 1.6)),
		AutomaticSize = Enum.AutomaticSize.X,
	})
	Kit.pad(chip, size * 0.75, 0)
	Kit.round(chip)
	return Kit.set(chip, props)
end

function SoftKit.pips(parent: Instance?, count: number, on: number, size: number, color: Color3, props: Props?): Frame
	local row = Kit.frame(parent, { Size = UDim2.fromOffset(count * size * 1.5, size * 1.6) })
	for i = 1, count do
		local pip = Kit.frame(row, {
			BackgroundColor3 = if i <= on then color else Color.Bright,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0, (i - 0.5) * size * 1.5, 0.5, 0),
			Size = UDim2.fromOffset(size, size),
		})
		Kit.round(pip)
	end
	return Kit.set(row, props)
end

-- Buttons -------------------------------------------------------------------------------------------------
type Look = { back: Color3, clear: number, words: Color3 }
local GO: Look = { back = Color.Gold, clear = 0, words = Color3.fromRGB(27, 18, 6) }
local CHOSEN: Look = { back = Color.Text, clear = 0, words = Color.Ink }
local PLAIN: Look = { back = Color.Raised, clear = 0.12, words = Color.Text }
local LOOKS: { [string]: Look } = {
	Primary = GO,
	Gold = GO,
	Cyan = CHOSEN, -- the one of several that is on
	Danger = { back = Color3.fromRGB(196, 62, 54), clear = 0, words = Color.Text },
	Quiet = { back = Color.Ink, clear = 1, words = Color.Text },
	Off = { back = Color.Surface, clear = 0.2, words = Color.Faint },
}

-- Hover, press and sound of anything that can be clicked. `shine` lies over it, `press` is a scale it gives way with.
local function feel(root: TextButton, shine: Frame, press: UIScale?, enabled: () -> boolean)
	local over = false
	local function rest(seconds: number)
		local lit = over and enabled()
		Kit.tween(shine, Time.Quick, { BackgroundTransparency = if lit then 0.88 else 1 })
		if press then
			Kit.tween(press, seconds, { Scale = if lit and not Theme.calm() then 1.03 else 1 })
		end
	end
	root.MouseEnter:Connect(function()
		if State.get("Device") == "Touch" then -- a tap would leave the button lit
			return
		end
		over = true
		rest(Time.Quick)
		if enabled() then
			Kit.sound("UIHover")
		end
	end)
	root.MouseLeave:Connect(function()
		over = false
		rest(Time.Quick)
	end)
	local function isPress(input: InputObject): boolean
		local kind = input.UserInputType
		return kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch or input.KeyCode == Enum.KeyCode.ButtonA
	end
	root.InputBegan:Connect(function(input: InputObject)
		if enabled() and isPress(input) then
			Kit.tween(shine, 0.06, { BackgroundTransparency = 0.8 })
			if press then
				Kit.tween(press, 0.06, { Scale = 0.96 })
			end
		end
	end)
	root.InputEnded:Connect(function(input: InputObject)
		if isPress(input) then
			rest(Time.Normal)
		end
	end)
end

local function shineOver(parent: Instance, radius: number?): Frame
	local shine = Kit.frame(parent, {
		Name = "Shine",
		BackgroundColor3 = Color.White,
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
	})
	Kit.round(shine, radius)
	return shine
end

-- A pill; without words a circle. radius: only for a different corner
function SoftKit.button(
	parent: Instance?,
	options: {
		text: string?,
		icon: string?,
		style: ButtonStyle?,
		textSize: number?,
		iconSize: number?,
		iconColor: Color3?,
		align: string?,
		radius: number?,
		inset: number?,
		onActivate: (() -> ())?,
		sound: any?,
		props: Props?,
	}
): Button
	local size = options.textSize or 22
	local root = Kit.new("TextButton", {
		Name = options.text or options.icon or "Button",
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(200, 52),
	}, nil) :: TextButton
	Kit.set(root, options.props)
	local inset = 2 * (options.inset or 0)
	local face = Kit.frame(root, {
		Name = "Face",
		BackgroundColor3 = Color.Raised,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -inset, 1, -inset),
	})
	Kit.round(face, options.radius)
	local press = Kit.new("UIScale", {}, face) :: UIScale
	local shine = shineOver(face, options.radius)
	Kit.focusable(root, Kit.stroke(shine, Color.White, 3))

	local content = Kit.frame(face, { Name = "Content", Size = UDim2.fromScale(1, 1), ZIndex = 2 })
	Kit.pad(content, if options.text then math.floor(size * 0.6) else 0, 0)
	Kit.list(content, "X", math.floor(size * 0.45), {
		HorizontalAlignment = if options.align ~= "Left" then Enum.HorizontalAlignment.Center else Enum.HorizontalAlignment.Left,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	})
	local label = SoftKit.heading(content, options.text or "", size, {
		Name = "Label",
		Size = UDim2.fromScale(0, 1),
		AutomaticSize = Enum.AutomaticSize.X,
		LayoutOrder = 2,
		Visible = options.text ~= nil,
	})
	local enabled, style, iconName = true, (options.style or "Secondary") :: ButtonStyle, options.icon
	local icon: Frame? = nil
	local function look()
		local now = if enabled then LOOKS[style] or PLAIN else LOOKS.Off
		face.BackgroundColor3 = now.back
		face.BackgroundTransparency = now.clear
		label.TextColor3 = now.words
		if icon then
			Icons.tint(icon, if enabled and options.iconColor then options.iconColor else now.words)
		end
	end
	local function drawIcon()
		if icon then
			icon:Destroy()
			icon = nil
		end
		if iconName then
			icon = Icons.make(content, iconName, options.iconSize or math.floor(size * 1.05), Color.Text, { LayoutOrder = 1 })
		end
		look()
	end
	drawIcon()
	feel(root, shine, press, function()
		return enabled
	end)
	root.Activated:Connect(function()
		if not enabled then
			Kit.sound("UIError")
			return
		end
		if options.sound ~= false then
			Kit.sound(options.sound or "UIClick")
		end
		if options.onActivate then
			options.onActivate()
		end
	end)
	root.Parent = parent
	return {
		root = root,
		face = face,
		top = face,
		label = label,
		setText = function(text: string)
			label.Text = text
			label.Visible = text ~= ""
		end,
		setEnabled = function(on: boolean)
			if on ~= enabled then
				enabled = on
				look()
			end
		end,
		setStyle = function(new: ButtonStyle)
			if new ~= style then
				style = new
				look()
			end
		end,
		setIcon = function(name: string)
			if name ~= iconName then
				iconName = name
				drawIcon()
			end
		end,
	}
end

function SoftKit.card(
	parent: Instance?,
	props: Props?,
	options: { radius: number?, onActivate: (() -> ())?, sound: any?, color: Color3? }?
): (TextButton, (on: boolean) -> ())
	local want = options or {} :: any
	local radius = math.max(want.radius or 0, if Root.canvas().compact then 12 else 20)
	local quiet = if want.color then Color.Surface:Lerp(want.color, 0.1) else Color.Surface
	local card = Kit.new("TextButton", {
		Text = "",
		AutoButtonColor = false,
		BackgroundColor3 = quiet,
		BackgroundTransparency = 0.2,
	}, nil) :: TextButton
	Kit.round(card, radius)
	Kit.set(card, props)
	-- drawn inwards, so that a list does not cut it off
	local rim = Kit.rim(card, radius, Color.Gold, 2.5)
	rim.Enabled = false
	local shine = shineOver(card, radius)
	Kit.focusable(card, Kit.stroke(shine, Color.White, 3))
	feel(card, shine, nil, function()
		return true
	end)
	if want.onActivate then
		card.Activated:Connect(function()
			if want.sound ~= false then
				Kit.sound(want.sound or "UIClick")
			end
			want.onActivate()
		end)
	end
	card.Parent = parent
	return card,
		function(on: boolean)
			rim.Enabled = on
			card.BackgroundColor3 = if on then Color.Raised else quiet
			card.BackgroundTransparency = if on then 0.05 else 0.2
		end
end

-- Windows ---------------------------------------------------------------------------------------------------
-- A small window over what is behind it: a title, and a cross if it can be closed
function SoftKit.window(
	parent: Instance?,
	props: Props?,
	options: {
		title: string,
		icon: string,
		iconColor: Color3?,
		note: string?,
		left: number?,
		onClose: (() -> ())?,
		pad: number?,
	}
): Window
	local canvas = Root.canvas()
	local compact = canvas.compact
	local pad = options.pad or (if compact then 12 else 22)
	local high = if compact then 46 else 70
	local root = SoftKit.panel(parent, { Name = options.title }, { radius = if compact then 16 else 26 })
	Kit.set(root, props)
	local head = Kit.frame(root, {
		Name = "Header",
		Position = UDim2.fromOffset(pad, 0),
		Size = UDim2.new(1, -2 * pad, 0, high),
		ZIndex = 2,
	})
	SoftKit.heading(head, options.title, if compact then 19 else 30, {
		Name = "Title",
		Size = UDim2.fromScale(0, 1),
		AutomaticSize = Enum.AutomaticSize.X,
	})
	local close: Button? = nil
	local taken = 0
	if options.onClose then
		local drawn = if compact then 32 else 42
		local side = if canvas.touch then math.max(canvas.target, drawn) else drawn
		local spare = (side - drawn) / 2
		close = SoftKit.button(head, {
			icon = "Close",
			iconSize = if compact then 13 else 17,
			style = "Secondary",
			inset = spare,
			sound = "UIBack",
			onActivate = options.onClose,
			props = {
				Name = "BackButton",
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, spare, 0.5, 0),
				Size = UDim2.fromOffset(side, side),
			},
		})
		taken = side + 6
	end
	local right = Kit.frame(head, {
		Name = "Right",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -taken, 0, 0),
		Size = UDim2.new(0.6, -taken, 1, 0),
	})
	Kit.list(right, "X", if compact then 8 else 12, {
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	})
	local body = Kit.frame(root, {
		Name = "Body",
		Position = UDim2.fromOffset(pad, high),
		Size = UDim2.new(1, -2 * pad, 1, -high - pad),
		ZIndex = 2,
	})
	return { root = root, body = body, right = right, close = close, extra = high + pad }
end

-- Bars, lists and tabs ----------------------------------------------------------------------------------------
function SoftKit.bar(parent: Instance?, color: Color3, props: Props?, options: { trail: boolean?, radius: number?, back: Color3? }?): Bar
	local bar = Kit.bar(parent, color, props, { trail = options ~= nil and options.trail, radius = 99, back = Color.Bright })
	for _, item in bar.root:GetDescendants() do
		if item:IsA("UIStroke") then
			item.Enabled = false
		elseif item:IsA("UIGradient") then
			item:Destroy()
		end
	end
	return bar
end

function SoftKit.scroll(parent: Instance?, gap: number, props: Props?): ScrollingFrame
	local scroll = Kit.scroll(nil, gap, props)
	scroll.ScrollBarImageColor3 = Color.Line
	scroll.ScrollBarThickness = 4
	scroll.Parent = parent
	return scroll
end

function SoftKit.tabs(
	parent: Instance?,
	items: { { id: string, text: string, icon: string? } },
	selected: string,
	onSelect: (id: string) -> (),
	options: { height: number, textSize: number, props: Props? }
): Tabs
	local row = Kit.new("ScrollingFrame", {
		Name = "Tabs",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, options.height),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.X,
		ScrollingDirection = Enum.ScrollingDirection.X,
		ScrollBarThickness = 0,
		Selectable = false,
	}, nil) :: ScrollingFrame
	Kit.set(row, options.props)
	row.Size += UDim2.fromOffset(0, 6) -- room for the ring around a selected tab
	Kit.pad(row, 3)
	Kit.list(row, "X", 6, { VerticalAlignment = Enum.VerticalAlignment.Center })
	local shown: { () -> () } = {}
	local current = selected
	local first: TextButton? = nil
	local function update()
		for _, show in shown do
			show()
		end
	end
	for i, item in items do
		local tab = Kit.new("TextButton", {
			Name = "Tab" .. item.id,
			Text = "",
			AutoButtonColor = false,
			Size = UDim2.fromOffset(0, options.height),
			AutomaticSize = Enum.AutomaticSize.X,
			LayoutOrder = i,
		}, row) :: TextButton
		first = first or tab
		Kit.round(tab)
		local size = options.textSize
		local words = Kit.frame(tab, { Name = "Words", Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, ZIndex = 2 })
		Kit.new("UISizeConstraint", { MinSize = Vector2.new(options.height + 2, 0) }, words) -- short words must be tapped as well
		Kit.pad(words, size, 0)
		Kit.list(words, "X", size * 0.4, {
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			VerticalAlignment = Enum.VerticalAlignment.Center,
		})
		local icon = if item.icon then Icons.make(words, item.icon, size * 1.1, Color.Text, { LayoutOrder = 1 }) else nil
		local label = SoftKit.heading(words, item.text, size, {
			Size = UDim2.fromScale(0, 1),
			AutomaticSize = Enum.AutomaticSize.X,
			LayoutOrder = 2,
		})
		local shine = shineOver(tab)
		Kit.focusable(tab, Kit.stroke(shine, Color.White, 3))
		feel(tab, shine, nil, function()
			return item.id ~= current
		end)
		shown[i] = function()
			local now = if item.id == current then CHOSEN else PLAIN
			tab.BackgroundColor3 = now.back
			tab.BackgroundTransparency = if item.id == current then 0 else 0.35
			label.TextColor3 = now.words
			if icon then
				Icons.tint(icon, now.words)
			end
		end
		tab.Activated:Connect(function()
			if current == item.id then
				return
			end
			current = item.id
			Kit.sound("UIClick")
			update()
			onSelect(item.id)
		end)
	end
	update()
	row.Parent = parent
	return {
		root = row,
		first = first,
		select = function(id: string)
			current = id
			update()
		end,
	}
end

function SoftKit.choice(
	parent: Instance?,
	items: { { id: string, text: string } },
	value: string,
	onChange: (string) -> (),
	props: Props?
): (TextButton?, (string) -> ())
	local size = if props then props.Size else nil
	local tabs = SoftKit.tabs(parent, items, value, onChange, {
		height = if size then size.Y.Offset else 44,
		textSize = 15,
		props = props,
	})
	local list = tabs.root:FindFirstChildOfClass("UIListLayout")
	if list then
		list.HorizontalAlignment = Enum.HorizontalAlignment.Right
	end
	return tabs.first, tabs.select
end

-- Settings controls ---------------------------------------------------------------------------------------------
function SoftKit.toggle(parent: Instance?, value: boolean, onChange: (boolean) -> (), props: Props?): (TextButton, (boolean) -> ())
	local root = Kit.new("TextButton", {
		Name = "Toggle",
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(64, 44),
	}, nil) :: TextButton
	Kit.set(root, props)
	local track = Kit.frame(root, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -3, 0.5, 0),
		Size = UDim2.fromOffset(54, 30),
		BackgroundColor3 = Color.Bright,
	})
	Kit.round(track)
	local knob = Kit.frame(track, { BackgroundColor3 = Color.Text, AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(22, 22) })
	Kit.round(knob)
	local ring = Kit.frame(track, { Size = UDim2.fromScale(1, 1) })
	Kit.round(ring)
	Kit.focusable(root, Kit.stroke(ring, Color.White, 3))
	local on = value
	local function show(seconds: number)
		local place = { Position = UDim2.new(if on then 1 else 0, if on then -15 else 15, 0.5, 0) }
		local fill = { BackgroundColor3 = if on then Color.Gold else Color.Bright }
		if seconds == 0 then
			Kit.set(knob, place)
			Kit.set(track, fill)
		else
			Kit.tween(knob, seconds, place)
			Kit.tween(track, seconds, fill)
		end
	end
	show(0)
	root.Activated:Connect(function()
		on = not on
		show(Time.Quick)
		Kit.sound("UIClick")
		onChange(on)
	end)
	root.Parent = parent
	return root, function(new: boolean)
		on = new
		show(0)
	end
end

-- What it does is the business of Kit.slider; only its colours change
function SoftKit.slider(parent: Instance?, options: SliderOptions, props: Props?): (TextButton, (number) -> ())
	local root, set = Kit.slider(parent, options, props)
	local track = root:FindFirstChildOfClass("Frame") :: Frame
	track.BackgroundColor3 = Color.Bright
	track.Size = UDim2.new(track.Size.X, UDim.new(0, 8))
	for _, item in root:GetDescendants() do
		if item:IsA("UIStroke") then
			local holder = item.Parent
			if holder and holder.Name == "Around" then
				item.Color = Color.White
			else
				item.Enabled = false
			end
		elseif item:IsA("UIGradient") then
			item:Destroy()
		elseif item:IsA("TextLabel") then
			item.FontFace = Font.Strong
			item.TextColor3 = Color.Text
		elseif item.Name == "Fill" then
			(item :: Frame).BackgroundColor3 = Color.Gold
		elseif item.Name == "Knob" then
			(item :: Frame).BackgroundColor3 = Color.Text
		end
	end
	return root, set
end

return SoftKit
