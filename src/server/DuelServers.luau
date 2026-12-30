--!strict
--[[
	What a server that was reserved for a duel is told about it. The server that made the match writes it down before anybody
	travels; the new server reads it before anything else starts. Nothing here comes from a client.
]]
local MemoryStoreService = game:GetService("MemoryStoreService")

export type Duel = { -- user ids as text
	size: number,
	teams: { [string]: number }, -- 1 or 2
	parties: { [string]: string }, -- who queued together: the same word
	tutorial: boolean?, -- not a duel at all: the first game of a new player
}

local DuelServers = {}
DuelServers.current = nil :: Duel?

local KEEP = 3600 -- seconds

local function map(): any
	return MemoryStoreService:GetHashMap("Duels_v1")
end

-- Is this server one that we reserved ourselves? A private server somebody pays for has an owner.
function DuelServers.reserved(): boolean
	return (game.PrivateServerId or "") ~= "" and (game.PrivateServerOwnerId or 0) == 0
end

function DuelServers.write(serverId: string, duel: Duel)
	map():SetAsync(serverId, duel, KEEP)
end

function DuelServers.read(): Duel?
	for try = 1, 5 do
		local ok, duel = pcall(function()
			return map():GetAsync(game.PrivateServerId)
		end)
		if ok and typeof(duel) == "table" then
			DuelServers.current = duel
			return duel
		end
		if try < 5 then
			task.wait(0.5)
		end
	end
	warn("[Duel] nothing is known about this duel; it is played one against one")
	return nil
end

return DuelServers
