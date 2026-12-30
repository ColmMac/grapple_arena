--!native
--!optimize 2
--[[
	Vector3 and CFrame as plain Luau tables. Lune ships both, but each of its operations crosses into Rust and costs
	0.2 to 0.7 microseconds; a match needs millions of them. These behave the same and are 3 to 40 times faster.
]]
local sqrt, sin, cos, abs, atan2, asin, acos, clamp = math.sqrt, math.sin, math.cos, math.abs, math.atan2, math.asin, math.acos, math.clamp

local V = {}
local C = {}
local Vector3, CFrame = {}, {}

-- Vector3 -----------------------------------------------------------------------------------------
local function vec(x, y, z)
	return setmetatable({ X = x, Y = y, Z = z }, V)
end
local function isVec(v)
	return type(v) == "table" and getmetatable(v) == V
end
local function need(v, what)
	if type(v) ~= "table" or getmetatable(v) ~= V then
		error(`invalid argument to {what} (Vector3 expected, got {if v == nil then "nil" else typeof(v)})`, 3)
	end
end
function Vector3.new(x, y, z)
	if (x ~= nil and type(x) ~= "number") or (y ~= nil and type(y) ~= "number") or (z ~= nil and type(z) ~= "number") then
		error("invalid argument to Vector3.new (number expected)", 2)
	end
	return setmetatable({ X = x or 0, Y = y or 0, Z = z or 0 }, V)
end
local methods = {}
function methods.Dot(a, b)
	need(b, "Dot")
	return a.X * b.X + a.Y * b.Y + a.Z * b.Z
end
function methods.Cross(a, b)
	need(b, "Cross")
	return vec(a.Y * b.Z - a.Z * b.Y, a.Z * b.X - a.X * b.Z, a.X * b.Y - a.Y * b.X)
end
function methods.Lerp(a, b, t)
	need(b, "Lerp")
	return vec(a.X + (b.X - a.X) * t, a.Y + (b.Y - a.Y) * t, a.Z + (b.Z - a.Z) * t)
end
function methods.Abs(a)
	return vec(abs(a.X), abs(a.Y), abs(a.Z))
end
function methods.Floor(a)
	return vec(math.floor(a.X), math.floor(a.Y), math.floor(a.Z))
end
function methods.Ceil(a)
	return vec(math.ceil(a.X), math.ceil(a.Y), math.ceil(a.Z))
end
function methods.Sign(a)
	return vec(math.sign(a.X), math.sign(a.Y), math.sign(a.Z))
end
function methods.Max(a, b)
	return vec(math.max(a.X, b.X), math.max(a.Y, b.Y), math.max(a.Z, b.Z))
end
function methods.Min(a, b)
	return vec(math.min(a.X, b.X), math.min(a.Y, b.Y), math.min(a.Z, b.Z))
end
function methods.Angle(a, b, axis)
	local cross = a:Cross(b)
	local angle = atan2(cross.Magnitude, a:Dot(b))
	return if axis and cross:Dot(axis) < 0 then -angle else angle
end
function methods.FuzzyEq(a, b, epsilon)
	local e = epsilon or 1e-5
	local d = vec(a.X - b.X, a.Y - b.Y, a.Z - b.Z)
	return d.Magnitude <= e * math.max(1, a.Magnitude)
end
V.__index = function(self, key)
	if key == "Magnitude" then
		return sqrt(self.X * self.X + self.Y * self.Y + self.Z * self.Z)
	elseif key == "Unit" then
		local m = sqrt(self.X * self.X + self.Y * self.Y + self.Z * self.Z)
		return vec(self.X / m, self.Y / m, self.Z / m) -- a zero vector gives NaN, as in Roblox
	elseif key == "x" then
		return self.X
	elseif key == "y" then
		return self.Y
	elseif key == "z" then
		return self.Z
	end
	local f = methods[key]
	if f then
		return f
	end
	error(`{tostring(key)} is not a valid member of Vector3`, 2)
end
V.__newindex = function(_, key)
	error(`{tostring(key)} cannot be assigned to`, 2)
end
V.__add = function(a, b)
	if not (isVec(a) and isVec(b)) then
		error(`attempt to perform arithmetic (add) on {typeof(a)} and {typeof(b)}`, 2)
	end
	return setmetatable({ X = a.X + b.X, Y = a.Y + b.Y, Z = a.Z + b.Z }, V)
end
V.__sub = function(a, b)
	if not (isVec(a) and isVec(b)) then
		error(`attempt to perform arithmetic (sub) on {typeof(a)} and {typeof(b)}`, 2)
	end
	return setmetatable({ X = a.X - b.X, Y = a.Y - b.Y, Z = a.Z - b.Z }, V)
end
V.__mul = function(a, b)
	if type(b) == "number" then
		return setmetatable({ X = a.X * b, Y = a.Y * b, Z = a.Z * b }, V)
	elseif type(a) == "number" then
		return setmetatable({ X = a * b.X, Y = a * b.Y, Z = a * b.Z }, V)
	elseif isVec(a) and isVec(b) then
		return vec(a.X * b.X, a.Y * b.Y, a.Z * b.Z)
	end
	error(`attempt to perform arithmetic (mul) on {typeof(a)} and {typeof(b)}`, 2)
end
V.__div = function(a, b)
	if type(b) == "number" then
		return setmetatable({ X = a.X / b, Y = a.Y / b, Z = a.Z / b }, V)
	elseif type(a) == "number" then
		return vec(a / b.X, a / b.Y, a / b.Z)
	elseif isVec(a) and isVec(b) then
		return vec(a.X / b.X, a.Y / b.Y, a.Z / b.Z)
	end
	error(`attempt to perform arithmetic (div) on {typeof(a)} and {typeof(b)}`, 2)
end
V.__idiv = function(a, b)
	return if type(b) == "number" then vec(a.X // b, a.Y // b, a.Z // b) else vec(a.X // b.X, a.Y // b.Y, a.Z // b.Z)
end
V.__unm = function(a)
	return vec(-a.X, -a.Y, -a.Z)
end
V.__eq = function(a, b)
	return a.X == b.X and a.Y == b.Y and a.Z == b.Z
end
V.__tostring = function(a)
	return `{a.X}, {a.Y}, {a.Z}`
end
Vector3.zero, Vector3.one = vec(0, 0, 0), vec(1, 1, 1)
Vector3.xAxis, Vector3.yAxis, Vector3.zAxis = vec(1, 0, 0), vec(0, 1, 0), vec(0, 0, 1)
local NORMALS =
	{ Right = vec(1, 0, 0), Left = vec(-1, 0, 0), Top = vec(0, 1, 0), Bottom = vec(0, -1, 0), Back = vec(0, 0, 1), Front = vec(0, 0, -1) }
function Vector3.FromNormalId(id)
	return NORMALS[id.Name]
end
function Vector3.FromAxis(axis)
	return Vector3[axis.Name:lower() .. "Axis"]
end

-- CFrame ------------------------------------------------------------------------------------------
-- rows: a b c / d e f / g h i, as GetComponents returns them
local function cf(x, y, z, a, b, c, d, e, f, g, h, i)
	return setmetatable({ X = x, Y = y, Z = z, a = a, b = b, c = c, d = d, e = e, f = f, g = g, h = h, i = i }, C)
end
local function isCF(v)
	return type(v) == "table" and getmetatable(v) == C
end
local function fromQuaternion(x, y, z, qx, qy, qz, qw)
	local n = sqrt(qx * qx + qy * qy + qz * qz + qw * qw)
	if n < 1e-12 then
		return cf(x, y, z, 1, 0, 0, 0, 1, 0, 0, 0, 1)
	end
	qx, qy, qz, qw = qx / n, qy / n, qz / n, qw / n
	return cf(
		x,
		y,
		z,
		1 - 2 * (qy * qy + qz * qz),
		2 * (qx * qy - qz * qw),
		2 * (qx * qz + qy * qw),
		2 * (qx * qy + qz * qw),
		1 - 2 * (qx * qx + qz * qz),
		2 * (qy * qz - qx * qw),
		2 * (qx * qz - qy * qw),
		2 * (qy * qz + qx * qw),
		1 - 2 * (qx * qx + qy * qy)
	)
end
local function toQuaternion(m)
	local t = m.a + m.e + m.i
	if t > 0 then
		local s = sqrt(t + 1) * 2
		return (m.h - m.f) / s, (m.c - m.g) / s, (m.d - m.b) / s, s / 4
	elseif m.a > m.e and m.a > m.i then
		local s = sqrt(1 + m.a - m.e - m.i) * 2
		return s / 4, (m.b + m.d) / s, (m.c + m.g) / s, (m.h - m.f) / s
	elseif m.e > m.i then
		local s = sqrt(1 + m.e - m.a - m.i) * 2
		return (m.b + m.d) / s, s / 4, (m.f + m.h) / s, (m.c - m.g) / s
	end
	local s = sqrt(1 + m.i - m.a - m.e) * 2
	return (m.c + m.g) / s, (m.f + m.h) / s, s / 4, (m.d - m.b) / s
end
local function fromAxes(p, r, u, b)
	return cf(p.X, p.Y, p.Z, r.X, u.X, b.X, r.Y, u.Y, b.Y, r.Z, u.Z, b.Z)
end
local function look(at, direction, up)
	local m = direction.Magnitude
	if m < 1e-9 or m ~= m then
		return cf(at.X, at.Y, at.Z, 1, 0, 0, 0, 1, 0, 0, 0, 1)
	end
	local back = direction / -m
	local right = (up or Vector3.yAxis):Cross(back)
	if right.Magnitude < 1e-6 then -- looking straight up or down
		right = Vector3.xAxis
	end
	right = right.Unit
	return fromAxes(at, right, back:Cross(right).Unit, back)
end
function CFrame.new(x, y, z, a, b, c, d, e, f, g, h, i)
	if x == nil then
		return cf(0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1)
	elseif isVec(x) then
		if y ~= nil then
			need(y, "CFrame.new")
			return look(x, y - x, z)
		end
		return cf(x.X, x.Y, x.Z, 1, 0, 0, 0, 1, 0, 0, 0, 1)
	end
	if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then
		error("Invalid number of arguments or argument types to CFrame.new", 2)
	end
	if a == nil then
		return cf(x, y, z, 1, 0, 0, 0, 1, 0, 0, 0, 1)
	elseif e == nil then
		return fromQuaternion(x, y, z, a, b, c, d)
	end
	return cf(x, y, z, a, b, c, d, e, f, g, h, i)
end
local function rotX(t)
	local s, k = sin(t), cos(t)
	return cf(0, 0, 0, 1, 0, 0, 0, k, -s, 0, s, k)
end
local function rotY(t)
	local s, k = sin(t), cos(t)
	return cf(0, 0, 0, k, 0, s, 0, 1, 0, -s, 0, k)
end
local function rotZ(t)
	local s, k = sin(t), cos(t)
	return cf(0, 0, 0, k, -s, 0, s, k, 0, 0, 0, 1)
end
local function mul(p, q)
	local a, b, c, d, e, f, g, h, i = p.a, p.b, p.c, p.d, p.e, p.f, p.g, p.h, p.i
	local x, y, z = q.X, q.Y, q.Z
	local qa, qb, qc, qd, qe, qf, qg, qh, qi = q.a, q.b, q.c, q.d, q.e, q.f, q.g, q.h, q.i
	return setmetatable({
		X = p.X + a * x + b * y + c * z,
		Y = p.Y + d * x + e * y + f * z,
		Z = p.Z + g * x + h * y + i * z,
		a = a * qa + b * qd + c * qg,
		b = a * qb + b * qe + c * qh,
		c = a * qc + b * qf + c * qi,
		d = d * qa + e * qd + f * qg,
		e = d * qb + e * qe + f * qh,
		f = d * qc + e * qf + f * qi,
		g = g * qa + h * qd + i * qg,
		h = g * qb + h * qe + i * qh,
		i = g * qc + h * qf + i * qi,
	}, C)
end
function CFrame.Angles(x, y, z)
	return mul(mul(rotX(x or 0), rotY(y or 0)), rotZ(z or 0))
end
CFrame.fromEulerAnglesXYZ = CFrame.Angles
function CFrame.fromEulerAnglesYXZ(x, y, z)
	return mul(mul(rotY(y or 0), rotX(x or 0)), rotZ(z or 0))
end
CFrame.fromOrientation = CFrame.fromEulerAnglesYXZ
function CFrame.fromEulerAngles(x, y, z, order)
	return if order and order.Name == "YXZ" then CFrame.fromEulerAnglesYXZ(x, y, z) else CFrame.Angles(x, y, z)
end
function CFrame.fromAxisAngle(axis, angle)
	local u = axis.Unit
	local s = sin(angle / 2)
	return fromQuaternion(0, 0, 0, u.X * s, u.Y * s, u.Z * s, cos(angle / 2))
end
function CFrame.lookAt(at, target, up)
	need(at, "CFrame.lookAt")
	need(target, "CFrame.lookAt")
	return look(at, target - at, up)
end
function CFrame.lookAlong(at, direction, up)
	need(at, "CFrame.lookAlong")
	need(direction, "CFrame.lookAlong")
	return look(at, direction, up)
end
function CFrame.fromMatrix(p, r, u, b)
	return fromAxes(p, r, u, b or r:Cross(u).Unit)
end
function CFrame.fromRotationBetweenVectors(from, to)
	local a, b = from.Unit, to.Unit
	local d = a:Dot(b)
	if d < -0.99999 then
		local axis = Vector3.xAxis:Cross(a)
		if axis.Magnitude < 1e-3 then
			axis = Vector3.yAxis:Cross(a)
		end
		return CFrame.fromAxisAngle(axis, math.pi)
	end
	local c = a:Cross(b)
	return fromQuaternion(0, 0, 0, c.X, c.Y, c.Z, 1 + d)
end
CFrame.identity = cf(0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1)

local frame = {}
function frame.Inverse(m)
	local x, y, z = m.X, m.Y, m.Z
	return cf(
		-(m.a * x + m.d * y + m.g * z),
		-(m.b * x + m.e * y + m.h * z),
		-(m.c * x + m.f * y + m.i * z),
		m.a,
		m.d,
		m.g,
		m.b,
		m.e,
		m.h,
		m.c,
		m.f,
		m.i
	)
end
function frame.PointToWorldSpace(m, v)
	need(v, "PointToWorldSpace")
	local x, y, z = v.X, v.Y, v.Z
	return vec(m.X + m.a * x + m.b * y + m.c * z, m.Y + m.d * x + m.e * y + m.f * z, m.Z + m.g * x + m.h * y + m.i * z)
end
function frame.PointToObjectSpace(m, v)
	need(v, "PointToObjectSpace")
	local x, y, z = v.X - m.X, v.Y - m.Y, v.Z - m.Z
	return vec(m.a * x + m.d * y + m.g * z, m.b * x + m.e * y + m.h * z, m.c * x + m.f * y + m.i * z)
end
function frame.VectorToWorldSpace(m, v)
	need(v, "VectorToWorldSpace")
	local x, y, z = v.X, v.Y, v.Z
	return vec(m.a * x + m.b * y + m.c * z, m.d * x + m.e * y + m.f * z, m.g * x + m.h * y + m.i * z)
end
function frame.VectorToObjectSpace(m, v)
	need(v, "VectorToObjectSpace")
	local x, y, z = v.X, v.Y, v.Z
	return vec(m.a * x + m.d * y + m.g * z, m.b * x + m.e * y + m.h * z, m.c * x + m.f * y + m.i * z)
end
function frame.ToWorldSpace(m, other)
	return mul(m, other)
end
function frame.ToObjectSpace(m, other)
	return mul(frame.Inverse(m), other)
end
function frame.GetComponents(m)
	return m.X, m.Y, m.Z, m.a, m.b, m.c, m.d, m.e, m.f, m.g, m.h, m.i
end
frame.components = frame.GetComponents
function frame.Lerp(m, n, t)
	if not isCF(n) or type(t) ~= "number" then
		error("CFrame:Lerp needs a CFrame and a number", 2)
	end
	local ax, ay, az, aw = toQuaternion(m)
	local bx, by, bz, bw = toQuaternion(n)
	local d = ax * bx + ay * by + az * bz + aw * bw
	if d < 0 then
		bx, by, bz, bw, d = -bx, -by, -bz, -bw, -d
	end
	local p, q = 1 - t, t
	if d < 0.9995 then
		local theta = acos(d)
		local s = sin(theta)
		p, q = sin(p * theta) / s, sin(q * theta) / s
	end
	return fromQuaternion(
		m.X + (n.X - m.X) * t,
		m.Y + (n.Y - m.Y) * t,
		m.Z + (n.Z - m.Z) * t,
		ax * p + bx * q,
		ay * p + by * q,
		az * p + bz * q,
		aw * p + bw * q
	)
end
function frame.ToEulerAnglesXYZ(m)
	return atan2(-m.f, m.i), asin(clamp(m.c, -1, 1)), atan2(-m.b, m.a)
end
function frame.ToEulerAnglesYXZ(m)
	return asin(clamp(-m.f, -1, 1)), atan2(m.c, m.i), atan2(m.d, m.e)
end
frame.ToOrientation = frame.ToEulerAnglesYXZ
function frame.ToEulerAngles(m, order)
	return if order and order.Name == "YXZ" then frame.ToEulerAnglesYXZ(m) else frame.ToEulerAnglesXYZ(m)
end
function frame.ToAxisAngle(m)
	local x, y, z, w = toQuaternion(m)
	local s = sqrt(x * x + y * y + z * z)
	if s < 1e-9 then
		return Vector3.xAxis, 0
	end
	return vec(x / s, y / s, z / s), 2 * atan2(s, w)
end
function frame.Orthonormalize(m)
	local x, y, z, w = toQuaternion(m)
	return fromQuaternion(m.X, m.Y, m.Z, x, y, z, w)
end
function frame.FuzzyEq(m, n, epsilon)
	local e = epsilon or 1e-5
	for _, k in { "X", "Y", "Z", "a", "b", "c", "d", "e", "f", "g", "h", "i" } do
		if abs(m[k] - n[k]) > e then
			return false
		end
	end
	return true
end
local getters = {
	Position = function(m)
		return vec(m.X, m.Y, m.Z)
	end,
	Rotation = function(m)
		return cf(0, 0, 0, m.a, m.b, m.c, m.d, m.e, m.f, m.g, m.h, m.i)
	end,
	LookVector = function(m)
		return vec(-m.c, -m.f, -m.i)
	end,
	RightVector = function(m)
		return vec(m.a, m.d, m.g)
	end,
	UpVector = function(m)
		return vec(m.b, m.e, m.h)
	end,
	ZVector = function(m)
		return vec(m.c, m.f, m.i)
	end,
}
getters.p, getters.XVector, getters.YVector = getters.Position, getters.RightVector, getters.UpVector
C.__index = function(self, key)
	local get = getters[key]
	if get then
		return get(self)
	end
	local f = frame[key]
	if f then
		return f
	end
	error(`{tostring(key)} is not a valid member of CFrame`, 2)
end
C.__newindex = function(_, key)
	error(`{tostring(key)} cannot be assigned to`, 2)
end
C.__mul = function(p, q)
	local kind = getmetatable(q)
	if not isCF(p) then
		error(`attempt to perform arithmetic (mul) on {typeof(p)} and CFrame`, 2)
	elseif kind == C then
		return mul(p, q)
	elseif kind == V then
		return frame.PointToWorldSpace(p, q)
	end
	error(`attempt to perform arithmetic (mul) on CFrame and {typeof(q)}`, 2)
end
C.__add = function(p, v)
	if not (isCF(p) and isVec(v)) then
		error(`attempt to perform arithmetic (add) on {typeof(p)} and {typeof(v)}`, 2)
	end
	return cf(p.X + v.X, p.Y + v.Y, p.Z + v.Z, p.a, p.b, p.c, p.d, p.e, p.f, p.g, p.h, p.i)
end
C.__sub = function(p, v)
	if not (isCF(p) and isVec(v)) then
		error(`attempt to perform arithmetic (sub) on {typeof(p)} and {typeof(v)}`, 2)
	end
	return cf(p.X - v.X, p.Y - v.Y, p.Z - v.Z, p.a, p.b, p.c, p.d, p.e, p.f, p.g, p.h, p.i)
end
C.__eq = function(p, q)
	return p.X == q.X
		and p.Y == q.Y
		and p.Z == q.Z
		and p.a == q.a
		and p.b == q.b
		and p.c == q.c
		and p.d == q.d
		and p.e == q.e
		and p.f == q.f
		and p.g == q.g
		and p.h == q.h
		and p.i == q.i
end
C.__tostring = function(m)
	return table.concat({ frame.GetComponents(m) }, ", ")
end

local function bad(n)
	return n ~= n or n == math.huge or n == -math.huge
end
return {
	Vector3 = Vector3,
	CFrame = CFrame,
	V = V,
	C = C,
	vec = vec,
	cf = cf,
	isVec = isVec,
	isCF = isCF,
	-- Roblox breaks a part whose position is not a number; the engine reports it instead
	broken = function(v)
		if isVec(v) then
			return bad(v.X) or bad(v.Y) or bad(v.Z)
		elseif isCF(v) then
			return bad(v.X) or bad(v.Y) or bad(v.Z) or bad(v.a) or bad(v.e) or bad(v.i)
		end
		return type(v) == "number" and v ~= v
	end,
	fromLuneVector = function(v)
		return vec(v.X, v.Y, v.Z)
	end,
	fromLuneCFrame = function(m)
		return cf(m:GetComponents())
	end,
}
