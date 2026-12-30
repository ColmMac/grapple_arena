--!strict
--!native
--[[
	Turns a pose into joint transforms. Pure maths: Rig.luau reads the measurements from a real character, the tests make them up.

	A pose (Body) does not list joint angles for the arms and legs. It says where the weapon's handle is and where the feet
	stand, and the limbs follow with inverse kinematics. Because of that a blade can point in any direction at all, feet
	stay planted while the body turns above them, and one set of poses fits avatars of every size.

	Spaces: "figure" space is the space of the HumanoidRootPart (-Z ahead, +X right), turned by Body.spin.
	The chest origin is Swing.CHEST_HEIGHT above its centre, the same point the hits are measured from.
	Handle convention: the blade runs along +Y of the handle, the cutting edge faces -Z.
]]
local IK = require(script.Parent.IK)

local Skeleton = {}

local CHEST = Vector3.new(0, 0.6, 0) -- Swing.CHEST_HEIGHT

-- c0: place of the joint in the parent part, c1: in the child part. child = parent * c0 * transform * c1:Inverse()
export type Joint = { c0: CFrame, c1: CFrame, inverse: CFrame }
export type Grip = { c0: CFrame, c1: CFrame, free: boolean } -- free: its Transform can be written, so the weapon may turn in the hand

export type Spec = {
	joints: { [string]: Joint },
	rightArm: IK.Limb,
	leftArm: IK.Limb,
	rightLeg: IK.Limb,
	leftLeg: IK.Limb,
	hips: Vector3, -- resting place of the lower torso, in root space
	rightAnkle: Vector3, -- resting places of the ankles, in root space
	leftAnkle: Vector3,
	scale: number, -- arm length compared with the default body
	grip: Grip,
	offGrip: Grip,
	leftGrip: Vector3, -- where the left hand holds the main weapon, in handle space
}

-- A pose. Angles in radians. Pitch: positive leans back. Yaw: positive turns left. Roll: positive tips left.
export type Body = {
	spin: number, -- turns the whole figure, feet included
	rootPos: Vector3, -- shift of the hips from where they rest
	rootPitch: number,
	rootYaw: number,
	rootRoll: number,
	waistPitch: number,
	waistYaw: number,
	waistRoll: number,
	neckPitch: number,
	neckYaw: number,
	neckRoll: number,
	main: CFrame, -- handle of the right hand's weapon, from the chest origin
	off: CFrame, -- the same for the left hand's weapon (Dual)
	left: number, -- 0 to 1: how much the left hand holds the main weapon
	leftHand: Vector3, -- where the left hand is when it holds nothing, from the chest origin
	rightFoot: Vector3, -- shift of the ankles from where they rest
	leftFoot: Vector3,
	rightToe: number, -- pitch of the feet; negative points the toes down
	leftToe: number,
	knees: number, -- yaw of knees and feet
}

export type Transforms = { [string]: CFrame }

Skeleton.JOINTS = {
	"Root",
	"Waist",
	"Neck",
	"RightShoulder",
	"RightElbow",
	"RightWrist",
	"LeftShoulder",
	"LeftElbow",
	"LeftWrist",
	"RightHip",
	"RightKnee",
	"RightAnkle",
	"LeftHip",
	"LeftKnee",
	"LeftAnkle",
}

-- If a weapon has no joint yet: a tool lies along the hand's -Z, as with Roblox's own RightGripAttachment
Skeleton.DEFAULT_GRIP = { c0 = CFrame.new(0, -0.158, 0) * CFrame.Angles(-math.pi / 2, 0, 0), c1 = CFrame.new(), free = true } :: Grip

local DEFAULT_ARM = 1.582 -- upper plus lower arm of the default body, across the hinge

function Skeleton.joint(c0: CFrame, c1: CFrame): Joint
	return { c0 = c0, c1 = c1, inverse = c0:Inverse() }
end

-- Nil if one of the joints is missing (not an R15 character, or it has not loaded completely)
function Skeleton.spec(joints: { [string]: Joint }, grip: Grip?, offGrip: Grip?, leftGrip: Vector3?): Spec?
	for _, name in Skeleton.JOINTS do
		if not joints[name] then
			return nil
		end
	end
	local function limb(first: string, middle: string, last: string, hinge: number): IK.Limb
		return IK.limb(joints[first].c1.Position, joints[middle].c0.Position, joints[middle].c1.Position, joints[last].c0.Position, hinge)
	end
	local lower = joints.Root.c0 * joints.Root.c1:Inverse()
	local function ankle(side: string): Vector3
		local at = lower
		for _, name in { "Hip", "Knee" } do
			local joint = joints[side .. name]
			at = at * joint.c0 * joint.c1:Inverse()
		end
		return (at * joints[side .. "Ankle"].c0).Position
	end
	local rightArm = limb("RightShoulder", "RightElbow", "RightWrist", 1)
	return {
		joints = joints,
		rightArm = rightArm,
		leftArm = limb("LeftShoulder", "LeftElbow", "LeftWrist", 1),
		rightLeg = limb("RightHip", "RightKnee", "RightAnkle", -1),
		leftLeg = limb("LeftHip", "LeftKnee", "LeftAnkle", -1),
		hips = lower.Position,
		rightAnkle = ankle("Right"),
		leftAnkle = ankle("Left"),
		scale = (rightArm.a + rightArm.b) / DEFAULT_ARM,
		grip = grip or Skeleton.DEFAULT_GRIP,
		offGrip = offGrip or Skeleton.DEFAULT_GRIP,
		leftGrip = leftGrip or Vector3.new(0, -0.9, 0),
	}
end

-- Poses -------------------------------------------------------------------------------------------
local LEG_NUMBERS = { "rightToe", "leftToe", "knees" }
local UPPER_NUMBERS = {
	"spin",
	"rootPitch",
	"rootYaw",
	"rootRoll",
	"waistPitch",
	"waistYaw",
	"waistRoll",
	"neckPitch",
	"neckYaw",
	"neckRoll",
	"left",
}

function Skeleton.body(): Body
	return {
		spin = 0,
		rootPos = Vector3.zero,
		rootPitch = 0,
		rootYaw = 0,
		rootRoll = 0,
		waistPitch = 0,
		waistYaw = 0,
		waistRoll = 0,
		neckPitch = 0,
		neckYaw = 0,
		neckRoll = 0,
		main = CFrame.new(0.9, -0.9, -0.6),
		off = CFrame.new(-0.9, -0.9, -0.6),
		left = 0,
		leftHand = Vector3.new(-1.1, -1.2, -0.3),
		rightFoot = Vector3.zero,
		leftFoot = Vector3.zero,
		rightToe = 0,
		leftToe = 0,
		knees = 0,
	}
end

function Skeleton.copy(from: Body, to: Body)
	for key, value in from :: any do
		(to :: any)[key] = value
	end
end

-- Moves `body` towards `target`: upper covers hips, torso, head, arms and weapon; legs only the feet
function Skeleton.mix(body: Body, target: Body, upper: number, legs: number?)
	local low = legs or upper
	local into, from = body :: any, target :: any
	if upper > 0 then
		if upper >= 1 then
			for _, key in UPPER_NUMBERS do
				into[key] = from[key]
			end
			body.rootPos, body.leftHand, body.main, body.off = target.rootPos, target.leftHand, target.main, target.off
		else
			for _, key in UPPER_NUMBERS do
				into[key] += (from[key] - into[key]) * upper
			end
			body.rootPos = body.rootPos:Lerp(target.rootPos, upper)
			body.leftHand = body.leftHand:Lerp(target.leftHand, upper)
			body.main = body.main:Lerp(target.main, upper)
			body.off = body.off:Lerp(target.off, upper)
		end
	end
	if low > 0 then
		local k = math.min(low, 1)
		for _, key in LEG_NUMBERS do
			into[key] += (from[key] - into[key]) * k
		end
		body.rightFoot = body.rightFoot:Lerp(target.rightFoot, k)
		body.leftFoot = body.leftFoot:Lerp(target.leftFoot, k)
	end
end

-- Solving -----------------------------------------------------------------------------------------
-- A hand that continues the forearm (`down`) and closes round a shaft running along `dir`
local function handTurn(down: Vector3, dir: Vector3, edge: Vector3): CFrame
	-- The edge has a small say, so nothing flips when the blade points straight along the arm
	local ahead = dir - down * dir:Dot(down) + (edge - down * edge:Dot(down)) * 0.3
	if ahead.Magnitude < 1e-3 then
		ahead = down:Cross(Vector3.xAxis)
		if ahead.Magnitude < 1e-3 then
			ahead = down:Cross(Vector3.zAxis)
		end
	end
	local y, z = -down, -ahead.Unit
	return CFrame.fromMatrix(Vector3.zero, y:Cross(z), y, z)
end

-- Elbows point down and back, and swing out to the side and forward as the hand goes up
local function elbowPole(torso: CFrame, reach: Vector3, side: number): Vector3
	local up = math.clamp(torso:VectorToObjectSpace(reach).Y / 1.6, -0.4, 1)
	local raised = math.max(up, 0)
	return torso:VectorToWorldSpace(Vector3.new(side * (0.6 + 0.5 * raised), -0.75 + 0.55 * up, 0.5 - 0.75 * raised))
end

-- Pulls `handle` in until `point` (in handle space) is no further than `reach` from the shoulder
local function pull(handle: CFrame, point: Vector3, shoulder: Vector3, reach: number, share: number): CFrame
	local away = handle * point - shoulder
	local distance = away.Magnitude
	if distance <= reach then
		return handle
	end
	return handle - away * ((1 - reach / distance) * share)
end

-- How far along the shaft the left hand holds it: at the marked place if the arm is long enough, else slid towards the right hand
local function slide(near: Vector3, far: Vector3, shoulder: Vector3, reach: number): Vector3
	if (far - shoulder).Magnitude <= reach then
		return far
	end
	local shaft, out = far - near, near - shoulder
	local a, b, c = shaft:Dot(shaft), 2 * shaft:Dot(out), out:Dot(out) - reach * reach
	if a < 1e-6 then
		return far
	end
	local inside = b * b - 4 * a * c
	local at = if inside > 0 then (-b + math.sqrt(inside)) / (2 * a) else -b / (2 * a)
	return near + shaft * math.clamp(at, 0.3, 1)
end

-- Poses one arm so its hand holds `point`. Writes shoulder, elbow and wrist; returns where the hand ended up.
local function arm(
	spec: Spec,
	limb: IK.Limb,
	side: number,
	torso: CFrame,
	point: Vector3,
	dir: Vector3,
	edge: Vector3,
	fixed: CFrame?, -- the hand's exact orientation, if the weapon cannot turn in it
	out: Transforms
): CFrame
	local right = side > 0
	local shoulder = if right then spec.joints.RightShoulder else spec.joints.LeftShoulder
	local elbow = if right then spec.joints.RightElbow else spec.joints.LeftElbow
	local wrist = if right then spec.joints.RightWrist else spec.joints.LeftWrist
	local palm = (if right then spec.grip else spec.offGrip).c0.Position - wrist.c1.Position
	local from = (torso * shoulder.c0).Position
	local toward = point - from
	local pole = elbowPole(torso, toward, side)
	local down = if toward.Magnitude > 1e-3 then toward.Unit else -Vector3.yAxis

	-- The hand's direction depends on the forearm and the other way round. Two rounds are enough to agree.
	local turn = fixed or handTurn(down, dir, edge)
	local upper, lower, reached = IK.solve(limb, from, point - turn * palm, pole)
	if not fixed then
		turn = handTurn(-lower.UpVector, dir, edge)
		upper, lower, reached = IK.solve(limb, from, point - turn * palm, pole)
	end
	local hand = CFrame.new(reached) * turn * CFrame.new(-wrist.c1.Position)
	out[if right then "RightShoulder" else "LeftShoulder"] = shoulder.inverse * torso:ToObjectSpace(upper) * shoulder.c1
	out[if right then "RightElbow" else "LeftElbow"] = elbow.inverse * upper:ToObjectSpace(lower) * elbow.c1
	out[if right then "RightWrist" else "LeftWrist"] = wrist.inverse * lower:ToObjectSpace(hand) * wrist.c1
	return hand
end

local function leg(spec: Spec, side: string, limb: IK.Limb, lower: CFrame, ankle: Vector3, foot: CFrame, pole: Vector3, out: Transforms)
	local hip, knee, last = spec.joints[side .. "Hip"], spec.joints[side .. "Knee"], spec.joints[side .. "Ankle"]
	local thigh, shin, reached = IK.solve(limb, (lower * hip.c0).Position, ankle, pole)
	out[side .. "Hip"] = hip.inverse * lower:ToObjectSpace(thigh) * hip.c1
	out[side .. "Knee"] = knee.inverse * thigh:ToObjectSpace(shin) * knee.c1
	out[side .. "Ankle"] = last.inverse * shin:ToObjectSpace(CFrame.new(reached) * foot * CFrame.new(-last.c1.Position)) * last.c1
end

-- The turn that a joint needs so its child is turned by `turn` against its resting pose
local function pivot(joint: Joint, turn: CFrame): CFrame
	local rest = joint.c0.Rotation
	return rest:Inverse() * turn * rest
end

--[[
	Fills `out` with one Transform per joint, and for the weapons under "WeaponGrip" and "OffhandGrip".
	dual: the left hand holds its own weapon (Body.off) and not the shaft of the main one.
]]
function Skeleton.solve(spec: Spec, body: Body, dual: boolean, out: Transforms)
	local joints = spec.joints
	local figure = CFrame.Angles(0, body.spin, 0)
	local lower = figure * CFrame.new(spec.hips + body.rootPos) * CFrame.fromOrientation(body.rootPitch, body.rootYaw, body.rootRoll)
	out.Root = joints.Root.inverse * lower * joints.Root.c1
	out.Waist = pivot(joints.Waist, CFrame.fromOrientation(body.waistPitch, body.waistYaw, body.waistRoll))
	out.Neck = pivot(joints.Neck, CFrame.fromOrientation(body.neckPitch, body.neckYaw, body.neckRoll))
	local torso = lower * joints.Waist.c0 * out.Waist * joints.Waist.c1:Inverse()

	-- weapon first, arms after it
	local chest = figure * CFrame.new(CHEST)
	local rightFrom = (torso * joints.RightShoulder.c0).Position
	local leftFrom = (torso * joints.LeftShoulder.c0).Position
	local rightReach = (IK.reach(spec.rightArm) + (spec.grip.c0.Position - joints.RightWrist.c1.Position).Magnitude) * 0.96
	local leftReach = (IK.reach(spec.leftArm) + (spec.offGrip.c0.Position - joints.LeftWrist.c1.Position).Magnitude) * 0.96
	local held = spec.grip.c1.Position
	local main = chest * body.main
	if not dual and body.left > 0.01 then
		for _ = 1, 2 do
			main = pull(main, held, rightFrom, rightReach, 1)
			main = pull(main, spec.leftGrip, leftFrom, leftReach, 0.8 * body.left)
		end
	end
	main = pull(main, held, rightFrom, rightReach, 1)

	local function weapon(grip: Grip, handle: CFrame, side: number, limb: IK.Limb, name: string)
		local fixed = if grip.free then nil else (handle * grip.c1 * grip.c0:Inverse()).Rotation
		local hand = arm(spec, limb, side, torso, handle * grip.c1.Position, handle.UpVector, handle.LookVector, fixed, out)
		out[name] = if grip.free then (grip.c0:Inverse() * hand:Inverse() * handle * grip.c1).Rotation else nil
	end
	weapon(spec.grip, main, 1, spec.rightArm, "WeaponGrip")

	if dual then
		weapon(spec.offGrip, pull(chest * body.off, spec.offGrip.c1.Position, leftFrom, leftReach, 1), -1, spec.leftArm, "OffhandGrip")
	else
		local point = chest * body.leftHand
		local dir, edge = torso.LookVector, -torso.RightVector
		if body.left > 0.01 then
			local on = slide(main * held, main * spec.leftGrip, leftFrom, leftReach)
			point = point:Lerp(on, body.left)
			dir, edge = dir:Lerp(main.UpVector, body.left), edge:Lerp(main.LookVector, body.left)
		end
		arm(spec, spec.leftArm, -1, torso, point, dir, edge, nil, out)
	end

	-- feet
	local facing = figure * CFrame.Angles(0, body.knees, 0)
	local ahead = facing.LookVector + Vector3.new(0, 0.15, 0)
	local outward = facing.RightVector * 0.12
	leg(
		spec,
		"Right",
		spec.rightLeg,
		lower,
		figure * (spec.rightAnkle + body.rightFoot),
		facing * CFrame.Angles(body.rightToe, -0.12, 0),
		ahead + outward,
		out
	)
	leg(
		spec,
		"Left",
		spec.leftLeg,
		lower,
		figure * (spec.leftAnkle + body.leftFoot),
		facing * CFrame.Angles(body.leftToe, 0.12, 0),
		ahead - outward,
		out
	)
end

return Skeleton
