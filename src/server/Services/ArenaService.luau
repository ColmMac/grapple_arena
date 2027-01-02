--!strict
--[[
	Everything the arena does by itself: ring-outs, launch pads, health pads, vents, bridges that break, platforms that fall, events.

	It is one state machine stepped every frame, with times written on the things they belong to and no threads, so a match can
	stop at any moment and nothing is left half done. The server only decides and switches collision; clients do all the moving
	and fading (ArenaController), told by ArenaFx.

	Left on the instances for clients: `Fallen` and `Cracked` on models that can fall, `Home` on moving platforms (where `Hit`
	was built), `Warning` on a vent that is about to erupt, `ReadyAt` on a health pad that recharges, and on Workspace `ArenaEvent` (id of the event, from its warning to
	its end), `Wind` (velocity while it blows), `WindDirection` (from the warning on) and `FlagIslands` (see extend).
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Shared = ReplicatedStorage.Shared
local ArenaConfig = require(Shared.ArenaConfig)
local ArenaMotion = require(Shared.Util.ArenaMotion)
local ArenaPlaces = require(Shared.Util.ArenaPlaces)
local GameConfig = require(Shared.GameConfig)
local Layout = require(Shared.ArenaLayout) :: any
local Net = require(Shared.Net)
local Place = require(Shared.Place)
local Types = require(Shared.Types)

local ArenaFallback = require(script.Parent.Parent.ArenaFallback)
local MapSetup = require(script.Parent.Parent.MapSetup)
local HealthPads = require(script.Parent.Parent.HealthPads)
local HookPoints = require(script.Parent.Parent.HookPoints)
local DamageService = require(script.Parent.DamageService)
local FighterService = require(script.Parent.FighterService)
local KnockbackService = require(script.Parent.KnockbackService)
local MovementService = require(script.Parent.MovementService)

local ArenaService = {}

local BODY = Vector3.new(4.5, 7, 4.5) -- room a person needs, with a margin for where they really are by now
local ALLOW_EVERY = 0.25 -- seconds between telling MovementService about wind and moving platforms

-- Something that can fall: a bridge plank, a high platform or a wedge of the core
type Piece = {
	model: Model,
	name: string,
	bridge: string?,
	health: number,
	cracked: boolean,
	shakeAt: number?, -- the warning starts
	fallAt: number?,
	backAt: number?,
	fallen: { [BasePart]: boolean }?, -- the parts that were solid; nil while it is standing
	changed: boolean, -- clients show it shaking, cracked or gone, so they have to hear when that is over
}
type Pad = {
	model: Model,
	name: string,
	position: Vector3,
	radius: number,
	target: Piece?,
	landing: Vector3,
	standing: { [number]: boolean },
}
type Vent = { model: Model, name: string, position: Vector3, radius: number, eruptAt: number, warned: boolean, hit: { [number]: boolean }? }
type HealthPad = { model: Model, name: string, position: Vector3, radius: number, readyAt: number }
type Mover = { hit: BasePart, motion: ArenaMotion.Mover, turn: CFrame, half: Vector3 }
type Running = { def: ArenaConfig.EventDef, info: Types.ArenaEventInfo }

local random = Random.new()
local normalGravity = 130
local pieces: { Piece } = {}
local planks: { Piece } = {}
local highs: { Piece } = {}
local core: { Piece } = {}
local pads: { Pad } = {}
local vents: { Vent } = {}
local healthPads: { HealthPad } = {}
local movers: { Mover } = {}
local padReadyAt: { [number]: number } = {}

local running = false
local endsAt: number? = nil -- of the match
local event: Running? = nil
local lastEvent: string? = nil
local nextEventAt: number? = nil
local moveClock, allowClock = 0, 0

local function now(): number
	return workspace:GetServerTimeNow()
end

-- One part of the arena failing must not stop the rest of it, nor fill the log sixty times a second
local complained: { [string]: number } = {}
local function try(what: string, job: (...any) -> (), ...: any)
	local ok, problem = pcall(job, ...)
	if not ok and os.clock() - (complained[what] or -math.huge) > 10 then
		complained[what] = os.clock()
		warn(`[Arena] {what} failed: {problem}`)
	end
end

-- Pieces that fall ----------------------------------------------------------------------------------------
local function tell(piece: Piece, state: string, at: number)
	piece.changed = state ~= "Restore"
	if piece.bridge then
		if state ~= "Shake" then
			Net.fireAll(
				"ArenaFx",
				{ k = "Plank", bridge = piece.bridge, plank = piece.name, state = if state == "Fall" then "Break" else state }
			)
		end
	else
		Net.fireAll("ArenaFx", { k = "Platform", name = piece.name, state = state, at = at })
	end
end

local function fall(piece: Piece, time: number)
	local solid: { [BasePart]: boolean } = {}
	for _, part in piece.model:GetDescendants() do
		if part:IsA("BasePart") and part.CanCollide then
			solid[part] = part.CanQuery
			part.CanCollide = false
			part.CanQuery = false -- it must not stop blades or cameras either
		end
	end
	piece.fallen = solid
	piece.shakeAt, piece.fallAt = nil, nil
	piece.model:SetAttribute("Fallen", true)
	tell(piece, "Fall", time)
end

local function restore(piece: Piece, time: number)
	for part, query in piece.fallen or {} :: { [BasePart]: boolean } do
		part.CanCollide = true
		part.CanQuery = query
	end
	piece.fallen, piece.shakeAt, piece.fallAt, piece.backAt = nil, nil, nil, nil
	piece.health, piece.cracked = ArenaConfig.Bridge.PlankHealth, false
	piece.model:SetAttribute("Fallen", nil)
	piece.model:SetAttribute("Cracked", nil)
	if piece.changed then
		tell(piece, "Restore", time)
	end
end

-- Would somebody be stuck inside it if it came back now?
local function blocked(piece: Piece, fighters: { Types.Fighter }): boolean
	for part in piece.fallen or {} :: { [BasePart]: boolean } do
		for _, fighter in fighters do
			if ArenaMotion.boxDistance(part.CFrame, part.Size + BODY, fighter.root.Position) == 0 then
				return true
			end
		end
	end
	return false
end

local function stepPieces(time: number, fighters: { Types.Fighter })
	for _, piece in pieces do
		if piece.shakeAt and time >= piece.shakeAt then
			piece.shakeAt = nil
			tell(piece, "Shake", piece.fallAt or time)
		end
		if piece.fallAt and time >= piece.fallAt then
			fall(piece, time)
		end
		if piece.backAt and time >= piece.backAt and not blocked(piece, fighters) then
			restore(piece, time)
		end
	end
end

-- Some things are only there in capture the flag, or only in the other modes
local function present(model: Model): boolean
	return model:IsDescendantOf(workspace)
end

local function standing(piece: Piece): boolean
	return piece.fallen == nil and piece.fallAt == nil and present(piece.model)
end

-- Damages bridge planks near a blow
function ArenaService.strike(position: Vector3, radius: number, damage: number)
	if not running or damage <= 0 then
		return
	end
	for _, plank in planks do
		local hit = plank.model.PrimaryPart
		if hit and standing(plank) and ArenaMotion.boxDistance(hit.CFrame, hit.Size, position) <= radius then
			plank.health -= damage
			if not plank.cracked and plank.health <= ArenaConfig.Bridge.PlankHealth * ArenaConfig.Bridge.CrackAt then
				plank.cracked = true
				plank.model:SetAttribute("Cracked", true)
				tell(plank, "Crack", now())
			end
			if plank.health <= 0 then
				plank.fallAt = now() + ArenaConfig.Bridge.FallDelay
				plank.backAt = now() + ArenaConfig.Bridge.FallDelay + ArenaConfig.Bridge.RestoreAfter
			end
		end
	end
end

-- Events ----------------------------------------------------------------------------------------------------
local COMPASS = { "south", "south-east", "east", "north-east", "north", "north-west", "west", "south-west" }

type Behaviour = {
	warn: ((def: ArenaConfig.EventDef, startsAt: number, stopsAt: number) -> string?)?,
	begin: (def: ArenaConfig.EventDef, startsAt: number, stopsAt: number) -> (),
	stop: (() -> ())?,
}
local behaviours: { [string]: Behaviour } = {
	LowGravity = {
		begin = function(def)
			workspace.Gravity = normalGravity * def.values.gravity
		end,
		stop = function()
			workspace.Gravity = normalGravity
		end,
	},
	DoubleImpact = {
		begin = function(def)
			DamageService.setKnockbackScale(def.values.knockback)
		end,
		stop = function()
			DamageService.setKnockbackScale(1)
		end,
	},
	WindSurge = {
		warn = function()
			-- one of eight directions, +Z being south
			local pick = random:NextInteger(1, 8)
			local angle = (pick - 1) * math.pi / 4
			workspace:SetAttribute("WindDirection", Vector3.new(math.sin(angle), 0, math.cos(angle)))
			return COMPASS[pick]
		end,
		begin = function(def)
			local direction = workspace:GetAttribute("WindDirection") :: Vector3?
			workspace:SetAttribute("Wind", (direction or Vector3.zAxis) * def.values.push)
		end,
		stop = function()
			workspace:SetAttribute("Wind", nil)
			workspace:SetAttribute("WindDirection", nil)
		end,
	},
	FallingPlatforms = {
		begin = function(def, startsAt, stopsAt)
			local order = table.clone(highs)
			random:Shuffle(order)
			for i, piece in order do
				piece.shakeAt = startsAt + (i - 1) * def.values.stagger
				piece.fallAt = startsAt + (i - 1) * def.values.stagger + def.values.shake
				piece.backAt = stopsAt
			end
		end,
	},
	CentralCollapse = {
		warn = function(def, startsAt, stopsAt)
			for i, piece in core do
				piece.shakeAt = now()
				piece.fallAt = startsAt + (i - 1) * def.values.stagger
				piece.backAt = stopsAt
			end
			return nil
		end,
		begin = function() end, -- they fall by themselves
	},
}

local function announce(info: Types.ArenaEventInfo)
	Net.fireAll("ArenaEvent", info)
end

function ArenaService.startEvent(id: string): boolean
	if event then
		return false
	end
	for _, def in ArenaConfig.Events.List do
		if def.id == id and behaviours[id] and not (Place.map().without or {})[id] then
			local startsAt = now() + def.warning
			local warn = behaviours[id].warn
			local direction = if warn then warn(def, startsAt, startsAt + def.duration) else nil
			local detail = string.gsub(def.detail, "{direction}", direction or "")
			local info: Types.ArenaEventInfo = { id = id, name = def.name, phase = "Warning", endsAt = startsAt, detail = detail }
			event = { def = def, info = info }
			lastEvent = id
			workspace:SetAttribute("ArenaEvent", id)
			announce(info)
			return true
		end
	end
	return false
end

local function stopEvent(time: number)
	local current = event
	if not current then
		return
	end
	event = nil
	workspace:SetAttribute("ArenaEvent", nil)
	local stop = behaviours[current.def.id].stop
	if stop then
		stop()
	end
	-- anything it was about to drop stays up, anything it dropped comes back as soon as there is room
	for _, piece in pieces do
		if not piece.bridge and (piece.fallAt or piece.fallen) then
			piece.shakeAt, piece.fallAt, piece.backAt = nil, nil, time
		end
	end
	announce({ id = current.def.id, name = current.def.name, phase = "Over", endsAt = time, detail = current.info.detail })
end

local forbidden: string? = nil

-- An event the running mode cannot do with. Nil: all are welcome.
function ArenaService.forbid(id: string?)
	forbidden = id
end

local function stepEvents(time: number)
	local current = event
	if current then
		if time >= current.info.endsAt then
			if current.info.phase == "Warning" then
				local stopsAt = current.info.endsAt + current.def.duration
				local startsAt = current.info.endsAt
				current.info =
					{ id = current.def.id, name = current.def.name, phase = "Active", endsAt = stopsAt, detail = current.info.detail }
				behaviours[current.def.id].begin(current.def, startsAt, stopsAt)
				announce(current.info)
			else
				stopEvent(time)
				nextEventAt = time + ArenaConfig.Events.Every
			end
		end
	elseif running and nextEventAt and time >= nextEventAt and ArenaConfig.Events.Enabled then
		local left = if endsAt then endsAt - time else math.huge
		local open = {}
		local without: { [string]: boolean } = Place.map().without or {}
		for _, each in ArenaConfig.Events.List do
			if each.id ~= forbidden and not without[each.id] then
				table.insert(open, each)
			end
		end
		local def = ArenaMotion.chooseEvent(open, lastEvent, left, ArenaConfig.Events.QuietAtEnd, random:NextNumber())
		nextEventAt = nil
		if def then
			ArenaService.startEvent(def.id)
		end
	end
end

function ArenaService.currentEvent(): Types.ArenaEventInfo?
	return if event then event.info else nil
end

-- Pads --------------------------------------------------------------------------------------------------------

-- If gravity is about to change: in how many seconds, and to what
local function gravityChange(time: number): (number?, number?)
	if event and event.def.id == "LowGravity" then
		local next = if event.info.phase == "Warning" then normalGravity * event.def.values.gravity else normalGravity
		return event.info.endsAt - time, next
	end
	return nil, nil
end

local function throw(pad: Pad, fighter: Types.Fighter, time: number)
	local gravity = workspace.Gravity
	local changeIn, nextGravity = gravityChange(time)
	local base = ArenaConfig.Pad.FlightTime
	local flight = ArenaMotion.flightTime(base, normalGravity, gravity)
	if changeIn and nextGravity and changeIn < flight then
		flight = math.max(flight, ArenaMotion.flightTime(base, normalGravity, nextGravity))
	end
	local from = fighter.root.Position
	-- the body's middle has to end as high above the platform as it is above the pad now
	local to = pad.landing + Vector3.new(0, from.Y - pad.position.Y, 0)
	local velocity = ArenaMotion.launch(from, to, gravity, flight, changeIn, nextGravity)
	padReadyAt[fighter.id] = time + ArenaConfig.Pad.Cooldown
	MovementService.allow(fighter, velocity.Magnitude + 10, flight + 0.5)
	KnockbackService.launch(fighter, velocity, 0)
	Net.fireAll("ArenaFx", { k = "Pad", pad = pad.name, id = fighter.id })
end

local function stepPads(time: number, fighters: { Types.Fighter })
	for _, pad in pads do
		-- never throw anybody at a platform that is not there
		local ready = pad.target ~= nil and standing(pad.target) and present(pad.model)
		for _, fighter in fighters do
			local offset = fighter.root.Position - pad.position
			local on = offset.X * offset.X + offset.Z * offset.Z <= pad.radius * pad.radius
				and offset.Y > 0
				and offset.Y <= ArenaConfig.Pad.Reach
				and not fighter.root.Anchored
			if not on then
				pad.standing[fighter.id] = nil
			elseif ready and not pad.standing[fighter.id] and time >= (padReadyAt[fighter.id] or 0) then
				pad.standing[fighter.id] = true
				throw(pad, fighter, time)
			end
		end
	end
end

-- Health pads ---------------------------------------------------------------------------------------------------
local function stepHealthPads(time: number, fighters: { Types.Fighter })
	local config = ArenaConfig.HealthPad
	for _, pad in healthPads do
		if time < pad.readyAt then
			continue
		end
		-- if two stand on it, it goes to the one who needs it more
		local neediest: Types.Fighter? = nil
		for _, fighter in fighters do
			local offset = fighter.root.Position - pad.position
			local health = fighter.humanoid.Health
			if
				fighter.alive
				and health > 0
				and health < fighter.humanoid.MaxHealth
				and offset.X * offset.X + offset.Z * offset.Z <= pad.radius * pad.radius
				and offset.Y > 0
				and offset.Y <= config.Reach
				and (neediest == nil or health < neediest.humanoid.Health)
			then
				neediest = fighter
			end
		end
		local amount = if neediest then DamageService.heal(neediest, config.Heal) else 0
		if neediest and amount > 0 then
			pad.readyAt = time + config.Recharge
			pad.model:SetAttribute("ReadyAt", pad.readyAt)
			Net.fireAll("ArenaFx", { k = "Heal", pad = pad.name, id = neediest.id, amount = amount })
		end
	end
end

-- The nearest health pad that is ready, on about the same level as this body. For bots.
function ArenaService.healthNear(position: Vector3, within: number): Vector3?
	local time = now()
	local best: Vector3?, nearest = nil, within
	for _, pad in healthPads do
		local offset = pad.position - position
		local distance = Vector3.new(offset.X, 0, offset.Z).Magnitude
		if time >= pad.readyAt and math.abs(offset.Y) < 8 and distance < nearest then
			best, nearest = pad.position, distance
		end
	end
	return best
end

-- Vents ---------------------------------------------------------------------------------------------------------
local function stepVents(time: number, fighters: { Types.Fighter })
	local config = ArenaConfig.Vent
	for _, vent in vents do
		if not vent.warned and time >= vent.eruptAt - config.Warning then
			vent.warned = true
			vent.model:SetAttribute("Warning", true)
			Net.fireAll("ArenaFx", { k = "Vent", vent = vent.name, state = "Warn", at = vent.eruptAt })
		end
		if time >= vent.eruptAt then
			if not vent.hit then
				vent.hit = {}
				vent.model:SetAttribute("Warning", nil)
				Net.fireAll("ArenaFx", { k = "Vent", vent = vent.name, state = "Erupt", at = vent.eruptAt })
			end
			local hit = vent.hit :: { [number]: boolean }
			for _, fighter in fighters do
				local offset = fighter.root.Position - vent.position
				local flat = Vector3.new(offset.X, 0, offset.Z)
				if not hit[fighter.id] and flat.Magnitude <= vent.radius and offset.Y > -1 and offset.Y <= config.Height then
					hit[fighter.id] = true
					local out = if flat.Magnitude > 0.1 then flat.Unit else Vector3.zero
					-- no attacker: DamageService gives the credit to whoever hit this fighter last
					DamageService.apply(fighter, {
						from = nil,
						amount = config.Damage,
						cause = "Hazard",
						-- no stun: they can steer at once, and nobody has to check that they really flew
						knockback = out * config.Push + Vector3.new(0, config.Lift, 0),
						point = vent.position,
					})
				end
			end
			if time >= vent.eruptAt + config.Active then
				vent.eruptAt += config.Every
				vent.warned, vent.hit = false, nil
			end
		end
	end
end

-- Ring-outs, wind, moving platforms --------------------------------------------------------------------------------
function ArenaService.isOutside(position: Vector3): boolean
	return ArenaMotion.outside(Layout.bounds, position)
end

local solidGround = RaycastParams.new()
solidGround.FilterType = Enum.RaycastFilterType.Exclude
solidGround.RespectCanCollide = true
local underfoot = RaycastParams.new()
underfoot.FilterType = Enum.RaycastFilterType.Exclude
underfoot.RespectCanCollide = true
local ignoredFolder: Instance? = nil -- what `underfoot` leaves out: handing it over costs more than the ray, so only when it changes
local OVER, UNDER = 4, 8 -- where that ray begins and ends, from the point that is asked about

-- Is there ground under this point that is going to stay there? `under`: what a ray straight down from it has hit already.
-- Bots ask this some two hundred times a second.
function ArenaService.isSafe(position: Vector3, under: RaycastResult?): boolean
	if under and under.Distance <= UNDER then
		local shaking = false
		for _, piece in pieces do
			if piece.fallAt then
				shaking = true
				break
			end
		end
		if not shaking then
			return true -- a second ray could only hit this ground or some above it, and nothing is about to fall
		end
	end
	local fightersFolder = workspace:FindFirstChild("Fighters")
	if fightersFolder ~= ignoredFolder then
		ignoredFolder = fightersFolder
		underfoot.FilterDescendantsInstances = if fightersFolder then { fightersFolder } else {}
	end
	local ground = workspace:Raycast(position + Vector3.new(0, OVER, 0), Vector3.new(0, -OVER - UNDER, 0), underfoot)
	if not ground then
		return false
	end
	for _, piece in pieces do
		if not standing(piece) and ground.Instance:IsDescendantOf(piece.model) then
			return false
		end
	end
	return true
end

local function stepRingOuts(fighters: { Types.Fighter })
	for _, fighter in fighters do
		if ArenaService.isOutside(fighter.root.Position) then
			try("a ring-out", DamageService.eliminate, fighter, "RingOut")
		end
	end
end

-- Players are pushed by their own device (ArenaController), bots here, by the same amount
local function stepWind(dt: number, fighters: { Types.Fighter })
	local wind = workspace:GetAttribute("Wind") :: Vector3?
	if not wind then
		return
	end
	for _, fighter in fighters do
		if not fighter.player and not fighter.root.Anchored then
			local airborne = fighter.humanoid.FloorMaterial == Enum.Material.Air
			local push = if airborne and event then wind.Unit * event.def.values.air else wind
			solidGround.FilterDescendantsInstances = { fighter.model.Parent or fighter.model }
			if not workspace:Raycast(fighter.root.Position, push.Unit * 2, solidGround) then
				fighter.root.CFrame += push * dt
			end
		end
	end
end

-- Only the part people stand on moves here. The visuals stay where they were built, and every client carries them along.
local function placeMover(mover: Mover, time: number)
	local position, velocity = ArenaMotion.sample(mover.motion, time)
	-- the layout gives the walking surface, a part is placed by its middle
	mover.hit.CFrame = CFrame.new(position - Vector3.new(0, mover.half.Y, 0)) * mover.turn
	mover.hit.AssemblyLinearVelocity = velocity
end

-- The speed check has to know when the arena itself is moving somebody
local function stepAllowance(time: number, fighters: { Types.Fighter })
	local wind = workspace:GetAttribute("Wind") :: Vector3?
	for _, fighter in fighters do
		if fighter.player then
			local extra = if wind and event then event.def.values.air else 0
			for _, mover in movers do
				local position, velocity = ArenaMotion.sample(mover.motion, time)
				local offset = fighter.root.Position - position
				if math.abs(offset.X) < mover.half.X + 4 and math.abs(offset.Z) < mover.half.Z + 4 and offset.Y > -2 and offset.Y < 16 then
					extra += velocity.Magnitude
				end
			end
			if extra > 0 then
				MovementService.allow(fighter, GameConfig.Movement.Sprint + extra, ALLOW_EVERY * 3)
			end
		end
	end
end

local function step(dt: number)
	local time = now()
	local fighters = FighterService.all()
	stepRingOuts(fighters)
	try("a launch pad", stepPads, time, fighters)
	try("a health pad", stepHealthPads, time, fighters)
	try("an event", stepEvents, time)
	try("a falling piece", stepPieces, time, fighters)
	try("the wind", stepWind, dt, fighters)
	if running then
		try("a vent", stepVents, time, fighters)
	end
	moveClock += dt
	if moveClock >= 1 / ArenaConfig.Mover.ServerRate then
		moveClock = 0
		for _, mover in movers do
			placeMover(mover, time)
		end
	end
	allowClock += dt
	if allowClock >= ALLOW_EVERY then
		allowClock = 0
		try("the speed allowance", stepAllowance, time, fighters)
	end
end

-- Match ----------------------------------------------------------------------------------------------------------------

-- Everything back in place: before each match
function ArenaService.reset()
	local time = now()
	stopEvent(time)
	workspace.Gravity = normalGravity
	workspace:SetAttribute("Wind", nil)
	workspace:SetAttribute("WindDirection", nil)
	DamageService.setKnockbackScale(1)
	for _, piece in pieces do
		restore(piece, time)
	end
	for _, pad in pads do
		table.clear(pad.standing)
	end
	table.clear(padReadyAt)
	for _, pad in healthPads do
		pad.readyAt = 0
		pad.model:SetAttribute("ReadyAt", nil)
	end
	lastEvent, nextEventAt = nil, nil
end

-- When the match ends, so that no event starts too late to finish
function ArenaService.setMatchEnd(time: number?)
	endsAt = time
end

-- Vents, events and breaking planks only work while a match runs. Pads and movers always do.
function ArenaService.setRunning(on: boolean)
	if running == on then
		return
	end
	running = on
	local time = now()
	if on then
		nextEventAt = time + ArenaConfig.Events.First
		for i, vent in vents do
			vent.eruptAt = time + ArenaConfig.Vent.First + (i - 1) * ArenaConfig.Vent.Every / #vents
			vent.warned, vent.hit = false, nil
		end
	else
		for _, vent in vents do
			vent.model:SetAttribute("Warning", nil)
		end
		nextEventAt, endsAt = nil, nil
		stopEvent(time)
	end
end

-- The islands of capture the flag -------------------------------------------------------------------------------------
-- They wait in ServerStorage.FlagIslands, laid out like the arena itself, and each thing in them goes into the folder of the
-- same name in workspace.Arena. What stands in their way waits in `aside` meanwhile. MeshStore may put meshes in place of parts
-- at any time, also in here, so parts of the scenery are looked up by name and never remembered.
local islands: Instance? = nil
local aside: Folder? = nil
local travellers: { { item: Instance, group: string } } = {}

local function find(root: Instance, ...: string): Instance?
	local found: Instance? = root
	for _, name in { ... } do
		found = found and found:FindFirstChild(name)
	end
	return found
end

local function clearAway(arena: Instance, keep: Instance)
	local function put(item: Instance?, group: string)
		if item then
			item.Parent = (keep :: any)[group]
		end
	end
	local without = Layout.flagIslands.without
	for _, name in without.perches or {} do
		put(find(arena, "Static", "Perches", name), "Perches")
		for i = 1, 4 do
			put(find(arena, "Collision", name .. i), "Collision")
		end
	end
	for _, name in without.pads or {} do
		put(find(arena, "Pads", name), "Pads")
	end
end

-- The arena with or without the islands of capture the flag. Between matches, while nobody is in it.
function ArenaService.extend(on: boolean)
	local from, keep = islands, aside
	if not from or not keep or not Layout.flagIslands or ArenaPlaces.extended() == on then
		return
	end
	local arena = (workspace :: any).Arena
	if on then
		clearAway(arena, keep)
	else
		for _, piece in pieces do
			if piece.fallen or piece.fallAt or piece.cracked then
				restore(piece, now())
			end
		end
		for group, home in { Perches = find(arena, "Static", "Perches"), Collision = arena.Collision, Pads = arena.Pads } do
			for _, item in (keep :: any)[group]:GetChildren() do
				item.Parent = home
			end
		end
	end
	for _, traveller in travellers do
		traveller.item.Parent = (if on then arena else from :: any)[traveller.group]
	end
	workspace:SetAttribute(ArenaPlaces.Attribute, on)
end

local function packIslands(found: Instance)
	islands = found
	for _, group in found:GetChildren() do
		for _, item in group:GetChildren() do
			table.insert(travellers, { item = item, group = group.Name })
		end
	end
	local folder = Instance.new("Folder")
	folder.Name = "ArenaAside"
	for _, name in { "Perches", "Collision", "Pads" } do
		local group = Instance.new("Folder")
		group.Name = name
		group.Parent = folder
	end
	folder.Parent = ServerStorage
	aside = folder
end

local function pieceOf(model: Instance, bridge: string?): Piece
	local piece: Piece = {
		model = model :: Model,
		name = model.Name,
		bridge = bridge,
		health = ArenaConfig.Bridge.PlankHealth,
		cracked = false,
		shakeAt = nil,
		fallAt = nil,
		backAt = nil,
		fallen = nil,
		changed = false,
	}
	table.insert(pieces, piece)
	return piece
end

-- Takes over the arena that is in Workspace now: everything in it that moves, falls or throws people
local function adopt()
	local arena = (workspace :: any).Arena
	for _, list in { pieces, planks, highs, core, pads, healthPads, vents, movers } :: { { any } } do
		table.clear(list)
	end
	-- the map itself, and what capture the flag adds to it
	local sources: { { root: any, places: any } } = { { root = arena, places = Layout } }
	if islands and Layout.flagIslands then
		table.insert(sources, { root = islands, places = Layout.flagIslands })
	end
	local byName: { [string]: Piece } = {}
	for _, place in Layout.elevated do
		byName[place.name] = pieceOf(arena.High[place.name])
		table.insert(highs, byName[place.name])
	end
	for i = 1, if Layout.centre.core then 8 else 0 do
		table.insert(core, pieceOf(arena.Core[`Core{i}`]))
	end
	for _, source in sources do
		for _, bridge in source.places.bridges do
			for i = 1, bridge.planks do
				table.insert(planks, pieceOf(source.root.Bridges[bridge.name][`Plank{i}`], bridge.name))
			end
		end
		for _, place in source.places.pads do
			local model = source.root.Pads[place.name]
			local target = byName[model:GetAttribute("Target") or place.target] or byName[place.target]
			local landing = Vector3.zero
			for _, high in Layout.elevated do
				if target and high.name == target.name then
					landing = ArenaMotion.vector(high.position)
				end
			end
			table.insert(pads, {
				model = model,
				name = place.name,
				position = ArenaMotion.vector(place.position),
				radius = place.radius,
				target = target,
				landing = landing,
				standing = {},
			})
		end
	end
	for _, place in Layout.healthPads or {} do
		table.insert(healthPads, {
			model = arena.HealthPads[place.name],
			name = place.name,
			position = ArenaMotion.vector(place.position),
			radius = place.radius,
			readyAt = 0,
		})
	end
	for _, place in Layout.vents do
		table.insert(vents, {
			model = arena.Vents[place.name],
			name = place.name,
			position = ArenaMotion.vector(place.position),
			radius = place.radius,
			eruptAt = math.huge,
			warned = false,
			hit = nil,
		})
	end
	for _, place in Layout.movers do
		local model = arena.Movers[place.name] :: Model
		local hit = model.PrimaryPart :: BasePart
		local home = model:GetAttribute("Home") :: CFrame? -- where the visuals were built around it, for clients
		if not home then
			home = hit.CFrame
			model:SetAttribute("Home", home)
		end
		table.insert(movers, {
			hit = hit,
			motion = ArenaMotion.mover(place),
			turn = (home :: CFrame).Rotation,
			half = Vector3.new(place.size[1], hit.Size.Y, place.size[3]) / 2,
		})
	end
end

-- Another map takes the place of this one. Only between matches, while nobody is in the arena.
function ArenaService.change(id: string)
	if id == Layout.id() then
		return
	end
	ArenaService.setRunning(false)
	ArenaService.reset()
	ArenaService.extend(false)
	MapSetup.swap(id)
	Layout.refresh() -- all who remember places of the old map look again
	adopt()
end

function ArenaService.init()
	normalGravity = workspace.Gravity
	for _, map in MapSetup.all() do
		local layout = Layout.of(map:GetAttribute("MapId"))
		ArenaFallback.ensure(map, layout)
		HealthPads.add(map, layout.healthPads or {})
		HookPoints.add(map, layout.hooks) -- last: clients take its folder as the sign that the map is complete
		if layout.flagIslands then
			local more = ArenaFallback.islands(layout)
			HookPoints.add(more, layout.flagIslands.hooks)
			packIslands(more)
		end
	end
	adopt()
	FighterService.Removed:Connect(function(fighter: Types.Fighter)
		padReadyAt[fighter.id] = nil
		for _, pad in pads do
			pad.standing[fighter.id] = nil
		end
	end)
end

function ArenaService.start()
	RunService.Heartbeat:Connect(step)
end

return ArenaService
