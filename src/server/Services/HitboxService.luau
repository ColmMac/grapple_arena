--!strict
-- STUB. Owner: Combat. The functions below are the agreed interface (docs/ARCHITECTURE.md); replace the bodies, keep the signatures.
local Types = require(game:GetService("ReplicatedStorage").Shared.Types)

local HitboxService = {}

function HitboxService.init() end

function HitboxService.start() end

-- Where the fighter was at a server time, from the last GameConfig.Net.HistorySeconds
function HitboxService.positionAt(fighter: Types.Fighter, time: number): Vector3
	return fighter.root.Position
end

return HitboxService
