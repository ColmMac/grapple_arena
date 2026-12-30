--!strict
-- STUB. Owner: Blender and assets. The functions below are the agreed interface (docs/ARCHITECTURE.md); replace the bodies, keep the signatures.
local Types = require(script.Parent.Types)

local WeaponModels = {}

-- A copy of the weapon. PrimaryPart "Handle" sits where the right hand holds it: blade along +Y, cutting edge towards -Z. Attachments: Base and Tip on the blade, LeftGrip. Dual Daggers has a child Model "Offhand" built the same way.
function WeaponModels.create(weapon: Types.WeaponId, skin: string?): Model?
	return nil
end

function WeaponModels.applySkin(model: Model, skin: string?) end

return WeaponModels
