--!strict
--[[
	Everything that flashes, glows or leaves dust. It listens to what the server says happened (State.CombatFx, State.ArenaFx)
	and shows it; it decides nothing. What the effects are made of is in Effects/.

	The own swing is shown at once (swing(), called by CombatController); the server's message about it, which comes a little
	later, is then skipped.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AudioController = require(script.Parent.AudioController)
local Blades = require(script.Parent.Effects.Blades)
local Eliminations = require(script.Parent.Effects.Eliminations)
local Flight = require(script.Parent.Effects.Flight)
local Pieces = require(script.Parent.Effects.Pieces)
local Quality = require(script.Parent.Parent.Quality)
local Ropes = require(script.Parent.Effects.Ropes)
local Roster = require(script.Parent.Effects.Roster)
local SceneController = require(script.Parent.SceneController)
local State = require(script.Parent.Parent.State)
local Weather = require(script.Parent.Effects.Weather)

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.GameConfig)
local Types = require(Shared.Types)
local WeaponConfig = require(Shared.WeaponConfig)

local EffectsController = {}

local OUT_OF_SIGHT = 1500 -- studs: behind the menu the camera is in a city far from the arena
local FAR = 190 -- studs from the camera: small things further away are not made at all
local WHITE = Color3.new(1, 1, 1)
local GOLD = Color3.fromRGB(255, 226, 130)
local HEAL = Color3.fromRGB(80, 255, 140)
local GUARD = Color3.fromRGB(150, 205, 255)
local BROKEN = Color3.fromRGB(255, 120, 96)
local STEAM = Color3.fromRGB(255, 214, 150)
local FAST_LEAVE = 42 -- studs per second: whoever lets go of a rope this fast draws a ribbon behind
local FEET = Vector3.new(0, 2.8, 0)
local SLIDE_EVERY = 0.045 -- seconds between two puffs of dust in a slide
local SLIDE_HOT = 38 -- studs per second from which it throws sparks and draws a ribbon: more than a push from standing gives
local STRENGTH = { Light = 0, Heavy = 0.6, Charged = 0.85, Special = 1, Strike = 0.95, RopeMove = 1 }

local me = 0
local reduced = false
local eye = Vector3.zero
local predicted: { { attack: string, t0: number } } = {}
-- Fighters that leave afterimages for a while: Flashstep and dashes
type Wake = { entry: Roster.Entry, from: number, till: number, every: number, due: number, color: Color3 }
local wakes: { Wake } = {}
-- Whoever is sliding, and when the next puff of dust is due
local slides: { [number]: { entry: Roster.Entry, due: number } } = {}
-- Bodies on their way to invisible
type Vanishing = { model: Model, parts: { any }, from: number, seconds: number }
local vanishing: { Vanishing } = {}

local function near(position: Vector3): boolean
	return (position - eye).Magnitude < FAR
end

-- server time to os.clock
local function clock(serverTime: number): number
	return os.clock() + serverTime - workspace:GetServerTimeNow()
end

local function colorOf(weapon: any): Color3
	local def = weapon and WeaponConfig.Weapons[weapon :: any]
	return if def then def.color else WHITE
end

local function wake(entry: Roster.Entry, from: number, seconds: number, every: number, color: Color3)
	if not reduced then
		table.insert(wakes, { entry = entry, from = from, till = from + seconds, every = every, due = from, color = color })
	end
end

-- Whatever this fighter was doing is over
local function stop(entry: Roster.Entry)
	Blades.stop(entry)
	Pieces.calm(entry.root)
end

-- swings ------------------------------------------------------------------------------------------------------------------------
local function showSwing(id: number, info: any)
	AudioController.swing(id, info)
	local entry = Roster.get(id)
	if not entry then
		return
	end
	local def = if info.attack == "Special"
		then WeaponConfig.Weapons[info.weapon :: any].special
		else WeaponConfig.attack(info.weapon, info.attack, info.charge)
	local now = os.clock()
	local start = clock(info.t0)
	local cut = start + def.windup
	-- a hair early and late: the ribbon needs a frame to begin, and the last piece of the arc should not be missing
	Blades.stop(entry)
	Blades.cut(entry, cut - 0.03, cut + def.active + 0.02, STRENGTH[info.attack :: "Light"] or 0, reduced)
	local color = colorOf(info.weapon)
	if info.attack == "Strike" then
		wake(entry, math.max(now, start), def.windup + def.active, 0.07, color)
		return
	elseif info.attack ~= "Special" and info.attack ~= "RopeMove" then
		return
	end
	local special = def :: Types.SpecialDef
	if info.attack == "RopeMove" and not special.drag then
		-- Skyfall, Slipstream, Lance: a pop where it began and afterimages all the way
		Pieces.burst("Blink", entry.root.Position, color)
		wake(entry, math.max(now, start), def.windup + def.active, 0.055, color)
		if special.fall then
			Blades.heat(entry, start, cut, cut + def.active)
		end
	elseif special.dash then
		-- Flashstep: a pop where it started, afterimages along the way
		Pieces.burst("Blink", entry.root.Position, color)
		wake(entry, math.max(now, start), def.windup + special.dash.duration, 0.055, color)
	elseif def.motion == "Spin" then
		-- Cyclone: air dragged round by the blade, at two heights
		local way = if math.cos(info.angle) >= 0 then -1 else 1
		local turn = way * math.rad(def.arc) / def.active
		task.delay(math.max(0, cut - now), function()
			if entry.root.Parent and entry.model:GetAttribute("State") ~= "Stunned" then
				for i = 0, if reduced then 0 else 1 do
					Pieces.ring({
						at = CFrame.new(0, 0.6 - i * 2.4, 0),
						from = def.range * (0.86 - 0.22 * i),
						to = def.range,
						life = def.active + 0.12,
						width = 0.9 - 0.3 * i,
						color = color,
						spin = turn * (1 - 0.25 * i),
						follow = entry.root,
					})
				end
				Pieces.burst("DustHeavy", entry.root.Position - FEET)
			end
		end)
	else
		-- Groundbreaker, Executioner: the blade heats up while it is raised
		Blades.heat(entry, start, cut, cut + def.active)
	end
end

-- Trail and whoosh for a predicted swing
function EffectsController.swing(fighterId: number, info: any)
	if fighterId == me then
		table.insert(predicted, { attack = info.attack, t0 = info.t0 })
		if #predicted > 6 then
			table.remove(predicted, 1)
		end
	end
	showSwing(fighterId, info)
end

-- Was this swing of ours shown already?
local function foreseen(fx: any): boolean
	if fx.id ~= me then
		return false
	end
	for i, swing in predicted do
		if swing.attack == fx.attack and math.abs(swing.t0 - fx.t0) < 0.5 then
			table.remove(predicted, i)
			return true
		end
	end
	return false
end

-- what happened in a fight ------------------------------------------------------------------------------------------------------------
local function vanish(model: Model, after: number, seconds: number)
	local parts = {}
	for _, each in model:GetDescendants() do
		if each:IsA("BasePart") or each:IsA("Decal") then
			table.insert(parts, each)
		end
	end
	table.insert(vanishing, { model = model, parts = parts, from = os.clock() + after, seconds = seconds })
end

local COMBAT: { [string]: (fx: any) -> () } = {
	Swing = function(fx)
		if not foreseen(fx) then
			showSwing(fx.id, fx)
		end
	end,

	Charge = function(fx)
		local entry = Roster.get(fx.id)
		if entry then
			local start = clock(fx.t0)
			Blades.heat(
				entry,
				start + GameConfig.Fighter.ChargeStart,
				start + GameConfig.Fighter.ChargeFull,
				-- on a rope a blow can be held for as long as the rope lasts
				start + (if Ropes.has(fx.id) then GameConfig.Grapple.MaxTime else GameConfig.Fighter.ChargeMax + 0.3)
			)
		end
	end,

	Cancel = function(fx)
		local entry = Roster.get(fx.id)
		if entry then
			stop(entry)
		end
	end,

	Hit = function(fx)
		local entry = Roster.get(fx.to)
		if entry and fx.stun > 0 then
			stop(entry)
		end
		local mine = fx.from == me or fx.to == me
		if not near(fx.pos) then
			return
		end
		if fx.blocked then
			Pieces.burst("Blocked", fx.pos, GUARD, -fx.dir)
			if entry and not reduced and mine then
				Pieces.flash(entry.model, GUARD, 0.35, 0.12)
			end
			return
		end
		local color = colorOf(fx.weapon)
		local heavy = fx.attack ~= nil and fx.attack ~= "Light"
		Pieces.burst(if heavy then "HitHeavy" else "Hit", fx.pos, color, fx.dir, if mine then 1 else 0.7)
		if entry then
			if not reduced and (mine or heavy) then
				Pieces.flash(entry.model, WHITE, if heavy then 0.7 else 0.5, if heavy then 0.16 else 0.1)
			end
			if heavy or fx.stun > 0.4 then
				Flight.launched(entry, color, os.clock())
			else
				Flight.thrown(entry, os.clock())
			end
		end
	end,

	Parry = function(fx)
		local loser = Roster.get(fx.against)
		if loser then
			stop(loser)
		end
		Pieces.burst("Parry", fx.pos, GOLD)
		local winner = Roster.get(fx.by)
		if winner and not reduced then
			Pieces.flash(winner.model, GOLD, 0.5, 0.2)
		end
	end,

	GuardBreak = function(fx)
		Pieces.burst("GuardBreak", fx.pos, BROKEN)
		Pieces.shards(fx.pos, 12, { GUARD, WHITE }, 0.9, 24, 0.8)
	end,

	Dash = function(fx)
		local entry = Roster.get(fx.id)
		if not entry or not near(entry.root.Position) then
			return
		end
		local color = colorOf(entry.model:GetAttribute("Weapon"))
		local back = if fx.dir.Magnitude > 0.1 then -fx.dir else entry.root.CFrame.LookVector * -1
		Pieces.burst("DashLines", entry.root.Position + back * 1.5, color, back)
		if entry.humanoid.FloorMaterial ~= Enum.Material.Air then
			Pieces.burst("Dust", entry.root.Position - FEET, nil, (back + Vector3.new(0, 0.5, 0)))
		end
		wake(entry, os.clock(), GameConfig.Movement.DashTime, 0.09, color)
	end,

	Slide = function(fx)
		local entry = Roster.get(fx.id)
		if not fx.on or not entry then
			slides[fx.id] = nil
			return
		end
		slides[fx.id] = { entry = entry, due = 0 }
		local velocity = entry.root.AssemblyLinearVelocity
		if near(entry.root.Position) and velocity.Magnitude > 1 then
			local back = -velocity.Unit
			Pieces.burst("Dust", entry.root.Position - FEET, nil, back + Vector3.new(0, 0.6, 0))
			Pieces.burst("DashLines", entry.root.Position - FEET * 0.5, colorOf(entry.model:GetAttribute("Weapon")), back)
		end
	end,

	AirJump = function(fx)
		local entry = Roster.get(fx.id)
		if not entry then
			return
		end
		Flight.thrown(entry, os.clock()) -- its sound is not that of a jump from the ground
		if not near(entry.root.Position) then
			return
		end
		local color = colorOf(entry.model:GetAttribute("Weapon"))
		local feet = entry.root.Position - FEET
		Pieces.burst("AirJump", feet, color, -Vector3.yAxis)
		Pieces.ring({
			at = CFrame.new(feet),
			from = 0.8,
			to = 5,
			life = 0.36,
			width = 0.9,
			color = WHITE:Lerp(color, 0.35),
			drift = Vector3.new(0, -1.2, 0),
		})
		if not reduced then
			-- a second, smaller one further down: air that is pushed away
			Pieces.ring({
				at = CFrame.new(feet),
				from = 0.4,
				to = 2.8,
				life = 0.44,
				width = 0.6,
				color = color,
				drift = Vector3.new(0, -3.6, 0),
			})
		end
		wake(entry, os.clock(), 0.2, 0.09, color)
	end,

	Grapple = function(fx)
		local entry = Roster.get(fx.id)
		if entry and typeof(fx.part) == "Instance" then -- a part this client does not have arrives as nil
			Ropes.show(entry, fx.part, fx.at, colorOf(entry.model:GetAttribute("Weapon")), fx.seconds)
		end
	end,

	Hooked = function(fx)
		if fx.how == "Blocked" and near(fx.pos) then
			Pieces.burst("Blocked", fx.pos, GUARD)
		end
	end,

	GrappleEnd = function(fx)
		Ropes.hide(fx.id)
		local entry = Roster.get(fx.id)
		if entry and not fx.refused and entry.root.AssemblyLinearVelocity.Magnitude > FAST_LEAVE then
			Flight.launched(entry, colorOf(entry.model:GetAttribute("Weapon")), os.clock())
		end
	end,

	Shock = function(fx)
		local color = colorOf(fx.weapon)
		local floor = CFrame.new(fx.pos + Vector3.new(0, 0.35, 0))
		-- the ring ends where the shock ends: what you see is what you have to jump over
		Pieces.ring({ at = floor, from = 1.5, to = fx.radius, life = 0.42, width = 1.6, color = color })
		if not reduced then
			Pieces.ring({ at = floor, from = 0.5, to = fx.radius * 0.7, life = 0.34, width = 0.7, color = WHITE })
		end
		if near(fx.pos) then
			Pieces.burst("Slam", fx.pos, color, nil, math.clamp(fx.radius / 16, 0.5, 1))
			Pieces.shards(fx.pos, if fx.radius > 12 then 12 else 7, { Color3.fromRGB(150, 138, 132), color }, 1.1, 26, 0.9)
		end
	end,

	Elim = function(fx)
		local entry = Roster.get(fx.victim)
		local killer = Roster.get(fx.killer)
		local color = colorOf(if killer then killer.model:GetAttribute("Weapon") else nil)
		if fx.cause == "RingOut" then
			-- below the arena nobody would see it: a column of light tells everybody
			Pieces.column(fx.pos, 95, 7, color, 0.9)
		else
			Pieces.column(fx.pos - FEET, 26, 4, color, 0.45)
		end
		local gone = Eliminations.play(fx.effect, fx.pos, color)
		Ropes.hide(fx.victim)
		if entry then
			stop(entry)
			vanish(entry.model, gone, 0.35)
		end
	end,

	Spawn = function(fx)
		local entry = Roster.get(fx.id)
		local color = colorOf(if entry then entry.model:GetAttribute("Weapon") else nil)
		Pieces.column(fx.pos - FEET, 34, 5, color, 0.7)
		Pieces.burst("Spawn", fx.pos - FEET, color)
	end,
}

-- the arena -------------------------------------------------------------------------------------------------------------------------------
local function find(group: string, name: string): Model?
	local arena = workspace:FindFirstChild("Arena")
	local folder = arena and arena:FindFirstChild(group)
	local model = folder and folder:FindFirstChild(name)
	return if model and model:IsA("Model") then model else nil
end
local function hitPart(model: Model?): BasePart?
	return model and model.PrimaryPart
end
local function topOf(part: BasePart): Vector3
	return part.Position + Vector3.new(0, part.Size.Y / 2 + 0.2, 0)
end

local ARENA: { [string]: (fx: any) -> () } = {
	Heal = function(fx)
		local pad = hitPart(find("HealthPads", fx.pad))
		if pad and near(pad.Position) then
			local top = topOf(pad)
			Pieces.burst("Heal", top, HEAL)
			Pieces.column(top, 12, pad.Size.Z * 0.7, HEAL, 0.5)
		end
		local entry = Roster.get(fx.id)
		if entry then
			Pieces.flash(entry.model, HEAL, 0.6, 0.45)
		end
	end,

	Pad = function(fx)
		local pad = hitPart(find("Pads", fx.pad))
		if pad then
			Pieces.burst("Pad", topOf(pad), GOLD)
		end
		local entry = Roster.get(fx.id)
		if entry then
			Flight.launched(entry, GOLD, os.clock())
		end
	end,

	Plank = function(fx)
		local bridge = find("Bridges", fx.bridge)
		local plank: Instance? = bridge and bridge:FindFirstChild(fx.plank)
		if not bridge then
			local arena = workspace:FindFirstChild("Arena")
			local bridges = arena and arena:FindFirstChild("Bridges")
			local folder = bridges and bridges:FindFirstChild(fx.bridge)
			plank = folder and folder:FindFirstChild(fx.plank)
		end
		if not plank or not plank:IsA("Model") then
			return
		end
		local position = plank:GetPivot().Position
		if not near(position) then
			return
		end
		if fx.state == "Break" then
			Pieces.burst("Splinters", position)
			Pieces.shards(position, 7, { Color3.fromRGB(178, 130, 82), Color3.fromRGB(122, 84, 52) }, 1.3, 16, 1)
		elseif fx.state == "Crack" then
			Pieces.burst("Splinters", position, nil, nil, 0.4)
		else
			Pieces.burst("Dust", position, nil, nil, 0.6)
		end
	end,

	Vent = function(fx)
		local vent = hitPart(find("Vents", fx.vent))
		if not vent then
			return
		end
		local top = topOf(vent)
		if fx.state == "Erupt" then
			Pieces.burst("Eruption", top, STEAM)
			Pieces.column(top, 34, 6, STEAM, 0.7)
			return
		end
		-- a ring that closes in on the vent and is gone when it erupts: a clock everybody can read
		local left = math.clamp(fx.at - workspace:GetServerTimeNow(), 0.3, 4)
		local reach = math.max(vent.Size.X, vent.Size.Z) / 2 + 3
		Pieces.ring({ at = CFrame.new(top), from = reach, to = 0.8, life = left, width = 0.8, color = STEAM })
		for i = 0, 3 do
			task.delay(i * left / 4, function()
				Pieces.burst("Steam", top, nil, nil, 1 + i * 0.4)
			end)
		end
	end,

	Platform = function(fx)
		local model = find("High", fx.name) or find("Core", fx.name)
		local part = hitPart(model)
		if not part then
			return
		end
		local under = part.Position - Vector3.new(0, part.Size.Y / 2, 0)
		if fx.state == "Shake" then
			Pieces.burst("Rubble", under, nil, -Vector3.yAxis)
		elseif fx.state == "Fall" then
			Pieces.burst("DustHeavy", part.Position)
			Pieces.shards(under, 10, { Color3.fromRGB(150, 138, 132), Color3.fromRGB(104, 96, 100) }, 1.8, 14, 1.2)
		else
			Pieces.burst("Spawn", topOf(part), GOLD)
		end
	end,
}

-- every frame ---------------------------------------------------------------------------------------------------------------------------------
local function stepWakes(now: number)
	for i = #wakes, 1, -1 do
		local w = wakes[i]
		if now >= w.till or w.entry.model.Parent == nil then
			table.remove(wakes, i)
		elseif now >= w.due then
			w.due = now + w.every
			Pieces.ghost(w.entry.model, w.color, 0.3, 0.45)
		end
	end
end

local function stepSlides(now: number)
	for id, slide in slides do
		local root = slide.entry.root
		if slide.entry.model.Parent == nil or root.Parent == nil or slide.entry.humanoid.Health <= 0 then
			slides[id] = nil
			AudioController.release(`Slide{id}`)
			continue
		end
		local velocity = root.AssemblyLinearVelocity
		local speed = velocity.Magnitude
		if now < slide.due or speed < 6 then
			continue
		end
		slide.due = now + SLIDE_EVERY * (if reduced then 2 else 1)
		-- faster sounds higher
		AudioController.tune(`Slide{id}`, 0.8 + math.min(speed, 100) / 160)
		if not near(root.Position) then
			continue
		end
		local back = -velocity / speed
		local heel = root.Position - FEET - back * 1.2
		Pieces.burst("SlideDust", heel, nil, back + Vector3.new(0, 0.45, 0), math.clamp(speed / 40, 0.5, 2))
		if speed > SLIDE_HOT then
			local color = colorOf(slide.entry.model:GetAttribute("Weapon"))
			Flight.ribbon(slide.entry, color, now)
			if not reduced then
				Pieces.burst("SlideSparks", heel, color, back + Vector3.new(0, 0.3, 0))
			end
		end
	end
end

local function stepVanishing(now: number)
	for i = #vanishing, 1, -1 do
		local v = vanishing[i]
		if v.model.Parent == nil then
			table.remove(vanishing, i)
		elseif now >= v.from then
			local t = math.min(1, (now - v.from) / v.seconds)
			for _, part in v.parts do
				part.LocalTransparencyModifier = t
			end
			if t >= 1 then
				table.remove(vanishing, i)
			end
		end
	end
end

local sinceLook = 0
local function step(dt: number)
	local now = os.clock()
	local camera = workspace.CurrentCamera
	if camera then
		eye = camera.CFrame.Position
	end
	sinceLook += dt
	local look = sinceLook > 0.1
	if look then
		sinceLook = 0
		Roster.refresh()
	end
	for _, entry in Roster.all() do
		if (entry.root.Position - eye).Magnitude > OUT_OF_SIGHT then
			continue
		end
		Flight.step(entry, now)
		Blades.step(entry, now, reduced)
		if look and entry.model:GetAttribute("Protected") == true then
			Pieces.bubble(entry.root, if entry.id == me then GOLD else GUARD)
		end
	end
	Ropes.step(now)
	stepWakes(now)
	stepSlides(now)
	stepVanishing(now)
	Weather.step(dt, reduced)
	Pieces.step(dt)
end

function EffectsController.init()
	me = Players.LocalPlayer.UserId
	Pieces.init()
	Flight.happened = function(what: string, entry: Roster.Entry, feet: Vector3)
		-- steps of others are quiet, or six fighters would sound like sixty
		AudioController.playAt(what, feet, if entry.id == me then 1 elseif what == "HardLand" then 0.8 else 0.45)
	end
	State.on("Settings", function(settings)
		reduced = Quality.lean(settings)
		Pieces.amount = if reduced then 0.35 else 1
	end)
	State.CombatFx:Connect(function(fx)
		local react = COMBAT[fx.k]
		if react then
			react(fx)
		end
	end)
	State.ArenaFx:Connect(function(fx)
		local react = ARENA[fx.k]
		if react then
			react(fx)
		end
	end)
	-- only for those in the match: over the menu it would blow through the city
	local function weather()
		local info = State.get("ArenaEvent")
		Weather.set(if info and info.phase == "Active" and SceneController.playing() then info.id else nil, reduced)
	end
	State.on("ArenaEvent", weather)
	State.on("Match", weather)
end

function EffectsController.start()
	RunService.PreRender:Connect(step)
end

return EffectsController
