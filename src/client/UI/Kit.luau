--!strict
--[[
	The building blocks every screen is made of: text, panels, buttons, bars, dials, tabs, sliders, toggles, lists.
	All sizes are units (Layout.luau). Connections made here belong to the instance they are on and go when it is destroyed.

	Shape language: "blade" corners. Two opposite corners are cut round, the other two stay sharp, like a leaf-shaped blade.
	Diamonds mark whatever counts or can be collected. Gold is kept for the one thing on a screen that matters most.
]]
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local AudioController = require(script.Parent.Parent.Controllers.AudioController)
local State = require(script.Parent.Parent.State)
local Icons = require(script.Parent.Icons)
local Theme = require(script.Parent.Theme)

local Color, Font, Time = Theme.Color, Theme.Font, Theme.Time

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
	label.TextColor3 = Color.Cream
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Size = UDim2.new(1, 0, 0, math.ceil(size * 1.15))
	Kit.set(label, props)
	if not label.TextWrapped and label.AutomaticSize == Enum.AutomaticSize.None then
		label.TextTruncate = Enum.TextTruncate.AtEnd
	end
	label.Parent = parent
	return label
end

function Kit.heading(parent: Instance?, text: string, size: number, props: Props?): TextLabel
	local all: Props = { FontFace = Font.Display }
	for key, value in props or {} do
		all[key] = value
	end
	return Kit.text(parent, text, size, all)
end

-- Decoration ----------------------------------------------------------------------------------------
function Kit.round(parent: Instance, radius: number?): UICorner
	return Kit.new("UICorner", { CornerRadius = if radius then UDim.new(0, radius) else UDim.new(0.5, 0) }, parent)
end

-- Two opposite corners round, two nearly sharp
function Kit.blade(parent: Instance, radius: number, flip: boolean?): UICorner
	local corner: any = Kit.new("UICorner", { CornerRadius = UDim.new(0, math.min(3, radius)) }, nil)
	-- corners of their own are new in Roblox; where they are missing, all four stay small and nothing breaks
	pcall(function()
		corner[if flip then "TopLeftRadius" else "TopRightRadius"] = UDim.new(0, radius)
		corner[if flip then "BottomRightRadius" else "BottomLeftRadius"] = UDim.new(0, radius)
	end)
	corner.Parent = parent
	return corner
end

function Kit.stroke(parent: Instance, color: Color3, thickness: number?, transparency: number?): UIStroke
	return Kit.new("UIStroke", {
		Color = color,
		Thickness = thickness or 1,
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)
end

-- A dark edge round letters, for text that sits right on the arena
function Kit.outline(label: Instance, thickness: number?, transparency: number?): UIStroke
	return Kit.new("UIStroke", {
		Color = Color.Ink,
		Thickness = thickness or 1.5,
		Transparency = transparency or 0.25,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
	}, label)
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

-- The standard surface: indigo to plum, with an edge that catches the light in gold at the top left
function Kit.panel(parent: Instance?, props: Props?, options: { radius: number?, edge: Color3?, plain: boolean? }?): Frame
	local want = options or {} :: any
	local panel = Kit.frame(parent, { BackgroundColor3 = Color.White, BackgroundTransparency = 0.06 })
	Kit.gradient(panel, Color.Raised, Color.Surface, 60)
	Kit.blade(panel, want.radius or 16)
	local edge = Kit.stroke(panel, Color.White, 1.5, 0.1)
	Kit.gradient(edge, want.edge or (if want.plain then Color.Line else Color.Gold), Color.Line, 35)
	Kit.set(panel, props)
	return panel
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
	Kit.round(diamond, math.max(1, size * 0.12))
	return Kit.set(diamond, props)
end

-- A heading with a diamond in front and a line running out to the right
function Kit.section(parent: Instance?, text: string, size: number, props: Props?): Frame
	local row = Kit.frame(parent, { Size = UDim2.new(1, 0, 0, math.ceil(size * 1.2)) })
	Kit.set(row, props)
	Kit.diamond(row, size * 0.36, Color.Gold, { Position = UDim2.new(0, size * 0.3, 0.5, 0) })
	local label = Kit.heading(row, text, size, {
		Position = UDim2.fromOffset(size * 0.8, 0),
		Size = UDim2.fromScale(0, 1),
		AutomaticSize = Enum.AutomaticSize.X,
		TextColor3 = Color.Cream,
	})
	label.Name = "Title"
	return row
end

-- Small label on a coloured tab
function Kit.chip(parent: Instance?, text: string, size: number, color: Color3, props: Props?): TextLabel
	local chip = Kit.text(parent, text, size, {
		FontFace = Font.Strong,
		TextColor3 = color,
		TextXAlignment = Enum.TextXAlignment.Center,
		BackgroundColor3 = color,
		BackgroundTransparency = 0.84,
		Size = UDim2.fromOffset(0, math.ceil(size * 1.5)),
		AutomaticSize = Enum.AutomaticSize.X,
	})
	Kit.pad(chip, size * 0.6, 0)
	Kit.blade(chip, size * 0.5)
	return Kit.set(chip, props)
end

-- `count` diamonds, the first `on` of them lit
function Kit.pips(parent: Instance?, count: number, on: number, size: number, color: Color3, props: Props?): Frame
	local row = Kit.frame(parent, { Size = UDim2.fromOffset(count * size * 1.7, size * 1.4) })
	for i = 1, count do
		Kit.diamond(row, size, if i <= on then color else Color.Line, {
			Position = UDim2.new(0, (i - 0.5) * size * 1.7, 0.5, 0),
			BackgroundTransparency = if i <= on then 0 else 0.5,
		})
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
export type ButtonStyle = "Primary" | "Secondary" | "Quiet" | "Danger"
export type Button = {
	root: TextButton,
	face: Frame,
	label: TextLabel,
	setText: (text: string) -> (),
	setEnabled: (on: boolean) -> (),
	setStyle: (style: ButtonStyle) -> (),
	setIcon: (name: string) -> (),
}

local STYLES: { [string]: { top: Color3, bottom: Color3, text: Color3, edge: Color3, clear: number } } = {
	Primary = { top = Color.Gold, bottom = Color.GoldDeep, text = Color.OnGold, edge = Color3.fromRGB(255, 232, 170), clear = 0 },
	Secondary = { top = Color.Bright, bottom = Color.Raised, text = Color.Cream, edge = Color.Line, clear = 0.05 },
	Quiet = { top = Color.Raised, bottom = Color.Surface, text = Color.Muted, edge = Color.Line, clear = 0.45 },
	Danger = {
		top = Color3.fromRGB(150, 48, 70),
		bottom = Color3.fromRGB(104, 32, 62),
		text = Color.Cream,
		edge = Color.Bad,
		clear = 0.05,
	},
}

--[[
	options: text, icon, style, textSize, align ("Left" or "Center"), radius, onActivate, sound (false for silence), props.
	The clickable area is the root; what is drawn sits in `face`, so that pressing can shrink it without moving its neighbours.
]]
function Kit.button(
	parent: Instance?,
	options: {
		text: string?,
		icon: string?,
		style: ButtonStyle?,
		textSize: number?,
		align: string?,
		radius: number?,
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

	local face = Kit.frame(root, {
		Name = "Face",
		BackgroundColor3 = Color.White,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
	})
	local radius = options.radius or 14
	Kit.blade(face, radius)
	local fill = Kit.gradient(face, Color.White, Color.White, 90)
	local edge = Kit.stroke(face, Color.Line, 1.5, 0.15)
	local press = Kit.new("UIScale", {}, face)
	local shine =
		Kit.frame(face, { Name = "Shine", BackgroundColor3 = Color.White, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) })
	Kit.blade(shine, radius)
	local ring = Kit.new("UIStroke", { Name = "Focus", Color = Color.Gold, Thickness = 3, Enabled = false }, shine) :: UIStroke
	ring.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	Kit.focusable(root, ring)

	local center = options.align ~= "Left"
	local content = Kit.frame(face, { Name = "Content", Size = UDim2.fromScale(1, 1), ZIndex = 2 })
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
			icon = Icons.make(content, iconName, math.floor(size * 1.05), Color.Cream, { LayoutOrder = 1 })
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
		local s = STYLES[style]
		if enabled then
			fill.Color = ColorSequence.new(s.top, s.bottom)
		else -- the shape stays, the colour goes
			fill.Color = ColorSequence.new(Color.Raised, Color.Surface)
		end
		local color = if enabled then s.text else Color.Faint
		face.BackgroundTransparency = if enabled then s.clear else 0.25
		edge.Color = if enabled then s.edge else Color.Line
		edge.Transparency = if enabled and style ~= "Quiet" then 0.15 else 0.6
		label.TextColor3 = color
		if icon then
			Icons.tint(icon, color)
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
			Kit.tween(shine, Time.Quick, { BackgroundTransparency = 0.86 })
			Kit.sound("UIHover")
		end
	end)
	root.MouseLeave:Connect(function()
		over = false
		Kit.tween(shine, Time.Quick, { BackgroundTransparency = 1 })
		Kit.tween(press, Time.Quick, { Scale = 1 })
	end)
	local function isPress(input: InputObject): boolean
		local kind = input.UserInputType
		return kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch or input.KeyCode == Enum.KeyCode.ButtonA
	end
	root.InputBegan:Connect(function(input: InputObject)
		if enabled and isPress(input) then
			Kit.tween(press, 0.06, { Scale = 0.96 })
			Kit.tween(shine, 0.06, { BackgroundTransparency = 0.75 })
		end
	end)
	root.InputEnded:Connect(function(input: InputObject)
		if isPress(input) then
			Kit.tween(press, Time.Normal, { Scale = 1 }, Enum.EasingStyle.Back)
			Kit.tween(shine, Time.Quick, { BackgroundTransparency = if over then 0.86 else 1 })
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

-- A control whose look is up to the caller, such as a card or a row. Gets hover sound, gamepad ring and click.
function Kit.card(
	parent: Instance?,
	props: Props?,
	options: { radius: number?, onActivate: (() -> ())?, sound: any?, color: Color3? }?
): (TextButton, UIStroke)
	local want = options or {} :: any
	local card = Kit.new("TextButton", {
		Text = "",
		AutoButtonColor = false,
		BackgroundColor3 = Color.White,
		BackgroundTransparency = 0.06,
	}, nil) :: TextButton
	Kit.gradient(card, Color.Raised, Color.Surface, 60)
	Kit.blade(card, want.radius or 14)
	local edge = Kit.stroke(card, Color.Line, 1.5, 0.35)
	edge.Name = "Edge"
	Kit.set(card, props)
	local glow = Kit.frame(
		card,
		{ Name = "Glow", BackgroundColor3 = want.color or Color.Gold, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }
	)
	Kit.blade(glow, want.radius or 14)
	local ring = Kit.stroke(glow, Color.Gold, 3)
	Kit.focusable(card, ring)
	card.MouseEnter:Connect(function()
		if State.get("Device") ~= "Touch" then
			Kit.tween(glow, Time.Quick, { BackgroundTransparency = 0.92 })
			Kit.sound("UIHover")
		end
	end)
	card.MouseLeave:Connect(function()
		Kit.tween(glow, Time.Quick, { BackgroundTransparency = 1 })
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
	return card, edge
end

-- Bars and dials --------------------------------------------------------------------------------------
export type Bar = { root: Frame, fill: Frame, set: (share: number, instant: boolean?) -> (), setColor: (color: Color3) -> () }

-- With `trail`, what was just lost stays bright for a moment: the eye catches how much it was.
function Kit.bar(parent: Instance?, color: Color3, props: Props?, options: { trail: boolean?, radius: number?, back: Color3? }?): Bar
	local want = options or {} :: any
	local root = Kit.frame(parent, {
		Name = "Bar",
		BackgroundColor3 = want.back or Color.Ink,
		BackgroundTransparency = 0.25,
		Size = UDim2.new(1, 0, 0, 8),
	})
	Kit.set(root, props)
	local radius = want.radius or 3
	Kit.blade(root, radius)
	local trail: Frame? = nil
	if want.trail then
		trail = Kit.frame(root, { Name = "Trail", BackgroundColor3 = Color.Cream, Size = UDim2.fromScale(1, 1) })
		Kit.blade(trail :: Frame, radius)
	end
	local fill = Kit.frame(root, { Name = "Fill", BackgroundColor3 = color, Size = UDim2.fromScale(1, 1) })
	Kit.blade(fill, radius)
	Kit.gradient(fill, Color.White, Color3.fromRGB(196, 186, 206), 90)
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
		Kit.frame(root, { Name = "Disc", BackgroundColor3 = Color.Ink, BackgroundTransparency = 0.25, Size = UDim2.fromScale(1, 1) })
	Kit.round(disc)
	local ring = Kit.ring(root, size, math.max(3, math.floor(size * (if thin then 0.055 else 0.09))), color, { ZIndex = 2 })
	local middle = Kit.frame(root, { Name = "Middle", Size = UDim2.fromScale(1, 1), ZIndex = 3 })
	local drawn = Icons.make(middle, icon, iconSize, color, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
	})
	local label = Kit.heading(middle, "", math.floor(size * 0.46), {
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	Kit.outline(label, 1.5, 0)
	local flash =
		Kit.frame(root, { Name = "Flash", BackgroundColor3 = color, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 4 })
	Kit.round(flash)

	local ready, pressed, opacity = true, 0, 1
	local iconName, iconColor = icon, color
	local setShare = ring.setShare
	setShare(1)
	local function paint()
		disc.BackgroundColor3 = Color.Ink:Lerp(iconColor, 0.45 * pressed)
		Icons.tint(drawn, (if ready then iconColor else iconColor:Lerp(Color.Ink, 0.62)):Lerp(Color.White, 0.8 * pressed))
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
			disc.BackgroundTransparency = 1 - 0.75 * new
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
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = Color.Muted,
		ScrollBarImageTransparency = 0.5,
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
	items: { { id: string, text: string, color: Color3? } },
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
	Kit.list(row, "X", 6, { VerticalAlignment = Enum.VerticalAlignment.Center })
	local shown: { [string]: () -> () } = {}
	local current = selected
	local first: TextButton? = nil
	for i, item in items do
		local color = item.color or Color.Gold
		local tab = Kit.new("TextButton", {
			Name = "Tab" .. item.id,
			Text = "",
			AutoButtonColor = false,
			BackgroundColor3 = Color.Raised,
			Size = UDim2.fromOffset(0, options.height),
			AutomaticSize = Enum.AutomaticSize.X,
			LayoutOrder = i,
		}, row) :: TextButton
		Kit.frame(tab, { Name = "Least", Size = UDim2.fromOffset(options.height, 1) }) -- short words must be tapped as well
		first = first or tab
		Kit.blade(tab, 10)
		local label = Kit.heading(tab, item.text, options.textSize, {
			Size = UDim2.fromScale(0, 1),
			AutomaticSize = Enum.AutomaticSize.X,
			TextXAlignment = Enum.TextXAlignment.Center,
		})
		Kit.pad(label, math.floor(options.textSize * 0.8), 0)
		local mark = Kit.frame(tab, {
			BackgroundColor3 = color,
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.fromScale(0.5, 1),
			Size = UDim2.new(1, -16, 0, 3),
		})
		Kit.focusable(tab, Kit.stroke(tab, Color.Gold, 2.5))
		shown[item.id] = function()
			local on = item.id == current
			tab.BackgroundTransparency = if on then 0.05 else 0.6
			label.TextColor3 = if on then Color.Cream else Color.Muted
			mark.Visible = on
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
		BackgroundColor3 = Color.Ink,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(56, 28),
	})
	Kit.blade(track, 10)
	local edge = Kit.stroke(track, Color.Line, 1.5)
	local knob = Kit.diamond(track, 17, Color.Muted)
	local ringFrame = Kit.frame(track, { Size = UDim2.fromScale(1, 1) })
	Kit.blade(ringFrame, 10)
	Kit.focusable(root, Kit.stroke(ringFrame, Color.Gold, 3))
	local on = value
	local function show(instant: boolean)
		local goal: Props = {
			Position = UDim2.new(if on then 1 else 0, if on then -15 else 15, 0.5, 0),
			BackgroundColor3 = if on then Color.OnGold else Color.Muted,
		}
		track.BackgroundColor3 = if on then Color.Gold else Color.Ink
		edge.Color = if on then Color.Gold else Color.Line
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
	local readout = Kit.heading(root, "", 18, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(54, 24),
		TextXAlignment = Enum.TextXAlignment.Right,
	})
	local track = Kit.frame(root, {
		BackgroundColor3 = Color.Ink,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 12, 0.5, 0),
		Size = UDim2.new(1, -86, 0, 8),
	})
	Kit.round(track, 4)
	Kit.stroke(track, Color.Line, 1, 0.3)
	local fill = Kit.frame(track, { BackgroundColor3 = Color.Gold, Size = UDim2.fromScale(0.5, 1) })
	Kit.round(fill, 4)
	local knob = Kit.diamond(track, 18, Color.Cream)
	Kit.stroke(knob, Color.Ink, 2, 0.2)
	local ring = Kit.stroke(track, Color.Gold, 3)
	Kit.focusable(root, ring)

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
		textSize = 17,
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
