--!native
--!optimize 2
--[[
	Remotes. Arguments are copied the way Roblox copies them: functions and threads arrive as nil, tables lose their
	metatable, a table with both list and named entries loses the named ones, instances the other side cannot see arrive
	as nil. When the game itself (not a hostile test) sends something that would be damaged, that is reported as an error.
	Each client can have a ping: half of it passes before a message arrives, in either direction.
]]
local Core = require("./core")
local Data = require("./datatypes")
local Instances = require("./instance")

local Net = {}
local method, fire = Instances.method, Core.fire
local SERVER = Core.SERVER

Net.hostile = false -- set while a test sends nonsense on purpose
Net.traffic = { up = {}, down = {} } :: { [string]: { [string]: { count: number, bytes: number } } }
Net.lossy = 0 -- share of unreliable messages that get lost
Net.random = Core.newRandom(99)
Net.log = nil :: { any }? -- a table here receives every message: { t, way, name, player, args }

local function visibleTo(value, realm)
	local st = value[1]
	if st.realm ~= nil and st.realm ~= realm then
		return false
	elseif realm.isServer then
		return st.place ~= nil
	end
	local at = value
	while at do
		local name = at[1].c.name
		if name == "ServerStorage" or name == "ServerScriptService" then
			return false
		end
		at = at[1].parent
	end
	return st.place ~= nil
end

local function complain(path, what)
	if not Net.hostile then
		table.insert(Core.errors, `remote {path}: {what}`)
		if not Core.quiet then
			print(`  REMOTE ERROR {path}: {what}`)
		end
	end
end
-- the copy, and roughly how many bytes it takes on the wire
local function copy(value, realm, path, depth): (any, number)
	local kind = Data.typeof(value)
	if kind == "nil" then
		return nil, 1
	elseif kind == "boolean" then
		return value, 2
	elseif kind == "number" then
		return value, 9
	elseif kind == "string" then
		return value, #value + 2
	elseif kind == "Vector3" then
		return value, 13
	elseif kind == "CFrame" then
		return value, 20
	elseif kind == "buffer" then
		local size = buffer.len(value)
		local new = buffer.create(size)
		buffer.copy(new, 0, value)
		return new, size + 3
	elseif kind == "Instance" then
		if visibleTo(value, realm) then
			return value, 5
		end
		complain(path, `{Instances.fullName(value)} cannot be seen by the receiver and arrives as nil`)
		return nil, 1
	elseif kind == "table" then
		if depth > 100 then
			error("tables cannot be cyclic", 0)
		end
		if getmetatable(value) ~= nil then
			complain(path, "a table with a metatable arrives without it")
		end
		local out, bytes = {}, 2
		local size, listed, named = #value, 0, 0
		for key in value do
			if type(key) == "number" and key >= 1 and key <= size and key % 1 == 0 then
				listed += 1
			else
				named += 1
			end
		end
		if listed > 0 and named > 0 then
			complain(path, "a table with both list and named entries loses the named ones")
		elseif listed ~= size then
			complain(path, "a list with holes")
		end
		if listed > 0 then
			for i = 1, size do
				local new, more = copy(value[i], realm, `{path}[{i}]`, depth + 1)
				out[i] = new
				bytes += more
			end
			return out, bytes
		end
		for key, each in value do
			local k = Data.typeof(key)
			if k ~= "string" then
				complain(path, `a {k} key arrives as text`)
				key = tostring(key)
			end
			local new, more = copy(each, realm, `{path}.{key}`, depth + 1)
			out[key] = new
			bytes += more + #key + 1
		end
		return out, bytes
	elseif kind == "function" or kind == "thread" or kind == "RBXScriptSignal" or kind == "RBXScriptConnection" then
		complain(path, `a {kind} arrives as nil`)
		return nil, 1
	end
	return value, 12 -- the small Roblox types
end
local function pack(name, realm, ...)
	local n = select("#", ...)
	local args, bytes = { n = n }, 9 -- the remote's own overhead, roughly
	for i = 1, n do
		local new, more = copy((select(i, ...)), realm, `{name}({i})`, 1)
		args[i] = new
		bytes += more
	end
	return args, bytes
end
local function count(way, name, bytes, player, args)
	local list = Net.traffic[way]
	local entry = list[name]
	if not entry then
		entry = { count = 0, bytes = 0 }
		list[name] = entry
	end
	entry.count += 1
	entry.bytes += bytes
	if Net.log then
		table.insert(Net.log, { t = Core.clock, way = way, name = name, player = player, args = args })
	end
end
Net.pack, Net.count = pack, count

-- Messages that arrive before anyone listens wait for the first listener
local function deliver(remote, event, realm, ...)
	local st = remote[1]
	if st.destroyed then
		return
	end
	local signal = Instances.eventOf(st, event)
	for _, h in signal.handlers do
		if h.realm == realm then
			fire(signal, realm, ...)
			return
		end
	end
	if st.c.name == "UnreliableRemoteEvent" then
		return
	end
	st.queue = st.queue or {}
	st.queue[realm] = st.queue[realm] or {}
	if #st.queue[realm] >= 512 then
		table.insert(Core.warnings, `remote queue exhausted for {st.props.Name}: nobody listens`)
		return
	end
	table.insert(st.queue[realm], table.pack(...))
end
for _, event in { "OnServerEvent", "OnClientEvent" } do
	Instances.onEvent[event] = function(st, signal)
		signal.onChange = function(connection)
			local waiting = connection and st.queue and st.queue[connection.realm]
			if waiting then
				st.queue[connection.realm] = nil
				Core.task.defer(function()
					for _, args in waiting do
						fire(signal, connection.realm, table.unpack(args, 1, args.n))
					end
				end)
			end
		end
	end
end
local function later(client, realm, f)
	local before = Core.enter(realm)
	local delay = (client.ping or 0) / 2
	if client.jitter then
		-- an uneven connection; reliable messages still arrive in the order they were sent
		local key = if realm.isServer then "upAt" else "downAt"
		local at = math.max(client[key] or 0, Core.clock + delay + Net.random:NextNumber() * client.jitter)
		client[key] = at
		delay = at - Core.clock
	end
	if delay > 0 then
		Core.task.delay(delay, f)
	else
		Core.task.defer(f)
	end
	Core.enter(before)
end
Net.later = later

local function toClient(self, player, ...)
	local client = player[1].client
	local st = self[1]
	if not client or player[1].left then
		return
	end
	local args, bytes = pack(st.props.Name, client, ...)
	count("down", st.props.Name, bytes, player, args)
	if st.c.name == "UnreliableRemoteEvent" and (bytes > 1000 or Net.random:NextNumber() < Net.lossy) then
		return
	end
	later(client, client, function()
		if not player[1].left then
			if client.received then
				client.received(st.props.Name, table.unpack(args, 1, args.n))
			end
			deliver(self, "OnClientEvent", client, table.unpack(args, 1, args.n))
		end
	end)
end
local function serverOnly(what)
	if not Core.current.isServer then
		error(`{what} can only be called from the server`, 3)
	end
end
for _, class in { "RemoteEvent", "UnreliableRemoteEvent" } do
	method(class, "FireClient", function(self, player, ...)
		serverOnly("FireClient")
		if not Instances.isInstance(player) or player[1].c.name ~= "Player" then
			error("FireClient: player argument must be a Player object", 2)
		end
		toClient(self, player, ...)
	end)
	method(class, "FireAllClients", function(self, ...)
		serverOnly("FireAllClients")
		for _, player in Net.players[1].children do
			toClient(self, player, ...)
		end
	end)
	method(class, "FireServer", function(self, ...)
		local client = Core.current
		if client.isServer then
			error("FireServer can only be called from the client", 2)
		end
		local st = self[1]
		local player = client.player
		local args, bytes = pack(st.props.Name, SERVER, ...)
		count("up", st.props.Name, bytes, player, args)
		if st.c.name == "UnreliableRemoteEvent" and Net.random:NextNumber() < Net.lossy then
			return
		end
		later(client, SERVER, function()
			if not player[1].left then
				deliver(self, "OnServerEvent", SERVER, player, table.unpack(args, 1, args.n))
			end
		end)
	end)
end
Net.players = nil :: any

method("RemoteFunction", "InvokeServer", function(self, ...)
	local client, st = Core.current, self[1]
	if client.isServer then
		error("InvokeServer can only be called from the client", 2)
	end
	local player = client.player
	local args, bytes = pack(st.props.Name, SERVER, ...)
	count("up", st.props.Name, bytes, player, args)
	local co = coroutine.running()
	later(client, SERVER, function()
		if player[1].left then
			return
		end
		while not st.props.OnServerInvoke do
			Core.task.wait(0.05)
		end
		local result = table.pack(pcall(st.props.OnServerInvoke, player, table.unpack(args, 1, args.n)))
		if not result[1] then
			Core.report(coroutine.running(), `{st.props.Name}.OnServerInvoke: {result[2]}`)
		end
		local back, size = pack(st.props.Name, client, table.unpack(result, 2, result.n))
		count("down", st.props.Name, size, player, back)
		later(client, client, function()
			Core.task.spawn(co, result[1], if result[1] then back else result[2])
		end)
	end)
	local ok, back = coroutine.yield()
	if not ok then
		error(back, 2)
	end
	return table.unpack(back, 1, back.n)
end)
method("RemoteFunction", "InvokeClient", function()
	error("the engine does not imitate InvokeClient: a client that never answers would hang the server", 2)
end)
method("BindableEvent", "Fire", function(self, ...)
	fire(Instances.eventOf(self[1], "Event"), Core.current, ...)
end)
method("BindableFunction", "Invoke", function(self, ...)
	return self[1].props.OnInvoke(...)
end)
return Net
