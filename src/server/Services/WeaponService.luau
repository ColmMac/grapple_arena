--!strict
-- STUB. Owner: Blender and assets. The functions below are the agreed interface (docs/ARCHITECTURE.md); replace the bodies, keep the signatures.
local Types = require(game:GetService("ReplicatedStorage").Shared.Types)

local WeaponService = {}

function WeaponService.init() end

function WeaponService.start() end

-- Puts the weapon model in the fighter's hands. Joints are named WeaponGrip (right hand) and OffhandGrip (left hand).
function WeaponService.equip(fighter: Types.Fighter, skin: string?) end

return WeaponService
