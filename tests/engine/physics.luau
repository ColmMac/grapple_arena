--!native
--!optimize 2
--[[
	Just enough physics for a fighting game on platforms:
	* assemblies: parts held together by welds, Motor6Ds and AnimationConstraints follow their root part; where a limb is
	  gets worked out when somebody asks
	* raycasts, sphere, block and overlap queries against boxes, wedges, balls and cylinders (a MeshPart counts as its box)
	* characters: gravity, standing at HipHeight, walking, jumping, launches, walls, moving floors, falling out of the world,
	  and the constraints games push characters with (LinearVelocity, VectorForce, AlignOrientation, BodyVelocity)
	The acceleration figures of the Humanoid are estimates, not measurements of the real engine.
]]
local Core = require("./core")
local Data = require("./datatypes")
local Instances = require("./instance")
local M = require("./math")

local vec, V3, CF = M.vec, M.Vector3, M.CFrame
local view, put, method, fire = Instances.view, Instances.put, Instances.method, Core.fire
local SERVER = Core.SERVER
local E = Data.Enum
local sqrt, abs, min, max, floor = math.sqrt, math.abs, math.min, math.max, math.floor
local Physics = {}

local getters, setters, after = Instances.getters, Instances.setters, Instances.after
getters.BasePart, setters.BasePart, after.BasePart = {}, {}, {}

-- assemblies ------------------------------------------------------------------------------------------
local version = 1 -- goes up whenever parts may have been joined, freed or anchored
local JOINTS = { JointInstance = true, WeldConstraint = true, RigidConstraint = true, AnimationConstraint = true }

local function endsOf(st)
	local p = st.props
	if p.Attachment0 or p.Attachment1 then
		local a, b = p.Attachment0, p.Attachment1
		return a and a[1].parent, b and b[1].parent
	end
	return p.Part0, p.Part1
end
local rawCFrame
local function link(self)
	local st = self[1]
	local a, b = endsOf(st)
	if a then
		a[1].jointed = true
	end
	if b then
		b[1].jointed = true
	end
	if st.place ~= "world" or st.props.Enabled == false or not a or not b or a == b then
		a, b = nil, nil
	elseif a[1].place ~= "world" or b[1].place ~= "world" then
		a, b = nil, nil
	end
	local la, lb = st.linkA, st.linkB
	if la == a and lb == b then
		return
	end
	version += 1
	if la then
		la[1].links[self] = nil
		lb[1].links[self] = nil
	end
	st.linkA, st.linkB = a, b
	if a then
		if st.c.name == "WeldConstraint" then -- keeps the parts as they are now
			st.offset = Physics.cframeOf(a[1]):Inverse() * Physics.cframeOf(b[1])
		end
		a[1].links = a[1].links or {}
		b[1].links = b[1].links or {}
		a[1].links[self], b[1].links[self] = b, a
	end
end
for class, keys in
	{
		JointInstance = { "Part0", "Part1", "Enabled" },
		WeldConstraint = { "Part0", "Part1", "Enabled" },
		Constraint = { "Attachment0", "Attachment1", "Enabled" },
	}
do
	after[class] = after[class] or {}
	for _, key in keys do
		after[class][key] = function(self)
			if JOINTS[self[1].c.name] or self[1].c.isA.JointInstance then
				link(self)
			end
		end
	end
end

local function massOf(st)
	local s = view(st, "Size", SERVER)
	local custom = st.props.CustomPhysicalProperties
	return if view(st, "Massless", SERVER) then 0 else s.X * s.Y * s.Z * (if custom then custom.Density else 0.7)
end
local function solve(start)
	-- everything joined to this part
	local group, seen = { start }, { [start] = true }
	local at = 1
	while group[at] do
		for joint, other in group[at].links or {} do
			local o = other[1]
			if not seen[o] and not (joint[1].realm and joint[1].realm ~= start.realm) then
				seen[o] = true
				if not o.props.Anchored or #group == 1 then
					table.insert(group, o)
				end
			end
		end
		at += 1
	end
	local root, best = start, -math.huge
	for _, st in group do
		local rank = if st.props.Anchored
			then 1e9
			elseif st.props.Name == "HumanoidRootPart" then 1e8
			else view(st, "RootPriority", SERVER) * 1e6 + massOf(st)
		if rank > best or (rank == best and st.id < root.id) then
			root, best = st, rank
		end
	end
	for _, st in group do
		st.solved, st.root, st.via, st.from = version, root, nil, nil
	end
	local order, done = { root }, { [root] = true }
	at = 1
	while order[at] do
		local st = order[at]
		for joint, other in st.links or {} do
			local o = other[1]
			if not done[o] and seen[o] and not o.props.Anchored then
				done[o] = true
				o.via, o.from, o.forward = joint[1], st, joint[1].linkA[1] == st
				table.insert(order, o)
			end
		end
		at += 1
	end
	root.assembly = order
end
local function relative(joint, realm)
	local c = joint.c.name
	if c == "WeldConstraint" then
		return joint.offset
	elseif joint.c.isA.JointInstance then
		local c0, c1 = view(joint, "C0", realm), view(joint, "C1", realm)
		if joint.c1Of ~= c1 then
			joint.c1Of, joint.c1Inverse = c1, c1:Inverse()
		end
		if joint.c.isA.Motor6D then
			return c0 * view(joint, "Transform", realm) * joint.c1Inverse
		end
		return c0 * joint.c1Inverse
	end
	local c0, c1 = view(joint.props.Attachment0[1], "CFrame", realm), view(joint.props.Attachment1[1], "CFrame", realm)
	if joint.c1Of ~= c1 then
		joint.c1Of, joint.c1Inverse = c1, c1:Inverse()
	end
	if c == "AnimationConstraint" then
		return c0 * view(joint, "Transform", realm) * joint.c1Inverse
	end
	return c0 * joint.c1Inverse
end
function rawCFrame(st, realm)
	local over = st.over and st.over[realm]
	return over and over.props.CFrame or st.props.CFrame or CF.identity
end
local function cframeOf(st, realm)
	realm = realm or Core.current
	if not st.links or st.place ~= "world" then
		return rawCFrame(st, realm)
	end
	if st.solved ~= version then
		solve(st)
	end
	local via = st.via
	if not via then
		return rawCFrame(st, realm)
	end
	local rel = relative(via, realm)
	return cframeOf(st.from, realm) * (if st.forward then rel else rel:Inverse())
end
Physics.cframeOf = cframeOf
local function rootOf(st)
	if not st.links or st.place ~= "world" then
		return st
	end
	if st.solved ~= version then
		solve(st)
	end
	return st.root
end
Physics.rootOf = rootOf
Physics.selfOf = setmetatable({}, { __mode = "k" }) -- state -> instance

-- colliders ---------------------------------------------------------------------------------------------
local CELL = 16
local grid: { [number]: { any } } = {}
local dynamic: { [any]: boolean } = {} -- parts that move or that a client sees elsewhere: always looked at
local dynamicList: { any }? = nil -- the same in a fixed order, so that a run can be repeated
local loose: { [any]: boolean } = {} -- unanchored parts that are not part of a character
local dirty: { [any]: boolean } = {}
local characters: { [any]: any } = {} -- model -> record
Physics.characters = characters
local stamp = 0

local BOX, BALL, CYLINDER, WEDGE = 1, 2, 3, 4
local function shapeOf(st)
	local class = st.c.name
	if class == "Part" or class == "SpawnLocation" or class == "Seat" then
		local shape = view(st, "Shape", SERVER)
		local name = shape and shape.Name
		return if name == "Ball" then BALL elseif name == "Cylinder" then CYLINDER elseif name == "Wedge" then WEDGE else BOX
	end
	return if class == "WedgePart" then WEDGE else BOX
end
local function entryFor(self, realm, at)
	local st = self[1]
	local cf = at or cframeOf(st, realm)
	local size = view(st, "Size", realm)
	local hx, hy, hz = size.X / 2, size.Y / 2, size.Z / 2
	local kind = shapeOf(st)
	if kind == BALL then
		local r = min(hx, hy, hz)
		hx, hy, hz = r, r, r
	elseif kind == CYLINDER then
		local r = min(hy, hz)
		hy, hz = r, r
	end
	local ex = abs(cf.a) * hx + abs(cf.b) * hy + abs(cf.c) * hz
	local ey = abs(cf.d) * hx + abs(cf.e) * hy + abs(cf.f) * hz
	local ez = abs(cf.g) * hx + abs(cf.h) * hy + abs(cf.i) * hz
	return {
		self = self,
		st = st,
		kind = kind,
		cf = cf,
		hx = hx,
		hy = hy,
		hz = hz,
		x0 = cf.X - ex,
		x1 = cf.X + ex,
		y0 = cf.Y - ey,
		y1 = cf.Y + ey,
		z0 = cf.Z - ez,
		z1 = cf.Z + ez,
		collide = view(st, "CanCollide", realm) == true,
		query = view(st, "CanQuery", realm) ~= false,
		group = view(st, "CollisionGroup", realm) or "Default",
		stamp = 0,
	}
end
Physics.entryFor = entryFor
local function removeFromGrid(st)
	for _, key in st.cells or {} do
		local list = grid[key]
		local i = table.find(list, st.entry)
		if i then
			list[i] = list[#list]
			list[#list] = nil
		end
	end
	st.cells = nil
end
local function characterOf(self)
	local at = self[1].parent
	while at do
		if characters[at] then
			return characters[at]
		end
		at = at[1].parent
	end
	return nil
end
Physics.characterOf = characterOf
local function setDynamic(self)
	dynamic[self], dynamicList = true, nil
end
local function byAge(a, b)
	return a[1].id < b[1].id
end
local function sorted(set)
	local list = {}
	for self in set do
		table.insert(list, self)
	end
	table.sort(list, byAge)
	return list
end
local function refresh(self)
	local st = self[1]
	if st.cells then
		removeFromGrid(st)
	end
	st.entry = nil
	if dynamic[self] then
		dynamic[self], dynamicList = nil, nil
	end
	loose[self] = nil
	if st.place ~= "world" or st.c.name == "Terrain" then
		return
	end
	local ch = characterOf(self)
	if ch then
		ch.parts = nil
		return
	end
	local over = st.over ~= nil
	if not over and not (view(st, "CanCollide", SERVER) or view(st, "CanQuery", SERVER) or st.touchable) then
		if not st.props.Anchored then
			loose[self] = true
		end
		return
	end
	if not st.props.Anchored then
		loose[self] = true
		setDynamic(self)
		return
	end
	st.moves = (st.moves or 0) + 1
	if over or st.moves > 8 then
		setDynamic(self)
		return
	end
	local entry = entryFor(self, st.realm or SERVER)
	st.entry = entry
	local cx0, cx1, cz0, cz1 = floor(entry.x0 / CELL), floor(entry.x1 / CELL), floor(entry.z0 / CELL), floor(entry.z1 / CELL)
	if (cx1 - cx0 + 1) * (cz1 - cz0 + 1) > 900 then
		setDynamic(self)
		return
	end
	local cells = {}
	for cx = cx0, cx1 do
		for cz = cz0, cz1 do
			local key = cx * 8192 + cz
			local list = grid[key]
			if not list then
				list = {}
				grid[key] = list
			end
			table.insert(list, entry)
			table.insert(cells, key)
		end
	end
	st.cells = cells
end
local function flush()
	while next(dirty) do
		local list = dirty
		dirty = {}
		for _, self in sorted(list) do
			refresh(self)
		end
	end
end
Physics.flush = flush
local function touch(self)
	if self[1].place == "world" or self[1].entry or self[1].cells then
		dirty[self] = true
	end
end
for _, key in { "Size", "CanCollide", "CanQuery", "Shape", "CollisionGroup" } do
	after.BasePart[key] = touch
end
after.Part = { Shape = touch }
after.BasePart.Anchored = function(self)
	version += 1
	touch(self)
end

table.insert(Instances.onPlace, function(self, st, _, old)
	local isA = st.c.isA
	if isA.BasePart then
		Physics.selfOf[st] = self
		dirty[self] = true
		if st.links then
			version += 1
		end
		if st.jointed then
			Physics.relink = true
		end
	elseif isA.JointInstance or JOINTS[st.c.name] then
		Physics.pendingLinks[self] = true
		Physics.relink = true
	elseif isA.Humanoid and (st.place == "world" or old == "world") then
		Physics.rescan = true
	end
end)
-- Joints connect once the whole tree they came with is in place, which is what happens in Roblox too
Physics.pendingLinks = setmetatable({}, { __mode = "k" }) :: any
Physics.joints = setmetatable({}, { __mode = "k" }) :: any
local function settle()
	if Physics.relink then
		Physics.relink = false
		for joint in Physics.pendingLinks do
			Physics.joints[joint] = true
		end
		table.clear(Physics.pendingLinks)
		for joint in Physics.joints do
			if joint[1].destroyed then
				Physics.joints[joint] = nil
			end
			link(joint)
		end
	end
	if Physics.rescan then
		Physics.rescan = false
		Physics.findCharacters()
	end
end
Physics.settle = settle
-- What was joined keeps the place it had when it leaves the world
function Physics.bake(self)
	settle()
	local spots = {}
	Instances.walk(self, function(each)
		local st = each[1]
		if st.links and st.c.isA.BasePart then
			spots[st] = cframeOf(st, SERVER)
		end
	end)
	for st, cf in spots do
		st.props.CFrame = cf
	end
end
Instances.beforeLeave = Physics.bake
Instances.onCopy = function(st, copy, realm)
	if st.links and st.c.isA.BasePart then
		copy.props.CFrame = cframeOf(st, realm)
	end
end

-- geometry ------------------------------------------------------------------------------------------------
-- The ray o + d*t against one collider: t from 0 to `limit`, and the normal in the world. A ray that starts inside misses.
local function cast(e, ox, oy, oz, dx, dy, dz, fat, limit)
	local cf = e.cf
	local px, py, pz = ox - cf.X, oy - cf.Y, oz - cf.Z
	local a, b, c, d, f5, f, g, h, i = cf.a, cf.b, cf.c, cf.d, cf.e, cf.f, cf.g, cf.h, cf.i
	local lx, ly, lz = a * px + d * py + g * pz, b * px + f5 * py + h * pz, c * px + f * py + i * pz
	local vx, vy, vz = a * dx + d * dy + g * dz, b * dx + f5 * dy + h * dz, c * dx + f * dy + i * dz
	local hx, hy, hz = e.hx + fat, e.hy + fat, e.hz + fat
	local t, nx, ny, nz = nil, 0, 0, 0
	local kind = e.kind
	if kind == BOX then
		local near, far, axis = -math.huge, math.huge, 0
		if abs(vx) < 1e-12 then
			if abs(lx) > hx then
				return nil
			end
		else
			local t1, t2 = (-hx - lx) / vx, (hx - lx) / vx
			if t1 > t2 then
				t1, t2 = t2, t1
			end
			if t1 > near then
				near, axis = t1, 1
			end
			far = min(far, t2)
		end
		if abs(vy) < 1e-12 then
			if abs(ly) > hy then
				return nil
			end
		else
			local t1, t2 = (-hy - ly) / vy, (hy - ly) / vy
			if t1 > t2 then
				t1, t2 = t2, t1
			end
			if t1 > near then
				near, axis = t1, 2
			end
			far = min(far, t2)
		end
		if abs(vz) < 1e-12 then
			if abs(lz) > hz then
				return nil
			end
		else
			local t1, t2 = (-hz - lz) / vz, (hz - lz) / vz
			if t1 > t2 then
				t1, t2 = t2, t1
			end
			if t1 > near then
				near, axis = t1, 3
			end
			far = min(far, t2)
		end
		if near > far or near < 0 or near > limit then
			return nil
		end
		t = near
		if axis == 1 then
			nx = if vx > 0 then -1 else 1
		elseif axis == 2 then
			ny = if vy > 0 then -1 else 1
		else
			nz = if vz > 0 then -1 else 1
		end
	elseif kind == BALL then
		local A = vx * vx + vy * vy + vz * vz
		local B = lx * vx + ly * vy + lz * vz
		local disc = B * B - A * (lx * lx + ly * ly + lz * lz - hx * hx)
		if A < 1e-12 or disc < 0 then
			return nil
		end
		t = (-B - sqrt(disc)) / A
		if t < 0 or t > limit then
			return nil
		end
		nx, ny, nz = (lx + vx * t) / hx, (ly + vy * t) / hx, (lz + vz * t) / hx
	elseif kind == CYLINDER then -- stands along its own X axis
		local best = nil
		local A = vy * vy + vz * vz
		if A > 1e-12 then
			local B = ly * vy + lz * vz
			local disc = B * B - A * (ly * ly + lz * lz - hy * hy)
			if disc < 0 then
				return nil
			end
			local side = (-B - sqrt(disc)) / A
			if side >= 0 and side <= limit and abs(lx + vx * side) <= hx then
				best, ny, nz = side, (ly + vy * side) / hy, (lz + vz * side) / hy
			end
		end
		if abs(vx) > 1e-12 then
			local cap = ((if vx > 0 then -hx else hx) - lx) / vx
			local y, z = ly + vy * cap, lz + vz * cap
			if cap >= 0 and cap <= limit and y * y + z * z <= hy * hy and (best == nil or cap < best) then
				best, nx, ny, nz = cap, if vx > 0 then -1 else 1, 0, 0
			end
		end
		if best == nil then
			return nil
		end
		t = best
	else -- a wedge: low at the front (-Z), high at the back
		local slope = 1 / sqrt(hy * hy + hz * hz)
		local near, far = -math.huge, math.huge
		for side = 1, 5 do
			local qx, qy, qz, w = 0, 0, 0, 0
			if side == 1 then
				qx, w = 1, hx
			elseif side == 2 then
				qx, w = -1, hx
			elseif side == 3 then
				qy, w = -1, hy
			elseif side == 4 then
				qz, w = 1, hz
			else
				qy, qz, w = hz * slope, -hy * slope, fat
			end
			local speed = qx * vx + qy * vy + qz * vz
			-- the edge belongs to the wedge even after rounding: two that touch must not let a ray through between them
			local gap = w + 1e-4 - (qx * lx + qy * ly + qz * lz)
			if abs(speed) < 1e-12 then
				if gap < 0 then
					return nil
				end
			else
				local cross = gap / speed
				if speed < 0 then
					if cross > near then
						near, nx, ny, nz = cross, qx, qy, qz
					end
				else
					far = min(far, cross)
				end
			end
		end
		if near > far or near < 0 or near > limit then
			return nil
		end
		t = near
	end
	return t, a * nx + b * ny + c * nz, d * nx + f5 * ny + f * nz, g * nx + h * ny + i * nz
end
-- The nearest point of a collider to a point, and whether the point is inside
local function closest(e, x, y, z)
	local cf = e.cf
	local px, py, pz = x - cf.X, y - cf.Y, z - cf.Z
	local lx = cf.a * px + cf.d * py + cf.g * pz
	local ly = cf.b * px + cf.e * py + cf.h * pz
	local lz = cf.c * px + cf.f * py + cf.i * pz
	local cx, cy, cz
	local kind = e.kind
	if kind == BALL then
		local m = sqrt(lx * lx + ly * ly + lz * lz)
		local k = if m > e.hx then e.hx / m else 1
		cx, cy, cz = lx * k, ly * k, lz * k
	elseif kind == CYLINDER then
		cx = math.clamp(lx, -e.hx, e.hx)
		local m = sqrt(ly * ly + lz * lz)
		local k = if m > e.hy then e.hy / m else 1
		cy, cz = ly * k, lz * k
	else
		cx, cy, cz = math.clamp(lx, -e.hx, e.hx), math.clamp(ly, -e.hy, e.hy), math.clamp(lz, -e.hz, e.hz)
		if kind == WEDGE then
			local s = 1 / sqrt(e.hy * e.hy + e.hz * e.hz)
			local over = (cy * e.hz - cz * e.hy) * s
			if over > 0 then
				cy -= over * e.hz * s
				cz += over * e.hy * s
			end
		end
	end
	local inside = cx == lx and cy == ly and cz == lz
	if inside then -- out through the nearest side
		local gx, gy, gz = e.hx - abs(lx), e.hy - abs(ly), e.hz - abs(lz)
		if gx <= gy and gx <= gz then
			cx = if lx < 0 then -e.hx else e.hx
		elseif gy <= gz then
			cy = if ly < 0 then -e.hy else e.hy
		else
			cz = if lz < 0 then -e.hz else e.hz
		end
	end
	return cf.X + cf.a * cx + cf.b * cy + cf.c * cz,
		cf.Y + cf.d * cx + cf.e * cy + cf.f * cz,
		cf.Z + cf.g * cx + cf.h * cy + cf.i * cz,
		inside
end

-- Everything whose bounds touch this box, as the realm sees it. The list is reused: finish with it before asking again.
local found = {}
local function gather(realm, x0, x1, y0, y1, z0, z1)
	table.clear(found)
	stamp += 1
	for cx = floor(x0 / CELL), floor(x1 / CELL) do
		for cz = floor(z0 / CELL), floor(z1 / CELL) do
			local list = grid[cx * 8192 + cz]
			if list then
				for _, e in list do
					if e.stamp ~= stamp then
						e.stamp = stamp
						if e.x0 <= x1 and e.x1 >= x0 and e.y0 <= y1 and e.y1 >= y0 and e.z0 <= z1 and e.z1 >= z0 then
							local owner = e.st.realm
							if owner == nil or owner == realm then
								table.insert(found, e)
							end
						end
					end
				end
			end
		end
	end
	if not dynamicList then
		dynamicList = sorted(dynamic)
	end
	for _, self in dynamicList :: { any } do
		local st = self[1]
		local owner = st.realm
		if owner == nil or owner == realm then
			local e = st.entry
			local over = st.over and st.over[realm]
			if over and over.hidden then
				continue
			end
			if over or not e or st.links or not st.props.Anchored then
				e = entryFor(self, realm)
				if not over then
					st.entry = e
				end
			end
			if e.x0 <= x1 and e.x1 >= x0 and e.y0 <= y1 and e.y1 >= y0 and e.z0 <= z1 and e.z1 >= z0 then
				table.insert(found, e)
			end
		end
	end
	return found
end

-- collision groups
local groups = { Default = true }
local apart = {} -- "A|B" = true: do not collide
Physics.groups = groups
local function together(a, b)
	return not apart[`{a}|{b}`]
end
Physics.together = together
function Physics.setTogether(a, b, on)
	apart[`{a}|{b}`] = not on or nil
	apart[`{b}|{a}`] = not on or nil
end

local function filterOf(params, what)
	local set, include = {}, false
	if params then
		local kind = Data.typeof(params)
		if kind ~= what then
			error(`Unable to cast {kind} to {what}`, 3)
		end
		for _, item in params.FilterDescendantsInstances do
			if not Instances.isInstance(item) then
				error("FilterDescendantsInstances must hold Instances", 3)
			end
			set[item] = true
		end
		include = params.FilterType.Name == "Include"
	end
	local empty = next(set) == nil
	local group = if params then params.CollisionGroup else "Default"
	local solidOnly = params ~= nil and params.RespectCanCollide
	return function(e)
		if solidOnly then
			if not e.collide then
				return false
			end
		elseif not e.query then
			return false
		end
		if group ~= "Default" or e.group ~= "Default" then
			if not together(group, e.group) then
				return false
			end
		end
		if empty then
			return not include
		end
		local at = e.self
		while at do
			if set[at] then
				return include
			end
			at = at[1].parent
		end
		return not include
	end
end
local function partsOf(ch)
	if not ch.parts then
		local list = {}
		Instances.walk(ch.model, function(each)
			if each[1].c.isA.BasePart then
				table.insert(list, each)
			end
		end)
		ch.parts = list
	end
	return ch.parts
end
Physics.partsOf = partsOf

local function castWorld(realm, origin, direction, fat, accept)
	settle()
	flush()
	local ox, oy, oz, dx, dy, dz = origin.X, origin.Y, origin.Z, direction.X, direction.Y, direction.Z
	local best, hit, nx, ny, nz = 1, nil, 0, 0, 0
	local length = sqrt(dx * dx + dz * dz)
	-- long rays are walked in pieces, so that only the cells along them are looked at
	local pieces = max(1, math.ceil(length / 48))
	for piece = 1, pieces do
		local t0, t1 = (piece - 1) / pieces, piece / pieces
		if t0 > best then
			break
		end
		local ax, ay, az, bx, by, bz = ox + dx * t0, oy + dy * t0, oz + dz * t0, ox + dx * t1, oy + dy * t1, oz + dz * t1
		for _, e in
			gather(realm, min(ax, bx) - fat, max(ax, bx) + fat, min(ay, by) - fat, max(ay, by) + fat, min(az, bz) - fat, max(az, bz) + fat)
		do
			local t, x, y, z = cast(e, ox, oy, oz, dx, dy, dz, fat, best)
			if t and (t < best or hit == nil) and accept(e) then
				best, hit, nx, ny, nz = t, e, x, y, z
			end
		end
	end
	for model, ch in characters do
		local owner = model[1].realm
		if owner == nil or owner == realm then
			local p = rawCFrame(ch.rst, realm)
			local l2 = dx * dx + dy * dy + dz * dz
			local k = if l2 > 0 then math.clamp(((p.X - ox) * dx + (p.Y - oy) * dy + (p.Z - oz) * dz) / l2, 0, 1) else 0
			local gx, gy, gz = ox + dx * k - p.X, oy + dy * k - p.Y, oz + dz * k - p.Z
			local reach = 9 + fat
			if gx * gx + gy * gy + gz * gz < reach * reach then
				for _, part in partsOf(ch) do
					local e = entryFor(part, realm)
					local t, x, y, z = cast(e, ox, oy, oz, dx, dy, dz, fat, best)
					if t and (t < best or hit == nil) and accept(e) then
						best, hit, nx, ny, nz = t, e, x, y, z
					end
				end
			end
		end
	end
	return hit, best, nx, ny, nz
end
Physics.castWorld = castWorld
local function answer(origin, direction, hit, t, nx, ny, nz, fat)
	if not hit then
		return nil
	end
	local normal = vec(nx, ny, nz)
	return Data.raycastResult({
		Instance = hit.self,
		Position = origin + direction * t - normal * fat,
		Normal = normal,
		Distance = direction.Magnitude * t,
		Material = view(hit.st, "Material", SERVER),
	})
end
Physics.counts = { casts = 0 }
local function rayMethod(self, origin, direction, params)
	if not M.isVec(origin) or not M.isVec(direction) then
		error("Raycast(origin: Vector3, direction: Vector3, params) got something else", 2)
	end
	if direction.Magnitude > 15000 then
		table.insert(Core.warnings, "a ray longer than 15000 studs finds nothing in Roblox")
	end
	Physics.counts.casts += 1
	local hit, t, nx, ny, nz = castWorld(Core.current, origin, direction, 0, filterOf(params, "RaycastParams"))
	return answer(origin, direction, hit, t, nx, ny, nz, 0)
end
method("WorldRoot", "Raycast", rayMethod)
method("WorldRoot", "BulkMoveTo", function(_, parts, frames)
	assert(#parts == #frames, "BulkMoveTo: partList and cframeList must be the same size")
	for i, part in parts do
		part.CFrame = frames[i]
	end
end)
method("WorldRoot", "Spherecast", function(_, origin, radius, direction, params)
	if not M.isVec(origin) or type(radius) ~= "number" or not M.isVec(direction) then
		error("Spherecast(position, radius, direction, params) got something else", 2)
	end
	local hit, t, nx, ny, nz = castWorld(Core.current, origin, direction, radius, filterOf(params, "RaycastParams"))
	return answer(origin, direction, hit, t, nx, ny, nz, radius)
end)
method("WorldRoot", "Blockcast", function(_, cframe, size, direction, params)
	if not M.isCF(cframe) or not M.isVec(size) or not M.isVec(direction) then
		error("Blockcast(cframe, size, direction, params) got something else", 2)
	end
	local fat = min(size.X, size.Y, size.Z) / 2
	local hit, t, nx, ny, nz = castWorld(Core.current, cframe.Position, direction, fat, filterOf(params, "RaycastParams"))
	return answer(cframe.Position, direction, hit, t, nx, ny, nz, fat)
end)

-- boxes against boxes: separating axes
local function boxesMeet(e, cf, size)
	local a, b = e.cf, cf
	local ha, hb = { e.hx, e.hy, e.hz }, { size.X / 2, size.Y / 2, size.Z / 2 }
	local A = { a.RightVector, a.UpVector, a.ZVector }
	local B = { b.RightVector, b.UpVector, b.ZVector }
	local d = b.Position - a.Position
	local function split(axis)
		if axis.Magnitude < 1e-6 then
			return false
		end
		local ra, rb = 0, 0
		for i = 1, 3 do
			ra += ha[i] * abs(axis:Dot(A[i]))
			rb += hb[i] * abs(axis:Dot(B[i]))
		end
		return abs(d:Dot(axis)) > ra + rb
	end
	for i = 1, 3 do
		if split(A[i]) or split(B[i]) then
			return false
		end
		for j = 1, 3 do
			if split(A[i]:Cross(B[j])) then
				return false
			end
		end
	end
	return true
end
local function overlap(realm, params, x0, x1, y0, y1, z0, z1, test)
	settle()
	flush()
	local accept = filterOf(params, "OverlapParams")
	local limit = if params and params.MaxParts > 0 then params.MaxParts else math.huge
	local out = {}
	for _, e in table.clone(gather(realm, x0, x1, y0, y1, z0, z1)) do
		if #out < limit and accept(e) and test(e) then
			table.insert(out, e.self)
		end
	end
	for model, ch in characters do
		if model[1].realm == nil or model[1].realm == realm then
			local p = rawCFrame(ch.rst, realm)
			if p.X > x0 - 8 and p.X < x1 + 8 and p.Y > y0 - 8 and p.Y < y1 + 8 and p.Z > z0 - 8 and p.Z < z1 + 8 then
				for _, part in partsOf(ch) do
					local e = entryFor(part, realm)
					if #out < limit and accept(e) and test(e) then
						table.insert(out, part)
					end
				end
			end
		end
	end
	return out
end
method("WorldRoot", "GetPartBoundsInBox", function(_, cf, size, params)
	if not M.isCF(cf) or not M.isVec(size) then
		error("GetPartBoundsInBox(cframe, size, params) got something else", 2)
	end
	local r = size.Magnitude / 2
	return overlap(Core.current, params, cf.X - r, cf.X + r, cf.Y - r, cf.Y + r, cf.Z - r, cf.Z + r, function(e)
		return boxesMeet(e, cf, size)
	end)
end)
method("WorldRoot", "GetPartBoundsInRadius", function(_, p, r, params)
	if not M.isVec(p) or type(r) ~= "number" then
		error("GetPartBoundsInRadius(position, radius, params) got something else", 2)
	end
	return overlap(Core.current, params, p.X - r, p.X + r, p.Y - r, p.Y + r, p.Z - r, p.Z + r, function(e)
		local x, y, z, inside = closest(e, p.X, p.Y, p.Z)
		return inside or (x - p.X) ^ 2 + (y - p.Y) ^ 2 + (z - p.Z) ^ 2 <= r * r
	end)
end)
method("WorldRoot", "GetPartsInPart", function(self, part, params)
	local list = self:GetPartBoundsInBox(part.CFrame, part.Size, params)
	local at = table.find(list, part)
	if at then
		table.remove(list, at)
	end
	return list
end)

-- parts: what scripts read and write ---------------------------------------------------------------------------
-- A client may move what it simulates: its own character. That is seen by everyone.
local function shares(root, realm)
	if realm.isServer then
		return false
	end
	local ch = root.character
	return ch ~= nil and ch.owner == realm
end
Physics.shares = shares
local function deg(x, y, z)
	return vec(math.deg(x), math.deg(y), math.deg(z))
end
local G, S = getters.BasePart, setters.BasePart
function G.CFrame(_, st)
	settle()
	return cframeOf(st, Core.current)
end
function G.Position(_, st)
	settle()
	local cf = cframeOf(st, Core.current)
	return vec(cf.X, cf.Y, cf.Z)
end
function G.Orientation(_, st)
	return deg(G.CFrame(nil, st):ToOrientation())
end
function G.Rotation(_, st)
	return deg(G.CFrame(nil, st):ToEulerAnglesXYZ())
end
function G.ExtentsCFrame(_, st)
	return G.CFrame(nil, st)
end
function G.AssemblyRootPart(_, st)
	settle()
	return Physics.selfOf[rootOf(st)]
end
local function assemblyMass(st)
	local root = rootOf(st)
	local total = massOf(root)
	for _, other in root.assembly or {} do
		if other ~= root then
			total += massOf(other)
		end
	end
	return max(total, 0.01)
end
Physics.assemblyMass = assemblyMass
function G.AssemblyMass(_, st)
	settle()
	return assemblyMass(st)
end
function G.Mass(_, st)
	return massOf(st)
end
function G.AssemblyCenterOfMass(_, st)
	settle()
	return cframeOf(rootOf(st), Core.current).Position
end
function G.AssemblyLinearVelocity(_, st)
	settle()
	return view(rootOf(st), "AssemblyLinearVelocity", Core.current) or V3.zero
end
function G.AssemblyAngularVelocity(_, st)
	settle()
	return view(rootOf(st), "AssemblyAngularVelocity", Core.current) or V3.zero
end
G.Velocity, G.RotVelocity = G.AssemblyLinearVelocity, G.AssemblyAngularVelocity

function S.CFrame(self, st, value)
	settle()
	local realm = Core.current
	local root = rootOf(st)
	if root ~= st then
		value = value * cframeOf(st, realm):Inverse() * cframeOf(root, realm)
		self = Physics.selfOf[root]
	end
	put(self, root, "CFrame", value, shares(root, realm))
	if root.place == "world" then
		if dynamic[self] then
			root.entry = nil
		elseif root.cells or (root.over and not root.character) then
			dirty[self] = true
		end
	end
end
function S.Position(self, st, value)
	S.CFrame(self, st, cframeOf(st, Core.current).Rotation + value)
end
function S.Orientation(self, st, value)
	S.CFrame(self, st, CF.fromOrientation(math.rad(value.X), math.rad(value.Y), math.rad(value.Z)) + cframeOf(st, Core.current).Position)
end
function S.Rotation(self, st, value)
	S.CFrame(self, st, CF.Angles(math.rad(value.X), math.rad(value.Y), math.rad(value.Z)) + cframeOf(st, Core.current).Position)
end
function S.AssemblyLinearVelocity(_, st, value)
	settle()
	local root = rootOf(st)
	put(Physics.selfOf[root] or _, root, "AssemblyLinearVelocity", value, shares(root, Core.current))
end
function S.AssemblyAngularVelocity(_, st, value)
	settle()
	local root = rootOf(st)
	put(Physics.selfOf[root] or _, root, "AssemblyAngularVelocity", value, shares(root, Core.current))
end
S.Velocity, S.RotVelocity = S.AssemblyLinearVelocity, S.AssemblyAngularVelocity
function S.BrickColor(self, st, value)
	put(self, st, "BrickColor", value)
	put(self, st, "Color", value.Color)
end

method("BasePart", "GetMass", function(self)
	return massOf(self[1])
end)
method("BasePart", "GetVelocityAtPosition", function(self)
	return self.AssemblyLinearVelocity
end)
method("BasePart", "ApplyImpulse", function(self, impulse)
	self.AssemblyLinearVelocity += impulse / self.AssemblyMass
end)
method("BasePart", "ApplyImpulseAtPosition", function(self, impulse)
	self:ApplyImpulse(impulse)
end)
method("BasePart", "ApplyAngularImpulse", function() end)
method("BasePart", "CanSetNetworkOwnership", function(self)
	return not self.Anchored
end)
method("BasePart", "SetNetworkOwner", function(self, player)
	if not Core.current.isServer then
		error("Network Ownership API can only be called from the Server", 2)
	elseif self[1].place ~= "world" then
		error("Can only call Network Ownership API on a part that is descendent of Workspace", 2)
	elseif self.AssemblyRootPart.Anchored then
		error("Can only call Network Ownership API on a part that is unanchored", 2)
	end
	settle()
	local root = rootOf(self[1])
	root.owned, root.owner = true, player
	if root.character then
		root.character.owner = if player then player[1].client else SERVER
		root.character.ownerSet = true
	end
end)
method("BasePart", "SetNetworkOwnershipAuto", function(self)
	rootOf(self[1]).owned = nil
end)
method("BasePart", "GetNetworkOwner", function(self)
	settle()
	local root = rootOf(self[1])
	return root.owner or (root.character and root.character.player) or nil
end)
method("BasePart", "GetNetworkOwnershipAuto", function(self)
	return not rootOf(self[1]).owned
end)
method("BasePart", "GetConnectedParts", function(self)
	settle()
	local out = {}
	for _, st in rootOf(self[1]).assembly or { self[1] } do
		table.insert(out, Physics.selfOf[st])
	end
	return out
end)
method("BasePart", "GetJoints", function(self)
	settle()
	local out = {}
	for joint in self[1].links or {} do
		table.insert(out, joint)
	end
	return out
end)
method("BasePart", "GetTouchingParts", function(self)
	return self[1].place == "world" and Physics.workspace:GetPartsInPart(self) or {}
end)
method("BasePart", "GetClosestPointOnSurface", function(self, p)
	return vec(closest(entryFor(self, Core.current), p.X, p.Y, p.Z))
end)
method("BasePart", "BreakJoints", function() end)
method("BasePart", "MakeJoints", function() end)
method("BasePart", "CanCollideWith", function(self, other)
	return self.CanCollide and other.CanCollide and together(self.CollisionGroup, other.CollisionGroup)
end)
Instances.onEvent.Touched = function(st, signal)
	signal.onChange = function()
		st.touchable = #signal.handlers > 0
		local self = Physics.selfOf[st]
		if self then
			Physics.touchable[self] = st.touchable or nil
		end
	end
end
Physics.touchable = {} :: { [any]: boolean }

-- attachments
getters.Attachment, setters.Attachment = {}, {}
local GA, SA = getters.Attachment, setters.Attachment
local function worldOf(st)
	local own = view(st, "CFrame", Core.current)
	local parent = st.parent
	if not parent then
		return own
	elseif parent[1].c.isA.Attachment then
		return worldOf(parent[1]) * own
	elseif parent[1].c.isA.BasePart then
		return G.CFrame(nil, parent[1]) * own
	end
	return own
end
function GA.WorldCFrame(_, st)
	return worldOf(st)
end
function GA.WorldPosition(_, st)
	return worldOf(st).Position
end
function GA.WorldOrientation(_, st)
	return deg(worldOf(st):ToOrientation())
end
function GA.WorldAxis(_, st)
	return worldOf(st).RightVector
end
function GA.WorldSecondaryAxis(_, st)
	return worldOf(st).UpVector
end
function GA.Position(_, st)
	return view(st, "CFrame", Core.current).Position
end
function GA.Orientation(_, st)
	return deg(view(st, "CFrame", Core.current):ToOrientation())
end
function GA.Axis(_, st)
	return view(st, "CFrame", Core.current).RightVector
end
function GA.SecondaryAxis(_, st)
	return view(st, "CFrame", Core.current).UpVector
end
local function base(st)
	return worldOf(st) * view(st, "CFrame", Core.current):Inverse()
end
function SA.WorldCFrame(self, st, value)
	put(self, st, "CFrame", base(st):Inverse() * value)
end
function SA.WorldPosition(self, st, value)
	put(self, st, "CFrame", view(st, "CFrame", Core.current).Rotation + base(st):PointToObjectSpace(value))
end
function SA.Position(self, st, value)
	put(self, st, "CFrame", view(st, "CFrame", Core.current).Rotation + value)
end
function SA.Orientation(self, st, value)
	put(
		self,
		st,
		"CFrame",
		CF.fromOrientation(math.rad(value.X), math.rad(value.Y), math.rad(value.Z)) + view(st, "CFrame", Core.current).Position
	)
end
function SA.Axis(self, st, value)
	local cf = view(st, "CFrame", Core.current)
	put(self, st, "CFrame", CF.fromRotationBetweenVectors(cf.RightVector, value) * cf.Rotation + cf.Position)
end
function SA.SecondaryAxis(self, st, value)
	local cf = view(st, "CFrame", Core.current)
	put(self, st, "CFrame", CF.fromRotationBetweenVectors(cf.UpVector, value) * cf.Rotation + cf.Position)
end

-- AnimationConstraint C0 and C1 are its attachments
getters.AnimationConstraint = {
	C0 = function(_, st)
		local a = st.props.Attachment0
		return if a then a.CFrame else CF.identity
	end,
	C1 = function(_, st)
		local a = st.props.Attachment1
		return if a then a.CFrame else CF.identity
	end,
	Part0 = function(_, st)
		return st.props.Attachment0 and st.props.Attachment0.Parent
	end,
	Part1 = function(_, st)
		return st.props.Attachment1 and st.props.Attachment1.Parent
	end,
}

-- models
local function boundsOf(self, frame)
	local x0, y0, z0, x1, y1, z1 = math.huge, math.huge, math.huge, -math.huge, -math.huge, -math.huge
	local inverse = frame:Inverse()
	for _, part in self:GetDescendants() do
		local st = part[1]
		if st.c.isA.BasePart then
			local cf, size = inverse * G.CFrame(nil, st), view(st, "Size", Core.current)
			local hx, hy, hz = size.X / 2, size.Y / 2, size.Z / 2
			local ex = abs(cf.a) * hx + abs(cf.b) * hy + abs(cf.c) * hz
			local ey = abs(cf.d) * hx + abs(cf.e) * hy + abs(cf.f) * hz
			local ez = abs(cf.g) * hx + abs(cf.h) * hy + abs(cf.i) * hz
			x0, x1 = min(x0, cf.X - ex), max(x1, cf.X + ex)
			y0, y1 = min(y0, cf.Y - ey), max(y1, cf.Y + ey)
			z0, z1 = min(z0, cf.Z - ez), max(z1, cf.Z + ez)
		end
	end
	if x0 == math.huge then
		return frame, V3.zero
	end
	return frame * CF.new((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), vec(x1 - x0, y1 - y0, z1 - z0)
end
local function pivotOf(self)
	local st = self[1]
	if st.c.isA.BasePart then
		return G.CFrame(nil, st) * view(st, "PivotOffset", Core.current)
	end
	local primary = view(st, "PrimaryPart", Core.current)
	if primary and not primary[1].destroyed then
		return pivotOf(primary)
	end
	return st.props.WorldPivot or (boundsOf(self, CF.identity))
end
method("PVInstance", "GetPivot", pivotOf)
method("PVInstance", "PivotTo", function(self, target)
	if not M.isCF(target) then
		error("PivotTo needs a CFrame", 2)
	elseif M.broken(target) then
		error("PivotTo was given NaN or infinity", 2)
	end
	settle()
	local delta = target * pivotOf(self):Inverse()
	if self[1].c.isA.BasePart then
		S.CFrame(self, self[1], delta * G.CFrame(nil, self[1]))
		return
	end
	if Core.current.isServer or self[1].realm then
		self[1].props.WorldPivot = target
	end
	local moved = {}
	for _, part in self:GetDescendants() do
		local st = part[1]
		if st.c.isA.BasePart then
			local root = rootOf(st)
			if not moved[root] then
				moved[root] = true
				S.CFrame(Physics.selfOf[root] or part, root, delta * cframeOf(root, Core.current))
			end
		end
	end
end)
method("Model", "GetBoundingBox", function(self)
	local pivot = pivotOf(self)
	return boundsOf(self, pivot)
end)
method("Model", "GetExtentsSize", function(self)
	local _, size = boundsOf(self, pivotOf(self))
	return size
end)
method("Model", "MoveTo", function(self, position)
	self:PivotTo(pivotOf(self).Rotation + position)
end)
method("Model", "SetPrimaryPartCFrame", function(self, cf)
	self:PivotTo(cf)
end)
method("Model", "GetPrimaryPartCFrame", pivotOf)
method("Model", "TranslateBy", function(self, by)
	self:PivotTo(pivotOf(self) + by)
end)
method("Model", "ScaleTo", function(self, k)
	if type(k) ~= "number" or k <= 0 then
		error("ScaleTo needs a number above 0", 2)
	end
	local ratio = k / (self[1].scale or 1)
	local pivot = pivotOf(self)
	self[1].scale = k
	for _, d in self:GetDescendants() do
		local st = d[1]
		if st.c.isA.BasePart then
			local rel = pivot:ToObjectSpace(cframeOf(st, Core.current))
			d.Size = view(st, "Size", Core.current) * ratio
			if not st.links then
				d.CFrame = pivot * (rel.Rotation + rel.Position * ratio)
			end
		elseif st.c.isA.Attachment then
			d.Position = d.Position * ratio
		end
	end
end)
method("Model", "GetScale", function(self)
	return self[1].scale or 1
end)

-- characters ---------------------------------------------------------------------------------------------------------
local STATE = E.HumanoidStateType
local LOOSE = { Physics = true, PlatformStanding = true, Ragdoll = true, FallingDown = true, Dead = true }
local LEGS = 2.192 -- HipHeight of a standard R15 character, measured in Studio

local humanoids = setmetatable({}, { __mode = "k" }) :: any
Instances.onMake.Humanoid = function(self)
	humanoids[self] = true
end
function Physics.findCharacters()
	for model, ch in characters do
		if model[1].place ~= "world" or ch.root[1].parent ~= model or ch.humanoid[1].parent ~= model then
			characters[model] = nil
			ch.rst.character = nil
			for _, part in partsOf(ch) do
				dirty[part] = true
			end
		end
	end
	for self in humanoids do
		local st = self[1]
		if st.place == "world" and not characters[st.parent] and st.parent[1].c.isA.Model then
			local model = st.parent
			local root
			for _, child in model[1].children do
				if child[1].props.Name == "HumanoidRootPart" and child[1].c.isA.BasePart then
					root = child
				end
			end
			if root then
				local ch = {
					model = model,
					humanoid = self,
					hst = st,
					root = root,
					rst = root[1],
					state = "Running",
					grounded = true,
					move = V3.zero,
					owner = model[1].realm or SERVER,
					order = st.id,
				}
				local player = Physics.playerOf(model)
				if player then
					ch.owner, ch.player = player[1].client or SERVER, player
				end
				root[1].character = ch
				characters[model] = ch
				Instances.walk(model, function(each)
					if each[1].c.isA.BasePart then
						dirty[each] = true
					end
				end)
			end
		end
	end
	-- a fixed order, so that a run can be repeated
	local list = {}
	for _, ch in characters do
		table.insert(list, ch)
	end
	table.sort(list, function(a, b)
		return a.order < b.order
	end)
	Physics.order = list
end
Physics.order = {} :: { any }
Physics.playerOf = function(_model): any
	return nil
end

local function setState(ch, name)
	local old = ch.state
	if old == name then
		return
	end
	local off = ch.hst.off
	if off and off[name] then
		return
	end
	ch.state = name
	local signals = ch.hst.signals
	if signals.StateChanged then
		fire(signals.StateChanged, nil, STATE[old], STATE[name])
	end
	if signals.FreeFalling and (name == "Freefall" or old == "Freefall") then
		fire(signals.FreeFalling, nil, name == "Freefall")
	end
	if signals.Jumping and (name == "Jumping" or old == "Jumping") then
		fire(signals.Jumping, nil, name == "Jumping")
	end
	if signals.PlatformStanding and (name == "PlatformStanding" or old == "PlatformStanding") then
		fire(signals.PlatformStanding, nil, name == "PlatformStanding")
	end
end
Physics.setState = setState

local function chOf(humanoid)
	settle()
	local parent = humanoid[1].parent
	return parent and characters[parent]
end
Physics.recordOf = chOf

-- constraints and old body movers that push a root part
local PUSHERS = {
	LinearVelocity = true,
	VectorForce = true,
	AlignOrientation = true,
	AlignPosition = true,
	BodyVelocity = true,
	BodyGyro = true,
	BodyForce = true,
	BodyPosition = true,
	AngularVelocity = true,
}
local pushers: { any } = {}
for class in PUSHERS do
	Instances.onMake[class] = function(self)
		table.insert(pushers, self)
	end
	Instances.onDestroy[class] = function(self)
		local at = table.find(pushers, self)
		if at then
			table.remove(pushers, at)
		end
	end
end
local function push(ch, v, dt, mass, realm)
	local facing = nil
	for _, self in pushers do
		local st = self[1]
		if st.place ~= "world" or view(st, "Enabled", realm) == false or (st.realm and st.realm ~= realm) then
			continue
		end
		local class = st.c.name
		local part
		local attachment = view(st, "Attachment0", realm)
		if attachment then
			part = attachment[1].parent
		elseif st.c.isA.BodyMover then
			part = st.parent
		end
		if not part or not part[1].c.isA.BasePart or rootOf(part[1]) ~= ch.rst then
			continue
		end
		if class == "LinearVelocity" then
			local mode = view(st, "VelocityConstraintMode", realm).Name
			local limited = view(st, "ForceLimitsEnabled", realm) ~= false
			local limit = if limited then view(st, "MaxForce", realm) else math.huge
			local delta
			local world = view(st, "RelativeTo", realm).Name == "World"
			local frame = if world then CF.identity else worldOf(attachment[1]).Rotation
			if mode == "Vector" then
				delta = frame * view(st, "VectorVelocity", realm) - v
				if limited and view(st, "ForceLimitMode", realm).Name == "PerAxis" then
					local axes = view(st, "MaxAxesForce", realm) * (dt / mass)
					delta = vec(
						math.clamp(delta.X, -axes.X, axes.X),
						math.clamp(delta.Y, -axes.Y, axes.Y),
						math.clamp(delta.Z, -axes.Z, axes.Z)
					)
					limit = math.huge
				end
			elseif mode == "Line" then
				local along = (frame * view(st, "LineDirection", realm)).Unit
				delta = along * (view(st, "LineVelocity", realm) - v:Dot(along))
			else
				local p, q = (frame * view(st, "PrimaryTangentAxis", realm)).Unit, (frame * view(st, "SecondaryTangentAxis", realm)).Unit
				local want = view(st, "PlaneVelocity", realm)
				delta = p * (want.X - v:Dot(p)) + q * (want.Y - v:Dot(q))
			end
			local most = limit / mass * dt
			if delta.Magnitude > most then
				delta = delta.Unit * most
			end
			v += delta
			ch.pushed = true
		elseif class == "VectorForce" then
			local force = view(st, "Force", realm)
			if view(st, "RelativeTo", realm).Name ~= "World" then
				force = worldOf(attachment[1]).Rotation * force
			end
			v += force * (dt / mass)
			if force.Y > mass * 60 then
				ch.pushed = true
			end
		elseif class == "BodyVelocity" then
			local delta, most = view(st, "Velocity", realm) - v, view(st, "MaxForce", realm) * (dt / mass)
			v += vec(math.clamp(delta.X, -most.X, most.X), math.clamp(delta.Y, -most.Y, most.Y), math.clamp(delta.Z, -most.Z, most.Z))
			ch.pushed = true
		elseif class == "BodyForce" then
			v += view(st, "Force", realm) * (dt / mass)
		elseif class == "AlignOrientation" then
			local one = view(st, "Mode", realm).Name == "OneAttachment"
			local target = if one
				then view(st, "CFrame", realm)
				else (view(st, "Attachment1", realm) and worldOf(view(st, "Attachment1", realm)[1]) or nil)
			if target then
				local rate = if view(st, "RigidityEnabled", realm) then 1 else math.clamp(view(st, "Responsiveness", realm) * dt, 0, 1)
				facing = { target * view(attachment[1], "CFrame", realm).Rotation:Inverse(), rate }
			end
		elseif class == "BodyGyro" then
			facing = { view(st, "CFrame", realm), 0.5 }
		elseif class == "AlignPosition" and view(st, "Mode", realm).Name == "OneAttachment" then
			local gap = view(st, "Position", realm) - worldOf(attachment[1]).Position
			v = gap * min(view(st, "Responsiveness", realm), 1 / dt)
			ch.pushed = true
		end
	end
	return v, facing
end

local RAYS = { { 0, 0 }, { 0.75, 0 }, { -0.75, 0 }, { 0, 0.75 }, { 0, -0.75 } }
local function floorBelow(ch, realm, x, y, z, length)
	-- the ground under any of five points of the feet
	local list = gather(realm, x - 0.8, x + 0.8, y - length, y, z - 0.8, z + 0.8)
	local bestT, bestE = nil, nil
	local bx, by, bz = 0, 1, 0
	for _, at in RAYS do
		for _, e in list do
			if e.collide and together(ch.group, e.group) then
				local t, nx, ny, nz = cast(e, x + at[1], y, z + at[2], 0, -length, 0, 0, 1)
				if t and ny > 0.3 and (bestT == nil or t < bestT) then
					bestT, bestE, bx, by, bz = t, e, nx, ny, nz
				end
			end
		end
		if bestT and at[1] == 0 and at[2] == 0 then
			break
		end
	end
	return bestT, bestE, bx, by, bz
end

local function kill(ch)
	local model = ch.model
	ch.hst.killedByFall = true
	local before = Core.enter(SERVER)
	ch.humanoid.Health = 0
	for _, part in table.clone(partsOf(ch)) do
		if not part[1].destroyed then
			part:Destroy()
		end
	end
	Core.enter(before)
	if model[1].place then
		Physics.rescan = true
	end
end
local function setHealth(self, st, value, shared)
	local most = view(st, "MaxHealth", Core.current)
	value = math.clamp(value, 0, most)
	local old = view(st, "Health", Core.current)
	if value == old then
		return
	end
	put(self, st, "Health", value, shared)
	local realm = if Core.current.isServer or shared or st.realm then nil else Core.current
	if st.signals.HealthChanged then
		fire(st.signals.HealthChanged, realm, value)
	end
	if value <= 0 and not st.dead then
		if realm == nil then
			st.dead = true
			local ch = st.parent and characters[st.parent]
			if ch then
				setState(ch, "Dead")
			end
		end
		if st.signals.Died then
			fire(st.signals.Died, realm)
		end
	end
end

local WALLS = { 0, 1.6 }
local function step(ch, dt, gravity)
	local rst, hst = ch.rst, ch.hst
	if rst.destroyed or hst.destroyed then
		Physics.rescan = true
		return
	end
	local realm = ch.owner
	local props = rst.props
	local cf = props.CFrame or CF.identity
	local v = props.AssemblyLinearVelocity or V3.zero
	if props.Anchored or view(rst, "Anchored", realm) then
		props.AssemblyLinearVelocity = V3.zero
		return
	end
	ch.group = view(rst, "CollisionGroup", SERVER) or "Default"
	local x, y, z = cf.X, cf.Y, cf.Z
	local state = ch.state
	if hst.dead then
		state = "Dead"
	elseif view(hst, "PlatformStand", realm) then
		setState(ch, "PlatformStanding")
		state = ch.state
	elseif state == "PlatformStanding" then
		setState(ch, "Running")
		state = ch.state
	end
	local controlled = not LOOSE[state]
	local foot = view(hst, "HipHeight", realm) + view(rst, "Size", SERVER).Y / 2
	if foot < 1.5 then
		foot = LEGS + 1
	end
	local wasGrounded = ch.grounded

	-- walking to a point
	local move = ch.move
	if ch.goal then
		local target = ch.goal
		if ch.goalPart then
			target = (ch.goalPart.CFrame * CF.new(ch.goal)).Position
		end
		local gap = vec(target.X - x, 0, target.Z - z)
		ch.goalTime -= dt
		if gap.Magnitude < 1 or ch.goalTime <= 0 then
			ch.goal = nil
			ch.move, move = V3.zero, V3.zero
			if hst.signals.MoveToFinished then
				fire(hst.signals.MoveToFinished, nil, gap.Magnitude < 1)
			end
		else
			move = gap.Unit
		end
	end
	hst.props.MoveDirection = if controlled then move else V3.zero

	-- jumping
	local speedUp = v.Y
	if ch.jump then
		ch.jump = false
		-- Humanoid.Jump does nothing where scripts have switched the state off
		local off = hst.off and hst.off.Jumping
		if controlled and not off and (wasGrounded or ch.forceJump) then
			ch.forceJump = false
			speedUp = if view(hst, "UseJumpPower", realm)
				then view(hst, "JumpPower", realm)
				else sqrt(2 * gravity * max(view(hst, "JumpHeight", realm), 0))
			wasGrounded = false
			setState(ch, "Jumping")
			state = ch.state
		end
	end
	v = vec(v.X, speedUp, v.Z)

	-- the ground
	local reach = foot + (if wasGrounded then 0.6 else 0) + max(0, -v.Y * dt)
	local t, floorEntry, fx, fy, fz = floorBelow(ch, realm, x, y, z, reach)
	local floorVelocity = V3.zero
	local grounded = false
	if t then
		floorVelocity = view(floorEntry.st, "AssemblyLinearVelocity", realm) or V3.zero
		grounded = v.Y - floorVelocity.Y <= 2.5 and state ~= "Jumping"
	end
	ch.pushed = false

	-- walking and steering
	local vx, vz = v.X, v.Z
	if controlled then
		local walk = view(hst, "WalkSpeed", realm)
		local tx, tz = move.X * walk, move.Z * walk
		if grounded then
			tx += floorVelocity.X
			tz += floorVelocity.Z
			local k = 1 - math.exp(-14 * dt)
			vx += (tx - vx) * k
			vz += (tz - vz) * k
		else
			local gx, gz = tx - vx, tz - vz
			local gap = sqrt(gx * gx + gz * gz)
			local most = min(gap * 3, 95) * dt -- in the air a Humanoid steers and brakes only gently
			if gap > 1e-6 then
				vx += gx / gap * most
				vz += gz / gap * most
			end
		end
	elseif grounded then
		local k = math.exp(-5 * dt)
		vx, vz = vx * k, vz * k
	end
	local vy = if grounded then floorVelocity.Y else v.Y - gravity * dt
	local mass = 0
	local facing
	if #pushers > 0 then
		mass = assemblyMass(rst)
		v, facing = push(ch, vec(vx, vy, vz), dt, mass, realm)
		vx, vy, vz = v.X, v.Y, v.Z
		if ch.pushed and vy > floorVelocity.Y + 2.5 then
			grounded = false
		end
	end

	-- moving
	x += vx * dt
	z += vz * dt
	if grounded then
		y = y - reach * t + foot
		if fy < 0.999 then -- along a slope
			vy = -(fx * vx + fz * vz) / fy
			y += vy * dt
		end
	else
		y += vy * dt
	end
	if grounded and not ch.grounded then
		ch.landed = -v.Y -- how hard, for tests
	end

	-- walls and ceilings: two balls for the body
	local list = gather(realm, x - 1.2, x + 1.2, y - 1.1, y + 2.8, z - 1.2, z + 1.2)
	if #list > 0 then
		for _, up in WALLS do
			for _, e in list do
				if e.collide and together(ch.group, e.group) then
					local px, py, pz, inside = closest(e, x, y + up, z)
					local gx, gy, gz = x - px, y + up - py, z - pz
					local gap = sqrt(gx * gx + gy * gy + gz * gz)
					if (gap < 0.95 or inside) and gap > 1e-6 then
						if inside then
							gx, gy, gz = -gx, -gy, -gz
						end
						local nx, ny, nz = gx / gap, gy / gap, gz / gap
						if not (ny > 0.7 and grounded) then
							local out = if inside then gap + 0.95 else 0.95 - gap
							x += nx * out
							y += ny * out
							z += nz * out
							local into = vx * nx + vy * ny + vz * nz
							if into < 0 then
								vx -= nx * into
								vy -= ny * into
								vz -= nz * into
							end
						end
					end
				end
			end
		end
	end

	-- turning
	local r = cf
	if facing then
		local target = facing[1]
		local yaw = math.atan2(-target.LookVector.X, -target.LookVector.Z)
		r = CF.Angles(0, yaw, 0)
		if facing[2] < 1 then
			r = cf.Rotation:Lerp(r, facing[2])
		end
	elseif controlled and move.Magnitude > 0.05 and view(hst, "AutoRotate", realm) then
		r = cf.Rotation:Lerp(CF.Angles(0, math.atan2(-move.X, -move.Z), 0), min(1, 12 * dt))
	elseif controlled then
		local spin = props.AssemblyAngularVelocity
		if spin and spin.Y ~= 0 then
			r = CF.Angles(0, spin.Y * dt, 0) * cf.Rotation
			props.AssemblyAngularVelocity = V3.zero
		end
	end
	props.CFrame = M.cf(x, y, z, r.a, r.b, r.c, r.d, r.e, r.f, r.g, r.h, r.i)
	props.AssemblyLinearVelocity = vec(vx, vy, vz)
	if rst.over then
		for _, mine in rst.over do
			mine.props.CFrame, mine.props.AssemblyLinearVelocity = nil, nil
		end
	end
	ch.grounded = grounded
	hst.props.FloorMaterial = if grounded and floorEntry then view(floorEntry.st, "Material", SERVER) else E.Material.Air
	ch.floor = if grounded and floorEntry then floorEntry.self else nil

	-- states
	if hst.dead then
		setState(ch, "Dead")
	elseif controlled then
		if grounded then
			if state == "Freefall" or (state == "Jumping" and vy <= 0) then
				setState(ch, "Landed")
			elseif state ~= "Running" then
				setState(ch, "Running")
			end
			if hst.signals.Running then
				local speed = sqrt(vx * vx + vz * vz)
				if abs(speed - (ch.toldSpeed or 0)) > 0.5 then
					ch.toldSpeed = speed
					fire(hst.signals.Running, nil, speed)
				end
			end
		elseif state ~= "Freefall" and (state == "Jumping" or not wasGrounded or vy > 3 or not t) then
			setState(ch, "Freefall")
		end
	elseif state == "FallingDown" then
		ch.down = (ch.down or 0) + dt
		if ch.down > 1.5 then
			ch.down = 0
			setState(ch, "GettingUp")
			setState(ch, "Running")
		end
	end
	if y < Physics.killHeight then
		kill(ch)
	end
end

local function touching()
	for _, part in sorted(Physics.touchable) do
		local st = part[1]
		if st.place ~= "world" then
			continue
		end
		local signal = st.signals.Touched
		st.touching = st.touching or {}
		for _, ch in Physics.order do
			if ch.rst.destroyed or characterOf(part) == ch then
				continue
			end
			local p = ch.rst.props.CFrame
			local e = entryFor(part, SERVER)
			local x, y, z = closest(e, p.X, math.clamp(e.cf.Y, p.Y - 3.1, p.Y + 2), p.Z)
			local near = abs(x - p.X) <= 1.1 and abs(z - p.Z) <= 1.1 and y >= p.Y - 3.4 and y <= p.Y + 2.1
			if near and not st.touching[ch] and view(st, "CanTouch", SERVER) ~= false then
				st.touching[ch] = true
				local limb = ch.model:FindFirstChild("RightFoot") or ch.root
				fire(signal, nil, limb)
			elseif not near and st.touching[ch] then
				st.touching[ch] = nil
				if st.signals.TouchEnded then
					fire(st.signals.TouchEnded, nil, ch.root)
				end
			end
		end
	end
end

local function fall(self, dt, gravity)
	local st = self[1]
	if rootOf(st) ~= st or st.props.Anchored then
		return
	end
	local v = (st.props.AssemblyLinearVelocity or V3.zero) + vec(0, -gravity * dt, 0)
	local cf = (st.props.CFrame or CF.identity) + v * dt
	st.props.AssemblyLinearVelocity, st.props.CFrame = v, cf
	st.entry = nil
	if cf.Y < Physics.killHeight then
		self:Destroy()
	end
end

function Physics.step(dt)
	settle()
	flush()
	local gravity = view(Physics.workspace[1], "Gravity", SERVER)
	Physics.killHeight = view(Physics.workspace[1], "FallenPartsDestroyHeight", SERVER)
	for _, ch in Physics.order do
		if characters[ch.model] == ch then
			local v = ch.rst.props.AssemblyLinearVelocity
			local pieces = if v and v.Magnitude > 90 then 2 else 1
			for _ = 1, pieces do
				if characters[ch.model] == ch and not ch.rst.destroyed then
					step(ch, dt / pieces, gravity)
				end
			end
		end
	end
	for _, self in if next(loose) then sorted(loose) else {} do
		if not self[1].destroyed then
			fall(self, dt, gravity)
		end
	end
	if next(Physics.touchable) then
		touching()
	end
end

-- the Humanoid as scripts use it -------------------------------------------------------------------------------------
setters.Humanoid = {
	Health = function(self, st, value)
		setHealth(self, st, value, false)
	end,
	Jump = function(self, st, value)
		local ch = chOf(self)
		if value and ch and (Core.current.isServer or ch.owner == Core.current) then
			ch.jump = true
		end
		st.props.Jump = false
	end,
}
setters.Humanoid.MaxHealth = function(self, st, value)
	put(self, st, "MaxHealth", value)
	if view(st, "Health", Core.current) > value then
		setHealth(self, st, value, false)
	end
end
getters.Humanoid = {
	RootPart = function(_, st)
		return st.parent and st.parent:FindFirstChild("HumanoidRootPart")
	end,
}
method("Humanoid", "TakeDamage", function(self, amount)
	if not self[1].parent or not self[1].parent:FindFirstChildOfClass("ForceField") then
		self.Health -= amount
	end
end)
method("Humanoid", "Move", function(self, direction, relative)
	if not M.isVec(direction) then
		error("Humanoid:Move needs a Vector3", 2)
	end
	local ch = chOf(self)
	if not ch or not (Core.current.isServer or ch.owner == Core.current) then
		return
	end
	if relative and Core.current.camera then
		local look = Core.current.camera.CFrame
		direction = CF.Angles(0, math.atan2(-look.LookVector.X, -look.LookVector.Z), 0) * direction
	end
	local flat = vec(direction.X, 0, direction.Z)
	ch.move = if flat.Magnitude > 1 then flat.Unit else flat
	ch.goal = nil
end)
method("Humanoid", "MoveTo", function(self, position, part)
	if not M.isVec(position) then
		error("Humanoid:MoveTo needs a Vector3", 2)
	end
	local ch = chOf(self)
	if ch then
		ch.goal, ch.goalPart, ch.goalTime = position, part, 8
	end
end)
method("Humanoid", "GetState", function(self)
	local ch = chOf(self)
	return STATE[if ch then ch.state else "Running"]
end)
method("Humanoid", "ChangeState", function(self, state)
	local ch = chOf(self)
	if not ch or not (Core.current.isServer or ch.owner == Core.current) then
		return
	end
	local name = if state then state.Name else "None"
	if name == "Jumping" then
		ch.jump, ch.forceJump = true, true
	elseif name == "Dead" then
		self.Health = 0
	elseif name ~= "None" then
		setState(ch, name)
	end
end)
method("Humanoid", "SetStateEnabled", function(self, state, on)
	if not Data.isEnumItem(state) or type(on) ~= "boolean" then
		error("SetStateEnabled(state, enabled) got something else", 2)
	end
	self[1].off = self[1].off or {}
	self[1].off[state.Name] = not on or nil
end)
method("Humanoid", "GetStateEnabled", function(self, state)
	return not (self[1].off and self[1].off[state.Name])
end)
method("Humanoid", "GetMoveVelocity", function(self)
	return self.MoveDirection * self.WalkSpeed
end)
return Physics
