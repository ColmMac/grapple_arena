--!strict
--[[
	The only way health goes down. Keeps what belongs to being hit: guard and parry, stun, armour, who hit whom for credit.
	Damage and launch are worked out apart from each other. All arithmetic is in Util/CombatRules and Util/Credit.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CombatRules = require(ReplicatedStorage.Shared.Util.CombatRules)
local Credit = require(ReplicatedStorage.Shared.Util.Credit)
local FighterService = require(script.Parent.FighterService)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local KnockbackService = require(script.Parent.KnockbackService)
local Net = require(ReplicatedStorage.Shared.Net)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)

type Fighter = Types.Fighter

export type Hit = {
	from: Types.Fighter?, -- nil for the arena
	amount: number,
	cause: Types.EliminationCause,
	attack: Types.AttackKind?,
	weapon: Types.WeaponId?,
	knockback: Vector3?, -- launch velocity before scaling
	hitstun: number?,
	guardDamage: number?, -- nil: cannot be blocked
	point: Vector3?,
	seenAt: number?, -- server time of what the attacker saw; a dodge counts if it covered that moment
	speed: number?, -- how fast the attacker came in: a parry turns it against them
	rush: number?, -- 0 to 1: the bonus they got for it, already part of the numbers above; for the effects
	exact: boolean?, -- the launch is to lead to a certain place, so missing health does not make it stronger
	ring: boolean?, -- a shock ring: can be blocked but not parried, as there is no blade to knock aside
}
export type Outcome = { dealt: number, blocked: boolean, parried: boolean, eliminated: boolean }
-- What ScoreService needs. ringOut is true when the victim fell or left the bounds.
export type Elimination = {
	victim: Types.Fighter,
	killer: Types.Fighter?,
	assists: { Types.Fighter },
	cause: Types.EliminationCause,
	weapon: Types.WeaponId?,
	position: Vector3,
}

local GUARD, RUSH = GameConfig.Guard, GameConfig.Rush
local GUARD_TICK = 0.1
local PARRY_PUSH, PARRY_LIFT = 20, 8 -- a parried attacker is thrown back a step

-- What this service remembers about one life
type Status = {
	ledger: Credit.Ledger,
	sources: { [number]: Fighter }, -- everybody in the ledger, even if they have been eliminated since
	chain: CombatRules.Chain,
	guarding: boolean,
	pressedAt: number?, -- when block was last pressed
	parryUntil: number,
	usedAt: number, -- when the guard was last held or hit, for regeneration
	broken: boolean,
	armour: number,
}

local DamageService = {}
DamageService.Damaged = Signal.new() -- (victim, from: Fighter?, dealt: number, attack: AttackKind?)
DamageService.Eliminated = Signal.new() -- (Elimination)
DamageService.Stunned = Signal.new() -- (fighter, seconds): whatever they were doing is over

local statuses: { [Fighter]: Status } = {}
local SPARED_HEALTH = 20 -- what blows leave to somebody who cannot be eliminated
local knockbackScale = 1
local botDamage, botKnockback = 1, 1
local spared: Player? = nil
local rescue: ((Fighter) -> ())? = nil

local NOTHING: Outcome = table.freeze({ dealt = 0, blocked = false, parried = false, eliminated = false })

local function newStatus(): Status
	return {
		ledger = Credit.new(),
		sources = {},
		chain = CombatRules.newChain(),
		guarding = false,
		pressedAt = nil,
		parryUntil = -math.huge,
		usedAt = -math.huge,
		broken = false,
		armour = 0,
	}
end

-- Stuns and tells everybody who needs to know. Returns the seconds, 0 if it did not take.
local function stun(fighter: Fighter, status: Status, seconds: number, now: number, forced: boolean): number
	local time = CombatRules.stun(status.chain, seconds, now, forced)
	if time > 0 then
		status.guarding = false
		FighterService.setState(fighter, "Stunned")
		DamageService.Stunned:Fire(fighter, time)
	end
	return time
end

-- Ends a life. The first call wins, however many blows land in the same frame.
local function finish(victim: Fighter, cause: Types.EliminationCause, now: number)
	local status = statuses[victim]
	if not victim.alive or not status then
		return
	end
	local position = victim.root.Position
	FighterService.setState(victim, "Dead") -- also clears `alive`
	status.guarding = false
	victim.humanoid.Health = 0

	local verdict = Credit.resolve(status.ledger, now, cause)
	local killer = if verdict.killer then status.sources[verdict.killer] else nil
	local assists: { Fighter } = {}
	for _, id in verdict.assists do
		table.insert(assists, status.sources[id])
	end
	Net.fireAll(
		"CombatFx",
		{
			k = "Elim",
			victim = victim.id,
			killer = if killer then killer.id else nil,
			cause = cause,
			pos = position,
			effect = if killer then killer.model:GetAttribute("ElimEffect") :: string? else nil,
		} :: Types.CombatFx
	)
	DamageService.Eliminated:Fire({
		victim = victim,
		killer = killer,
		assists = assists,
		cause = cause,
		weapon = verdict.weapon,
		position = position,
	} :: Elimination)
end

local function parry(victim: Fighter, from: Fighter, point: Vector3, speed: number, now: number)
	victim.guard = math.min(GUARD.Max, victim.guard + GUARD.ParryGuardGain)
	FighterService.syncGuard(victim)
	Net.fireAll("CombatFx", { k = "Parry", by = victim.id, against = from.id, pos = point } :: Types.CombatFx)
	local attacker = statuses[from]
	if not from.alive or not attacker then
		return
	end
	local time = stun(from, attacker, GUARD.ParryStun, now, true)
	local back = CombatRules.launch(
		from.root.Position - victim.root.Position,
		Vector3.zero,
		PARRY_PUSH + speed * RUSH.ParriedPush,
		PARRY_LIFT + speed * RUSH.ParriedLift
	)
	KnockbackService.launch(from, back, time)
end

function DamageService.init()
	FighterService.Added:Connect(function(fighter: Fighter)
		statuses[fighter] = newStatus()
		-- the reset button, or falling out of the world: still one elimination, with credit for whoever caused it
		fighter.humanoid.Died:Connect(function()
			finish(fighter, "Health", workspace:GetServerTimeNow())
		end)
	end)
	FighterService.Removed:Connect(function(fighter: Fighter)
		statuses[fighter] = nil
	end)
end

function DamageService.start()
	local waited = 0
	RunService.Heartbeat:Connect(function(dt)
		waited += dt
		if waited < GUARD_TICK then
			return
		end
		local now = workspace:GetServerTimeNow()
		for _, fighter in FighterService.all() do
			local status = statuses[fighter]
			if not status then
				continue
			end
			if status.broken and now >= status.chain.ends then
				status.broken = false
				fighter.guard = math.max(fighter.guard, GUARD.BreakRestore)
			elseif status.guarding then
				status.usedAt = now
				fighter.guard = CombatRules.guardTick(fighter.guard, waited, true, 0)
				if fighter.guard <= 0 then
					-- held for too long: the arms come down, but nobody is stunned for it
					status.guarding = false
					if fighter.state == "Blocking" then
						FighterService.setState(fighter, "Idle")
					end
				end
			elseif not status.broken then
				fighter.guard = CombatRules.guardTick(fighter.guard, waited, false, now - status.usedAt)
			end
		end
		waited = 0
	end)
end

-- The only way health goes down. Handles protection, guard, parry, stun, knockback, credit and elimination.
function DamageService.apply(victim: Types.Fighter, hit: Hit): Outcome
	local status = statuses[victim]
	local from = hit.from
	if not victim.alive or not status or (from and FighterService.friends(from, victim)) then
		return NOTHING
	end
	local now = workspace:GetServerTimeNow()
	-- Somebody who dodged was gone before the attacker's screen showed it, so their dodge lasts longer for a slow connection.
	-- Otherwise a target could be cut at the place it has just left.
	local seen = hit.seenAt or now
	if now < victim.protectedUntil or seen < victim.invulnerableUntil then
		return NOTHING
	end

	local point = hit.point or victim.root.Position
	local blocked, broke = false, false
	if from and hit.guardDamage and status.guarding and CombatRules.covers(victim.yaw, from.root.Position - victim.root.Position) then
		if now <= status.parryUntil and not hit.ring then
			parry(victim, from, point, hit.speed or 0, now)
			return { dealt = 0, blocked = true, parried = true, eliminated = false }
		end
		blocked = true
		status.usedAt = now
		victim.guard, broke = CombatRules.guardHit(victim.guard, hit.guardDamage)
	end

	-- damage
	local tame = from ~= nil and from.player == nil
	local amount = CombatRules.damage(hit.amount, blocked) * (if tame then botDamage else 1)
	local humanoid = victim.humanoid
	local before = humanoid.Health
	local least = if spared and victim.player == spared then math.min(before, SPARED_HEALTH) else 0
	local health = math.max(least, before - amount)
	local dealt = before - health
	if health > 0 then
		humanoid.Health = health
	end
	local armour = if blocked then 0 else status.armour

	-- launch
	local velocity = hit.knockback or Vector3.zero
	if from and not hit.exact then
		velocity = CombatRules.scaled(velocity, CombatRules.missingHealth(health) * knockbackScale)
	end
	if tame then
		velocity *= botKnockback
	end
	if blocked then
		velocity *= GUARD.Knockback
	end
	velocity *= 1 - armour
	local speed = velocity.Magnitude

	if from then
		status.sources[from.id] = from
		Credit.record(status.ledger, from.id, now, amount, speed, hit.weapon)
	end

	-- stun
	local stunned = 0
	if health > 0 then
		if broke then
			status.broken = true
			stunned = stun(victim, status, GUARD.BreakStun, now, true)
		elseif not blocked then
			local flinch = CombatRules.armoured(hit.hitstun or 0, armour)
			if flinch > 0 then
				stunned = stun(victim, status, flinch, now, false)
			end
		end
	end
	if blocked then
		FighterService.syncGuard(victim)
	end

	-- somebody who shrugs a blow off keeps their feet; a blow that finishes them always throws the body
	if speed >= 8 and (armour <= 0 or stunned > 0 or health <= 0) then
		KnockbackService.launch(victim, velocity, stunned)
	end

	Net.fireAll(
		"CombatFx",
		{
			k = "Hit",
			from = if from then from.id else nil,
			to = victim.id,
			damage = dealt,
			pos = point,
			dir = if speed > 0 then velocity.Unit else Vector3.yAxis,
			attack = hit.attack,
			weapon = hit.weapon,
			blocked = blocked,
			stun = stunned,
			rush = hit.rush,
		} :: Types.CombatFx
	)
	if broke then
		Net.fireAll("CombatFx", { k = "GuardBreak", id = victim.id, pos = point } :: Types.CombatFx)
	end
	if dealt > 0 then
		DamageService.Damaged:Fire(victim, from, dealt, hit.attack)
	end
	if health <= 0 then
		finish(victim, hit.cause, now)
	end
	return { dealt = dealt, blocked = blocked, parried = false, eliminated = health <= 0 }
end

-- The only way health goes up during a life. Returns how much it was.
function DamageService.heal(fighter: Types.Fighter, amount: number): number
	local humanoid = fighter.humanoid
	if not fighter.alive or humanoid.Health <= 0 then
		return 0
	end
	local before = humanoid.Health
	humanoid.Health = math.min(before + math.max(amount, 0), humanoid.MaxHealth)
	return humanoid.Health - before
end

-- Straight to eliminated: ring-outs, leaving. Credit goes to whoever hit or launched the victim recently.
function DamageService.eliminate(victim: Types.Fighter, cause: Types.EliminationCause)
	if cause == "RingOut" and spared and victim.player == spared and rescue then
		rescue(victim)
		return
	end
	finish(victim, cause, workspace:GetServerTimeNow())
end

-- 1 is normal. Used by the Double Impact event.
function DamageService.setKnockbackScale(scale: number)
	knockbackScale = if scale == scale then math.clamp(scale, 0, 4) else 1
end

-- This player cannot be eliminated, nil: everybody can. Blows leave them some health; instead of a ring-out `save` is called.
-- Used by the tutorial.
function DamageService.spare(player: Player?, save: ((Types.Fighter) -> ())?)
	spared, rescue = player, save
end

-- How hard the blows of bots are; 1 is normal. Used by the tutorial.
function DamageService.setBotStrength(damage: number, knockback: number)
	botDamage, botKnockback = damage, knockback
end

-- Guard, stun and armour: for CombatService ----------------------------------------------------------
-- The block button went down. The parry window opens now, even if the arms only come up once a swing is over; every press
-- counts for the retry rule, so hammering the button never parries.
function DamageService.pressGuard(fighter: Types.Fighter)
	local status = statuses[fighter]
	if status then
		local now = workspace:GetServerTimeNow()
		status.parryUntil = CombatRules.parryUntil(now, status.pressedAt)
		status.pressedAt = now
	end
end

-- Returns false if there is not enough guard left
function DamageService.raiseGuard(fighter: Types.Fighter): boolean
	local status = statuses[fighter]
	if not status or not fighter.alive or status.broken or fighter.guard < CombatRules.MinRaise then
		return false
	end
	status.guarding = true
	return true
end

function DamageService.lowerGuard(fighter: Types.Fighter)
	local status = statuses[fighter]
	if status and status.guarding then
		status.guarding = false
		status.usedAt = workspace:GetServerTimeNow()
	end
end

-- Server time the current stun ends
function DamageService.stunnedUntil(fighter: Types.Fighter): number
	local status = statuses[fighter]
	return if status then status.chain.ends else -math.huge
end

-- 0 to 1: share of stun and launch that is ignored while this is set
function DamageService.setArmour(fighter: Types.Fighter, share: number)
	local status = statuses[fighter]
	if status then
		status.armour = math.clamp(share, 0, 1)
	end
end

return DamageService
