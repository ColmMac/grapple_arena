--!strict
-- STUB. Owner: Movement and input. The functions below are the agreed interface (docs/ARCHITECTURE.md); replace the bodies, keep the signatures.

local TouchController = {}

function TouchController.init() end

function TouchController.start() end

-- Lets the player drag the buttons about; saved in Settings.TouchLayout
function TouchController.editLayout(editing: boolean) end

return TouchController
