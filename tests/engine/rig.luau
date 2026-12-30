--[[
	A standard R15 character as Players:CreateHumanoidModelFromDescription and LoadCharacter make it. Measured in Studio,
	December 2026: 15 kinematic AnimationConstraints named after the joint and parented to the child part, between
	attachments called <Joint>RigAttachment, plus BallSocketConstraints, no Motor6Ds; HipHeight 2.192.
	Rig.motors = true builds the older Motor6D kind instead, so both can be tested.
]]
local Core = require("./core")
local Data = require("./datatypes")
local Instances = require("./instance")
local M = require("./math")
local V, CF = M.Vector3.new, M.CFrame
local E = Data.Enum

local Rig = { motors = false }
local LEG = 1.096 -- makes the feet touch the ground at the measured HipHeight
local PARTS = {
	{ "HumanoidRootPart", 2, 2, 1 },
	{ "LowerTorso", 2, 0.4, 1 },
	{ "UpperTorso", 2, 1.6, 1 },
	{ "Head", 1.2, 1.2, 1.2 },
	{ "RightUpperArm", 1, 1.169, 1 },
	{ "RightLowerArm", 1, 1.052, 1 },
	{ "RightHand", 1, 0.3, 1 },
	{ "LeftUpperArm", 1, 1.169, 1 },
	{ "LeftLowerArm", 1, 1.052, 1 },
	{ "LeftHand", 1, 0.3, 1 },
	{ "RightUpperLeg", 1, 1.217 * LEG, 1 },
	{ "RightLowerLeg", 1, 1.193 * LEG, 1 },
	{ "RightFoot", 1, 0.3 * LEG, 1 },
	{ "LeftUpperLeg", 1, 1.217 * LEG, 1 },
	{ "LeftLowerLeg", 1, 1.193 * LEG, 1 },
	{ "LeftFoot", 1, 0.3 * LEG, 1 },
}
-- joint, parent part, child part, where on the parent, where on the child
local JOINTS = {
	{ "Root", "HumanoidRootPart", "LowerTorso", V(0, -1, 0), V(0, -0.2, 0) },
	{ "Waist", "LowerTorso", "UpperTorso", V(0, 0.2, 0), V(0, -0.8, 0) },
	{ "Neck", "UpperTorso", "Head", V(0, 0.8, 0), V(0, -0.6, 0) },
	{ "RightShoulder", "UpperTorso", "RightUpperArm", V(1, 0.563, 0), V(-0.5, 0.394, 0) },
	{ "RightElbow", "RightUpperArm", "RightLowerArm", V(0, -0.334, 0), V(0, 0.259, 0) },
	{ "RightWrist", "RightLowerArm", "RightHand", V(0, -0.501, 0), V(0, 0.125, 0) },
	{ "LeftShoulder", "UpperTorso", "LeftUpperArm", V(-1, 0.563, 0), V(0.5, 0.394, 0) },
	{ "LeftElbow", "LeftUpperArm", "LeftLowerArm", V(0, -0.334, 0), V(0, 0.259, 0) },
	{ "LeftWrist", "LeftLowerArm", "LeftHand", V(0, -0.501, 0), V(0, 0.125, 0) },
	{ "RightHip", "LowerTorso", "RightUpperLeg", V(0.5, -0.2, 0), V(0, 0.421 * LEG, 0) },
	{ "RightKnee", "RightUpperLeg", "RightLowerLeg", V(0, -0.401 * LEG, 0), V(0, 0.379 * LEG, 0) },
	{ "RightAnkle", "RightLowerLeg", "RightFoot", V(0, -0.547 * LEG, 0), V(0, 0.102 * LEG, 0) },
	{ "LeftHip", "LowerTorso", "LeftUpperLeg", V(-0.5, -0.2, 0), V(0, 0.421 * LEG, 0) },
	{ "LeftKnee", "LeftUpperLeg", "LeftLowerLeg", V(0, -0.401 * LEG, 0), V(0, 0.379 * LEG, 0) },
	{ "LeftAnkle", "LeftLowerLeg", "LeftFoot", V(0, -0.547 * LEG, 0), V(0, 0.102 * LEG, 0) },
}
Rig.JOINTS = JOINTS

function Rig.build(name: string)
	local make = Instances.make
	local model = make("Model", name)
	local parts = {}
	for _, spec in PARTS do
		local isRoot = spec[1] == "HumanoidRootPart"
		local part = make(if isRoot then "Part" else "MeshPart", spec[1] :: string)
		part.Size = V(spec[2] :: number, spec[3] :: number, spec[4] :: number)
		part.CanCollide = spec[1] == "UpperTorso" or spec[1] == "LowerTorso" or spec[1] == "Head"
		if isRoot then
			part.Transparency = 1
		end
		parts[spec[1]] = part
	end
	local function attachment(part, label, at)
		local made = make("Attachment", label)
		made.CFrame = if M.isCF(at) then at else CF.new(at)
		made.Parent = part
		return made
	end
	for _, spec in JOINTS do
		local joint, above, below = spec[1] :: string, parts[spec[2]], parts[spec[3]]
		below.CFrame = above.CFrame * CF.new(spec[4]) * CF.new(spec[5]):Inverse()
		local a0 = attachment(above, joint .. "RigAttachment", spec[4])
		local a1 = attachment(below, joint .. "RigAttachment", spec[5])
		if Rig.motors then
			local motor = make("Motor6D", joint)
			motor.C0, motor.C1 = CF.new(spec[4]), CF.new(spec[5])
			motor.Part0, motor.Part1 = above, below
			motor.Parent = below
		else
			local constraint = make("AnimationConstraint", joint)
			constraint.IsKinematic = true
			constraint.Attachment0, constraint.Attachment1 = a0, a1
			constraint.Parent = below
			local socket = make("BallSocketConstraint", joint .. "BallSocket")
			socket.Attachment0, socket.Attachment1 = a0, a1
			socket.Parent = below
		end
	end
	attachment(parts.RightHand, "RightGripAttachment", CF.new(0, -0.15, 0) * CF.Angles(-math.pi / 2, 0, 0))
	attachment(parts.LeftHand, "LeftGripAttachment", CF.new(0, -0.15, 0) * CF.Angles(-math.pi / 2, 0, 0))
	attachment(parts.Head, "HatAttachment", V(0, 0.6, 0))
	attachment(parts.UpperTorso, "BodyBackAttachment", V(0, 0, 0.5))
	for _, spec in PARTS do
		parts[spec[1]].Parent = model
	end
	local hat = make("Accessory", "Hair")
	local handle = make("Part", "Handle")
	handle.Size, handle.CanCollide = V(1.3, 0.8, 1.3), false
	handle.CFrame = parts.Head.CFrame * CF.new(0, 0.6, 0)
	local weld = make("Weld", "AccessoryWeld")
	weld.C1 = CF.new(0, 0.6, 0)
	weld.Part0, weld.Part1 = handle, parts.Head
	weld.Parent = handle
	handle.Parent = hat
	hat.Parent = model
	make("BodyColors", "Body Colors").Parent = model
	local humanoid = make("Humanoid", "Humanoid")
	humanoid.RigType = E.HumanoidRigType.R15
	humanoid.HipHeight = 2.192
	make("Animator", "Animator").Parent = humanoid
	make("HumanoidDescription", "HumanoidDescription").Parent = humanoid
	humanoid.Parent = model
	model.PrimaryPart = parts.HumanoidRootPart
	return model
end
Rig.core = Core
return Rig
