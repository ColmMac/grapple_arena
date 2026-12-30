--!strict
--[[
	Ropes of the grapple hook. A player's own device does the swinging (MovementController); this decides whether there is a rope
	at all: the hook must be in something solid within reach, the cooldown over, the fighter free to act. Then it watches the rope
	and cuts it when it has lasted too long, when its fighter is stunned or gone, when what it hangs on falls, or when the
	fighter turns up further away than the rope is long.

	A hook can also meet a fighter, which the server decides alone; the thrower's device waits for the answer. Somebody who stands
	is flown to: a rope like any other, tied to them. Somebody stunned or in the air is pulled in, by an ordinary launch that
	does no damage. A guard knocks the hook away and a dodge lets it pass, and both cost the whole cooldown.

	A blow at speed and an elimination give the hook back at once.

	MovementService is told about every rope, because a swing is faster than anybody can run.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local CombatRules = require(ReplicatedStorage.Shared.Util.CombatRules)
local CombatService = require(script.Parent.CombatService)
local DamageService = require(script.Parent.DamageService)
local FighterService = require(script.Parent.FighterService)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local HitboxService = require(script.Parent.HitboxService)
local MovementService = require(script.Parent.MovementService)
local Net = require(ReplicatedStorage.Shared.Net)
local Rope = require(ReplicatedStorage.Shared.Util.Rope)
local Types = require(ReplicatedStorage.Shared.Types)

type Fighter = Types.Fighter
type Line = {
	part: BasePart,
	at: Vector3,
	length: number,
	ends: number,
	victim: Fighter?, -- who it is tied to
	paid: boolean, -- no cooldown after this one
}

local RULES = GameConfig.Grapple
local EARLY = 0.15 -- a request may be this early for its cooldown: the network does not deliver evenly
local REACH = 14 -- studs: the fighter has moved on since the server last heard where it is
local STRETCH = 30 -- a rope gives when a fast fall runs into it, and it may be tied to the air above an edge (see Rope)
local ON_PART = 1.5 -- studs the hook may be off the part's box
local SHOWN = 0.35 -- seconds a rope is seen that did not hold
local LATE = 0.5 -- the player's own device ends a rope in time; this is for one that does not

local GrappleService = {}
GrappleService.Cut = Signal.new() -- (fighter): a blow took the rope away

local lines: { [Fighter]: Line } = {}
local readyAt: { [Fighter]: number } = {}
local endedAt: { [Fighter]: number } = {} -- when the last rope came off by itself; nothing after a blow

local function tell(fighter: Fighter, fx: Types.CombatFx, everybody: boolean)
	for _, player in Players:GetPlayers() do
		if everybody or player ~= fighter.player then
			Net.fire(player, "CombatFx", fx)
		end
	end
end

local function solid(part: BasePart): boolean
	return part.CanCollide and part:IsDescendantOf(Workspace)
end

-- by: "player" let go, so their own device knows already; "blow"; "reach": the fighter is where the rope does not reach; "end"
local function cut(fighter: Fighter, by: "player" | "blow" | "reach" | "end")
	local line = lines[fighter]
	if not line then
		return
	end
	lines[fighter] = nil
	local now = Workspace:GetServerTimeNow()
	readyAt[fighter] = now + (if by == "blow" then RULES.CutCooldown elseif line.paid then 0 else RULES.Cooldown)
	endedAt[fighter] = if by == "blow" or by == "reach" then nil else now
	MovementService.rope(fighter, false, by ~= "reach")
	tell(fighter, { k = "GrappleEnd", id = fighter.id, cut = if by == "blow" then true else nil }, by ~= "player")
	if by == "blow" then
		GrappleService.Cut:Fire(fighter)
	end
end

-- May this fighter throw the hook at all?
local function able(fighter: Fighter, now: number): boolean
	return CombatService.isEnabled()
		and fighter.alive
		and fighter.state ~= "Stunned"
		and not lines[fighter]
		and now + EARLY >= (readyAt[fighter] or 0)
end

-- at: where on the part, in the part's own space. False if there can be no such rope right now.
function GrappleService.throw(fighter: Types.Fighter, part: BasePart, at: Vector3): boolean
	local now = Workspace:GetServerTimeNow()
	if not able(fighter, now) or not solid(part) or not Rope.touches(part.Size, at, ON_PART) then
		return false
	end
	local fighters = Workspace:FindFirstChild("Fighters")
	if fighters and part:IsDescendantOf(fighters) then
		return false
	end
	local length = (part.CFrame * at - fighter.root.Position).Magnitude
	if not (length <= RULES.Range + REACH) then -- this way round, a position that is not a number is refused too
		return false
	end
	lines[fighter] = {
		part = part,
		at = at,
		length = math.max(length, RULES.SwingLength),
		ends = now + RULES.MaxTime + LATE,
		victim = nil,
		paid = false,
	}
	MovementService.rope(fighter, true)
	tell(fighter, { k = "Grapple", id = fighter.id, part = part, at = at, t0 = now }, false)
	return true
end

-- What the hook does to this fighter right now
local function meet(fighter: Fighter, victim: Fighter, now: number): Types.HookResult
	if now < victim.protectedUntil or now < victim.invulnerableUntil then
		return "Miss"
	elseif victim.state == "Blocking" and CombatRules.covers(victim.yaw, fighter.root.Position - victim.root.Position) then
		return "Blocked"
	elseif victim.state == "Stunned" or lines[victim] or HitboxService.airborne(victim.root.Position) then
		return "Pull"
	end
	return "Fly"
end

-- Throws somebody through the air so that they are at `target` after this many seconds
local function pull(fighter: Fighter, victim: Fighter, target: Vector3, seconds: number, stun: number)
	DamageService.apply(victim, {
		from = fighter,
		amount = 0,
		cause = "Health",
		weapon = fighter.weapon,
		knockback = CombatRules.pull(victim.root.Position, target, seconds, Workspace.Gravity),
		hitstun = stun,
		point = victim.root.Position,
		exact = true,
	})
end

-- In front of `target`, on the side the victim comes from
local function short(victim: Fighter, target: Vector3): Vector3
	local way = victim.root.Position - target
	local flat = Vector3.new(way.X, 0, way.Z)
	return target + (if flat.Magnitude > RULES.PullShort then flat.Unit * RULES.PullShort else flat)
end

local function showLine(fighter: Fighter, victim: Fighter, now: number, seconds: number?, everybody: boolean)
	tell(fighter, { k = "Grapple", id = fighter.id, part = victim.root, at = Vector3.zero, t0 = now, seconds = seconds }, everybody)
end

-- Throws the hook at another fighter. "Refused" costs nothing, everything else is an ordinary use of it.
function GrappleService.hook(fighter: Types.Fighter, victim: Types.Fighter): Types.HookResult
	local now = Workspace:GetServerTimeNow()
	if fighter == victim or not victim.alive or not able(fighter, now) then
		return "Refused"
	end
	local from, to = fighter.root.Position, victim.root.Position
	local distance = (to - from).Magnitude
	if not (distance <= RULES.FighterRange + REACH) or not HitboxService.reaches(from, to) then
		return "Refused"
	end
	if now < fighter.protectedUntil then
		FighterService.protect(fighter, 0) -- as with any attack
	end
	local how = meet(fighter, victim, now)
	if how == "Fly" then
		lines[fighter] = {
			part = victim.root,
			at = Vector3.zero,
			length = math.max(distance, RULES.SwingLength),
			ends = now + RULES.FighterTime + LATE,
			victim = victim,
			paid = false,
		}
		MovementService.rope(fighter, true)
		showLine(fighter, victim, now, nil, false)
	else
		readyAt[fighter] = now + RULES.Cooldown
		showLine(fighter, victim, now, SHOWN, false)
		if how == "Pull" then
			pull(fighter, victim, short(victim, from), CombatRules.pullTime(distance), RULES.PullStun)
		end
	end
	return how
end

-- For a blow that drags somebody in: they are to be near `target` when it lands. False if they got away.
function GrappleService.drag(fighter: Types.Fighter, victim: Types.Fighter, target: Vector3, seconds: number, stun: number): boolean
	local now = Workspace:GetServerTimeNow()
	local how = meet(fighter, victim, now)
	showLine(fighter, victim, now, seconds, true)
	if how == "Blocked" or how == "Miss" then
		Net.fireAll(
			"CombatFx",
			{ k = "Hooked", id = fighter.id, victim = victim.id, how = how, pos = victim.root.Position } :: Types.CombatFx
		)
		return false
	end
	pull(fighter, victim, short(victim, target), seconds, stun)
	return true
end

-- Seconds since the fighter was on a rope: 0 while on one, endless after a blow
function GrappleService.sinceRope(fighter: Types.Fighter): number
	if lines[fighter] then
		return 0
	end
	local ended = endedAt[fighter]
	return if ended then Workspace:GetServerTimeNow() - ended else math.huge
end

-- The hook is ready again, or will be the moment the rope in use comes off
local function giveBack(fighter: Fighter)
	if not fighter.alive then
		return
	end
	local line = lines[fighter]
	if line then
		line.paid = true
	else
		readyAt[fighter] = 0
	end
	if fighter.player then
		Net.fire(fighter.player, "CombatFx", { k = "GrappleReady", id = fighter.id, roped = line ~= nil } :: Types.CombatFx)
	end
end

function GrappleService.letGo(fighter: Types.Fighter)
	cut(fighter, "player")
end

-- Seconds until the hook can be thrown again; endless while a rope is out. For bots; players' devices count for themselves.
function GrappleService.readyIn(fighter: Types.Fighter): number
	return if lines[fighter] then math.huge else math.max(0, (readyAt[fighter] or 0) - Workspace:GetServerTimeNow())
end

function GrappleService.isRoped(fighter: Types.Fighter): boolean
	return lines[fighter] ~= nil
end

local function step()
	local now = Workspace:GetServerTimeNow()
	local on = CombatService.isEnabled()
	for fighter, line in lines do
		local distance = (line.part.CFrame * line.at - fighter.root.Position).Magnitude
		local victim = line.victim
		if victim then
			-- they may have been thrown out of reach: no fault of whoever is on the rope
			if not on or not fighter.alive or now >= line.ends or not victim.alive or not (distance <= line.length + STRETCH) then
				cut(fighter, "end")
			end
		elseif not (distance <= line.length + STRETCH) then
			cut(fighter, "reach")
		elseif not on or not fighter.alive or now >= line.ends or not solid(line.part) then
			cut(fighter, "end")
		end
	end
end

function GrappleService.init()
	FighterService.Removed:Connect(function(fighter: Fighter)
		cut(fighter, "end")
		readyAt[fighter], endedAt[fighter] = nil, nil
	end)
	DamageService.Stunned:Connect(function(fighter: Fighter)
		cut(fighter, "blow")
		endedAt[fighter] = nil -- the speed they fly on with is not their own any more
		-- whoever was flying to them has arrived with that blow, or would be drawn after them over the edge
		for other, line in lines do
			if line.victim == fighter then
				cut(other, "end")
			end
		end
	end)
	CombatService.FastHit:Connect(giveBack)
	DamageService.Eliminated:Connect(function(elimination: DamageService.Elimination)
		if elimination.killer then
			giveBack(elimination.killer)
		end
	end)
	Net.on("HookFighter", function(player: Player, id: number)
		local fighter, victim = FighterService.ofPlayer(player), FighterService.get(id)
		local how: Types.HookResult = if fighter
				and victim
				and not FighterService.friends(fighter, victim)
			then GrappleService.hook(fighter, victim)
			else "Refused"
		local fx: Types.CombatFx = {
			k = "Hooked",
			id = player.UserId,
			victim = id,
			how = how,
			pos = if victim then victim.root.Position else Vector3.zero,
		}
		if how == "Blocked" then
			Net.fireAll("CombatFx", fx)
		else
			Net.fire(player, "CombatFx", fx)
		end
	end)
	Net.on("Grapple", function(player: Player, part: BasePart, at: Vector3)
		local fighter = FighterService.ofPlayer(player)
		if not fighter or not GrappleService.throw(fighter, part, at) then
			if fighter then
				cut(fighter, "player") -- asked twice: neither side may be left with half a rope
			end
			Net.fire(player, "CombatFx", { k = "GrappleEnd", id = player.UserId, refused = true })
		end
	end)
	Net.on("LetGo", function(player: Player)
		local fighter = FighterService.ofPlayer(player)
		if fighter then
			cut(fighter, "player")
		end
	end)
end

function GrappleService.start()
	RunService.Heartbeat:Connect(step)
end

return GrappleService
