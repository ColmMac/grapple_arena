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

function WeaponService.init() end

function WeaponService.start() end

-- Puts the weapon model in the fighter's hands. Joints are named WeaponGrip (right hand) and OffhandGrip (left hand).
function WeaponService.equip(fighter: Types.Fighter, skin: string?)
	local character = fighter.model
	if not character:FindFirstChild("RightHand") then
		warn(`[WeaponService] {fighter.name} has no RightHand to hold a weapon`)
	elseif not WeaponModels.arm(character, fighter.weapon, skin or character:GetAttribute("Skin") :: string?) then
		warn(`[WeaponService] There is no model for {fighter.weapon}. Were the assets built (tools/build_assets.sh)?`)
	end
end

return WeaponService
