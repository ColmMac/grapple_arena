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
local Swing = require(ReplicatedStorage.Shared.Util.Swing)
local Types = require(ReplicatedStorage.Shared.Types)

type Fighter = Types.Fighter

local SAMPLES = math.ceil(GameConfig.Net.HistorySeconds * 60) + 4
local TELEPORT = 20 -- studs between two samples: that was a respawn or a correction, so do not look half way
local LONGEST = 0.1 -- seconds of swing worked out in one go; longer hitches are cut up so that spins still count every turn

-- Ring buffer: written in place, so remembering costs no garbage. Vectors are plain values in Luau.
type History = { times: { number }, places: { Vector3 }, head: number, count: number }

-- A swing as this service sees it. CombatService owns it.
export type Blade = {
	def: Types.AttackDef,
	angle: number,
	yaw: number,
	pitch: number,
	progress: number, -- how much of the active phase has been worked out, 0 to 1
	frame: CFrame?, -- where the attacker's aim was then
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
local owners: { Fighter } = {}

local function refilter()
	local ignored: { Instance } = {}
	local folder = workspace:FindFirstChild("Fighters")
	if folder then
		table.insert(ignored, folder)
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
		local current = fighter.root.Position
		return if current == current then current else places[index]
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
	local ahead = Vector3.new(velocity.X, 0, velocity.Z)
	if ahead ~= ahead then
		return position
	elseif ahead.Magnitude > blade.fastest then
		ahead = ahead.Unit * blade.fastest
	end
	return position + ahead * blade.lead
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

--[[
	Moves a blade on to `upTo` (0 to 1 of its active phase) and adds everybody it hits to `into`. Hits are only collected here;
	CombatService applies them after all blades have moved, so two fighters who hit each other in the same frame both land.
]]
function HitboxService.sweep(attacker: Types.Fighter, blade: Blade, upTo: number, now: number, into: { Touch })
	local def = blade.def
	local position = standing(attacker, blade, upTo)
	if position ~= position or upTo <= blade.progress then
		return
	end
	local to = Swing.frame(position, blade.yaw, blade.pitch)
	local from = blade.frame or to
	if (to.Position - from.Position).Magnitude > TELEPORT then
		from = to
	end
	local start = blade.progress
	blade.progress = upTo
	blade.frame = to

	-- leave out everybody who is too far away for any part of this swing
	table.clear(bodies)
	table.clear(owners)
	local reach = def.range + def.radius + Swing.BODY_RADIUS + Swing.BODY_HALF + (to.Position - from.Position).Magnitude
	for _, other in FighterService.all() do
		if other ~= attacker then
			local body = HitboxService.positionAt(other, now - blade.rewind)
			if (body - to.Position).Magnitude <= reach then
				table.insert(bodies, body)
				table.insert(owners, other)
			end
		end
	end
	if #bodies == 0 then
		return
	end

	local pieces = math.max(1, math.ceil((upTo - start) * def.active / LONGEST))
	for piece = 1, pieces do
		local a, b = (piece - 1) / pieces, piece / pieces
		local s0, s1 = start + (upTo - start) * a, start + (upTo - start) * b
		for _, contact in Swing.sweep(def, blade.angle, from:Lerp(to, a), from:Lerp(to, b), s0, s1, bodies) do
			local victim, body = owners[contact.index], bodies[contact.index]
			if HitboxService.reaches(to.Position, body) then
				local counts, last = Swing.counts(def, blade.log, victim.id, contact.s)
				if counts then
					table.insert(into, { victim = victim, body = body, point = contact.point, direction = contact.direction, last = last })
				end
			end
		end
	end
end

return HitboxService
