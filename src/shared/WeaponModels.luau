--!strict
--[[
	Weapon models for the hand (WeaponService) and for pictures (interface). Runs on both sides.

	A model has an invisible PrimaryPart "Handle" where the right hand holds it: blade along +Y, cutting edge towards -Z.
	Handle carries the Attachments Base and Tip (ends of the blade, for trails) and, for two-handed weapons, LeftGrip.
	Visible parts: Blade, Edge, Guard, Grip, Gem (and the spear's Ribbon). Everything is anchored: PivotTo moves the lot.
	Dual Daggers has a child Model "Offhand" built the same way, lying next to the first so the pair makes a picture.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ProgressionConfig = require(script.Parent.ProgressionConfig)
local Types = require(script.Parent.Types)

local WeaponModels = {}

-- How far the blade is tipped up from straight ahead when the arm hangs down, in degrees. The spear is long at the back too.
WeaponModels.GripTilt = { Greatsword = 45, DualDaggers = 30, Spear = 18, BattleAxe = 45 } :: { [Types.WeaponId]: number }

-- C0 of the joint between a hand and a Handle. grip: CFrame of the hand's Right- or LeftGripAttachment.
function WeaponModels.gripOffset(weapon: Types.WeaponId, grip: CFrame): CFrame
	return grip * CFrame.Angles(math.rad(WeaponModels.GripTilt[weapon] or 0), 0, 0)
end

local function templateOf(weapon: string): Model?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local rack = assets and assets:FindFirstChild("Weapons")
	return (rack and rack:FindFirstChild(weapon)) :: Model?
end

-- The same part in the untouched template
local function original(part: Instance, model: Model, template: Model): BasePart?
	local home: Instance? = if part.Parent == model then template else template:FindFirstChild((part.Parent :: Instance).Name)
	return (home and home:FindFirstChild(part.Name)) :: BasePart?
end

-- Copies made before the server had finished the meshes. They get the real shapes as soon as those exist.
local early: { [Model]: Model } = {}
local listening = false

local function upgrade(model: Model, template: Model)
	for _, old in model:GetDescendants() do
		if old:IsA("Part") and old:GetAttribute("Mesh") then
			local source = original(old, model, template)
			if source and source:IsA("MeshPart") then
				local new = source:Clone()
				new.CFrame = old.CFrame
				new.Anchored = old.Anchored
				new.Color, new.Material, new.Reflectance = old.Color, old.Material, old.Reflectance
				if not old:GetAttribute("MeshOnly") then
					new.Transparency = old.Transparency
				end
				new.Parent = old.Parent
				for _, child in old:GetChildren() do
					if child:IsA("WeldConstraint") and child.Part1 == old then
						child.Part1 = new
					end
					child.Parent = new
				end
				old:Destroy()
			end
		end
	end
end

local function rackOf(): Instance?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	return assets and assets:FindFirstChild("Weapons")
end

-- Do the weapons have their real shapes yet (or as good as they will get)?
function WeaponModels.ready(): boolean
	local rack = rackOf()
	return rack == nil or rack:GetAttribute("Ready") ~= false
end

-- Calls back once they do; at once if that is now
function WeaponModels.whenReady(callback: () -> ())
	local rack = rackOf()
	if not rack or WeaponModels.ready() then
		callback()
		return
	end
	local connection: RBXScriptConnection
	connection = rack:GetAttributeChangedSignal("Ready"):Connect(function()
		if WeaponModels.ready() then
			connection:Disconnect()
			callback()
		end
	end)
end

local function upgradeLater(model: Model, template: Model)
	if WeaponModels.ready() then
		return
	end
	early[model] = template
	if not listening then
		listening = true
		WeaponModels.whenReady(function()
			listening = false
			local models = early
			early = {}
			for copy, from in models do
				upgrade(copy, from)
			end
		end)
	end
end

-- Colours the parts of a weapon the way a skin says; without a skin, the way they were made
function WeaponModels.applySkin(model: Model, skin: string?)
	local template = templateOf(tostring(model:GetAttribute("Weapon")))
	if not template then
		return
	end
	local cosmetic = if skin and skin ~= "" then ProgressionConfig.Cosmetics[skin] else nil
	local looks = (cosmetic and cosmetic.parts or {}) :: { [string]: ProgressionConfig.Look }
	model:SetAttribute("Skin", if cosmetic then skin else nil)
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part:GetAttribute("Mesh") then
			local base = original(part, model, template)
			-- the ribbon goes with the edge, unless the skin has something to say about it
			local look: ProgressionConfig.Look = looks[part.Name]
				or (if part.Name == "Ribbon" and looks.Edge then { color = looks.Edge.color } else {})
			if base then
				part.Color = look.color or base.Color
				part.Reflectance = look.reflectance or base.Reflectance
				part.Material = base.Material
			end
			if look.material then
				local ok, material = pcall(function()
					return (Enum.Material :: any)[look.material]
				end)
				if ok then
					part.Material = material
				else
					warn(`[WeaponModels] Skin {skin}: there is no material called {look.material}`)
				end
			end
		end
	end
end

-- A copy of the weapon in this skin ("" or nil: none). nil if there is no such model.
function WeaponModels.create(weapon: Types.WeaponId, skin: string?): Model?
	local template = templateOf(weapon)
	if not template then
		return nil
	end
	local model = template:Clone()
	WeaponModels.applySkin(model, skin)
	upgradeLater(model, template)
	return model
end

local REST = CFrame.new(0, -0.158, 0) * CFrame.Angles(-math.pi / 2, 0, 0) -- where Roblox's own hands hold things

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

--[[
	Puts a weapon in the hands of a character, instead of the one it holds. Joints are named WeaponGrip (right hand) and
	OffhandGrip (left hand). Nil if there is no such model or no hand.
]]
function WeaponModels.arm(character: Model, weapon: Types.WeaponId, skin: string?): Model?
	local right, left = character:FindFirstChild("RightHand"), character:FindFirstChild("LeftHand")
	for _, old in
		{ character:FindFirstChild("Weapon"), right and right:FindFirstChild("WeaponGrip"), left and left:FindFirstChild("OffhandGrip") }
	do
		old:Destroy()
	end
	if not (right and right:IsA("BasePart")) then
		return nil
	end
	local model = WeaponModels.create(weapon, skin)
	if not model then
		return nil
	end
	model.Name = "Weapon"
	local offhand = model:FindFirstChild("Offhand")
	model.Parent = character
	hold(model, right, "RightGripAttachment", "WeaponGrip", weapon)
	if offhand and offhand:IsA("Model") then
		if left and left:IsA("BasePart") then
			hold(offhand, left, "LeftGripAttachment", "OffhandGrip", weapon)
		else
			offhand:Destroy()
		end
	end
	return model
end

return WeaponModels
