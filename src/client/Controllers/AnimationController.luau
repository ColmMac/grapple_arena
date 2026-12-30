--!strict
-- STUB. Owner: Movement and input. The functions below are the agreed interface (docs/ARCHITECTURE.md); replace the bodies, keep the signatures.

local AnimationController = {}

function AnimationController.init() end

function AnimationController.start() end

-- Plays a CombatFx "Swing" at once: used to predict the own swing before the server confirms it
function AnimationController.swing(fighterId: number, info: any) end

function AnimationController.cancel(fighterId: number) end

return AnimationController
