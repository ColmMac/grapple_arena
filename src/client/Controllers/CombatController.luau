--!strict
--[[
	The player's own fighting, as it feels on their screen. Every request is played at once and sent at the same moment; the server
	runs the same rules a little later and its answer only matters when it says no. Nothing decided here counts: hits, damage and
	cooldowns are the server's.

	Two things make the prediction hold: both sides read WeaponConfig and CombatRules, and a button pressed a little too early
	waits here until it is allowed instead of being sent and refused.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AnimationController = require(script.Parent.AnimationController)
local AudioController = require(script.Parent.AudioController)
local CameraController = require(script.Parent.CameraController)
local EffectsController = require(script.Parent.EffectsController)
local MovementController = require(script.Parent.MovementController)
local TargetAssist = require(script.Parent.TargetAssist)
local Intents = require(script.Parent.Parent.Intents)
local State = require(script.Parent.Parent.State)

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Assist = require(Shared.Util.Assist)
local CombatRules = require(Shared.Util.CombatRules)
local GameConfig = require(Shared.GameConfig)
local Maid = require(Shared.Util.Maid)
local Net = require(Shared.Net)
local Types = require(Shared.Types)
local WeaponConfig = require(Shared.WeaponConfig)

local FIGHTER, GUARD, MOVEMENT, RUSH = GameConfig.Fighter, GameConfig.Guard, GameConfig.Movement, GameConfig.Rush
local BUFFER = 0.25 -- seconds a button may be pressed too early
local AUTO_RELEASE = FIGHTER.ChargeMax - 0.12 -- let go just before the server would, so that both do the same
local FACE_AFTER = 0.35 -- keep looking along the aim for a moment after a swing, so that a combo does not turn the body back and forth

local player = Players.LocalPlayer

-- Times are os.clock
type Move = {
	seq: number,
	kind: Types.AttackKind,
	info: any, -- the CombatFx "Swing" record
	def: Types.AttackDef,
	dash: { speed: number, duration: number }?,
	stepAt: number, -- when the lunge or the Flashstep begins
	stepped: boolean,
	recoverAt: number,
	endsAt: number,
}
type Waiting = { what: "Light" | "Charge" | "Heavy" | "Special" | "Dash", angle: number, direction: Vector3? }
-- What to put back if the server refuses
type Sent = { what: "Swing" | "Charge" | "Dash", readyAt: number? }

local CombatController = {}

local character: Model?
local characterMaid = Maid.new()
local weapon: Types.WeaponId = "Greatsword"
local seq = 0
local sent: { [number]: Sent } = {}

local move: Move?
local charging: { seq: number, since: number, full: boolean }?
local waiting: Waiting?
local heavyHeld: number? -- the angle, while the heavy button is down
local combo, comboUntil = 0, 0
local specialAt, dashAt = 0, 0 -- when they are ready again
local specialLength = 0 -- of the cooldown that runs: the rope move has its own
local dashUntil, airDashes = 0, 0
local stunnedUntil = 0
local holding, guarding, guardSeen = false, false, false -- block button; arms are up; the server agreed
local faceUntil, stopUntil = 0, 0
local lastAim, aimYaw, aimPitch = 0, 0, 0
local scaleSet, faceSet = 1, false

-- Small helpers -------------------------------------------------------------------------------------
local function wrap(angle: number): number
	if angle ~= angle or math.abs(angle) > 1e4 then
		return 0
	end
	return (angle + math.pi) % (2 * math.pi) - math.pi
end

local function aim(): (number, number)
	local yaw, pitch = CameraController.aim()
	return wrap(yaw), math.clamp(wrap(pitch), -1.5, 1.5)
end

local function forward(yaw: number): Vector3
	return Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))
end

-- During the countdown and after the end the server refuses everything, so nothing is shown either. "Waiting" is let through:
-- there the server decides, which is what testing alone in Studio needs.
local function fightIsOn(): boolean
	local match = State.get("Match")
	return match == nil or match.phase == "Active" or match.phase == "Waiting"
end

local function mayAct(): boolean
	return State.get("Fighting") == true and not State.get("MenuOpen") and fightIsOn()
end

-- On the rope or just off it: a held blow becomes a swing strike and the special the rope move
local function onRope(): boolean
	return MovementController.sinceRope() <= RUSH.StrikeAfter
end

local function nextSeq(what: "Swing" | "Charge" | "Dash", readyAt: number?): number
	seq = (seq + 1) % 2 ^ 30
	sent[seq] = { what = what, readyAt = readyAt }
	return seq
end

local function showCooldowns()
	local def = WeaponConfig.Weapons[weapon]
	local special, dash = if specialLength > 0 then specialLength else def.special.cooldown, def.dashCooldown
	-- by position and by name, whichever the reader prefers
	State.set("Cooldowns", {
		Special = { specialAt - special, special, start = specialAt - special, length = special },
		Dash = { dashAt - dash, dash, start = dashAt - dash, length = dash },
		Grapple = (State.get("Cooldowns") or {}).Grapple, -- kept by GrappleController
	})
end

-- Seconds until something new can start. The same question CombatService asks.
local function busyFor(now: number): number
	if now < stunnedUntil then
		return stunnedUntil - now
	elseif now < dashUntil then
		return dashUntil - now
	elseif move then
		return math.max(move.endsAt - now, 0)
	elseif charging then
		return math.huge
	end
	return 0
end

-- Speed and facing follow from what is going on; told to MovementController only when they change
local function stance(now: number)
	local scale, facing = 1, now < faceUntil
	if now >= stunnedUntil then
		if move then
			scale = move.def.moveScale
			if now > move.recoverAt then -- the feet come back before the arms do
				local k = math.clamp((now - move.recoverAt) / math.max(move.endsAt - move.recoverAt, 0.01), 0, 1)
				scale += (1 - scale) * k * 0.7
			end
			facing = true
		elseif charging then
			scale, facing = WeaponConfig.Weapons[weapon].heavy.moveScale, true
		elseif guarding then
			scale, facing = GUARD.MoveScale, true
		end
	end
	if now < stopUntil then
		scale *= 0.15
	end
	if math.abs(scale - scaleSet) > 0.04 or (scale == 1 and scaleSet ~= 1) then
		scaleSet = scale
		MovementController.setAttackScale(scale)
	end
	if facing ~= faceSet then
		faceSet = facing
		MovementController.faceAim(facing)
	end
end

-- Everything under way ends here: a stun, a refusal, the end of a life
local function drop()
	if move or charging then
		AnimationController.cancel(player.UserId)
	end
	move, charging, waiting = nil, nil, nil
	combo = 0
	faceUntil = 0
end

local function reset()
	drop()
	table.clear(sent)
	heavyHeld = nil
	comboUntil, specialAt, dashAt, dashUntil, airDashes, stunnedUntil = 0, 0, 0, 0, 0, 0
	specialLength = 0
	holding, guarding, guardSeen = false, false, false
	stopUntil = 0
	showCooldowns()
	stance(os.clock())
end

-- Attacks -------------------------------------------------------------------------------------------
-- The aim of a blow from the rope: at somebody in reach, or where the camera looks if there is nobody. Third: the way to them.
local function ropeAim(def: Types.AttackDef): (number, number, Vector3?)
	local yaw, pitch = aim()
	local _, way = TargetAssist.find(def, yaw, pitch)
	if way then
		yaw, pitch = Assist.aim(def, way, yaw, pitch)
	end
	return yaw, pitch, way
end

-- at: an aim other than the camera's
local function swing(
	kind: Types.AttackKind,
	wanted: number,
	charge: number,
	id: number,
	now: number,
	at: { yaw: number, pitch: number }?
): (number, number, number)
	local yaw, pitch = aim()
	if at then
		yaw, pitch = at.yaw, at.pitch
	end
	local def: Types.AttackDef = if kind == "Special"
		then WeaponConfig.Weapons[weapon].special
		else WeaponConfig.attack(weapon, kind, charge)
	local special = if kind == "Special" or kind == "RopeMove" then def :: Types.SpecialDef else nil
	local asked = wrap(wanted)
	local angle = if special then CombatRules.specialAngle(special, asked) else asked
	local info = {
		k = "Swing",
		id = player.UserId,
		weapon = weapon,
		attack = kind,
		angle = angle,
		yaw = yaw,
		pitch = pitch,
		assisted = at ~= nil,
		t0 = workspace:GetServerTimeNow(),
		charge = charge,
		combo = combo,
	}
	local dash = if special then special.dash else nil
	local activeAt = now + def.windup
	move = {
		seq = id,
		kind = kind,
		info = info,
		def = def,
		dash = dash,
		stepAt = if dash then activeAt else activeAt - CombatRules.LungeLead,
		stepped = false,
		recoverAt = activeAt + def.active,
		endsAt = activeAt + def.active + def.recovery,
	}
	charging = nil
	guarding, guardSeen = false, false
	AnimationController.swing(player.UserId, info)
	EffectsController.swing(player.UserId, info)
	return asked, yaw, pitch
end

local function startCharge(angle: number, now: number)
	local yaw, pitch = aim()
	local id = nextSeq("Charge")
	charging = { seq = id, since = now, full = false }
	combo = 0
	guarding = false
	-- the server tells everybody else; here it shows without waiting for the way there and back
	State.CombatFx:Fire({ k = "Charge", id = player.UserId, t0 = workspace:GetServerTimeNow() })
	Net.send("Attack", "ChargeStart", wrap(angle), yaw, pitch, id)
end

local function release(angle: number, now: number)
	local held = if charging then now - charging.since else 0
	local charge = CombatRules.charge(held)
	combo = 0
	local id = nextSeq("Swing")
	local strike = charge ~= nil and onRope()
	local at = nil
	if strike then
		local yaw, pitch, way = ropeAim(WeaponConfig.Weapons[weapon].strike)
		at = if way then { yaw = yaw, pitch = pitch } else nil
	end
	local kind: Types.AttackKind = if strike then "Strike" elseif charge then "Charged" else "Heavy"
	local asked, yaw, pitch = swing(kind, angle, charge or 0, id, now, at)
	Net.send("Attack", if strike then "StrikeRelease" else "ChargeRelease", asked, yaw, pitch, id)
end

-- The special on a rope. False if this is no place for it and the ordinary one should be used.
local function ropeMove(angle: number, now: number): boolean
	local rope = WeaponConfig.Weapons[weapon].rope
	local share, velocity = 1, Vector3.zero
	local goYaw, goPitch, toward = ropeAim(rope)
	if rope.fall then
		local height, way = MovementController.dive(rope.fall, goYaw)
		if not height then
			if way then
				return false -- so low that the ordinary slam reaches the ground
			end
			AudioController.play("UIError") -- nothing below to land on
			return true
		end
		share, velocity = height, way :: Vector3
	end
	combo = 0
	local id = nextSeq("Swing", specialAt)
	specialAt = now + rope.cooldown
	specialLength = rope.cooldown
	-- the server has to hear of it before it hears that the rope is gone
	local asked, yaw, pitch = swing("RopeMove", angle, share, id, now, if toward then { yaw = goYaw, pitch = goPitch } else nil)
	Net.send("RopeMove", asked, yaw, pitch, id)
	local def = WeaponConfig.attack(weapon, "RopeMove", share)
	if rope.fall then
		MovementController.plunge(velocity, def.windup)
	elseif rope.burst then
		MovementController.burst(rope.burst.speed, def.windup + def.active, if toward then toward.Unit else nil)
	elseif rope.drag then
		MovementController.hang(rope.drag.keep, def.windup + def.active * 0.5)
	end
	showCooldowns()
	return true
end

local function perform(request: Waiting, now: number)
	if request.what == "Light" then
		combo = CombatRules.nextCombo(combo, comboUntil, now)
		local id = nextSeq("Swing")
		local asked, yaw, pitch = swing("Light", request.angle, 0, id, now)
		Net.send("Attack", "Light", asked, yaw, pitch, id)
	elseif request.what == "Charge" then
		startCharge(request.angle, now)
	elseif request.what == "Heavy" then -- pressed and let go before it was possible: a tap
		startCharge(request.angle, now)
		release(request.angle, now)
	elseif request.what == "Special" and now >= specialAt then
		if onRope() and ropeMove(request.angle, now) then
			return
		end
		combo = 0
		local id = nextSeq("Swing", specialAt)
		specialLength = WeaponConfig.Weapons[weapon].special.cooldown
		specialAt = now + WeaponConfig.Weapons[weapon].special.cooldown
		local asked, yaw, pitch = swing("Special", request.angle, 0, id, now)
		Net.send("Special", asked, yaw, pitch, id)
		showCooldowns()
	end
end

local function ask(request: Waiting)
	if not mayAct() then
		return
	end
	local now = os.clock()
	if request.what == "Special" and now + BUFFER < specialAt then
		return
	end
	local wait = busyFor(now)
	if request.what == "Special" then
		wait = math.max(wait, specialAt - now)
	end
	if wait <= 0 then
		perform(request, now)
		stance(now)
	elseif wait <= BUFFER then
		waiting = request
	end
end

-- Dash and block ------------------------------------------------------------------------------------
-- Seconds until a dash is allowed: it cuts a recovery short, but not a wind-up or a blade in motion
local function dashIn(now: number): number
	local wait = math.max(dashAt - now, dashUntil - now, stunnedUntil - now, 0)
	if move then
		local shock = if move.kind == "Special" or move.kind == "RopeMove" then (move.def :: Types.SpecialDef).shock else nil
		wait = math.max(wait, move.recoverAt + (if shock then shock.delay + 0.03 else 0) - now)
	end
	return wait
end

local function dash(direction: Vector3)
	if not mayAct() then
		return
	end
	local now = os.clock()
	local flat = Vector3.new(direction.X, 0, direction.Z)
	local yaw = aim()
	local way = if flat.Magnitude > 0.1 and flat == flat then flat.Unit else forward(yaw)
	local wait = dashIn(now)
	if wait > 0 then
		if wait <= BUFFER then
			waiting = { what = "Dash", angle = 0, direction = way }
		end
		return
	end
	if not MovementController.state().grounded then
		if airDashes >= MOVEMENT.AirDashes then
			return
		end
		airDashes += 1
	end
	if move then
		comboUntil = now + MOVEMENT.DashTime + WeaponConfig.Weapons[weapon].comboWindow
	end
	local kept = combo
	drop()
	combo = kept
	guarding = false
	local id = nextSeq("Dash", dashAt)
	dashAt = now + WeaponConfig.Weapons[weapon].dashCooldown
	dashUntil = now + MOVEMENT.DashTime
	MovementController.dash(way, MOVEMENT.DashSpeed, MOVEMENT.DashTime)
	State.CombatFx:Fire({ k = "Dash", id = player.UserId, dir = way, t0 = workspace:GetServerTimeNow() })
	Net.send("Dash", way, id)
	showCooldowns()
	stance(now)
end

local function guardLeft(): boolean
	local guard = character and character:GetAttribute("Guard")
	return typeof(guard) ~= "number" or guard >= CombatRules.MinRaise
end

local function block(down: boolean)
	if not down then
		if holding then
			Net.send("Block", false, (aim()))
		end
		holding, guarding, guardSeen = false, false, false
		stance(os.clock())
		return
	end
	if holding or not mayAct() or not guardLeft() then
		return
	end
	holding = true
	guardSeen = false
	if charging then
		drop() -- a held heavy attack can be given up for a block
	end
	local yaw, pitch = aim()
	aimYaw, aimPitch, lastAim = yaw, pitch, os.clock()
	Net.send("Block", true, yaw)
	stance(os.clock())
end

-- What the server says --------------------------------------------------------------------------------
local function onStunned(seconds: number)
	local now = os.clock()
	stunnedUntil = math.max(stunnedUntil, now + seconds)
	drop()
	guarding, guardSeen = false, false
	stance(now)
end

local function onResult(id: number, accepted: boolean)
	local request = sent[id]
	sent[id] = nil
	if accepted or not request then
		return
	end
	if request.what == "Dash" then
		dashAt = request.readyAt or dashAt
		showCooldowns()
	elseif request.what == "Charge" then
		if charging and charging.seq == id then
			drop()
		end
	else
		if request.readyAt then
			specialAt = request.readyAt
			showCooldowns()
		end
		if move and move.seq == id then
			drop()
		end
	end
	stance(os.clock())
end

-- Attacks of the same button, told apart by how long it was held and whether there was a rope
local RELEASED = { Heavy = true, Charged = true, Strike = true }

-- The server's version of the own swing. Usually the same; if not, its timing is the one that counts for the next request.
local function onOwnSwing(fx: any)
	if not move then
		return
	end
	local now = os.clock()
	local late = fx.t0 - move.info.t0
	if fx.attack == move.kind then
		if late > 0.03 and late < 0.4 then
			move.recoverAt += late
			move.endsAt += late
		end
	elseif RELEASED[fx.attack] and RELEASED[move.kind] then
		-- let go right at the border between a tap and a hold
		local def = WeaponConfig.attack(fx.weapon, fx.attack, fx.charge)
		local since = now - (workspace:GetServerTimeNow() - fx.t0)
		move.kind, move.def = fx.attack, def
		move.recoverAt = since + def.windup + def.active
		move.endsAt = move.recoverAt + def.recovery
	end
end

local function strength(fx: any): number
	if fx.weapon and fx.attack then
		return WeaponConfig.attack(fx.weapon, fx.attack).shake
	end
	return 0.5
end

local function onFx(fx: Types.CombatFx)
	local me = player.UserId
	if fx.k == "Hit" then
		if fx.to == me then
			local power = strength(fx) * (if fx.blocked then 0.45 else 1)
			CameraController.shake(math.min(1, 0.2 + power * 0.8))
			if fx.stun > 0 then
				onStunned(fx.stun)
			end
		elseif fx.from == me then
			-- the blade bites: a jolt, and the feet stop for a few hundredths. The swing itself keeps its timing, because
			-- the server is still counting along with it.
			local power = strength(fx) * (if fx.blocked then 0.5 else 1)
			local rush = fx.rush or 0 -- the faster, the harder it lands
			CameraController.shake(power * (0.55 + 0.45 * rush))
			CameraController.kick(-1 - power * 4 - rush * 3, 0.1 + power * 0.08)
			stopUntil = os.clock() + 0.03 + power * 0.06
		end
	elseif fx.k == "Parry" then
		if fx.against == me then
			CameraController.shake(0.5)
			onStunned(GUARD.ParryStun)
		elseif fx.by == me then
			CameraController.shake(0.25)
			CameraController.kick(-4, 0.16)
		end
	elseif fx.k == "GuardBreak" then
		if fx.id == me then
			CameraController.shake(0.8)
			holding, guarding, guardSeen = false, false, false
			Net.send("Block", false, (aim())) -- the button has to be pressed again
		end
	elseif fx.k == "Shock" then
		if fx.id == me then
			CameraController.shake(0.6)
		end
	elseif fx.k == "Cancel" then
		if fx.id == me then
			drop()
		end
	elseif fx.k == "Swing" then
		if fx.id == me then
			onOwnSwing(fx)
		end
	end
end

-- Own character ---------------------------------------------------------------------------------------
local function follow(model: Model)
	characterMaid:clean()
	character = model
	reset()
	State.set("Fighting", false)

	local humanoid = model:WaitForChild("Humanoid", 10)
	if not humanoid or not humanoid:IsA("Humanoid") or character ~= model then
		return
	end
	-- This device simulates the character, so states have to be switched off here; the server doing it changes nothing
	humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)

	local function refresh()
		local carried = model:GetAttribute("Weapon")
		if typeof(carried) == "string" and WeaponConfig.Weapons[carried :: Types.WeaponId] and carried ~= weapon then
			weapon = carried :: Types.WeaponId
			showCooldowns()
		end
		local alive = model:GetAttribute("FighterId") == player.UserId
			and model:GetAttribute("State") ~= "Dead"
			and humanoid.Health > 0
			and model:IsDescendantOf(workspace)
		if alive and typeof(carried) == "string" then
			State.set("Weapon", carried)
		end
		if State.get("Fighting") ~= alive then
			State.set("Fighting", alive)
			State.set("Strike", false)
			if alive then
				specialAt = os.clock() + WeaponConfig.Weapons[weapon].special.cooldown * CombatRules.SpecialAtSpawn
				showCooldowns()
			else
				reset()
			end
		end
	end
	local function onState()
		local state = model:GetAttribute("State")
		if state == "Blocking" then
			guardSeen = guarding -- may be late news about a guard that has come down since
		elseif state == "Idle" and guarding and guardSeen then
			holding, guarding, guardSeen = false, false, false -- the guard ran out
			stance(os.clock())
		end
		refresh()
	end
	characterMaid:give(model:GetAttributeChangedSignal("FighterId"):Connect(refresh))
	characterMaid:give(model:GetAttributeChangedSignal("Weapon"):Connect(refresh))
	characterMaid:give(model:GetAttributeChangedSignal("State"):Connect(onState))
	characterMaid:give(humanoid.Died:Connect(refresh))
	characterMaid:give(model.AncestryChanged:Connect(refresh))
	refresh()
end

-- Every frame ---------------------------------------------------------------------------------------
-- Who the next blow from the rope should land on: a held blow first, else the rope move if it is ready
local function strikeFoe(now: number): Model?
	if not State.get("Strike") or move or not mayAct() or now < stunnedUntil then
		TargetAssist.forget()
		return nil
	end
	local def = WeaponConfig.Weapons[weapon]
	local next: Types.AttackDef? = if charging then def.strike elseif now >= specialAt then def.rope else nil
	if not next then
		return nil
	end
	local foe, _, lands = TargetAssist.find(next, aim())
	return if lands then foe else nil
end

local function update(dt: number)
	TargetAssist.track(dt)
	if not State.get("Fighting") then
		State.set("StrikeFoe", nil)
		return
	end
	local now = os.clock()
	if move then
		if not move.stepped and now >= move.stepAt then
			move.stepped = true
			if move.dash then
				MovementController.dash(forward(move.info.yaw), move.dash.speed, move.dash.duration)
			elseif move.def.lunge > 0 then
				MovementController.lunge(move.def.lunge)
			end
		end
		if now >= move.endsAt then
			comboUntil = move.endsAt + WeaponConfig.Weapons[weapon].comboWindow
			faceUntil = now + FACE_AFTER
			move = nil
		end
	end
	if charging then
		local held = now - charging.since
		if not charging.full and held >= FIGHTER.ChargeFull then
			charging.full = true
			CameraController.kick(-3, 0.15) -- felt, not only seen: it will not get any stronger
		end
		-- on a rope it can be held for as long as it takes to get there
		local rested = MovementController.sinceRope()
		if math.min(held, rested) >= AUTO_RELEASE then
			release(heavyHeld or 0, now)
			heavyHeld = nil
		end
	end
	if airDashes > 0 and MovementController.state().grounded then
		airDashes = 0
	end

	if waiting and waiting.what == "Dash" then
		if dashIn(now) <= 0 then
			local way = waiting.direction or Vector3.zero
			waiting = nil
			dash(way)
		end
	elseif busyFor(now) <= 0 then
		local request = waiting
		if request then
			if request.what ~= "Special" or now >= specialAt then
				waiting = nil
				perform(request, now)
			end
		elseif heavyHeld and mayAct() then
			startCharge(heavyHeld, now) -- held since before it was possible
		elseif holding and not guarding then
			guarding = guardLeft()
			holding = guarding -- spent: the button has to be pressed again, on the server too
		end
	end

	if (holding or charging) and now - lastAim >= 1 / GameConfig.Net.AimRate then
		local yaw, pitch = aim()
		if math.abs(yaw - aimYaw) > 0.01 or math.abs(pitch - aimPitch) > 0.01 then
			aimYaw, aimPitch, lastAim = yaw, pitch, now
			Net.send("Aim", yaw, pitch)
		end
	end
	State.set("Strike", onRope())
	State.set("StrikeFoe", strikeFoe(now))
	stance(now)
end

function CombatController.init()
	Intents.Light:Connect(function(angle: number)
		ask({ what = "Light", angle = angle })
	end)
	Intents.HeavyDown:Connect(function(angle: number)
		if mayAct() then
			heavyHeld = angle
			ask({ what = "Charge", angle = angle })
		end
	end)
	Intents.HeavyUp:Connect(function(angle: number)
		heavyHeld = nil
		if charging then
			release(angle, os.clock())
		elseif waiting and waiting.what == "Charge" then
			waiting = { what = "Heavy", angle = angle }
		end
	end)
	Intents.Aiming:Connect(function(angle: number)
		if heavyHeld then
			heavyHeld = angle -- where it would go if it lets go by itself
		end
	end)
	Intents.Special:Connect(function(angle: number)
		ask({ what = "Special", angle = angle })
	end)
	Intents.Dash:Connect(dash)
	Intents.Block:Connect(block)
	State.CombatFx:Connect(onFx)
	Net.on("AttackResult", onResult)
	State.on("Match", function()
		if not fightIsOn() then
			block(false)
			drop()
			heavyHeld = nil
			stance(os.clock())
		end
	end)
	-- a menu takes the buttons away, and nothing should be left held down behind it
	State.on("MenuOpen", function(open)
		if open then
			block(false)
			if charging then
				release(heavyHeld or 0, os.clock())
			end
			heavyHeld, waiting = nil, nil
		end
	end)
	showCooldowns()
end

function CombatController.start()
	player.CharacterAdded:Connect(follow)
	player.CharacterRemoving:Connect(function(model)
		if character == model then
			characterMaid:clean()
			character = nil
			State.set("Fighting", false)
			reset()
		end
	end)
	if player.Character then
		task.spawn(follow, player.Character)
	end
	RunService.Heartbeat:Connect(update)
end

return CombatController
