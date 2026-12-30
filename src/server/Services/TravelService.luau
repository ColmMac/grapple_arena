--!strict
-- Sends players to another server of this place, and tries again when Roblox fails to.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")
local Net = require(ReplicatedStorage.Shared.Net)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local TravelService = {}
TravelService.Failed = Signal.new() -- (player): given up; they stay here

local TRIES = 4
local AGAIN = 2 -- seconds, longer every time

type Trip = { code: string?, party: { number }?, tries: number }
local trips: { [Player]: Trip } = {}

local go: (players: { Player }, trip: Trip) -> ()

local function failed(player: Player, trip: Trip?)
	if player.Parent == nil or not trip or trips[player] ~= trip then
		return
	end
	trip.tries += 1
	if trip.tries >= TRIES then
		trips[player] = nil
		Net.fire(
			player,
			"Notify",
			{ text = "Roblox could not move you", style = "Bad", detail = "Please try again in a moment", seconds = 5 }
		)
		TravelService.Failed:Fire(player)
		return
	end
	task.delay(AGAIN * trip.tries, function()
		if player.Parent and trips[player] == trip then
			go({ player }, trip)
		end
	end)
end

go = function(players: { Player }, trip: Trip)
	local options = Instance.new("TeleportOptions")
	if trip.code then
		options.ReservedServerAccessCode = trip.code
	end
	if trip.party then
		options:SetTeleportData({ party = trip.party })
	end
	local ok, problem = pcall(function()
		return TeleportService:TeleportAsync(game.PlaceId, players, options)
	end)
	if not ok then
		warn(`[Travel] {problem}`)
		for _, player in players do
			failed(player, trips[player])
		end
	end
end

-- code: of a reserved server; nil goes to any public one. party: the user ids to put into one party again over there.
function TravelService.send(players: { Player }, code: string?, party: { number }?)
	local here = {}
	for _, player in players do
		if player.Parent then
			-- a count for each, or one who cannot travel would use up the tries of the others
			trips[player] = { code = code, party = party, tries = 0 }
			table.insert(here, player)
		end
	end
	if #here > 0 then
		task.spawn(go, here, trips[here[1]]) -- in one call, so that they arrive in one place
	end
end

function TravelService.init()
	TeleportService.TeleportInitFailed:Connect(function(player: Player)
		if trips[player] then
			failed(player, trips[player])
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		trips[player] = nil
	end)
end

return TravelService
