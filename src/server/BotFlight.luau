--!strict
--[[
	The body of a bot on a grapple rope, in the flight after it, in a slide and in a second jump. Players do all of this on their
	own device (MovementController); a bot has none, so it happens here, with the same arithmetic (Util/Rope) and the same numbers.
	GrappleService has the last word about every rope, as it has for players.

	BotService says where the bot looks and leans (steer) and when it lets go. This module knows nothing about fighting.

	While `busy` is true the velocity of the body is set here every frame, and nobody else may tell the Humanoid to walk. A dash or
	a blow (KnockbackService) ends all of it.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Services = script.Parent.Services
local ArenaPlaces = require(ReplicatedStorage.Shared.Util.ArenaPlaces)
local ArenaLayout = require(ReplicatedStorage.Shared.ArenaLayout) :: any
local CombatRules = require(ReplicatedStorage.Shared.Util.CombatRules)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local ModeConfig = require(ReplicatedStorage.Shared.ModeConfig)
local GrappleService = require(Services.GrappleService)
local KnockbackService = require(Services.KnockbackService)
local Ledges = require(ReplicatedStorage.Shared.Util.Ledges)
local Net = require(ReplicatedStorage.Shared.Net)
local Rope = require(ReplicatedStorage.Shared.Util.Rope)
local Types = require(ReplicatedStorage.Shared.Types)
local WeaponConfig = require(ReplicatedStorage.Shared.WeaponConfig)

type Fighter = Types.Fighter

-- Somewhere a hook can go. The same as what GrappleController finds under a player's crosshair.
export type Hook = {
	part: BasePart,
	point: Vector3,
	rise: number?, -- how far above it there is room to stand, if it is in the side of something
	hangs: boolean, -- floating, or in the underside of something: a swing, and nothing to arrive at
	normal: Vector3,
}
type Line = {
	part: BasePart,
	at: Vector3,
	length: number,
	since: number,
	zip: boolean,
	rise: number?,
	hangs: boolean,
	inward: Vector3,
	chase: boolean,
}
type Rush = { velocity: Vector3, untilTime: number, lands: boolean }
type Flight = {
	fighter: Fighter,
	line: Line?,
	rush: Rush?,
	soaring: boolean, -- keeps the speed of a rope, in the air or on the ground
	since: number, -- the rope came off, or the body left the ground
	sliding: boolean,
	pushAt: number, -- when a slide may be given a push again
	look: Vector3,
	keys: Vector3, -- flat, length 0 to 1
	airJumps: number,
	groundY: number,
	statesOff: boolean,
	liftOffUntil: number,
}

local BotFlight = {}

local ROPE, MOVEMENT = GameConfig.Grapple, GameConfig.Movement
local SLIDING = MOVEMENT.Slide
local NORMAL_GRAVITY = 130 -- as in MovementController: jumps keep their strength when an event lowers gravity
local JUMP_SPEED = math.sqrt(2 * NORMAL_GRAVITY * MOVEMENT.JumpHeight)
local AIR_JUMP_SPEED = math.sqrt(2 * NORMAL_GRAVITY * MOVEMENT.AirJumpHeight)
local LIFT_OFF = 0.12
local OUTSIDE = 2 -- studs in front of a wall on the way up it
local STAND, HIGHEST = 4, 13 -- see GrappleController
local GROUND_STATES = { Enum.HumanoidStateType.Running, Enum.HumanoidStateType.RunningNoPhysics, Enum.HumanoidStateType.Landed }

local flights: { [Fighter]: Flight } = {}
local rays = RaycastParams.new()
rays.FilterType = Enum.RaycastFilterType.Exclude
rays.RespectCanCollide = true

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function cast(from: Vector3, way: Vector3): RaycastResult?
	return Workspace:Raycast(from, way, rays)
end

-- Hooks -------------------------------------------------------------------------------------------
type Rock = { middle: Vector3, radius: number }
local rocks: { Rock } = {}
ArenaPlaces.watch(function()
	table.clear(rocks)
	local function add(island: any)
		local at = island.position
		table.insert(rocks, { middle = Vector3.new(at[1], at[2], at[3]), radius = island.apothem })
	end
	if not ArenaLayout.ledges then -- a city has streets there
		add(ArenaLayout.centre)
	end
	for _, kind in if ArenaLayout.ledges then { "elevated" } else { "outer", "elevated", "perches" } do
		for _, island in ArenaPlaces.list(kind) do
			add(island)
		end
	end
end)
local floating: { BasePart } = {}

function BotFlight.points(): { BasePart }
	return floating
end

-- What a hook thrown at this point catches: whatever stands in between is hooked instead. Nil if there is nothing in reach.
function BotFlight.find(from: Vector3, point: Vector3): Hook?
	local hit = cast(from, (point - from) * 1.03)
	if not hit then
		return nil
	end
	local distance = (hit.Position - from).Magnitude
	if distance < ROPE.MinRange or distance > ROPE.Range then
		return nil
	end
	local part, normal = hit.Instance :: BasePart, hit.Normal
	if part:GetAttribute("HookPoint") == true then
		return { part = part, point = part.Position, rise = nil, hangs = true, normal = normal }
	end
	local rise: number? = nil
	if normal.Y > 0.7 then
		rise = STAND
	elseif normal.Y >= -0.5 then
		local inward = flat(-normal)
		local over = hit.Position + (if inward.Magnitude > 0.1 then inward.Unit * 1.2 else Vector3.zero) + Vector3.new(0, HIGHEST, 0)
		local top = cast(over, Vector3.new(0, -HIGHEST - 1, 0))
		rise = if top and top.Normal.Y > 0.7 then top.Position.Y - hit.Position.Y + STAND else nil
	end
	return { part = part, point = hit.Position, rise = rise, hangs = normal.Y < -0.5, normal = normal }
end

--[[
	The nearest edge of an island that a hook can hold, and that leads up onto it. toward: only one that lies roughly in this
	direction. accept: is there ground on top that stays?
]]
function BotFlight.edge(from: Vector3, within: number, accept: (Vector3) -> boolean): Hook?
	local found: { { point: Vector3, top: Vector3, away: number } } = {}
	for _, rock in rocks do
		local out = flat(from - rock.middle)
		if out.Magnitude > rock.radius and out.Magnitude < rock.radius * 1.1 + within then
			local bearing = math.atan2(out.Z, out.X)
			for i = -2, 2 do
				local angle = bearing + i * math.rad(14)
				local corner = (angle + math.pi / 8) % (math.pi / 4) - math.pi / 8
				local rim = rock.radius / math.cos(corner) - 0.3
				local way = Vector3.new(math.cos(angle), 0, math.sin(angle))
				local point = rock.middle + way * rim - Vector3.new(0, 0.8, 0)
				local away = (point - from).Magnitude
				if away <= within then
					table.insert(found, { point = point, top = rock.middle + way * (rim - 4) + Vector3.new(0, 3, 0), away = away })
				end
			end
		end
	end
	if ArenaLayout.ledges then
		-- somebody on the way into the water has no time for roofs
		local spots = if from.Y < ArenaLayout.top + 2
			then Ledges.quays(ArenaLayout.ledges, ArenaLayout.top, from, within)
			else Ledges.roofs(ArenaLayout.roofs, from, within)
		for _, spot in spots do
			table.insert(found, { point = spot.point, top = spot.top, away = (spot.point - from).Magnitude })
		end
	end
	table.sort(found, function(a, b)
		return a.away < b.away
	end)
	for i = 1, math.min(#found, if ArenaLayout.ledges then 14 else 6) do
		local hook = BotFlight.find(from, found[i].point)
		if hook and hook.rise and hook.normal.Y > -0.5 and (hook.point - found[i].point).Magnitude < 4 and accept(found[i].top) then
			return hook
		end
	end
	return nil
end

-- The body ----------------------------------------------------------------------------------------
local function allowGround(flight: Flight, on: boolean)
	if flight.statesOff == not on then
		return
	end
	flight.statesOff = not on
	for _, state in GROUND_STATES do
		flight.fighter.humanoid:SetStateEnabled(state, on)
	end
end

local function liftOff(flight: Flight, now: number)
	allowGround(flight, false)
	flight.liftOffUntil = now + LIFT_OFF
	flight.fighter.humanoid:ChangeState(Enum.HumanoidStateType.Freefall)
end

-- Tells the Humanoid to want exactly this flat velocity, so that it applies no force of its own
local function drive(flight: Flight, velocity: Vector3)
	local humanoid, speed = flight.fighter.humanoid, velocity.Magnitude
	if speed < 0.05 then
		humanoid.WalkSpeed = 0
		humanoid:Move(Vector3.zero)
	else
		humanoid.WalkSpeed = speed
		humanoid:Move(velocity / speed)
	end
end

local function setSliding(flight: Flight, on: boolean)
	if flight.sliding ~= on then
		flight.sliding = on
		Net.fireAll("CombatFx", { k = "Slide", id = flight.fighter.id, on = on } :: Types.CombatFx)
	end
end

local function targetOf(line: Line): Vector3
	local anchor = line.part.CFrame * line.at
	return if line.rise then anchor + Vector3.new(0, line.rise, 0) - line.inward * OUTSIDE else anchor
end

local function grounded(flight: Flight): boolean
	return not flight.statesOff and flight.fighter.humanoid.FloorMaterial ~= Enum.Material.Air
end

-- Back on its own feet: the Humanoid does the walking again
local function rest(flight: Flight)
	flight.line, flight.rush, flight.soaring = nil, nil, false
	setSliding(flight, false)
	allowGround(flight, true)
	flight.fighter.humanoid.WalkSpeed = MOVEMENT.Walk
end

local function soar(flight: Flight, velocity: Vector3, now: number)
	flight.fighter.root.AssemblyLinearVelocity = velocity
	flight.soaring, flight.since = true, now
end

local function hang(flight: Flight, line: Line, now: number)
	local root = flight.fighter.root
	KnockbackService.halt(flight.fighter)
	setSliding(flight, false)
	local velocity = root.AssemblyLinearVelocity
	if grounded(flight) then
		velocity = Vector3.new(velocity.X, ROPE.StartHop, velocity.Z)
	end
	liftOff(flight, now)
	root.AssemblyLinearVelocity = velocity + flight.look * ROPE.StartPush
	line.length = Rope.length(math.huge, (targetOf(line) - root.Position).Magnitude)
	flight.line, flight.rush, flight.soaring, flight.airJumps = line, nil, false, 0
end

function BotFlight.throw(fighter: Fighter, hook: Hook): boolean
	local flight = flights[fighter]
	if not flight or flight.rush then
		return false
	end
	local at = if hook.hangs
			and hook.rise == nil
			and hook.part:GetAttribute("HookPoint") == true
		then Vector3.zero
		else hook.part.CFrame:PointToObjectSpace(hook.point)
	if not GrappleService.throw(fighter, hook.part, at) then
		return false
	end
	local toHook = hook.point - fighter.root.Position
	flight.look = toHook.Unit
	local inward = if hook.rise and math.abs(hook.normal.Y) < 0.5 then -flat(hook.normal) else flat(toHook)
	local now = Workspace:GetServerTimeNow()
	hang(flight, {
		part = hook.part,
		at = at,
		length = 0,
		since = now,
		zip = not hook.hangs and hook.point.Y < flight.groundY + ROPE.SwingAbove,
		rise = hook.rise,
		hangs = hook.hangs,
		inward = if inward.Magnitude > 0.01 then inward.Unit else Vector3.xAxis,
		chase = false,
	}, now)
	return true
end

-- Throws the hook at a fighter. If the answer is "Fly", the bot is on its way.
function BotFlight.hook(fighter: Fighter, victim: Fighter): Types.HookResult
	local flight = flights[fighter]
	if not flight or flight.rush then
		return "Refused"
	end
	local how = GrappleService.hook(fighter, victim)
	if how == "Fly" then
		local way = victim.root.Position - fighter.root.Position
		flight.look = if way.Magnitude > 0.1 then way.Unit else flight.look
		local now = Workspace:GetServerTimeNow()
		hang(flight, {
			part = victim.root,
			at = Vector3.zero,
			length = 0,
			since = now,
			zip = true,
			rise = nil,
			hangs = false,
			inward = Vector3.xAxis,
			chase = true,
		}, now)
	end
	return how
end

-- jumped: off the rope with the jump key, which gives more height
function BotFlight.letGo(fighter: Fighter, jumped: boolean?)
	local flight = flights[fighter]
	local line = flight and flight.line
	if flight and line then
		local now = Workspace:GetServerTimeNow()
		flight.line = nil
		GrappleService.letGo(fighter)
		soar(flight, Rope.leave(fighter.root.AssemblyLinearVelocity, now - line.since, jumped == true), now)
	end
end

function BotFlight.steer(fighter: Fighter, look: Vector3, keys: Vector3)
	local flight = flights[fighter]
	if flight then
		flight.look = if look.Magnitude > 0.01 then look.Unit else flight.look
		flight.keys = if keys.Magnitude > 1 then keys.Unit else keys
	end
end

-- The second jump, in the air. False if it has been used, or if the bot is thrown, on a rope or on the ground.
function BotFlight.airJump(fighter: Fighter, way: Vector3): boolean
	local flight = flights[fighter]
	if
		not flight
		or flight.line
		or flight.rush
		or flight.airJumps >= MOVEMENT.AirJumps
		or fighter.state == "Stunned"
		or fighter.humanoid.FloorMaterial ~= Enum.Material.Air
	then
		return false
	end
	local thrown = KnockbackService.moving(fighter)
	flight.airJumps += 1
	local velocity = fighter.root.AssemblyLinearVelocity
	local moving = flat(velocity)
	local speed = moving.Magnitude
	if way.Magnitude > 0.1 and not thrown then
		if speed <= MOVEMENT.Sprint then
			moving = way.Unit * math.max(speed, MOVEMENT.Walk)
		elseif moving:Dot(way) > 0 then
			moving = (moving / speed + way.Unit * MOVEMENT.AirJumpTurn).Unit * speed
		end
	end
	local up = math.max(velocity.Y, math.max(velocity.Y, 0) * MOVEMENT.AirJumpKeep + AIR_JUMP_SPEED)
	fighter.root.AssemblyLinearVelocity = Vector3.new(moving.X, up, moving.Z)
	Net.fireAll("CombatFx", { k = "AirJump", id = fighter.id } :: Types.CombatFx)
	return true
end

-- Starts a slide the way the bot is running, or ends one. A slide on its feet needs some speed, like everybody's.
function BotFlight.slide(fighter: Fighter, on: boolean): boolean
	local flight = flights[fighter]
	if not flight or flight.line or flight.rush then
		return false
	elseif not on then
		setSliding(flight, false)
		return true
	end
	local velocity = fighter.root.AssemblyLinearVelocity
	local moving = flat(velocity)
	if flight.sliding or not grounded(flight) or moving.Magnitude < SLIDING.From or KnockbackService.moving(fighter) then
		return false
	end
	local now = Workspace:GetServerTimeNow()
	if now >= flight.pushAt and moving.Magnitude < SLIDING.Push then
		moving = moving.Unit * SLIDING.Push
		flight.pushAt = now + SLIDING.PushEvery
	end
	soar(flight, Vector3.new(moving.X, velocity.Y, moving.Z), now)
	setSliding(flight, true)
	return true
end

-- A jump out of a slide or a glide, which keeps most of the speed
function BotFlight.bounce(fighter: Fighter): boolean
	local flight = flights[fighter]
	if not flight or not flight.soaring or flight.line or not grounded(flight) then
		return false
	end
	local now = Workspace:GetServerTimeNow()
	local moving = flat(fighter.root.AssemblyLinearVelocity) * (if flight.sliding then SLIDING.Hop else ROPE.Bounce)
	setSliding(flight, false)
	liftOff(flight, now)
	soar(flight, Vector3.new(moving.X, JUMP_SPEED, moving.Z), now)
	return true
end

-- What a rope move does to the body. Call it before the blow is asked for, use what it returns once the blow was granted:
-- whether there is a landing for a dive changes with every step.
function BotFlight.ropeMove(fighter: Fighter): (() -> ())?
	local flight = flights[fighter]
	if not flight then
		return nil
	end
	local root, rope = fighter.root, WeaponConfig.Weapons[fighter.weapon].rope
	local share, velocity = 1, root.AssemblyLinearVelocity
	if rope.fall then
		local landing, height, way = CombatRules.dive(root.Position, fighter.yaw, rope.fall, cast)
		if not landing then
			return nil
		end
		share, velocity = height, way
	elseif rope.burst then
		local speed = math.clamp(velocity.Magnitude, rope.burst.speed, ROPE.MaxSpeed)
		velocity = CFrame.fromOrientation(fighter.pitch, fighter.yaw, 0).LookVector * speed
	elseif rope.drag then
		velocity = flat(velocity) * rope.drag.keep
	else
		return function() end -- held out in front in full flight
	end
	local def = WeaponConfig.attack(fighter.weapon, "RopeMove", share)
	local seconds = if rope.fall then def.windup + 0.25 else def.windup + def.active * (if rope.drag then 0.5 else 1)
	return function()
		local now = Workspace:GetServerTimeNow()
		if flight.line then
			flight.line = nil
			GrappleService.letGo(fighter)
		end
		setSliding(flight, false)
		liftOff(flight, now)
		flight.soaring = false
		flight.rush = { velocity = velocity, untilTime = now + seconds, lands = rope.burst == nil }
		root.AssemblyLinearVelocity = velocity
	end
end

-- Is the body moved from here right now?
function BotFlight.busy(fighter: Fighter): boolean
	local flight = flights[fighter]
	return flight ~= nil and (flight.line ~= nil or flight.rush ~= nil or flight.soaring)
end

-- Seconds on the rope in use, and what it draws towards. Nil without one.
function BotFlight.roped(fighter: Fighter): (number?, Vector3, boolean)
	local flight = flights[fighter]
	local line = flight and flight.line
	if line then
		return Workspace:GetServerTimeNow() - line.since, targetOf(line), line.hangs
	end
	return nil, Vector3.zero, false
end

function BotFlight.sliding(fighter: Fighter): boolean
	local flight = flights[fighter]
	return flight ~= nil and flight.sliding
end

-- Every frame ---------------------------------------------------------------------------------------
local function stepLine(flight: Flight, line: Line, now: number, dt: number)
	local fighter = flight.fighter
	local root = fighter.root
	local velocity, position = root.AssemblyLinearVelocity, root.Position
	if not GrappleService.isRoped(fighter) then
		flight.line = nil -- out of time, or what it hung on is gone
		soar(flight, velocity, now)
		return
	end
	local held, gravity = now - line.since, Workspace.Gravity
	if held >= (if line.chase then ROPE.FighterTime else ROPE.MaxTime) then
		BotFlight.letGo(fighter)
		return
	end
	if grounded(flight) then
		liftOff(flight, now)
		velocity = Vector3.new(velocity.X, math.max(velocity.Y, ROPE.StartHop * 0.6), velocity.Z)
	end
	local target = targetOf(line)
	if line.chase and (target - position).Magnitude <= ROPE.FighterArrive then
		flight.line = nil
		GrappleService.letGo(fighter)
		local on = flat(velocity)
		if on.Magnitude > ROPE.FighterLeave then
			on = on.Unit * ROPE.FighterLeave
		end
		soar(flight, on + Vector3.new(0, math.clamp(velocity.Y, 0, ROPE.Hop), 0), now)
		return
	elseif not line.chase and not line.hangs and (line.zip or line.rise) and Rope.there(position, target) then
		flight.line = nil
		GrappleService.letGo(fighter)
		liftOff(flight, now)
		velocity = Rope.arrive(velocity, line.inward, line.rise ~= nil)
		if line.rise then
			velocity = Rope.over(position, velocity, target, line.inward, gravity, cast) + flat(line.part.AssemblyLinearVelocity)
		end
		soar(flight, velocity, now)
		return
	elseif line.zip then
		velocity = Rope.zip(position, velocity, target, gravity, dt)
	else
		line.length = Rope.length(line.length, (target - position).Magnitude)
		velocity = Rope.pull(position, velocity, target, line.length, flight.look, flight.keys, line.rise ~= nil, gravity, dt)
	end
	if fighter.model:GetAttribute("Carrying") then
		velocity = Rope.limit(velocity, ModeConfig.Flag.CarrierSpeed)
	end
	root.AssemblyLinearVelocity = velocity
	drive(flight, flat(velocity))
end

local function stepSoaring(flight: Flight, now: number, dt: number)
	local root = flight.fighter.root
	local velocity = root.AssemblyLinearVelocity
	local moving, keys = flat(velocity), flight.keys
	if not grounded(flight) then
		if flight.sliding and now - flight.since > 0.2 then
			setSliding(flight, false) -- over an edge
		end
		moving = Rope.lean(moving, keys * MOVEMENT.Walk, dt)
		root.AssemblyLinearVelocity = Vector3.new(moving.X, velocity.Y, moving.Z)
		drive(flight, moving)
		return
	end
	if flight.sliding then
		local down = cast(root.Position, Vector3.new(0, -CombatRules.Feet - 2, 0))
		moving = Rope.slide(moving, keys, if down then down.Normal else Vector3.yAxis, Workspace.Gravity, dt)
		if moving.Magnitude <= SLIDING.Ends then
			rest(flight)
			return
		end
	else
		local brake
		moving, brake = Rope.glide(moving, keys, dt)
		local speed = moving.Magnitude - brake * dt
		if speed <= MOVEMENT.Sprint then
			rest(flight)
			return
		end
		moving = moving.Unit * speed
	end
	root.AssemblyLinearVelocity = Vector3.new(moving.X, velocity.Y, moving.Z)
	drive(flight, moving)
end

local function step(flight: Flight, now: number, dt: number)
	local fighter = flight.fighter
	if flight.statesOff and now >= flight.liftOffUntil then
		allowGround(flight, true)
	end
	if grounded(flight) then
		flight.airJumps = 0
		flight.groundY = fighter.root.Position.Y - CombatRules.Feet
	end
	if not (flight.line or flight.rush or flight.soaring) then
		return
	end
	if KnockbackService.moving(fighter) or fighter.state == "Stunned" then
		-- a blow has cut the rope already; a dash lets go of it
		if flight.line then
			GrappleService.letGo(fighter)
		end
		rest(flight)
		return
	end
	local line, rush = flight.line, flight.rush
	if line then
		stepLine(flight, line, now, dt)
	elseif rush then
		local root = fighter.root
		if now >= rush.untilTime or (rush.lands and grounded(flight)) then
			flight.rush = nil
			local velocity = root.AssemblyLinearVelocity
			if rush.lands and grounded(flight) then
				root.AssemblyLinearVelocity = Vector3.new(0, math.min(velocity.Y, 0), 0)
				rest(flight)
			else
				soar(flight, Vector3.new(velocity.X, math.max(velocity.Y, -MOVEMENT.HardLanding), velocity.Z), now)
			end
			return
		end
		local going = rush.velocity
		if grounded(flight) then
			going = Vector3.new(going.X, math.max(going.Y, 0), going.Z)
		end
		root.AssemblyLinearVelocity = going + Vector3.new(0, Workspace.Gravity * dt, 0)
		drive(flight, flat(going))
	else
		stepSoaring(flight, now, dt)
	end
end

-- Bots come and go ------------------------------------------------------------------------------------
function BotFlight.add(fighter: Fighter)
	flights[fighter] = {
		fighter = fighter,
		line = nil,
		rush = nil,
		soaring = false,
		since = 0,
		sliding = false,
		pushAt = 0,
		look = Vector3.zAxis,
		keys = Vector3.zero,
		airJumps = 0,
		groundY = fighter.root.Position.Y - CombatRules.Feet,
		statesOff = false,
		liftOffUntil = 0,
	}
end

function BotFlight.remove(fighter: Fighter)
	local flight = flights[fighter]
	if flight then
		setSliding(flight, false)
		flights[fighter] = nil
	end
end

function BotFlight.start()
	task.spawn(function()
		rays.FilterDescendantsInstances = { Workspace:WaitForChild("Fighters") }
		ArenaPlaces.watch(function()
			local hooks = Workspace:WaitForChild("Arena"):FindFirstChild("Hooks")
			table.clear(floating)
			for _, part in if hooks then hooks:GetDescendants() else {} do
				if part:IsA("BasePart") and part:GetAttribute("HookPoint") == true then
					table.insert(floating, part)
				end
			end
		end)
	end)
	RunService.PreSimulation:Connect(function(dt: number)
		local now = Workspace:GetServerTimeNow()
		for _, flight in flights do
			if flight.fighter.alive and flight.fighter.root:IsDescendantOf(Workspace) then
				step(flight, now, dt)
			end
		end
	end)
end

return BotFlight
