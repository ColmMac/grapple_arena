--!strict
-- STUB. Owner: Movement and input. The functions below are the agreed interface (docs/ARCHITECTURE.md); replace the bodies, keep the signatures.

local CameraController = {}

function CameraController.init() end

function CameraController.start() end

-- yaw, pitch
function CameraController.aim(): (number, number)
	return 0, 0
end

-- 0 to 1
function CameraController.shake(strength: number) end

-- A short change of field of view
function CameraController.kick(degrees: number, seconds: number) end

return CameraController
