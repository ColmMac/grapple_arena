--!strict
--[[
	Players move their own characters, so the server checks where they turn up. Ten times a second each player's path is held
	against what its fighter can do. One odd sample means nothing on a bad connection; only what adds up is acted on.

	Speed:    a budget of studs that fills at the highest allowed speed and is spent by moving. A stalled connection saves up
	          budget and spends it in one jump, which is fine. Moving too fast for long runs it dry.
	Launches: whoever throws a fighter calls allow() with its speed, which hands out extra studs for a while.
	Ropes:    on a grapple rope the budget fills at the speed of a swing. GrappleService sees to it that the rope is real, that its
	          end stays within reach and that it does not last.
	Carry:    the speed of a rope outlives it, in the air and in a slide. How much of it may be left fades slowly, and quickly for
	          somebody who only runs. The device says when it slides, which decides no more than which of the two it is.
	Height:   without such a gift nobody gets higher above the last ground than a jump goes, or stays up longer than one lasts.
	Teleport: a leap far beyond every budget is undone at once.

	Placed:   the first samples after a placement may still show the old place, so they are not looked at. Where they led is:
	          the first one after that is held against the spot the fighter was put on.

	Enough strikes and the fighter is put back where it last stood honestly. Falling out of the arena is never undone: cheating
	a little must not be a way to be saved.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ArenaPlaces = require(Shared.Util.ArenaPlaces)
local GameConfig = require(Shared.GameConfig)
local ModeConfig = require(Shared.ModeConfig)
local Net = require(Shared.Net)
local Swing = require(Shared.Util.Swing)
local Types = require(Shared.Types)
local WeaponConfig = require(Shared.WeaponConfig)
local FighterService = require(script.Parent.FighterService)

type Fighter = Types.Fighter

local MovementService = {}

local RULES = GameConfig.Movement
local INTERVAL = 0.1
local NORMAL_GRAVITY = 130
local SAVED_SECONDS = 0.8 -- of movement the budget can hold: how long a connection may stall unpunished
local ROPE_SECONDS = 0.4 -- the same on a rope
local STRIKE_STUDS = 2.5 -- unpaid studs in one sample that make a whole strike
local WORST_STRIKE = 2 -- one sample never counts for more, however far it leaps
local GRACE = 0.6 -- an allowance starts late on the player's device and its last samples arrive late here
local TELEPORT = 16 -- studs beyond every budget in one sample; a sprinter whose connection stalls for 1.5 s stays below it
local PLATFORM = 24 -- extra speed for riders of moving platforms
local FORGIVE = 0.2 -- strikes forgotten per second
local JUMP_MARGIN = 5 -- studs above a clean jump
-- The highest a jump and a second one in the air lead: best shortly before the top of the first
local HIGHEST_JUMP = RULES.JumpHeight + RULES.AirJumpHeight * 1.35
local FALLING_OUT = 18 -- below the last safe place: a ring-out in progress

type Allowance = { studs: number, untilTime: number }
type Record = {
	position: Vector3,
	at: number,
	budget: number,
	allowances: { Allowance },
	flyUntil: number, -- until then height is not checked
	groundY: number,
	airSince: number,
	strikes: number,
	safe: CFrame,
	carry: number, -- what may be left of the speed of the last rope
	sliding: boolean, -- says its own device
	speed: number, -- how fast it was over the last samples, up and down included
	settling: number, -- after being placed, until the player's device agrees about the position; `position` stays the spot meanwhile
}
local records: { [Fighter]: Record } = {}
local roped: { [Fighter]: boolean } = {}

local rays = RaycastParams.new()
rays.FilterType = Enum.RaycastFilterType.Exclude
rays.RespectCanCollide = true

local function newRecord(fighter: Fighter): Record
	local cframe = fighter.root.CFrame
	local now = os.clock()
	return {
		position = cframe.Position,
		at = now,
		budget = RULES.Sprint * SAVED_SECONDS,
		allowances = {},
		flyUntil = now + 1,
		groundY = cframe.Position.Y,
		airSince = now,
		strikes = 0,
		safe = cframe,
		carry = 0,
		sliding = false,
		speed = 0,
		settling = now + 0.5,
	}
end

-- Expect the fighter to move this fast for a while (dash, launch, pad), so the speed check stays quiet. startsIn: seconds until it
-- begins, for things with a wind-up.
function MovementService.allow(fighter: Fighter, speed: number, seconds: number, startsIn: number?)
	if not fighter.player then
		return
	end
	local record = records[fighter]
	if not record then
		record = newRecord(fighter)
		records[fighter] = record
	end
	local untilTime = os.clock() + (startsIn or 0) + seconds + GRACE
	if #record.allowances >= 8 then
		table.remove(record.allowances, 1)
	end
	-- only what goes beyond running: that much is in the budget already, and swings would hand it out a second time
	local extra = math.max(speed - RULES.Sprint, 0) * seconds * RULES.SpeedTolerance + 4
	table.insert(record.allowances, { studs = extra, untilTime = untilTime })
	record.flyUntil = math.max(record.flyUntil, untilTime)
end

-- The most a rope gives this fighter: less with a flag on their back
local function ropeSpeed(fighter: Fighter): number
	return if fighter.model:GetAttribute("Carrying") then ModeConfig.Flag.CarrierSpeed else GameConfig.Grapple.MaxSpeed
end

-- The speed of a rope, which goes on in the air and over the ground after it. before: seconds until the flight begins.
function MovementService.flyOn(fighter: Fighter, before: number)
	local longer = math.sqrt(math.max(NORMAL_GRAVITY / math.max(Workspace.Gravity, 10), 1)) -- an event may keep them up
	MovementService.allow(fighter, ropeSpeed(fighter), before + GameConfig.Grapple.FlyOn * longer)
	local record = records[fighter]
	if record then
		record.carry = ropeSpeed(fighter)
	end
end

-- On a grapple rope from now on, or no longer. fliesOn: whoever lets go keeps the speed for a while.
function MovementService.rope(fighter: Fighter, on: boolean, fliesOn: boolean?)
	if not fighter.player or (roped[fighter] == true) == on then
		return
	end
	roped[fighter] = if on then true else nil
	if not on and fliesOn then
		MovementService.flyOn(fighter, 0)
	end
end

-- How fast a player's fighter really is as the server has seen it, whatever its own device says. 0 for one that only runs.
function MovementService.flying(fighter: Fighter): number
	if fighter.id < 0 and not fighter.player then
		-- a bot is moved here, so its speed is what it is
		local own = fighter.root.AssemblyLinearVelocity.Magnitude
		return if own > RULES.Sprint * RULES.SpeedTolerance then math.min(own, GameConfig.Grapple.MaxSpeed) else 0
	end
	local record = records[fighter]
	return if record and record.speed > RULES.Sprint * RULES.SpeedTolerance then math.min(record.speed, GameConfig.Grapple.MaxSpeed) else 0
end

-- The server moved the fighter: start checking afresh from here
function MovementService.placed(fighter: Fighter)
	if fighter.player then
		records[fighter] = newRecord(fighter)
	end
end

local function putBack(fighter: Fighter, record: Record)
	local player = fighter.player
	local safe = record.safe
	fighter.root.CFrame = safe
	fighter.root.AssemblyLinearVelocity = Vector3.zero
	if player then
		Net.fire(player, "Correct", safe)
	end
	MovementService.placed(fighter)
	-- no savings: being put back must not pay for the next leap
	local fresh = records[fighter]
	if fresh then
		fresh.budget = 0
	end
end

-- The last ground this player stood on, as far as the server has seen
function MovementService.safeSpot(fighter: Fighter): CFrame?
	local record = records[fighter]
	return if record then record.safe else nil
end

-- Puts a player somewhere else, at rest
function MovementService.moveTo(fighter: Fighter, place: CFrame)
	local record = newRecord(fighter)
	record.safe = place
	putBack(fighter, record)
end

-- Takes `studs` from the budget, then from the allowances. Returns what could not be paid.
local function spend(record: Record, studs: number, now: number): number
	local paid = math.min(record.budget, studs)
	record.budget -= paid
	studs -= paid
	for i = #record.allowances, 1, -1 do
		local allowance = record.allowances[i]
		if now > allowance.untilTime then
			table.remove(record.allowances, i)
		elseif studs > 0 then
			paid = math.min(allowance.studs, studs)
			allowance.studs -= paid
			studs -= paid
		end
	end
	return studs
end

local function check(fighter: Fighter, record: Record, now: number)
	local root = fighter.root
	local position = root.Position
	local dt = now - record.at
	if dt <= 0 then
		return
	end
	if position ~= position then
		putBack(fighter, record) -- not a number: nothing honest does that
		return
	end
	if now < record.settling then
		return
	end
	local moved = position - record.position
	record.position, record.at = position, now
	record.speed += (moved.Magnitude / dt - record.speed) * 0.6
	record.strikes = math.max(record.strikes - FORGIVE * dt, 0)

	-- A wide ball, not a ray: feet stand on an edge while the middle of the body is over the drop
	local down = fighter.humanoid.HipHeight + root.Size.Y / 2
	local hit = Workspace:Spherecast(position, 1, Vector3.new(0, -down - 0.6, 0), rays)
	local riding = hit ~= nil and not hit.Instance.Anchored or (hit ~= nil and hit.Instance.AssemblyLinearVelocity.Magnitude > 0.5)

	-- speed
	local weapon = WeaponConfig.Weapons[fighter.weapon]
	local top = RULES.Sprint * (if weapon then math.max(weapon.walkScale, 1) else 1) * RULES.SpeedTolerance
		+ (if riding then PLATFORM else 0)
	if roped[fighter] then
		top = math.max(top, ropeSpeed(fighter) * RULES.SpeedTolerance)
		record.flyUntil = math.max(record.flyUntil, now + GRACE)
	end
	if fighter.state == "Stunned" then
		record.carry = 0 -- they fly on with somebody else's speed, which is paid for by itself
	elseif record.carry > 0 then
		local fade = if hit and not record.sliding then GameConfig.Grapple.Glide else RULES.Slide.Fade
		record.carry = math.max(record.carry - fade * dt, 0)
		top = math.max(top, record.carry * RULES.SpeedTolerance)
	end
	-- a swing is fast enough as it is: less of it can be saved up for one leap
	record.budget =
		math.min(record.budget + top * dt, top * if roped[fighter] or record.carry > RULES.Sprint then ROPE_SECONDS else SAVED_SECONDS)
	local over = spend(record, Vector3.new(moved.X, 0, moved.Z).Magnitude, now)
	local falling = position.Y < record.safe.Y - FALLING_OUT
	if over > TELEPORT and not falling then
		putBack(fighter, record)
		return
	end
	local strike = if over > 0.5 then math.clamp(over / STRIKE_STUDS, 1, WORST_STRIKE) else 0

	-- height
	local gravity = math.max(Workspace.Gravity, 10)
	local lighter = math.max(NORMAL_GRAVITY / gravity, 1) -- jumps go higher and last longer when an event lowers gravity
	if hit then
		record.groundY, record.airSince = position.Y, now
	elseif now < record.flyUntil then
		record.groundY, record.airSince = math.max(record.groundY, position.Y), now
	else
		if position.Y > record.groundY + HIGHEST_JUMP * lighter * 1.25 + JUMP_MARGIN then
			strike = math.max(strike, 1)
		end
		-- twice the time two jumps take, and still not coming down
		local hang = 4 * math.sqrt(2 * HIGHEST_JUMP / NORMAL_GRAVITY) * lighter + 0.3
		if now - record.airSince > hang and moved.Y / dt > -12 then
			strike = math.max(strike, 1)
		end
	end

	if strike > 0 then
		record.strikes += strike
		if record.strikes >= RULES.StrikesBeforeCorrection and not falling then
			putBack(fighter, record)
		end
	elseif hit and record.strikes < 1 then
		record.safe = CFrame.new(position) * CFrame.Angles(0, Swing.yawOf(root.CFrame.LookVector), 0)
	end
end

-- What others are to see of a player's own movement
local function show(fighter: Fighter, fx: Types.CombatFx)
	for _, player in Players:GetPlayers() do
		if player ~= fighter.player then
			Net.fire(player, "CombatFx", fx)
		end
	end
end

function MovementService.init()
	Net.on("Slide", function(player: Player, on: boolean)
		local fighter = FighterService.ofPlayer(player)
		local record = fighter and records[fighter]
		if fighter and record and record.sliding ~= on and (not on or (fighter.alive and fighter.state ~= "Stunned")) then
			record.sliding = on
			show(fighter, { k = "Slide", id = fighter.id, on = on })
		end
	end)
	Net.on("AirJump", function(player: Player)
		local fighter = FighterService.ofPlayer(player)
		if fighter and fighter.alive and fighter.state ~= "Stunned" and not roped[fighter] then
			show(fighter, { k = "AirJump", id = fighter.id })
		end
	end)
	FighterService.Added:Connect(function(fighter: Fighter)
		MovementService.placed(fighter)
	end)
	FighterService.Removed:Connect(function(fighter: Fighter)
		records[fighter] = nil
		roped[fighter] = nil
	end)
	Players.PlayerRemoving:Connect(function(player)
		for fighter in records do
			if fighter.player == player then
				records[fighter] = nil
				roped[fighter] = nil
			end
		end
	end)
end

function MovementService.start()
	ArenaPlaces.arena(function(arena)
		rays.FilterDescendantsInstances = { Workspace:WaitForChild("Fighters"), (arena :: any).Hooks }
	end)
	local waited = 0
	RunService.Heartbeat:Connect(function(dt)
		waited += dt
		if waited < INTERVAL then
			return
		end
		waited = 0
		local now = os.clock()
		for _, fighter in FighterService.all() do
			-- bots are moved by the server itself
			if fighter.player and fighter.alive and fighter.root.Parent then
				local record = records[fighter]
				if record then
					check(fighter, record, now)
				else
					records[fighter] = newRecord(fighter)
				end
			end
		end
	end)
end

return MovementService
