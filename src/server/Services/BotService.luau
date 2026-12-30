--!strict
-- STUB. Owner: Combat. The functions below are the agreed interface (docs/ARCHITECTURE.md); replace the bodies, keep the signatures.
local Types = require(game:GetService("ReplicatedStorage").Shared.Types)

local BotService = {}

function BotService.init() end

function BotService.start() end

-- A character for a bot, not yet in Workspace
function BotService.createCharacter(participant: Types.Participant): Model?
	return nil
end

-- A bot with a free negative id, a name and a weapon. BotService starts thinking for it when FighterService adds it.
function BotService.newParticipant(): Types.Participant
	return { id = -1, name = "Bot", player = nil, isBot = true, weapon = nil, confirmed = true }
end

return BotService
