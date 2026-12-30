--!strict
--[[
	Moves the own character. Nothing here is trusted by the server: MovementService and KnockbackService check the result.

	The Humanoid still does the walking (hip height, slopes, walls, riding on platforms). What it gets wrong for this game is
	everything fast: it brakes hard in the air and pulls a launched fighter back to walking speed. So in the air, in a dash and
	while flying from a hit or hanging on a rope, this module works out the velocity itself and tells the Humanoid that this is exactly the speed it
	wants. A Humanoid that already has the speed it wants applies no force. Because the real velocity is read back every step,
	walls, wind and other pushes keep working.

	Order in a frame: Roblox's control script sets a walking direction (RenderStep), then this module decides (PreSimulation),
	then physics runs.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.GameConfig)
local Maid = require(Shared.Util.Maid)
local Net = require(Shared.Net)
local Rope = require(Shared.Util.Rope)
local Signal = require(Shared.Util.Signal)
local Swing = require(Shared.Util.Swing)
local WeaponConfig = require(Shared.WeaponConfig)
local State = require(script.Parent.Parent.State)
local Intents = require(script.Parent.Parent.Intents)
local CameraController = require(script.Parent.CameraController)
local CombatRules = require(Shared.Util.CombatRules)
local Types = require(Shared.Types)

local MovementController = {}

-- (cut: boolean) The rope of the grapple hook came off: let go, there, out of time, or cut by a blow
MovementController.RopeEnded = Signal.new()

local RULES = GameConfig.Movement
local GRAPPLE = GameConfig.Grapple
local SLIDING = RULES.Slide
local player = Players.LocalPlayer

-- The strength of a jump is worked out for normal gravity and kept, so jumps really go further when an event lowers it.
local NORMAL_GRAVITY = 130
local JUMP_SPEED = math.sqrt(2 * NORMAL_GRAVITY * RULES.JumpHeight)
local AIR_JUMP_SPEED = math.sqrt(2 * NORMAL_GRAVITY * RULES.AirJumpHeight)
local COYOTE = 0.1 -- seconds after running off an edge in which a jump still counts
local BUFFER = 0.13 -- a jump pressed this long before landing is kept
local LIFT_OFF = 0.12 -- seconds in which the Humanoid may not decide that it is standing again
local AIR_POWER = 150 -- studs per second per second with full control
local AIR_DRAG = 0.22 -- share of that used to slow down when no key is held
local SLIDE = 120 -- braking of a fighter that is thrown along the ground
local SLOWER = 6 -- studs per second between the speeds tried for a landing after a rope
local LANDING_ROOM, LANDING_DEPTH = 6, 12 -- studs: ground wanted beyond the landing after a rope, and how far below to look for it
local LUNGE_TIME = 0.24
local TURN_SPEED = 26 -- a second; the body follows the camera this quickly while aiming
local SPRINT_RAMP, SLOW_RAMP = 45, 260 -- studs per second per second
local HEAVY_STEP = 0.5 -- walking speed after a hard landing
local OUTSIDE = 2 -- studs in front of a wall on the way up it, or the body would scrape along
local FALL_IN_DASH = 10 -- a dash in the air slows the fall to this; it never lifts

local rays = RaycastParams.new()
rays.FilterType = Enum.RaycastFilterType.Exclude
rays.RespectCanCollide = true

type Body = { model: Model, root: BasePart, humanoid: Humanoid, maid: Maid.Maid }
local own: Body? = nil

-- input
local controls: any = nil -- Roblox's ControlModule: keys, gamepad and accessibility devices
local touchStick: Vector2? = nil
local jumpWanted = -1e9 -- when a jump was last asked for
local jumpHeld = false
local sprintSwitch: boolean? = nil -- what Ctrl chose, until the fighter stops
local steadySince: number? = nil
local slideHeld = false
local slideArmed = false -- holding on after a slide has run out does not start the next one; a landing or a new press does
local lastWay = Vector3.zero

-- what the body is doing
local grounded, groundedAt = true, 0
local justLanded = false -- this very step
local airDashes, airJumps = 0, 0
local liftOffUntil = 0
local statesOff = false
local fallSpeed = 0
local groundTilt = Vector3.yAxis -- which way the ground faces
local sliding = false
local pushAt = -1e9 -- when the next slide may be given a push
local groundY = 0 -- height of the ground last stood on
local heavyUntil = 0
local stunnedUntil = 0
local launched, launchedAt = false, 0
local soaring = false -- launched, but by letting go of a rope: nothing to tumble about
local sprinting = false
local pace = RULES.Walk -- current walking speed, eased
local attackScale = 1
local facing = false
local flatSpeed = 0

type Dash = { way: Vector3, speed: number, left: number, untilTime: number, from: Vector3, keep: number } -- keep: speed of a rope to go on with
local dashing: Dash? = nil
type Lunge = { way: Vector3, speed: number, at: number }
local lunging: Lunge? = nil
type Line = {
	part: BasePart,
	at: Vector3,
	length: number,
	since: number,
	zip: boolean, -- in a straight line instead of a swing
	rise: number?,
	hangs: boolean,
	inward: Vector3, -- flat, from the fighter to the hook when it was thrown
	pushed: boolean, -- the jump at the start has been used
	chase: boolean, -- tied to another fighter
}
local roped: Line? = nil
local ropeEndedAt = -1e9 -- when the last rope came off; long ago after a blow
-- The flight of a rope move: exactly this velocity, whatever gravity says, until then. lands: over as soon as there is ground.
type Rush = { velocity: Vector3, untilTime: number, lands: boolean }
local rushing: Rush? = nil

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- Input -------------------------------------------------------------------------------------------
-- The thumbstick of TouchController: x to the right, y ahead, length up to 1. Nil when no finger is on it.
function MovementController.stick(tilt: Vector2?)
	touchStick = tilt
end

-- Held jump keys jump again on every landing
function MovementController.holdJump(held: boolean)
	jumpHeld = held
end

function MovementController.toggleSprint()
	sprintSwitch = not sprinting
	if not sprintSwitch then
		steadySince = nil
	end
end

-- What the walking keys ask for, seen from the camera: x to the right, y ahead
function MovementController.keys(): Vector2
	local tilt = touchStick
	if tilt then
		return tilt
	end
	local x, y = 0, 0
	if controls then
		local move = controls:GetMoveVector()
		x, y = move.X, -move.Z
	elseif not UserInputService:GetFocusedTextBox() then
		if UserInputService:IsKeyDown(Enum.KeyCode.D) then
			x += 1
		end
		if UserInputService:IsKeyDown(Enum.KeyCode.A) then
			x -= 1
		end
		if UserInputService:IsKeyDown(Enum.KeyCode.W) then
			y += 1
		end
		if UserInputService:IsKeyDown(Enum.KeyCode.S) then
			y -= 1
		end
	end
	local length = math.sqrt(x * x + y * y)
	return if length > 1 then Vector2.new(x / length, y / length) else Vector2.new(x, y)
end

-- The same in the world: flat, length 0 to 1
function MovementController.direction(): Vector3
	local keys = MovementController.keys()
	if keys.X == 0 and keys.Y == 0 then
		return Vector3.zero
	end
	local yaw = CameraController.aim()
	return CFrame.Angles(0, yaw, 0):VectorToWorldSpace(Vector3.new(keys.X, 0, -keys.Y))
end

local function aimWay(): Vector3
	local yaw = CameraController.aim()
	return Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))
end

-- Physics helpers ---------------------------------------------------------------------------------
-- Tells the Humanoid to want exactly this flat velocity
local function drive(body: Body, velocity: Vector3)
	local speed = velocity.Magnitude
	if speed < 0.05 then
		body.humanoid.WalkSpeed = 0
		body.humanoid:Move(Vector3.zero)
	else
		body.humanoid.WalkSpeed = speed
		body.humanoid:Move(velocity / speed)
	end
end

local function setFlat(body: Body, velocity: Vector3, up: number)
	body.root.AssemblyLinearVelocity = Vector3.new(velocity.X, up, velocity.Z)
end

local GROUND_STATES = { Enum.HumanoidStateType.Running, Enum.HumanoidStateType.RunningNoPhysics, Enum.HumanoidStateType.Landed }
local function allowGround(body: Body, on: boolean)
	if statesOff == not on then
		return
	end
	statesOff = not on
	for _, state in GROUND_STATES do
		body.humanoid:SetStateEnabled(state, on)
	end
end

-- Leaves the ground for certain. Without this the Humanoid's hip spring holds a fighter down that is only just moving up.
local function liftOff(body: Body)
	allowGround(body, false)
	liftOffUntil = os.clock() + LIFT_OFF
	grounded = false
	body.humanoid:ChangeState(Enum.HumanoidStateType.Freefall)
end

-- How fast the ground under the fighter moves. The Humanoid measures walking against it, so everything here must too.
-- Also remembers how high that ground is.
local function floorVelocity(body: Body): Vector3
	local down = body.humanoid.HipHeight + body.root.Size.Y / 2 + 1
	local hit = workspace:Raycast(body.root.Position, Vector3.new(0, -down, 0), rays)
	if not hit then
		return Vector3.zero
	end
	groundY, groundTilt = hit.Position.Y, hit.Normal
	return flat(hit.Instance.AssemblyLinearVelocity)
end

-- Tells everybody: the pose, the dust and the sound of it follow from this
local function setSliding(on: boolean)
	if sliding == on then
		return
	end
	sliding = on
	CameraController.crouch(on)
	State.CombatFx:Fire({ k = "Slide", id = player.UserId, on = on })
	Net.send("Slide", on)
end

-- Actions -----------------------------------------------------------------------------------------
-- What the rope draws towards: the hook, or the air above the edge it is in
local function targetOf(line: Line): Vector3
	local anchor = line.part.CFrame * line.at
	local rise = line.rise
	return if rise then anchor + Vector3.new(0, rise, 0) - line.inward * OUTSIDE else anchor
end

-- Over an edge with all the speed there is ground for: where it comes down, and where it stops if the player soon
-- lets go of the keys
local function overSmall(body: Body, velocity: Vector3, target: Vector3, inward: Vector3): Vector3
	local along = flat(velocity)
	local speed, gravity = along.Magnitude, workspace.Gravity
	if speed <= GRAPPLE.OverFlat then
		return velocity
	end
	local drop = math.max(body.root.Position.Y - target.Y + 1, 0) -- the target is a little above where they will stand
	local seconds = (velocity.Y + math.sqrt(velocity.Y ^ 2 + 2 * gravity * drop)) / gravity
	-- they may still be a little below the edge, and a ray that begins inside the ground does not find it
	local from = Vector3.new(body.root.Position.X, math.max(body.root.Position.Y, target.Y), body.root.Position.Z)
	for fast = speed, GRAPPLE.OverFlat, -SLOWER do
		local slide = math.max(fast * fast - RULES.Sprint ^ 2, 0) / (4 * GRAPPLE.Glide) -- twice the braking of keys held all the way
		local touch = from + along.Unit * fast * seconds
		local stop = touch + along.Unit * (slide + LANDING_ROOM)
		local down = Vector3.new(0, -LANDING_DEPTH, 0)
		if workspace:Raycast(touch, down, rays) and workspace:Raycast(stop, down, rays) then
			return along.Unit * fast + Vector3.new(0, velocity.Y, 0)
		end
	end
	return inward * GRAPPLE.OverFlat + Vector3.new(0, velocity.Y, 0) -- straight over the edge and no further
end

-- Takes the rope away and lets the body fly on. how: "hop" and "jump" if the player let go, "cut" if a blow did it.
local function unrope(body: Body, how: "hop" | "jump" | "cut" | "end")
	local line = roped
	if not line then
		return
	end
	roped = nil
	local now = os.clock()
	ropeEndedAt = if how == "cut" then -1e9 else now
	local velocity = body.root.AssemblyLinearVelocity
	if how == "hop" or how == "jump" then
		velocity = Rope.leave(velocity, now - line.since, how == "jump")
		if velocity.Y > 5 then
			liftOff(body)
		end
		body.root.AssemblyLinearVelocity = velocity
	elseif line.chase and how == "end" then
		-- they are there, or have landed their blow: on past them, but not off the other side of the island
		local on = flat(velocity)
		if on.Magnitude > GRAPPLE.FighterLeave then
			on = on.Unit * GRAPPLE.FighterLeave
		end
		velocity = on + Vector3.new(0, math.clamp(velocity.Y, 0, GRAPPLE.Hop), 0)
		body.root.AssemblyLinearVelocity = velocity
	end
	if flat(velocity).Magnitude > RULES.Sprint then
		launched, launchedAt, soaring = true, now, true -- keeps the speed instead of braking to a walk
	end
	MovementController.RopeEnded:Fire(how == "cut")
end

-- Where the player looks, up and down too
local function look(): Vector3
	local yaw, pitch = CameraController.aim()
	return CFrame.fromOrientation(pitch, yaw, 0).LookVector
end

--[[
	Hangs the own character on a rope to a point on a part (in the part's own space). GrappleController decides whether it may.
	rise: how far above the hook there is room to stand, if it is in the side of something; nil if there is no such edge.
	hangs: the hook is over the fighter's way, floating or in the underside of something: always a swing, and nothing to arrive at.
	normal: of the surface the hook is in.
	chase: the part is another fighter: straight to them, wherever they go.
]]
function MovementController.rope(part: BasePart, at: Vector3, rise: number?, hangs: boolean?, normal: Vector3?, chase: boolean?): boolean
	local body = own
	if not body or roped or rushing or body.humanoid.Health <= 0 or os.clock() < stunnedUntil then
		return false
	end
	setSliding(false)
	airJumps = 0
	local velocity = body.root.AssemblyLinearVelocity
	if grounded then
		liftOff(body)
		velocity = Vector3.new(velocity.X, GRAPPLE.StartHop, velocity.Z)
	end
	body.root.AssemblyLinearVelocity = velocity + look() * GRAPPLE.StartPush
	dashing, lunging, launched = nil, nil, false
	local anchor = part.CFrame * at
	-- over an edge straight in, however slantwise or close the hook was thrown
	local inward = if rise and normal and math.abs(normal.Y) < 0.5 then -flat(normal) * 10 else flat(anchor - body.root.Position)
	local line: Line = {
		part = part,
		at = at,
		length = 0,
		since = os.clock(),
		zip = chase == true or (not hangs and anchor.Y < groundY + GRAPPLE.SwingAbove),
		rise = rise,
		hangs = hangs == true,
		inward = if inward.Magnitude > 1 then inward.Unit else aimWay(),
		pushed = false,
		chase = chase == true,
	}
	line.length = Rope.length(math.huge, (targetOf(line) - body.root.Position).Magnitude)
	roped = line
	return true
end

-- hop: let go on purpose, which gives a jump
function MovementController.letGo(hop: boolean)
	if own then
		unrope(own, if hop then "hop" else "end")
	end
end

function MovementController.roped(): boolean
	return roped ~= nil
end

-- Seconds since the own fighter was on a rope: 0 while on one, very long after a blow
function MovementController.sinceRope(): number
	return if roped then 0 else os.clock() - ropeEndedAt
end

-- Rope moves --------------------------------------------------------------------------------------
-- How high above its landing a dive would begin, as the share WeaponConfig wants, and its velocity. Nil: no ground, or too little
-- height; the second value then says whether there is any ground close below.
function MovementController.dive(fall: Types.Fall): (number?, Vector3 | boolean)
	local body = own
	if not body then
		return nil, false
	end
	local position = body.root.Position
	local landing, share, velocity = CombatRules.dive(position, (CameraController.aim()), fall, function(from, way)
		return workspace:Raycast(from, way, rays)
	end)
	if landing then
		return share, velocity
	end
	return nil, workspace:Raycast(position, Vector3.new(0, -CombatRules.Feet - fall.least, 0), rays) ~= nil
end

local function rush(velocity: Vector3, seconds: number, lands: boolean)
	local body = own
	if not body or os.clock() < stunnedUntil then
		return
	end
	unrope(body, "end")
	setSliding(false)
	dashing, lunging, launched = nil, nil, false
	liftOff(body)
	rushing = { velocity = velocity, untilTime = os.clock() + seconds, lands = lands }
	body.root.AssemblyLinearVelocity = velocity
end

function MovementController.plunge(velocity: Vector3, seconds: number)
	rush(velocity, seconds + 0.25, true) -- a little longer, so that it ends on the ground and not just above it
end

-- Shoots off to where the player looks and keeps the speed
function MovementController.burst(speed: number, seconds: number)
	local body = own
	if body then
		local way = look()
		if grounded and way.Y < 0 then
			way = aimWay()
		end
		rush(way * math.clamp(body.root.AssemblyLinearVelocity.Magnitude, speed, GRAPPLE.MaxSpeed), seconds, false)
	end
end

-- Hangs in the air, drifting on with this share of the speed
function MovementController.hang(keep: number, seconds: number)
	local body = own
	if body then
		rush(flat(body.root.AssemblyLinearVelocity) * keep, seconds, true)
	end
end

-- Is there a dash left before the next landing? Cooldowns and stuns are the business of CombatController.
function MovementController.canDash(): boolean
	return own ~= nil and (grounded or airDashes < RULES.AirDashes)
end

-- Moves the own character. CombatController decides whether a dash is allowed.
function MovementController.dash(direction: Vector3, speed: number, seconds: number)
	local body = own
	if not body or os.clock() < stunnedUntil then
		return
	end
	-- the dash of a special is always granted, its long cooldown is limit enough
	local special = speed > RULES.DashSpeed + 1
	if not grounded and not special then
		if airDashes >= RULES.AirDashes then
			return
		end
		airDashes += 1
	end
	local way = flat(direction)
	way = if way.Magnitude > 0.05 then way.Unit else aimWay()
	unrope(body, "end")
	local keep = if (sliding or (launched and soaring)) and not special then flat(body.root.AssemblyLinearVelocity):Dot(way) else 0
	setSliding(false)
	launched = false -- a dash catches a fighter that was thrown
	lunging = nil
	dashing = {
		way = way,
		speed = speed,
		left = speed * seconds,
		untilTime = os.clock() + seconds + 0.06,
		from = body.root.Position,
		keep = keep,
	}
	local up = body.root.AssemblyLinearVelocity.Y
	setFlat(body, way * speed, if grounded then up else math.clamp(up, -FALL_IN_DASH, 0))
end

-- A push along the aim at the start of a swing
function MovementController.lunge(speed: number)
	if speed > 0 and own and not dashing and not launched and not roped and not rushing and not sliding then
		lunging = { way = aimWay(), speed = speed, at = os.clock() }
	end
end

-- Walking speed while attacking or blocking; 1 is normal
function MovementController.setAttackScale(scale: number)
	attackScale = math.clamp(scale, 0, 2)
end

-- Turn the body to where the camera looks
function MovementController.faceAim(on: boolean)
	facing = on
end

-- Held by a blow, a parry or a broken guard. Known here a little before the server's State attribute says so.
function MovementController.stunned(): boolean
	return os.clock() < stunnedUntil
end

function MovementController.state(): { grounded: boolean, sprinting: boolean, launched: boolean, sliding: boolean, speed: number }
	return { grounded = grounded, sprinting = sprinting, launched = launched and not soaring, sliding = sliding, speed = flatSpeed }
end

-- A stun without a push: a guard that breaks. Stops the feet, but not a fall or a flight that was already under way.
local function hold(body: Body)
	local velocity = body.root.AssemblyLinearVelocity
	local moving = flat(velocity)
	if grounded then
		moving = floorVelocity(body)
	elseif not launched and moving.Magnitude > RULES.Walk then
		moving = moving.Unit * RULES.Walk -- caught in the middle of a dash
	end
	setFlat(body, moving, velocity.Y)
end

-- Sets the own character flying. Called by the server's Knockback message, which also brings every stun.
local function launch(velocity: Vector3, stun: number)
	local body = own
	if not body then
		return
	end
	local now = os.clock()
	unrope(body, if stun > 0 then "cut" else "end")
	setSliding(false)
	dashing, lunging, rushing = nil, nil, nil
	ropeEndedAt = if stun > 0 then -1e9 else ropeEndedAt
	stunnedUntil = math.max(stunnedUntil, now + stun)
	sprintSwitch, steadySince = nil, nil
	if body.humanoid.Health <= 0 then
		-- the last blow: a dead Humanoid has let go of the body, so the speed is all it needs
		body.root.AssemblyLinearVelocity = velocity
		return
	elseif velocity.Magnitude < 1 then
		hold(body)
		return
	end
	launched, launchedAt, soaring = true, now, false
	if velocity.Y > 5 then
		liftOff(body)
	end
	body.root.AssemblyLinearVelocity = velocity
	drive(body, flat(velocity))
end

local function correct(cframe: CFrame)
	local body = own
	if not body then
		return
	end
	unrope(body, "end")
	setSliding(false)
	dashing, lunging, rushing, launched, ropeEndedAt = nil, nil, nil, false, -1e9
	body.root.CFrame = cframe
	body.root.AssemblyLinearVelocity = Vector3.zero
end

-- Every step --------------------------------------------------------------------------------------
local function updateGround(body: Body, now: number)
	if statesOff and now >= liftOffUntil then
		allowGround(body, true)
	end
	local was = grounded
	grounded = not statesOff and body.humanoid.FloorMaterial ~= Enum.Material.Air
	justLanded = grounded and not was
	if grounded then
		groundedAt = now
		airDashes, airJumps = 0, 0
		if justLanded and slideHeld and (soaring or not launched) then
			slideArmed = true
		end
		if not was and fallSpeed > RULES.HardLanding then
			heavyUntil = now + RULES.HardLandingSlow
		end
		fallSpeed = 0
	else
		fallSpeed = math.max(-body.root.AssemblyLinearVelocity.Y, 0)
	end
end

local function updateSprint(way: Vector3, now: number)
	local running = way.Magnitude > 0.85
	if not running then
		steadySince, sprintSwitch, sprinting = nil, nil, false
		return
	end
	-- a sharp turn starts the count again
	if not steadySince or way:Dot(lastWay) < 0.35 or attackScale < 0.99 or now < stunnedUntil then
		steadySince = now
	end
	if sprintSwitch ~= nil then
		sprinting = sprintSwitch
	else
		sprinting = State.setting("AutoSprint") == true and now - (steadySince :: number) >= RULES.SprintAfter
	end
end

local function weaponScale(body: Body): number
	local weapon = WeaponConfig.Weapons[body.model:GetAttribute("Weapon") :: any]
	return if weapon then weapon.walkScale else 1
end

-- Turns the body to the camera without touching its velocity
local function turnToAim(body: Body, dt: number)
	local yaw = CameraController.aim()
	local root = body.root
	local off = (yaw - Swing.yawOf(root.CFrame.LookVector) + math.pi) % (2 * math.pi) - math.pi
	if math.abs(off) < 0.004 then
		return
	end
	local step = off * (1 - math.exp(-TURN_SPEED * dt))
	-- a last little bit is done at once instead of creeping up on it
	if math.abs(off) < 0.03 then
		step = off
	end
	root.CFrame = CFrame.new(root.Position) * CFrame.Angles(0, Swing.yawOf(root.CFrame.LookVector) + step, 0)
end

local function tryJump(body: Body, now: number): boolean
	if jumpHeld and grounded then
		jumpWanted = now
	end
	-- The step of the landing itself is left alone. A jump in it would leave the ground again before anybody else could see
	-- `grounded`, and CombatController would never give the dash in the air back to a player who holds the jump key.
	if now - jumpWanted > BUFFER or now - groundedAt > COYOTE or statesOff or justLanded then
		return false
	end
	jumpWanted, groundedAt = -1e9, -1e9
	local velocity = body.root.AssemblyLinearVelocity
	liftOff(body)
	body.root.AssemblyLinearVelocity = Vector3.new(velocity.X, JUMP_SPEED, velocity.Z)
	return true
end

--[[
	The second jump, in the air. It lifts from whatever speed there is, up or down, and lets the keys choose a new way: any way at
	all for somebody slow, a bend for somebody who flies fast, none for somebody who was thrown.
]]
local function airJump(body: Body, way: Vector3, now: number): boolean
	local left = BUFFER - (now - jumpWanted)
	if left < 0 or grounded or airJumps >= RULES.AirJumps then
		return false
	end
	local velocity = body.root.AssemblyLinearVelocity
	local feet = body.humanoid.HipHeight + body.root.Size.Y / 2
	if velocity.Y < 0 and workspace:Raycast(body.root.Position, Vector3.new(0, velocity.Y * left - feet, 0), rays) then
		return false -- down in a moment: this press is a jump from the ground
	end
	jumpWanted = -1e9
	airJumps += 1
	local moving = flat(velocity)
	local speed = moving.Magnitude
	if way.Magnitude > 0.1 and not (launched and not soaring) then
		if speed <= RULES.Sprint then
			moving = way.Unit * math.max(speed, RULES.Walk * attackScale)
		elseif moving:Dot(way) > 0 then
			moving = (moving / speed + way * RULES.AirJumpTurn).Unit * speed
		end
	end
	setFlat(body, moving, math.max(velocity.Y, math.max(velocity.Y, 0) * RULES.AirJumpKeep + AIR_JUMP_SPEED))
	CameraController.kick(4, 0.25)
	State.CombatFx:Fire({ k = "AirJump", id = player.UserId })
	Net.send("AirJump")
	return true
end

-- Steers a body in the air. control: share of full control.
local function steer(velocity: Vector3, wanted: Vector3, control: number, dt: number): Vector3
	local power = AIR_POWER * control * dt
	if wanted.Magnitude < 0.5 then
		local speed = velocity.Magnitude
		return if speed < 0.1 then velocity else velocity * (math.max(speed - power * AIR_DRAG, 0) / speed)
	end
	local change = wanted - velocity
	return if change.Magnitude <= power then wanted else velocity + change.Unit * power
end

-- Flying from a hit: keys bend the path a little, but letting go of them never brakes
local function steerLaunched(velocity: Vector3, wanted: Vector3, dt: number): Vector3
	local speed = wanted.Magnitude
	if speed < 0.5 then
		return velocity
	end
	local way = wanted / speed
	local room = speed - velocity:Dot(way)
	return velocity + way * math.clamp(room, 0, AIR_POWER * RULES.LaunchedControl * dt)
end

-- On the ground after a rope: keys along the way keep the speed up and bend it. Returns the new way and how hard it brakes.
local function glide(moving: Vector3, wanted: Vector3, dt: number): (Vector3, number)
	local speed = moving.Magnitude
	if speed < 0.1 then
		return moving, SLIDE
	end
	local along = math.clamp(moving:Dot(wanted) / speed, 0, 1)
	if along > 0 then
		moving = (moving / speed + wanted * GRAPPLE.GlideTurn * dt).Unit * speed
	end
	return moving, SLIDE + (GRAPPLE.Glide - SLIDE) * along
end

-- Going on in a slide: hardly any braking, downhill none at all, and the keys bend it
local function slideOn(moving: Vector3, wanted: Vector3, dt: number): Vector3
	local speed = moving.Magnitude
	local way = moving / speed
	local along = way:Dot(wanted)
	local brake = SLIDING.Brake + (SLIDING.Against - SLIDING.Brake) * math.clamp(-along, 0, 1)
	if along > -0.5 then
		way = (way + wanted * SLIDING.Turn * dt).Unit
	end
	speed += (flat(groundTilt):Dot(way) * workspace.Gravity * SLIDING.Slope - brake) * dt
	return way * math.clamp(speed, 0, GRAPPLE.MaxSpeed)
end

local function step(body: Body, dt: number)
	local now = os.clock()
	local humanoid, root = body.humanoid, body.root
	if humanoid.Health <= 0 then
		return
	end
	updateGround(body, now)
	local way = MovementController.direction()
	updateSprint(way, now)
	lastWay = if way.Magnitude > 0.1 then way.Unit else Vector3.zero

	-- `moving` is over the ground while standing on it, and through the world in the air
	local velocity = root.AssemblyLinearVelocity
	local floor = if grounded then floorVelocity(body) else Vector3.zero
	local moving = flat(velocity) - floor
	flatSpeed = moving.Magnitude
	local stunned = now < stunnedUntil

	-- Which way the body faces
	local turning = (facing or roped ~= nil or rushing ~= nil) and not stunned
	if not turning and (launched or dashing) then
		humanoid.AutoRotate = false
	else
		humanoid.AutoRotate = not turning and not stunned
	end
	if turning then
		turnToAim(body, dt)
	end

	-- 1. Dash: a straight line of an exact length
	local dash = dashing
	if dash then
		dash.from += floor * dt
		local done = flat(root.Position - dash.from):Dot(dash.way)
		local left = dash.left - done
		if left <= 0.05 or now >= dash.untilTime then
			dashing = nil
			slideArmed = slideHeld
			-- go on at walking speed if a key is held, else stop on the spot
			moving = if stunned then Vector3.zero else way * RULES.Walk
			if not stunned and dash.keep > RULES.Sprint then
				moving = dash.way * dash.keep -- out of a flight from a rope: the flight goes on
				launched, launchedAt, soaring = true, now, true
			end
			setFlat(body, moving + floor, math.min(velocity.Y, if grounded then 8 else 0))
		else
			local speed = math.min(dash.speed, left / math.max(dt, 1 / 240))
			local up = if grounded then math.min(velocity.Y, 12) else math.clamp(velocity.Y, -FALL_IN_DASH, 0)
			setFlat(body, dash.way * speed + floor, up)
			drive(body, dash.way * speed)
			return
		end
	end

	-- 2. A rope move that takes the body along
	local move = rushing
	if move then
		if stunned or now >= move.untilTime or (move.lands and grounded) then
			rushing = nil
			if move.lands then
				moving = if grounded then Vector3.zero else moving
				setFlat(body, moving + floor, if grounded then math.min(velocity.Y, 0) else math.max(velocity.Y, -RULES.HardLanding))
			else
				launched, launchedAt, soaring = true, now, true
			end
		else
			local going = move.velocity
			if grounded then
				going = Vector3.new(going.X, math.max(going.Y, 0), going.Z) -- along the ground, not into it
			end
			root.AssemblyLinearVelocity = going + Vector3.new(0, workspace.Gravity * dt, 0)
			drive(body, flat(going))
			return
		end
	end

	-- 3. On a rope, until the player lets go of the key or jumps off
	local line = roped
	if line then
		local held = now - line.since
		if now - jumpWanted <= BUFFER and held <= GRAPPLE.EarlyJump and not line.pushed then
			-- a jump right after the throw makes the start stronger
			jumpWanted, line.pushed = -1e9, true
			velocity += Vector3.new(0, GRAPPLE.EarlyJumpHop, 0)
		end
		if now - jumpWanted <= BUFFER and held > GRAPPLE.EarlyJump then
			jumpWanted = -1e9
			unrope(body, "jump")
		elseif
			stunned
			or held >= (if line.chase then GRAPPLE.FighterTime else GRAPPLE.MaxTime)
			or not (line.part.CanCollide or line.chase) -- it is falling out of the arena
			or not line.part:IsDescendantOf(workspace)
		then
			unrope(body, "end")
		else
			if grounded then
				-- swung too low: on over the ground without stopping
				liftOff(body)
				velocity = Vector3.new(velocity.X, math.max(velocity.Y, GRAPPLE.StartHop * 0.6), velocity.Z)
			end
			local target = targetOf(line)
			if line.chase and (target - root.Position).Magnitude <= GRAPPLE.FighterArrive then
				unrope(body, "end")
			elseif not line.chase and not line.hangs and (line.zip or line.rise) and Rope.there(root.Position, target) then
				unrope(body, "end")
				liftOff(body)
				velocity = Rope.arrive(velocity, line.inward, line.rise ~= nil)
				if line.rise then
					-- and along with it, if it moves
					velocity = overSmall(body, velocity, target, line.inward) + flat(line.part.AssemblyLinearVelocity)
				end
				launched = flat(velocity).Magnitude > RULES.Sprint -- slower than that it is a jump like any other
				soaring = launched
				root.AssemblyLinearVelocity = velocity
			else
				if line.zip then
					velocity = Rope.zip(root.Position, velocity, target, workspace.Gravity, dt)
				else
					line.length = Rope.length(line.length, (target - root.Position).Magnitude)
					velocity = Rope.pull(root.Position, velocity, target, line.length, look(), way, line.rise ~= nil, workspace.Gravity, dt)
				end
				root.AssemblyLinearVelocity = velocity
				drive(body, flat(velocity))
				return
			end
		end
		velocity = root.AssemblyLinearVelocity
		moving = flat(velocity) - floor
	end

	-- 4. Sliding, for as long as the key is held and there is speed
	if
		slideHeld
		and slideArmed
		and not sliding
		and grounded
		and not stunned
		and moving.Magnitude >= SLIDING.From
		and (soaring or not launched) -- whoever was thrown has to stop first
	then
		slideArmed, launched, lunging, heavyUntil = false, false, nil, 0
		if now >= pushAt and moving.Magnitude < SLIDING.Push then
			moving = moving.Unit * SLIDING.Push
			pushAt = now + SLIDING.PushEvery
		end
		setSliding(true)
	end
	if sliding then
		if slideHeld and not stunned and now - groundedAt <= COYOTE and moving.Magnitude > SLIDING.Ends then
			if tryJump(body, now) then
				local up = root.AssemblyLinearVelocity
				moving = flat(up) * SLIDING.Hop
				setFlat(body, moving, up.Y)
				setSliding(false)
				launched, launchedAt, soaring = moving.Magnitude > RULES.Sprint, now, true
			else
				moving = slideOn(moving, way, dt)
				-- downhill along the ground instead of off it
				local down = if grounded then math.min(-moving:Dot(groundTilt) / math.max(groundTilt.Y, 0.3), 0) else 0
				setFlat(body, moving + floor, if down < -0.5 then math.min(velocity.Y, down) else velocity.Y)
			end
			drive(body, moving)
			return
		end
		setSliding(false)
		-- what is left goes on, over an edge or on the feet
		launched, launchedAt, soaring = moving.Magnitude > RULES.Sprint, now - 1, true
	end

	-- 5. Flying from a hit or a rope, until the ground has stopped it
	if launched then
		if grounded and now - launchedAt > 0.08 then
			local brake = SLIDE
			if soaring and not stunned then
				if tryJump(body, now) then
					local up = root.AssemblyLinearVelocity
					moving = flat(up) * GRAPPLE.Bounce
					setFlat(body, moving, up.Y)
					launched, launchedAt = moving.Magnitude > RULES.Sprint, now
					drive(body, moving)
					return
				end
				moving, brake = glide(moving, way, dt)
			end
			local before = moving.Magnitude
			local speed = before - brake * dt
			if not stunned and speed <= RULES.Sprint then
				launched = false
				pace = math.clamp(speed, RULES.Walk * 0.5, RULES.Sprint)
			else
				moving = if speed > 0 and before > 0.1 then moving * (speed / before) else Vector3.zero
				if soaring and not stunned then
					setFlat(body, moving + floor, velocity.Y) -- the Humanoid alone would brake as it likes
				end
				drive(body, moving)
				return
			end
		else
			-- somebody who has just slid over an edge still has the first jump
			if not stunned and not (soaring and tryJump(body, now)) and airJump(body, way, now) then
				moving = flat(root.AssemblyLinearVelocity)
			end
			drive(body, if stunned then moving else steerLaunched(moving, way * RULES.Walk, dt))
			return
		end
	end

	if stunned then
		if grounded then
			drive(body, Vector3.zero)
		else
			drive(body, moving)
		end
		return
	end

	-- 6. Walking, running, jumping
	local jumped = tryJump(body, now)
	if not jumped and airJump(body, way, now) then
		moving = flat(root.AssemblyLinearVelocity)
	end
	local target = (if sprinting then RULES.Sprint else RULES.Walk) * weaponScale(body) * attackScale
	if now < heavyUntil then
		target *= HEAVY_STEP
	end
	pace = if target > pace then math.min(pace + SPRINT_RAMP * dt, target) else math.max(pace - SLOW_RAMP * dt, target)
	pace = math.max(pace, math.min(target, RULES.Walk * attackScale * 0.9)) -- setting off is immediate, only sprinting builds up
	local wanted = way * pace

	local lunge = lunging
	if lunge then
		local k = (now - lunge.at) / LUNGE_TIME
		if k >= 1 then
			lunging = nil
		else
			wanted += lunge.way * lunge.speed * (1 - k) * (if grounded then 1 else 0.5)
		end
	end

	if grounded and not jumped then
		drive(body, wanted)
	else
		drive(body, steer(moving, wanted, RULES.AirControl, dt))
	end
end

-- Characters --------------------------------------------------------------------------------------
local OFF = {
	Enum.HumanoidStateType.FallingDown, -- tripping
	Enum.HumanoidStateType.Ragdoll,
	Enum.HumanoidStateType.Climbing,
	Enum.HumanoidStateType.Swimming,
	Enum.HumanoidStateType.Seated,
	Enum.HumanoidStateType.Jumping, -- jumps are made here, with coyote time and buffer
}

local function reset()
	setSliding(false)
	grounded, groundedAt, airDashes, airJumps, justLanded = true, 0, 0, 0, false
	liftOffUntil, statesOff, fallSpeed = 0, false, 0
	heavyUntil, stunnedUntil = 0, 0
	launched, soaring, sprinting, dashing, lunging, roped = false, false, false, nil, nil, nil
	rushing, ropeEndedAt = nil, -1e9
	sprintSwitch, steadySince, jumpWanted, pushAt = nil, nil, -1e9, -1e9
	pace, attackScale, facing, flatSpeed = RULES.Walk, 1, false, 0
end

local function release()
	local body = own
	if body then
		unrope(body, "end")
		body.maid:clean()
	end
	own = nil
	reset()
end

local function adopt(model: Model)
	release()
	local humanoid = model:WaitForChild("Humanoid", 10)
	local root = model:WaitForChild("HumanoidRootPart", 10)
	if not humanoid or not root or player.Character ~= model then
		return
	end
	local body: Body = { model = model, root = root :: BasePart, humanoid = humanoid :: Humanoid, maid = Maid.new() }
	body.humanoid.UseJumpPower = false
	for _, state in OFF do
		body.humanoid:SetStateEnabled(state, false)
	end
	body.maid:give(body.humanoid.Died:Connect(function()
		unrope(body, "end")
		setSliding(false)
		dashing, lunging, rushing, launched = nil, nil, nil, false
	end))
	own = body
end

local function findControls()
	local scripts = player:WaitForChild("PlayerScripts")
	local module = scripts:WaitForChild("PlayerModule", 15)
	if module then
		local ok, result = pcall(function()
			return (require :: any)(module):GetControls()
		end)
		if ok then
			controls = result
		else
			warn(`[Movement] Roblox's controls are not available, using plain keys: {result}`)
		end
	end
end

function MovementController.init()
	Intents.Jump:Connect(function()
		jumpWanted = os.clock()
	end)
	Intents.Slide:Connect(function(down: boolean)
		slideHeld, slideArmed = down, down
	end)
	Net.on("Knockback", launch)
	Net.on("Correct", correct)
	player.CharacterAdded:Connect(adopt)
	player.CharacterRemoving:Connect(function(model)
		if own and own.model == model then
			release()
		end
	end)
	if player.Character then
		task.spawn(adopt, player.Character)
	end
end

function MovementController.start()
	task.spawn(findControls)
	task.spawn(function()
		rays.FilterDescendantsInstances = {
			workspace:WaitForChild("Fighters"),
			workspace:WaitForChild("Arena"):WaitForChild("Hooks"), -- floating hook points are flown through
		}
	end)
	RunService.PreSimulation:Connect(function(dt: number)
		local body = own
		if body and body.root.Parent then
			step(body, dt)
		end
	end)
end

return MovementController
