--!strict
--[[
	Controls for phones and tablets: a thumbstick that appears under the left thumb, camera by dragging on the right,
	and round buttons in the right corner. Where the buttons go is worked out in Animation/TouchLayout.

	Every finger is followed by its own InputObject from the moment it touches down, and keeps the job it started with. So a thumb
	that slides off a button does not turn the camera, and any number of buttons can be held while walking and looking.
	The buttons are plain frames that take no input themselves; one place decides what a touch means.

	How they look comes from the interface: UI/Kit draws the same dials as on a computer, UI/Icons the pictures.
]]
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)
local WeaponConfig = require(Shared.WeaponConfig)
local State = require(script.Parent.Parent.State)
local Intents = require(script.Parent.Parent.Intents)
local TouchLayout = require(script.Parent.Animation.TouchLayout)
local CameraController = require(script.Parent.CameraController)
local InputController = require(script.Parent.InputController)
local MovementController = require(script.Parent.MovementController)
local UI = script.Parent.Parent.UI
local Format = require(UI.Format)
local Icons = require(UI.Icons)
local Kit = require(UI.Kit)
local Layout = require(UI.Layout)
local Root = require(UI.Root)
local Theme = require(UI.Theme)

local TouchController = {}

local player = Players.LocalPlayer

local Color = Theme.Color
local LOOKS: { [string]: { icon: string, color: Color3 } } = {
	Attack = { icon = "Weapons", color = Color.Gold }, -- shows the weapon as soon as there is one
	Heavy = { icon = "Heavy", color = Color.GoldDeep },
	Special = { icon = "Special:Greatsword", color = Color.Gold }, -- takes the picture and colour of the weapon
	Block = { icon = "Shield", color = Color.Guard },
	Dash = { icon = "Dash", color = Color.Info },
	Jump = { icon = "Jump", color = Color.Text },
	Grapple = { icon = "Grapple", color = Color.Good },
	Slide = { icon = "Slide", color = Color.Text },
}
local FACE = 100 -- buttons are drawn this large, and a UIScale brings them to size
local COOLDOWNS: { [string]: boolean } = { Special = true, Dash = true, Grapple = true }
local DRAGS: { [string]: boolean } = { Attack = true, Heavy = true }
local DRAG_START = 0.2 -- of the button's size, before a moved finger counts as a direction
local STICK_DEAD = 0.12

type Button = {
	name: string,
	frame: Frame, -- place and size on the screen
	scale: UIScale,
	dial: Kit.Dial,
	arrow: Frame,
	pressed: number, -- 0 to 1, eased
}
type Finger = { job: string, start: Vector2, at: Vector2, angle: number? }

local gui: ScreenGui
local area: Frame
local stickBase: Frame
local stickKnob: Frame
local stickRim: UIStroke
local knobRim: UIStroke
local panel: Frame? -- the bar with Reset and Done
local buttons: { [string]: Button } = {}
local layout: TouchLayout.Layout = TouchLayout.compute(812, 375, 1)
local fingers: { [InputObject]: Finger } = {}
local editing = false
local shown = false

-- Drawing -----------------------------------------------------------------------------------------
local MIDDLE = { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5) }

local function makeButton(name: string): Button
	local look = LOOKS[name]
	local frame = Kit.frame(area, { Name = name, AnchorPoint = Vector2.new(0.5, 0.5) })
	local face = Kit.frame(frame, MIDDLE)
	face.Name = "Face"
	face.Size = UDim2.fromOffset(FACE, FACE)
	local scale = Kit.new("UIScale", {}, face) :: UIScale
	local dial = Kit.dial(face, FACE, look.icon, look.color, MIDDLE, true)

	-- points where the finger drags, from the rim outwards
	local arrow = Kit.frame(face, MIDDLE)
	arrow.Name = "Arrow"
	arrow.Size = UDim2.fromScale(1, 1)
	arrow.Visible = false
	arrow.ZIndex = 4
	Icons.make(arrow, "Aim", 48, look.color, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(1.28, 0.5) })

	return { name = name, frame = frame, scale = scale, dial = dial, arrow = arrow, pressed = 0 }
end

local function showWeapon()
	local def = (WeaponConfig.Weapons :: any)[State.get("Weapon")]
	if def then
		buttons.Attack.dial.setIcon(def.id, LOOKS.Attack.color)
		buttons.Special.dial.setIcon("Special:" .. def.id, def.color)
	end
end

local function makeStick()
	stickBase = Kit.frame(area, { Name = "Stick", AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = Color.Surface })
	Kit.round(stickBase)
	stickRim = Kit.stroke(stickBase, Color.Text, 2)
	stickKnob = Kit.frame(stickBase, MIDDLE)
	stickKnob.Name = "Knob"
	stickKnob.BackgroundColor3 = Color.Bright
	stickKnob.Size = UDim2.fromScale(0.42, 0.42)
	Kit.round(stickKnob)
	knobRim = Kit.stroke(stickKnob, Color.Text, 2)
	Kit.diamond(stickKnob, 0, Color.Text, { Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.26, 0.26) })
end

-- The bar for moving the buttons about. In units like the rest of the interface, so it is as large as the menus are.
local function showPanel()
	if panel then
		panel:Destroy()
		panel = nil
	end
	if not editing then
		return
	end
	local canvas = Root.canvas()
	local compact = canvas.compact
	local gap = if compact then 8 else 12
	local textSize = if compact then 12 else 17
	local textWidth = if compact then 128 else 190
	local buttonWidth = if compact then 84 else 128
	local tall = math.max(canvas.target, if compact then 44 else 56)
	local width = gap * 5 + textWidth + buttonWidth * 2
	-- in the middle, unless Roblox's own buttons at the top left are in the way
	local x = math.max(canvas.width / 2 - width / 2, canvas.barLeft + 8)
	local holder = Kit.frame(area, { Name = "Edit", Size = UDim2.fromScale(1 / canvas.scale, 1 / canvas.scale), ZIndex = 20 })
	Kit.new("UIScale", { Scale = canvas.scale }, holder)
	local bar = Kit.panel(holder, {
		Name = "Bar",
		Position = UDim2.fromOffset(math.max(math.min(x, canvas.width - 8 - width), 0), 8),
		Size = UDim2.fromOffset(width, tall + gap * 2),
		Active = true, -- a finger on it does not take hold of a button behind it
	}, { radius = 10 })
	Kit.text(bar, "Drag the buttons where you want them", textSize, {
		Position = UDim2.fromOffset(gap * 2, 0),
		Size = UDim2.new(0, textWidth, 1, 0),
		TextWrapped = true,
		FontFace = Theme.Font.Strong,
	})
	local function button(index: number, text: string, style: Kit.ButtonStyle, onActivate: () -> ())
		Kit.button(bar, {
			text = text,
			style = style,
			textSize = if compact then 14 else 20,
			onActivate = onActivate,
			props = {
				Position = UDim2.fromOffset(gap * 3 + textWidth + (index - 1) * (buttonWidth + gap), gap),
				Size = UDim2.fromOffset(buttonWidth, tall),
			},
		})
	end
	button(1, "Reset", "Secondary", function()
		local settings = table.clone(State.get("Settings"))
		settings.TouchLayout = {}
		State.set("Settings", settings)
	end)
	button(2, "Done", "Primary", function()
		TouchController.editLayout(false)
	end)
	panel = holder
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
	-- not so large that they cover the standings or the news
	local scale = math.min(State.setting("TouchScale"), Layout.touchLimit(Layout.canvas(size.X, size.Y, true, 0, 0)))
	layout = TouchLayout.compute(size.X, size.Y, scale, State.setting("TouchLayout"))
	for name, button in buttons do
		put(button.frame, layout.buttons[name])
	end
	restStick()
	-- a little stronger than the number says: icons are made of overlapping shapes, which show when they are see-through
	local opacity = math.min(math.clamp(State.setting("TouchOpacity"), 0.15, 1) * 1.2, 1)
	for name, button in buttons do
		button.scale.Scale = layout.buttons[name].size / FACE * (1 - 0.1 * button.pressed)
		button.dial.setOpacity(opacity)
	end
	stickBase.BackgroundTransparency = 1 - 0.4 * opacity
	stickRim.Transparency = 1 - 0.45 * opacity
	stickKnob.BackgroundTransparency = 1 - 0.8 * opacity
	knobRim.Transparency = 1 - opacity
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
	elseif name == "Grapple" then
		InputController.grapple(true)
	elseif name == "Slide" then
		InputController.slide(true)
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
	elseif name == "Grapple" then
		InputController.grapple(false)
	elseif name == "Slide" then
		InputController.slide(false)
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
	elseif finger.job == "Look" or finger.job == "Grapple" or finger.job == "Slide" then
		-- the thumb that holds the rope, or a slide, can look around meanwhile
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
			button.scale.Scale = layout.buttons[name].size / FACE * (1 - 0.1 * button.pressed)
			button.dial.setPressed(button.pressed)
			button.frame.ZIndex = if button.pressed > 0 then 2 else 1 -- its arrow points across the neighbours
		end
		if COOLDOWNS[name] then
			local share, left = cooldown(name, now)
			button.dial.setReady(share <= 0)
			if share > 0 then
				button.dial.setShare(1 - share)
				button.dial.setText(Format.cooldown(left))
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
	-- while editing, above the match display and its messages: every button can be seen and the bar can be tapped
	gui.DisplayOrder = if on then Theme.Order.TouchEdit else Theme.Order.Touch
	showPanel()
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
	gui.DisplayOrder = Theme.Order.Touch
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets -- clear of notches and rounded corners
	area = Instance.new("Frame")
	area.Name = "Area"
	area.Size = UDim2.fromScale(1, 1)
	area.BackgroundTransparency = 1
	area.Parent = gui

	makeStick()
	for _, name in TouchLayout.ORDER do
		buttons[name] = makeButton(name)
	end
	task.spawn(function()
		gui.Parent = player:WaitForChild("PlayerGui")
	end)

	area:GetPropertyChangedSignal("AbsoluteSize"):Connect(arrange)
	State.on("Settings", arrange)
	State.on("Weapon", showWeapon)
	Root.Changed:Connect(showPanel)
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
