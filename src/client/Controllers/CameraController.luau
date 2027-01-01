--!strict
--[[
	Third-person camera of our own. The aim turns with the mouse at once and without smoothing; only the position is smoothed,
	so aiming feels exact while running over bumps does not shake the picture.

	Three things it can show: the own fighter, the place of an elimination for a moment, and a slow flight round the arena.
	CameraType is Scriptable, which makes Roblox's camera scripts step aside; the walking controls keep working, because they
	only read workspace.CurrentCamera.
]]
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ArenaPlaces = require(Shared.Util.ArenaPlaces)
local GameConfig = require(Shared.GameConfig)
local Swing = require(Shared.Util.Swing)
local SceneController = require(script.Parent.SceneController)
local Intents = require(script.Parent.Parent.Intents)
local State = require(script.Parent.Parent.State)

local CameraController = {}

local player = Players.LocalPlayer

local DISTANCE = 15
local FOCUS = Vector3.new(0, 2.1, 0) -- above the root part: roughly the head
local SHOULDER = Vector3.new(1.7, 0.7, 0)
local PITCH_LOW, PITCH_HIGH = math.rad(-72), math.rad(58)
local RADIUS = 0.45 -- of the ball that is moved from the head to the camera to find walls
local FOLLOW_FLAT, FOLLOW_UP = 24, 15 -- a second; higher sticks closer to the fighter
local LOW, LOW_SPEED = 1.3, 11 -- studs the view sinks in a slide, and how quickly
local MAX_LAG = 3 -- studs the picture may fall behind a launched fighter
local EASE_OUT = 5 -- how fast the camera moves back out after a wall
local HIDE_NEAR = 4.5 -- the own body fades when the camera is pushed this close

local MOUSE = math.rad(0.42) -- a pixel
local TOUCH = math.rad(0.36)
local STICK = math.rad(210) -- a second at full tilt
local STICK_DEAD = 0.14

local ORBIT_SPEED = 0.05
local ELIMINATED_LOOK = 2.3 -- seconds
local BASE_FOV = 74
local STAGE_FOV = 50 -- whatever the setting says: the menu is laid out around this picture

local yaw, pitch = 0, math.rad(-14)
local position: Vector3? = nil -- smoothed root position
local followSince = 0
local distance = DISTANCE
local shoulder = 1 -- share of the shoulder offset that fits next to a wall
local stick = Vector2.zero
local crouched, sunk = false, 0 -- in a slide; how much of it the view has done, 0 to 1
local trauma = 0
local kicks: { { degrees: number, seconds: number, at: number } } = {}
local fov = BASE_FOV
local fade = 0 -- transparency of the own body, as last written
local character: Model? = nil

type Look = { at: number, from: CFrame, killer: Model? }
local look: Look? = nil
local orbit = 0
local orbitBlend = 0 -- 0 to 1: how far the picture has moved from where it was into the orbit
local orbitFrom = CFrame.new()
local mode = ""
local scene: SceneController.Scene? = nil -- what the camera circles in; another one is cut to, never flown to
local staged = false -- it stands still in front of the own fighter (MenuAvatar) and does not circle
local calm = false -- Roblox's "reduce motion" setting: no shake, no change of the field of view

local rays = RaycastParams.new()
rays.FilterType = Enum.RaycastFilterType.Exclude
rays.RespectCanCollide = true

-- Turns the view. Radians; positive x looks right, positive y looks up. Touch and other devices call this too.
function CameraController.turn(x: number, y: number)
	if State.setting("InvertY") then
		y = -y
	end
	yaw = (yaw - x + math.pi) % (2 * math.pi) - math.pi
	pitch = math.clamp(pitch + y, PITCH_LOW, PITCH_HIGH)
end

-- A finger moved this many pixels
function CameraController.drag(dx: number, dy: number)
	local k = TOUCH * State.setting("TouchSensitivity")
	CameraController.turn(dx * k, -dy * k * 0.8)
end

-- yaw, pitch
function CameraController.aim(): (number, number)
	return yaw, pitch
end

-- 0 to 1
function CameraController.shake(strength: number)
	if calm then
		return
	end
	trauma = math.min(trauma + math.clamp(strength, 0, 1), 1)
end

-- A short change of field of view
function CameraController.kick(degrees: number, seconds: number)
	if calm then
		return
	end
	if #kicks >= 6 then
		table.remove(kicks, 1)
	end
	table.insert(kicks, { degrees = degrees, seconds = math.max(seconds, 0.05), at = os.clock() })
end

-- Down close to the ground, and up again
function CameraController.crouch(on: boolean)
	crouched = on
end

-- Is the mouse held in the middle right now?
function CameraController.locked(): boolean
	return State.get("Fighting") == true and not State.get("MenuOpen") and State.get("Device") ~= "Touch"
end

local function setBodyFade(amount: number)
	amount = math.round(amount * 20) / 20
	local own = character
	if amount == fade or not own then
		return
	end
	fade = amount
	for _, item in own:GetDescendants() do
		if item:IsA("BasePart") or item:IsA("Decal") then
			(item :: any).LocalTransparencyModifier = amount
		end
	end
end

local function rootOf(model: Model?): BasePart?
	return if model then model:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
end

-- How far a ball can travel before it touches something solid
local function clear(from: Vector3, way: Vector3): number
	local length = way.Magnitude
	if length < 0.01 then
		return length
	end
	local hit = workspace:Spherecast(from, RADIUS, way, rays)
	return if hit then hit.Distance else length
end

local function noise(seed: number, now: number): number
	return math.noise(seed, now * 14) * 2
end

-- Shake and field of view are added at the end and never change the aim
local function finish(camera: Camera, view: CFrame, dt: number, wideness: number)
	local now = os.clock()
	local amount = trauma * trauma * State.setting("CameraShake")
	trauma = math.max(trauma - dt * 1.9, 0)
	if amount > 0.001 then
		view *= CFrame.new(noise(1, now) * amount * 0.45, noise(2, now) * amount * 0.45, 0) * CFrame.Angles(
			noise(3, now) * amount * 0.045,
			noise(4, now) * amount * 0.045,
			noise(5, now) * amount * 0.07
		)
	end
	local base = State.setting("FieldOfView") + wideness
	fov += (base - fov) * (1 - math.exp(-7 * dt))
	local extra = 0
	for i = #kicks, 1, -1 do
		local kick = kicks[i]
		local k = (now - kick.at) / kick.seconds
		if k >= 1 then
			table.remove(kicks, i)
		else
			extra += kick.degrees * (1 - k) * (1 - k)
		end
	end
	camera.FieldOfView = math.clamp(fov + extra, 40, 110)
	camera.CFrame = view
	camera.Focus = view * CFrame.new(0, 0, -distance)
end

local function follow(camera: Camera, root: BasePart, dt: number)
	local there = root.Position
	local velocity = root.AssemblyLinearVelocity
	local at = position
	if not at or (there - at).Magnitude > 40 then
		at = there -- spawned or moved by the server: no flight across the arena
		if os.clock() - followSince < 1.5 then
			-- the place of a spawn can arrive after the character itself
			yaw = Swing.yawOf(root.CFrame.LookVector)
		end
	else
		local gap = there - at
		local flat = 1 - math.exp(-FOLLOW_FLAT * dt)
		local up = 1 - math.exp(-FOLLOW_UP * dt)
		at += Vector3.new(gap.X * flat, gap.Y * up, gap.Z * flat)
		local lag = there - at
		if lag.Magnitude > MAX_LAG then
			at = there - lag.Unit * MAX_LAG
		end
	end
	position = at

	-- The ball starts inside the fighter's own room, which is free by definition, and first moves sideways, then back.
	local turn = CFrame.fromOrientation(pitch, yaw, 0)
	sunk += ((if crouched then 1 else 0) - sunk) * (1 - math.exp(-LOW_SPEED * dt))
	local head = at + FOCUS - Vector3.new(0, LOW * sunk, 0)
	local side = turn:VectorToWorldSpace(SHOULDER)
	local free = clear(head, side) / side.Magnitude
	shoulder = if free < shoulder then free else shoulder + (free - shoulder) * (1 - math.exp(-EASE_OUT * dt))
	local pivot = head + side * shoulder
	local back = turn.LookVector * -DISTANCE
	local room = clear(pivot, back)
	distance = if room < distance then room else distance + (room - distance) * (1 - math.exp(-EASE_OUT * dt))
	setBodyFade(math.clamp((HIDE_NEAR - distance) / (HIDE_NEAR - 2), 0, 1))

	local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
	local walk, sprint = GameConfig.Movement.Walk, GameConfig.Movement.Sprint
	local wide = 5 * math.clamp((speed - walk) / (sprint - walk), 0, 1) + 11 * math.clamp((velocity.Magnitude - 40) / 60, 0, 1)
	finish(camera, turn + pivot + turn.LookVector * -distance, dt, if calm then 0 else wide)
end

local function lookAtKiller(camera: Camera, eliminated: Look, dt: number)
	local k = os.clock() - eliminated.at
	local killer = rootOf(eliminated.killer)
	local target = if killer and killer.Parent then killer.Position + FOCUS else eliminated.from.Position + eliminated.from.LookVector * 40
	-- back off a little and turn towards whoever did it
	local from = eliminated.from
	local away = from.Position + Vector3.new(0, 5 * math.min(k, 1.5), 0)
	local wanted = CFrame.lookAt(away, target)
	local turned = camera.CFrame.Rotation:Lerp(wanted.Rotation, 1 - math.exp(-4 * dt))
	finish(camera, turned + camera.CFrame.Position:Lerp(away, 1 - math.exp(-4 * dt)), dt, -6)
end

-- Out until the next round of a duel: over the shoulder of somebody who still fights, a teammate as long as there is one.
-- It stays with the same one until they are out as well or the player asks for the next.
local watchedId: number? = nil
local watchNext = false
local function watched(): Model?
	local match = State.get("Match")
	local fighters = workspace:FindFirstChild("Fighters")
	if not match or match.mode ~= "DUEL" or match.phase ~= "Active" or not match.inMatch or not fighters then
		return nil
	end
	local own = if character then character:GetAttribute("Team") else nil
	local friends: { Model }, others: { Model } = {}, {}
	for _, model in fighters:GetChildren() do
		if model:IsA("Model") and model ~= character and model:GetAttribute("State") ~= "Dead" and rootOf(model) then
			table.insert(if own and model:GetAttribute("Team") == own then friends else others, model)
		end
	end
	local list = if #friends > 0 then friends else others
	local function idOf(model: Model): number
		return model:GetAttribute("FighterId") or 0
	end
	table.sort(list, function(a, b)
		return idOf(a) < idOf(b)
	end)
	local at = 1
	for i, model in list do
		if idOf(model) == watchedId then
			at = if watchNext then i % #list + 1 else i
		end
	end
	watchNext = false
	local found = list[at]
	watchedId = if found then idOf(found) else nil
	return found
end

local function watch(camera: Camera, model: Model, root: BasePart, dt: number)
	local turn = CFrame.fromOrientation(math.rad(-18), model:GetAttribute("AimYaw") or 0, 0)
	local rotation = camera.CFrame.Rotation:Lerp(turn, 1 - math.exp(-3 * dt))
	local wanted = root.Position + FOCUS - rotation.LookVector * 15
	finish(camera, rotation + camera.CFrame.Position:Lerp(wanted, 1 - math.exp(-8 * dt)), dt, 0)
end

local function circle(camera: Camera, dt: number)
	local now = SceneController.current()
	if not now then
		return
	end
	local stage = if State.get("Stage") then now.stage else nil
	if staged ~= (stage ~= nil) then
		staged = stage ~= nil
		orbitBlend, orbitFrom = 0, camera.CFrame
	end
	if now ~= scene then
		scene, orbitBlend = now, 1
		fov = if stage then STAGE_FOV else State.setting("FieldOfView")
	end
	orbit += dt * ORBIT_SPEED
	orbitBlend = math.min(orbitBlend + dt / 1.6, 1)
	local eye, middle = now.eye, now.look
	local out = Vector3.new(eye.X - middle.X, 0, eye.Z - middle.Z)
	local angle = math.atan2(out.Z, out.X) + orbit
	local at = Vector3.new(
		middle.X + math.cos(angle) * out.Magnitude,
		eye.Y + math.sin(orbit * 1.7) * 8,
		middle.Z + math.sin(angle) * out.Magnitude
	)
	local view = CFrame.lookAt(at, middle)
	if stage then
		-- hardly moving, like somebody holding it
		local sway = if calm then 0 else 0.12
		local drift = Vector3.new(math.sin(orbit * 9), math.sin(orbit * 13) * 0.6, 0) * sway
		view = CFrame.lookAt(stage.eye, stage.look) * CFrame.new(drift)
	end
	if orbitBlend < 1 then
		view = orbitFrom:Lerp(view, Swing.ease(orbitBlend))
	end
	finish(camera, view, dt, if stage then STAGE_FOV - State.setting("FieldOfView") else 0)
end

local function readDevices(dt: number)
	local lock = CameraController.locked()
	UserInputService.MouseBehavior = if lock then Enum.MouseBehavior.LockCenter else Enum.MouseBehavior.Default
	UserInputService.MouseIconEnabled = not lock
	if not lock then
		return
	end
	local delta = UserInputService:GetMouseDelta()
	if delta.X ~= 0 or delta.Y ~= 0 then
		local k = MOUSE * State.setting("Sensitivity")
		CameraController.turn(delta.X * k, -delta.Y * k * 0.85)
	end
	local tilt = stick.Magnitude
	if tilt > STICK_DEAD then
		-- gentle near the middle, fast at the edge
		local strength = ((math.min(tilt, 1) - STICK_DEAD) / (1 - STICK_DEAD)) ^ 1.7
		local way = stick / tilt * strength * STICK * State.setting("Sensitivity") * dt
		CameraController.turn(way.X, way.Y * 0.7)
	end
end

local function update(dt: number)
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	-- Roblox puts it back to Custom whenever a character is made
	if camera.CameraType ~= Enum.CameraType.Scriptable then
		camera.CameraType = Enum.CameraType.Scriptable
	end
	readDevices(dt)

	local root = rootOf(character)
	local fighting = State.get("Fighting") == true and root ~= nil
	local eliminated = look
	if eliminated and (fighting or os.clock() - eliminated.at > ELIMINATED_LOOK or not SceneController.playing()) then
		look, eliminated = nil, nil
	end
	local other = if fighting or eliminated then nil else watched()
	local otherRoot = rootOf(other)
	local now = if fighting then "Follow" elseif eliminated then "Look" elseif otherRoot then "Watch" else "Orbit"
	State.set("Watching", if now == "Watch" then other else nil)
	if now ~= mode then
		if now == "Follow" and root then
			scene = SceneController.current() -- once out, the camera flies from here into its circle
			-- start behind the fighter, facing where it was put down to face
			yaw, pitch = Swing.yawOf(root.CFrame.LookVector), math.rad(-14)
			position, distance, shoulder = nil, DISTANCE * 0.6, 1
			followSince = os.clock()
		elseif now == "Orbit" then
			orbitBlend = if mode == "" then 1 else 0
			orbitFrom = camera.CFrame
		end
		mode = now
	end
	if now == "Follow" and root then
		follow(camera, root, dt)
	elseif eliminated then
		lookAtKiller(camera, eliminated, dt)
	elseif other and otherRoot then
		watch(camera, other, otherRoot, dt)
	else
		circle(camera, dt)
	end
end

local function setCharacter(model: Model?)
	character, fade = model, 0
end

function CameraController.init()
	player.CharacterAdded:Connect(setCharacter)
	player.CharacterRemoving:Connect(function(model)
		if character == model then
			setCharacter(nil)
		end
	end)
	setCharacter(player.Character)

	UserInputService.InputChanged:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.Thumbstick2 then
			stick = Vector2.new(input.Position.X, input.Position.Y)
		end
	end)
	UserInputService.GamepadDisconnected:Connect(function()
		stick = Vector2.zero
	end)

	Intents.WatchNext:Connect(function()
		watchNext = true
	end)
	State.CombatFx:Connect(function(fx: any)
		if fx.k ~= "Elim" or fx.victim ~= player.UserId then
			return
		end
		local killer: Model? = nil
		local fighters = workspace:FindFirstChild("Fighters")
		if fx.killer and fx.killer ~= fx.victim and fighters then
			for _, model in fighters:GetChildren() do
				if model:IsA("Model") and model:GetAttribute("FighterId") == fx.killer then
					killer = model
				end
			end
		end
		local camera = workspace.CurrentCamera
		look = {
			at = os.clock(),
			from = if camera then camera.CFrame else CFrame.identity,
			killer = killer,
		}
	end)
end

function CameraController.start()
	ArenaPlaces.arena(function(arena)
		-- fighters never block the view, whoever stands behind the player; floating hook points are flown through
		rays.FilterDescendantsInstances = { workspace:WaitForChild("Fighters"), (arena :: any).Hooks }
	end)
	calm = GuiService.ReducedMotionEnabled
	RunService:BindToRenderStep("ArenaCamera", Enum.RenderPriority.Camera.Value, update)
end

return CameraController
