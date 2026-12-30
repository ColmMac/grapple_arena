--!strict
-- STUB. Owner: Game systems. The functions below are the agreed interface (docs/ARCHITECTURE.md); replace the bodies, keep the signatures.
local Types = require(game:GetService("ReplicatedStorage").Shared.Types)

local CosmeticsService = {}

function CosmeticsService.init() end

function CosmeticsService.start() end

-- Writes the Trail, ElimEffect, Title and Skin attributes on the character
function CosmeticsService.dress(fighter: Types.Fighter) end

function CosmeticsService.buy(player: Player, id: string): (boolean, string?)
	return false, "Not ready"
end

function CosmeticsService.equip(player: Player, id: string, on: boolean): (boolean, string?)
	return false, "Not ready"
end

return CosmeticsService
