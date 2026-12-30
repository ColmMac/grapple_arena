--!strict
-- STUB. Owner: QA and effects. The functions below are the agreed interface (docs/ARCHITECTURE.md); replace the bodies, keep the signatures.

local AudioController = {}

function AudioController.init() end

function AudioController.start() end

-- Interface and own sounds, by name from SoundConfig
function AudioController.play(name: string, volume: number?, speed: number?) end

function AudioController.playAt(name: string, position: Vector3, volume: number?, speed: number?) end

-- nil fades out
function AudioController.music(name: string?) end

return AudioController
