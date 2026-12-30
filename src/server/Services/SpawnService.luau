--!strict
-- STUB. Owner: Game systems. The functions below are the agreed interface (docs/ARCHITECTURE.md); replace the bodies, keep the signatures.
local Types = require(game:GetService("ReplicatedStorage").Shared.Types)

local SpawnService = {}

function SpawnService.init() end

function SpawnService.start() end

-- Makes the character, places it on the safest spawn, registers the fighter, equips weapon and cosmetics, protects it
function SpawnService.spawn(participant: Types.Participant): Types.Fighter?
	return nil
end

function SpawnService.despawn(id: number) end

return SpawnService
