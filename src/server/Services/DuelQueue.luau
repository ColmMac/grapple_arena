--!strict
--[[
	Parties and the queue for duels, on the servers of the big arena.

	Every waiting person or party has a ticket in a MemoryStore sorted map, one map for each size. The server that owns a ticket
	keeps it alive and reads the map every few seconds. The server that owns the oldest ticket also makes the matches:

	  1. DuelRules.pair says who meets whom.
	  2. It marks each ticket as taken. UpdateAsync does that one server at a time, so nobody is ever matched twice; if one
	     ticket is gone by then, the others are set free again.
	  3. It reserves a server, writes down who fights on which side (DuelServers), and puts the way there on each ticket.
	  4. Each owner finds it on its own ticket and sends its players.

	A server that dies leaves tickets behind that nobody renews; they are ignored after a few seconds and vanish by themselves.
]]
local HttpService = game:GetService("HttpService")
local MemoryStoreService = game:GetService("MemoryStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")
local Shared = ReplicatedStorage.Shared
local DuelRules = require(Shared.Util.DuelRules)
local Net = require(Shared.Net)
local Place = require(Shared.Place)
local Types = require(Shared.Types)

local DataService = require(script.Parent.DataService)
local DuelServers = require(script.Parent.Parent.DuelServers)
local TravelService = require(script.Parent.TravelService)

local DuelQueue = {}

local EVERY = 2.5 -- seconds between two looks at the queue
local RENEW = 7 -- a ticket is renewed this often,
local STALE = 20 -- not believed after this long,
local KEEP = 60 -- and gone after this long
local TAKEN_FOR = 15 -- a matchmaker that needs longer than this has died
local LOOK_AT = 100 -- tickets
local MOST = 3 -- in a party
local INVITE_LASTS = 60

type Party = { members: { Player } } -- the first one leads
type Waiting = {
	key: string,
	size: number,
	members: { Player },
	since: number,
	renewed: number,
	sending: boolean,
	value: any,
}
local parties: { [Player]: Party } = {}
local invites: { [Player]: { [Player]: number } } = {} -- to -> from -> until
local waiting: { [string]: Waiting } = {}
local returning: { [Player]: string } = {} -- came back from a duel as part of this party

local available = false

local function notify(player: Player, text: string, style: any, detail: string?)
	Net.fire(player, "Notify", { text = text, style = style, detail = detail })
end

local function ticketOf(player: Player): Waiting?
	for _, ticket in waiting do
		if table.find(ticket.members, player) then
			return ticket
		end
	end
	return nil
end

local function membersOf(player: Player): { Player }
	local party = parties[player]
	return if party then party.members else { player }
end

-- What a player is told ----------------------------------------------------------------------------------------------------
function DuelQueue.info(player: Player): Types.QueueInfo
	local ticket = ticketOf(player)
	local members, asked = {}, {}
	for _, member in membersOf(player) do
		table.insert(members, { id = member.UserId, name = member.DisplayName })
	end
	for from, untilTime in invites[player] or {} do
		if from.Parent and os.clock() < untilTime then
			table.insert(asked, { id = from.UserId, name = from.DisplayName })
		end
	end
	return {
		available = available,
		state = if not ticket then "Idle" elseif ticket.sending then "Sending" else "Queued",
		size = if ticket then ticket.size else nil,
		since = if ticket then ticket.since else nil,
		party = members,
		invites = asked,
	}
end

local function tell(player: Player)
	if player.Parent then
		Net.fire(player, "Queue", DuelQueue.info(player))
	end
end
local function tellAll(players: { Player })
	for _, player in players do
		tell(player)
	end
end

-- Tickets ------------------------------------------------------------------------------------------------------------------------
local function mapOf(size: number): any
	return MemoryStoreService:GetSortedMap(`DuelQueue_v1_{size}`)
end

-- Every call to Roblox may fail. Nothing is lost by it: the next look tries again.
local function try(what: string, f: () -> any): (boolean, any)
	local ok, result = pcall(f)
	if not ok then
		warn(`[Queue] {what}: {result}`)
	end
	return ok, result
end

local function remove(ticket: Waiting)
	task.spawn(try, "removing a ticket", function()
		mapOf(ticket.size):RemoveAsync(ticket.key)
	end)
end

local function cancel(ticket: Waiting, why: string?)
	if waiting[ticket.key] ~= ticket or ticket.sending then
		return
	end
	waiting[ticket.key] = nil
	remove(ticket)
	tellAll(ticket.members)
	if why then
		for _, member in ticket.members do
			if member.Parent then
				notify(member, "Search stopped", "Info", why)
			end
		end
	end
end

-- Writes the ticket again, unless it has been taken in the meantime
local function renew(ticket: Waiting)
	ticket.renewed = os.time()
	local ok = try("renewing a ticket", function()
		return mapOf(ticket.size):UpdateAsync(ticket.key, function(old: any)
			local value = if typeof(old) == "table" then old else table.clone(ticket.value)
			if value.taken and not value.found and os.time() - value.taken.at > TAKEN_FOR then
				value.taken = nil
			end
			value.seen = os.time()
			return value, ticket.since
		end, KEEP)
	end)
	if not ok then
		ticket.renewed = 0
	elseif waiting[ticket.key] ~= ticket then
		remove(ticket) -- given up while this was on its way
	end
end

local function start(player: Player, size: number)
	if not available then
		notify(player, "The queue needs the live game", "Bad", "In Studio, open build/GrappleDuel.rbxl instead")
		return
	end
	local members = membersOf(player)
	if ticketOf(player) then
		return
	elseif members[1] ~= player then
		notify(player, "Only the leader can start", "Info", `Ask {members[1].DisplayName}`)
		return
	elseif #members > size then
		notify(player, "Your party is too big", "Bad", `{size}v{size} takes {size} on a side`)
		return
	end
	local sum, ids = 0, {}
	for _, member in members do
		local profile = DataService.get(member)
		sum += if profile then profile.duels[tostring(size)].rating else DuelRules.Start
		table.insert(ids, member.UserId)
	end
	local now = os.time()
	local ticket: Waiting = {
		key = HttpService:GenerateGUID(false),
		size = size,
		members = table.clone(members),
		since = now,
		renewed = now,
		sending = false,
		value = { ids = ids, rating = math.round(sum / #members), since = now, seen = now, server = game.JobId },
	}
	waiting[ticket.key] = ticket
	tellAll(ticket.members)
	renew(ticket)
end

local function send(ticket: Waiting, found: any)
	ticket.sending = true
	tellAll(ticket.members)
	for _, member in ticket.members do
		notify(member, "Duel found", "Event", "Off to the small arena")
	end
	TravelService.send(ticket.members, found.code)
	remove(ticket)
	-- whoever is still here then has not been moved
	task.delay(40, function()
		if waiting[ticket.key] == ticket then
			waiting[ticket.key] = nil
			tellAll(ticket.members)
		end
	end)
end

-- Matchmaking ------------------------------------------------------------------------------------------------------------------
local function change(size: number, key: string, f: (value: any) -> any): any
	local ok, result = try("changing a ticket", function()
		return mapOf(size):UpdateAsync(key, function(value: any, order: any)
			local new = if typeof(value) == "table" then f(value) else nil
			if new == nil then
				return nil
			end
			return new, order
		end, KEEP)
	end)
	return if ok then result else nil
end

local function launch(size: number, pairing: DuelRules.Pairing)
	local id = HttpService:GenerateGUID(false)
	local taken: { string } = {}
	local function free()
		for _, key in taken do
			change(size, key, function(value)
				if value.taken and value.taken.id == id then
					value.taken = nil
					return value
				end
				return nil
			end)
		end
	end
	for _, team in pairing.teams do
		for _, ticket in team do
			local mine = false
			change(size, ticket.key, function(value)
				mine = not value.taken
				if not mine then
					return nil
				end
				value.taken = { id = id, at = os.time() }
				return value
			end)
			if not mine then
				free()
				return
			end
			table.insert(taken, ticket.key)
		end
	end
	local duel = { size = size, teams = {}, parties = {} }
	for side, team in pairing.teams do
		for _, ticket in team do
			for _, user in ticket.ids do
				duel.teams[tostring(user)] = side
				duel.parties[tostring(user)] = ticket.key
			end
		end
	end
	local code: string
	local ok = try("reserving a server", function()
		local access, serverId = TeleportService:ReserveServer(game.PlaceId)
		DuelServers.write(serverId, duel)
		code = access
		return true
	end)
	if not ok then
		free()
		return
	end
	for _, key in taken do
		change(size, key, function(value)
			if not value.taken or value.taken.id ~= id then
				return nil
			end
			value.found = { code = code }
			return value
		end)
	end
end

local function look(size: number)
	local own = {}
	for key, ticket in waiting do
		if ticket.size == size and not ticket.sending then
			own[key] = ticket
		end
	end
	if next(own) == nil then
		return
	end
	local ok, list = try("reading the queue", function()
		return mapOf(size):GetRangeAsync(Enum.SortDirection.Ascending, LOOK_AT)
	end)
	if not ok then
		return
	end
	local now = os.time()
	local free: { DuelRules.Ticket } = {}
	local oldest: any = nil
	for _, item in list do
		local value = item.value
		local ticket = own[item.key]
		if ticket and value.found then
			if waiting[item.key] == ticket then
				send(ticket, value.found)
			end
		elseif not value.taken and now - value.seen < STALE then
			table.insert(free, { key = item.key, ids = value.ids, rating = value.rating, since = value.since })
			if not oldest or value.since < oldest.since or (value.since == oldest.since and item.key < oldest.key) then
				oldest = { since = value.since, key = item.key, server = value.server }
			end
		end
	end
	if oldest and own[oldest.key] then
		for _, pairing in DuelRules.pair(free, size, now) do
			launch(size, pairing)
		end
	end
	for key, ticket in own do
		if waiting[key] == ticket and not ticket.sending and now - ticket.renewed >= RENEW then
			renew(ticket)
		end
	end
end

-- Parties --------------------------------------------------------------------------------------------------------------------------
local function leaveParty(player: Player)
	local party = parties[player]
	if not party then
		return
	end
	local everybody = table.clone(party.members)
	parties[player] = nil
	table.remove(party.members, table.find(party.members, player) :: number)
	if #party.members < 2 then
		for _, member in party.members do
			parties[member] = nil
		end
	end
	tellAll(everybody)
end

local function invite(player: Player, id: number)
	local other = Players:GetPlayerByUserId(id)
	local members = membersOf(player)
	if not other or other == player or table.find(members, other) then
		return
	elseif #members >= MOST then
		notify(player, "Your party is full", "Info", `{MOST} fit in`)
		return
	end
	local list = invites[other] or {}
	invites[other] = list
	if list[player] and os.clock() < list[player] then
		return -- asked already
	end
	list[player] = os.clock() + INVITE_LASTS
	notify(other, `{player.DisplayName} invites you`, "Event", "Open Duels to join their party")
	notify(player, "Invitation sent", "Good", other.DisplayName)
	tell(other)
end

local function answer(player: Player, id: number, yes: boolean)
	local from = Players:GetPlayerByUserId(id)
	local list = invites[player]
	local untilTime = if from and list then list[from] else nil
	if not from or not list or not untilTime then
		return
	end
	list[from] = nil
	if not yes or os.clock() >= untilTime then
		tell(player)
		return
	end
	local members = membersOf(from)
	if #members >= MOST then
		notify(player, "That party is full", "Bad")
		tell(player)
		return
	end
	for _, each in { player, from } do
		local ticket = ticketOf(each)
		if ticket then
			if ticket.sending then
				tell(player)
				return
			end
			cancel(ticket, "The party has changed")
		end
	end
	leaveParty(player)
	local party = parties[from] or { members = { from } }
	table.insert(party.members, player)
	for _, member in party.members do
		parties[member] = party
	end
	tellAll(party.members)
end

-- Back from a duel. The list travels with the player, who could change it, so only those who all bring the same one count.
local function back(player: Player)
	local ok, data = pcall(function()
		return player:GetJoinData().TeleportData
	end)
	local ids = if ok and typeof(data) == "table" then data.party else nil
	if typeof(ids) ~= "table" or #ids < 2 or #ids > MOST or not table.find(ids, player.UserId) then
		return
	end
	for _, id in ids do
		if typeof(id) ~= "number" then
			return
		end
	end
	local key = table.concat(ids, " ")
	returning[player] = key
	local together = {}
	for _, id in ids do
		local other = Players:GetPlayerByUserId(id)
		if other and returning[other] == key and (parties[other] == nil or parties[other].members[1].UserId == ids[1]) then
			table.insert(together, other)
		end
	end
	if #together > 1 then
		local party = { members = together }
		for _, member in together do
			parties[member] = party
		end
		tellAll(together)
	end
end

function DuelQueue.init()
	available = not Place.isDuel() and not Place.isTutorial() and not RunService:IsStudio()
	if Place.isDuel() then
		return
	end
	Net.on("JoinQueue", start)
	Net.on("LeaveQueue", function(player: Player)
		local ticket = ticketOf(player)
		if ticket then
			cancel(ticket, if #ticket.members > 1 then `{player.DisplayName} stopped the search` else nil)
		end
	end)
	Net.on("InviteParty", invite)
	Net.on("AnswerParty", answer)
	Net.on("LeaveParty", function(player: Player)
		local ticket = ticketOf(player)
		if ticket and ticket.sending then
			return
		elseif ticket then
			cancel(ticket, "The party has changed")
		end
		leaveParty(player)
	end)
	TravelService.Failed:Connect(function(player: Player)
		local ticket = ticketOf(player)
		if ticket then
			table.remove(ticket.members, table.find(ticket.members, player) :: number)
			tell(player)
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		local ticket = ticketOf(player)
		if ticket then
			cancel(ticket, `{player.DisplayName} has left`)
		end
		leaveParty(player)
		returning[player] = nil
		invites[player] = nil
		for _, list in invites do
			list[player] = nil
		end
	end)
end

function DuelQueue.start()
	if Place.isDuel() then
		return
	end
	local function welcome(player: Player)
		tell(player)
		back(player)
	end
	Players.PlayerAdded:Connect(welcome)
	for _, player in Players:GetPlayers() do
		welcome(player)
	end
	if not available then
		return
	end
	task.spawn(function()
		while true do
			task.wait(EVERY)
			for size = 1, 3 do
				local ok, problem = pcall(look, size)
				if not ok then
					warn(`[Queue] {problem}`)
				end
			end
		end
	end)
	game:BindToClose(function()
		for _, ticket in waiting do
			remove(ticket)
		end
	end)
end

return DuelQueue
