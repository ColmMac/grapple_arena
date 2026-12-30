--!strict
--[[
	Reads the joints of a real character for Skeleton, and writes the solved transforms back.

	Characters have AnimationConstraint joints; Motor6D is the older kind and still handled. Both sit in the child part under the
	same names and both have a Transform. An AnimationConstraint has no C0 and C1 of its own: its two attachments play that part.
	They are only read. Moving them would spoil retargeting.
]]
local Skeleton = require(script.Parent.Skeleton)

local Rig = {}

type Link = { instance: any, flip: boolean }
export type Rig = {
	spec: Skeleton.Spec,
	links: { [string]: Link },
	transforms: Skeleton.Transforms,
}

local WANTED: { [string]: boolean } = {}
for _, name in Skeleton.JOINTS do
	WANTED[name] = true
end

-- The two parts a joint connects
local function ends(joint: Instance): (Instance?, Instance?)
	if joint:IsA("Constraint") then
		local constraint = joint :: any
		local a0: Attachment?, a1: Attachment? = constraint.Attachment0, constraint.Attachment1
		return a0 and a0.Parent, a1 and a1.Parent
	elseif joint:IsA("JointInstance") then
		local old = joint :: any
		return old.Part0, old.Part1
	end
	return nil, nil
end

-- The joint's place in its first and in its second part, and whether the first is `parent`
local function frames(joint: Instance, parent: Instance?): (CFrame?, CFrame?, boolean)
	local c0: CFrame, c1: CFrame
	if joint:IsA("AnimationConstraint") or joint:IsA("RigidConstraint") then
		local constraint = joint :: any
		if not constraint.Attachment0 or not constraint.Attachment1 then
			return nil, nil, false
		end
		c0, c1 = constraint.Attachment0.CFrame, constraint.Attachment1.CFrame
	elseif joint:IsA("JointInstance") then
		local old = joint :: any
		c0, c1 = old.C0, old.C1
	else
		return nil, nil, false
	end
	if parent and (ends(joint)) ~= parent then
		return c1, c0, true
	end
	return c0, c1, false
end

local function grip(model: Model, name: string, handName: string): (Skeleton.Grip?, Link?)
	local joint = model:FindFirstChild(name, true)
	if not joint then
		return nil, nil
	end
	local c0, c1, flip = frames(joint, model:FindFirstChild(handName))
	if not c0 or not c1 then
		return nil, nil
	end
	local free = joint:IsA("Motor6D") or joint:IsA("AnimationConstraint")
	return { c0 = c0, c1 = c1, free = free }, if free then { instance = joint, flip = flip } else nil
end

-- How far a weapon reaches along +Y and along -Y of the part that is held, and to the cutting side (-Z)
local function measure(handle: BasePart): (number, number, number)
	local high, low, edge = 0, 0, 0
	local model = handle.Parent
	for _, part in if model then model:GetChildren() else {} do
		-- ribbons may touch the ground
		if part:IsA("BasePart") and part ~= handle and part.Transparency < 1 and part.Name ~= "Ribbon" then
			local place, half = handle.CFrame:ToObjectSpace(part.CFrame), part.Size / 2
			local extent = math.abs(place.RightVector.Y) * half.X
				+ math.abs(place.UpVector.Y) * half.Y
				+ math.abs(place.LookVector.Y) * half.Z
			high, low = math.max(high, place.Y + extent), math.min(low, place.Y - extent)
			local depth = math.abs(place.RightVector.Z) * half.X
				+ math.abs(place.UpVector.Z) * half.Y
				+ math.abs(place.LookVector.Z) * half.Z
			edge = math.max(edge, depth - place.Z)
		end
	end
	return high, -low, edge
end

-- The part of the weapon that a grip joint holds. Not looked for by the name "Handle": hats have one too.
local function heldBy(model: Model, jointName: string, handName: string): BasePart?
	local joint, hand = model:FindFirstChild(jointName, true), model:FindFirstChild(handName)
	if not joint then
		return nil
	end
	local first, second = ends(joint)
	local handle = if first == hand then second else first
	return if handle and handle:IsA("BasePart") then handle else nil
end

-- Nil while the character is incomplete
function Rig.read(model: Model): Rig?
	local joints: { [string]: Skeleton.Joint }, links: { [string]: Link } = {}, {}
	for _, item in model:GetDescendants() do
		if WANTED[item.Name] and (item:IsA("AnimationConstraint") or item:IsA("Motor6D")) then
			local c0, c1 = frames(item)
			if c0 and c1 then
				joints[item.Name] = Skeleton.joint(c0, c1)
				links[item.Name] = { instance = item, flip = false }
			end
		end
	end
	local main, mainLink = grip(model, "WeaponGrip", "RightHand")
	local off, offLink = grip(model, "OffhandGrip", "LeftHand")
	links.WeaponGrip, links.OffhandGrip = mainLink :: any, offLink :: any

	local lengths = { 3, 1, 3, 0 }
	local leftGrip: number? = nil
	local handle, offHandle = heldBy(model, "WeaponGrip", "RightHand"), heldBy(model, "OffhandGrip", "LeftHand")
	if handle then
		lengths[1], lengths[2], lengths[4] = measure(handle)
		-- LeftGrip marks where the left hand goes
		local mark = handle:FindFirstChild("LeftGrip")
		if mark and mark:IsA("Attachment") then
			leftGrip = mark.Position.Y
		end
	end
	if offHandle then
		lengths[3] = measure(offHandle)
	end
	local spec = Skeleton.spec(joints, main, off, leftGrip, lengths)
	if not spec then
		return nil
	end
	return { spec = spec, links = links, transforms = {} }
end

function Rig.apply(rig: Rig)
	for name, transform in rig.transforms do
		local link = rig.links[name]
		if link then
			link.instance.Transform = if link.flip then transform:Inverse() else transform
		end
	end
end

return Rig
