--!strict
--[[
	Player saves. One key per player, holding { data = profile, lock = { id, visit, time } }.

	* Every write is an UpdateAsync that first checks the lock, so two servers can never overwrite each other.
	* The lock names the server that is using a save, and which visit to that server. It is renewed with every autosave and runs
	  out by itself, so a server that crashes locks nobody out for long.
	* If a save cannot be loaded, the player plays on with a stand-in (profile.saving = false) that is never written anywhere,
	  and loading goes on being tried. An outage can cost somebody a match's rewards, but never their save.
	* Loads and saves of one player happen strictly one after another, retries included.
]]
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Shared = ReplicatedStorage.Shared
local Net = require(Shared.Net)
local ProfileSchema = require(Shared.Util.ProfileSchema)
local ProgressionRules = require(Shared.Util.ProgressionRules)
local Signal = require(Shared.Util.Signal)
local Types = require(Shared.Types)

local DataService = {}
DataService.Loaded = Signal.new() -- (player, profile). Fires again if the real save arrives after a stand-in.

type Profile = ProfileSchema.Profile

local AUTOSAVE = 60 -- seconds
local LOCK_LASTS = 180 -- three autosaves
local FIRST_WAITS = { 1, 2, 4, 6, 8 } -- between the first tries to load; a save still being written elsewhere is free by then
local LATER_WAIT = 45 -- after that, while the player already plays with a stand-in
local SAVE_WAITS = { 1, 2, 4 }
local LEAVE_WAITS = { 1, 2, 4, 8, 15, 30 } -- the last chance to save. One minute is safe: the lock keeps others out for two or more.
local CLOSE_LIMIT = 25 -- Roblox gives a closing server 30 seconds
local PUSH_EVERY = 0.5 -- at most two profile messages a second to each player

type Session = {
	player: Player,
	profile: Profile,
	visit: number, -- somebody who leaves and comes straight back is a new visit, and must not lose the lock to the old one
	clock: number, -- os.clock() up to which play time has been counted
	pushedAt: number,
	pushing: boolean,
	closing: boolean, -- the final save is under way; no other may follow it
}

local SESSION: string = if game.JobId ~= "" then game.JobId else HttpService:GenerateGUID(false)
local store: any = nil
local offline = false -- there is no data store at all here
local sessions: { [Player]: Session } = {}
local visits = 0
local unfinished: { [number]: boolean } = {} -- visits that hold a lock and have not done their final save yet

-- One at a time per player ---------------------------------------------------------------------------------
local queues: { [number]: { thread } } = {}

local function inTurn<T...>(userId: number, job: () -> T...): T...
	local queue = queues[userId]
	if queue then
		table.insert(queue, coroutine.running())
		coroutine.yield()
	else
		queues[userId] = {}
	end
	local results = table.pack(pcall(job))
	local waiting = queues[userId]
	local nextUp = table.remove(waiting, 1)
	if nextUp then
		task.defer(nextUp)
	else
		queues[userId] = nil
	end
	if not results[1] then
		error(results[2], 0)
	end
	return table.unpack(results :: any, 2, results.n)
end

-- Data store ---------------------------------------------------------------------------------------------------
local function keyOf(userId: number): string
	return `Player_{userId}`
end

local function heldElsewhere(record: any, visit: number): boolean
	local lock = record.lock
	if typeof(lock) ~= "table" or typeof(lock.time) ~= "number" then
		return false
	elseif lock.id == SESSION then
		return lock.visit ~= visit and unfinished[lock.visit] == true
	end
	-- a time far in the future is a broken clock, not a lock
	return math.abs(os.time() - lock.time) < LOCK_LASTS
end

--[[
	Loads a save and locks it for this server, in one step.
	Status: "ok", "locked", "newer", "corrupt", or "failed" with a reason.
]]
local function claim(userId: number, visit: number): (string, Profile?, string?)
	local status, profile = "failed", nil :: Profile?
	local ok, problem = pcall(function()
		store:UpdateAsync(keyOf(userId), function(record: any)
			-- Roblox may call this more than once
			status, profile = "failed", nil
			if record ~= nil and typeof(record) ~= "table" then
				status = "corrupt"
				return nil
			elseif record and heldElsewhere(record, visit) then
				status = "locked"
				return nil
			end
			status, profile = ProfileSchema.read(if record then record.data else nil)
			if not profile then
				return nil -- leaves what is stored exactly as it is
			end
			return { data = ProfileSchema.stored(profile), lock = { id = SESSION, visit = visit, time = os.time() } }, { userId }
		end)
	end)
	if not ok then
		return "failed", nil, tostring(problem)
	end
	unfinished[visit] = if profile then true else nil
	return status, profile, nil
end

-- Returns true once it is stored, and false as the second value if the save no longer belongs to this server
local function write(userId: number, visit: number, profile: Profile, release: boolean, waits: { number }): (boolean, boolean)
	for attempt = 1, #waits + 1 do
		local written = false
		local ok, problem = pcall(function()
			store:UpdateAsync(keyOf(userId), function(record: any)
				written = false
				local held = if typeof(record) == "table" then record.lock else nil
				if typeof(held) ~= "table" or held.id ~= SESSION or held.visit ~= visit then
					return nil
				end
				written = true
				local lock = if release then nil else { id = SESSION, visit = visit, time = os.time() }
				return { data = ProfileSchema.stored(profile), lock = lock }, { userId }
			end)
		end)
		if ok then
			return written, written
		end
		warn(`[Data] saving {userId} failed, try {attempt}: {problem}`)
		if waits[attempt] then
			task.wait(waits[attempt])
		end
	end
	return false, true
end

-- Telling the player ----------------------------------------------------------------------------------------------
local function push(session: Session)
	if session.pushing then
		return
	end
	session.pushing = true
	-- several changes in a row become one message
	task.delay(math.max(session.pushedAt + PUSH_EVERY - os.clock(), 0), function()
		session.pushing = false
		session.pushedAt = os.clock()
		local view = DataService.view(session.player)
		if view and sessions[session.player] == session and session.player.Parent then
			Net.fire(session.player, "Profile", view)
		end
	end)
end

local function notify(player: Player, notice: Types.Notice)
	if player.Parent then
		Net.fire(player, "Notify", notice)
	end
end

-- Sessions ---------------------------------------------------------------------------------------------------------
local function countTime(session: Session)
	local time = os.clock()
	local seconds = math.floor(time - session.clock)
	session.clock += seconds
	session.profile.stats.playTime += seconds
end

local function begin(player: Player, visit: number, profile: Profile, saving: boolean)
	profile.saving = saving
	ProgressionRules.rollDay(profile, ProgressionRules.day(os.time()))
	local session: Session =
		{ player = player, visit = visit, profile = profile, clock = os.clock(), pushedAt = -math.huge, pushing = false, closing = false }
	sessions[player] = session
	push(session)
	DataService.Loaded:Fire(player, profile)
end

-- Runs until the save has been loaded, the player has left, or trying again makes no sense
local function load(player: Player)
	visits += 1
	local userId, visit, tries = player.UserId, visits, 0
	while player.Parent and not offline do
		local status, profile, problem = inTurn(userId, function()
			return claim(userId, visit)
		end)
		if profile then
			if not player.Parent then
				-- left while it was loading: hand the lock straight back
				inTurn(userId, function()
					return write(userId, visit, profile, true, LEAVE_WAITS)
				end)
				unfinished[visit] = nil
				return
			end
			local late = sessions[player] ~= nil
			begin(player, visit, profile, true)
			if late then
				notify(player, { text = "Your save is back", style = "Good", detail = "Progress is being saved again" })
			end
			return
		end
		if status == "newer" or status == "corrupt" then
			warn(`[Data] the save of {player.Name} ({userId}) is {status}; it is left untouched`)
			break
		end
		if status == "failed" and RunService:IsStudio() then
			offline = true
			warn(`[Data] no access to data stores in this Studio session, so nothing is saved ({problem})`)
			break
		end
		tries += 1
		if status == "failed" then
			warn(`[Data] loading {player.Name} failed, try {tries}: {problem}`)
		end
		if tries > #FIRST_WAITS and not sessions[player] and player.Parent then
			begin(player, visit, ProfileSchema.clean(nil), false)
			notify(player, {
				text = "Your save could not be loaded",
				style = "Bad",
				detail = "You can play, but progress is not saved yet. We keep trying.",
				seconds = 8,
			})
		end
		task.wait(FIRST_WAITS[tries] or LATER_WAIT)
	end
	if player.Parent and not sessions[player] then
		begin(player, visit, ProfileSchema.clean(nil), false)
		notify(player, {
			text = "Progress is not saved",
			style = "Bad",
			detail = if offline then "Saving is switched off here" else "Your save could not be opened. It is safe.",
			seconds = 8,
		})
	end
end

local function save(session: Session, release: boolean, waits: { number }): boolean
	if not session.profile.saving or (session.closing and not release) then
		return false
	end
	countTime(session)
	local userId, profile = session.player.UserId, session.profile
	local stored, ours = inTurn(userId, function()
		return write(userId, session.visit, profile, release, waits)
	end)
	if not ours and profile.saving and not release then
		profile.saving = false
		warn(`[Data] another server has taken over the save of {session.player.Name}`)
		push(session)
		notify(session.player, {
			text = "Progress is no longer saved",
			style = "Bad",
			detail = "Your save is open on another server. Please rejoin.",
			seconds = 10,
		})
	end
	return stored
end

local function close(player: Player)
	local session = sessions[player]
	if session and not session.closing then
		session.closing = true
		save(session, true, LEAVE_WAITS)
		unfinished[session.visit] = nil
		if sessions[player] == session then
			sessions[player] = nil
		end
	end
end

-- Interface ----------------------------------------------------------------------------------------------------------

-- The live profile, or nil until it has loaded
function DataService.get(player: Player): any
	local session = sessions[player]
	return if session then session.profile else nil
end

function DataService.waitFor(player: Player, timeout: number): any
	local deadline = os.clock() + timeout
	while not sessions[player] and player.Parent and os.clock() < deadline do
		task.wait(0.1)
	end
	return DataService.get(player)
end

-- The only way a profile changes. Marks it for saving and tells the owner. `change` must not wait for anything.
function DataService.update(player: Player, change: (profile: any) -> ()): boolean
	local session = sessions[player]
	if not session then
		return false
	end
	local ok, problem = pcall(change, session.profile)
	if not ok then
		warn(`[Data] a change to the profile of {player.Name} failed: {problem}`)
	end
	push(session)
	return ok
end

-- Saves now and says whether it is really stored. For purchases; everything else can wait for the autosave.
function DataService.flush(player: Player): boolean
	local session = sessions[player]
	return session ~= nil and save(session, false, SAVE_WAITS)
end

function DataService.view(player: Player): Types.ProfileView?
	local session = sessions[player]
	if not session then
		return nil
	end
	local profile = session.profile
	local mastery: { [string]: { xp: number, level: number } } = {}
	for weapon, entry in profile.mastery do
		mastery[weapon] = { xp = entry.xp, level = ProgressionRules.level(entry.xp) }
	end
	return {
		currency = profile.currency,
		owned = profile.owned,
		equipped = profile.equipped,
		mastery = mastery,
		weapon = profile.lastWeapon,
		stats = profile.stats,
		duels = profile.duels,
		settings = profile.settings,
		challenges = ProgressionRules.challengeView(profile),
		saving = profile.saving,
	}
end

function DataService.init()
	-- an unpublished place has no data stores and says so here already
	local ok, result = pcall(function()
		-- playing in Studio must never touch the saves of real players
		return DataStoreService:GetDataStore(if RunService:IsStudio() then "Studio_v1" else "Players_v1")
	end)
	if ok then
		store = result
	else
		offline = true
		warn(`[Data] no data stores here, so nothing is saved ({result})`)
	end

	Net.on("SaveSettings", function(player: Player, settings: any)
		local session = sessions[player]
		if session then
			-- no message back: the client has these already, and an older copy would undo what it is changing right now
			for name, value in ProfileSchema.settings(settings) do
				session.profile.settings[name] = value
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		-- after everybody else who listens to this, so that last rewards still get in
		task.defer(close, player)
	end)
end

function DataService.start()
	Players.PlayerAdded:Connect(load)
	for _, player in Players:GetPlayers() do
		task.spawn(load, player)
	end

	task.spawn(function()
		while true do
			task.wait(AUTOSAVE)
			-- spread over half a minute, so a full server does not save everybody in the same second
			local all = Players:GetPlayers()
			for i, player in all do
				task.delay((i - 1) * 30 / #all, function()
					local session = sessions[player]
					if session and player.Parent then
						save(session, false, SAVE_WAITS)
					end
				end)
			end
		end
	end)

	game:BindToClose(function()
		for _, player in Players:GetPlayers() do
			task.spawn(close, player)
		end
		-- players who left a moment ago are not in the list any more, but their saves may still be on the way
		local deadline = os.clock() + CLOSE_LIMIT
		task.wait()
		while (next(sessions) or next(queues)) and os.clock() < deadline do
			task.wait(0.1)
		end
	end)
end

return DataService
