--!strict
-- STUB. Owner: Movement and input. The functions below are the agreed interface (docs/ARCHITECTURE.md); replace the bodies, keep the signatures.
local Types = require(game:GetService("ReplicatedStorage").Shared.Types)

local MovementService = {}

function MovementService.init() end

function MovementService.start() end

-- Expect the fighter to move this fast for a while (dash, launch, pad), so the speed check stays quiet
function MovementService.allow(fighter: Types.Fighter, speed: number, seconds: number) end

-- The server moved the fighter: start checking afresh from here
function MovementService.placed(fighter: Types.Fighter) end

return MovementService
