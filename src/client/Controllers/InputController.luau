--!strict
--[[
	Keyboard, mouse and gamepad. Turns them into Intents and works out which way a swing goes (Animation/SwingInput).
	Fingers are the business of TouchController, which uses the public functions at the end.

	Also owns the State key "Device", from what Roblox says the player prefers. "Fighting" is only read here: CombatController
	writes it.
]]
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Keys = require(script.Parent.Parent.Keys)
local State = require(script.Parent.Parent.State)
local Intents = require(script.Parent.Parent.Intents)
local SwingInput = require(script.Parent.Animation.SwingInput)
local CameraController = require(script.Parent.CameraController)
local MovementController = require(script.Parent.MovementController)

local InputController = {}

local Key, Kind = Enum.KeyCode, Enum.UserInputType

local DASH_BUFFER = 0.16 -- a second dash in the air waits this long for the landing
local STICK_MEMORY = 0.25 -- a flick of the right stick counts for this long
local AIM_STEP = 0.05 -- radians the direction must change before the indicator is told
local DOWN = -math.pi / 2 -- specials without a clear direction come down from above

local trail = SwingInput.trail()
local chooser = SwingInput.chooser()
local stickAngle: number?, stickAt = nil, -1e9
local heavyAngle: number? = nil -- set while the heavy attack is held
local blocking = false
local hooking = false
local sliding = false
local scoreboard = false
local dashUntil = -1e9
local shownAngle, shownHolding = 1e9, false

local function active(): boolean
	return State.get("Fighting") == true and not State.get("MenuOpen")
end

-- Direction ---------------------------------------------------------------------------------------
-- The direction the player is giving at this moment, or nil if there is none
local function given(): number?
	if State.setting("SwingMode") == "Movement" then
		local keys = MovementController.keys()
		return SwingInput.fromKeys(keys.X, keys.Y)
	end
	local now = os.clock()
	if State.get("Device") == "Gamepad" then
		return if now - stickAt < STICK_MEMORY then stickAngle else nil
	end
	return (SwingInput.read(trail, now))
end

-- The direction a swing would take right now
function InputController.swingAngle(): number
	return given() or SwingInput.alternate(chooser.last)
end

-- The same, and remembers it: the next plain swing goes to the other side. `angle` if the player chose one.
function InputController.take(angle: number?): number
	local result = angle or InputController.swingAngle()
	chooser.last, chooser.pressed = result, nil
	return result
end

-- Tells the on-screen indicator, but only when there is something new
function InputController.show(angle: number, holding: boolean)
	local off = math.abs((angle - shownAngle + math.pi) % (2 * math.pi) - math.pi)
	if holding ~= shownHolding or off > AIM_STEP then
		shownAngle, shownHolding = angle, holding
		Intents.Aiming:Fire(angle, holding)
	end
end

-- Actions -----------------------------------------------------------------------------------------
local function light()
	if State.setting("SwingMode") ~= "Movement" and State.get("Device") == "Keyboard" then
		local angle = SwingInput.press(chooser, trail, os.clock())
		if angle then
			Intents.Light:Fire(angle)
		end
		return -- else update() fires it, after a drag or a very short wait
	end
	Intents.Light:Fire(InputController.take())
end

local function heavyDown()
	if not heavyAngle then
		local angle = InputController.take()
		heavyAngle = angle
		Intents.HeavyDown:Fire(angle)
		InputController.show(angle, true)
	end
end

local function heavyUp()
	local angle = heavyAngle
	if angle then
		heavyAngle = nil
		Intents.HeavyUp:Fire(InputController.take(angle))
		InputController.show(angle, false)
	end
end

local function block(down: boolean)
	if blocking ~= down then
		blocking = down
		Intents.Block:Fire(down)
	end
end

function InputController.grapple(down: boolean)
	if hooking ~= down then
		hooking = down
		Intents.Grapple:Fire(down)
	end
end

function InputController.slide(down: boolean)
	if sliding ~= down then
		sliding = down
		Intents.Slide:Fire(down)
	end
end

local function showScoreboard(show: boolean)
	if scoreboard ~= show then
		scoreboard = show
		Intents.Scoreboard:Fire(show)
	end
end

-- Dashes in the walking direction, or forward. CombatController keeps one that comes too early for its cooldown or a stun; the
-- one thing it turns down for good is a second dash in the air, so that one is kept here until the feet touch the ground.
function InputController.dash()
	dashUntil = os.clock() + DASH_BUFFER
end

local function tryDash(now: number)
	if now < dashUntil and MovementController.canDash() then
		dashUntil = -1e9
		local way = MovementController.direction()
		Intents.Dash:Fire(if way.Magnitude > 0.1 then way.Unit else Vector3.zero)
	end
end

local function jump(down: boolean)
	MovementController.holdJump(down)
	if down then
		Intents.Jump:Fire()
	end
end

local function letGo()
	heavyUp()
	block(false)
	InputController.grapple(false)
	InputController.slide(false)
	MovementController.holdJump(false)
	chooser.pressed = nil
	dashUntil = -1e9
end

-- Bindings ----------------------------------------------------------------------------------------
-- pressed, let go. Nothing here runs unless the player is fighting and no menu is open.
type Binding = { down: () -> (), up: (() -> ())? }
local BLOCK: Binding = {
	down = function()
		block(true)
	end,
	up = function()
		block(false)
	end,
}
local HEAVY: Binding = { down = heavyDown, up = heavyUp }
local JUMP: Binding = {
	down = function()
		jump(true)
	end,
	up = function()
		jump(false)
	end,
}
local SPECIAL: Binding = {
	down = function()
		Intents.Special:Fire(given() or DOWN)
	end,
}
local DASH: Binding = {
	down = function()
		InputController.dash()
	end,
}
local GRAPPLE: Binding = {
	down = function()
		InputController.grapple(true)
	end,
	up = function()
		InputController.grapple(false)
	end,
}
local SLIDE: Binding = {
	down = function()
		InputController.slide(true)
	end,
	up = function()
		InputController.slide(false)
	end,
}
local INSPECT: Binding = {
	down = function()
		Intents.Inspect:Fire()
	end,
}
local SPRINT: Binding = { down = MovementController.toggleSprint }
local LIGHT: Binding = { down = light }

-- Keyboard: by what Keys calls them; which key that is, the player can change
local ACTIONS: { [string]: Binding } = {
	Special = SPECIAL,
	Heavy = HEAVY,
	Grapple = GRAPPLE,
	Dash = DASH,
	Jump = JUMP,
	Slide = SLIDE,
	Inspect = INSPECT,
	Sprint = SPRINT,
}
local keyboard: { [string]: string } = {} -- name of a key -> action
local BUTTONS: { [Enum.KeyCode]: Binding } = {
	[Key.ButtonR2] = LIGHT,
	[Key.ButtonR1] = HEAVY,
	[Key.ButtonL2] = BLOCK,
	[Key.ButtonL1] = GRAPPLE,
	[Key.ButtonB] = DASH,
	[Key.ButtonA] = JUMP,
	[Key.ButtonY] = SPECIAL,
	[Key.ButtonL3] = SPRINT,
	[Key.ButtonR3] = SLIDE, -- held by the thumb that looks around
	[Key.DPadUp] = INSPECT,
}
local MOUSE: { [Enum.UserInputType]: Binding } = {
	[Kind.MouseButton1] = LIGHT,
	[Kind.MouseButton2] = BLOCK,
}
local NEXT_KEYS: { [Enum.KeyCode]: boolean } = { [Key.Space] = true, [Key.ButtonA] = true }
local SCOREBOARD_KEYS: { [Enum.KeyCode]: boolean } = { [Key.Tab] = true, [Key.DPadDown] = true }

local function bindingOf(input: InputObject): Binding?
	return MOUSE[input.UserInputType] or BUTTONS[input.KeyCode] or ACTIONS[keyboard[input.KeyCode.Name] or ""]
end

local function isGamepad(input: InputObject): boolean
	return input.UserInputType.Name:sub(1, 7) == "Gamepad"
end

local function began(input: InputObject, processed: boolean)
	-- Roblox's own player list listens to Tab as well and marks it as used
	if SCOREBOARD_KEYS[input.KeyCode] then
		if not UserInputService:GetFocusedTextBox() and not State.get("MenuOpen") then
			showScoreboard(true)
		end
		return
	end
	if not active() then
		if
			NEXT_KEYS[input.KeyCode]
			and State.get("Watching")
			and not State.get("MenuOpen")
			and not UserInputService:GetFocusedTextBox()
		then
			Intents.WatchNext:Fire()
		end
		return
	end
	-- Walking controls bind some gamepad buttons too; a press only belongs to the interface while something is selected
	if if isGamepad(input) then GuiService.SelectedObject ~= nil else processed then
		return
	end
	local binding = bindingOf(input)
	if binding then
		binding.down()
	end
end

local function ended(input: InputObject)
	if SCOREBOARD_KEYS[input.KeyCode] then
		showScoreboard(false)
		return
	end
	local binding = bindingOf(input)
	if binding and binding.up then
		binding.up()
	end
end

local function changed(input: InputObject)
	if input.UserInputType == Kind.MouseMovement then
		if CameraController.locked() then
			SwingInput.push(trail, os.clock(), input.Delta.X, input.Delta.Y)
		end
	elseif input.KeyCode == Key.Thumbstick2 then
		local tilt = input.Position
		if tilt.X * tilt.X + tilt.Y * tilt.Y > 0.3 then
			stickAngle, stickAt = math.atan2(tilt.Y, tilt.X), os.clock()
		end
	end
end

-- State -------------------------------------------------------------------------------------------
local function readDevice()
	local preferred = UserInputService.PreferredInput
	State.set(
		"Device",
		if preferred == Enum.PreferredInput.Touch
			then "Touch"
			elseif preferred == Enum.PreferredInput.KeyboardAndMouse then "Keyboard"
			else "Gamepad"
	)
end

local wasActive = false
local function update()
	local now = os.clock()
	local isActive = active()
	if wasActive and not isActive then
		letGo()
	end
	wasActive = isActive
	if not isActive then
		return
	end

	local waited = SwingInput.waiting(chooser, trail, now)
	if waited then
		Intents.Light:Fire(waited)
	end
	tryDash(now)

	if State.get("Device") ~= "Touch" then
		local angle = given()
		if heavyAngle then
			heavyAngle = angle or heavyAngle
			InputController.show(heavyAngle :: number, true)
		elseif angle then
			InputController.show(angle, false)
		end
	end
end

function InputController.init()
	State.on("Settings", function()
		local new = Keys.map()
		for key, action in new do
			if keyboard[key] ~= action then
				letGo() -- nothing stays held because its key means something else now
				break
			end
		end
		keyboard = new
	end)
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(readDevice)
	readDevice()

	UserInputService.InputBegan:Connect(began)
	UserInputService.InputEnded:Connect(ended)
	UserInputService.InputChanged:Connect(changed)
	-- Keys let go while the window is not looking are never reported
	UserInputService.WindowFocusReleased:Connect(function()
		letGo()
		showScoreboard(false)
	end)
	UserInputService.TextBoxFocused:Connect(letGo)
end

function InputController.start()
	RunService:BindToRenderStep("ArenaInput", Enum.RenderPriority.Input.Value + 1, update)
end

return InputController
