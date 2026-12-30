--!strict
--!native
--[[
	Two-bone inverse kinematics with a closed formula: where the upper and lower part of an arm or leg must be so that its
	end sits on a target. Pure maths, so the tests run it as it is.

	In R15 the elbow is not straight below the shoulder joint: it sits about half a stud to the side. A textbook solver
	ignores that and twists the arm. Here the sideways offset lies along the hinge (the limb's own X axis), so the bend
	stays a clean bend around that hinge and the end still lands exactly on the target.
]]
local IK = {}

-- One arm or leg, measured from the rig's attachments. Vectors are in the space of the part they belong to.
export type Limb = {
	upperJoint: Vector3, -- shoulder or hip, in the upper part
	lowerJoint: Vector3, -- elbow or knee, in the lower part
	side: number, -- how far the end sits along the hinge from the first joint
	offset: number, -- the part of that which lies in the upper bone
	a: number, -- lengths across the hinge
	b: number,
	alpha: number, -- resting direction of each bone around the hinge, measured from straight down
	beta: number,
	hinge: number, -- 1: bends like an elbow, -1: bends like a knee
}

local EPSILON = 1e-4

-- upperJoint, middleUpper: first and middle joint in the upper part. middleLower, endLower: middle and end joint in the lower part.
function IK.limb(upperJoint: Vector3, middleUpper: Vector3, middleLower: Vector3, endLower: Vector3, hinge: number): Limb
	local upper, lower = middleUpper - upperJoint, endLower - middleLower
	return {
		upperJoint = upperJoint,
		lowerJoint = middleLower,
		side = upper.X + lower.X,
		offset = upper.X,
		a = math.max(math.sqrt(upper.Y * upper.Y + upper.Z * upper.Z), 0.05),
		b = math.max(math.sqrt(lower.Y * lower.Y + lower.Z * lower.Z), 0.05),
		alpha = math.atan2(-upper.Z, -upper.Y),
		beta = math.atan2(-lower.Z, -lower.Y),
		hinge = hinge,
	}
end

-- The farthest the end can be from the first joint. A little short of straight: a fully locked limb jitters.
function IK.reach(limb: Limb): number
	local straight = (limb.a + limb.b) * 0.995
	return math.sqrt(straight * straight + limb.side * limb.side)
end

-- `v` made perpendicular to the unit vector `axis`; a fallback if they are parallel
local function across(v: Vector3, axis: Vector3): Vector3
	local flat = v - axis * v:Dot(axis)
	local length = flat.Magnitude
	if length > EPSILON and length == length then
		return flat / length
	end
	local other = if math.abs(axis.Y) < 0.9 then Vector3.yAxis else Vector3.zAxis
	return (other - axis * other:Dot(axis)).Unit
end

-- Orientation of a part whose X axis is `hinge` and whose bone, resting at `rest` radians from straight down, points along `bone`
local function orient(hinge: Vector3, bone: Vector3, rest: number, at: Vector3, joint: Vector3): CFrame
	return CFrame.fromMatrix(at, hinge, -bone, hinge:Cross(-bone)) * CFrame.Angles(-rest, 0, 0) * CFrame.new(-joint)
end

--[[
	from:   the first joint (shoulder, hip)
	target: where the end (wrist, ankle) should be
	pole:   the side the elbow or knee should point to; need not be exact
	Returns the CFrames of the upper and lower part, and the place the end really reached: the target if it can be reached,
	else the nearest point along the same line. Never returns NaN.
]]
function IK.solve(limb: Limb, from: Vector3, target: Vector3, pole: Vector3): (CFrame, CFrame, Vector3)
	local a, b, side = limb.a, limb.b, limb.side
	local line = target - from
	local length = line.Magnitude
	if length ~= length or length < EPSILON then
		line, length = Vector3.new(0, -1, 0), 0
	else
		line /= length
	end
	-- the distance that is left for the two bones once the sideways offset is taken off
	local low = math.max(math.abs(a - b) * 1.02, 0.05)
	local span = math.clamp(math.sqrt(math.max(length * length - side * side, 0)), low, (a + b) * 0.9999)
	length = math.sqrt(span * span + side * side)

	local out = across(pole, line)
	local lean = side / length
	local hinge = line * lean + out:Cross(line) * (limb.hinge * math.sqrt(math.max(1 - lean * lean, 0)))
	hinge = hinge.Unit
	local reached = from + line * length
	local along = ((reached - from - hinge * side) / span).Unit

	local cosine = math.clamp((a * a + span * span - b * b) / (2 * a * span), -1, 1)
	local upperBone = along * cosine + out * math.sqrt(1 - cosine * cosine)
	local middle = from + upperBone * a
	local lowerBone = (from + along * span - middle).Unit
	return orient(hinge, upperBone, limb.alpha, from, limb.upperJoint),
		orient(hinge, lowerBone, limb.beta, middle + hinge * limb.offset, limb.lowerJoint),
		reached
end

return IK
