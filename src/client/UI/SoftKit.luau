--!strict
--[[
	The building blocks of the menus. Same names and arguments as Kit, which it falls back on for everything that has no look of
	its own (lists, dragging, movement, sounds). Kit itself belongs to the display of the match.

	Flat and square: things are kept apart by room and by hairlines, not by boxes. A box is only for what is pressed or for a table.
	Amber is the one button that goes on, progress, and what is chosen.
]]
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

local RADIUS = 4 -- of everything that has corners at all

-- Words -----------------------------------------------------------------------------------------------
function SoftKit.text(parent: Instance?, text: string, size: number, props: Props?): TextLabel
	local all: Props = { FontFace = Font.Body, TextColor3 = Color.Text }
	for key, value in props or {} do
		all[key] = value
	end
	return Kit.text(parent, text, size, all)
end

function SoftKit.heading(parent: Instance?, text: string, size: number, props: Props?): TextLabel
	local all: Props = { FontFace = Font.Strong }
	for key, value in props or {} do
		all[key] = value
	end
	return SoftKit.text(parent, text, size, all)
end

-- The name of a page, a weapon or a result: wide capitals. Set the text of one later with text:upper()
function SoftKit.title(parent: Instance?, text: string, size: number, props: Props?): TextLabel
	local all: Props = { FontFace = Font.Title }
	for key, value in props or {} do
		all[key] = value
	end
	return SoftKit.text(parent, text:upper(), size, all)
end

-- Kit.fit for a title, whose letters are wider
function SoftKit.fitTitle(text: string, size: number, width: number): number
	return math.min(size, width / math.max(#text, 1) * 1.2)
end

-- Surfaces ----------------------------------------------------------------------------------------------
-- A border in the colour of the edge is one that the other look needs; here there is none
function SoftKit.stroke(parent: Instance, color: Color3?, thickness: number?, transparency: number?): UIStroke
	local none = color == nil or color == Color.Edge
	return Kit.stroke(parent, color or Color.Edge, if none then 0 else thickness or 2, if none then 1 else transparency)
end

-- A hairline along the lower edge of its parent, never thinner than a pixel
function SoftKit.line(parent: Instance?, props: Props?): Frame
	local line = Kit.frame(parent, {
		Name = "Line",
		BackgroundColor3 = Color.Text,
		BackgroundTransparency = 0.86,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, math.max(1, 1 / Root.menus().scale)),
	})
	return Kit.set(line, props)
end

-- well: part of a page, the city still shows through it; without it a window of its own
function SoftKit.panel(parent: Instance?, props: Props?, options: { radius: number?, well: boolean? }?): Frame
	local want = options or {} :: any
	local panel = Kit.frame(parent, {
		BackgroundColor3 = Color.Ink,
		BackgroundTransparency = if want.well then 0.3 else 0.04,
	})
	Kit.round(panel, want.radius or RADIUS)
	Kit.set(panel, props)
	return panel
end

function SoftKit.section(parent: Instance?, text: string, size: number, props: Props?, _icon: string?): Frame
	local row = Kit.frame(parent, { Size = UDim2.new(1, 0, 0, math.ceil(size * 1.3)) })
	Kit.set(row, props)
	SoftKit.heading(row, text, size, { Name = "Title", Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X })
	return row
end

-- Buttons -------------------------------------------------------------------------------------------------
type Look = { back: Color3, clear: number, words: Color3 }
local GO: Look = { back = Color.Gold, clear = 0, words = Color3.fromRGB(23, 17, 10) }
local CHOSEN: Look = { back = Color.Text, clear = 0, words = Color.Ink }
local PLAIN: Look = { back = Color.Raised, clear = 0.1, words = Color.Text }
local LOOKS: { [string]: Look } = {
	Primary = GO,
	Gold = GO,
	Cyan = CHOSEN, -- the one of several that is on
	Danger = { back = Color3.fromRGB(150, 48, 40), clear = 0, words = Color.Text },
	Quiet = { back = Color.Ink, clear = 1, words = Color.Text },
	Off = { back = Color.Raised, clear = 0.45, words = Color.Faint },
}

-- Hover, press and sound of anything that can be clicked. `shine` lies over it, `press` is a scale it gives way with.
local function feel(root: TextButton, shine: Frame, press: UIScale?, enabled: () -> boolean)
	local over = false
	local function rest(seconds: number)
		local lit = over and enabled()
		Kit.tween(shine, Time.Quick, { BackgroundTransparency = if lit then 0.92 else 1 })
		if press then
			Kit.tween(press, seconds, { Scale = 1 })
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
			Kit.tween(shine, 0.06, { BackgroundTransparency = 0.86 })
			if press then
				Kit.tween(press, 0.06, { Scale = 0.98 })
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
	Kit.round(shine, radius or RADIUS)
	return shine
end

-- title: its words are written like a title, for the one button a screen is about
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
		title: boolean?,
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
	Kit.round(face, options.radius or RADIUS)
	local press = Kit.new("UIScale", {}, face) :: UIScale
	local shine = shineOver(face, options.radius)
	Kit.focusable(root, Kit.stroke(shine, Color.Text, 2))

	local content = Kit.frame(face, { Name = "Content", Size = UDim2.fromScale(1, 1), ZIndex = 2 })
	Kit.pad(content, if options.text then math.floor(size * 0.6) else 0, 0)
	Kit.list(content, "X", math.floor(size * 0.45), {
		HorizontalAlignment = if options.align ~= "Left" then Enum.HorizontalAlignment.Center else Enum.HorizontalAlignment.Left,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	})
	local words = options.text or ""
	local label = SoftKit.heading(content, if options.title then words:upper() else words, size, {
		Name = "Label",
		FontFace = if options.title then Font.Title else Font.Strong,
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
			label.Text = if options.title then text:upper() else text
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

--[[
	One of several things to choose from. The chosen one is lighter and carries amber: along its lower edge (`line`, for things
	side by side that fill a strip) or all round it. Otherwise `color`, if there is one, runs along the lower edge.
]]
function SoftKit.card(
	parent: Instance?,
	props: Props?,
	options: { radius: number?, onActivate: (() -> ())?, sound: any?, color: Color3?, line: boolean? }?
): (TextButton, (on: boolean) -> ())
	local want = options or {} :: any
	local radius = if want.line then 1 else want.radius or RADIUS
	local quiet = if want.line then 1 else 0.3
	local card = Kit.new("TextButton", {
		Text = "",
		AutoButtonColor = false,
		BackgroundColor3 = Color.Ink,
		BackgroundTransparency = quiet,
	}, nil) :: TextButton
	Kit.round(card, radius)
	Kit.set(card, props)
	local foot = Kit.frame(card, {
		Name = "Foot",
		BackgroundColor3 = want.color or Color.Text,
		BackgroundTransparency = if want.color then 0.25 else 0.86,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 3),
		Visible = want.line == true or want.color ~= nil,
		ZIndex = 3,
	})
	-- drawn inwards, so that a list does not cut it off
	local rim = Kit.rim(card, radius, Color.Gold, 2)
	rim.Enabled = false
	local shine = shineOver(card, radius)
	local ring = Kit.stroke(shine, Color.Text, 2)
	Kit.focusable(card, ring)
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
			if want.line then
				foot.BackgroundColor3 = if on then Color.Gold else Color.Text
				foot.BackgroundTransparency = if on then 0 else 0.86
			else
				rim.Enabled = on
			end
			card.BackgroundColor3 = if on then Color.Raised else Color.Ink
			card.BackgroundTransparency = if on then 0.25 else quiet
		end
end

-- Windows ---------------------------------------------------------------------------------------------------
-- A small window over what is behind it: a title, and a cross if it can be closed
function SoftKit.window(
	parent: Instance?,
	props: Props?,
	options: {
		title: string,
		icon: string?,
		iconColor: Color3?,
		note: string?,
		left: number?,
		onClose: (() -> ())?,
		pad: number?,
	}
): Window
	local canvas = Root.menus()
	local compact = canvas.compact
	local pad = options.pad or (if compact then 14 else 28)
	local high = if compact then 46 else 76
	local root = SoftKit.panel(parent, { Name = options.title })
	Kit.set(root, props)
	local head = Kit.frame(root, {
		Name = "Header",
		Position = UDim2.fromOffset(pad, 0),
		Size = UDim2.new(1, -2 * pad, 0, high),
		ZIndex = 2,
	})
	SoftKit.title(head, options.title, if compact then 20 else 31, {
		Name = "Title",
		Size = UDim2.fromScale(0, 1),
		AutomaticSize = Enum.AutomaticSize.X,
	})
	local close: Button? = nil
	local taken = 0
	if options.onClose then
		local size = if compact then 13 else 17
		local drawn = if compact then 32 else 42
		local side = if canvas.touch then math.max(canvas.target, drawn) else drawn
		close = SoftKit.button(head, {
			icon = "Close",
			iconSize = size,
			style = "Quiet",
			inset = (side - drawn) / 2,
			sound = "UIBack",
			onActivate = options.onClose,
			props = {
				Name = "BackButton",
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, (side - size) / 2, 0.5, 0), -- the cross itself ends where the contents do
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
	local all: Props = { Size = UDim2.new(1, 0, 0, 3) }
	for key, value in props or {} do
		all[key] = value
	end
	local bar = Kit.bar(parent, color, all, { trail = options ~= nil and options.trail, radius = 0, back = Color.Bright })
	for _, item in bar.root:GetDescendants() do
		if item:IsA("UIStroke") then
			item.Enabled = false
		elseif item:IsA("UIGradient") then
			item:Destroy()
		end
	end
	return bar
end

-- `count` blocks side by side, the first `on` of them lit: for values that are compared, not read off
function SoftKit.segments(parent: Instance?, count: number, on: number, props: Props?): Frame
	local row = Kit.frame(parent, { Name = "Segments" })
	for i = 1, count do
		Kit.frame(row, {
			BackgroundColor3 = if i <= on then Color.Text else Color.Bright,
			Position = UDim2.fromScale((i - 1) / count, 0),
			Size = UDim2.new(1 / count, if i == count then 0 else -3, 1, 0),
		})
	end
	return Kit.set(row, props)
end

function SoftKit.scroll(parent: Instance?, gap: number, props: Props?): ScrollingFrame
	local scroll = Kit.scroll(nil, gap, props)
	scroll.ScrollBarImageColor3 = Color.Line
	scroll.ScrollBarThickness = 3
	scroll.Parent = parent
	return scroll
end

-- Plain words over a hairline, amber under the one that is open
function SoftKit.tabs(
	parent: Instance?,
	items: { { id: string, text: string, icon: string? } },
	selected: string,
	onSelect: (id: string) -> (),
	options: { height: number, textSize: number, props: Props? }
): Tabs
	local size = options.textSize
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
	Kit.list(row, "X", math.floor(size * 1.9))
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
			BackgroundTransparency = 1,
			Size = UDim2.fromOffset(0, options.height),
			AutomaticSize = Enum.AutomaticSize.X,
			LayoutOrder = i,
		}, row) :: TextButton
		first = first or tab
		local words = Kit.frame(tab, { Name = "Words", Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X })
		if Root.menus().touch then -- short words must be tapped as well
			Kit.new("UISizeConstraint", { MinSize = Vector2.new(Root.menus().target + 2, 0) }, words)
		end
		Kit.list(words, "X", size * 0.4, {
			VerticalAlignment = Enum.VerticalAlignment.Center,
		})
		local icon = if item.icon then Icons.make(words, item.icon, size * 1.1, Color.Text, { LayoutOrder = 1 }) else nil
		local label = SoftKit.heading(words, item.text, size, {
			Size = UDim2.fromScale(0, 1),
			AutomaticSize = Enum.AutomaticSize.X,
			LayoutOrder = 2,
		})
		local under = Kit.frame(tab, {
			Name = "Under",
			BackgroundColor3 = Color.Gold,
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, 0, 0, 3),
		})
		local ring = Kit.frame(tab, { Name = "Around", Position = UDim2.fromOffset(2, 2), Size = UDim2.new(1, -4, 1, -4) })
		Kit.focusable(tab, Kit.stroke(ring, Color.Text, 2))
		local over = false
		shown[i] = function()
			local on = item.id == current
			under.Visible = on
			label.TextColor3 = if on or over then Color.Text else Color.Muted
			if icon then
				Icons.tint(icon, label.TextColor3)
			end
		end
		tab.MouseEnter:Connect(function()
			if State.get("Device") ~= "Touch" then
				over = true
				shown[i]()
				if item.id ~= current then
					Kit.sound("UIHover")
				end
			end
		end)
		tab.MouseLeave:Connect(function()
			over = false
			shown[i]()
		end)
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

-- Settings controls ---------------------------------------------------------------------------------------------
-- How high the cells of a choice are drawn; what is tapped is as high as the control
local function cellHeight(): number
	return if Root.menus().compact then 32 else 36
end

-- One cell of several side by side. The chosen one is light.
local function cell(parent: Instance, i: number, count: number, text: string, size: number): (on: boolean) -> ()
	local box = Kit.frame(parent, {
		Name = "Cell",
		BackgroundColor3 = Color.Text,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new((i - 1) / count, 0, 0.5, 0),
		Size = UDim2.new(1 / count, if i == count then 0 else -2, 0, cellHeight()),
	})
	local label = SoftKit.heading(box, text, size, { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center })
	return function(on: boolean)
		box.BackgroundTransparency = if on then 0 else 0.92
		label.TextColor3 = if on then Color.Ink else Color.Muted
	end
end

local function control(name: string, props: Props?): TextButton
	return Kit.set(
		Kit.new("TextButton", {
			Name = name,
			Text = "",
			AutoButtonColor = false,
			BackgroundTransparency = 1,
			Size = UDim2.fromOffset(240, 44),
		}, nil),
		props
	)
end

local function ringRound(button: TextButton)
	local ring = Kit.frame(button, {
		Name = "Around",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(1, 0, 0, cellHeight()),
		ZIndex = 2,
	})
	Kit.focusable(button, Kit.stroke(ring, Color.Gold, 2))
end

-- Two or three choices in cells of equal width
function SoftKit.choice(
	parent: Instance?,
	items: { { id: string, text: string } },
	value: string,
	onChange: (string) -> (),
	props: Props?
): (TextButton?, (string) -> ())
	local root = Kit.frame(nil, { Name = "Choice", Size = UDim2.fromOffset(240, 44) })
	Kit.set(root, props)
	local shown: { [string]: (boolean) -> () } = {}
	local first: TextButton? = nil
	local current = value
	local function mark(id: string)
		current = id
		for other, show in shown do
			show(other == id)
		end
	end
	for i, item in items do
		local button = control("Tab" .. item.id, {
			Position = UDim2.fromScale((i - 1) / #items, 0),
			Size = UDim2.new(1 / #items, if i == #items then 0 else -2, 1, 0),
		})
		first = first or button
		shown[item.id] = cell(button, 1, 1, item.text, if Root.menus().compact then 15 else 18)
		ringRound(button)
		button.Activated:Connect(function()
			if current ~= item.id then
				mark(item.id)
				Kit.sound("UIClick")
				onChange(item.id)
			end
		end)
		button.Parent = root
	end
	mark(value)
	root.Parent = parent
	return first, mark
end

-- Off and on side by side. A press on one of them chooses it; a gamepad, which has no place, changes over.
function SoftKit.toggle(parent: Instance?, value: boolean, onChange: (boolean) -> (), props: Props?): (TextButton, (boolean) -> ())
	local root = control("Toggle", props)
	local size = if Root.menus().compact then 15 else 18
	local off, yes = cell(root, 1, 2, "Off", size), cell(root, 2, 2, "On", size)
	ringRound(root)
	local on = value
	local function show()
		off(not on)
		yes(on)
	end
	show()
	root.Activated:Connect(function(input: InputObject)
		local wish = not on
		local kind = if input then input.UserInputType else nil
		local place = if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then input.Position else nil
		if place then
			wish = place.X > root.AbsolutePosition.X + root.AbsoluteSize.X / 2
		end
		if wish ~= on then
			on = wish
			show()
			Kit.sound("UIClick")
			onChange(on)
		end
	end)
	root.Parent = parent
	return root, function(new: boolean)
		on = new
		show()
	end
end

-- What it does is the business of Kit.slider; here it gets a thin line, a square handle, and its value in front
function SoftKit.slider(parent: Instance?, options: SliderOptions, props: Props?): (TextButton, (number) -> ())
	local root, set = Kit.slider(parent, options, props)
	local compact = Root.menus().compact
	local words = if compact then 48 else 72
	local track = root:FindFirstChildOfClass("Frame") :: Frame
	track.BackgroundColor3 = Color.Bright
	track.Position = UDim2.new(0, words, 0.5, 0)
	track.Size = UDim2.new(1, -words - 5, 0, 4)
	for _, item in root:GetDescendants() do
		if item:IsA("UIStroke") then
			local holder = item.Parent
			if holder and holder.Name == "Around" then
				item.Color = Color.Gold
				item.Thickness = 3
			else
				item.Enabled = false
			end
		elseif item:IsA("UIGradient") or item:IsA("UICorner") then
			item:Destroy()
		elseif item:IsA("TextLabel") then
			item.FontFace = Font.Strong
			item.TextColor3 = Color.Text
			item.TextSize = if compact then 15 else 20
			item.AnchorPoint = Vector2.new(0, 0.5)
			item.Position = UDim2.fromScale(0, 0.5)
			item.Size = UDim2.fromOffset(words - (if compact then 10 else 18), 24)
		elseif item.Name == "Fill" then
			(item :: Frame).BackgroundColor3 = Color.Text
		elseif item.Name == "Knob" then
			(item :: Frame).BackgroundColor3 = Color.Text;
			(item :: Frame).Size = UDim2.fromOffset(8, if compact then 18 else 20)
		end
	end
	return root, set
end

return SoftKit
