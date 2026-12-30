--!strict
-- STUB. Owner: Combat. The functions below are the agreed interface (docs/ARCHITECTURE.md); replace the bodies, keep the signatures.
local Types = require(game:GetService("ReplicatedStorage").Shared.Types)

local KnockbackService = {}

function KnockbackService.init() end

function KnockbackService.start() end

-- Sets the fighter flying. Players do it on their own device (Net "Knockback"); the server checks that they did. Bots are moved here.
function KnockbackService.launch(fighter: Types.Fighter, velocity: Vector3, stun: number) end

return KnockbackService
