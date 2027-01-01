--!strict
--[[
	Animates every fighter on this client, players and bots alike, by writing joint transforms before each physics step.
	There are no recorded animations: poses come from Animation/Poses, limbs from Animation/Skeleton, joints from Animation/Rig.

	Each fighter has a Puppet that remembers what it is doing. Every frame the poses are laid over each other from calm to urgent:
	standing and running, slide, guard, dash, flip, stun, flying, attack. When something new begins, the pose of that moment is frozen and
	blended away, so no change is ever a jump. While a blade can hit, its attack pose is used whole and undiluted.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.GameConfig)
local Maid = require(Shared.Util.Maid)
local ModeConfig = require(Shared.ModeConfig)
local Net = require(Shared.Net)
local ProgressionConfig = require(Shared.ProgressionConfig)
local Swing = require(Shared.Util.Swing)
local WeaponConfig = require(Shared.WeaponConfig)
local State = require(script.Parent.Parent.State)
local Intents = require(script.Parent.Parent.Intents)
local Skeleton = require(script.Parent.Animation.Skeleton)
local Poses = require(script.Parent.Animation.Poses)
local Rig = require(script.Parent.Animation.Rig)
local Ragdoll = require(script.Parent.Animation.Ragdoll)
local CameraController = require(script.Parent.CameraController)
local MovementController = require(script.Parent.MovementController)

local AnimationController = {}

local player = Players.LocalPlayer

-- assisted: the own blow goes to somebody, not to where the camera looks
type Strike = { attack: Poses.Attack, t0: number, yaw: number, pitch: number, length: number, assisted: boolean }
type Hold = { attack: Poses.Attack, t0: number }
type Prediction = { at: number, kind: string, strike: Strike? }
type Fall = { at: number, dir: Vector3, over: boolean }
type Puppet = {
	id: number,
	model: Model,
	root: BasePart,
	humanoid: Humanoid,
	maid: Maid.Maid,
	rig: Rig.Rig?,
	readAt: number, -- when to read the joints again: weapons and sizes change
	weapon: string,
	own: boolean,
	order: number, -- spreads the work of far fighters over the frames
	waited: number, -- time since the last pose
	throttle: Animator?,

	motion: Poses.Motion,
	body: Skeleton.Body, -- the pose on screen
	frozen: Skeleton.Body, -- the pose something new started from
	frozenLeft: number,
	frozenTime: number,

	strike: Strike?,
	hold: Hold?,
	predicted: { Prediction }, -- own swings played ahead of the server, until it reports them too
	guard: number, -- weights, 0 to 1
	stun: number,
	flying: number,
	rope: { part: BasePart, at: Vector3, since: number, seconds: number }?,
	hang: number, -- weight of hanging on a rope
	hangWay: Vector3, -- towards the hook, in the world
	dashAt: number,
	dashWay: Vector3, -- in the world
	slides: boolean, -- as it says itself
	slide: number, -- weight of the pose
	slideWay: Vector3, -- in the world
	flipAt: number, -- when the jump in the air was made
	flipWay: number, -- -1 forwards, 1 backwards
	flip: number, -- how far it is turned right now
	hitAt: number,
	thrown: boolean, -- flying from a hit, until it lands
	flinchPitch: number, -- a spring that hits push
	flinchPitchSpeed: number,
	flinchRoll: number,
	flinchRollSpeed: number,
	squashSpeed: number,
	fastest: number, -- falling speed before the landing
	grounded: boolean,
	yaw: number, -- where it aims, eased
	hitDir: Vector3,
	fall: Fall?,
	inspectAt: number?,
	inspectStyle: string?, -- of the cosmetic they wear
	winner: boolean,
}

local puppets: { [Model]: Puppet } = {}
local layer = Skeleton.body() -- the pose being laid on top, shared by all
local frame = 0
local ownAngle = math.pi -- the direction the player is choosing, for the held pose
local guarding = false -- the own block button
local guardSince, guardSeen = 0, false -- since when the arms are up, and whether the server has said so too
local ROPE_TIME = GameConfig.Grapple.MaxTime + 1.5 -- a rope whose end nobody told us about
local DASH_TIME = GameConfig.Movement.DashTime
local FLIP_TIME = 0.46
local HOLD_ANGLE = math.pi -- others are drawn back to the right until their direction is known

local rays = RaycastParams.new()
rays.FilterType = Enum.RaycastFilterType.Exclude
rays.RespectCanCollide = true

local function wrap(angle: number): number
	return (angle + math.pi) % (2 * math.pi) - math.pi
end

local function approach(value: number, target: number, rate: number, dt: number): number
	local next_ = value + (target - value) * (1 - math.exp(-rate * dt))
	return if math.abs(target - next_) < 0.002 then target else next_
end

local function find(id: number): Puppet?
	local fallen: Puppet? = nil
	for _, puppet in puppets do
		if puppet.id == id then
			if not puppet.fall then
				return puppet
			end
			fallen = puppet -- the body of the last life may still lie there while the next one has begun
		end
	end
	return fallen
end

-- Keeps the pose of this moment and lets it fade
local function freeze(puppet: Puppet, seconds: number)
	Skeleton.copy(puppet.body, puppet.frozen)
	puppet.frozenLeft, puppet.frozenTime = seconds, seconds
end

-- What happens to a fighter -----------------------------------------------------------------------
local function begin(puppet: Puppet, info: any)
	local weapon, kind = info.weapon or puppet.weapon, info.attack or "Light"
	if not WeaponConfig.Weapons[weapon :: any] then
		return
	end
	local def = WeaponConfig.attack(weapon :: any, kind :: any, info.charge)
	local t0 = info.t0 or workspace:GetServerTimeNow()
	local left = t0 + def.windup - workspace:GetServerTimeNow()
	-- fully blended before the blade can hit; a swing that arrives late has less time for it
	freeze(puppet, math.clamp(math.min(def.windup * 0.6, left * 0.9), 0.04, 0.18))
	puppet.strike = {
		attack = Poses.newAttack(weapon, kind, def, info.angle or 0, info.combo or 1),
		t0 = t0,
		yaw = info.yaw or puppet.yaw,
		pitch = info.pitch or 0,
		length = Poses.duration(def),
		assisted = info.assisted == true,
	}
	puppet.hold, puppet.inspectAt = nil, nil
	puppet.flipAt = -1e9
end

local function beginHold(puppet: Puppet, t0: number)
	local weapon = puppet.weapon
	local def = WeaponConfig.Weapons[weapon :: any]
	local held = puppet.hold
	if not def or (held and math.abs(held.t0 - t0) < 0.3) then
		return -- told twice
	end
	freeze(puppet, 0.16)
	puppet.strike, puppet.inspectAt = nil, nil
	puppet.flipAt = -1e9
	puppet.hold = {
		attack = Poses.newAttack(weapon, "Charged", def.charged, if puppet.own then ownAngle else HOLD_ANGLE, 1),
		t0 = t0,
	}
end

local function stop(puppet: Puppet, seconds: number)
	if puppet.strike or puppet.hold then
		freeze(puppet, seconds)
		puppet.strike, puppet.hold = nil, nil
	end
end

-- Pushes the body the way it was hit
local function flinch(puppet: Puppet, dir: Vector3, strength: number)
	local way = puppet.root.CFrame:VectorToObjectSpace(dir)
	puppet.flinchPitchSpeed += way.Z * strength
	puppet.flinchRollSpeed -= way.X * strength
end

-- Plays a CombatFx "Swing" at once: used to predict the own swing before the server confirms it
function AnimationController.swing(fighterId: number, info: any)
	local puppet = find(fighterId)
	if not puppet then
		return
	end
	begin(puppet, info)
	table.insert(puppet.predicted, { at = os.clock(), kind = info.attack, strike = puppet.strike })
	if #puppet.predicted > 8 then
		table.remove(puppet.predicted, 1)
	end
end

function AnimationController.cancel(fighterId: number)
	local puppet = find(fighterId)
	if puppet then
		-- The prediction stays on the list: after a dash out of a swing the server's report of it may still be on its way
		stop(puppet, 0.14)
	end
end

-- Which hand cuts in the running attack: "Right", "Left" or "Both". For trails; only the daggers ever use the left.
function AnimationController.activeHand(fighterId: number): string
	local puppet = find(fighterId)
	local strike = puppet and puppet.strike
	return if strike then strike.attack.hand else "Right"
end

local RELEASED: { [string]: boolean } = { Heavy = true, Charged = true, Strike = true }
-- A tap that was held a little too long is "Heavy" here and "Charged" on the server, or the other way round
local function sameButton(a: string, b: string): boolean
	return a == b or (RELEASED[a] == true and RELEASED[b] == true)
end

-- True if this swing of the own fighter is already on screen
local function alreadyPlayed(puppet: Puppet, fx: any): boolean
	local list, now = puppet.predicted, os.clock()
	while list[1] and now - list[1].at > 2 do
		table.remove(list, 1)
	end
	for i, prediction in list do
		if sameButton(prediction.kind, fx.attack) then
			-- reports come in order, so whatever was predicted before this one has been refused
			for _ = 1, i do
				table.remove(list, 1)
			end
			local strike = puppet.strike
			if prediction.kind ~= fx.attack and strike and strike == prediction.strike then
				-- the right attack from here on, but on the clock it was started with, so that nothing jumps back
				local corrected = table.clone(fx)
				corrected.t0 = strike.t0
				begin(puppet, corrected)
			end
			return true
		end
	end
	return false
end

-- Returns whether they have their hands free for it
local function showOff(puppet: Puppet): boolean
	if puppet.strike or puppet.hold or puppet.fall then
		return false
	end
	local worn = puppet.model:GetAttribute("Inspect")
	local item = if typeof(worn) == "string" then ProgressionConfig.Cosmetics[worn] else nil
	freeze(puppet, 0.15)
	puppet.inspectAt, puppet.inspectStyle = os.clock(), if item then item.style else nil
	return true
end

local HANDLERS: { [string]: (fx: any) -> () } = {
	Inspect = function(fx)
		local puppet = find(fx.id)
		if puppet and not puppet.own then
			showOff(puppet)
		end
	end,
	Swing = function(fx)
		local puppet = find(fx.id)
		if puppet and not (puppet.own and alreadyPlayed(puppet, fx)) then
			begin(puppet, fx)
		end
	end,
	Charge = function(fx)
		local puppet = find(fx.id)
		if puppet then
			beginHold(puppet, fx.t0)
		end
	end,
	Cancel = function(fx)
		local puppet = find(fx.id)
		if puppet then
			stop(puppet, 0.14)
		end
	end,
	Hit = function(fx)
		local puppet = find(fx.to)
		if not puppet then
			return
		end
		local strength = math.clamp(4 + fx.damage * 0.35, 5, 18)
		flinch(puppet, fx.dir, if fx.blocked then strength * 0.4 else strength)
		puppet.hitDir = fx.dir
		if not fx.blocked and fx.stun > 0 then
			puppet.hitAt = os.clock()
			puppet.inspectAt = nil
		end
	end,
	Parry = function(fx)
		local by, against = find(fx.by), find(fx.against)
		if by then
			flinch(by, by.root.CFrame.LookVector, 7) -- shoves the blade away
		end
		if against then
			stop(against, 0.08)
			flinch(against, -against.root.CFrame.LookVector, 16)
		end
	end,
	GuardBreak = function(fx)
		local puppet = find(fx.id)
		if puppet then
			stop(puppet, 0.08)
			flinch(puppet, -puppet.root.CFrame.LookVector, 18)
			if puppet.own then
				guarding = false -- the button has to be pressed again, CombatController sees it the same way
			end
		end
	end,
	Dash = function(fx)
		local puppet = find(fx.id)
		if puppet then
			puppet.dashAt, puppet.dashWay = os.clock(), fx.dir
			puppet.flipAt = -1e9
		end
	end,
	Slide = function(fx)
		local puppet = find(fx.id)
		if puppet then
			puppet.slides = fx.on
		end
	end,
	AirJump = function(fx)
		local puppet = find(fx.id)
		if puppet and not puppet.strike and not puppet.hold then
			local velocity = puppet.root.CFrame:VectorToObjectSpace(puppet.root.AssemblyLinearVelocity)
			puppet.flipAt, puppet.flipWay = os.clock(), if velocity.Z > 5 then 1 else -1
			puppet.inspectAt = nil
		end
	end,
	Grapple = function(fx)
		local puppet = find(fx.id)
		if puppet and typeof(fx.part) == "Instance" then
			puppet.flipAt = -1e9
			puppet.rope = { part = fx.part, at = fx.at, since = os.clock(), seconds = fx.seconds or ROPE_TIME }
		end
	end,
	GrappleEnd = function(fx)
		local puppet = find(fx.id)
		if puppet then
			puppet.rope = nil
		end
	end,
	Elim = function(fx)
		local puppet = find(fx.victim)
		if not puppet or puppet.fall then
			return
		end
		puppet.strike, puppet.hold = nil, nil
		freeze(puppet, 0.12)
		local push = puppet.hitDir
		if fx.killer == nil and puppet.root.AssemblyLinearVelocity.Magnitude > 5 then
			push = puppet.root.AssemblyLinearVelocity
		end
		local flat = Vector3.new(push.X, 0, push.Z)
		local dir = if flat.Magnitude > 0.05 then flat.Unit else -puppet.root.CFrame.LookVector
		local over = fx.cause == "RingOut"
		puppet.fall = { at = os.clock(), dir = dir, over = over }

		local speed = puppet.root.AssemblyLinearVelocity
		local throw = if over then speed else speed * 0.6 + dir * 26 + Vector3.new(0, 20, 0)
		local turn = Vector3.new(dir.Z, 0.3, -dir.X) * (if over then 7 else 5)
		local ok, corpse = pcall(Ragdoll.spawn, puppet.model, throw, turn)
		if not ok then
			warn(`[Animation] ragdoll failed: {corpse}`)
		end
	end,
	Spawn = function(fx)
		local puppet = find(fx.id)
		if puppet and puppet.fall then
			puppet.fall = nil
			Ragdoll.show(puppet.model)
		end
	end,
}

-- Every frame -------------------------------------------------------------------------------------
local function senseGround(puppet: Puppet): (boolean, Vector3, number)
	local down = puppet.humanoid.HipHeight + puppet.root.Size.Y / 2
	local hit = workspace:Raycast(puppet.root.Position, Vector3.new(0, -down - 14, 0), rays)
	if not hit then
		return false, Vector3.zero, 100
	end
	return hit.Distance < down + 0.9, hit.Instance.AssemblyLinearVelocity, hit.Distance
end

local function updateMotion(puppet: Puppet, dt: number): number
	local motion, root = puppet.motion, puppet.root
	local velocity = root.AssemblyLinearVelocity
	local grounded, floor, drop = senseGround(puppet)
	if puppet.own then
		grounded = MovementController.state().grounded
	elseif grounded and velocity.Y > 12 then
		grounded = false -- on the way up, though still close to the ground
	end
	local over = if grounded then velocity - floor else velocity
	local wanted = root.CFrame:VectorToObjectSpace(Vector3.new(over.X, 0, over.Z))
	motion.velocity = motion.velocity:Lerp(wanted, 1 - math.exp(-16 * dt))
	motion.speed = motion.velocity.Magnitude
	motion.time += dt
	motion.rise = velocity.Y
	motion.phase = (motion.phase + Poses.cadence(motion.speed) * dt) % (2 * math.pi)
	local walk, sprint = GameConfig.Movement.Walk, GameConfig.Movement.Sprint
	motion.run = approach(motion.run, math.clamp((motion.speed - walk * 1.06) / (sprint * 0.94 - walk * 1.06), 0, 1), 9, dt)
	motion.air = approach(motion.air, if grounded then 0 else 1, if grounded then 22 else 13, dt)

	-- knees give in after a fall and spring back
	if grounded and not puppet.grounded then
		puppet.squashSpeed += math.clamp((puppet.fastest - 12) * 0.16, 0, 11)
		puppet.fastest = 0
	elseif not grounded then
		puppet.fastest = math.max(puppet.fastest, -velocity.Y)
	end
	puppet.grounded = grounded
	-- Springs in small steps: far fighters are updated rarely, and a big step would make them explode
	local steps = math.clamp(math.ceil(dt * 90), 1, 8)
	local h = math.min(dt, 0.1) / steps
	for _ = 1, steps do
		puppet.squashSpeed += (-210 * motion.squash - 21 * puppet.squashSpeed) * h
		motion.squash = math.clamp(motion.squash + puppet.squashSpeed * h, -0.15, 1)
		puppet.flinchPitchSpeed += (-260 * puppet.flinchPitch - 17 * puppet.flinchPitchSpeed) * h
		puppet.flinchPitch = math.clamp(puppet.flinchPitch + puppet.flinchPitchSpeed * h, -0.8, 0.8)
		puppet.flinchRollSpeed += (-260 * puppet.flinchRoll - 17 * puppet.flinchRollSpeed) * h
		puppet.flinchRoll = math.clamp(puppet.flinchRoll + puppet.flinchRollSpeed * h, -0.8, 0.8)
	end

	-- where it looks
	local bodyYaw = Swing.yawOf(root.CFrame.LookVector)
	if puppet.own then
		local yaw, pitch = CameraController.aim()
		puppet.yaw, motion.aimPitch = yaw, pitch
	else
		local told = puppet.model:GetAttribute("AimYaw")
		local target = if typeof(told) == "number" then told else bodyYaw
		puppet.yaw = wrap(puppet.yaw + wrap(target - puppet.yaw) * (1 - math.exp(-15 * dt)))
		motion.aimPitch = approach(motion.aimPitch, if puppet.strike then puppet.strike.pitch else 0, 8, dt)
	end
	local off = wrap(puppet.yaw - bodyYaw)
	-- running away from what it looks at: a head cannot turn that far, so it gives up gradually
	motion.aimYaw = off * (1 - Swing.ease((math.abs(off) - 1.7) / 0.9))
	return drop
end

-- Rotation from aim space to the space of the root part
local function aimFrame(puppet: Puppet, yaw: number, pitch: number): CFrame
	return puppet.root.CFrame.Rotation:Inverse() * CFrame.fromOrientation(pitch * Swing.PITCH_SHARE, yaw, 0)
end

-- Are the own arms up? At once when the button goes down, and down again when the server does not agree: the guard is spent,
-- or the match has not begun.
local function ownGuard(state: any, busy: boolean, clock: number): boolean
	if not guarding or busy then
		guardSince, guardSeen = clock, false
		return false
	end
	if state == "Blocking" then
		guardSeen = true
	elseif guardSeen or clock - guardSince > 0.7 then
		guarding = false
	end
	return guarding
end

-- Head over heels: once round, quickly at first. Cut short, it takes the short way back upright.
local function turnOver(puppet: Puppet, clock: number, dt: number)
	local age = clock - puppet.flipAt
	if age > 0.1 and puppet.grounded then
		puppet.flipAt, age = -1e9, 1e9
	end
	if age < FLIP_TIME then
		puppet.flip = puppet.flipWay * 2 * math.pi * (1 - (1 - math.max(age, 0) / FLIP_TIME) ^ 1.7)
	elseif puppet.flip ~= 0 then
		puppet.flip = approach(wrap(puppet.flip), 0, 32, dt)
	end
end

local function compose(puppet: Puppet, dt: number, drop: number)
	local body, motion, weapon = puppet.body, puppet.motion, puppet.weapon
	body.flip = 0
	body.floor = -drop -- weapons stay above the ground that is really there
	local clock, serverNow = os.clock(), workspace:GetServerTimeNow()
	local state = puppet.model:GetAttribute("State")

	local fall = puppet.fall
	if fall then
		local dir = puppet.root.CFrame:VectorToObjectSpace(fall.dir)
		dir = Vector3.new(dir.X, 0, dir.Z)
		if fall.over then
			Poses.launched(puppet.root.CFrame:VectorToObjectSpace(puppet.root.AssemblyLinearVelocity), 1, motion.time, body)
		else
			Poses.fallen(dir, (clock - fall.at) / 0.6, math.min(drop, 6) - 0.8, body)
		end
		return
	end

	-- weights
	local strike, hold = puppet.strike, puppet.hold
	-- The own fighter is ahead of its attributes: they still say "Stunned" or "Blocking" when its next swing has already begun.
	-- MovementController knows about its stuns, and CombatController cancels its attacks.
	local stunned = if puppet.own then MovementController.stunned() else state == "Stunned"
	if stunned and not puppet.own and (strike or hold) and clock - puppet.hitAt < 0.5 then
		stop(puppet, 0.08)
		strike, hold = nil, nil
	end
	local blocking = if puppet.own then ownGuard(state, stunned or strike ~= nil or hold ~= nil, clock) else state == "Blocking"
	puppet.guard = approach(puppet.guard, if blocking and not strike and not hold then 1 else 0, if blocking then 30 else 16, dt)

	local thrown = puppet.thrown
	if puppet.own then
		thrown = MovementController.state().launched and not puppet.grounded and clock - puppet.hitAt < 4
	elseif thrown then
		thrown = not puppet.grounded
	else
		-- a launch pad throws people too, but only a hit makes them tumble
		thrown = not puppet.grounded and clock - puppet.hitAt < 0.6 and puppet.root.AssemblyLinearVelocity.Magnitude > 20
	end
	puppet.thrown = thrown
	puppet.flying = approach(puppet.flying, if thrown then 1 else 0, if thrown then 20 else 11, dt)
	puppet.stun = approach(puppet.stun, if stunned and not thrown then 1 else 0, if stunned then 16 else 9, dt)

	-- from calm to urgent
	Poses.stand(weapon, motion, body)
	local inspect = puppet.inspectAt
	if inspect then
		local t = clock - inspect
		if t > Poses.INSPECT_TIME or motion.speed > 20 or blocking or stunned or strike or hold then
			puppet.inspectAt = nil
			freeze(puppet, 0.2)
		else
			local weight = Poses.inspect(weapon, t, layer, puppet.inspectStyle)
			Skeleton.mix(body, layer, weight, weight * (1 - math.clamp(motion.speed / 6, 0, 1)))
		end
	elseif puppet.winner and not strike and motion.speed < 6 then
		Poses.victory(weapon, motion.time, layer)
		Skeleton.mix(body, layer, 1 - motion.speed / 6)
	end
	-- a message that got lost must not leave anybody lying about
	local slides = puppet.slides and puppet.grounded and motion.speed > 6
	puppet.slide = approach(puppet.slide, if slides then 1 else 0, if slides then 20 else 13, dt)
	if puppet.slide > 0 then
		if motion.speed > 6 then
			local velocity = puppet.root.CFrame:VectorToWorldSpace(motion.velocity)
			puppet.slideWay = velocity.Unit
		end
		Poses.slide(weapon, puppet.root.CFrame:VectorToObjectSpace(puppet.slideWay), motion.speed, motion.time, layer)
		Skeleton.mix(body, layer, puppet.slide)
	end
	if puppet.guard > 0 then
		Poses.block(weapon, motion, layer)
		Skeleton.mix(body, layer, puppet.guard, puppet.guard * (1 - math.clamp(motion.speed / 5, 0, 1)) * (1 - motion.air))
	end
	local dashAge = clock - puppet.dashAt
	if dashAge < DASH_TIME + 0.14 then
		local way = puppet.root.CFrame:VectorToObjectSpace(puppet.dashWay)
		local weight = if dashAge < DASH_TIME then Swing.ease(dashAge / 0.05) else 1 - Swing.ease((dashAge - DASH_TIME) / 0.14)
		Poses.dash(weapon, Vector3.new(way.X, 0, way.Z), dashAge / DASH_TIME, layer)
		Skeleton.mix(body, layer, weight)
	end
	turnOver(puppet, clock, dt)
	local flipAge = clock - puppet.flipAt
	if flipAge < FLIP_TIME then
		local k = flipAge / FLIP_TIME
		Poses.tuck(weapon, layer)
		Skeleton.mix(body, layer, Swing.ease(k / 0.16) * (1 - Swing.ease((k - 0.6) / 0.4)))
	end
	local rope = puppet.rope
	if rope then
		local way = rope.part.CFrame * rope.at - puppet.root.Position
		if clock - rope.since > rope.seconds or not rope.part:IsDescendantOf(workspace) then
			puppet.rope, rope = nil, nil
		elseif way.Magnitude > 0.5 then
			puppet.hangWay = way.Unit
		end
	end
	puppet.hang = approach(puppet.hang, if rope then 1 else 0, if rope then 24 else 9, dt)
	if puppet.hang > 0 then
		local frameOf = puppet.root.CFrame
		Poses.swing(
			weapon,
			frameOf:VectorToObjectSpace(puppet.hangWay),
			frameOf:VectorToObjectSpace(puppet.root.AssemblyLinearVelocity),
			motion.time,
			layer
		)
		Skeleton.mix(body, layer, puppet.hang)
	end
	if puppet.stun > 0 then
		Poses.stun(weapon, motion.time, layer)
		Skeleton.mix(body, layer, puppet.stun, puppet.stun * (1 - motion.air))
	end
	if puppet.flying > 0 then
		local velocity = puppet.root.CFrame:VectorToObjectSpace(puppet.root.AssemblyLinearVelocity)
		Poses.launched(velocity, math.clamp((velocity.Magnitude - 40) / 50, 0, 1), motion.time, layer)
		Skeleton.mix(body, layer, puppet.flying)
	end

	if hold then
		local held = serverNow - hold.t0
		if held > GameConfig.Fighter.ChargeMax + 0.6 or (not puppet.own and state == "Blocking") then
			stop(puppet, 0.15) -- the message that ends it must have been lost
		else
			if puppet.own and math.abs(wrap(ownAngle - hold.attack.angle)) > 0.35 then
				freeze(puppet, 0.14)
				hold.attack = Poses.newAttack(weapon, "Charged", hold.attack.def, ownAngle, 1)
			end
			Poses.hold(hold.attack, held, motion.time, aimFrame(puppet, puppet.yaw, motion.aimPitch), motion.speed, layer)
			Skeleton.mix(body, layer, 1, 1 - math.clamp((motion.speed - 4) / 6, 0, 1))
		end
	elseif strike then
		local t = math.max(serverNow - strike.t0, 0)
		if t >= strike.length then
			puppet.strike = nil
		else
			local pitch = if puppet.own and not strike.assisted then motion.aimPitch else strike.pitch
			local yaw = if strike.assisted then strike.yaw else puppet.yaw
			local weight, legs = Poses.attack(strike.attack, t, motion.time, aimFrame(puppet, yaw, pitch), motion.speed, layer)
			Skeleton.mix(body, layer, weight, legs * (1 - 0.7 * math.max(motion.air, puppet.slide)))
		end
	end

	if puppet.frozenLeft > 0 then
		puppet.frozenLeft -= dt
		if puppet.frozenLeft > 0 then
			Skeleton.mix(body, puppet.frozen, Swing.ease(puppet.frozenLeft / puppet.frozenTime))
		end
	end

	-- a blade that can hit goes where the hit check says, so by then nobody is turned over
	body.flip = if strike and serverNow - strike.t0 >= strike.attack.def.windup then 0 else puppet.flip
	body.waistPitch += puppet.flinchPitch * 0.7
	body.rootPitch += puppet.flinchPitch * 0.4
	body.waistRoll += puppet.flinchRoll * 0.7
	body.rootRoll += puppet.flinchRoll * 0.4
	body.neckPitch -= puppet.flinchPitch * 0.5
end

-- How many frames a fighter may skip, given how well it can be seen
local function interval(puppet: Puppet, camera: Camera?): number
	if puppet.own or not camera then
		return 1
	end
	local away = puppet.root.Position - camera.CFrame.Position
	local distance = away.Magnitude
	if distance > 25 and away:Dot(camera.CFrame.LookVector) < 0 then
		return 5 -- behind the camera
	end
	local animator = puppet.throttle
	if animator then
		local ok, throttled = pcall(function()
			return (animator :: any).EvaluationThrottled
		end)
		if ok and throttled and distance > 60 then
			return 4
		end
	end
	if State.setting("FarAnimation") == false then -- whoever a blade can reach still moves in every frame
		return if distance < 45 then 1 elseif distance < 80 then 2 elseif distance < 150 then 4 else 6
	end
	return if distance < 80 then 1 elseif distance < 150 then 2 else 3
end

local function update(dt: number)
	frame += 1
	local camera = workspace.CurrentCamera
	for model, puppet in puppets do
		puppet.waited += dt
		if not model.Parent or not puppet.root.Parent or (frame + puppet.order) % interval(puppet, camera) ~= 0 then
			continue
		end
		local passed = puppet.waited
		puppet.waited = 0
		local now = os.clock()
		if now >= puppet.readAt then
			puppet.readAt = now + 2 + puppet.order * 0.07
			puppet.rig = Rig.read(model)
			puppet.weapon = (model:GetAttribute("Weapon") :: string?) or puppet.weapon
		end
		local rig = puppet.rig
		if rig then
			local drop = updateMotion(puppet, passed)
			compose(puppet, passed, drop)
			Skeleton.solve(rig.spec, puppet.body, Poses.style(puppet.weapon).dual, rig.transforms)
			Rig.apply(rig)
		else
			puppet.readAt = math.min(puppet.readAt, now + 0.1) -- still loading
		end
	end
end

-- Fighters come and go ----------------------------------------------------------------------------
-- Nothing else may move the joints: neither the default script of the own character nor tracks that other clients replicate
local function silence(puppet: Puppet)
	local model, maid = puppet.model, puppet.maid
	local function check(item: Instance)
		if item.Name == "Animate" and item:IsA("LocalScript") then
			item.Enabled = false
		elseif item:IsA("Animator") then
			puppet.throttle = item
			for _, track in item:GetPlayingAnimationTracks() do
				track:Stop(0)
			end
			maid:give(item.AnimationPlayed:Connect(function(track)
				track:Stop(0)
			end))
		end
	end
	for _, item in model:GetDescendants() do
		check(item)
	end
	maid:give(model.DescendantAdded:Connect(function(item)
		check(item)
		if item:IsA("JointInstance") or item:IsA("Constraint") then
			puppet.readAt = math.min(puppet.readAt, os.clock() + 0.05) -- a weapon was put in its hands
		end
	end))
end

local function remove(model: Model)
	local puppet = puppets[model]
	if puppet then
		puppets[model] = nil
		puppet.maid:clean()
	end
end

local function add(model: Instance)
	if not model:IsA("Model") or puppets[model] then
		return
	end
	local id = model:GetAttribute("FighterId")
	local humanoid = model:WaitForChild("Humanoid", 10)
	local root = model:WaitForChild("HumanoidRootPart", 10)
	if id == nil and model.Parent then
		-- the model can arrive a moment before its attributes
		local from = os.clock()
		while model.Parent and id == nil and os.clock() - from < 10 do
			task.wait(0.1)
			id = model:GetAttribute("FighterId")
		end
	end
	if typeof(id) ~= "number" or not humanoid or not root or not model.Parent or puppets[model] then
		return
	end
	local weapon = model:GetAttribute("Weapon")
	local puppet: Puppet = {
		id = id,
		model = model,
		root = root :: BasePart,
		humanoid = humanoid :: Humanoid,
		maid = Maid.new(),
		rig = nil,
		readAt = 0,
		weapon = if typeof(weapon) == "string" then weapon else "Greatsword",
		own = id == player.UserId,
		order = math.abs(id) % 7,
		waited = 0,
		throttle = nil,
		motion = Poses.motion(),
		body = Skeleton.body(),
		frozen = Skeleton.body(),
		frozenLeft = 0,
		frozenTime = 1,
		strike = nil,
		hold = nil,
		predicted = {},
		guard = 0,
		stun = 0,
		flying = 0,
		rope = nil,
		hang = 0,
		hangWay = Vector3.yAxis,
		dashAt = -1e9,
		dashWay = Vector3.zAxis,
		slides = false,
		slide = 0,
		slideWay = Vector3.zAxis,
		flipAt = -1e9,
		flipWay = -1,
		flip = 0,
		hitAt = -1e9,
		thrown = false,
		flinchPitch = 0,
		flinchPitchSpeed = 0,
		flinchRoll = 0,
		flinchRollSpeed = 0,
		squashSpeed = 0,
		fastest = 0,
		grounded = true,
		yaw = Swing.yawOf((root :: BasePart).CFrame.LookVector),
		hitDir = Vector3.zAxis,
		fall = nil,
		inspectAt = nil,
		inspectStyle = nil,
		winner = false,
	}
	puppets[model] = puppet
	Poses.stand(puppet.weapon, puppet.motion, puppet.body)
	silence(puppet)
	puppet.maid:give(model:GetAttributeChangedSignal("Weapon"):Connect(function()
		puppet.readAt = 0
	end))
	-- An eliminated character may stay for a while; its joints must stay together until the ragdoll takes over
	puppet.humanoid.BreakJointsOnDeath = false
end

-- Whoever has won celebrates: the best one, or the whole team that is ahead
local function crown(phase: string?)
	local over = phase == "Ending" or phase == "Results"
	local first = (State.get("Scoreboard") or {})[1]
	local objective = State.get("Objective")
	local mode = if objective then ModeConfig.Modes[objective.mode] else nil
	for _, puppet in puppets do
		if not over then
			puppet.winner = false
		elseif objective and mode and mode.teams then
			local team = ModeConfig.leader(objective.scores)
			puppet.winner = team ~= nil and puppet.model:GetAttribute("Team") == team
		else
			puppet.winner = first ~= nil and puppet.id == first.id
		end
	end
end

function AnimationController.init()
	State.CombatFx:Connect(function(fx: any)
		local handler = HANDLERS[fx.k]
		if handler then
			handler(fx)
		end
	end)
	State.on("Match", function(match: any)
		crown(match and match.phase)
	end)
	Intents.Aiming:Connect(function(angle: number)
		ownAngle = angle
	end)
	Intents.Block:Connect(function(down: boolean)
		guarding = down
	end)
	Intents.Inspect:Connect(function()
		local puppet = find(player.UserId)
		local running = puppet ~= nil and puppet.inspectAt ~= nil
		if puppet and showOff(puppet) and not running then
			Net.send("Inspect") -- so that everybody else sees it too
		end
	end)
end

function AnimationController.start()
	task.spawn(function()
		local folder = workspace:WaitForChild("Fighters")
		rays.FilterDescendantsInstances = { folder }
		folder.ChildAdded:Connect(add)
		folder.ChildRemoved:Connect(function(model)
			remove(model :: Model)
		end)
		for _, model in folder:GetChildren() do
			task.spawn(add, model)
		end
	end)
	-- After the Animator and before physics: the last word on every joint
	RunService.PreSimulation:Connect(update)
end

return AnimationController
