--!strict
--[[
	Every remote in the game, in one list. The server makes them at startup; clients wait for them.
	Handlers never see a request that is over its rate limit or fails its checks.

	Server:  Net.on("Attack", handler)            handler(player, ...)
	         Net.handle("Buy", handler)           handler(player, ...) -> result
	         Net.fire(player, "Profile", ...)  /  Net.fireAll("CombatFx", ...)
	Client:  Net.send("Attack", ...)  /  Net.call("Buy", ...)  /  Net.on("CombatFx", handler)
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Guard = require(script.Parent.Util.Guard)
local Swing = require(script.Parent.Util.Swing)

local TAU = math.pi * 2
local ANGLE, YAW, PITCH = Guard.number(-TAU, TAU), Guard.number(-TAU, TAU), Guard.number(-math.pi / 2, math.pi / 2)
local BLOW = Guard.number(-Swing.PITCH_MOST, Swing.PITCH_MOST) -- a blow from the rope may be aimed straight down, see Util/Assist
local SEQ, ID = Guard.integer(0, 2 ^ 31), Guard.string(40)

type Request = { rate: number, burst: number, checks: { Guard.Check }, unreliable: boolean?, reply: boolean? }

-- Client to server. rate: how many a second are allowed for long; burst: how many at once.
local Requests: { [string]: Request } = {
	-- combat: angle of the swing on screen (0 = right, pi/2 = up), then where the camera looks
	Attack = {
		rate = 12,
		burst = 8,
		checks = { Guard.oneOf({ "Light", "ChargeStart", "ChargeRelease", "StrikeRelease" }), ANGLE, YAW, BLOW, SEQ },
	},
	Special = { rate = 4, burst = 3, checks = { ANGLE, YAW, PITCH, SEQ } },
	RopeMove = { rate = 4, burst = 3, checks = { ANGLE, YAW, BLOW, SEQ } }, -- the special on the rope
	Block = { rate = 10, burst = 8, checks = { Guard.boolean, YAW } },
	Dash = { rate = 4, burst = 3, checks = { Guard.vector3(1.05), SEQ } },
	Grapple = { rate = 6, burst = 6, checks = { Guard.part, Guard.vector3(1000) } }, -- the part the hook is in, where on it (its own space)
	HookFighter = { rate = 6, burst = 6, checks = { Guard.integer(-2 ^ 53, 2 ^ 53) } }, -- fighter id
	Slide = { rate = 8, burst = 12, checks = { Guard.boolean } }, -- begins, ends
	AirJump = { rate = 4, burst = 4, checks = {} },
	Inspect = { rate = 1, burst = 3, checks = {} }, -- shows off the weapon; only for others to see
	LetGo = { rate = 6, burst = 6, checks = {} }, -- of the rope
	Aim = { rate = 24, burst = 16, checks = { YAW, PITCH }, unreliable = true },
	-- match
	JoinMatch = { rate = 2, burst = 3, checks = {} },
	LeaveMatch = { rate = 2, burst = 3, checks = {} },
	VoteMap = { rate = 4, burst = 6, checks = { ID } }, -- a map of Place.choices
	SelectWeapon = { rate = 6, burst = 8, checks = { ID, Guard.boolean } }, -- weaponId, confirmed
	TutorialStep = { rate = 3, burst = 4, checks = { Guard.integer(2, 40) } }, -- the step of the tutorial that begins; one past the last: done
	-- duels
	JoinQueue = { rate = 1, burst = 4, checks = { Guard.integer(1, 3) } }, -- how many on each side
	LeaveQueue = { rate = 1, burst = 4, checks = {} },
	InviteParty = { rate = 1, burst = 5, checks = { Guard.integer(-2 ^ 53, 2 ^ 53) } }, -- user id
	AnswerParty = { rate = 2, burst = 5, checks = { Guard.integer(-2 ^ 53, 2 ^ 53), Guard.boolean } }, -- who asked, yes or no
	LeaveParty = { rate = 1, burst = 4, checks = {} },
	Rematch = { rate = 2, burst = 4, checks = {} },
	-- profile
	SaveSettings = { rate = 1, burst = 4, checks = {
		function(value)
			return typeof(value) == "table"
		end,
	} }, -- DataService checks every field
	Snapshot = { rate = 1, burst = 3, checks = {}, reply = true },
	BuyCosmetic = { rate = 3, burst = 5, checks = { ID }, reply = true },
	EquipCosmetic = { rate = 5, burst = 8, checks = { ID, Guard.boolean }, reply = true }, -- cosmeticId, on or off
	-- testing: DevService answers it in Studio only
	Dev = { rate = 10, burst = 10, checks = { Guard.string(200) } },
}

-- Server to client. true = may be dropped when the network is busy (cosmetic only).
local Messages: { [string]: boolean } = {
	Match = false, -- Types.MatchInfo
	Scoreboard = false, -- { Types.ScoreRow }
	Objective = false, -- Types.ObjectiveInfo
	CombatFx = false, -- Types.CombatFx
	Knockback = false, -- velocity: Vector3, stun: number; sent to the player who is launched
	Notify = false, -- Types.Notice
	KillFeed = false, -- Types.KillEntry
	Results = false, -- Types.Results
	Queue = false, -- Types.QueueInfo
	RematchVotes = false, -- Types.RematchInfo
	Profile = false, -- Types.ProfileView
	ArenaEvent = false, -- Types.ArenaEventInfo
	ArenaFx = false, -- Types.ArenaFx
	Correct = false, -- cframe: CFrame; the server puts this player back
	AttackResult = false, -- seq, accepted: a refused prediction is cancelled
}

local Net = { Requests = Requests, Messages = Messages }
local FOLDER = "Remotes"
local isServer = RunService:IsServer()
local folder: Folder

if isServer then
	folder = Instance.new("Folder")
	folder.Name = FOLDER
	for name, request in Requests do
		local remote: Instance = if request.reply
			then Instance.new("RemoteFunction")
			elseif request.unreliable then Instance.new("UnreliableRemoteEvent")
			else Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = folder
	end
	for name, lossy in Messages do
		local remote: Instance = if lossy then Instance.new("UnreliableRemoteEvent") else Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = folder
	end
	folder.Parent = ReplicatedStorage
else
	folder = ReplicatedStorage:WaitForChild(FOLDER) :: Folder
end

local function remoteNamed(name: string): any
	return folder:WaitForChild(name)
end

-- Server ------------------------------------------------------------------------------------------
type Bucket = { tokens: number, last: number }
local buckets: { [Player]: { [string]: Bucket } } = {}

local function admit(player: Player, name: string, request: Request, ...: any): boolean
	local mine = buckets[player]
	if not mine then
		if player.Parent == nil then
			return false
		end
		mine = {}
		buckets[player] = mine
	end
	local now = os.clock()
	local bucket = mine[name]
	if not bucket then
		bucket = { tokens = request.burst, last = now }
		mine[name] = bucket
	end
	bucket.tokens = math.min(request.burst, bucket.tokens + (now - bucket.last) * request.rate)
	bucket.last = now
	if bucket.tokens < 1 then
		return false
	end
	bucket.tokens -= 1
	if select("#", ...) > #request.checks then
		return false
	end
	for i, check in request.checks do
		if not check((select(i, ...))) then
			return false
		end
	end
	return true
end

if isServer then
	Players.PlayerRemoving:Connect(function(player)
		buckets[player] = nil
	end)
end

-- Both sides: listen for something. On the server the handler gets the player first.
function Net.on(name: string, handler: (...any) -> ()): RBXScriptConnection
	if isServer then
		local request = Requests[name]
		assert(request and not request.reply, `Net.on: {name} is not a request without a reply`)
		return remoteNamed(name).OnServerEvent:Connect(function(player: Player, ...)
			if admit(player, name, request, ...) then
				handler(player, ...)
			end
		end)
	end
	assert(Messages[name] ~= nil, `Net.on: no message called {name}`)
	return remoteNamed(name).OnClientEvent:Connect(handler)
end

function Net.handle(name: string, handler: (player: Player, ...any) -> ...any)
	local request = Requests[name]
	assert(isServer and request and request.reply, `Net.handle: {name} is not a request with a reply`)
	remoteNamed(name).OnServerInvoke = function(player: Player, ...)
		if admit(player, name, request, ...) then
			return handler(player, ...)
		end
		return nil
	end
end

function Net.fire(player: Player, name: string, ...: any)
	remoteNamed(name):FireClient(player, ...)
end

function Net.fireAll(name: string, ...: any)
	remoteNamed(name):FireAllClients(...)
end

-- Client ------------------------------------------------------------------------------------------
function Net.send(name: string, ...: any)
	remoteNamed(name):FireServer(...)
end

-- Waits for the server's answer and returns all of it. Returns nil if the request was refused or failed.
function Net.call(name: string, ...: any): ...any
	local answer = table.pack(pcall(function(...)
		return remoteNamed(name):InvokeServer(...)
	end, ...))
	if answer[1] then
		return table.unpack(answer, 2, answer.n)
	end
	return nil
end

return Net
