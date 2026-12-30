--!strict
--[[
	Sends fighters flying. A player's own device moves their character, so it is told to fly and the server then looks whether it
	did. One that did not (a cheat, or a very bad connection) is taken over for a moment, pushed here and given back.
	Bots are simulated here, so they are always moved directly.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local FighterService = require(script.Parent.FighterService)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local MovementService = require(script.Parent.MovementService)
local Net = require(ReplicatedStorage.Shared.Net)
local Types = require(ReplicatedStorage.Shared.Types)

type Fighter = Types.Fighter

local MAX_SPEED = 260
local CHECKED_FROM = 30 -- weaker launches look like walking, so there is nothing to check
local CHECKED_STUN = 0.15 -- and somebody who is not held may dash against the flight at once, which is allowed
local PATIENCE = 0.4 -- seconds, on top of the ping, for a launched player to get going
local TAKEOVER = 0.35 -- seconds the server keeps a character it had to push itself
local STEER = 80 -- studs per second squared a fighter in full control can change their speed by in the air
local AFTER = 1.2 -- the speed of a launch may last this much longer than the flight over flat ground: people fall off things

-- A fighter whose sideways speed is set here every frame; the Humanoid would otherwise brake it within a few studs
type Flight = {
	velocity: Vector3, -- flat
	rise: number, -- upward speed at the start
	since: number,
	ends: number,
	steer: Vector3,
	launched: boolean, -- false: a dash or a lunge, which leaves falling alone
	owner: Player?, -- give the character back to this player afterwards
}
-- A player who should have started to fly
type Check = { velocity: Vector3, from: Vector3, direction: Vector3, needed: number, deadline: number }

local KnockbackService = {}

local flights: { [Fighter]: Flight } = {}
local checks: { [Fighter]: Check } = {}

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function giveBack(fighter: Fighter, flight: Flight)
	local owner, root = flight.owner, fighter.root
	if owner and owner.Parent and root:IsDescendantOf(workspace) and root:CanSetNetworkOwnership() then
		root:SetNetworkOwner(owner)
	end
end

local function stop(fighter: Fighter)
	local flight = flights[fighter]
	if flight then
		flights[fighter] = nil
		giveBack(fighter, flight)
	end
end

local function fly(fighter: Fighter, velocity: Vector3, now: number, seconds: number, owner: Player?)
	flights[fighter] = {
		velocity = flat(velocity),
		rise = velocity.Y,
		since = now,
		ends = now + seconds,
		steer = Vector3.zero,
		launched = true,
		owner = owner,
	}
	fighter.root.AssemblyLinearVelocity = velocity
	-- out of the walking state, which would hold the feet on the ground
	fighter.humanoid:ChangeState(Enum.HumanoidStateType.Freefall)
end

-- The player did not fly: do it for them
local function force(fighter: Fighter, velocity: Vector3, now: number)
	local root, player = fighter.root, fighter.player
	if not player or not root:IsDescendantOf(workspace) or not root:CanSetNetworkOwnership() then
		return
	end
	root:SetNetworkOwner(nil)
	MovementService.placed(fighter)
	MovementService.allow(fighter, velocity.Magnitude, TAKEOVER + AFTER)
	fly(fighter, velocity, now, TAKEOVER, player)
end

local function step(dt: number)
	local now = workspace:GetServerTimeNow()
	for fighter, check in checks do
		if not fighter.alive or (fighter.root.Position - check.from):Dot(check.direction) >= check.needed then
			checks[fighter] = nil
		elseif now >= check.deadline then
			checks[fighter] = nil
			force(fighter, check.velocity, now)
		end
	end
	for fighter, flight in flights do
		local root = fighter.root
		if not fighter.alive or now >= flight.ends or not root:IsDescendantOf(workspace) then
			stop(fighter)
			continue
		end
		local age = now - flight.since
		local velocity = root.AssemblyLinearVelocity
		local wanted = flight.velocity
		if flight.launched then
			local landed = age > 0.15 and velocity.Y < 2 and fighter.humanoid.FloorMaterial ~= Enum.Material.Air
			local stuck = age > 0.05 and flat(velocity).Magnitude < wanted.Magnitude * 0.3 -- against a wall
			if (landed or stuck) and not flight.owner then
				stop(fighter)
				continue
			end
			-- a launched fighter may lean against the flight, but not speed it up
			local steered = wanted + flight.steer * (STEER * GameConfig.Movement.LaunchedControl * dt)
			if steered.Magnitude > wanted.Magnitude and wanted.Magnitude > GameConfig.Movement.Walk then
				steered = steered.Unit * wanted.Magnitude
			end
			wanted = steered
			flight.velocity = wanted
		end
		local up = velocity.Y
		if flight.launched and age < 0.1 then
			up = flight.rise - workspace.Gravity * age -- the first moments decide whether the feet leave the ground
		end
		root.AssemblyLinearVelocity = Vector3.new(wanted.X, up, wanted.Z)
	end
end

function KnockbackService.init()
	FighterService.Removed:Connect(function(fighter: Fighter)
		checks[fighter] = nil
		flights[fighter] = nil
	end)
end

function KnockbackService.start()
	RunService.Heartbeat:Connect(step)
end

-- Sets the fighter flying. Players do it on their own device (Net "Knockback"); the server checks that they did. Bots are moved here.
function KnockbackService.launch(fighter: Types.Fighter, velocity: Vector3, stun: number)
	if velocity ~= velocity or not fighter.root:IsDescendantOf(workspace) then
		return
	end
	if velocity.Magnitude > MAX_SPEED then
		velocity = velocity.Unit * MAX_SPEED
	end
	local now = workspace:GetServerTimeNow()
	local air = math.max(0, 2 * velocity.Y / math.max(workspace.Gravity, 1))
	MovementService.allow(fighter, velocity.Magnitude, air + AFTER)
	local player = fighter.player
	if not player then
		fly(fighter, velocity, now, air + 4, nil)
		return
	end

	stop(fighter)
	Net.fire(player, "Knockback", velocity, stun)
	local away = flat(velocity)
	local sideways = away.Magnitude >= CHECKED_FROM
	if fighter.alive and stun >= CHECKED_STUN and (sideways or velocity.Y >= CHECKED_FROM) then
		checks[fighter] = {
			velocity = velocity,
			from = fighter.root.Position,
			direction = if sideways then away.Unit else Vector3.yAxis,
			needed = (if sideways then away.Magnitude else velocity.Y) * 0.1,
			deadline = now + player:GetNetworkPing() + PATIENCE,
		}
	else
		checks[fighter] = nil
	end
end

-- Bots only: moves at this flat velocity for a while (dash, lunge)
function KnockbackService.drive(fighter: Types.Fighter, velocity: Vector3, seconds: number)
	if fighter.player or velocity ~= velocity then
		return
	end
	local now = workspace:GetServerTimeNow()
	flights[fighter] = {
		velocity = flat(velocity),
		rise = 0,
		since = now,
		ends = now + seconds,
		steer = Vector3.zero,
		launched = false,
		owner = nil,
	}
end

-- Bots only: which way to lean while flying. Zero lets go.
function KnockbackService.steer(fighter: Types.Fighter, direction: Vector3)
	local flight = flights[fighter]
	if flight then
		flight.steer = if direction.Magnitude > 1 then direction.Unit else direction
	end
end

-- Is the server flying this fighter after a blow right now? Always false for players who fly by themselves.
function KnockbackService.flying(fighter: Types.Fighter): boolean
	local flight = flights[fighter]
	return flight ~= nil and flight.launched
end

-- Bots only: a dash, a lunge or a launch is moving this fighter, so nothing else may
function KnockbackService.moving(fighter: Types.Fighter): boolean
	return flights[fighter] ~= nil
end

-- Bots only: a flight ends here, because its fighter has caught themselves on a rope
function KnockbackService.halt(fighter: Types.Fighter)
	stop(fighter)
end

return KnockbackService
