--!strict
-- STUB. Owner: Combat. The functions below are the agreed interface (docs/ARCHITECTURE.md); replace the bodies, keep the signatures.
local Types = require(game:GetService("ReplicatedStorage").Shared.Types)
local Signal = require(game:GetService("ReplicatedStorage").Shared.Util.Signal)

local FighterService = {}
FighterService.Added = Signal.new() -- (fighter)
FighterService.Removed = Signal.new() -- (fighter)

function FighterService.init() end

function FighterService.start() end

-- Registers a character that can fight. Sets its attributes and health. The model must already be in Workspace.
function FighterService.add(model: Model, options: { id: number, name: string, player: Player?, weapon: Types.WeaponId }): Types.Fighter?
	return nil
end

-- Forgets a fighter (left, respawning or match over)
function FighterService.remove(id: number) end

function FighterService.get(id: number): Types.Fighter?
	return nil
end

function FighterService.ofPlayer(player: Player): Types.Fighter?
	return nil
end

-- The fighter a body part belongs to
function FighterService.fromPart(part: Instance): Types.Fighter?
	return nil
end

-- Living fighters
function FighterService.all(): { Types.Fighter }
	return {}
end

-- Also writes the State attribute
function FighterService.setState(fighter: Types.Fighter, state: Types.FighterState) end

-- Spawn protection. Ends when the fighter attacks.
function FighterService.protect(fighter: Types.Fighter, seconds: number) end

return FighterService
