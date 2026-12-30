--!strict
-- STUB. Owner: Movement and input. The functions below are the agreed interface (docs/ARCHITECTURE.md); replace the bodies, keep the signatures.

local MovementController = {}

function MovementController.init() end

function MovementController.start() end

-- Moves the own character. CombatController decides whether a dash is allowed.
function MovementController.dash(direction: Vector3, speed: number, seconds: number) end

-- A push along the aim at the start of a swing
function MovementController.lunge(speed: number) end

-- Walking speed while attacking or blocking; 1 is normal
function MovementController.setAttackScale(scale: number) end

-- Turn the body to where the camera looks
function MovementController.faceAim(on: boolean) end

function MovementController.state(): { grounded: boolean, sprinting: boolean, launched: boolean, speed: number }
	return { grounded = true, sprinting = false, launched = false, speed = 0 }
end

return MovementController
