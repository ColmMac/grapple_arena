--!native
--!optimize 2
--[[
	Virtual time, threads and signals.

	Every thread belongs to a "realm": the server, or one player's device. One tree of instances is shared by all
	realms (see instance.luau); the realm that is running decides what a script sees and what its writes do.
	Real time is measured per realm as well, so a test can say how long the server's own code took.
]]
local Core = {}

Core.SERVER = { name = "server", isServer = true }
Core.current = Core.SERVER -- the realm whose code is running; plain test code counts as the server
Core.clock = 0
Core.errors = {} :: { string }
Core.warnings = {} :: { string }
Core.quiet = false -- a test that expects errors can silence them
Core.cost = {} :: { [any]: number } -- realm -> real seconds spent in its scripts
Core.liveConnections = {} :: { [any]: number }
Core.deferredSignals = false -- true imitates Workspace.SignalBehavior = Deferred

local clockNow = os.clock
local mark = clockNow()
local function enter(realm)
	local old = Core.current
	if old ~= realm then
		local now = clockNow()
		Core.cost[old] = (Core.cost[old] or 0) + now - mark
		mark = now
		Core.current = realm
	end
	return old
end
Core.enter = enter

local function report(co, problem)
	local text = `[{Core.current.name}] {tostring(problem)}\n{debug.traceback(co)}`
	table.insert(Core.errors, text)
	if not Core.quiet and #Core.errors <= 8 then
		print("  SCRIPT ERROR " .. text)
	end
end
Core.report = report

-- time queue: a binary heap ordered by time, then by the order things were scheduled ---------------
type Entry = { at: number, seq: number, co: thread, realm: any, args: any, dead: boolean? }
local heap: { Entry } = {}
local deferred: { Entry } = {}
local waiting: { [thread]: Entry } = {} -- so that cancel is quick
local cancelled: { [thread]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local seq = 0

local function before(a: Entry, b: Entry)
	return a.at < b.at or (a.at == b.at and a.seq < b.seq)
end
local function push(entry: Entry)
	local i = #heap + 1
	heap[i] = entry
	while i > 1 do
		local parent = i // 2
		if not before(entry, heap[parent]) then
			break
		end
		heap[i], heap[parent] = heap[parent], entry
		i = parent
	end
end
local function pop(): Entry
	local top, last = heap[1], table.remove(heap) :: Entry
	local n = #heap
	if n > 0 then
		local i = 1
		while true do
			local child = i * 2
			if child > n then
				break
			end
			if child < n and before(heap[child + 1], heap[child]) then
				child += 1
			end
			if not before(heap[child], last) then
				break
			end
			heap[i] = heap[child]
			i = child
		end
		heap[i] = last
	end
	return top
end

local function resume(realm, co, ...)
	local old = enter(realm)
	local ok, problem = coroutine.resume(co, ...)
	if not ok and not cancelled[co] then
		report(co, problem)
	end
	enter(old)
end
local function threadOf(f): thread
	if type(f) == "thread" then
		return f
	elseif type(f) ~= "function" then
		error(`invalid argument #1 (function or thread expected, got {type(f)})`, 3)
	end
	return coroutine.create(f)
end
local function schedule(at: number, co: thread, ...)
	seq += 1
	local entry = { at = at, seq = seq, co = co, realm = Core.current, args = table.pack(...) }
	waiting[co] = entry
	push(entry)
end

local task = {}
function task.spawn(f, ...)
	local co = threadOf(f)
	resume(Core.current, co, ...)
	return co
end
function task.defer(f, ...)
	local co = threadOf(f)
	seq += 1
	local entry = { at = 0, seq = seq, co = co, realm = Core.current, args = table.pack(...) }
	waiting[co] = entry
	table.insert(deferred, entry)
	return co
end
function task.delay(t, f, ...)
	local co = threadOf(f)
	if t ~= nil and (type(t) ~= "number" or t ~= t) then
		error("invalid argument #1 to 'delay' (number expected)", 2)
	end
	schedule(Core.clock + math.max(t or 0, 0), co, ...)
	return co
end
function task.wait(t)
	if t ~= nil and (type(t) ~= "number" or t ~= t) then
		error("invalid argument #1 to 'wait' (number expected)", 2)
	end
	local start = Core.clock
	schedule(Core.clock + math.max(t or 0, 1e-6), coroutine.running())
	coroutine.yield()
	return Core.clock - start
end
function task.cancel(co)
	if type(co) ~= "thread" then
		error("invalid argument #1 to 'cancel' (thread expected)", 2)
	end
	local entry = waiting[co]
	if entry then
		entry.dead = true
		waiting[co] = nil
	end
	cancelled[co] = true
	if coroutine.status(co) == "suspended" then
		coroutine.close(co)
	elseif coroutine.status(co) == "dead" then
		return
	elseif co ~= coroutine.running() then
		error("cannot cancel thread", 2)
	end
end
function task.synchronize() end
function task.desynchronize() end
Core.task = task
Core.schedule = schedule

local function run(entry: Entry)
	if entry.dead then
		return
	end
	if waiting[entry.co] == entry then
		waiting[entry.co] = nil
	end
	resume(entry.realm, entry.co, table.unpack(entry.args, 1, entry.args.n))
end
function Core.runDeferred()
	local guard = 0
	while #deferred > 0 do
		local batch = deferred
		deferred = {}
		for _, entry in batch do
			run(entry)
		end
		guard += 1
		if guard > 2000 then
			table.insert(Core.errors, "deferred threads keep deferring themselves without end")
			deferred = {}
		end
	end
end
function Core.runDue()
	Core.runDeferred()
	while heap[1] and heap[1].at <= Core.clock + 1e-9 do
		run(pop())
		if #deferred > 0 then
			Core.runDeferred()
		end
	end
end
-- How many threads wait for something in time (leak checks)
function Core.pendingThreads(realm): number
	local n = 0
	for _, entry in heap do
		if not entry.dead and (realm == nil or entry.realm == realm) then
			n += 1
		end
	end
	return n
end

-- signals ------------------------------------------------------------------------------------------
local Signal, Connection = {}, {}
Signal.__index = Signal
Connection.__index = Connection
Core.Signal, Core.Connection = Signal, Connection

function Core.newSignal(name: string?)
	return setmetatable({ name = name, handlers = {}, depth = 0, closed = false }, Signal)
end
function Connection.Disconnect(self)
	if not self.Connected then
		return
	end
	self.Connected = false
	Core.liveConnections[self.realm] -= 1
	local list = self.signal.handlers
	local at = table.find(list, self)
	if at then
		-- a new list, so that a Fire that is walking the old one is not disturbed
		local copy = table.clone(list)
		table.remove(copy, at)
		self.signal.handlers = copy
	end
	if self.signal.onChange then
		self.signal.onChange()
	end
end
function Signal.Connect(self, f)
	if type(f) ~= "function" then
		error(`Attempt to connect failed: Passed value is not a function ({typeof(f)})`, 2)
	end
	if self.clientOnly and Core.current.isServer then
		error(`{self.name} event can only be used from local scripts`, 2)
	end
	local connection = setmetatable({ f = f, realm = Core.current, signal = self, Connected = true }, Connection)
	if self.closed then
		connection.Connected = false
		return connection
	end
	local copy = table.clone(self.handlers)
	table.insert(copy, connection)
	self.handlers = copy
	Core.liveConnections[Core.current] = (Core.liveConnections[Core.current] or 0) + 1
	if self.onChange then
		self.onChange(connection)
	end
	return connection
end
Signal.connect = Signal.Connect
Signal.ConnectParallel = Signal.Connect
function Signal.Once(self, f)
	local connection
	connection = self:Connect(function(...)
		connection:Disconnect()
		f(...)
	end)
	return connection
end
function Signal.Wait(self)
	local co, realm = coroutine.running(), Core.current
	local connection
	connection = self:Connect(function(...)
		connection:Disconnect()
		resume(realm, co, ...)
	end)
	return coroutine.yield()
end
Signal.wait = Signal.Wait

-- realm: only that realm's handlers, or nil for everyone's
function Core.fire(signal, realm, ...)
	local list = signal.handlers
	if #list == 0 then
		return
	end
	if signal.depth >= 10 then
		table.insert(Core.errors, `Maximum event re-entrancy depth exceeded for {signal.name}`)
		return
	end
	signal.depth += 1
	for _, h in list do
		if h.Connected and (realm == nil or h.realm == realm) then
			if Core.deferredSignals then
				local old = enter(h.realm)
				task.defer(function(...)
					if h.Connected then
						h.f(...)
					end
				end, ...)
				enter(old)
			else
				resume(h.realm, coroutine.create(h.f), ...)
			end
		end
	end
	signal.depth -= 1
end
function Core.closeSignal(signal)
	signal.closed = true
	for _, h in signal.handlers do
		if h.Connected then
			h.Connected = false
			Core.liveConnections[h.realm] -= 1
		end
	end
	signal.handlers = {}
end

-- random numbers: the same every run for the same SEED ----------------------------------------------
local RandomClass = {}
RandomClass.__index = RandomClass
Core.RandomClass = RandomClass
Core.seed = tonumber((require("@lune/process") :: any).env.SEED) or 7
function Core.newRandom(seed: number?)
	if seed == nil then
		Core.seed += 1
		seed = Core.seed * 7919
	end
	local state = (math.floor(math.abs(seed :: number)) * 48271 + 11) % 2147483647
	return setmetatable({ s = if state == 0 then 1 else state }, RandomClass)
end
function RandomClass.NextNumber(self, low, high)
	self.s = (self.s * 48271) % 2147483647
	local u = self.s / 2147483647
	return if low then low + (high - low) * u else u
end
function RandomClass.NextInteger(self, low, high)
	if type(low) ~= "number" or type(high) ~= "number" or low > high then
		error("invalid argument to NextInteger (interval is empty)", 2)
	end
	return math.floor(low) + math.floor(self:NextNumber() * (math.floor(high) - math.floor(low) + 1))
end
function RandomClass.Shuffle(self, list)
	for i = #list, 2, -1 do
		local j = self:NextInteger(1, i)
		list[i], list[j] = list[j], list[i]
	end
end
function RandomClass.Clone(self)
	return setmetatable({ s = self.s }, RandomClass)
end
Core.shared = Core.newRandom(Core.seed) -- behind math.random

return Core
