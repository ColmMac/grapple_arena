--!strict
-- STUB. Owner: Game systems. The functions below are the agreed interface (docs/ARCHITECTURE.md); replace the bodies, keep the signatures.
local Types = require(game:GetService("ReplicatedStorage").Shared.Types)
local Signal = require(game:GetService("ReplicatedStorage").Shared.Util.Signal)

local DataService = {}
DataService.Loaded = Signal.new() -- (player, profile)

function DataService.init() end

function DataService.start() end

-- The live profile, or nil until it has loaded
function DataService.get(player: Player): any
	return nil
end

function DataService.waitFor(player: Player, timeout: number): any
	return nil
end

-- The only way a profile changes. Marks it for saving and tells the owner.
function DataService.update(player: Player, change: (profile: any) -> ()): boolean
	return false
end

function DataService.view(player: Player): Types.ProfileView?
	return nil
end

return DataService
