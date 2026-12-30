--!strict
-- STUB. Owner: Game systems. The functions below are the agreed interface (docs/ARCHITECTURE.md); replace the bodies, keep the signatures.
local Types = require(game:GetService("ReplicatedStorage").Shared.Types)

local ScoreService = {}

function ScoreService.init() end

function ScoreService.start() end

function ScoreService.begin(participants: { Types.Participant }) end

function ScoreService.join(participant: Types.Participant) end

function ScoreService.leave(id: number) end

-- Stops counting; best first
function ScoreService.finish(): { Types.ScoreRow }
	return {}
end

function ScoreService.rows(): { Types.ScoreRow }
	return {}
end

return ScoreService
