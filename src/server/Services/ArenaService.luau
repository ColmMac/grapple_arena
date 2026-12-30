--!strict
-- STUB. Owner: Game systems. The functions below are the agreed interface (docs/ARCHITECTURE.md); replace the bodies, keep the signatures.

local ArenaService = {}

function ArenaService.init() end

function ArenaService.start() end

-- Everything back in place: before each match
function ArenaService.reset() end

-- Vents, events and breaking planks only work while a match runs. Pads and movers always do.
function ArenaService.setRunning(running: boolean) end

function ArenaService.startEvent(id: string): boolean
	return false
end

-- Damages bridge planks near a blow
function ArenaService.strike(position: Vector3, radius: number, damage: number) end

function ArenaService.isOutside(position: Vector3): boolean
	return false
end

return ArenaService
