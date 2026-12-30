--!strict
--[[
	Controls for phones and tablets: a thumbstick that appears under the left thumb, camera by dragging on the right,
	and round buttons in the right corner. Where the buttons go is worked out in Animation/TouchLayout.

	Every finger is followed by its own InputObject from the moment it touches down, and keeps the job it started with. So a thumb
	that slides off a button does not turn the camera, and any number of buttons can be held while walking and looking.
	The buttons are plain frames that take no input themselves; one place decides what a touch means.
]]
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage:WaitForChild("Shared").Net)
local State = require(script.Parent.Parent.State)
local Intents = require(script.Parent.Parent.Intents)
local TouchLayout = require(script.Parent.Animation.TouchLayout)
local CameraController = require(script.Parent.CameraController)
local InputController = require(script.Parent.InputController)
local MovementController = require(script.Parent.MovementController)

local TouchController = {}

local player = Players.LocalPlayer

local INK = Color3.fromRGB(18, 20, 30)
local LIGHT = Color3.fromRGB(245, 246, 250)
local ACCENTS: { [string]: Color3 } = {
	Attack = Color3.fromRGB(255, 176, 72),
	Heavy = Color3.fromRGB(255, 104, 88),
	Special = Color3.fromRGB(186, 130, 255),
	Block = Color3.fromRGB(110, 178, 255),
	Dash = Color3.fromRGB(92, 240, 200),
	Jump = Color3.fromRGB(245, 246, 250),
}
local COOLDOWNS: { [string]: boolean } = { Special = true, Dash = true }
local DRAGS: { [string]: boolean } = { Attack = true, Heavy = true }
local DRAG_START = 0.2 -- of the button's size, before a moved finger counts as a direction
local STICK_DEAD = 0.12

type Button = {
	name: string,
	frame: Frame,
	disc: Frame,
	ring: UIStroke,
	scale: UIScale,
	arrow: Frame,
	sweep: Frame?,
	halves: { UIGradient },
	count: TextLabel?,
	pressed: number, -- 0 to 1, eased
}
type Finger = { job: string, start: Vector2, at: Vector2, angle: number? }

local gui: ScreenGui
local area: Frame
local stickBase: Frame
local stickKnob: Frame
local panel: Frame
local buttons: { [string]: Button } = {}
local layout: TouchLayout.Layout = TouchLayout.compute(812, 375, 1)
local fingers: { [InputObject]: Finger } = {}
local editing = false
local shown = false

-- Drawing -----------------------------------------------------------------------------------------
local function round(parent: Instance)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = parent
end

local function block(parent: Instance, x: number, y: number, width: number, height: number, turn: number, color: Color3?): Frame
	local bar = Instance.new("Frame")
	bar.AnchorPoint = Vector2.new(0.5, 0.5)
	bar.Position = UDim2.fromScale(x, y)
	bar.Size = UDim2.fromScale(width, height)
	bar.Rotation = turn
	bar.BackgroundColor3 = color or LIGHT
	bar.BorderSizePixel = 0
	bar.Parent = parent
	round(bar)
	return bar
end

local function group(parent: Instance, x: number, y: number, size: number, turn: number): Frame
	local holder = Instance.new("Frame")
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Position = UDim2.fromScale(x, y)
	holder.Size = UDim2.fromScale(size, size)
	holder.Rotation = turn
	holder.BackgroundTransparency = 1
	holder.Parent = parent
	return holder
end

-- A ">" turned by `turn` degrees
local function chevron(parent: Instance, x: number, y: number, size: number, turn: number)
	local holder = group(parent, x, y, size, turn)
	block(holder, 0.5, 0.31, 0.62, 0.17, 45)
	block(holder, 0.5, 0.69, 0.62, 0.17, -45)
end

local ICONS: { [string]: (Frame, Color3) -> () } = {
	Attack = function(at, color)
		block(at, 0.57, 0.43, 0.52, 0.09, -45)
		block(at, 0.38, 0.62, 0.27, 0.08, 45, color)
		block(at, 0.31, 0.69, 0.16, 0.08, -45)
	end,
	Heavy = function(at, color)
		block(at, 0.47, 0.53, 0.58, 0.09, -45)
		local head = block(at, 0.65, 0.35, 0.36, 0.22, 45, color)
		local corner = head:FindFirstChildOfClass("UICorner")
		if corner then
			corner.CornerRadius = UDim.new(0.25, 0)
		end
	end,
	Block = function(at, color)
		local shield = block(at, 0.5, 0.49, 0.4, 0.48, 0, color)
		local corner = shield:FindFirstChildOfClass("UICorner")
		if corner then
			corner.CornerRadius = UDim.new(0.32, 0)
		end
		block(at, 0.5, 0.49, 0.06, 0.34, 0, INK)
		block(at, 0.5, 0.43, 0.26, 0.06, 0, INK)
	end,
	Dash = function(at)
		chevron(at, 0.37, 0.5, 0.42, 0)
		chevron(at, 0.61, 0.5, 0.42, 0)
	end,
	Jump = function(at)
		chevron(at, 0.5, 0.4, 0.46, -90)
		block(at, 0.5, 0.58, 0.08, 0.32, 0)
	end,
	Special = function(at, color)
		block(at, 0.5, 0.5, 0.6, 0.08, 0)
		block(at, 0.5, 0.5, 0.6, 0.08, 90)
		block(at, 0.5, 0.5, 0.38, 0.08, 45, color)
		block(at, 0.5, 0.5, 0.38, 0.08, -45, color)
		block(at, 0.5, 0.5, 0.17, 0.17, 45)
	end,
}

--[[
	The dark part of a cooldown shrinks clockwise. A disc cannot be cut into a pie slice directly, so it is made from two
	halves: each shows a full disc through a window, and a hard-edged gradient hides everything on one side of a turning line.
]]
local function sweepOf(parent: Frame): (Frame, { UIGradient })
	local holder = group(parent, 0.5, 0.5, 1, 0)
	holder.Name = "Cooldown"
	holder.ZIndex = 3
	holder.Visible = false
	local halves: { UIGradient } = {}
	for i = 0, 1 do
		local window = Instance.new("Frame")
		window.Position = UDim2.fromScale(0.5 - i * 0.5, 0) -- the right half first
		window.Size = UDim2.fromScale(0.5, 1)
		window.BackgroundTransparency = 1
		window.ClipsDescendants = true
		window.Parent = holder
		local disc = Instance.new("Frame")
		disc.Position = UDim2.fromScale(i - 1, 0)
		disc.Size = UDim2.fromScale(2, 1)
		disc.BackgroundColor3 = INK
		disc.BackgroundTransparency = 0.2
		disc.BorderSizePixel = 0
		disc.Parent = window
		round(disc)
		local gradient = Instance.new("UIGradient")
		gradient.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.499, 1),
			NumberSequenceKeypoint.new(0.5, 0),
			NumberSequenceKeypoint.new(1, 0),
		})
		gradient.Parent = disc
		halves[i + 1] = gradient
	end
	return holder, halves
end

local function makeButton(name: string): Button
	local color = ACCENTS[name]
	local frame = group(area, 0, 0, 0, 0)
	frame.Name = name
	local scale = Instance.new("UIScale")
	scale.Parent = frame

	local disc = Instance.new("Frame")
	disc.Name = "Disc"
	disc.Size = UDim2.fromScale(1, 1)
	disc.BackgroundColor3 = INK
	disc.BorderSizePixel = 0
	disc.Parent = frame
	round(disc)
	local ring = Instance.new("UIStroke")
	ring.Color = color
	ring.Thickness = if name == "Attack" then 3 else 2
	ring.Parent = disc
	local icon = group(frame, 0.5, 0.5, 1, 0)
	icon.Name = "Icon"
	icon.ZIndex = 2
	ICONS[name](icon, color)

	-- points where the finger drags, from the rim outwards
	local arrow = group(frame, 0.5, 0.5, 1, 0)
	arrow.Name = "Arrow"
	arrow.Visible = false
	arrow.ZIndex = 4
	block(arrow, 1.12, 0.5, 0.4, 0.07, 0, color)
	chevron(arrow, 1.3, 0.5, 0.3, 0)

	local button: Button = {
		name = name,
		frame = frame,
		disc = disc,
		ring = ring,
		scale = scale,
		arrow = arrow,
		sweep = nil,
		halves = {},
		count = nil,
		pressed = 0,
	}
	if COOLDOWNS[name] then
		button.sweep, button.halves = sweepOf(frame)
		local count = Instance.new("TextLabel")
		count.Size = UDim2.fromScale(1, 1)
		count.BackgroundTransparency = 1
		count.Font = Enum.Font.GothamBold
		count.TextColor3 = LIGHT
		count.TextScaled = true
		count.Text = ""
		count.ZIndex = 5
		local pad = Instance.new("UIPadding")
		pad.PaddingTop, pad.PaddingBottom = UDim.new(0.3, 0), UDim.new(0.3, 0)
		pad.Parent = count
		count.Parent = button.sweep
		button.count = count
	end
	return button
end

local function makePanel(): Frame
	local bar = Instance.new("Frame")
	bar.Name = "Edit"
	bar.AnchorPoint = Vector2.new(0.5, 0)
	bar.Position = UDim2.new(0.5, 0, 0, 12)
	bar.Size = UDim2.fromOffset(300, 84)
	bar.BackgroundColor3 = INK
	bar.BackgroundTransparency = 0.1
	bar.Visible = false
	bar.Active = true
	bar.ZIndex = 20
	bar.Parent = area
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = bar
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, 0, 0, 30)
	label.Position = UDim2.fromOffset(0, 6)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamMedium
	label.TextSize = 15
	label.TextColor3 = LIGHT
	label.Text = "Drag the buttons where you want them"
	label.ZIndex = 21
	label.Parent = bar
	for i, text in { "Reset", "Done" } do
		local button = Instance.new("TextButton")
		button.Name = text
		button.Position = UDim2.fromOffset(12 + (i - 1) * 142, 38)
		button.Size = UDim2.fromOffset(134, 36)
		button.BackgroundColor3 = if text == "Done" then ACCENTS.Attack else Color3.fromRGB(58, 62, 80)
		button.TextColor3 = if text == "Done" then INK else LIGHT
		button.Font = Enum.Font.GothamBold
		button.TextSize = 15
		button.Text = text
		button.ZIndex = 21
		button.Parent = bar
		local edge = Instance.new("UICorner")
		edge.CornerRadius = UDim.new(0, 8)
		edge.Parent = button
		button.Activated:Connect(function()
			if text == "Done" then
				TouchController.editLayout(false)
			else
				local settings = table.clone(State.get("Settings"))
				settings.TouchLayout = {}
				State.set("Settings", settings)
			end
		end)
	end
	return bar
end

-- Layout ------------------------------------------------------------------------------------------
local function put(frame: GuiObject, spot: TouchLayout.Spot)
	frame.Position = UDim2.fromOffset(spot.x, spot.y)
	frame.Size = UDim2.fromOffset(spot.size, spot.size)
end

local function restStick()
	put(stickBase, layout.stick)
	stickKnob.Position = UDim2.fromScale(0.5, 0.5)
end

local function arrange()
	local size = area.AbsoluteSize
	if size.X < 50 or size.Y < 50 then
		return
	end
	layout = TouchLayout.compute(size.X, size.Y, State.setting("TouchScale"), State.setting("TouchLayout"))
	for name, button in buttons do
		put(button.frame, layout.buttons[name])
	end
	restStick()
	local opacity = math.clamp(State.setting("TouchOpacity"), 0.15, 1)
	for _, button in buttons do
		button.disc.BackgroundTransparency = 1 - 0.6 * opacity
		button.ring.Transparency = 1 - opacity
		for _, item in (button.frame:FindFirstChild("Icon") :: Frame):GetDescendants() do
			if item:IsA("Frame") and item:FindFirstChildOfClass("UICorner") then
				item.BackgroundTransparency = 1 - opacity
			end
		end
	end
	stickBase.BackgroundTransparency = 1 - 0.35 * opacity
	stickKnob.BackgroundTransparency = 1 - 0.8 * opacity
end

-- Fingers -----------------------------------------------------------------------------------------
local function localPoint(input: InputObject): Vector2
	return Vector2.new(input.Position.X, input.Position.Y) - area.AbsolutePosition
end

-- Returns the direction a held attack starts with
local function press(name: string): number?
	if name == "Heavy" then
		local angle = InputController.take()
		Intents.HeavyDown:Fire(angle)
		InputController.show(angle, true)
		return angle
	elseif name == "Block" then
		Intents.Block:Fire(true)
	elseif name == "Jump" then
		MovementController.holdJump(true)
		Intents.Jump:Fire()
	elseif name == "Dash" then
		InputController.dash()
	elseif name == "Special" then
		Intents.Special:Fire(-math.pi / 2)
	end
	return nil
end

-- cancelled: the controls went away under the finger, so nothing new may start
local function lift(finger: Finger, cancelled: boolean)
	local name = finger.job
	if name == "Attack" then
		if not cancelled then
			local angle = InputController.take(finger.angle)
			InputController.show(angle, false)
			Intents.Light:Fire(angle)
		end
	elseif name == "Heavy" then
		local angle = InputController.take(finger.angle)
		InputController.show(angle, false)
		Intents.HeavyUp:Fire(angle)
	elseif name == "Block" then
		Intents.Block:Fire(false)
	elseif name == "Jump" then
		MovementController.holdJump(false)
	elseif name == "Stick" then
		MovementController.stick(nil)
		restStick()
	end
	local button = buttons[name]
	if button then
		button.arrow.Visible = false
	end
end

local function moveStick(finger: Finger)
	local reach = layout.stick.size / 2
	local tilt = (finger.at - finger.start) / reach
	local length = tilt.Magnitude
	if length > 1 then
		-- the base follows a thumb that runs away, so turning round is always one short move
		finger.start = finger.at - tilt / length * reach
		stickBase.Position = UDim2.fromOffset(finger.start.X, finger.start.Y)
		tilt, length = tilt / length, 1
	end
	stickKnob.Position = UDim2.fromScale(0.5 + tilt.X * 0.5, 0.5 + tilt.Y * 0.5)
	if length < STICK_DEAD then
		MovementController.stick(Vector2.zero)
	else
		local strength = math.min((length - STICK_DEAD) / (0.75 - STICK_DEAD), 1)
		MovementController.stick(Vector2.new(tilt.X, -tilt.Y) / length * strength)
	end
end

local function taken(job: string): boolean
	for _, finger in fingers do
		if finger.job == job then
			return true
		end
	end
	return false
end

local function isPointer(input: InputObject): boolean
	-- the mouse may drag buttons too while the layout is being edited
	return input.UserInputType == Enum.UserInputType.Touch or (editing and input.UserInputType == Enum.UserInputType.MouseButton1)
end

local function began(input: InputObject, processed: boolean)
	if processed or not shown or not isPointer(input) then
		return
	end
	local at = localPoint(input)
	local name = TouchLayout.hit(layout, at.X, at.Y)
	if editing then
		if name then
			local spot = layout.buttons[name]
			fingers[input] = { job = name, start = at - Vector2.new(spot.x, spot.y), at = at, angle = nil }
		end
		return
	end
	if name then
		if not taken(name) then
			fingers[input] = { job = name, start = at, at = at, angle = press(name) }
		end
	elseif at.X < layout.stickArea and not taken("Stick") then
		local finger: Finger = { job = "Stick", start = at, at = at, angle = nil }
		fingers[input] = finger
		stickBase.Position = UDim2.fromOffset(at.X, at.Y)
		moveStick(finger)
	elseif not taken("Look") then
		fingers[input] = { job = "Look", start = at, at = at, angle = nil }
	end
end

local function dragTo(finger: Finger, at: Vector2)
	local before = finger.at
	finger.at = at
	if editing then
		if buttons[finger.job] then
			local target = at - finger.start
			TouchLayout.move(layout, finger.job, target.X, target.Y)
			put(buttons[finger.job].frame, layout.buttons[finger.job])
		end
	elseif finger.job == "Stick" then
		moveStick(finger)
	elseif finger.job == "Look" then
		CameraController.drag(at.X - before.X, at.Y - before.Y)
	elseif DRAGS[finger.job] then
		local way = at - finger.start
		local button = buttons[finger.job]
		if way.Magnitude > layout.buttons[finger.job].size * DRAG_START then
			local angle = math.atan2(-way.Y, way.X)
			finger.angle = angle
			button.arrow.Rotation = -math.deg(angle) -- turns clockwise on screen
			button.arrow.Visible = true
			InputController.show(angle, true)
		elseif finger.angle and finger.job == "Attack" then
			-- brought back to the middle: a plain swing after all
			finger.angle = nil
			button.arrow.Visible = false
		end
	end
end

local function changed(input: InputObject)
	local finger = fingers[input]
	if finger then
		dragTo(finger, localPoint(input))
	elseif editing and input.UserInputType == Enum.UserInputType.MouseMovement then
		for held, dragged in fingers do
			if held.UserInputType == Enum.UserInputType.MouseButton1 then
				dragTo(dragged, localPoint(input))
			end
		end
	end
end

local function ended(input: InputObject)
	local finger = fingers[input]
	if not finger then
		return
	end
	fingers[input] = nil
	if editing then
		if buttons[finger.job] then
			local settings = table.clone(State.get("Settings"))
			settings.TouchLayout = table.clone(settings.TouchLayout)
			settings.TouchLayout[finger.job] = TouchLayout.share(layout, finger.job)
			State.set("Settings", settings)
		end
		return
	end
	lift(finger, false)
end

local function dropAll()
	local held = fingers
	fingers = {}
	for _, finger in held do
		lift(finger, true)
	end
	MovementController.stick(nil)
end

-- Showing -----------------------------------------------------------------------------------------
local function refresh()
	local wanted = editing or (State.get("Device") == "Touch" and State.get("Fighting") == true and not State.get("MenuOpen"))
	if wanted ~= shown then
		shown = wanted
		gui.Enabled = wanted
		if wanted then
			arrange()
		else
			dropAll()
		end
	end
end

local function cooldown(name: string, now: number): (number, number)
	local entry = (State.get("Cooldowns") or {})[name]
	if typeof(entry) ~= "table" then
		return 0, 0
	end
	local from, length = entry.start or entry[1], entry.length or entry[2]
	if not from or not length or length <= 0 then
		return 0, 0
	end
	local left = from + length - now
	return math.clamp(left / length, 0, 1), left
end

local function update(dt: number)
	if not shown then
		return
	end
	local now = os.clock()
	for name, button in buttons do
		local target = if taken(name) then 1 else 0
		if button.pressed ~= target then
			local eased = button.pressed + (target - button.pressed) * (1 - math.exp(-28 * dt))
			button.pressed = if math.abs(eased - target) < 0.01 then target else eased
			button.scale.Scale = 1 - 0.1 * button.pressed
			button.disc.BackgroundColor3 = INK:Lerp(ACCENTS[name], 0.55 * button.pressed)
		end
		local sweep, count = button.sweep, button.count
		if sweep and count then
			local share, left = cooldown(name, now)
			sweep.Visible = share > 0
			if share > 0 then
				local turned = (1 - share) * 360
				button.halves[1].Rotation = math.min(turned, 180)
				button.halves[2].Rotation = math.max(turned, 180)
				local text = if left >= 1 then tostring(math.ceil(left)) else ""
				if count.Text ~= text then
					count.Text = text
				end
			end
		end
	end
end

-- Lets the player drag the buttons about; saved in Settings.TouchLayout
function TouchController.editLayout(on: boolean)
	if editing == on then
		return
	end
	dropAll()
	editing = on
	panel.Visible = on
	State.set("EditingTouch", on) -- so the settings screen can come back when the player is done
	refresh()
	arrange()
	if not on then
		Net.send("SaveSettings", State.get("Settings"))
	end
end

function TouchController.init()
	-- Roblox's own thumbstick and jump button would lie under ours
	GuiService.TouchControlsEnabled = false

	gui = Instance.new("ScreenGui")
	gui.Name = "TouchControls"
	gui.ResetOnSpawn = false
	gui.Enabled = false
	gui.DisplayOrder = 5
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets -- clear of notches and rounded corners
	area = Instance.new("Frame")
	area.Name = "Area"
	area.Size = UDim2.fromScale(1, 1)
	area.BackgroundTransparency = 1
	area.Parent = gui

	stickBase = Instance.new("Frame")
	stickBase.Name = "Stick"
	stickBase.AnchorPoint = Vector2.new(0.5, 0.5)
	stickBase.BackgroundColor3 = INK
	stickBase.Parent = area
	round(stickBase)
	local rim = Instance.new("UIStroke")
	rim.Color = LIGHT
	rim.Transparency = 0.6
	rim.Thickness = 2
	rim.Parent = stickBase
	stickKnob = block(stickBase, 0.5, 0.5, 0.42, 0.42, 0)

	for _, name in TouchLayout.ORDER do
		buttons[name] = makeButton(name)
	end
	panel = makePanel()
	task.spawn(function()
		gui.Parent = player:WaitForChild("PlayerGui")
	end)

	area:GetPropertyChangedSignal("AbsoluteSize"):Connect(arrange)
	State.on("Settings", arrange)
	for _, key in { "Device", "Fighting", "MenuOpen" } do
		State.on(key, refresh)
	end
	UserInputService.InputBegan:Connect(began)
	UserInputService.InputChanged:Connect(changed)
	UserInputService.InputEnded:Connect(ended)
end

function TouchController.start()
	RunService.RenderStepped:Connect(update)
end

return TouchController
