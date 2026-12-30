--!strict
-- STUB. Owner: QA and effects. The functions below are the agreed interface (docs/ARCHITECTURE.md); replace the bodies, keep the signatures.

local EffectsController = {}

function EffectsController.init() end

function EffectsController.start() end

-- Trail and whoosh for a predicted swing
function EffectsController.swing(fighterId: number, info: any) end

return EffectsController
