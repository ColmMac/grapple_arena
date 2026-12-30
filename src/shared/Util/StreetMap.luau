--!strict
--[[
	The way through the streets of a city, for bots. `streets` in the layout is a map of the ground in squares: `.` can be walked.
	From a goal the distance spreads over the squares once and is kept for a while, because many bots want to go to the same place.
	Pure: no services, no rays.
]]
local StreetMap = {}
StreetMap.__index = StreetMap

export type Streets = { cell: number, x: number, z: number, rows: { string } }

local KEPT = 24 -- goals whose distances are remembered
local AHEAD = 14 -- squares of the way that are looked at for a straight line
local NEAR = 9 -- squares around a place without ground in which some is looked for
local FAR = 1e6

function StreetMap.new(streets: Streets)
	local free: { boolean } = {}
	local wide, high = #streets.rows[1], #streets.rows
	for j, row in streets.rows do
		for i = 1, wide do
			free[(j - 1) * wide + i] = string.byte(row, i) == 46
		end
	end
	return setmetatable({
		cell = streets.cell,
		x = streets.x,
		z = streets.z,
		wide = wide,
		high = high,
		free = free,
		fields = {} :: { [number]: { number } },
		order = {} :: { number },
	}, StreetMap)
end
export type Map = typeof(StreetMap.new({ cell = 1, x = 0, z = 0, rows = { "." } }))

local function squareAt(map: Map, x: number, z: number): (number, number)
	return math.floor((x - map.x) / map.cell) + 1, math.floor((z - map.z) / map.cell) + 1
end

local function walkable(map: Map, i: number, j: number): boolean
	return i >= 1 and j >= 1 and i <= map.wide and j <= map.high and map.free[(j - 1) * map.wide + i]
end

local function middle(map: Map, index: number, y: number): Vector3
	local i, j = (index - 1) % map.wide, (index - 1) // map.wide
	return Vector3.new(map.x + (i + 0.5) * map.cell, y, map.z + (j + 0.5) * map.cell)
end

-- The square of a place, or the nearest one with ground
function StreetMap.square(map: Map, place: Vector3): number?
	local i, j = squareAt(map, place.X, place.Z)
	if walkable(map, i, j) then
		return (j - 1) * map.wide + i
	end
	local best: number?, nearest = nil, math.huge
	for ring = 1, NEAR do
		for dj = -ring, ring do
			for di = -ring, ring do
				if math.max(math.abs(di), math.abs(dj)) == ring and walkable(map, i + di, j + dj) then
					local index = (j + dj - 1) * map.wide + i + di
					local away = (middle(map, index, place.Y) - place).Magnitude
					if away < nearest then
						best, nearest = index, away
					end
				end
			end
		end
		if best then
			return best
		end
	end
	return nil
end

-- Steps from every square to this one
local function field(map: Map, goal: number): { number }
	local known = map.fields[goal]
	if known then
		return known
	end
	local steps = table.create(map.wide * map.high, FAR)
	local queue, head = { goal }, 1
	steps[goal] = 0
	while head <= #queue do
		local at = queue[head]
		head += 1
		local i, next = (at - 1) % map.wide, steps[at] + 1
		for side = 1, 4 do
			local to = if side == 1 then at - map.wide elseif side == 2 then at + map.wide elseif side == 3 then at - 1 else at + 1
			local inside = (side ~= 3 or i > 0) and (side ~= 4 or i < map.wide - 1)
			if inside and map.free[to] and steps[to] > next then
				steps[to] = next
				table.insert(queue, to)
			end
		end
	end
	map.fields[goal] = steps
	table.insert(map.order, goal)
	if #map.order > KEPT then
		map.fields[table.remove(map.order, 1) :: number] = nil
	end
	return steps
end

-- Is there ground all the way between two places?
function StreetMap.straight(map: Map, from: Vector3, to: Vector3): boolean
	local way = Vector3.new(to.X - from.X, 0, to.Z - from.Z)
	local parts = math.ceil(way.Magnitude / (map.cell / 3))
	for k = 1, parts do
		local place = from + way * (k / parts)
		if not walkable(map, squareAt(map, place.X, place.Z)) then
			return false
		end
	end
	return true
end

-- How far it is through the streets, in studs. Endless: there is no way.
function StreetMap.distance(map: Map, from: Vector3, to: Vector3): number
	local start, goal = StreetMap.square(map, from), StreetMap.square(map, to)
	if not start or not goal then
		return math.huge
	end
	local steps = field(map, goal)[start]
	return if steps < FAR then steps * map.cell else math.huge
end

-- The next point to walk to: as far along the way as there is a straight line to. Nil: no way through the streets.
function StreetMap.toward(map: Map, from: Vector3, to: Vector3): Vector3?
	local start, goal = StreetMap.square(map, from), StreetMap.square(map, to)
	if not start or not goal then
		return nil
	end
	local steps = field(map, goal)
	if steps[start] >= FAR then
		return nil
	end
	if StreetMap.straight(map, from, to) then
		return to
	end
	local at, best = start, middle(map, start, from.Y)
	for _ = 1, AHEAD do
		if at == goal then
			break
		end
		local i, nearest = (at - 1) % map.wide, at
		for side = 1, 4 do
			local next = if side == 1 then at - map.wide elseif side == 2 then at + map.wide elseif side == 3 then at - 1 else at + 1
			local inside = (side ~= 3 or i > 0) and (side ~= 4 or i < map.wide - 1)
			if inside and map.free[next] and steps[next] < steps[nearest] then
				nearest = next
			end
		end
		if nearest == at then
			break
		end
		at = nearest
		local place = middle(map, at, from.Y)
		if StreetMap.straight(map, from, place) then
			best = place
		end
	end
	return best
end

return StreetMap
