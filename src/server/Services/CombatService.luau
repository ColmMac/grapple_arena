--!strict
--[[
	Decides what every fighter is doing: winding up, cutting, recovering, blocking, stunned or dashing. Players' requests and bots
	go through the same four functions (attack, special, block, dash), and every one of them may be called at any time with
	anything: what is not possible right now is refused.

	What may interrupt what:
	  a dash cancels recovery, a raised guard and a heavy attack that is still being held, but never a wind-up or a cutting blade:
	    whoever swings has to stand behind it, and the opponent can rely on that
	  blocking cancels a held heavy attack; pressed during a swing it is remembered and the guard comes up afterwards
	  a stun cancels everything, unless armour shrugs it off
	  one attack asked for shortly before the last one ends is kept and starts the moment it does
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CombatRules = require(ReplicatedStorage.Shared.Util.CombatRules)
local DamageService = require(script.Parent.DamageService)
local FighterService = require(script.Parent.FighterService)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local HitboxService = require(script.Parent.HitboxService)
local KnockbackService = require(script.Parent.KnockbackService)
local MovementService = require(script.Parent.MovementService)
local Net = require(ReplicatedStorage.Shared.Net)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Swing = require(ReplicatedStorage.Shared.Util.Swing)
local Types = require(ReplicatedStorage.Shared.Types)
local WeaponConfig = require(ReplicatedStorage.Shared.WeaponConfig)

type Fighter = Types.Fighter

local FIGHTER, MOVEMENT = GameConfig.Fighter, GameConfig.Movement
local BUFFER = 0.2 -- seconds before the end of a recovery, dash or stun in which the next attack is kept
local SLACK = 0.1 -- a request may be this early for its cooldown: the network does not deliver evenly
local LUNGE_TIME = 0.14 -- bots: how long the step forward lasts
local GROUND_DEPTH = 7 -- a slam needs ground this close under it to send out a ring

-- An attack somebody asked for
type Request = {
	what: "Light" | "Charge" | "Heavy" | "Special",
	angle: number,
	yaw: number,
	pitch: number,
	credit: number,
	arrived: number,
}
-- An attack under way. Times are server times.
type Move = {
	kind: Types.AttackKind,
	def: Types.AttackDef,
	special: Types.SpecialDef?,
	blade: HitboxService.Blade,
	damageScale: number,
	run: Vector3, -- how the attacker was moving before the swing; the step forward that belongs to it earns no bonus
	activeAt: number,
	recoverAt: number,
	endsAt: number,
	lunged: boolean,
	struck: boolean, -- has this blow damaged the bridges yet?
	ringAt: number?, -- when the shock ring goes out; nil once it has
}
type Combatant = {
	fighter: Fighter,
	move: Move?,
	charging: { since: number, angle: number }?,
	waiting: Request?,
	dashWaiting: Vector3?, -- a dash that arrived a moment before it was possible
	combo: number,
	comboUntil: number,
	freeAt: number, -- the next attack cannot count as started before this
	specialAt: number, -- cooldowns
	dashAt: number,
	dashUntil: number,
	flashUntil: number, -- the first light attack before this gets FlashstepBonus
	holding: boolean, -- the block button is down
}
type Blow = { victim: Fighter, hit: DamageService.Hit }

local CombatService = {}
CombatService.Swung = Signal.new() -- (fighter, Types.AttackDef, activeAt): an attack has begun. Bots react to it.

local enabled = false
local combatants: { [Fighter]: Combatant } = {}
local arena: any -- ArenaService, fetched in init: it may need this module itself

-- used again every frame
local touches: { HitboxService.Touch } = {}
local blows: { Blow } = {}

local function finite(...: number): boolean
	for i = 1, select("#", ...) do
		local n = select(i, ...)
		if n ~= n or math.abs(n) > 100 then
			return false
		end
	end
	return true
end

-- To everybody but the fighter's own player, who has already seen it happen
local function tellOthers(fighter: Fighter, fx: Types.CombatFx)
	for _, player in Players:GetPlayers() do
		if player ~= fighter.player then
			Net.fire(player, "CombatFx", fx)
		end
	end
end

local function forward(yaw: number): Vector3
	return Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))
end

-- Seconds until this fighter can start something new. 0: now.
local function busyFor(c: Combatant, now: number): number
	local state = c.fighter.state
	if state == "Stunned" then
		return math.max(DamageService.stunnedUntil(c.fighter) - now, 0.001)
	elseif state == "Dashing" then
		return math.max(c.dashUntil - now, 0.001)
	elseif c.move then
		return math.max(c.move.endsAt - now, 0.001)
	elseif c.charging then
		return math.huge
	end
	return 0
end

-- byItself: the fighter did this to itself (a dash or a block), which its own player has already seen
local function dropEverything(c: Combatant, now: number, byItself: boolean?)
	local busy = c.move ~= nil or c.charging ~= nil
	c.move = nil
	c.charging = nil
	c.waiting = nil
	c.dashWaiting = nil
	c.combo = 0
	c.dashUntil = 0
	c.freeAt = now
	DamageService.setArmour(c.fighter, 0)
	if busy then
		local fx: Types.CombatFx = { k = "Cancel", id = c.fighter.id }
		if byItself then
			tellOthers(c.fighter, fx)
		else
			Net.fireAll("CombatFx", fx)
		end
	end
end

-- Starting attacks ----------------------------------------------------------------------------------
local function begin(c: Combatant, kind: Types.AttackKind, request: Request, charge: number, damageScale: number)
	local fighter, weapon = c.fighter, c.fighter.weapon
	local special: Types.SpecialDef? = if kind == "Special" then WeaponConfig.Weapons[weapon].special else nil
	local def: Types.AttackDef = special or WeaponConfig.attack(weapon, kind, charge)
	local angle = if special then CombatRules.specialAngle(special, request.angle) else request.angle

	-- Wind-up that was already played on the attacker's screen counts, but never reaches into the attack before
	local now = workspace:GetServerTimeNow()
	local started = math.max(request.arrived - CombatRules.credit(request.credit, def.windup), c.freeAt)
	local activeAt = started + def.windup
	local recoverAt = activeAt + def.active
	local player = fighter.player
	c.move = {
		kind = kind,
		def = def,
		special = special,
		blade = {
			def = def,
			angle = angle,
			yaw = request.yaw,
			pitch = request.pitch,
			activeAt = activeAt,
			progress = 0,
			place = nil,
			placedAt = 0,
			rewind = HitboxService.rewind(fighter, request.arrived - started),
			lead = if player then math.min(player:GetNetworkPing() / 2, GameConfig.Net.MaxWindupCredit) else 0,
			fastest = math.max(MOVEMENT.Sprint + def.lunge, MovementService.flying(fighter)),
			path = nil,
			log = {},
		},
		damageScale = damageScale,
		run = fighter.root.AssemblyLinearVelocity,
		activeAt = activeAt,
		recoverAt = recoverAt,
		endsAt = recoverAt + def.recovery,
		lunged = false,
		struck = false,
		ringAt = if special and special.shock then recoverAt + special.shock.delay else nil,
	}
	c.charging = nil
	fighter.yaw, fighter.pitch = request.yaw, request.pitch
	if fighter.protectedUntil > 0 then
		FighterService.protect(fighter, 0)
	end
	DamageService.lowerGuard(fighter)
	DamageService.setArmour(fighter, if special then special.armour or 0 else 0)
	FighterService.setState(fighter, "Windup")

	local dash = if special then special.dash else nil
	if special and special.invulnerable then
		fighter.invulnerableUntil = math.max(fighter.invulnerableUntil, now + special.invulnerable)
	end
	if dash then
		MovementService.allow(fighter, dash.speed, dash.duration + 0.1, def.windup)
	elseif def.lunge > 0 then
		MovementService.allow(fighter, MOVEMENT.Sprint + def.lunge, LUNGE_TIME, def.windup)
	end

	Net.fireAll(
		"CombatFx",
		{
			k = "Swing",
			id = fighter.id,
			weapon = weapon,
			attack = kind,
			angle = angle,
			yaw = request.yaw,
			pitch = request.pitch,
			t0 = started,
			charge = charge,
			combo = c.combo,
		} :: Types.CombatFx
	)
	CombatService.Swung:Fire(fighter, def, activeAt)
end

local function release(c: Combatant, request: Request)
	local charging = c.charging
	if not charging then
		return
	end
	local charge = CombatRules.charge(request.arrived - charging.since)
	c.combo = 0
	begin(c, if charge then "Charged" else "Heavy", request, charge or 0, 1)
end

-- The fighter is free: do what was asked
local function perform(c: Combatant, request: Request, now: number): boolean
	local fighter = c.fighter
	if request.what == "Light" then
		c.combo = CombatRules.nextCombo(c.combo, c.comboUntil, now)
		local scale = CombatRules.comboDamage(c.combo)
		if now <= c.flashUntil then
			c.flashUntil = 0
			scale *= FIGHTER.FlashstepBonus
		end
		begin(c, "Light", request, 0, scale)
	elseif request.what == "Heavy" then -- pressed and let go again while the last attack was still going
		c.combo = 0
		begin(c, "Heavy", request, 0, 1)
	elseif request.what == "Charge" then
		c.charging = { since = now, angle = request.angle }
		c.combo = 0
		fighter.yaw, fighter.pitch = request.yaw, request.pitch
		if fighter.protectedUntil > 0 then
			FighterService.protect(fighter, 0)
		end
		DamageService.lowerGuard(fighter)
		FighterService.setState(fighter, "Windup")
		tellOthers(fighter, { k = "Charge", id = fighter.id, t0 = now })
	else
		local special = WeaponConfig.Weapons[fighter.weapon].special
		if now + SLACK < c.specialAt then
			return false
		end
		c.specialAt = math.max(now, c.specialAt) + special.cooldown
		c.combo = 0
		begin(c, "Special", request, 0, 1)
		if special.dash then
			c.flashUntil = now + special.windup + special.active + special.recovery + FIGHTER.FlashstepWindow
		end
	end
	return true
end

local function ask(fighter: Fighter, request: Request): boolean
	local c = combatants[fighter]
	if not enabled or not c or not fighter.alive or not finite(request.angle, request.yaw, request.pitch) then
		return false
	end
	local wait = busyFor(c, request.arrived)
	if wait <= 0 then
		return perform(c, request, request.arrived)
	elseif wait <= BUFFER then
		c.waiting = request
		return true
	end
	return false
end

-- Hits ----------------------------------------------------------------------------------------------
local function cut(c: Combatant, move: Move, touch: HitboxService.Touch, now: number): Blow
	local def, victim = move.def, touch.victim
	local stood = move.blade.place or c.fighter.root.Position
	local outward = touch.body - stood
	local velocity = CombatRules.launch(outward, touch.direction, def.knockback, def.lift)
	velocity = CombatRules.scaled(velocity, CombatRules.momentum(move.run, outward))
	if not touch.last then
		velocity *= CombatRules.SpinHold
	end
	return {
		victim = victim,
		hit = {
			from = c.fighter,
			amount = def.damage * move.damageScale,
			cause = "Health",
			attack = move.kind,
			weapon = c.fighter.weapon,
			knockback = velocity,
			hitstun = def.hitstun,
			guardDamage = def.guardDamage,
			point = touch.point,
			seenAt = now - move.blade.rewind,
		},
	}
end

-- The ring round a slam. Whoever was hit by the blade itself is spared, jumping over it works, and without ground there is none.
local function ring(c: Combatant, move: Move, now: number)
	local fighter, special = c.fighter, move.special
	local shock = if special then special.shock else nil
	local position = fighter.root.Position
	if not special or not shock or position ~= position then
		return
	end
	local ground = HitboxService.ground(position + forward(move.blade.yaw) * special.range * 0.5, GROUND_DEPTH)
		or HitboxService.ground(position, GROUND_DEPTH)
	if not ground then
		return
	end
	local centre = ground.Position
	Net.fireAll(
		"CombatFx",
		{ k = "Shock", id = fighter.id, weapon = fighter.weapon, pos = centre, radius = shock.radius } :: Types.CombatFx
	)
	arena.strike(centre, shock.radius, shock.damage)
	for _, other in FighterService.all() do
		if other ~= fighter and not move.blade.log[other.id] then
			local body = HitboxService.positionAt(other, now - move.blade.rewind)
			local strength = CombatRules.shock(shock.radius, body - centre, body.Y - CombatRules.Feet - centre.Y, Swing.BODY_RADIUS)
			if strength and HitboxService.reaches(centre + Vector3.new(0, 2, 0), body) then
				table.insert(blows, {
					victim = other,
					hit = {
						from = fighter,
						amount = shock.damage * strength,
						cause = "Health" :: Types.EliminationCause,
						attack = "Special" :: Types.AttackKind,
						weapon = fighter.weapon,
						knockback = CombatRules.launch(body - centre, Vector3.zero, shock.knockback * strength, shock.lift * strength),
						hitstun = special.hitstun * strength,
						guardDamage = special.guardDamage * 0.5,
						point = body,
						seenAt = now - move.blade.rewind,
						ring = true,
					},
				})
			end
		end
	end
end

-- One frame of an attack. Hits go to `blows` and are dealt out later.
local function advance(c: Combatant, move: Move, now: number)
	local fighter, def, blade = c.fighter, move.def, move.blade
	local special = move.special
	if not move.lunged and now >= move.activeAt - CombatRules.LungeLead then
		move.lunged = true
		-- players do this on their own device
		if not fighter.player and def.lunge > 0 then
			KnockbackService.drive(fighter, forward(blade.yaw) * (def.lunge + MOVEMENT.Walk * def.moveScale), LUNGE_TIME)
		end
	end
	if now < move.activeAt then
		HitboxService.track(fighter, blade, now)
		return
	end
	if blade.progress < 1 then
		if fighter.state == "Windup" then
			FighterService.setState(fighter, "Active")
			DamageService.setArmour(fighter, 0)
			local dash = if special then special.dash else nil
			if dash then
				local way = forward(blade.yaw)
				if fighter.player then
					blade.path = HitboxService.path(fighter.root.Position, way, dash.speed, dash.duration)
				else
					KnockbackService.drive(fighter, way * dash.speed, dash.duration)
				end
			end
		end
		table.clear(touches)
		HitboxService.sweep(fighter, blade, now, touches)
		for _, touch in touches do
			table.insert(blows, cut(c, move, touch, now))
		end
		if not move.struck and blade.progress >= 0.5 and move.kind ~= "Light" then
			move.struck = true
			local middle = Swing.frame(fighter.root.Position, blade.yaw, blade.pitch) * Vector3.new(0, 0, -def.range * 0.6)
			arena.strike(middle, def.range * 0.5, def.damage * Swing.maxHits(def))
		end
		if blade.progress >= 1 then
			FighterService.setState(fighter, "Recovery")
		end
	end
	if move.ringAt and now >= move.ringAt then
		move.ringAt = nil
		ring(c, move, now)
	end
	if now >= move.endsAt then
		c.move = nil
		c.freeAt = move.endsAt
		c.comboUntil = move.endsAt + WeaponConfig.Weapons[fighter.weapon].comboWindow
		FighterService.setState(fighter, "Idle")
	end
end

-- Dashing -------------------------------------------------------------------------------------------
-- Seconds until a dash may start, leaving its cooldown aside
local function dashWait(c: Combatant, now: number): number
	local move = c.move
	if c.fighter.state == "Stunned" then
		return math.max(DamageService.stunnedUntil(c.fighter) - now, 0.001)
	elseif c.fighter.state == "Dashing" then
		return math.max(c.dashUntil - now, 0.001)
	elseif move and (move.blade.progress < 1 or move.ringAt) then
		return math.max((move.ringAt or move.recoverAt) - now, 0.001)
	end
	return 0
end

local function startDash(c: Combatant, way: Vector3, now: number)
	local fighter = c.fighter
	local weapon = WeaponConfig.Weapons[fighter.weapon]
	if c.move then
		-- cancels the recovery; the combo stays alive so that it can be carried on after closing in
		c.move = nil
		c.comboUntil = now + MOVEMENT.DashTime + weapon.comboWindow
	elseif c.charging then
		dropEverything(c, now, true)
	end
	DamageService.lowerGuard(fighter)
	c.waiting = nil
	c.dashWaiting = nil
	c.dashAt = math.max(now, c.dashAt) + weapon.dashCooldown
	c.dashUntil = now + MOVEMENT.DashTime
	c.freeAt = now
	fighter.invulnerableUntil = math.max(fighter.invulnerableUntil, now + MOVEMENT.DashInvulnerable)
	FighterService.setState(fighter, "Dashing")
	MovementService.allow(fighter, MOVEMENT.DashSpeed, MOVEMENT.DashTime + 0.35)
	if not fighter.player then
		KnockbackService.drive(fighter, way * MOVEMENT.DashSpeed, MOVEMENT.DashTime)
	end
	tellOthers(fighter, { k = "Dash", id = fighter.id, dir = way, t0 = now })
end

local function step()
	local now = workspace:GetServerTimeNow()
	for fighter, c in combatants do
		if not fighter.alive then
			c.move, c.charging, c.waiting, c.dashWaiting = nil, nil, nil, nil
			continue
		end
		if c.move then
			advance(c, c.move, now)
		elseif c.charging and now - c.charging.since >= FIGHTER.ChargeMax then
			release(c, {
				what = "Heavy",
				angle = c.charging.angle,
				yaw = fighter.yaw,
				pitch = fighter.pitch,
				credit = 0,
				arrived = now,
			})
		elseif
			(fighter.state == "Stunned" and now >= DamageService.stunnedUntil(fighter))
			or (fighter.state == "Dashing" and now >= c.dashUntil)
		then
			FighterService.setState(fighter, "Idle")
		end
		if c.dashWaiting and dashWait(c, now) <= 0 then
			startDash(c, c.dashWaiting, now)
		end
		if fighter.state == "Idle" then
			local waiting = c.waiting
			if waiting then
				c.waiting = nil
				perform(c, waiting, now)
			elseif c.holding then
				if DamageService.raiseGuard(fighter) then
					FighterService.setState(fighter, "Blocking")
				else
					c.holding = false -- spent: the button has to be pressed again
				end
			end
		end
	end
	-- Dealt out only now that every blade has moved. If two fighters finish each other in one frame, both go.
	if blows[1] then
		local dealt = blows
		blows = {}
		for _, blow in dealt do
			DamageService.apply(blow.victim, blow.hit)
		end
	end
end

-- Interface -----------------------------------------------------------------------------------------
function CombatService.init()
	arena = require(script.Parent.ArenaService) :: any
	FighterService.Added:Connect(function(fighter: Fighter)
		combatants[fighter] = {
			fighter = fighter,
			move = nil,
			charging = nil,
			waiting = nil,
			dashWaiting = nil,
			combo = 0,
			comboUntil = 0,
			freeAt = 0,
			specialAt = workspace:GetServerTimeNow() + WeaponConfig.Weapons[fighter.weapon].special.cooldown * CombatRules.SpecialAtSpawn,
			dashAt = 0,
			dashUntil = 0,
			flashUntil = 0,
			holding = false,
		}
	end)
	FighterService.Removed:Connect(function(fighter: Fighter)
		combatants[fighter] = nil
	end)
	DamageService.Stunned:Connect(function(fighter: Fighter)
		local c = combatants[fighter]
		if c then
			dropEverything(c, workspace:GetServerTimeNow())
		end
	end)

	Net.on("Attack", function(player: Player, kind: any, angle: number, yaw: number, pitch: number, seq: number)
		local fighter = FighterService.ofPlayer(player)
		local ok = fighter ~= nil and CombatService.attack(fighter, kind, angle, yaw, pitch, player:GetNetworkPing() / 2)
		Net.fire(player, "AttackResult", seq, ok)
	end)
	Net.on("Special", function(player: Player, angle: number, yaw: number, pitch: number, seq: number)
		local fighter = FighterService.ofPlayer(player)
		local ok = fighter ~= nil and CombatService.special(fighter, angle, yaw, pitch, player:GetNetworkPing() / 2)
		Net.fire(player, "AttackResult", seq, ok)
	end)
	Net.on("Dash", function(player: Player, direction: Vector3, seq: number)
		local fighter = FighterService.ofPlayer(player)
		local ok = fighter ~= nil and CombatService.dash(fighter, direction)
		Net.fire(player, "AttackResult", seq, ok)
	end)
	Net.on("Block", function(player: Player, down: boolean, yaw: number)
		local fighter = FighterService.ofPlayer(player)
		if fighter then
			fighter.yaw = yaw
			CombatService.block(fighter, down)
		end
	end)
	Net.on("Aim", function(player: Player, yaw: number, pitch: number)
		local fighter = FighterService.ofPlayer(player)
		if fighter then
			fighter.yaw, fighter.pitch = yaw, pitch
		end
	end)
end

function CombatService.start()
	RunService.Heartbeat:Connect(step)
end

function CombatService.isEnabled(): boolean
	return enabled
end

-- Off outside the Active phase: every request is refused and running attacks stop
function CombatService.setEnabled(on: boolean)
	enabled = on
	if on then
		return
	end
	local now = workspace:GetServerTimeNow()
	table.clear(blows)
	for fighter, c in combatants do
		dropEverything(c, now)
		c.holding = false
		DamageService.lowerGuard(fighter)
		if fighter.state ~= "Stunned" then
			FighterService.setState(fighter, "Idle")
		end
	end
end

-- credit: wind-up already played on the attacker's screen, in seconds
function CombatService.attack(
	fighter: Types.Fighter,
	kind: "Light" | "ChargeStart" | "ChargeRelease",
	angle: number,
	yaw: number,
	pitch: number,
	credit: number?
): boolean
	local request: Request = {
		what = if kind == "Light" then "Light" elseif kind == "ChargeStart" then "Charge" else "Heavy",
		angle = angle,
		yaw = yaw,
		pitch = pitch,
		credit = credit or 0,
		arrived = workspace:GetServerTimeNow(),
	}
	if kind ~= "ChargeRelease" then
		return ask(fighter, request)
	end
	local c = combatants[fighter]
	if not enabled or not c or not fighter.alive or not finite(angle, yaw, pitch) then
		return false
	end
	if c.charging then
		release(c, request)
		return true
	elseif c.waiting and c.waiting.what == "Charge" then
		c.waiting = request -- a tap whose start is still waiting for the last attack to end
		return true
	end
	return false
end

function CombatService.special(fighter: Types.Fighter, angle: number, yaw: number, pitch: number, credit: number?): boolean
	local now = workspace:GetServerTimeNow()
	local c = combatants[fighter]
	if not c or now + SLACK < c.specialAt then
		return false
	end
	return ask(fighter, { what = "Special", angle = angle, yaw = yaw, pitch = pitch, credit = credit or 0, arrived = now })
end

function CombatService.block(fighter: Types.Fighter, down: boolean)
	local c = combatants[fighter]
	if not c or not fighter.alive then
		return
	end
	if not down then
		c.holding = false
		DamageService.lowerGuard(fighter)
		if fighter.state == "Blocking" then
			FighterService.setState(fighter, "Idle")
		end
		return
	end
	if not enabled or c.holding then
		return
	end
	c.holding = true
	DamageService.pressGuard(fighter)
	if c.charging then
		dropEverything(c, workspace:GetServerTimeNow(), true)
		FighterService.setState(fighter, "Idle")
	end
	if fighter.state == "Idle" then
		if DamageService.raiseGuard(fighter) then
			c.waiting = nil
			FighterService.setState(fighter, "Blocking")
		else
			c.holding = false
		end
	end
end

function CombatService.dash(fighter: Types.Fighter, direction: Vector3): boolean
	local c = combatants[fighter]
	local now = workspace:GetServerTimeNow()
	if not enabled or not c or not fighter.alive or direction ~= direction or now + SLACK < c.dashAt then
		return false
	end
	local way = Vector3.new(direction.X, 0, direction.Z)
	way = if way.Magnitude > 0.1 then way.Unit else forward(fighter.yaw)
	local wait = dashWait(c, now)
	if wait > SLACK then
		return false
	elseif wait > 0 then
		c.dashWaiting = way
	else
		startDash(c, way, now)
	end
	return true
end

-- Seconds until the special can be used again. For bots; players' devices count for themselves.
function CombatService.specialIn(fighter: Types.Fighter): number
	local c = combatants[fighter]
	return if c then math.max(0, c.specialAt - workspace:GetServerTimeNow()) else math.huge
end

function CombatService.dashIn(fighter: Types.Fighter): number
	local c = combatants[fighter]
	return if c then math.max(0, c.dashAt - workspace:GetServerTimeNow()) else math.huge
end

return CombatService
