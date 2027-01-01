--!strict
--[[
	What a bot does with its grapple hook: when it throws it and where, how it flies, when it strikes and when it lets go.
	BotFlight moves the body, BotService does everything on foot and asks here first.

	A person sees a hook point and knows from experience roughly where a swing on it leads. A bot flies the first two seconds of it
	in its head instead, with the same arithmetic as the real rope, for every point in reach. On the way it does what a person
	does: it looks past the hook to where it wants to go, keeps an eye on where it would come down, and lets go when that is good.
	It throws late, misjudges a little and sometimes forgets that it has a hook at all, how much of each is its skill.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Services = script.Parent.Services
local ArenaLayout = require(ReplicatedStorage.Shared.ArenaLayout) :: any
local ArenaPlaces = require(ReplicatedStorage.Shared.Util.ArenaPlaces)
local BotFlight = require(script.Parent.BotFlight)
local CombatRules = require(ReplicatedStorage.Shared.Util.CombatRules)
local CombatService = require(Services.CombatService)
local FighterService = require(Services.FighterService)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local GrappleService = require(Services.GrappleService)
local HitboxService = require(Services.HitboxService)
local KnockbackService = require(Services.KnockbackService)
local Rope = require(ReplicatedStorage.Shared.Util.Rope)
local Swing = require(ReplicatedStorage.Shared.Util.Swing)
local Types = require(ReplicatedStorage.Shared.Types)
local WeaponConfig = require(ReplicatedStorage.Shared.WeaponConfig)

type Fighter = Types.Fighter
export type Skill = { reaction: number, block: number, aim: number, aggression: number, rope: number, save: number }
export type Mind = {
	fighter: Fighter,
	skill: Skill,
	considerAt: number, -- does not think about the hook before this
	onFootUntil: number, -- neither hook nor slide before this, except to save itself from a fall
	goal: Vector3, -- where the flight under way is to end
	foe: Fighter?, -- who it is to end at
	finish: "Strike" | "Move", -- how
	charging: boolean, -- holds a heavy attack back
	chargedAt: number,
	thrownAt: number,
	promised: number, -- how close to the goal it thinks this rope can bring it, in studs
	timing: number, -- seconds this strike comes too early or too late
	wobble: Vector3, -- how far beside it looks
	nearest: number, -- the best landing so far on this rope, in studs from the goal
	landed: boolean, -- has touched the ground since the rope
	fallingSince: number?,
	saves: boolean, -- will it think of the hook in this fall?
}
-- What BotService knows about the arena
type World = {
	solid: (Vector3) -> boolean, -- is there ground under this point that stays?
	home: (Vector3) -> Vector3, -- the middle of the nearest island
}

local BotPilot = {}

local ROPE, RUSH = GameConfig.Grapple, GameConfig.Rush
local STEP = 1 / 20 -- of a flight in the head
local AHEAD = 2.4 -- seconds of it
local PLANE = 0 -- height of a body that stands on the big islands, or in the street
ArenaPlaces.watch(function()
	PLANE = ArenaLayout.top + CombatRules.Feet
end)
local EARLIEST = 0.4 -- seconds on a rope before letting go is worth it
local HOLD = GameConfig.Fighter.ChargeStart + 0.04 -- a blow let go sooner than this is an ordinary heavy attack
local SECOND_THOUGHTS = 1 -- seconds in which no moment for the rope move came: strike instead
local TIRED = 2.8 -- after which any safe landing will do
local WEAK = 35 -- health at which somebody thinks of leaving
local HOOK_FOE = 0.4 -- chance to hook somebody who stands there; those who fly are easier prey
local BRAKES = 2 * Rope.Thrown
local LEAN = Rope.AirPower * GameConfig.Movement.LaunchedControl -- studs per second squared that keys bend a flight with
local DASH = GameConfig.Movement.DashSpeed * GameConfig.Movement.DashTime
local FAST = GameConfig.Movement.Sprint -- a second jump in a flight faster than this only carries it further

local rng = Random.new()
local world: World

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function unit(v: Vector3): Vector3
	return if v.Magnitude > 1e-3 then v.Unit else Vector3.zero
end

function BotPilot.init(knows: World)
	world = knows
end

function BotPilot.new(fighter: Fighter, skill: Skill): Mind
	return {
		fighter = fighter,
		skill = skill,
		considerAt = Workspace:GetServerTimeNow() + rng:NextNumber(0.5, 2.5),
		onFootUntil = 0,
		goal = fighter.root.Position,
		foe = nil,
		finish = "Strike",
		charging = false,
		chargedAt = 0,
		thrownAt = 0,
		promised = 0,
		timing = 0,
		wobble = Vector3.zero,
		nearest = math.huge,
		landed = true,
		fallingSince = nil,
		saves = true,
	}
end

-- Looking ahead -------------------------------------------------------------------------------------
-- Where a body comes down to this height. Nil: it never gets up there.
local function fall(position: Vector3, velocity: Vector3, height: number): Vector3?
	local gravity = math.max(Workspace.Gravity, 10)
	local under = velocity.Y * velocity.Y + 2 * gravity * (position.Y - height)
	if under < 0 then
		return nil
	end
	local place = position + flat(velocity) * ((velocity.Y + math.sqrt(under)) / gravity)
	return Vector3.new(place.X, height, place.Z)
end

-- The same onto ground that stays, with room to stop: at the height of the goal, or else of the big islands
local function landing(position: Vector3, velocity: Vector3, height: number): Vector3?
	local along = flat(velocity)
	local room = unit(along) * math.min(along.Magnitude ^ 2 / BRAKES, 24)
	for _, level in { height, PLANE } do
		local place = fall(position, velocity, level)
		if place and world.solid(place) and world.solid(place + room) then
			return place
		end
	end
	return nil
end

-- First at the hook, then past it to where the flight is to go
local function lookFor(position: Vector3, hook: Vector3, goal: Vector3, held: number): Vector3
	local toHook = unit(hook - position)
	if held < 0.25 then
		return toHook
	end
	return unit(unit(goal + Vector3.new(0, 8, 0) - position) + toHook * 0.35)
end

-- How close to the goal a swing on this point can lead, and where it comes down then
local function imagine(position: Vector3, velocity: Vector3, hook: Vector3, goal: Vector3): (number, Vector3)
	local gravity = Workspace.Gravity
	if HitboxService.ground(position, CombatRules.Feet + 1) then
		velocity = Vector3.new(velocity.X, ROPE.StartHop, velocity.Z)
	end
	velocity += unit(hook - position) * ROPE.StartPush
	local length = Rope.length(math.huge, (hook - position).Magnitude)
	local best, place = math.huge, goal
	for held = STEP, AHEAD, STEP do
		length = Rope.length(length, (hook - position).Magnitude)
		local look = lookFor(position, hook, goal, held)
		velocity = Rope.pull(position, velocity, hook, length, look, unit(flat(goal - position)), false, gravity, STEP)
			- Vector3.new(0, gravity * STEP, 0)
		position += velocity * STEP
		if position.Y < goal.Y - 6 and position.Y < PLANE - 1 then
			break
		elseif held >= EARLIEST then
			local down = fall(position, Rope.leave(velocity, held, false), goal.Y)
			local off = if down then flat(down - goal).Magnitude + held * 4 else math.huge
			if down and off < best then
				best, place = off, down
			end
		end
	end
	return best, place
end

-- The floating point whose swing ends nearest to the goal, no further from it than `within`
local function bestPoint(position: Vector3, velocity: Vector3, goal: Vector3, within: number): (BotFlight.Hook?, number)
	local found: { { part: BasePart, off: number, place: Vector3 } } = {}
	for _, part in BotFlight.points() do
		local at = part.Position
		if at.Y > position.Y + 5 and (at - position).Magnitude < ROPE.Range - 2 then
			local off, place = imagine(position, velocity, at, goal)
			if off <= within then
				table.insert(found, { part = part, off = off + rng:NextNumber(0, 6), place = place })
			end
		end
	end
	table.sort(found, function(a, b)
		return a.off < b.off
	end)
	for i = 1, math.min(#found, if ArenaLayout.streets then 6 else 3) do
		-- in a city a house may stand between the hook and where the swing would end
		local open = not ArenaLayout.streets or HitboxService.reaches(found[i].part.Position - Vector3.new(0, 4, 0), found[i].place)
		if open and world.solid(found[i].place) then
			local hook = BotFlight.find(position, found[i].part.Position)
			if hook and hook.part == found[i].part then
				return hook, flat(found[i].place - goal).Magnitude
			end
		end
	end
	return nil, 0
end

-- Throwing --------------------------------------------------------------------------------------------
local function setOff(mind: Mind, goal: Vector3, foe: Fighter?, promised: number)
	local aim = math.rad(mind.skill.aim) * 0.5
	mind.goal, mind.foe, mind.promised = goal, foe, promised
	mind.thrownAt = Workspace:GetServerTimeNow()
	mind.finish = if CombatService.specialIn(mind.fighter) <= 0 and rng:NextNumber() < 0.65 then "Move" else "Strike"
	mind.timing = rng:NextNumber(-1, 1) * mind.skill.reaction * 0.12
	mind.wobble = Vector3.new(rng:NextNumber(-aim, aim), rng:NextNumber(-aim, aim), rng:NextNumber(-aim, aim))
	mind.nearest, mind.landed, mind.fallingSince = math.huge, false, nil
end

local function throw(mind: Mind, goal: Vector3, foe: Fighter?, hook: BotFlight.Hook?, promised: number?): boolean
	if not hook or not BotFlight.throw(mind.fighter, hook) then
		return false
	end
	CombatService.block(mind.fighter, false)
	setOff(mind, goal, foe, promised or 0)
	return true
end

local function enemyNear(fighter: Fighter, position: Vector3): number
	local nearest = math.huge
	for _, other in FighterService.all() do
		if not FighterService.friends(fighter, other) then
			nearest = math.min(nearest, (other.root.Position - position).Magnitude)
		end
	end
	return nearest
end

-- The outer island with the most room round it that is not too far to swing to
local function shelter(fighter: Fighter, position: Vector3): Vector3?
	local best: Vector3?, most = nil, 25
	for _, island in ArenaPlaces.list("outer") do
		local place = Vector3.new(island.position[1], PLANE, island.position[3])
		local away = (place - position).Magnitude
		local room = enemyNear(fighter, place)
		if away > 40 and away < 130 and room > most then
			best, most = place, room
		end
	end
	return best
end

-- Ground that is there now and will not be in a moment
local function treacherous(place: Vector3): boolean
	return HitboxService.ground(place, 9) ~= nil and not world.solid(place)
end

local function hookFoe(mind: Mind, target: Fighter, position: Vector3, distance: number, afoot: boolean): Types.HookResult
	local place = target.root.Position
	if distance < 13 or distance > ROPE.FighterRange or not HitboxService.reaches(position, place) then
		return "Refused"
	end
	local flying = target.state == "Stunned" or GrappleService.isRoped(target) or HitboxService.airborne(place)
	if flying and not HitboxService.ground(place, 40) and target.root.AssemblyLinearVelocity.Y < 0 then
		return "Refused" -- the fall does the work; nobody pulls their victim out of it
	elseif target.state == "Blocking" and CombatRules.covers(target.yaw, position - place) then
		return "Refused"
	elseif rng:NextNumber() > (if flying or not afoot then 0.8 else HOOK_FOE) then
		return "Refused"
	end
	local how = BotFlight.hook(mind.fighter, target)
	if how == "Fly" then
		setOff(mind, place, target, 0)
	end
	return how
end

-- Over there on the hook, all the way or a good part of it. False if there is no good point for it.
local function swingTo(
	mind: Mind,
	goal: Vector3,
	foe: Fighter?,
	position: Vector3,
	velocity: Vector3,
	distance: number,
	afoot: boolean
): boolean
	if throw(mind, goal, foe, bestPoint(position, velocity, goal, 16)) then
		return true
	end
	if goal.Y > position.Y + 8 or not afoot then
		-- up onto something, or over a gap: hook the edge itself
		local near = goal
		local hook = BotFlight.edge(position, ROPE.Range - 2, function(top)
			return (top - near).Magnitude < 26 and world.solid(top)
		end)
		if throw(mind, goal, foe, hook) then
			return true
		end
	end
	-- not all the way there, but a good part of it
	if distance > 50 or not afoot then
		if throw(mind, goal, foe, bestPoint(position, velocity, goal, distance * 0.65)) then
			return true
		end
		local step = BotFlight.edge(position, ROPE.Range - 2, function(top)
			return (top - goal).Magnitude < distance - 15 and world.solid(top)
		end)
		if step and throw(mind, step.point, foe, step) then
			return true
		end
	end
	return false
end

--[[
	On its feet: is this a moment for the hook? "Pull": the target is on its way here. Anything but "Refused" has used the hook.
	afoot: the target can be walked to over ground there is.
]]
function BotPilot.consider(mind: Mind, target: Fighter, position: Vector3, afoot: boolean, now: number): Types.HookResult
	local fighter, skill = mind.fighter, mind.skill
	if now < math.max(mind.considerAt, mind.onFootUntil) or fighter.state ~= "Idle" or GrappleService.readyIn(fighter) > 0 then
		return "Refused"
	end
	mind.considerAt = now + rng:NextNumber(0.3, 0.8) * (0.6 + skill.reaction)
	if rng:NextNumber() > skill.rope then
		return "Refused"
	end
	local velocity, place = fighter.root.AssemblyLinearVelocity, target.root.Position
	local distance = (place - position).Magnitude
	if treacherous(place) then
		return "Refused"
	end

	if fighter.humanoid.Health < WEAK and enemyNear(fighter, position) < 16 and rng:NextNumber() < 0.5 then
		local away = shelter(fighter, position)
		if away and throw(mind, away, nil, bestPoint(position, velocity, away, 30)) then
			return "Fly"
		end
	end
	if now >= target.protectedUntil then
		local how = hookFoe(mind, target, position, distance, afoot)
		if how ~= "Refused" then
			return how
		end
	end
	if distance < 24 and afoot then
		-- close enough to fight; now and then somebody swings up all the same, to come down on them
		if distance < 10 or rng:NextNumber() > 0.3 then
			return "Refused"
		end
	end
	local goal = if HitboxService.ground(place, 30) then place else world.home(place) + Vector3.new(0, CombatRules.Feet, 0)
	return if swingTo(mind, goal, target, position, velocity, distance, afoot) then "Fly" else "Refused"
end

-- On the way to a place, not to a fighter
function BotPilot.travel(mind: Mind, goal: Vector3, position: Vector3, afoot: boolean, now: number): boolean
	local fighter = mind.fighter
	if now < math.max(mind.considerAt, mind.onFootUntil) or fighter.state ~= "Idle" or GrappleService.readyIn(fighter) > 0 then
		return false
	end
	mind.considerAt = now + rng:NextNumber(0.3, 0.8) * (0.6 + mind.skill.reaction)
	if rng:NextNumber() > mind.skill.rope or treacherous(goal) then
		return false
	end
	return swingTo(mind, goal, nil, position, fighter.root.AssemblyLinearVelocity, (goal - position).Magnitude, afoot)
end

-- Nothing but air below. True once it hangs on a rope again.
function BotPilot.save(mind: Mind, position: Vector3, now: number): boolean
	local fighter, skill = mind.fighter, mind.skill
	if fighter.state == "Stunned" then
		return false
	end
	local since = mind.fallingSince
	if not since then
		mind.fallingSince = now
		mind.saves = rng:NextNumber() < skill.save
		return false
	elseif now - since < skill.reaction * 0.6 then
		return false
	end
	local home = world.home(position)
	if mind.saves and GrappleService.readyIn(fighter) <= 0 then
		local hook = BotFlight.edge(position, ROPE.Range - 2, world.solid)
		if hook and throw(mind, hook.point, nil, hook) then
			return true
		end
		local goal = home + Vector3.new(0, CombatRules.Feet, 0)
		if throw(mind, goal, nil, bestPoint(position, fighter.root.AssemblyLinearVelocity, goal, 40)) then
			return true
		end
	end
	local velocity = fighter.root.AssemblyLinearVelocity
	if velocity.Y < -12 and (flat(velocity).Magnitude < FAST or velocity:Dot(flat(home - position)) > 0) then
		BotFlight.airJump(fighter, unit(flat(home - position)))
	end
	return false
end

-- Striking --------------------------------------------------------------------------------------------
local function aimAt(fighter: Fighter, way: Vector3)
	fighter.yaw = Swing.yawOf(way)
	fighter.pitch = math.clamp(math.atan2(way.Y, math.max(flat(way).Magnitude, 0.5)), -1.3, 1.3)
end

-- A held blow that has no use any more: raising the guard for a moment drops it
local function drop(mind: Mind)
	if mind.charging then
		mind.charging = false
		CombatService.block(mind.fighter, true)
		CombatService.block(mind.fighter, false)
	end
end

local function ropeMove(mind: Mind, foe: Fighter, offset: Vector3, closing: number): boolean
	local fighter = mind.fighter
	local rope, distance = WeaponConfig.Weapons[fighter.weapon].rope, offset.Magnitude
	local good = false
	aimAt(fighter, offset)
	if rope.fall then
		local place, height = HitboxService.dive(fighter.root.Position, fighter.yaw, rope.fall)
		if place then
			-- they walk on while it falls
			local later = foe.root.Position + flat(foe.root.AssemblyLinearVelocity) * (height * rope.fall.height / rope.fall.speed)
			good = flat(later - place).Magnitude < 11 and math.abs(later.Y - CombatRules.Feet - place.Y) < 4
		end
	elseif rope.burst then
		good = distance > 9 and distance < 32 and world.solid(foe.root.Position + unit(flat(offset)) * 12)
	elseif rope.drag then
		good = distance > 8 and distance < rope.drag.range - 3 and foe.state ~= "Blocking"
	else
		good = closing > RUSH.From and distance - closing * (rope.windup + rope.active * 0.4) < rope.range * 0.9
	end
	if not good then
		return false
	end
	local go = BotFlight.ropeMove(fighter)
	-- the blade follows only a share of the tilt; a burst or a drag goes exactly where it is aimed
	local pitch = if rope.burst or rope.drag then fighter.pitch else math.clamp(fighter.pitch / Swing.PITCH_SHARE, -1.3, 1.3)
	if go and CombatService.ropeMove(fighter, rng:NextNumber(-math.pi, math.pi), fighter.yaw, pitch) then
		go()
		mind.finish = "Strike"
		return true
	end
	return false
end

-- Everything that is done with the weapon at the speed of a rope
local function strike(mind: Mind, foe: Fighter, position: Vector3, velocity: Vector3, now: number)
	local fighter = mind.fighter
	local offset = foe.root.Position - position
	local relative = velocity - foe.root.AssemblyLinearVelocity
	local closing, distance = relative:Dot(unit(offset)), offset.Magnitude
	if now < foe.protectedUntil or GrappleService.sinceRope(fighter) > RUSH.StrikeAfter then
		return
	end
	if mind.finish == "Move" and CombatService.specialIn(fighter) <= 0 then
		if fighter.state == "Idle" then
			ropeMove(mind, foe, offset, closing)
		end
		if now - mind.thrownAt > SECOND_THOUGHTS then
			mind.finish = "Strike"
		end
		return
	end
	if not mind.charging then
		if fighter.state == "Idle" and distance < 70 then
			aimAt(fighter, offset)
			mind.charging = CombatService.attack(fighter, "ChargeStart", rng:NextNumber(-math.pi, math.pi), fighter.yaw, 0)
			mind.chargedAt = now
		end
		return
	elseif now - mind.chargedAt < HOLD then
		return
	end
	local def = WeaponConfig.Weapons[fighter.weapon].strike
	local later = def.windup + def.active * 0.4 + mind.timing
	local then_ = offset - relative * later -- where they are when the blade is out
	local passing = offset:Dot(relative) < 0 and distance < def.range + 4
	if then_.Magnitude < def.range * 0.85 or passing then
		local way = if then_.Magnitude > 1.5 then then_ else offset
		aimAt(fighter, way + mind.wobble * way.Magnitude * 0.6)
		local pitch = math.clamp(fighter.pitch / Swing.PITCH_SHARE, -1.3, 1.3)
		-- a sideways blade reaches whoever is passed on either side
		local angle = (if rng:NextNumber() < 0.5 then 0 else math.pi) + rng:NextNumber(-0.5, 0.5)
		CombatService.attack(fighter, "StrikeRelease", angle, fighter.yaw, pitch)
		mind.charging = false
		mind.finish = "Move" -- if there is another pass
	end
end

-- Flying ----------------------------------------------------------------------------------------------
local function onRope(mind: Mind, held: number, hook: Vector3, position: Vector3, velocity: Vector3)
	local fighter = mind.fighter
	local goal = if held > TIRED then world.home(position) + Vector3.new(0, CombatRules.Feet, 0) else mind.goal
	BotFlight.steer(fighter, lookFor(position, hook, goal, held) + mind.wobble, unit(flat(goal - position)))
	if held < EARLIEST then
		return
	elseif mind.foe and treacherous(goal) then
		-- not there any more
		mind.foe, mind.goal = nil, world.home(position) + Vector3.new(0, CombatRules.Feet, 0)
	end
	local jumped = false
	local down = landing(position, Rope.leave(velocity, held, false), goal.Y)
	local off = if down then flat(down - goal).Magnitude else math.huge
	if off > 9 then
		-- a jump off the rope goes further
		local further = landing(position, Rope.leave(velocity, held, true), goal.Y)
		local left = if further then flat(further - goal).Magnitude else math.huge
		if left < off - 4 then
			down, off, jumped = further, left, true
		end
	end
	if not down then
		return
	end
	-- there, or as close as this swing comes, or tired of it
	if off < 7 or off < mind.promised + 3 or (off > mind.nearest + 1.5 and off < mind.promised + 28) or held > TIRED then
		BotFlight.letGo(fighter, jumped)
	end
	mind.nearest = math.min(mind.nearest, off)
end

-- Which way to lean so that the flight ends on ground that stays, as near to the goal as that goes. Nil: leaning is not enough.
local function lean(position: Vector3, velocity: Vector3, goal: Vector3): Vector3?
	local along = unit(flat(velocity))
	local side = Vector3.new(-along.Z, 0, along.X)
	local best: Vector3?, nearest = nil, math.huge
	for _, keys in { Vector3.zero, unit(flat(goal - position)), -along, side, -side } do
		for _, level in { goal.Y, PLANE } do
			local straight = fall(position, velocity, level)
			if straight then
				local speed = flat(velocity).Magnitude
				local seconds = if speed > 1 then flat(straight - position).Magnitude / speed else 0
				local change = keys * LEAN * seconds
				local place = straight + change * (seconds / 2)
				local last = flat(velocity) + change
				local off = flat(place - goal).Magnitude
				local room = unit(last) * math.min(last.Magnitude ^ 2 / BRAKES, 24)
				if off < nearest and world.solid(place) and world.solid(place + room) then
					best, nearest = keys, off
				end
			end
		end
	end
	return best
end

local function inAir(mind: Mind, position: Vector3, velocity: Vector3, now: number)
	local fighter = mind.fighter
	local keys = lean(position, velocity, mind.goal)
	if keys then
		mind.fallingSince = nil
		BotFlight.steer(fighter, unit(velocity), keys)
		return
	end
	local back = unit(flat(world.home(position) - position))
	BotFlight.steer(fighter, back, back)
	-- a dash ends a flight that goes too far: whoever comes out of it drops where they are
	if velocity.Y < 15 and CombatService.dashIn(fighter) <= 0 then
		for _, way in { unit(flat(mind.goal - position)), back, -unit(flat(velocity)) } do
			local place = position + way * DASH
			if world.solid(Vector3.new(place.X, PLANE, place.Z)) and position.Y > PLANE - 1 and CombatService.dash(fighter, way) then
				return
			end
		end
	end
	if velocity.Y < 15 and not BotPilot.save(mind, position, now) and velocity.Y < 0 and position.Y < PLANE + 12 then
		CombatService.dash(fighter, back)
	end
end

-- Landed with speed left: on towards the target, but never over an edge
local function onGround(mind: Mind, position: Vector3, velocity: Vector3)
	local fighter = mind.fighter
	local moving = flat(velocity)
	local speed, way = moving.Magnitude, unit(moving)
	local goal = if mind.foe then mind.foe.root.Position else mind.goal
	local toGoal = flat(goal - position)
	local first = not mind.landed
	mind.landed, mind.fallingSince = true, nil
	local stop = speed * speed / BRAKES + speed * 0.1 + 4
	if not world.solid(position + way * stop) or not world.solid(position + way * stop * 0.5) then
		BotFlight.slide(fighter, false)
		BotFlight.steer(fighter, way, Vector3.zero)
		return
	end
	if toGoal.Magnitude < stop or way:Dot(unit(toGoal)) < 0.2 then
		BotFlight.slide(fighter, false) -- that is as far as it wants to go
		BotFlight.steer(fighter, unit(toGoal), Vector3.zero)
		return
	end
	BotFlight.steer(fighter, unit(toGoal), unit(toGoal))
	if first and rng:NextNumber() < mind.skill.rope * 0.7 then
		BotFlight.slide(fighter, true)
	elseif not first and toGoal.Magnitude > 25 and rng:NextNumber() < 0.06 then
		-- out of the slide with a jump, if that jump ends on something
		local keep = moving * GameConfig.Movement.Slide.Hop
		if landing(position, keep + Vector3.new(0, 47, 0), position.Y) then
			BotFlight.bounce(fighter)
		end
	end
end

-- While BotFlight moves the body. Returns true in the air, false with the feet on the ground, where BotService may attack as ever.
function BotPilot.fly(mind: Mind, now: number): boolean
	local fighter = mind.fighter
	local position, velocity = fighter.root.Position, fighter.root.AssemblyLinearVelocity
	local foe = mind.foe
	if foe and (not foe.alive or not foe.root:IsDescendantOf(Workspace)) then
		foe, mind.foe = nil, nil
	end
	if foe and HitboxService.ground(foe.root.Position, 30) then
		mind.goal = foe.root.Position + flat(foe.root.AssemblyLinearVelocity) * 0.25
	end
	local held, hook = BotFlight.roped(fighter)
	local airborne = held ~= nil or fighter.humanoid.FloorMaterial == Enum.Material.Air
	if airborne then
		if held then
			onRope(mind, held, hook, position, velocity)
		else
			inAir(mind, position, velocity, now)
		end
		if foe then
			strike(mind, foe, position, velocity, now)
		end
		if fighter.state == "Idle" or (fighter.state == "Windup" and mind.charging) then
			-- the body turns to whoever it is about to hit, or to where it flies
			local near = foe and (foe.root.Position - position).Magnitude < 40
			local way = if foe and near then foe.root.Position - position else velocity
			if flat(way).Magnitude > 1 then
				aimAt(fighter, way)
			end
		end
	else
		onGround(mind, position, velocity)
	end
	if mind.charging and (not foe or not airborne) then
		BotPilot.settle(mind)
	end
	return airborne
end

-- Back on its feet with a blow still held: on whoever is there, or not at all
function BotPilot.settle(mind: Mind)
	if not mind.charging then
		return
	end
	local fighter, foe = mind.fighter, mind.foe
	if fighter.state ~= "Windup" then
		mind.charging = false -- a blow took it away
		return
	end
	local offset = if foe and foe.alive then foe.root.Position - fighter.root.Position else Vector3.one * 1e3
	if offset.Magnitude < WeaponConfig.Weapons[fighter.weapon].light.range + 3 then
		mind.charging = false
		aimAt(fighter, offset)
		CombatService.attack(fighter, "ChargeRelease", rng:NextNumber(-math.pi, math.pi), fighter.yaw, 0)
	else
		drop(mind)
	end
end

-- For a run over open ground: people slide and hop on their way instead of only running
function BotPilot.hurry(mind: Mind, position: Vector3, way: Vector3, goal: Vector3): boolean
	local fighter = mind.fighter
	if Workspace:GetServerTimeNow() < mind.onFootUntil then
		return false
	elseif rng:NextNumber() > mind.skill.rope * 0.07 or fighter.state ~= "Idle" or KnockbackService.moving(fighter) then
		return false
	elseif not world.solid(position + way * 14) or not world.solid(position + way * 26) then
		return false
	end
	if BotFlight.slide(fighter, true) then
		mind.goal, mind.foe, mind.landed = goal, nil, true
		return true
	end
	return false
end

return BotPilot
