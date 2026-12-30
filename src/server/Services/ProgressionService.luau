--!strict
-- STUB. Owner: Game systems. The functions below are the agreed interface (docs/ARCHITECTURE.md); replace the bodies, keep the signatures.
local Types = require(game:GetService("ReplicatedStorage").Shared.Types)

local ProgressionService = {}

function ProgressionService.init() end

function ProgressionService.start() end

-- Pays everyone after a match. share: part of the match each id played, 0 to 1. Returns Types.Results.mine by id.
function ProgressionService.award(rows: { Types.ScoreRow }, share: { [number]: number }): { [number]: any }
	return {}
end

return ProgressionService
