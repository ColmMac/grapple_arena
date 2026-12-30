--!strict
--[[
	The building blocks every screen is made of: text, windows, buttons, cards, bars, dials, tabs, sliders, toggles, lists.
	All sizes are units (Layout.luau). Connections made here belong to the instance they are on and go when it is destroyed.

	Everything is a sticker: a thick black outline, a bright line just inside it, light from above. Loud colours mean something can
	be pressed or won; navy is what they stand on.
]]
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local AudioController = require(script.Parent.Parent.Controllers.AudioController)
local State = require(script.Parent.Parent.State)
local Icons = require(script.Parent.Icons)
local Root = require(script.Parent.Root)
local Theme = require(script.Parent.Theme)

local Color, Font, Time, Paint = Theme.Color, Theme.Font, Theme.Time, Theme.Paint

local Kit = {}

export type Props = { [string]: any }

function Kit.sound(name: string)
	AudioController.play(name)
end

function Kit.set(object: any, props: Props?): any
	for key, value in props or {} do
		object[key] = value
	end
	return object
end

function Kit.new(class: string, props: Props?, parent: Instance?): any
	local object: any = Instance.new(class :: any)
	if object:IsA("GuiObject") then
		object.BorderSizePixel = 0
	end
	Kit.set(object, props)
	object.Parent = parent
	return object
end

-- A frame, see-through unless it is given a colour
function Kit.frame(parent: Instance?, props: Props?): Frame
	local clear = not props or (props.BackgroundColor3 == nil and props.BackgroundTransparency == nil)
	local frame = Instance.new("Frame")
	frame.BorderSizePixel = 0
	frame.BackgroundTransparency = if clear then 1 else 0
	Kit.set(frame, props)
	frame.Parent = parent
	return frame
end

function Kit.text(parent: Instance?, text: string, size: number, props: Props?): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Text = text
	label.TextSize = size
	label.FontFace = Font.Body
	label.TextColor3 = Color.Text
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Size = UDim2.new(1, 0, 0, math.ceil(size * 1.15))
	Kit.set(label, props)
	if not label.TextWrapped and label.AutomaticSize == Enum.AutomaticSize.None then
		label.TextTruncate = Enum.TextTruncate.AtEnd
	end
	label.Parent = parent
	return label
end

-- A dark edge round letters. A label has one; asking again changes it.
function Kit.outline(label: Instance, thickness: number?, transparency: number?): UIStroke
	local stroke = label:FindFirstChild("Outline") :: any
	if not stroke then
		stroke = Kit.new("UIStroke", { Name = "Outline", Color = Color.Edge, ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual }, label)
	end
	stroke.Thickness = thickness or 1.5
	stroke.Transparency = transparency or 0
	return stroke
end

-- Heavy white letters with a dark edge that grows with them
function Kit.heading(parent: Instance?, text: string, size: number, props: Props?): TextLabel
	local all: Props = { FontFace = Font.Display }
	for key, value in props or {} do
		all[key] = value
	end
	local label = Kit.text(parent, text, size, all)
	Kit.outline(label, math.clamp(size * 0.075, 1, 6))
	return label
end

-- The size at which words of unknown length still fit into a width. By count of letters: near enough, and known at once.
function Kit.fit(text: string, size: number, width: number, heavy: boolean?): number
	return math.min(size, width / math.max(#text, 1) * (if heavy then 1.55 else 1.9))
end

-- Decoration ----------------------------------------------------------------------------------------
-- How thick the outline of a window or a button is here
function Kit.edge(): number
	return if Root.canvas().compact then 2 else 3
end

function Kit.round(parent: Instance, radius: number?): UICorner
	return Kit.new("UICorner", { CornerRadius = if radius then UDim.new(0, radius) else UDim.new(0.5, 0) }, parent)
end

function Kit.stroke(parent: Instance, color: Color3?, thickness: number?, transparency: number?): UIStroke
	return Kit.new("UIStroke", {
		Color = color or Color.Edge,
		Thickness = thickness or Kit.edge(),
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)
end

-- The bright line just inside the outline
function Kit.rim(parent: Instance, radius: number, color: Color3, thickness: number?, transparency: number?): UIStroke
	local thick = thickness or 1.5
	local frame = Kit.frame(parent, {
		Name = "Rim",
		Position = UDim2.fromOffset(thick, thick),
		Size = UDim2.new(1, -2 * thick, 1, -2 * thick),
	})
	Kit.round(frame, math.max(radius - thick, 1))
	return Kit.stroke(frame, color, thick, transparency)
end

function Kit.gradient(parent: Instance, from: Color3, to: Color3, rotation: number?): UIGradient
	return Kit.new("UIGradient", { Color = ColorSequence.new(from, to), Rotation = rotation or 90 }, parent)
end

-- Fades a frame out along a direction: transparency goes from `from` to `to`
function Kit.fade(parent: Instance, from: number, to: number, rotation: number?): UIGradient
	return Kit.new("UIGradient", { Transparency = NumberSequence.new(from, to), Rotation = rotation or 90 }, parent)
end

function Kit.pad(parent: Instance, left: number, top: number?, right: number?, bottom: number?): UIPadding
	return Kit.new("UIPadding", {
		PaddingLeft = UDim.new(0, left),
		PaddingTop = UDim.new(0, top or left),
		PaddingRight = UDim.new(0, right or left),
		PaddingBottom = UDim.new(0, bottom or top or left),
	}, parent)
end

function Kit.list(parent: Instance, direction: "X" | "Y", gap: number, props: Props?): UIListLayout
	local list = Kit.new("UIListLayout", {
		FillDirection = if direction == "X" then Enum.FillDirection.Horizontal else Enum.FillDirection.Vertical,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, gap),
	}, nil)
	Kit.set(list, props)
	list.Parent = parent
	return list
end

-- Paints a frame like one of the paints in the theme, top to bottom
function Kit.fill(frame: GuiObject, paint: Theme.Paint): UIGradient
	frame.BackgroundColor3 = Color.White
	local gradient = frame:FindFirstChildOfClass("UIGradient") or Kit.gradient(frame, Color.White, Color.White)
	gradient.Color = ColorSequence.new(paint.top, paint.bottom)
	return gradient
end

-- The standard surface: navy with a black outline. well: lies deeper than what is around it instead
function Kit.panel(parent: Instance?, props: Props?, options: { radius: number?, well: boolean? }?): Frame
	local want = options or {} :: any
	local panel = Kit.frame(parent, { BackgroundColor3 = Color.White, BackgroundTransparency = if want.well then 0 else 0.02 })
	Kit.gradient(panel, if want.well then Color.Ink else Color.Raised, if want.well then Color.Ink else Color.Surface)
	Kit.round(panel, want.radius or 10)
	Kit.stroke(panel, Color.Edge, if want.well then Kit.edge() - 0.5 else Kit.edge() + 0.5)
	Kit.set(panel, props)
	return panel
end

-- Printed dots that fade out upwards, along the bottom of its parent. One label full of bullets, so it costs next to nothing.
function Kit.dots(parent: Instance, width: number, height: number, color: Color3?, props: Props?): Frame
	local size = 15
	local box = Kit.frame(parent, {
		Name = "Dots",
		ClipsDescendants = true,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 3, 1, -3),
		Size = UDim2.new(1, -6, 0, height),
		ZIndex = 0,
	})
	Kit.set(box, props)
	local across, lines = math.ceil(width / (size * 0.56)) + 1, {}
	for i = 1, math.ceil(height / (size * 0.62)) + 1 do
		table.insert(lines, (if i % 2 == 0 then " " else "") .. ("• "):rep(across))
	end
	local label = Kit.text(box, table.concat(lines, "\n"), size, {
		Name = "Print",
		FontFace = Font.Strong,
		TextColor3 = color or Color.Line,
		LineHeight = 0.62,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, 4),
		Size = UDim2.new(),
		AutomaticSize = Enum.AutomaticSize.XY,
		TextYAlignment = Enum.TextYAlignment.Bottom,
	})
	Kit.fade(label, 1, 0.55)
	return box
end

local GLOW = 7 -- circles
-- A soft light: circles on top of each other. Nothing turned, so it may lie in lists.
function Kit.glow(parent: Instance, size: number, color: Color3, strength: number?, props: Props?): Frame
	local box = Kit.frame(parent, {
		Name = "Glow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(size, size),
	})
	for i = 0, GLOW - 1 do
		local circle = Kit.frame(box, {
			BackgroundColor3 = color,
			BackgroundTransparency = 1 - (strength or 0.2) * 4 / GLOW,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1 - i / (GLOW + 1), 1 - i / (GLOW + 1)),
		})
		Kit.round(circle)
	end
	return Kit.set(box, props)
end

function Kit.diamond(parent: Instance?, size: number, color: Color3, props: Props?): Frame
	local diamond = Kit.frame(parent, {
		Name = "Diamond",
		BackgroundColor3 = color,
		Size = UDim2.fromOffset(size, size),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Rotation = 45,
	})
	diamond:SetAttribute("Turned", "Self") -- see hideAtEdges
	Kit.round(diamond, math.max(1, size * 0.16))
	return Kit.set(diamond, props)
end

-- A heading inside a window, with a small icon in front
function Kit.section(parent: Instance?, text: string, size: number, props: Props?, icon: string?): Frame
	local row = Kit.frame(parent, { Size = UDim2.new(1, 0, 0, math.ceil(size * 1.3)) })
	Kit.set(row, props)
	Icons.make(row, icon or "Diamond", size * 1.1, Color.Gold, { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromScale(0, 0.5) })
	local label = Kit.heading(row, text, size, {
		Position = UDim2.fromOffset(size * 1.5, 0),
		Size = UDim2.fromScale(0, 1),
		AutomaticSize = Enum.AutomaticSize.X,
	})
	label.Name = "Title"
	return row
end

-- Small label on a coloured tag
function Kit.chip(parent: Instance?, text: string, size: number, color: Color3, props: Props?): TextLabel
	local chip = Kit.text(parent, text, size, {
		FontFace = Font.Strong,
		TextXAlignment = Enum.TextXAlignment.Center,
		BackgroundColor3 = color:Lerp(Color.Edge, 0.3),
		BackgroundTransparency = 0,
		Size = UDim2.fromOffset(0, math.ceil(size * 1.6)),
		AutomaticSize = Enum.AutomaticSize.X,
	})
	Kit.pad(chip, size * 0.6, 0)
	Kit.round(chip, size * 0.35)
	Kit.stroke(chip, Color.Edge, math.max(1.5, size * 0.12))
	Kit.outline(chip, math.max(1, size * 0.07))
	return Kit.set(chip, props)
end

-- `count` gems, the first `on` of them lit
function Kit.pips(parent: Instance?, count: number, on: number, size: number, color: Color3, props: Props?): Frame
	local row = Kit.frame(parent, { Size = UDim2.fromOffset(count * size * 1.9, size * 1.6) })
	for i = 1, count do
		local pip = Kit.diamond(row, size, if i <= on then color else Color.Bright, {
			Position = UDim2.new(0, (i - 0.5) * size * 1.9, 0.5, 0),
		})
		Kit.stroke(pip, Color.Edge, 1.5)
	end
	return Kit.set(row, props)
end

-- Motion ----------------------------------------------------------------------------------------------
function Kit.tween(object: Instance, seconds: number, goal: Props, style: Enum.EasingStyle?, direction: Enum.EasingDirection?): Tween
	local tween = TweenService:Create(
		object,
		TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out),
		goal :: any
	)
	tween:Play()
	return tween
end

-- A quick swell, for something that just changed. Needs a UIScale of its own, which it makes once and keeps.
function Kit.pop(object: Instance, size: number?, seconds: number?)
	local scale = object:FindFirstChild("Pop") :: any
	if not scale then
		scale = Kit.new("UIScale", { Name = "Pop" }, object)
	end
	if Theme.calm() then
		scale.Scale = 1
		return
	end
	scale.Scale = size or 1.15
	Kit.tween(scale, seconds or Time.Slow, { Scale = 1 }, Enum.EasingStyle.Back)
end

-- Counts a label up to a number. Stops by itself when the label goes.
function Kit.countUp(label: TextLabel, from: number, to: number, seconds: number, format: (number) -> string)
	if Theme.calm() or seconds <= 0 or from == to then
		label.Text = format(to)
		return
	end
	label.Text = format(from)
	local start = os.clock()
	local connection: RBXScriptConnection
	connection = RunService.Heartbeat:Connect(function()
		local k = math.min(1, (os.clock() - start) / seconds)
		if label.Parent == nil then
			connection:Disconnect()
			return
		end
		label.Text = format(from + (to - from) * (1 - (1 - k) ^ 3))
		if k >= 1 then
			connection:Disconnect()
		end
	end)
end

-- Input ------------------------------------------------------------------------------------------------
-- The gamepad's own white selection box is replaced by the gold ring each control draws itself
local noBox: Frame? = nil
function Kit.focusable(control: GuiObject, ring: UIStroke)
	noBox = noBox or Kit.new("Frame", { BackgroundTransparency = 1 }, nil)
	control.SelectionImageObject = noBox
	ring.Enabled = false
	control.SelectionGained:Connect(function()
		ring.Enabled = true
		Kit.sound("UIHover")
	end)
	control.SelectionLost:Connect(function()
		ring.Enabled = false
	end)
end

-- Follows a finger or the mouse from a press on `object` until it is let go, wherever it goes.
function Kit.drag(object: GuiObject, handlers: { began: ((Vector3) -> ())?, moved: (Vector3, Vector3) -> (), ended: (() -> ())? })
	local busy = false
	object.InputBegan:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if busy or (kind ~= Enum.UserInputType.MouseButton1 and kind ~= Enum.UserInputType.Touch) then
			return
		end
		busy = true
		local last = input.Position
		if handlers.began then
			handlers.began(last)
		end
		local moved: RBXScriptConnection, ended: RBXScriptConnection, gone: RBXScriptConnection
		local function stop()
			busy = false
			moved:Disconnect()
			ended:Disconnect()
			gone:Disconnect()
			if handlers.ended then
				handlers.ended()
			end
		end
		moved = UserInputService.InputChanged:Connect(function(other: InputObject)
			-- a mouse sends its movement as another input object; a finger keeps the one it started with
			if other == input or (kind == Enum.UserInputType.MouseButton1 and other.UserInputType == Enum.UserInputType.MouseMovement) then
				local position = other.Position
				handlers.moved(position, position - last)
				last = position
			end
		end)
		ended = UserInputService.InputEnded:Connect(function(other: InputObject)
			if other == input or (kind == Enum.UserInputType.MouseButton1 and other.UserInputType == kind) then
				stop()
			end
		end)
		gone = object.Destroying:Connect(stop)
	end)
end

-- Buttons ---------------------------------------------------------------------------------------------
-- The first four say what a button is for; the others are for places where several stand side by side
export type ButtonStyle = "Primary" | "Secondary" | "Quiet" | "Danger" | "Gold" | "Orange" | "Blue" | "Cyan" | "Purple" | "Pink" | "Slate"
export type Button = {
	root: TextButton,
	face: Frame,
	top: Frame, -- what gives way when pressed; put extra decoration here
	label: TextLabel,
	setText: (text: string) -> (),
	setEnabled: (on: boolean) -> (),
	setStyle: (style: ButtonStyle) -> (),
	setIcon: (name: string) -> (),
}

local STYLES: { [string]: Theme.Paint } = {
	Primary = Paint.Green,
	Secondary = Paint.Navy,
	Quiet = Paint.Dark,
	Danger = Paint.Red,
}

--[[
	options: text, icon, style, textSize, iconSize, align ("Left" or "Center"), radius, inset (the drawn button is this much smaller
	than what can be tapped), onActivate, sound (false for silence), props.
	The clickable area is the root; what is drawn sits in `face`, so that pressing can shrink it without moving its neighbours.
]]
function Kit.button(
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

	-- the face is the dark lip; the top lies on it, a little shorter, and is pushed down onto it
	local lip = if Root.canvas().compact then 3 else 5
	local inset = 2 * (options.inset or 0)
	local face = Kit.frame(root, {
		Name = "Face",
		BackgroundColor3 = Color.Edge,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -inset, 1, -inset),
	})
	local radius = options.radius or 8
	Kit.round(face, radius)
	Kit.stroke(face)
	local press = Kit.new("UIScale", {}, face)
	local top = Kit.frame(face, { Name = "Top", BackgroundColor3 = Color.White, Size = UDim2.new(1, 0, 1, -lip) })
	Kit.round(top, radius)
	local rim = Kit.rim(top, radius, Color.White, if lip < 5 then 1.2 else 1.8, 0.1)
	local gloss = Kit.frame(top, {
		Name = "Gloss",
		BackgroundColor3 = Color.White,
		BackgroundTransparency = 0.84,
		Position = UDim2.fromOffset(lip, lip),
		Size = UDim2.new(1, -2 * lip, 0.4, -lip),
	})
	Kit.round(gloss, math.max(radius - lip, 2))
	local shine =
		Kit.frame(top, { Name = "Shine", BackgroundColor3 = Color.White, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) })
	Kit.round(shine, radius)
	local around = Kit.frame(face, { Name = "Around", Size = UDim2.fromScale(1, 1) })
	Kit.round(around, radius)
	Kit.focusable(root, Kit.stroke(around, Color.Gold, 4))

	local center = options.align ~= "Left"
	local content = Kit.frame(top, { Name = "Content", Size = UDim2.fromScale(1, 1), ZIndex = 2 })
	Kit.pad(content, if options.text then math.floor(size * 0.6) else 0, 0)
	Kit.list(content, "X", math.floor(size * 0.45), {
		HorizontalAlignment = if center then Enum.HorizontalAlignment.Center else Enum.HorizontalAlignment.Left,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	})
	local icon: Frame? = nil
	local iconName = options.icon
	local function drawIcon()
		if icon then
			icon:Destroy()
			icon = nil
		end
		if iconName then
			icon = Icons.make(content, iconName, options.iconSize or math.floor(size * 1.1), Color.Text, { LayoutOrder = 1 })
		end
	end
	drawIcon()
	local label = Kit.heading(content, options.text or "", size, {
		Name = "Label",
		Size = UDim2.fromScale(0, 1),
		AutomaticSize = Enum.AutomaticSize.X,
		LayoutOrder = 2,
		Visible = options.text ~= nil,
	})

	local enabled, style = true, (options.style or "Secondary") :: ButtonStyle
	local function look()
		local paint = if enabled then STYLES[style] or Paint[style] else Paint.Dark -- the shape stays, the colour goes
		Kit.fill(top, paint)
		face.BackgroundColor3 = paint.lip
		rim.Color = paint.line
		gloss.Visible = enabled
		local color = if not enabled then Color.Faint elseif style == "Quiet" then Color.Muted else Color.Text
		label.TextColor3 = color
		if icon then
			Icons.tint(icon, if enabled and options.iconColor then options.iconColor else color)
		end
	end
	look()

	local over = false
	root.MouseEnter:Connect(function()
		if State.get("Device") == "Touch" then -- a tap would leave the button lit
			return
		end
		over = true
		if enabled then
			Kit.tween(shine, Time.Quick, { BackgroundTransparency = 0.8 })
			if not Theme.calm() then
				Kit.tween(press, Time.Quick, { Scale = 1.03 })
			end
			Kit.sound("UIHover")
		end
	end)
	local function rest(seconds: number, style_: Enum.EasingStyle?)
		Kit.tween(press, seconds, { Scale = if over and enabled and not Theme.calm() then 1.03 else 1 }, style_)
		Kit.tween(top, seconds, { Position = UDim2.new() }, style_)
		Kit.tween(shine, Time.Quick, { BackgroundTransparency = if over and enabled then 0.8 else 1 })
	end
	root.MouseLeave:Connect(function()
		over = false
		rest(Time.Quick)
	end)
	local function isPress(input: InputObject): boolean
		local kind = input.UserInputType
		return kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch or input.KeyCode == Enum.KeyCode.ButtonA
	end
	root.InputBegan:Connect(function(input: InputObject)
		if enabled and isPress(input) then
			Kit.tween(press, 0.06, { Scale = 0.96 })
			Kit.tween(top, 0.06, { Position = UDim2.fromOffset(0, lip - 1) })
			Kit.tween(shine, 0.06, { BackgroundTransparency = 0.7 })
		end
	end)
	root.InputEnded:Connect(function(input: InputObject)
		if isPress(input) then
			rest(Time.Normal, Enum.EasingStyle.Back)
		end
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
		top = top,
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
				look()
			end
		end,
	}
end

-- A square button with a large picture and its name across the lower edge
function Kit.tile(
	parent: Instance?,
	options: { text: string, icon: string, style: ButtonStyle, side: number, onActivate: () -> (), props: Props? }
): Button
	local side = options.side
	local tile = Kit.button(parent, {
		icon = options.icon,
		iconSize = side * 0.56,
		style = options.style,
		radius = side * 0.13,
		onActivate = options.onActivate,
		props = options.props,
	})
	tile.root.Name = options.text
	tile.root.Size = UDim2.fromOffset(side, side)
	Kit.pad(tile.top:FindFirstChild("Content") :: Frame, 0, 0, 0, side * 0.17)
	Kit.heading(tile.face, options.text, side * 0.165, {
		Name = "Caption",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -side * 0.05),
		Size = UDim2.new(1, side * 0.1, 0, side * 0.22),
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 3,
	})
	return tile
end

--[[
	A control whose look is up to the caller, such as an item or a row. Gets hover sound, gamepad ring and click.
	color: painted in this colour, light in the middle of it; without one it is navy. Returns a way to mark it as the chosen one.
]]
function Kit.card(
	parent: Instance?,
	props: Props?,
	options: { radius: number?, onActivate: (() -> ())?, sound: any?, color: Color3? }?
): (TextButton, (on: boolean) -> ())
	local want = options or {} :: any
	local radius = want.radius or 8
	local color: Color3? = want.color
	local card = Kit.new("TextButton", { Text = "", AutoButtonColor = false, BackgroundColor3 = Color.White }, nil) :: TextButton
	if color then
		Kit.gradient(card, color:Lerp(Color.Edge, 0.62), color:Lerp(Color.Edge, 0.3))
	else
		Kit.fill(card, Paint.Navy)
	end
	Kit.round(card, radius)
	Kit.stroke(card)
	Kit.set(card, props)
	local quiet = if color then color:Lerp(Color.White, 0.15) else Paint.Navy.line
	local rim = Kit.rim(card, radius, quiet, 2, 0.1)
	local shine =
		Kit.frame(card, { Name = "Shine", BackgroundColor3 = Color.White, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) })
	Kit.round(shine, radius)
	Kit.focusable(card, Kit.stroke(shine, Color.Gold, 4))
	card.MouseEnter:Connect(function()
		if State.get("Device") ~= "Touch" then
			Kit.tween(shine, Time.Quick, { BackgroundTransparency = 0.88 })
			Kit.sound("UIHover")
		end
	end)
	card.MouseLeave:Connect(function()
		Kit.tween(shine, Time.Quick, { BackgroundTransparency = 1 })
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
			rim.Color = if on then Color.White else quiet
			rim.Thickness = if on then 3.5 else 2
			rim.Transparency = if on then 0 else 0.1
		end
end

-- Windows ---------------------------------------------------------------------------------------------
export type Window = {
	root: Frame,
	body: Frame,
	right: Frame,
	close: Button?,
	extra: number, -- how much higher the window is than its body
}

--[[
	A window with its icon sticking out at the top left, a title, and a red cross if it can be closed. The contents go into `body`,
	small extras for the title bar into `right`. left: room to leave in the title bar, for Roblox's own buttons on a phone.
]]
function Kit.window(
	parent: Instance?,
	props: Props?,
	options: { title: string, icon: string, iconColor: Color3?, note: string?, left: number?, onClose: (() -> ())?, pad: number? }
): Window
	local canvas = Root.canvas()
	local compact = canvas.compact
	local pad = options.pad or (if compact then 10 else 20)
	local high = if compact then 44 else 62
	local root = Kit.panel(parent, { Name = options.title }, { radius = if compact then 8 else 12 })
	Kit.set(root, props)
	Kit.rim(root, if compact then 8 else 12, Paint.Navy.line, 1.5, 0.45)
	if not compact then
		Kit.dots(root, canvas.width, 110)
	end
	local left = options.left or 0
	local iconSize = if compact then 32 else 66
	Icons.make(root, options.icon, iconSize, options.iconColor or Color.Gold, {
		Position = UDim2.fromOffset(left + (if compact then 8 else -8), if compact then 6 else -14),
		ZIndex = 3,
	})
	local head = Kit.frame(root, {
		Name = "Header",
		Position = UDim2.fromOffset(left + iconSize + (if compact then 16 else 4), 0),
		Size = UDim2.new(1, -left - iconSize - (if compact then 16 else 4) - pad, 0, high),
		ZIndex = 2,
	})
	local size = if compact then 19 else 30
	local note = if compact then nil else options.note
	Kit.heading(head, options.title, size, {
		Name = "Title",
		Position = UDim2.fromOffset(0, if compact then 0 elseif note then 9 else 4),
		Size = UDim2.new(0, 0, if note then 0 else 1, if note then 34 else 0),
		AutomaticSize = Enum.AutomaticSize.X,
	})
	if note then
		Kit.text(head, note, 14, {
			Position = UDim2.fromOffset(1, 40),
			Size = UDim2.new(0.6, 0, 0, 18),
			TextColor3 = Color.Muted,
			FontFace = Font.Strong,
		})
	end
	local close: Button? = nil
	local taken = 0
	if options.onClose then
		-- as large as a finger needs, drawn smaller where that would be clumsy
		local side = math.max(canvas.target, if compact then 34 else 44)
		if not canvas.touch then
			side = if compact then 34 else 44
		end
		local drawn = if compact then 32 else 44
		local spare = math.max(side - drawn, 0) / 2
		close = Kit.button(head, {
			icon = "Close",
			iconSize = if compact then 15 else 20,
			style = "Danger",
			radius = if compact then 6 else 8,
			inset = spare,
			sound = "UIBack",
			onActivate = options.onClose,
			props = {
				Name = "BackButton",
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, (if compact then 2 else 6) + spare, 0.5, 2),
				Size = UDim2.fromOffset(side, side),
			},
		})
		taken = side - spare + (if compact then 6 else 8)
	end
	local right = Kit.frame(head, {
		Name = "Right",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -taken, 0, 2),
		Size = UDim2.new(0.6, -taken, 1, 0),
	})
	Kit.list(right, "X", if compact then 8 else 12, {
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	})
	local body = Kit.frame(root, {
		Name = "Body",
		Position = UDim2.fromOffset(pad, high + (if compact then 2 else 8)),
		Size = UDim2.new(1, -2 * pad, 1, -high - (if compact then 2 else 8) - pad),
		ZIndex = 2,
	})
	return { root = root, body = body, right = right, close = close, extra = high + (if compact then 2 else 8) + pad }
end

-- Bars and dials --------------------------------------------------------------------------------------
export type Bar = {
	root: Frame,
	fill: Frame,
	set: (share: number, instant: boolean?) -> (),
	setColor: (color: Color3) -> (),
	fade: (transparency: number) -> (), -- 0 as designed, 1 invisible
}

-- With `trail`, what was just lost stays bright for a moment: the eye catches how much it was.
function Kit.bar(parent: Instance?, color: Color3, props: Props?, options: { trail: boolean?, radius: number?, back: Color3? }?): Bar
	local want = options or {} :: any
	local root = Kit.frame(parent, {
		Name = "Bar",
		BackgroundColor3 = want.back or Color.Ink,
		Size = UDim2.new(1, 0, 0, 8),
	})
	Kit.set(root, props)
	local radius = want.radius or 4
	Kit.round(root, radius)
	local edge = Kit.stroke(root, Color.Edge, math.clamp(root.Size.Y.Offset * 0.2, 1.5, 3))
	local trail: Frame? = nil
	if want.trail then
		trail = Kit.frame(root, { Name = "Trail", BackgroundColor3 = Color.Text, Size = UDim2.fromScale(1, 1) })
		Kit.round(trail :: Frame, radius)
	end
	local fill = Kit.frame(root, { Name = "Fill", BackgroundColor3 = color, Size = UDim2.fromScale(1, 1) })
	Kit.round(fill, radius)
	-- a hard step in the light makes it look like glass
	Kit.new("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color.White),
			ColorSequenceKeypoint.new(0.45, Color3.fromRGB(240, 240, 240)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(206, 206, 206)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(170, 170, 170)),
		}),
	}, fill)
	local now = 1
	return {
		root = root,
		fill = fill,
		set = function(share: number, instant: boolean?)
			share = math.clamp(if share == share then share else 0, 0, 1)
			if share == now and not instant then
				return
			end
			local fell = share < now
			now = share
			fill.Visible = share > 0.001
			local size = UDim2.fromScale(share, 1)
			if instant then
				fill.Size = size
				if trail then
					trail.Size = size
				end
				return
			end
			Kit.tween(fill, if fell then 0.08 else Time.Normal, { Size = size })
			if trail then
				if fell then
					TweenService
						:Create(
							trail,
							TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut, 0, false, 0.3),
							{ Size = size }
						)
						:Play()
				else
					Kit.tween(trail, Time.Normal, { Size = size })
				end
			end
		end,
		setColor = function(new: Color3)
			fill.BackgroundColor3 = new
		end,
		fade = function(transparency: number)
			root.BackgroundTransparency = transparency
			fill.BackgroundTransparency = transparency
			edge.Transparency = transparency
		end,
	}
end

export type Dial = {
	root: Frame,
	setShare: (share: number) -> (), -- 0 to 1, clockwise from the top
	setText: (text: string) -> (),
	setReady: (ready: boolean) -> (), -- pulses when it turns ready
	setIcon: (name: string, color: Color3) -> (),
	setPressed: (share: number) -> (), -- 0 to 1: lights up in its colour
	setOpacity: (opacity: number) -> (), -- 1 as designed, less lets the arena through
}

local RING = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.499, 0),
	NumberSequenceKeypoint.new(0.501, 1),
	NumberSequenceKeypoint.new(1, 1),
})

export type Ring = {
	root: Frame,
	setShare: (share: number) -> (),
	setColor: (color: Color3) -> (),
	setTransparency: (transparency: number) -> (),
}

-- Part of a circle. Roblox has no pie shape: each half of the ring is clipped, and turning a see-through edge inside it hides the rest.
function Kit.ring(parent: Instance?, size: number, thick: number, color: Color3, props: Props?): Ring
	local root = Kit.frame(parent, { Name = "Ring", Size = UDim2.fromOffset(size, size) })
	Kit.set(root, props)
	local turns: { UIGradient } = {}
	local strokes: { UIStroke } = {}
	for half = 0, 1 do -- 0: right half, 1: left half
		local clip = Kit.frame(root, {
			Name = if half == 0 then "Right" else "Left",
			ClipsDescendants = true,
			Position = UDim2.fromScale(if half == 0 then 0.5 else 0, 0),
			Size = UDim2.fromScale(0.5, 1),
		})
		local circle = Kit.frame(clip, {
			Position = UDim2.new(if half == 0 then -1 else 0, thick, 0, thick),
			Size = UDim2.new(2, -2 * thick, 1, -2 * thick),
		})
		Kit.round(circle)
		local stroke = Kit.stroke(circle, color, thick)
		table.insert(strokes, stroke)
		table.insert(turns, Kit.new("UIGradient", { Transparency = RING }, stroke))
	end
	-- two halves show a seam where they meet, so a full ring is a third circle
	local whole = Kit.frame(root, {
		Name = "Whole",
		Visible = false,
		Position = UDim2.fromOffset(thick, thick),
		Size = UDim2.new(1, -2 * thick, 1, -2 * thick),
	})
	Kit.round(whole)
	table.insert(strokes, Kit.stroke(whole, color, thick))
	local right, left = root:FindFirstChild("Right") :: Frame, root:FindFirstChild("Left") :: Frame
	return {
		root = root,
		setShare = function(share: number)
			whole.Visible = share >= 1
			right.Visible, left.Visible = share < 1, share < 1
			local angle = math.clamp(share, 0, 1) * 360
			turns[1].Rotation = math.min(angle, 180)
			turns[2].Rotation = math.max(angle, 180)
		end,
		setColor = function(new: Color3)
			for _, stroke in strokes do
				stroke.Color = new
			end
		end,
		setTransparency = function(transparency: number)
			for _, stroke in strokes do
				stroke.Transparency = transparency
			end
		end,
	}
end

-- A round gauge with an icon, and a number while it is not ready. thin: for thumbs, with less rim and a larger icon
function Kit.dial(parent: Instance?, size: number, icon: string, color: Color3, props: Props?, thin: boolean?): Dial
	local iconSize = math.floor(size * (if thin then 0.56 else 0.48))
	local root = Kit.frame(parent, { Name = "Dial", Size = UDim2.fromOffset(size, size) })
	Kit.set(root, props)
	local disc =
		Kit.frame(root, { Name = "Disc", BackgroundColor3 = Color.Surface, BackgroundTransparency = 0.1, Size = UDim2.fromScale(1, 1) })
	Kit.round(disc)
	local edge = Kit.stroke(disc, Color.Edge, math.max(2, size * 0.045))
	local ring = Kit.ring(root, size, math.max(3, math.floor(size * (if thin then 0.07 else 0.1))), color, { ZIndex = 2 })
	local middle = Kit.frame(root, { Name = "Middle", Size = UDim2.fromScale(1, 1), ZIndex = 3 })
	local drawn = Icons.make(middle, icon, iconSize, color, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
	})
	local label = Kit.heading(middle, "", math.floor(size * 0.42), {
		Name = "TextLabel",
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	local flash =
		Kit.frame(root, { Name = "Flash", BackgroundColor3 = color, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 4 })
	Kit.round(flash)

	local ready, pressed, opacity = true, 0, 1
	local iconName, iconColor = icon, color
	local setShare = ring.setShare
	setShare(1)
	local function paint()
		disc.BackgroundColor3 = Color.Surface:Lerp(iconColor, 0.45 * pressed)
		Icons.tint(drawn, (if ready then iconColor else iconColor:Lerp(Color.Surface, 0.62)):Lerp(Color.White, 0.8 * pressed))
	end
	return {
		root = root,
		setShare = setShare,
		setText = function(text: string)
			if label.Text ~= text then
				label.Text = text
			end
		end,
		setReady = function(now: boolean)
			if now == ready then
				return
			end
			ready = now
			paint()
			if now then
				setShare(1)
				label.Text = ""
				flash.BackgroundTransparency = 0.25
				Kit.tween(flash, 0.35, { BackgroundTransparency = 1 })
				Kit.pop(root, 1.18)
			end
		end,
		setIcon = function(name: string, new: Color3)
			if name == iconName and new == iconColor then
				return
			end
			iconName, iconColor = name, new
			drawn:Destroy()
			drawn = Icons.make(middle, name, iconSize, new, {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				ZIndex = 0,
			})
			Icons.fade(drawn, 1 - math.min(opacity * 1.25, 1))
			paint()
			flash.BackgroundColor3 = new
			ring.setColor(new)
		end,
		setPressed = function(share: number)
			pressed = share
			paint()
		end,
		setOpacity = function(new: number)
			opacity = new
			disc.BackgroundTransparency = 1 - 0.9 * new
			edge.Transparency = 1 - new
			ring.setTransparency(1 - new)
			-- shapes that overlap show it when they are see-through, so the icon stays solid for longer
			Icons.fade(drawn, 1 - math.min(new * 1.25, 1))
		end,
	}
end

-- Lists and tabs --------------------------------------------------------------------------------------
-- A scrolling area that grows with what is in it. Leaves room for its bar on the right.
--[[
	Roblox does not promise to clip frames that are turned, and icons are full of them: they could stick out above and below a
	list. So they are hidden as soon as they are not completely inside it. The attribute "Turned" marks them: "Inside" is a frame
	that holds turned ones (its children are hidden), "Self" is turned itself. What is measured always stays visible, because
	hidden things are left out of layouts and their position cannot be trusted.
]]
local function hideAtEdges(scroll: ScrollingFrame)
	local marked: { { measure: GuiObject, hide: { GuiObject } } } = {}
	local stale, waiting = true, false
	local function collect(from: Instance)
		for _, item in from:GetChildren() do
			local kind = item:GetAttribute("Turned")
			if kind == "Self" then
				table.insert(marked, { measure = from :: GuiObject, hide = { item :: GuiObject } })
			elseif kind == "Inside" then
				local parts = {}
				for _, part in item:GetChildren() do
					if part:IsA("GuiObject") then
						table.insert(parts, part)
					end
				end
				table.insert(marked, { measure = item :: GuiObject, hide = parts })
			else
				collect(item)
			end
		end
	end
	local function look()
		waiting = false
		if not scroll:IsDescendantOf(game) then
			return
		end
		if stale then
			stale = false
			marked = {}
			collect(scroll)
		end
		local top = scroll.AbsolutePosition.Y - 2
		local bottom = top + scroll.AbsoluteWindowSize.Y + 4
		for _, entry in marked do
			local y = entry.measure.AbsolutePosition.Y
			local fits = y >= top and y + entry.measure.AbsoluteSize.Y <= bottom
			for _, part in entry.hide do
				part.Visible = fits
			end
		end
	end
	local function soon()
		if not waiting then
			waiting = true
			task.delay(0.03, look) -- positions are only right after the next frame has been laid out
		end
	end
	scroll.DescendantAdded:Connect(function()
		stale = true
		soon()
	end)
	for _, property in { "CanvasPosition", "AbsoluteWindowSize", "AbsoluteCanvasSize", "AbsolutePosition" } do
		scroll:GetPropertyChangedSignal(property):Connect(soon)
	end
end

function Kit.scroll(parent: Instance?, gap: number, props: Props?): ScrollingFrame
	local scroll = Kit.new("ScrollingFrame", {
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 5,
		ScrollBarImageColor3 = Color.Line,
		ScrollBarImageTransparency = 0,
		ElasticBehavior = Enum.ElasticBehavior.WhenScrollable,
		Selectable = false,
	}, nil) :: ScrollingFrame
	Kit.set(scroll, props)
	Kit.pad(scroll, 3, 3, 12, 6)
	if gap >= 0 then
		Kit.list(scroll, "Y", gap)
	end
	hideAtEdges(scroll)
	scroll.Parent = parent
	return scroll
end

export type Tabs = { root: ScrollingFrame, select: (id: string) -> (), first: TextButton? }

-- A row of tabs; it scrolls sideways when the screen is too narrow for all of them.
function Kit.tabs(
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
	row.Size += UDim2.fromOffset(0, 6) -- the ring around a selected tab needs room, or the row would cut it off
	Kit.pad(row, 3)
	Kit.list(row, "X", 8, { VerticalAlignment = Enum.VerticalAlignment.Center })
	local shown: { [string]: () -> () } = {}
	local current = selected
	local first: TextButton? = nil
	for i, item in items do
		local tab = Kit.new("TextButton", {
			Name = "Tab" .. item.id,
			Text = "",
			AutoButtonColor = false,
			BackgroundColor3 = Color.White,
			Size = UDim2.fromOffset(0, options.height),
			AutomaticSize = Enum.AutomaticSize.X,
			LayoutOrder = i,
		}, row) :: TextButton
		first = first or tab
		Kit.round(tab, 7)
		Kit.stroke(tab, Color.Edge, 2.5)
		local rim = Kit.rim(tab, 7, Color.White)
		local size = options.textSize
		local words = Kit.frame(tab, { Name = "Words", Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X })
		Kit.new("UISizeConstraint", { MinSize = Vector2.new(options.height + 2, 0) }, words) -- short words must be tapped as well
		Kit.pad(words, math.floor(size * 0.8), 0)
		Kit.list(words, "X", size * 0.4, {
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			VerticalAlignment = Enum.VerticalAlignment.Center,
		})
		local icon = if item.icon then Icons.make(words, item.icon, size * 1.1, Color.White, { LayoutOrder = 1 }) else nil
		local label = Kit.heading(words, item.text, size, {
			Size = UDim2.fromScale(0, 1),
			AutomaticSize = Enum.AutomaticSize.X,
			TextXAlignment = Enum.TextXAlignment.Center,
			LayoutOrder = 2,
		})
		local around = Kit.frame(tab, { Name = "Around", Size = UDim2.fromScale(1, 1) })
		Kit.round(around, 7)
		Kit.focusable(tab, Kit.stroke(around, Color.Gold, 3))
		shown[item.id] = function()
			local on = item.id == current
			local paint = if on then Paint.Cyan else Paint.Navy
			Kit.fill(tab, paint)
			rim.Color = paint.line
			label.TextColor3 = if on then Color.Text else Color.Muted
			if icon then
				Icons.tint(icon, label.TextColor3)
			end
		end
		shown[item.id]()
		tab.Activated:Connect(function()
			if current == item.id then
				return
			end
			current = item.id
			Kit.sound("UIClick")
			for _, update in shown do
				update()
			end
			onSelect(item.id)
		end)
	end
	row.Parent = parent
	return {
		root = row,
		first = first,
		select = function(id: string)
			current = id
			for _, update in shown do
				update()
			end
		end,
	}
end

-- Settings controls -----------------------------------------------------------------------------------
-- A switch. Returns the clickable root and a way to set it from outside.
function Kit.toggle(parent: Instance?, value: boolean, onChange: (boolean) -> (), props: Props?): (TextButton, (boolean) -> ())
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
		Size = UDim2.fromOffset(62, 30),
		BackgroundColor3 = Color.White,
	})
	Kit.round(track)
	Kit.stroke(track, Color.Edge, 2.5)
	local knob = Kit.frame(track, { BackgroundColor3 = Color.White, AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(24, 24) })
	Kit.round(knob)
	Kit.stroke(knob, Color.Edge, 2)
	local ringFrame = Kit.frame(track, { Size = UDim2.fromScale(1, 1) })
	Kit.round(ringFrame)
	Kit.focusable(root, Kit.stroke(ringFrame, Color.Gold, 3.5))
	local on = value
	local function show(instant: boolean)
		local goal: Props = { Position = UDim2.new(if on then 1 else 0, if on then -15 else 15, 0.5, 0) }
		Kit.fill(track, if on then Paint.Green else Paint.Dark)
		if instant then
			Kit.set(knob, goal)
		else
			Kit.tween(knob, Time.Quick, goal)
		end
	end
	show(true)
	root.Activated:Connect(function()
		on = not on
		show(false)
		Kit.sound("UIClick")
		onChange(on)
	end)
	root.Parent = parent
	return root, function(new: boolean)
		on = new
		show(true)
	end
end

export type SliderOptions = { min: number, max: number, step: number, value: number, format: (number) -> string, onChange: (number) -> () }

-- Mouse, finger, or left and right on a gamepad while it is selected
function Kit.slider(parent: Instance?, options: SliderOptions, props: Props?): (TextButton, (number) -> ())
	local root = Kit.new("TextButton", {
		Name = "Slider",
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(260, 44),
	}, nil) :: TextButton
	Kit.set(root, props)
	local readout = Kit.heading(root, "", 17, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(60, 24),
		TextXAlignment = Enum.TextXAlignment.Right,
	})
	local track = Kit.frame(root, {
		BackgroundColor3 = Color.Ink,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 12, 0.5, 0),
		Size = UDim2.new(1, -92, 0, 14),
	})
	Kit.round(track)
	Kit.stroke(track, Color.Edge, 2.5)
	local fill = Kit.frame(track, { Name = "Fill", BackgroundColor3 = Color.White, Size = UDim2.fromScale(0.5, 1) })
	Kit.round(fill)
	Kit.fill(fill, Paint.Green)
	local knob = Kit.frame(
		track,
		{ Name = "Knob", BackgroundColor3 = Color.White, AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(24, 24) }
	)
	Kit.round(knob)
	Kit.stroke(knob, Color.Edge, 2.5)
	local around = Kit.frame(track, { Name = "Around", Size = UDim2.fromScale(1, 1) })
	Kit.round(around)
	Kit.focusable(root, Kit.stroke(around, Color.Gold, 4))

	local value = math.clamp(options.value, options.min, options.max)
	local function show()
		local share = (value - options.min) / (options.max - options.min)
		fill.Size = UDim2.fromScale(share, 1)
		knob.Position = UDim2.fromScale(share, 0.5)
		readout.Text = options.format(value)
	end
	show()
	local function set(new: number)
		new = math.clamp(math.floor(new / options.step + 0.5) * options.step, options.min, options.max)
		if math.abs(new - value) > 1e-6 then
			value = new
			show()
			options.onChange(new)
		end
	end
	local function follow(position: Vector3)
		local left, width = track.AbsolutePosition.X, math.max(track.AbsoluteSize.X, 1)
		set(options.min + math.clamp((position.X - left) / width, 0, 1) * (options.max - options.min))
	end
	-- a list around the slider must not scroll away under the finger
	local list: ScrollingFrame? = nil
	Kit.drag(root, {
		began = function(position)
			list = root:FindFirstAncestorOfClass("ScrollingFrame")
			if list then
				list.ScrollingEnabled = false
			end
			follow(position)
		end,
		moved = function(position)
			follow(position)
		end,
		ended = function()
			if list then
				list.ScrollingEnabled = true
			end
		end,
	})
	-- left and right change the value, so they must not move the selection away
	root.NextSelectionLeft = root
	root.NextSelectionRight = root
	local steps = math.max(options.step, (options.max - options.min) / 20)
	local listening: RBXScriptConnection? = nil
	local function silence()
		if listening then
			listening:Disconnect()
			listening = nil
		end
	end
	root.SelectionGained:Connect(function()
		silence()
		listening = UserInputService.InputBegan:Connect(function(input: InputObject)
			local code = input.KeyCode
			if code == Enum.KeyCode.DPadLeft or code == Enum.KeyCode.Left then
				set(value - steps)
			elseif code == Enum.KeyCode.DPadRight or code == Enum.KeyCode.Right then
				set(value + steps)
			end
		end)
	end)
	root.SelectionLost:Connect(silence)
	root.Destroying:Connect(silence)
	root.Parent = parent
	return root, function(new: number)
		value = math.clamp(new, options.min, options.max)
		show()
	end
end

-- Two or three choices side by side
function Kit.choice(
	parent: Instance?,
	items: { { id: string, text: string } },
	value: string,
	onChange: (string) -> (),
	props: Props?
): (TextButton?, (string) -> ())
	local size = if props then props.Size else nil
	local tabs = Kit.tabs(parent, items, value, onChange, {
		height = if size then size.Y.Offset else 44,
		textSize = 15,
		props = props,
	})
	-- lines up with the other controls, which all end at the right
	local list = tabs.root:FindFirstChildOfClass("UIListLayout")
	if list then
		list.HorizontalAlignment = Enum.HorizontalAlignment.Right
	end
	return tabs.first, tabs.select
end

return Kit
