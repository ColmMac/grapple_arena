--!strict
--[[
	Puts weapons in fighters' hands. The model is called "Weapon" and lives in the character, so it goes when the character
	goes. Its Handle hangs on the right hand by the Motor6D "WeaponGrip" (in RightHand); the second dagger hangs on the left
	by "OffhandGrip" (in LeftHand). Animations may move both joints through Transform.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Types = require(ReplicatedStorage.Shared.Types)
local WeaponModels = require(ReplicatedStorage.Shared.WeaponModels)

local WeaponService = {}

local REST = CFrame.new(0, -0.158, 0) * CFrame.Angles(-math.pi / 2, 0, 0) -- where Roblox's own hands hold things

function WeaponService.init() end

function WeaponService.start() end

-- Joins the parts of one model to its Handle, and the Handle to a hand
local function hold(model: Model, hand: BasePart, gripName: string, jointName: string, weapon: Types.WeaponId)
	local handle = model.PrimaryPart :: BasePart
	local grip = hand:FindFirstChild(gripName)
	local offset = WeaponModels.gripOffset(weapon, if grip and grip:IsA("Attachment") then grip.CFrame else REST)
	model:PivotTo(hand.CFrame * offset)
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") then
			if part ~= handle then
				local weld = Instance.new("WeldConstraint")
				weld.Part0, weld.Part1 = handle, part
				weld.Parent = part
			end
			part.Massless = true
			part.CanCollide, part.CanTouch, part.CanQuery = false, false, false
		end
	end
	local joint = Instance.new("Motor6D")
	joint.Name = jointName
	joint.Part0, joint.Part1 = hand, handle
	joint.C0 = offset
	joint.Parent = hand
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") then
			part.Anchored = false
		end
	end
end

-- Puts the weapon model in the fighter's hands. Joints are named WeaponGrip (right hand) and OffhandGrip (left hand).
function WeaponService.equip(fighter: Types.Fighter, skin: string?)
	local character = fighter.model
	local right, left = character:FindFirstChild("RightHand"), character:FindFirstChild("LeftHand")
	for _, old in
		{ character:FindFirstChild("Weapon"), right and right:FindFirstChild("WeaponGrip"), left and left:FindFirstChild("OffhandGrip") }
	do
		old:Destroy()
	end
	if not (right and right:IsA("BasePart")) then
		warn(`[WeaponService] {fighter.name} has no RightHand to hold a weapon`)
		return
	end
	local model = WeaponModels.create(fighter.weapon, skin or character:GetAttribute("Skin") :: string?)
	if not model then
		warn(`[WeaponService] There is no model for {fighter.weapon}. Were the assets built (tools/build_assets.sh)?`)
		return
	end
	model.Name = "Weapon"
	local offhand = model:FindFirstChild("Offhand")
	model.Parent = character
	hold(model, right, "RightGripAttachment", "WeaponGrip", fighter.weapon)
	if offhand and offhand:IsA("Model") then
		if left and left:IsA("BasePart") then
			hold(offhand, left, "LeftGripAttachment", "OffhandGrip", fighter.weapon)
		else
			offhand:Destroy()
		end
	end
end

return WeaponService
