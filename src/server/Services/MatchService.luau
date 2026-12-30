--!strict
-- STUB. Owner: Game systems. The functions below are the agreed interface (docs/ARCHITECTURE.md); replace the bodies, keep the signatures.
local Types = require(game:GetService("ReplicatedStorage").Shared.Types)
local Signal = require(game:GetService("ReplicatedStorage").Shared.Util.Signal)

local MatchService = {}
MatchService.PhaseChanged = Signal.new() -- (phase)

function MatchService.init() end

function MatchService.start() end

function MatchService.phase(): Types.MatchPhase
	return "Waiting"
end

function MatchService.participants(): { Types.Participant }
	return {}
end

function MatchService.info(player: Player): Types.MatchInfo
	return { phase = "Waiting", endsAt = nil, joined = 0, needed = 0, inMatch = false, matchId = 0 }
end

-- Ends the current phase now (testing)
function MatchService.skip() end

return MatchService
