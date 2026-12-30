--!strict
--[[
	Where everyone was a moment ago, and what a blade touches on its way. The path of the blade itself is Util/Swing.
	Hits are judged against the positions the attacker saw, at most GameConfig.Net.MaxRewind seconds ago.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CombatRules = require(ReplicatedStorage.Shared.Util.CombatRules)
local FighterService = require(script.Parent.FighterService)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local MovementService = require(script.Parent.MovementService)
local Swing = require(ReplicatedStorage.Shared.Util.Swing)
local Types = require(ReplicatedStorage.Shared.Types)

type Fighter = Types.Fighter

local SAMPLES = math.ceil(GameConfig.Net.HistorySeconds * 60) + 4
local TELEPORT = 20 -- studs between two samples: that was a respawn or a correction, so do not look half way

-- Ring buffer: written in place, so remembering costs no garbage. Vectors are plain values in Luau.
type History = { times: { number }, places: { Vector3 }, head: number, count: number }

-- A swing as this service sees it. CombatService owns it.
export type Blade = {
	def: Types.AttackDef,
	angle: number,
	yaw: number,
	pitch: number,
	activeAt: number, -- server time the blade starts to cut
	progress: number, -- how much of the active phase has been worked out, 0 to 1
	place: Vector3?, -- where the attacker stood when that was looked at last, and when it was
	placedAt: number,
	rewind: number,
	--[[
		A player's position reaches the server late, so an attacker who moves forwards has already come further on their own
		screen, and a blade that touched there would fall short here. `lead` seconds of their own speed (never more than `fastest`)
		make up for it. A Flashstep is too fast for that: there the server knows the way and walks it by itself.
	]]
	lead: number,
	fastest: number,
	path: { origin: Vector3, velocity: Vector3, seconds: number }?,
	log: Swing.HitLog,
}
-- body: where the attacker saw the victim
export type Touch = { victim: Fighter, body: Vector3, point: Vector3, direction: Vector3, last: boolean }

local HitboxService = {}

local histories: { [Fighter]: History } = {}
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true -- scenery is drawn by parts that do not collide; only real ground and walls count

-- used again on every sweep
local bodies: { Vector3 } = {}
local moved: { Vector3 } = {}
local owners: { Fighter } = {}
local ids: { number } = {}
local sight: { [number]: boolean } = {} -- index -> can the attacker reach them? Looked up once a frame, on the first touch
local eye = Vector3.zero

local function refilter()
	local ignored: { Instance } = {}
	local folder = workspace:FindFirstChild("Fighters")
	if folder then
		table.insert(ignored, folder)
	end
	local arena = workspace:FindFirstChild("Arena")
	local hooks = arena and arena:FindFirstChild("Hooks")
	if hooks then
		table.insert(ignored, hooks) -- people fight around them, blades go through
	end
	for fighter in histories do
		if not folder or not fighter.model:IsDescendantOf(folder) then
			table.insert(ignored, fighter.model)
		end
	end
	rayParams.FilterDescendantsInstances = ignored
end

local function record(now: number)
	for fighter, history in histories do
		local position = fighter.root.Position
		if position == position then -- a cheater can send positions that are not numbers
			local head = history.head % SAMPLES + 1
			history.head = head
			history.count = math.min(history.count + 1, SAMPLES)
			history.times[head] = now
			history.places[head] = position
		end
	end
end

function HitboxService.init()
	FighterService.Added:Connect(function(fighter: Fighter)
		histories[fighter] =
			{ times = table.create(SAMPLES, 0), places = table.create(SAMPLES, fighter.root.Position), head = 0, count = 0 }
		refilter()
	end)
	FighterService.Removed:Connect(function(fighter: Fighter)
		histories[fighter] = nil
		refilter()
	end)
end

function HitboxService.start()
	refilter()
	RunService.Heartbeat:Connect(function()
		record(workspace:GetServerTimeNow())
	end)
end

-- Where the fighter was at a server time, from the last GameConfig.Net.HistorySeconds
function HitboxService.positionAt(fighter: Types.Fighter, time: number): Vector3
	local history = histories[fighter]
	if not history or history.count == 0 then
		return fighter.root.Position
	end
	local times, places = history.times, history.places
	local index = history.head
	if time >= times[index] then
		local newest, current = places[index], fighter.root.Position
		if current ~= current then
			return newest
		end
		-- between the last note and this moment
		local span = workspace:GetServerTimeNow() - times[index]
		return if span > 1e-4 and (current - newest).Magnitude < TELEPORT
			then newest:Lerp(current, math.clamp((time - times[index]) / span, 0, 1))
			else current
	end
	for _ = 2, history.count do
		local older = if index == 1 then SAMPLES else index - 1
		if times[older] <= time then
			local span = times[index] - times[older]
			local k = if span > 0 then (time - times[older]) / span else 1
			local a, b = places[older], places[index]
			if (b - a).Magnitude > TELEPORT then
				return if k < 0.5 then a else b
			end
			return a:Lerp(b, k)
		end
		index = older
	end
	return places[index]
end

-- How far back this attacker's targets are looked up. credit: wind-up that was skipped for them.
function HitboxService.rewind(fighter: Types.Fighter, credit: number): number
	local player = fighter.player
	return if player then CombatRules.rewind(player:GetNetworkPing(), credit) else 0
end

-- Nothing solid between two points?
function HitboxService.clear(from: Vector3, to: Vector3): boolean
	return workspace:Raycast(from, to - from, rayParams) == nil
end

-- Solid ground under a point, at most `depth` below it
function HitboxService.ground(from: Vector3, depth: number): RaycastResult?
	return workspace:Raycast(from, Vector3.new(0, -depth, 0), rayParams)
end

-- Nothing to stand on under a fighter's feet? A wide ball, not a ray, for those who stand on an edge.
function HitboxService.airborne(position: Vector3): boolean
	return workspace:Spherecast(position, 1, Vector3.new(0, -CombatRules.Feet - 1.5, 0), rayParams) == nil
end

-- Where a dive from here comes down, see CombatRules.dive
function HitboxService.dive(position: Vector3, yaw: number, fall: Types.Fall): (Vector3?, number)
	local landing, share = CombatRules.dive(position, yaw, fall, function(from, way)
		return workspace:Raycast(from, way, rayParams)
	end)
	return landing, share
end

-- Chest or head in sight is enough: a low wall protects only what is behind it
function HitboxService.reaches(from: Vector3, body: Vector3): boolean
	return HitboxService.clear(from, body) or HitboxService.clear(from, body + Vector3.new(0, 2, 0))
end

-- Where the attacker stands on their own screen
local function standing(attacker: Fighter, blade: Blade, upTo: number): Vector3
	local path = blade.path
	if path then
		return path.origin + path.velocity * math.min(upTo * blade.def.active, path.seconds)
	end
	local position = attacker.root.Position
	if blade.lead <= 0 then
		return position
	end
	local velocity = attacker.root.AssemblyLinearVelocity
	-- on foot, up and down is only a jump; from a rope it is half of the way
	local ahead = if blade.def.fast then velocity else Vector3.new(velocity.X, 0, velocity.Z)
	if ahead ~= ahead then
		return position
	elseif ahead.Magnitude > blade.fastest then
		ahead = ahead.Unit * blade.fastest
	end
	return position + ahead * blade.lead
end

-- Where a player's fighter has got to on their own screen by now, as far as the server's own measure of their speed goes
function HitboxService.ahead(fighter: Types.Fighter): Vector3
	local position, velocity = fighter.root.Position, fighter.root.AssemblyLinearVelocity
	local player, fastest = fighter.player, MovementService.flying(fighter)
	if not player or velocity ~= velocity or fastest <= 0 then
		return position
	end
	local way = if velocity.Magnitude > fastest then velocity.Unit * fastest else velocity
	return position + way * math.min(player:GetNetworkPing() / 2, GameConfig.Net.MaxWindupCredit)
end

-- The way of a Flashstep, up to the first wall
function HitboxService.path(
	origin: Vector3,
	way: Vector3,
	speed: number,
	seconds: number
): { origin: Vector3, velocity: Vector3, seconds: number }
	local wall = workspace:Raycast(origin, way * speed * seconds, rayParams)
	return { origin = origin, velocity = way * speed, seconds = if wall then wall.Distance / speed else seconds }
end

local function sees(index: number): boolean
	local known = sight[index]
	if known == nil then
		known = HitboxService.reaches(eye, moved[index])
		sight[index] = known
	end
	return known
end

-- Remembers where the attacker stands during the wind-up, so that the first frame of the cut knows where it comes from
function HitboxService.track(attacker: Types.Fighter, blade: Blade, now: number)
	local position = standing(attacker, blade, 0)
	if position == position then
		blade.place, blade.placedAt = position, now
	end
end

--[[
	Moves a blade on to server time `now` and adds everybody it hits to `into`. Hits are only collected here; CombatService
	applies them after all blades have moved, so two fighters who hit each other in the same frame both land.
]]
function HitboxService.sweep(attacker: Types.Fighter, blade: Blade, now: number, into: { Touch })
	local def = blade.def
	local s0 = blade.progress
	local s1 = math.clamp((now - blade.activeAt) / def.active, 0, 1)
	local current = standing(attacker, blade, s1)
	if current ~= current or s1 <= s0 then
		return
	end
	-- A frame seldom begins or ends where the cut does. Both ends of this piece are worked out for their own moment, for the
	-- attacker and for everybody else; otherwise a slow server would cut from the wrong place.
	local before, since = blade.place or current, blade.placedAt
	local t0, t1 = blade.activeAt + s0 * def.active, blade.activeAt + s1 * def.active
	local start, stop = current, current
	if blade.path then
		start = standing(attacker, blade, s0)
	elseif blade.place and now > since and (current - before).Magnitude < TELEPORT then
		start = before:Lerp(current, math.clamp((t0 - since) / (now - since), 0, 1))
		stop = before:Lerp(current, math.clamp((t1 - since) / (now - since), 0, 1))
	end
	blade.progress = s1
	blade.place, blade.placedAt = current, now
	local from, to = Swing.frame(start, blade.yaw, blade.pitch), Swing.frame(stop, blade.yaw, blade.pitch)

	-- leave out everybody who is too far away for any part of this swing
	table.clear(bodies)
	table.clear(moved)
	table.clear(owners)
	table.clear(ids)
	local reach = def.range + def.radius + Swing.BODY_RADIUS + Swing.BODY_HALF + (stop - start).Magnitude
	for _, other in FighterService.all() do
		if not FighterService.friends(attacker, other) then
			local a = HitboxService.positionAt(other, t0 - blade.rewind)
			local b = HitboxService.positionAt(other, t1 - blade.rewind)
			if (b - stop).Magnitude <= reach + (b - a).Magnitude then
				table.insert(bodies, a)
				table.insert(moved, b)
				table.insert(owners, other)
				table.insert(ids, other.id)
			end
		end
	end
	if #bodies == 0 then
		return
	end
	table.clear(sight)
	eye = to.Position
	for _, contact in Swing.sweep(def, blade.angle, from, to, s0, s1, bodies, moved, ids, blade.log, sees) do
		table.insert(into, {
			victim = owners[contact.index],
			body = moved[contact.index],
			point = contact.point,
			direction = contact.direction,
			last = contact.last,
		})
	end
end

return HitboxService
