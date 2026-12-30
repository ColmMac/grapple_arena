--!strict
--[[
	A body that falls for real when a fighter is eliminated.

	The character itself belongs to its player's device and may be taken away by the server at any moment, so its joints are left
	alone. Instead this client makes a copy that only it can see, loosens the joints of the copy and hides the original.
	Needs AnimationConstraint joints; with old Motor6D characters it returns nil and the caller plays a drawn collapse.
]]
local Debris = game:GetService("Debris")

local Ragdoll = {}

local LIFE, FADE = 2.4, 0.6
local STIFFNESS = 45 -- torque left in the joints: limp, but not like a chain
local SOLID = {
	Head = true,
	UpperTorso = true,
	LowerTorso = true,
	RightUpperArm = true,
	RightLowerArm = true,
	LeftUpperArm = true,
	LeftLowerArm = true,
	RightUpperLeg = true,
	RightLowerLeg = true,
	LeftUpperLeg = true,
	LeftLowerLeg = true,
}
local DROPPED = { "BaseScript", "BillboardGui", "ForceField", "Highlight", "Sound", "ParticleEmitter", "Trail", "ProximityPrompt" }

local function hide(model: Instance, amount: number)
	for _, item in model:GetDescendants() do
		if item:IsA("BasePart") or item:IsA("Decal") then
			(item :: any).LocalTransparencyModifier = amount
		end
	end
end

function Ragdoll.show(model: Model)
	hide(model, 0)
end

function Ragdoll.spawn(model: Model, velocity: Vector3, turn: Vector3): Model?
	local loose = 0
	for _, item in model:GetDescendants() do
		if item:IsA("AnimationConstraint") then
			loose += 1
		end
	end
	if loose < 14 then
		return nil
	end
	local archivable = model.Archivable
	model.Archivable = true
	local body = model:Clone()
	model.Archivable = archivable
	if not body then
		return nil
	end
	body.Name = "Fallen"
	for name in body:GetAttributes() do
		body:SetAttribute(name, nil) -- nobody may take the copy for a fighter
	end
	for _, item in body:GetDescendants() do
		for _, class in DROPPED do
			if item:IsA(class) then
				item:Destroy()
				break
			end
		end
	end

	-- the copy starts in the pose the original is in
	for _, item in body:GetDescendants() do
		if item:IsA("AnimationConstraint") then
			local part = item.Parent and model:FindFirstChild(item.Parent.Name, true)
			local twin = part and part:FindFirstChild(item.Name)
			if twin and twin:IsA("AnimationConstraint") then
				item.Transform = twin.Transform
			end
			-- The weapon stays in the hand
			if item.Name ~= "WeaponGrip" and item.Name ~= "OffhandGrip" then
				item.IsKinematic = false
				item.MaxTorque = STIFFNESS
			end
		elseif item:IsA("BallSocketConstraint") then
			item.Enabled = true
		elseif item:IsA("BasePart") then
			item.Anchored = false
			item.CanCollide = SOLID[item.Name] == true
			item.CanTouch, item.CanQuery = false, false
			item.LocalTransparencyModifier = 0
		end
	end
	local humanoid = body:FindFirstChildOfClass("Humanoid")
	if humanoid then
		-- Kept only because shirts and trousers are drawn through it
		humanoid.BreakJointsOnDeath = false
		humanoid.EvaluateStateMachine = false
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	end
	body.Parent = workspace
	for _, item in body:GetChildren() do
		if item:IsA("BasePart") then
			item.AssemblyLinearVelocity = velocity
			item.AssemblyAngularVelocity = turn
		end
	end
	hide(model, 1)

	Debris:AddItem(body, LIFE + 0.5)
	task.delay(LIFE - FADE, function()
		local from = os.clock()
		while body.Parent do
			local k = (os.clock() - from) / FADE
			if k >= 1 then
				body:Destroy()
				return
			end
			hide(body, k)
			task.wait()
		end
	end)
	return body
end

return Ragdoll
