--!strict
--[[
	Stand-ins for missing people. A bot is a normal fighter without a player: it asks CombatService for the same attacks, blocks
	and dashes, under the same rules. Its brain runs about nine times a second, each bot at its own moment, and looks no further
	than a person could: it reacts late, misses a little, and does not see through anybody's plans.

	Everything on foot is here. The grapple hook, and the flight, the strikes and the slides that come of it, are in BotPilot, which
	is asked first; BotFlight then moves the body.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ArenaConfig = require(ReplicatedStorage.Shared.ArenaConfig)
local ArenaPlaces = require(ReplicatedStorage.Shared.Util.ArenaPlaces)
local BotFlight = require(script.Parent.Parent.BotFlight)
local BotPilot = require(script.Parent.Parent.BotPilot)
local CombatRules = require(ReplicatedStorage.Shared.Util.CombatRules)
local CombatService = require(script.Parent.CombatService)
local DamageService = require(script.Parent.DamageService)
local FighterService = require(script.Parent.FighterService)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local GrappleService = require(script.Parent.GrappleService)
local HitboxService = require(script.Parent.HitboxService)
local KnockbackService = require(script.Parent.KnockbackService)
local ModeService = require(script.Parent.ModeService)
local TutorialConfig = require(ReplicatedStorage.Shared.TutorialConfig)
local StreetMap = require(ReplicatedStorage.Shared.Util.StreetMap)
local Swing = require(ReplicatedStorage.Shared.Util.Swing)
local Types = require(ReplicatedStorage.Shared.Types)
local WeaponConfig = require(ReplicatedStorage.Shared.WeaponConfig)
local Usernames = require(script.Parent.Parent.Usernames)
local Layout = require(ReplicatedStorage.Shared.ArenaLayout) :: any

type Fighter = Types.Fighter
type Skill = BotPilot.Skill

local MOVEMENT, SKILLS = GameConfig.Movement, GameConfig.Bots.Skills :: { Skill }
local THINK = 0.11 -- seconds between two thoughts
local THINK_FAST = 0.045 -- at the speed of a rope
local LOOK_AHEAD = 4.5 -- studs of ground a bot wants to see before it steps
local STEP_DOWN = 9 -- a drop deeper than this counts as an edge
local TURNS = { 0, 0.6, -0.6, 1.2, -1.2, 1.9, -1.9, math.pi } -- ways round a hole, nearest first

-- How each weapon wants to be fought with. A dagger bot that stands and trades blows like a greatsword only loses.
type Style = {
	stand: number, -- where it likes to be between the near and the far end of its reach, 0 to 1
	strings: { number }, -- light attacks in a row before it steps back; one of these at random
	rest: number, -- seconds it then keeps out of reach, about
	heavy: number, -- chance of a heavy attack instead of a string
	dashIn: number, -- chance per thought to dash at somebody who is just out of reach
	dashOut: number, -- chance to dash away at the end of a string
	dodge: number, -- chance to dash out of the way of a swing
}
local STYLES: { [string]: Style } = {
	Greatsword = { stand = 0.75, strings = { 1, 1, 2 }, rest = 1.4, heavy = 0.3, dashIn = 0.03, dashOut = 0.1, dodge = 0.14 },
	DualDaggers = { stand = 0.6, strings = { 2, 3, 3 }, rest = 1.05, heavy = 0.12, dashIn = 0.3, dashOut = 0.7, dodge = 0.36 },
	Spear = { stand = 0.85, strings = { 1, 2, 2 }, rest = 1.45, heavy = 0.2, dashIn = 0.02, dashOut = 0.2, dodge = 0.16 },
	BattleAxe = { stand = 0.7, strings = { 1, 2, 3 }, rest = 1.05, heavy = 0.28, dashIn = 0.12, dashOut = 0.1, dodge = 0.14 },
}
local GUARD_UP = 0.8 -- times a bot's `block`: chance per thought to raise the guard while waiting within reach
local LURE = 0.3 -- times aggression: chance to step back from a swing that can be outrun, and to answer into its recovery
local PATIENCE = 4 -- seconds to look for a way over a gap with the hook
local PLAYFUL = 0.035 -- chance per thought to jump while circling, as people do
local OPENING = 5 -- seconds at the start of a duel round in which bots come over the bridge: a swing straight across often ends in the drop
local HOP = 0.3 -- seconds before a shock ring that a jump over it has to begin
local MAX_HUNTERS = 2 -- bots that may be after the same fighter at a time
local NEWCOMER = 8 -- seconds after spawning in which only one of them may be after a person
local DASH = MOVEMENT.DashSpeed * MOVEMENT.DashTime -- studs

-- Dressed like people who have just made their account: a skin, a shirt and trousers in plain colours
local SKINS = {
	Color3.fromRGB(255, 204, 153),
	Color3.fromRGB(234, 184, 146),
	Color3.fromRGB(204, 142, 105),
	Color3.fromRGB(160, 95, 53),
	Color3.fromRGB(124, 92, 70),
	Color3.fromRGB(86, 66, 54),
}
local SHIRTS = {
	Color3.fromRGB(196, 40, 28),
	Color3.fromRGB(13, 105, 172),
	Color3.fromRGB(75, 151, 75),
	Color3.fromRGB(245, 205, 48),
	Color3.fromRGB(107, 50, 124),
	Color3.fromRGB(18, 160, 160),
	Color3.fromRGB(218, 133, 65),
	Color3.fromRGB(232, 120, 170),
	Color3.fromRGB(242, 243, 243),
	Color3.fromRGB(40, 42, 48),
}
local TROUSERS = {
	Color3.fromRGB(27, 42, 53),
	Color3.fromRGB(44, 66, 112),
	Color3.fromRGB(99, 95, 98),
	Color3.fromRGB(105, 64, 40),
	Color3.fromRGB(40, 90, 48),
	Color3.fromRGB(20, 20, 24),
}

type Brain = {
	fighter: Fighter,
	mind: BotPilot.Mind,
	skill: Skill,
	face: AlignOrientation?,
	nextThought: number,
	target: Fighter?,
	retargetAt: number,
	attackAt: number, -- not before this
	string: number, -- light attacks left in this string
	restUntil: number, -- keeps out of reach until then, unless somebody leaves themselves open
	leaveAt: number?, -- dashes away then
	hopAt: number?, -- jumps over a shock ring then
	alarmAt: number?, -- has seen that the ground under it will go, and moves then
	releaseAt: number?, -- lets a held heavy attack go
	blockAt: number?,
	blockUntil: number,
	guardFrom: Fighter?,
	dodgeAt: number?,
	backUntil: number, -- steps out of a swing until then, and answers it
	airJumpAt: number?,
	side: number, -- which way it circles, 1 or -1
	sideUntil: number,
	moveScale: number, -- of its current attack
	lastPlace: Vector3,
	stuckSince: number?,
	blockedSince: number?, -- there is no way on foot to the target
	runningSince: number?,
	leapUntil: number, -- on the way down from a high platform to the one in the middle
	shunned: { [number]: number }, -- fighters it could not get to, and until when to leave them alone
}

local BotService = {}

local brains: { [Fighter]: Brain } = {}
local arrivedAt: { [Fighter]: number } = {}
local rng = Random.new()
local nextId = -1
local lesson: TutorialConfig.Lesson? = nil -- in the tutorial: what bots are there for
local template: Model?
local templateReady = false

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function unit(v: Vector3): Vector3
	return if v.Magnitude > 1e-3 then v.Unit else Vector3.zero
end

local function turned(way: Vector3, by: number): Vector3
	local c, s = math.cos(by), math.sin(by)
	return Vector3.new(way.X * c + way.Z * s, 0, way.Z * c - way.X * s)
end

-- Where things are --------------------------------------------------------------------------------
type Zone = { name: string, kind: "Centre" | "Outer" | "High", centre: Vector3, apothem: number }
-- From the edge of one island to the edge of another. `from` and `to` are measured from `at` along `way`.
type Bridge = { at: Vector3, way: Vector3, from: number, to: number, width: number, inner: string, outer: string }

local function vector(list: { number }): Vector3
	return Vector3.new(list[1], list[2], list[3])
end

local zones: { Zone } = {}
local bridges: { Bridge } = {}
local pads: { { position: Vector3, target: string } } = {}
local roads: { [string]: { [string]: number } } = {} -- studs from island to island over the bridges
local streets: StreetMap.Map? = nil
local vents: { { name: string, position: Vector3, radius: number } } = {}

ArenaPlaces.watch(function()
	table.clear(zones)
	table.clear(bridges)
	table.clear(pads)
	table.clear(roads)
	table.clear(vents)
	streets = if Layout.streets then StreetMap.new(Layout.streets) else nil
	for _, vent in Layout.vents or {} do
		table.insert(vents, { name = vent.name, position = vector(vent.position), radius = vent.radius + 2.5 })
	end
	table.insert(
		zones,
		{ name = Layout.centre.name, kind = "Centre", centre = vector(Layout.centre.position), apothem = Layout.centre.apothem }
	)
	for _, platform in ArenaPlaces.list("outer") do
		table.insert(zones, { name = platform.name, kind = "Outer", centre = vector(platform.position), apothem = platform.apothem })
	end
	for _, zone in zones do
		roads[zone.name] = { [zone.name] = 0 }
	end
	for _, platform in ArenaPlaces.list("elevated") do
		table.insert(zones, { name = platform.name, kind = "High", centre = vector(platform.position), apothem = platform.apothem })
	end
	for _, bridge in ArenaPlaces.list("bridges") do
		local angle = math.rad(bridge.angle)
		local way = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local inner, outer = bridge.inner or Layout.centre.name, bridge.outer or ""
		for _, platform in Layout.outer do
			if not bridge.outer and platform.angle == bridge.angle then
				outer = platform.name
			end
		end
		table.insert(bridges, {
			at = ArenaPlaces.origin(bridge),
			way = way,
			from = bridge.from,
			to = bridge.to,
			width = bridge.width,
			inner = inner,
			outer = outer,
		})
		if roads[inner] and roads[outer] then
			local length = bridge.to - bridge.from + 45 -- and the way over an island
			roads[inner][outer], roads[outer][inner] = length, length
		end
	end
	for by, first in roads do
		for _, row in roads do
			for goal, rest in first do
				if row[by] and row[by] + rest < (row[goal] or math.huge) then
					row[goal] = row[by] + rest
				end
			end
		end
	end
	for _, pad in ArenaPlaces.list("pads") do
		table.insert(pads, { position = vector(pad.position), target = pad.target })
	end
end)

-- Distance to the nearest side of an octagonal platform (negative outside), and which way that side is
local function edgeOf(zone: Zone, position: Vector3): (number, Vector3)
	local offset = flat(position - zone.centre)
	local furthest, way = -math.huge, Vector3.xAxis
	for i = 0, 7 do
		local normal = Vector3.new(math.cos(i * math.pi / 4), 0, math.sin(i * math.pi / 4))
		local along = offset:Dot(normal)
		if along > furthest then
			furthest, way = along, normal
		end
	end
	return zone.apothem - furthest, way
end

local function zoneAt(position: Vector3): Zone?
	for _, zone in zones do
		local height = position.Y - zone.centre.Y
		if height > -4 and height < 16 and edgeOf(zone, position) > -1 then
			return zone
		end
	end
	return nil
end

local OVER_STREET = 7 -- studs above the street from which on somebody in a city stands on something

-- The small rocks round the arena. The way off them is the hook, or a long jump.
local function marooned(position: Vector3): boolean
	if streets then
		return position.Y - CombatRules.Feet > Layout.top + OVER_STREET -- on a roof: the same way off
	end
	for _, perch in ArenaPlaces.list("perches") do
		local offset = position - vector(perch.position)
		if offset.Y > 0 and offset.Y < 6 and flat(offset).Magnitude < perch.apothem * 1.1 then
			return true
		end
	end
	return false
end

local function bridgeAt(position: Vector3): Bridge?
	for _, bridge in bridges do
		local offset = flat(position) - bridge.at
		local along = offset:Dot(bridge.way)
		local across = (offset - bridge.way * along).Magnitude
		if along > bridge.from - 2 and along < bridge.to + 2 and across < bridge.width / 2 + 1 then
			return bridge
		end
	end
	return nil
end

local function nearestZone(position: Vector3): Zone
	local best, distance = zones[1], math.huge
	for _, zone in zones do
		local away = -edgeOf(zone, position)
		if position.Y - 3 < zone.centre.Y - 1 then
			away += 1000 -- already below it: nobody gets back up
		end
		if away < distance then
			best, distance = zone, away
		end
	end
	return best
end

-- A point `inside` studs onto the island at one end of a bridge
local function mouth(bridge: Bridge, atOuter: boolean, inside: number): Vector3
	return bridge.at + bridge.way * (if atOuter then bridge.to + inside else bridge.from - inside)
end

-- Studs over the bridges from an island to the nearest of these
local function road(from: string, goals: { string }): number
	local shortest = math.huge
	for _, goal in goals do
		shortest = math.min(shortest, roads[from] and roads[from][goal] or math.huge)
	end
	return shortest
end

-- The next point to walk to on the way from one place to another. Bridges are the only roads.
local function waypoint(from: Vector3, to: Vector3): Vector3
	local here, there = zoneAt(from), zoneAt(to)
	if streets and not (here and here.kind == "High") then
		local goal = to
		for _, pad in if there and there.kind == "High" then pads else {} do
			if pad.target == (there :: Zone).name then
				goal = if flat(pad.position - from).Magnitude < flat(goal - from).Magnitude or goal == to then pad.position else goal
			end
		end
		return StreetMap.toward(streets, from, goal) or goal
	end
	if here and here == there then
		return to
	end
	if here and here.kind == "High" then
		return Vector3.new(0, from.Y, 0) -- down the inner side, onto the centre
	end
	if there and there.kind == "High" and here then
		for _, pad in pads do
			if pad.target == there.name and zoneAt(pad.position + Vector3.new(0, 3, 0)) == here then
				return pad.position
			end
		end
	end
	local onBridge = if here then nil else bridgeAt(from)
	local target = bridgeAt(to)
	if here and not there and not target and nearestZone(to) == here then
		return to -- on a rock out there: as near as the ground goes, the rest is for the hook
	end
	if onBridge and onBridge == target then
		return to
	end
	local goals: { string } = if there and there.kind ~= "High" then { there.name } elseif target then { target.inner, target.outer } else {}
	if #goals == 0 then
		if here and here.kind == "Centre" then
			return to
		end
		goals = { zones[1].name } -- from the middle everything can be reached
	end
	if onBridge then
		local inwards = flat(from - mouth(onBridge, false, 5)).Magnitude + road(onBridge.inner, goals)
		local outwards = flat(from - mouth(onBridge, true, 5)).Magnitude + road(onBridge.outer, goals)
		return mouth(onBridge, outwards < inwards, 5)
	end
	if here then
		local best: Bridge?, shortest = nil, math.huge
		for _, bridge in bridges do
			if bridge.inner == here.name or bridge.outer == here.name then
				local atOuter = bridge.outer == here.name
				local length = if bridge == target
					then 0 -- whoever it is about stands on this one
					else flat(from - mouth(bridge, atOuter, 3)).Magnitude + road(if atOuter then bridge.inner else bridge.outer, goals)
				if length < shortest then
					best, shortest = bridge, length
				end
			end
		end
		if not best then
			return to
		end
		local atOuter = best.outer == here.name
		local offset = flat(from) - best.at
		if (offset - best.way * offset:Dot(best.way)).Magnitude > 2.5 then
			return mouth(best, atOuter, 3) -- line up with the bridge first
		end
		return mouth(best, not atOuter, 5)
	end
	return nearestZone(from).centre
end

-- Can one walk to the other over ground they both see? On the islands: they stand on the same one.
local function together(a: Vector3, b: Vector3): boolean
	if not streets then
		return zoneAt(a) == zoneAt(b)
	end
	return math.abs(a.Y - b.Y) < OVER_STREET and HitboxService.reaches(a, b) and HitboxService.ground((a + b) / 2, STEP_DOWN) ~= nil
end

-- Ground that will not stay ---------------------------------------------------------------------------
-- The arena takes parts of itself away and spits fire. Bots know what a person can see: cracks, shaking, glowing vents, the
-- announcement. All of it is optional, so that they also work on an arena without any of these things.
local arena: any = nil -- ArenaService, once init has run
local CORE_ROOM = 2.5

local function coreRadius(): number
	return (Layout.centre.core or 0) + CORE_ROOM
end

local function collapsing(): boolean
	return workspace:GetAttribute("ArenaEvent") == "CentralCollapse"
end

-- Will this place throw people up or drop them in a moment? Says nothing about places that have never had ground.
local function doomed(position: Vector3): boolean
	if collapsing() and flat(position).Magnitude < coreRadius() and math.abs(position.Y - 3 - Layout.centre.position[2]) < 9 then
		return true
	end
	local folder = workspace:FindFirstChild("Arena")
	folder = folder and folder:FindFirstChild("Vents")
	if folder then
		for _, vent in vents do
			local offset = position - vent.position
			if math.abs(offset.Y) < 12 and flat(offset).Magnitude < vent.radius then
				local model = folder:FindFirstChild(vent.name)
				if model and model:GetAttribute("Warning") == true then
					return true
				end
			end
		end
	end
	return false
end

-- Ground that is there now and is going to stay. Fallen pieces are found out by the ray itself.
local function solid(position: Vector3): boolean
	local ground = HitboxService.ground(position, STEP_DOWN)
	if ground == nil or doomed(position) then
		return false
	end
	return arena == nil or arena.isSafe == nil or arena.isSafe(position, ground) ~= false
end

-- The shortest way to ground that stays, over ground that is there now. Nil: there is none near.
local function refuge(position: Vector3): (Vector3?, number)
	local best: Vector3?, nearestSafe = nil, math.huge
	for i = 0, 11 do
		local way = Vector3.new(math.cos(i * math.pi / 6), 0, math.sin(i * math.pi / 6))
		for distance = 4, 24, 4 do
			local place = position + way * distance
			if HitboxService.ground(place, STEP_DOWN) == nil then
				break
			elseif solid(place) then
				-- a little further in, so that nobody stops on the very edge of it
				if distance < nearestSafe and solid(place + way * 3) then
					best, nearestSafe = way, distance
				end
				break
			end
		end
	end
	return best, nearestSafe
end

-- While the core falls, a walk across the middle goes round it
local function roundCore(position: Vector3, goal: Vector3): Vector3
	local from, to = flat(position), flat(goal)
	local along = to - from
	if along.Magnitude < 1 or from.Magnitude < 1 then
		return goal
	end
	local nearestTo = math.clamp(-from:Dot(along) / along:Dot(along), 0, 1)
	if (from + along * nearestTo).Magnitude > coreRadius() + 4 then
		return goal
	end
	local out = from.Unit
	local side = if out:Cross(along).Y >= 0 then 1 else -1
	local around = Vector3.yAxis:Cross(out) * side
	return position + (around + out * math.clamp((coreRadius() + 6 - from.Magnitude) / 5, -0.4, 1.2)) * 12
end

-- The nearest direction to `way` that has ground under it. Nil: stay where you are.
local function safeWay(position: Vector3, way: Vector3): (Vector3?, number)
	for _, turn in TURNS do
		local try = turned(way, turn)
		if solid(position + try * LOOK_AHEAD) and solid(position + try * LOOK_AHEAD * 0.5) then
			return try, math.abs(turn)
		end
	end
	return nil, math.pi
end

-- Bodies ------------------------------------------------------------------------------------------
local PARTS = { -- name, size, middle relative to the root part
	{ "LowerTorso", Vector3.new(2, 0.4, 1), Vector3.new(0, -0.8, 0) },
	{ "UpperTorso", Vector3.new(2, 1.6, 1), Vector3.new(0, 0.2, 0) },
	{ "Head", Vector3.new(1.2, 1.2, 1.2), Vector3.new(0, 1.6, 0) },
	{ "LeftUpperArm", Vector3.new(0.9, 1, 0.9), Vector3.new(-1.45, 0.5, 0) },
	{ "LeftLowerArm", Vector3.new(0.85, 0.9, 0.85), Vector3.new(-1.45, -0.45, 0) },
	{ "LeftHand", Vector3.new(0.9, 0.3, 0.9), Vector3.new(-1.45, -1.05, 0) },
	{ "RightUpperArm", Vector3.new(0.9, 1, 0.9), Vector3.new(1.45, 0.5, 0) },
	{ "RightLowerArm", Vector3.new(0.85, 0.9, 0.85), Vector3.new(1.45, -0.45, 0) },
	{ "RightHand", Vector3.new(0.9, 0.3, 0.9), Vector3.new(1.45, -1.05, 0) },
	{ "LeftUpperLeg", Vector3.new(0.95, 1, 0.95), Vector3.new(-0.5, -1.5, 0) },
	{ "LeftLowerLeg", Vector3.new(0.9, 0.7, 0.9), Vector3.new(-0.5, -2.35, 0) },
	{ "LeftFoot", Vector3.new(0.95, 0.3, 1.1), Vector3.new(-0.5, -2.85, 0) },
	{ "RightUpperLeg", Vector3.new(0.95, 1, 0.95), Vector3.new(0.5, -1.5, 0) },
	{ "RightLowerLeg", Vector3.new(0.9, 0.7, 0.9), Vector3.new(0.5, -2.35, 0) },
	{ "RightFoot", Vector3.new(0.95, 0.3, 1.1), Vector3.new(0.5, -2.85, 0) },
} :: { { any } }
local JOINTS = { -- name, from, to, place relative to the root part
	{ "Root", "HumanoidRootPart", "LowerTorso", Vector3.new(0, -1, 0) },
	{ "Waist", "LowerTorso", "UpperTorso", Vector3.new(0, -0.6, 0) },
	{ "Neck", "UpperTorso", "Head", Vector3.new(0, 1, 0) },
	{ "LeftShoulder", "UpperTorso", "LeftUpperArm", Vector3.new(-1, 0.75, 0) },
	{ "LeftElbow", "LeftUpperArm", "LeftLowerArm", Vector3.new(-1.45, 0, 0) },
	{ "LeftWrist", "LeftLowerArm", "LeftHand", Vector3.new(-1.45, -0.9, 0) },
	{ "RightShoulder", "UpperTorso", "RightUpperArm", Vector3.new(1, 0.75, 0) },
	{ "RightElbow", "RightUpperArm", "RightLowerArm", Vector3.new(1.45, 0, 0) },
	{ "RightWrist", "RightLowerArm", "RightHand", Vector3.new(1.45, -0.9, 0) },
	{ "LeftHip", "LowerTorso", "LeftUpperLeg", Vector3.new(-0.5, -1, 0) },
	{ "LeftKnee", "LeftUpperLeg", "LeftLowerLeg", Vector3.new(-0.5, -2, 0) },
	{ "LeftAnkle", "LeftLowerLeg", "LeftFoot", Vector3.new(-0.5, -2.7, 0) },
	{ "RightHip", "LowerTorso", "RightUpperLeg", Vector3.new(0.5, -1, 0) },
	{ "RightKnee", "RightUpperLeg", "RightLowerLeg", Vector3.new(0.5, -2, 0) },
	{ "RightAnkle", "RightLowerLeg", "RightFoot", Vector3.new(0.5, -2.7, 0) },
} :: { { any } }

-- Used when Roblox cannot make a character (its servers are down): the same names and proportions, built from blocks
local function buildByHand(): Model
	local model = Instance.new("Model")
	local places: { [string]: Vector3 } = { HumanoidRootPart = Vector3.zero }
	local parts: { [string]: BasePart } = {}
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Vector3.new(2, 2, 1)
	root.Transparency = 1
	root.CanCollide = false
	root.Parent = model
	parts.HumanoidRootPart = root
	for _, row in PARTS do
		local part = Instance.new("Part")
		part.Name = row[1]
		part.Size = row[2]
		part.CFrame = CFrame.new(row[3])
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.CanCollide = row[1] == "UpperTorso" or row[1] == "LowerTorso" or row[1] == "Head"
		part.Parent = model
		parts[row[1]], places[row[1]] = part, row[3]
	end
	for _, row in JOINTS do
		local joint = Instance.new("Motor6D")
		joint.Name = row[1]
		joint.Part0, joint.Part1 = parts[row[2]], parts[row[3]]
		joint.C0 = CFrame.new(row[4] - places[row[2]])
		joint.C1 = CFrame.new(row[4] - places[row[3]])
		joint.Parent = parts[row[3]]
	end
	for _, side in { "Left", "Right" } do
		local grip = Instance.new("Attachment")
		grip.Name = side .. "GripAttachment"
		grip.CFrame = CFrame.new(0, -0.15, 0) * CFrame.Angles(-math.pi / 2, 0, 0)
		grip.Parent = parts[side .. "Hand"]
	end
	model.PrimaryPart = root
	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.HipHeight = 2
	humanoid.Parent = model
	return model
end

-- Yields while Roblox makes the body
local function prepareTemplate()
	local ok, made = pcall(function()
		return Players:CreateHumanoidModelFromDescription(Instance.new("HumanoidDescription"), Enum.HumanoidRigType.R15)
	end)
	local model: Model = if ok and made then made else buildByHand()
	if not ok then
		warn(`BotService: using the plain body, because Roblox did not make one: {made}`)
	end
	for _, child in model:GetDescendants() do
		if child:IsA("BaseScript") or child:IsA("BodyColors") then
			child:Destroy()
		end
	end
	template = model
	templateReady = true
end

-- A character for a bot, not yet in Workspace
function BotService.createCharacter(participant: Types.Participant): Model?
	local deadline = os.clock() + 8
	while not templateReady and os.clock() < deadline do
		task.wait()
	end
	if not template then
		template = buildByHand()
	end
	local model = (template :: Model):Clone()
	model.Name = participant.name
	local looks = Random.new(math.abs(participant.id)) -- the same after every respawn
	local skin = SKINS[looks:NextInteger(1, #SKINS)]
	local shirt = SHIRTS[looks:NextInteger(1, #SHIRTS)]
	local trousers = TROUSERS[looks:NextInteger(1, #TROUSERS)]
	local longSleeves = looks:NextNumber() < 0.4
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
			local name = part.Name
			part.Color = if name == "UpperTorso" or (longSleeves and name:find("Arm"))
				then shirt
				elseif name == "LowerTorso" or name:find("Leg") or name:find("Foot") then trousers
				else skin
		end
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayName = participant.name
		humanoid.UseJumpPower = false
		humanoid.JumpHeight = MOVEMENT.JumpHeight
		humanoid.WalkSpeed = MOVEMENT.Walk
	end
	return model
end

-- A bot with a free negative id, a name and a weapon. BotService starts thinking for it when FighterService adds it.
function BotService.newParticipant(): Types.Participant
	local id = nextId
	nextId -= 1
	return {
		id = id,
		name = Usernames.new(),
		player = nil,
		isBot = true,
		weapon = WeaponConfig.Order[rng:NextInteger(1, #WeaponConfig.Order)],
		confirmed = true,
	}
end

-- Thinking ------------------------------------------------------------------------------------------
local function setSpeed(fighter: Fighter, speed: number)
	if math.abs(fighter.humanoid.WalkSpeed - speed) > 0.1 then
		fighter.humanoid.WalkSpeed = speed
	end
end

local function face(brain: Brain, yaw: number)
	if brain.face then
		brain.face.CFrame = CFrame.Angles(0, yaw, 0)
	end
end

local function jump(fighter: Fighter)
	if fighter.humanoid.FloorMaterial ~= Enum.Material.Air then
		fighter.humanoid.Jump = true
	end
end

-- How many other bots are after this fighter
local function hunters(brain: Brain, target: Fighter): number
	local count = 0
	for _, mate in brains do
		if mate ~= brain and mate.target == target then
			count += 1
		end
	end
	return count
end

-- May this bot go after them, or are there enough on them already? Nobody enjoys being the only one everybody hunts.
local function mayHunt(brain: Brain, target: Fighter, now: number): boolean
	if lesson then
		return target.player ~= nil and hunters(brain, target) == 0 -- one teacher at a time, and no fights among bots
	end
	local fresh = target.player ~= nil and now < (arrivedAt[target] or 0) + NEWCOMER
	return hunters(brain, target) < (if fresh then 1 else MAX_HUNTERS)
end

-- Somebody nobody is after yet if possible, then near, weak and on the same platform. Nil if everybody has enough on them.
local function chooseTarget(brain: Brain, position: Vector3, now: number): Fighter?
	local quarry = ModeService.quarry(brain.fighter)
	if quarry and quarry.alive then
		return quarry -- they have the flag: everything else can wait
	end
	local here = zoneAt(position)
	local best: Fighter?, lowest = nil, math.huge
	for _, other in FighterService.all() do
		if not FighterService.friends(brain.fighter, other) and (brain.shunned[other.id] or 0) < now and mayHunt(brain, other, now) then
			local place = other.root.Position
			local there = zoneAt(place)
			local cost = (place - position).Magnitude * 0.6 + rng:NextNumber() * 15
			cost += 30 * hunters(brain, other)
			cost -= 15 * (1 - other.humanoid.Health / GameConfig.Fighter.Health)
			if there ~= here then
				cost += if there and there.kind == "High" then 80 else 15
			end
			if now < other.protectedUntil then
				cost += 40
			end
			if other == brain.target then
				cost -= 8
			end
			if cost < lowest then
				best, lowest = other, cost
			end
		end
	end
	return best
end

--[[
	The direction to swing in. The blade carries its victim along, so to the right of an edge on the right, to the left of one on
	the left, and upwards when the edge is straight behind them. Not always, or bots would be easy to read.
]]
local function swingAngle(brain: Brain, victim: Vector3, position: Vector3, yaw: number): number
	local zone = zoneAt(victim)
	if zone and rng:NextNumber() < 0.45 + brain.skill.aggression * 0.45 then
		local _, edge = edgeOf(zone, victim)
		local outward = unit(flat(victim - position))
		if edge:Dot(outward) > 0.85 then
			return math.pi / 2 + rng:NextNumber(-0.6, 0.6)
		end
		local right = Vector3.new(math.cos(yaw), 0, -math.sin(yaw))
		return (if edge:Dot(right) >= 0 then 0 else math.pi) + rng:NextNumber(-0.7, 0.7)
	end
	return rng:NextNumber(-math.pi, math.pi)
end

local function countNear(fighter: Fighter, position: Vector3, radius: number): number
	local count = 0
	for _, other in FighterService.all() do
		if not FighterService.friends(fighter, other) and (other.root.Position - position).Magnitude <= radius then
			count += 1
		end
	end
	return count
end

-- A string of attacks is over at `over`: catch breath out of reach
local function rest(brain: Brain, over: number)
	local style = STYLES[brain.fighter.weapon]
	brain.string = style.strings[rng:NextInteger(1, #style.strings)]
	brain.restUntil = over + style.rest * rng:NextNumber(0.6, 1.5) * (1.6 - brain.skill.aggression)
end

-- The way out of everybody's reach: away from whoever is near, and not towards the edge. Zero if nobody is near.
local function clearOf(fighter: Fighter, position: Vector3, zone: Zone?): Vector3
	local way = Vector3.zero
	for _, other in FighterService.all() do
		if not FighterService.friends(fighter, other) then
			local offset = flat(position - other.root.Position)
			local room = offset.Magnitude - WeaponConfig.Weapons[other.weapon].light.range - 2
			if room < 4 then
				way += unit(offset) * math.clamp(1 - room / 4, 0, 1.5)
			end
		end
	end
	if way.Magnitude > 0.05 and zone then
		local room, edge = edgeOf(zone, position)
		way -= edge * math.clamp(1.3 - room / 9, 0, 1.3)
	end
	return way
end

local function nearest(fighter: Fighter, position: Vector3, within: number): (Fighter?, number)
	local best: Fighter?, distance = nil, within
	for _, other in FighterService.all() do
		local away = (other.root.Position - position).Magnitude
		if not FighterService.friends(fighter, other) and away < distance then
			best, distance = other, away
		end
	end
	return best, distance
end

-- Is there ground that stays all along a Flashstep, and room to stop behind it? It goes where the blade points, not to the target.
local function flashable(position: Vector3, yaw: number): boolean
	local way = Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))
	for _, ahead in { 8, 16, 25, 32 } do
		if not solid(position + way * ahead) then
			return false
		end
	end
	return true
end

-- Picks and starts an attack if there is a good one. Returns true if it did.
local function tryAttack(brain: Brain, target: Fighter, position: Vector3, distance: number, now: number): boolean
	local fighter, skill = brain.fighter, brain.skill
	if lesson == "Still" or now < brain.attackAt or now < target.protectedUntil then
		return false
	end
	local open = target.state == "Stunned" or target.state == "Recovery"
	if now < brain.restUntil and not (open and rng:NextNumber() < skill.aggression * 0.3) then
		return false
	end
	local weapon, style = WeaponConfig.Weapons[fighter.weapon], STYLES[fighter.weapon]
	local place = target.root.Position
	-- aim where they are going, and miss a little
	local lead = place + flat(target.root.AssemblyLinearVelocity) * (weapon.light.windup * 0.6)
	local yaw = Swing.yawOf(unit(lead - position)) + math.rad(skill.aim) * rng:NextNumber(-1, 1)
	local pitch = math.clamp(math.atan2(place.Y - position.Y, math.max(distance, 1)) / Swing.PITCH_SHARE, -1.2, 1.2)
	local angle = swingAngle(brain, place, position, yaw)

	if CombatService.specialIn(fighter) <= 0 and rng:NextNumber() < skill.aggression * 0.5 then
		local id = fighter.weapon
		local good = if id == "DualDaggers"
			then distance > 7 and distance < 24 and flashable(position, yaw)
			elseif id == "BattleAxe" then distance < 10 and (open or target.state == "Blocking" or countNear(fighter, position, 10) >= 2)
			elseif id == "Spear" then distance < 9 or countNear(fighter, position, 11) >= 2
			else distance < 11 or countNear(fighter, position, 15) >= 2
		if good and CombatService.special(fighter, angle, yaw, pitch) then
			brain.attackAt = now + weapon.special.windup + weapon.special.active + weapon.special.recovery
			if weapon.special.dash then
				brain.string, brain.restUntil = 3, 0 -- the blow after a Flashstep is the strong one
			else
				rest(brain, brain.attackAt)
			end
			return true
		end
	end

	local reach = weapon.light.range + Swing.BODY_RADIUS * 0.5
	if distance > reach or distance < weapon.light.inner or math.abs(place.Y - position.Y) > 6 then
		return false
	end
	if rng:NextNumber() > skill.aggression + (if open then 0.25 else 0) then
		brain.attackAt = now + rng:NextNumber(0.12, 0.4)
		return false
	end
	if rng:NextNumber() < style.heavy * (if open or target.state == "Blocking" then 1.6 else 0.8) then
		if CombatService.attack(fighter, "ChargeStart", angle, yaw, pitch) then
			brain.releaseAt = now + (if open then rng:NextNumber(0.1, 0.5) else rng:NextNumber(0.05, 1))
			brain.attackAt = brain.releaseAt + weapon.heavy.windup + weapon.heavy.active + weapon.heavy.recovery
			rest(brain, brain.attackAt)
			return true
		end
	elseif CombatService.attack(fighter, "Light", angle, yaw, pitch) then
		local cut = now + weapon.light.windup + weapon.light.active
		brain.attackAt = cut + weapon.light.recovery + rng:NextNumber(0, (1 - skill.aggression) * 0.3)
		brain.string -= 1
		if brain.string <= 0 then
			rest(brain, brain.attackAt)
			if rng:NextNumber() < style.dashOut then
				brain.leaveAt = cut + 0.02
			end
		end
		return true
	end
	return false
end

-- Is there ground all along a dash, and where it ends?
local function dashable(position: Vector3, way: Vector3): boolean
	return solid(position + way * DASH * 0.5) and solid(position + way * (DASH + 2))
end

-- Dashes in this direction, or as near to it as the ground allows
local function dashAway(brain: Brain, position: Vector3, way: Vector3): boolean
	local humanoid = brain.fighter.humanoid
	if humanoid.Jump or humanoid.FloorMaterial == Enum.Material.Air then
		return false -- a jump would carry the speed of the dash on, past the ground that was looked at
	end
	for _, turn in { 0, 0.7, -0.7, 1.4, -1.4 } do
		local try = turned(way, turn)
		if dashable(position, try) then
			return CombatService.dash(brain.fighter, try)
		end
	end
	return false
end

-- In the air with nothing underneath: lean back towards the nearest platform and dash for it
local function saveYourself(brain: Brain, position: Vector3)
	local fighter = brain.fighter
	local home = nearestZone(position)
	local back = unit(flat(home.centre - position))
	KnockbackService.steer(fighter, back)
	fighter.humanoid:Move(back)
	if fighter.state ~= "Stunned" and position.Y < home.centre.Y + 9 and edgeOf(home, position) < 0 then
		CombatService.dash(fighter, back)
	end
end

-- At the speed of a rope, in the air and on the ground after it
local function fly(brain: Brain, now: number)
	local fighter, mind = brain.fighter, brain.mind
	brain.blockAt, brain.dodgeAt, brain.leaveAt, brain.hopAt, brain.releaseAt = nil, nil, nil, nil, nil
	brain.restUntil, brain.stuckSince = 0, nil
	if BotPilot.fly(mind, now) then
		face(brain, fighter.yaw)
		return
	end
	-- sliding or gliding past somebody: a quick cut on the way
	local position, target = fighter.root.Position, brain.target
	if target and target.alive then
		local distance = flat(target.root.Position - position).Magnitude
		fighter.yaw = Swing.yawOf(unit(flat(target.root.Position - position)))
		if fighter.state == "Idle" and distance < 14 then
			tryAttack(brain, target, position, distance, now)
		end
	end
	face(brain, fighter.yaw)
end

--[[
	To where the mode needs this bot: the hill, a flag. On foot over the bridges, and on the hook whenever that is quicker.
	On the spot it waits and looks at whoever is nearest.
]]
local function march(brain: Brain, position: Vector3, goal: Vector3, now: number)
	local fighter = brain.fighter
	local humanoid, zone = fighter.humanoid, zoneAt(position)
	local offset = flat(goal - position)
	local airborne = humanoid.FloorMaterial == Enum.Material.Air
	if offset.Magnitude < 3 then
		humanoid:Move(Vector3.zero)
		local foe = nearest(fighter, position, 80)
		if foe then
			fighter.yaw = Swing.yawOf(unit(flat(foe.root.Position - position)))
			face(brain, fighter.yaw)
		end
		return
	end
	local there = zoneAt(goal)
	if not airborne and offset.Magnitude > 30 then
		local feet = goal + Vector3.new(0, CombatRules.Feet, 0)
		if
			BotPilot.travel(brain.mind, feet, position, together(position, goal), now)
			or BotPilot.hurry(brain.mind, position, unit(offset), feet)
		then
			return
		end
	end
	local point = if zone and there == zone and not streets then goal else waypoint(position, goal)
	if collapsing() and zone and zone.kind == "Centre" then
		point = roundCore(position, point)
	end
	local wish = unit(flat(point - position))
	setSpeed(fighter, MOVEMENT.Sprint * WeaponConfig.Weapons[fighter.weapon].walkScale)
	local way: Vector3? = wish
	local down = zone ~= nil and zone.kind == "High" and there ~= zone -- the way down is over the edge
	if down and zone then
		if edgeOf(zone, position) < 3.5 then
			jump(fighter)
			brain.leapUntil = now + 2
		end
	else
		way = safeWay(position, wish)
	end
	humanoid:Move(way or Vector3.zero)
	if way then
		fighter.yaw = Swing.yawOf(way)
		face(brain, fighter.yaw)
		if (position - brain.lastPlace).Magnitude < 0.6 then
			brain.stuckSince = brain.stuckSince or now
			if now - (brain.stuckSince :: number) > 0.6 then
				brain.stuckSince = nil
				jump(fighter)
			end
		else
			brain.stuckSince = nil
		end
	end
	brain.lastPlace = position
end

local function think(brain: Brain, now: number)
	local fighter, skill = brain.fighter, brain.skill
	local humanoid, position = fighter.humanoid, fighter.root.Position
	if not CombatService.isEnabled() then
		if ModeService.current().rounds then
			brain.mind.onFootUntil = now + OPENING -- counts from the last moment of the countdown
		end
		humanoid:Move(Vector3.zero)
		return
	end
	if BotFlight.busy(fighter) then
		fly(brain, now)
		return
	end
	BotPilot.settle(brain.mind)
	local airborne = humanoid.FloorMaterial == Enum.Material.Air
	if not airborne then
		brain.mind.fallingSince = nil
		brain.airJumpAt = nil
	elseif brain.airJumpAt and now >= brain.airJumpAt then
		brain.airJumpAt = nil
		BotFlight.airJump(fighter, humanoid.MoveDirection)
	end
	if airborne and now < brain.leapUntil and fighter.state ~= "Stunned" then
		local way = unit(flat(-position))
		humanoid:Move(way)
		if fighter.root.AssemblyLinearVelocity.Y < -20 and edgeOf(zones[1], position) < 0 then
			CombatService.dash(fighter, way)
		end
		return
	end
	-- on the way up there is nothing to save yet, and a launch pad carries its passenger over a gap on purpose
	if airborne and fighter.root.AssemblyLinearVelocity.Y < 10 and HitboxService.ground(position, 40) == nil then
		if not BotPilot.save(brain.mind, position, now) then
			saveYourself(brain, position)
		end
		return
	end
	KnockbackService.steer(fighter, Vector3.zero)
	if fighter.state == "Stunned" or KnockbackService.flying(fighter) then
		brain.releaseAt, brain.blockAt, brain.dodgeAt, brain.leaveAt = nil, nil, nil, nil
		humanoid:Move(Vector3.zero)
		return
	end

	-- alone on a rock: off it on the hook as soon as it is ready, or else with a long jump
	if not airborne and marooned(position) and not nearest(fighter, position, 14) then
		local target = brain.target
		if not target or not target.alive then
			target = chooseTarget(brain, position, now)
			brain.target = target
		end
		if target and target.alive and BotPilot.consider(brain.mind, target, position, false, now) ~= "Refused" then
			return
		elseif GrappleService.readyIn(fighter) < 4 and rng:NextNumber() < 0.97 then
			humanoid:Move(Vector3.zero)
			return
		end
		local inwards = unit(flat(if streets and target then target.root.Position - position else -position))
		humanoid:Move(inwards)
		if HitboxService.ground(position + inwards * 2.5, STEP_DOWN) == nil then
			jump(fighter)
			brain.leapUntil = now + 2
		end
		return
	end

	-- the floor is about to go, or a vent to blow: get off it before anything else
	if not airborne and not solid(position) then
		brain.alarmAt = brain.alarmAt or now + skill.reaction
		if now >= brain.alarmAt :: number then
			local way, distance = refuge(position)
			local here = zoneAt(position)
			if not way and here and here.kind == "High" then
				-- a high platform goes as a whole: jump for the middle
				way, distance = unit(flat(-position)), DASH
				if edgeOf(here, position) < 3.5 then
					jump(fighter)
					brain.leapUntil = now + 2
				end
			end
			if way then
				CombatService.block(fighter, false)
				brain.blockUntil = 0
				setSpeed(fighter, MOVEMENT.Sprint)
				humanoid:Move(way)
				if distance > 7 and dashable(position, way) then
					CombatService.dash(fighter, way)
				end
				return
			end
		end
	elseif not airborne then
		brain.alarmAt = nil -- not in the middle of a hop, or the scare would begin anew with every landing
	end

	if lesson == "Away" then
		brain.target = nil
		CombatService.block(fighter, false)
		humanoid:Move(Vector3.zero)
		return
	end

	local target = brain.target
	if not target or not target.alive or now >= brain.retargetAt then
		target = chooseTarget(brain, position, now)
		brain.target = target
		brain.retargetAt = now + rng:NextNumber(1.5, 3)
	end

	-- answers to somebody else's swing, decided when it began
	if brain.dodgeAt and now >= brain.dodgeAt then
		brain.dodgeAt = nil
		local threat = brain.guardFrom
		if threat then
			local away = unit(flat(position - threat.root.Position))
			if dashAway(brain, position, turned(away, brain.side * rng:NextNumber(0.6, 1.3))) then
				return
			end
		end
	end
	if brain.hopAt and now >= brain.hopAt then
		brain.hopAt = nil
		if fighter.state == "Idle" or fighter.state == "Blocking" then
			CombatService.block(fighter, false)
			brain.blockUntil = 0
			jump(fighter)
		end
	end
	if brain.leaveAt and now >= brain.leaveAt then
		brain.leaveAt = nil
		if target and dashAway(brain, position, turned(unit(flat(position - target.root.Position)), brain.side * 0.5)) then
			return
		end
	end
	if brain.blockAt and now >= brain.blockAt then
		brain.blockAt = nil
		if now < brain.blockUntil and fighter.state == "Idle" then
			CombatService.block(fighter, true)
		end
	end
	if fighter.state == "Blocking" then
		local threat = brain.guardFrom
		if now >= brain.blockUntil or not threat or not threat.alive then
			CombatService.block(fighter, false)
		else
			fighter.yaw = Swing.yawOf(unit(threat.root.Position - position))
			face(brain, fighter.yaw)
		end
	elseif now >= brain.blockUntil then
		CombatService.block(fighter, false)
	end

	local goal, urgent = ModeService.goal(fighter)
	-- badly hurt and nobody close: to a health pad, unless there is something that cannot wait
	if
		not urgent
		and not lesson
		and fighter.humanoid.Health < ArenaConfig.HealthPad.BotsBelow
		and not brain.releaseAt
		and (fighter.state == "Idle" or fighter.state == "Dashing")
		and arena
		and arena.healthNear
	then
		local cure = arena.healthNear(position, ArenaConfig.HealthPad.BotsWithin)
		if cure and (flat(cure - position).Magnitude < 8 or not nearest(fighter, position, 14)) then
			march(brain, position, cure, now)
			return
		end
	end
	if goal and not brain.releaseAt and (fighter.state == "Idle" or fighter.state == "Dashing") then
		local foe = nearest(fighter, position, if urgent then 7 else 18)
		if not foe or (urgent and flat(goal - position).Magnitude > 6) then
			march(brain, position, goal, now)
			return
		elseif foe ~= target then
			target = foe
			brain.target = foe
		end
	end

	if not target then
		local way = safeWay(position, unit(flat(-position)))
		humanoid:Move(if way and flat(position).Magnitude > coreRadius() + 5 then way else Vector3.zero)
		return
	end

	local place = target.root.Position
	local offset = flat(place - position)
	local distance = offset.Magnitude
	-- a raised weapon close by, whoever holds it: sometimes the arms go up before anything has happened
	local threat, gap = nearest(fighter, position, 12)
	if threat and fighter.state == "Idle" and not brain.blockAt then
		if threat.state == "Windup" and rng:NextNumber() < skill.block * 0.4 then
			brain.guardFrom = threat
			brain.blockAt = now + skill.reaction * 0.4
			brain.blockUntil = now + rng:NextNumber(0.5, 0.9)
		elseif
			-- most swings are too quick to answer, so whoever has to wait in reach of one waits behind their guard
			now < brain.restUntil
			and fighter.guard > 45
			and gap < WeaponConfig.Weapons[threat.weapon].light.range + 2.5
			and rng:NextNumber() < skill.block * GUARD_UP
		then
			brain.guardFrom = threat
			brain.blockAt = now
			brain.blockUntil = math.min(now + rng:NextNumber(0.4, 1), brain.restUntil)
		end
	end
	local zone = zoneAt(position)
	local same = together(position, place)
	local weapon = WeaponConfig.Weapons[fighter.weapon]
	local toTarget = unit(offset)

	if not brain.releaseAt and not airborne then
		local how = BotPilot.consider(brain.mind, target, position, same, now)
		if how == "Fly" then
			return
		elseif how == "Pull" then
			-- they are on their way: be ready when they arrive
			local due = now + CombatRules.pullTime((place - position).Magnitude)
			brain.attackAt, brain.restUntil = due - weapon.light.windup, 0
			brain.string = math.max(brain.string, 2)
		end
	end
	if brain.releaseAt and now >= brain.releaseAt then
		brain.releaseAt = nil
		local yaw = Swing.yawOf(toTarget) + math.rad(skill.aim) * rng:NextNumber(-0.7, 0.7)
		CombatService.attack(fighter, "ChargeRelease", swingAngle(brain, place, position, yaw), yaw, 0)
		face(brain, yaw)
	elseif fighter.state == "Idle" and distance < 26 then
		if tryAttack(brain, target, position, distance, now) then
			face(brain, fighter.yaw)
		end
	end

	-- where to go
	local swinging = fighter.state == "Windup" or fighter.state == "Active" or fighter.state == "Recovery"
	local wish: Vector3
	local style = STYLES[fighter.weapon]
	local ideal = weapon.light.inner + (weapon.light.range - weapon.light.inner) * style.stand
	local resting = now < brain.restUntil and not swinging
	local luring = now < brain.backUntil
	if luring then
		resting = true
	end
	if resting then
		ideal = math.max(ideal, WeaponConfig.Weapons[target.weapon].light.range + 3) -- out of their reach
	end
	if not same or distance > 22 then
		local goal = waypoint(position, place)
		if collapsing() and zone and zone.kind == "Centre" then
			goal = roundCore(position, goal)
		end
		wish = unit(flat(goal - position))
	else
		if now >= brain.sideUntil then
			brain.sideUntil = now + rng:NextNumber(0.8, 2.2)
			brain.side = if rng:NextNumber() < 0.5 then 1 else -1
		end
		-- circle in a way that puts the opponent between this bot and the edge
		local around = turned(toTarget, math.pi / 2) * brain.side
		if zone then
			local _, edge = edgeOf(zone, place)
			around = if edge:Dot(turned(toTarget, math.pi / 2)) > 0.25
				then -turned(toTarget, math.pi / 2)
				elseif edge:Dot(turned(toTarget, math.pi / 2)) < -0.25 then turned(toTarget, math.pi / 2)
				else around
		end
		if lesson == "Still" then
			around = Vector3.zero -- easier to hit
		end
		local closing = math.clamp((distance - ideal) / 3, -1, 1)
		if target.state == "Blocking" and not resting then
			closing *= 0.5 -- walk round the guard
		end
		wish = unit(toTarget * closing + around * (1 - math.abs(closing)) * 0.7)
		if resting then
			local clear = clearOf(fighter, position, zone)
			if clear.Magnitude > 0.05 then
				wish = unit(clear + around * 0.35)
			end
		elseif
			not airborne
			and not brain.alarmAt
			and not lesson
			and fighter.state == "Idle"
			and rng:NextNumber() < PLAYFUL * (0.5 + skill.aggression)
			and solid(position + flat(fighter.root.AssemblyLinearVelocity) * 0.8)
			and solid(position + wish * 14)
		then
			jump(fighter)
			if rng:NextNumber() < 0.35 then
				brain.airJumpAt = now + rng:NextNumber(0.22, 0.4)
			end
		end
	end

	local onPurpose = zone ~= nil and zone.kind == "High" and not same -- the way down is over the edge
	local way: Vector3? = nil
	if wish.Magnitude > 0 then
		if onPurpose and zone then
			way = wish
			if edgeOf(zone, position) < 3.5 and humanoid.WalkSpeed > MOVEMENT.Walk * 1.15 then
				jump(fighter)
				brain.leapUntil = now + 2
			end
		else
			local bend
			way, bend = safeWay(position, wish)
			if bend > 1.3 and not same then
				-- no way on foot: over the gap on the hook, or else leave this one to somebody else for a while
				brain.blockedSince = brain.blockedSince or now
				if now - (brain.blockedSince :: number) > PATIENCE then
					brain.blockedSince = nil
					brain.shunned[target.id] = now + 6
					brain.retargetAt = 0
				end
			else
				brain.blockedSince = nil
			end
		end
	end
	humanoid:Move(way or Vector3.zero)
	if way and distance > 30 and not airborne and not onPurpose and BotPilot.hurry(brain.mind, position, way, position + way * 40) then
		return
	end

	-- close to an edge with an enemy on top: get back inside before they swing
	if zone and same and not swinging and distance < 9 and CombatService.dashIn(fighter) <= 0 then
		local room, edge = edgeOf(zone, position)
		if room < 6 and edge:Dot(toTarget) < 0.2 and rng:NextNumber() < 0.08 + skill.aggression * 0.12 then
			CombatService.dash(fighter, unit(-edge + turned(-edge, math.pi / 2) * brain.side * 0.6))
		end
	elseif
		lesson ~= "Still"
		and same
		and not swinging
		and not resting
		and distance > weapon.light.range + 1.5
		and distance < DASH + weapon.light.range
	then
		if now >= brain.attackAt and rng:NextNumber() < style.dashIn * skill.aggression * 1.6 then
			-- not straight into the blade, but past their shoulder
			local beside = unit(flat(place + turned(toTarget, math.pi / 2) * brain.side * 3.5 - position))
			if dashable(position, beside) then
				CombatService.dash(fighter, beside)
			end
		end
	end

	-- how fast, and which way to look
	local running = not same or distance > 14
	brain.runningSince = if running then brain.runningSince or now else nil
	local speed = if brain.runningSince and now - brain.runningSince > MOVEMENT.SprintAfter then MOVEMENT.Sprint else MOVEMENT.Walk
	if onPurpose then
		speed = MOVEMENT.Sprint -- it takes a run-up to get across
	end
	speed *= weapon.walkScale
	if swinging then
		speed *= brain.moveScale
	elseif fighter.state == "Blocking" then
		speed *= GameConfig.Guard.MoveScale
	end
	setSpeed(fighter, speed)
	if not swinging and fighter.state ~= "Blocking" then
		local look = if distance < 24 or not way then toTarget else way
		if look.Magnitude > 0 then
			fighter.yaw = Swing.yawOf(look)
			face(brain, fighter.yaw)
		end
	end

	-- pushing against a pillar: hop and try the other side
	if way and not swinging and (position - brain.lastPlace).Magnitude < 0.6 then
		brain.stuckSince = brain.stuckSince or now
		if now - (brain.stuckSince :: number) > 0.6 then
			brain.stuckSince = nil
			brain.side = -brain.side
			brain.sideUntil = now + 1.5
			jump(fighter)
		end
	else
		brain.stuckSince = nil
	end
	brain.lastPlace = position
end

-- Somebody starts to swing. Everybody it could hit decides now what to do, and does it after their reaction time.
local function onSwung(attacker: Fighter, def: Types.AttackDef, activeAt: number)
	local own = brains[attacker]
	if own then
		own.moveScale = def.moveScale
	end
	if lesson then
		return -- nobody dodges a beginner
	end
	local now = workspace:GetServerTimeNow()
	local from = attacker.root.Position
	local look = Vector3.new(-math.sin(attacker.yaw), 0, -math.cos(attacker.yaw))
	local shock = (def :: any).shock -- specials only
	for fighter, brain in brains do
		if not FighterService.friends(fighter, attacker) and fighter.alive then
			local offset = flat(fighter.root.Position - from)
			if shock and offset.Magnitude < shock.radius + 3 and offset.Magnitude > def.range then
				-- out of the blade's reach, but not out of the ring's
				local hopAt = activeAt + def.active + shock.delay - HOP
				if now + brain.skill.reaction <= hopAt and rng:NextNumber() < 0.25 + brain.skill.block then
					brain.hopAt = hopAt + rng:NextNumber(-0.08, 0.08)
				end
				continue
			end
			if offset.Magnitude < def.range + 4 and (def.motion == "Spin" or unit(offset):Dot(look) > 0.3) then
				local at = now + brain.skill.reaction * rng:NextNumber(0.8, 1.25)
				local over = activeAt + def.active
				if at >= over then
					continue -- too fast for this one
				end
				local roll = rng:NextNumber()
				if roll < brain.skill.block then
					brain.guardFrom = attacker
					brain.blockAt = at
					brain.blockUntil = over + rng:NextNumber(0.08, 0.3)
				elseif roll < brain.skill.block + STYLES[fighter.weapon].dodge * (0.5 + brain.skill.aggression) then
					brain.guardFrom = attacker
					-- the dash makes untouchable for a moment only, so it has to come just before the blade does
					brain.dodgeAt = math.max(at, activeAt - 0.05)
				elseif
					offset.Magnitude > def.range - 3
					and rng:NextNumber() < LURE * brain.skill.aggression
					and fighter.state == "Idle"
				then
					-- one step back, and in again while they are still recovering
					brain.backUntil = over
					brain.attackAt, brain.restUntil = over, 0
				end
			end
		end
	end
end

local function wake(fighter: Fighter)
	arrivedAt[fighter] = workspace:GetServerTimeNow()
	if fighter.player then
		return
	end
	local root = fighter.root
	local anchor = Instance.new("Attachment")
	anchor.Name = "BotAim"
	anchor.Parent = root
	-- turns the body smoothly to where the bot aims; walking alone would turn it to where it goes
	local align = Instance.new("AlignOrientation")
	align.Name = "BotAim"
	align.Mode = Enum.OrientationAlignmentMode.OneAttachment
	align.Attachment0 = anchor
	align.MaxTorque = 1e7
	align.MaxAngularVelocity = 25
	align.Responsiveness = 45
	align.CFrame = CFrame.Angles(0, fighter.yaw, 0)
	align.Parent = root
	fighter.humanoid.AutoRotate = false
	pcall(function()
		root:SetNetworkOwner(nil) -- keep the simulation here, whoever comes near
	end)
	local now = workspace:GetServerTimeNow()
	local skill = if lesson then TutorialConfig.Skill else SKILLS[rng:NextInteger(1, #SKILLS)]
	BotFlight.add(fighter)
	brains[fighter] = {
		fighter = fighter,
		mind = BotPilot.new(fighter, skill),
		skill = skill,
		face = align,
		nextThought = now + rng:NextNumber(0, THINK),
		target = nil,
		retargetAt = 0,
		attackAt = now + rng:NextNumber(0.3, 1),
		string = 1,
		restUntil = 0,
		leaveAt = nil,
		hopAt = nil,
		alarmAt = nil,
		releaseAt = nil,
		blockAt = nil,
		blockUntil = 0,
		guardFrom = nil,
		dodgeAt = nil,
		backUntil = 0,
		airJumpAt = nil,
		side = if rng:NextNumber() < 0.5 then 1 else -1,
		sideUntil = 0,
		moveScale = 1,
		lastPlace = root.Position,
		stuckSince = nil,
		blockedSince = nil,
		runningSince = nil,
		leapUntil = 0,
		shunned = {},
	}
end

-- For the tutorial; nil: ordinary bots. How good a bot is follows from it when the bot appears.
function BotService.setLesson(new: TutorialConfig.Lesson?)
	lesson = new
end

-- Whom every bot is after at the moment, bot -> target. For tests.
function BotService.targets(): { [Fighter]: Fighter }
	local list = {}
	for fighter, brain in brains do
		local target = brain.target
		if fighter.alive and target and target.alive then
			list[fighter] = target
		end
	end
	return list
end

function BotService.init()
	arena = require(script.Parent.ArenaService) :: any
	BotPilot.init({
		solid = solid,
		home = function(position: Vector3): Vector3
			local zone = nearestZone(position)
			if zone.kind == "Centre" and not solid(zone.centre + Vector3.new(0, 3, 0)) then
				return zone.centre + unit(flat(position - zone.centre)) * (coreRadius() + 9) -- the ring round the hole
			end
			return zone.centre
		end,
	})
	FighterService.Added:Connect(wake)
	FighterService.Removed:Connect(function(fighter: Fighter)
		brains[fighter] = nil
		BotFlight.remove(fighter)
		arrivedAt[fighter] = nil
	end)
	CombatService.Swung:Connect(onSwung)
	DamageService.Damaged:Connect(function(victim: Fighter, from: Fighter?)
		local brain = brains[victim]
		local now = workspace:GetServerTimeNow()
		if brain and from and from.alive and rng:NextNumber() < 0.5 and mayHunt(brain, from, now) then
			brain.target = from
			brain.retargetAt = now + 2.5
		end
	end)
end

function BotService.start()
	task.spawn(prepareTemplate)
	BotFlight.start()
	RunService.Heartbeat:Connect(function()
		local now = workspace:GetServerTimeNow()
		for fighter, brain in brains do
			if not fighter.alive then
				-- let go of the body, so that it can fall over
				if brain.face then
					brain.face.Enabled = false
				end
				brains[fighter] = nil
				BotFlight.remove(fighter)
			elseif
				now >= brain.nextThought
				-- what was decided earlier happens on time, not at the next thought
				or (brain.blockAt and now >= brain.blockAt)
				or (brain.dodgeAt and now >= brain.dodgeAt)
				or (brain.releaseAt and now >= brain.releaseAt)
				or (brain.leaveAt and now >= brain.leaveAt)
				or (brain.hopAt and now >= brain.hopAt)
			then
				brain.nextThought = now + (if BotFlight.busy(fighter) then THINK_FAST else THINK) * rng:NextNumber(0.85, 1.2)
				think(brain, now)
			end
		end
	end)
end

return BotService
