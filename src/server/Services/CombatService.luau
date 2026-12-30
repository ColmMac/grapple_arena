--!strict
-- STUB. Owner: Combat. The functions below are the agreed interface (docs/ARCHITECTURE.md); replace the bodies, keep the signatures.
local Types = require(game:GetService("ReplicatedStorage").Shared.Types)

local CombatService = {}

function CombatService.init() end

function CombatService.start() end

-- Off outside the Active phase: every request is refused and running attacks stop
function CombatService.setEnabled(enabled: boolean) end

-- credit: wind-up already played on the attacker's screen, in seconds
function CombatService.attack(
	fighter: Types.Fighter,
	kind: "Light" | "ChargeStart" | "ChargeRelease",
	angle: number,
	yaw: number,
	pitch: number,
	credit: number?
): boolean
	return false
end

function CombatService.special(fighter: Types.Fighter, angle: number, yaw: number, pitch: number, credit: number?): boolean
	return false
end

function CombatService.block(fighter: Types.Fighter, down: boolean) end

function CombatService.dash(fighter: Types.Fighter, direction: Vector3): boolean
	return false
end

return CombatService
