--!strict
--[[
	Edges a hook can catch in a city: those of the quays, where somebody falls towards the water, and those of the flat roofs.
	Pure: numbers from ArenaLayout (`ledges`, `roofs`) in, points out. Whether the way there is free is for a ray to say.
]]
local Ledges = {}

local BELOW = 0.8 -- studs under the top: there the hook is in the wall and not on the roof
local ASIDE = { 0, 9, -9, 20, -20 } -- studs along the edge from the nearest point of it

export type Spot = { point: Vector3, top: Vector3 } -- where the hook goes, and where a body stands a few studs in

-- The edges of the quays within reach, nearest points first along each. ledges: { x0, z0, x1, z1 }
function Ledges.quays(ledges: { { number } }, height: number, from: Vector3, within: number): { Spot }
	local found: { Spot } = {}
	for _, edge in ledges do
		local a, b = Vector3.new(edge[1], height - BELOW, edge[2]), Vector3.new(edge[3], height - BELOW, edge[4])
		local along = b - a
		local length = along.Magnitude
		local way = along / length
		local middle = (from - a):Dot(way)
		local nearest = a + way * math.clamp(middle, 0, length)
		if (nearest - from).Magnitude <= within then
			local out = Vector3.new(from.X - nearest.X, 0, from.Z - nearest.Z)
			local inward = if out.Magnitude > 0.1 then -out.Unit else Vector3.zero
			for _, aside in ASIDE do
				local at = middle + aside
				if at >= 1 and at <= length - 1 then
					local point = a + way * at
					if (point - from).Magnitude <= within then
						table.insert(found, { point = point, top = point + inward * 4 + Vector3.new(0, 3 + BELOW, 0) })
					end
				end
			end
		end
	end
	return found
end

-- The same for roofs that are not below somebody already. roofs: { x0, z0, x1, z1, y }
function Ledges.roofs(roofs: { { number } }, from: Vector3, within: number): { Spot }
	local found: { Spot } = {}
	for _, roof in roofs do
		local x0, z0, x1, z1, y = roof[1], roof[2], roof[3], roof[4], roof[5]
		if y > from.Y - 2 and y - from.Y < within then
			local x, z = math.clamp(from.X, x0, x1), math.clamp(from.Z, z0, z1)
			local out = Vector3.new(from.X - x, 0, from.Z - z)
			if out.Magnitude > 0.5 and out.Magnitude < within then
				local inward = -out.Unit
				for _, aside in { 0, 7, -7 } do
					local alongX = math.abs(out.Z) >= math.abs(out.X)
					local point = Vector3.new(
						if alongX then math.clamp(x + aside, x0 + 1, x1 - 1) else x,
						y - BELOW,
						if alongX then z else math.clamp(z + aside, z0 + 1, z1 - 1)
					)
					if (point - from).Magnitude <= within then
						local top = point + inward * 4
						top = Vector3.new(math.clamp(top.X, x0 + 1, x1 - 1), y + 3, math.clamp(top.Z, z0 + 1, z1 - 1))
						table.insert(found, { point = point, top = top })
					end
				end
			end
		end
	end
	return found
end

return Ledges
