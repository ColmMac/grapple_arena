--!native
--!optimize 2
--[[
	A small imitation of the Roblox engine, so that the real server and client scripts of the game run under Lune:
	virtual time, instances checked against the API database, remotes between a server and any number of clients,
	simple character physics, data stores. Everything is deterministic: SEED=n picks another run.

	Grown out of the author's earlier engine for Delivery Rush (tests/engine/init.luau there); rewritten for several
	clients, fighters and speed.

		local Engine = require("@self/engine")
		Engine.loadPlace("build/GrappleArena.rbxl")
		Engine.startServer()
		local ann = Engine.join("Ann", 101, { scripts = true })   -- runs the real LocalScript
		local bob = Engine.join("Bob", 102)                       -- a puppet: only what the test sends
		Engine.run(5)
		bob:send("JoinMatch")

	What it is not: no rendering, no interface layout, no real network. A client sees the position of others at once and
	not a moment later, and how a Humanoid speeds up and brakes is estimated. See docs/TESTING.md.
]]
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox") :: any
local Core = require("@self/core")
local Data = require("@self/datatypes")
local Instances = require("@self/instance")
local M = require("@self/math")
local Net = require("@self/net")
local Physics = require("@self/physics")
local Rig = require("@self/rig")
local Services = require("@self/services")

local Engine = {
	errors = Core.errors,
	warnings = Core.warnings,
	task = Core.task,
	game = Services.game,
	service = Services.service,
	services = Services,
	net = Net,
	traffic = Net.traffic,
	physics = Physics,
	rig = Rig,
	stores = Services.stores,
	Vector3 = M.Vector3,
	CFrame = M.CFrame,
	Enum = Data.Enum,
	roblox = roblox,
	clients = {} :: { any },
	typeof = Data.typeof,
	isInstance = Instances.isInstance,
	make = Instances.make,
	SERVER = Core.SERVER,
	core = Core,
	patches = {} :: { [string]: (string) -> string }, -- script name -> a change to its source before it loads
}
local SERVER = Core.SERVER

function Engine.now(): number
	return Core.clock
end
function Engine.serverTime(): number
	return Data.epoch + Core.clock
end
-- Runs f as if the server (or a client) had called it. f must not wait; Engine.call may.
function Engine.with(realm, f, ...)
	local before = Core.enter(realm)
	local result = table.pack(pcall(f, ...))
	Core.enter(before)
	if not result[1] then
		error(result[2], 2)
	end
	return table.unpack(result, 2, result.n)
end

-- environments ----------------------------------------------------------------------------------------------
local function environment(realm)
	local cache = {}
	local env
	local function requireModule(module)
		if not Instances.isInstance(module) or module[1].c.name ~= "ModuleScript" then
			error(`Attempted to call require with invalid argument(s): {tostring(module)}`, 2)
		end
		local entry = cache[module]
		if entry == "loading" then
			error(`Requested module was required recursively: {Instances.fullName(module)}`, 2)
		elseif entry == "failed" then
			error("Requested module experienced an error while loading", 2)
		end
		if not entry then
			cache[module] = "loading"
			local before = Core.enter(realm)
			local ok, result = pcall(function()
				return table.pack(Engine.load(module, env)())
			end)
			Core.enter(before)
			if not ok or result.n ~= 1 then
				cache[module] = "failed"
				error(
					if ok
						then `Module code did not return exactly one value: {Instances.fullName(module)}`
						else `{Instances.fullName(module)}: {result}`,
					2
				)
			end
			entry = { result[1] }
			cache[module] = entry
		end
		return entry[1]
	end
	local mathLib = table.clone(math)
	mathLib.random = function(low, high)
		if low == nil then
			return Core.shared:NextNumber()
		elseif high == nil then
			low, high = 1, low
		end
		return Core.shared:NextInteger(low, high)
	end
	mathLib.randomseed = function() end
	local debugLib = table.clone(debug) :: any
	debugLib.profilebegin, debugLib.profileend = function() end, function() end
	debugLib.setmemorycategory, debugLib.resetmemorycategory = function() end, function() end
	Core.RandomClass.NextUnitVector = function(self)
		local z, a = self:NextNumber(-1, 1), self:NextNumber(0, math.pi * 2)
		local r = math.sqrt(1 - z * z)
		return M.vec(r * math.cos(a), r * math.sin(a), z)
	end
	local Font = {
		new = function(family, weight, style)
			return roblox.Font.new(
				family,
				if weight then Data.toLuneEnum(weight) else roblox.Enum.FontWeight.Regular,
				if style then Data.toLuneEnum(style) else roblox.Enum.FontStyle.Normal
			)
		end,
		fromEnum = function(item)
			return roblox.Font.fromEnum(Data.toLuneEnum(item))
		end,
		fromName = function(name, weight, style)
			return roblox.Font.new(
				`rbxasset://fonts/families/{name}.json`,
				if weight then Data.toLuneEnum(weight) else roblox.Enum.FontWeight.Regular,
				if style then Data.toLuneEnum(style) else roblox.Enum.FontStyle.Normal
			)
		end,
		fromId = function(id)
			return roblox.Font.new(`rbxassetid://{id}`)
		end,
	}
	env = {
		game = Services.game,
		workspace = Services.workspace,
		Game = Services.game,
		Workspace = Services.workspace,
		Instance = { new = Instances.new, fromExisting = Instances.fromExisting },
		Enum = Data.Enum,
		task = Core.task,
		require = requireModule,
		Random = { new = Core.newRandom },
		TweenInfo = Data.TweenInfo,
		RaycastParams = Data.RaycastParams,
		OverlapParams = Data.OverlapParams,
		DateTime = Data.DateTime,
		Content = Data.Content,
		Vector3 = M.Vector3,
		CFrame = M.CFrame,
		Font = Font,
		math = mathLib,
		debug = debugLib,
		shared = {},
		_G = {},
		os = {
			date = os.date,
			clock = function()
				return Core.clock
			end,
			time = function(at)
				return if at then os.time(at) else math.floor(Data.epoch + Core.clock)
			end,
			difftime = function(a, b)
				return a - (b or 0)
			end,
		},
		tick = function()
			return Data.epoch + Core.clock
		end,
		time = function()
			return Core.clock
		end,
		elapsedTime = function()
			return Core.clock
		end,
		wait = Core.task.wait,
		spawn = Core.task.defer,
		delay = Core.task.delay,
		typeof = Data.typeof,
		type = Data.type,
		print = function(...)
			if Engine.echo then
				print(`[{realm.name}]`, ...)
			end
		end,
		warn = function(...)
			local parts = {}
			for _, v in { ... } do
				table.insert(parts, tostring(v))
			end
			local text = `[{realm.name}] {table.concat(parts, " ")}`
			table.insert(Core.warnings, text)
			if Engine.echo then
				print("  warn " .. text)
			end
		end,
	}
	for _, name in
		{
			"Vector2",
			"Color3",
			"UDim",
			"UDim2",
			"NumberRange",
			"NumberSequence",
			"ColorSequence",
			"ColorSequenceKeypoint",
			"NumberSequenceKeypoint",
			"Rect",
			"BrickColor",
			"Ray",
			"Region3",
		}
	do
		env[name] = roblox[name]
	end
	env.PhysicalProperties = {
		new = function(first, ...)
			return roblox.PhysicalProperties.new(if Data.isEnumItem(first) then Data.toLuneEnum(first) else first, ...)
		end,
	}
	return env
end
function Engine.load(scriptInstance, env)
	local own = table.clone(env)
	own.script = scriptInstance
	local source = scriptInstance[1].props.Source or ""
	local patch = Engine.patches[scriptInstance[1].props.Name]
	if patch then
		source = patch(source)
	end
	local bytecode = luau.compile(source, { optimizationLevel = 1, debugLevel = 1 })
	return luau.load(bytecode, { debugName = Instances.fullName(scriptInstance), environment = own, codegenEnabled = true })
end

-- loading a place ---------------------------------------------------------------------------------------------
local SKIP =
	{ UniqueId = true, HistoryId = true, SourceAssetId = true, Tags = true, Attributes = true, Capabilities = true, Sandboxed = true }
local names: { [string]: any } = {}
local function readable(class, source)
	local found = names[class]
	if not found then
		found = { plain = {}, refs = {} }
		local c = Instances.classNamed(class)
		for name, info in c.props do
			if not SKIP[name] then
				local ok, value = pcall(function()
					return source[name]
				end)
				if info.kind == "Ref" then
					if ok then
						table.insert(found.refs, name)
					end
				elseif ok and value ~= nil then
					table.insert(found.plain, name)
				end
			end
		end
		names[class] = found
	end
	return found
end
local map: { [any]: any } = {}
local refs: { any } = {}
local function import(source, parent)
	local class = source.ClassName
	local self
	if parent == Services.game then
		self = Services.service(class)
	else
		self = Instances.make(class, source.Name, SERVER)
		self[1].parent = parent
		table.insert(parent[1].children, self)
	end
	map[source] = self
	local st = self[1]
	st.props.Name = source.Name
	local list = readable(class, source)
	for _, name in list.plain do
		local value = Data.fromLune(source[name])
		local info = st.c.props[name]
		if info.kind == "Content" then
			value = nil
		end
		if value ~= nil and value ~= st.c.defaults[name] then
			st.props[name] = value
		end
	end
	if #list.refs > 0 then
		table.insert(refs, { source, self, list.refs })
	end
	for name, value in source:GetAttributes() do
		st.attributes[name] = Data.fromLune(value)
	end
	for _, tag in source:GetTags() do
		st.tags = st.tags or {}
		st.tags[tag] = true
	end
	for _, child in source:GetChildren() do
		import(child, self)
	end
	return self
end
-- Files may be given too: Engine.loadPlace("build/GrappleArena.rbxl")
function Engine.loadPlace(path: string)
	assert(fs.isFile(path), `{path} is missing: rojo build -o {path}`)
	local place = roblox.deserializePlace(fs.readFile(path))
	for _, service in place:GetChildren() do
		import(service, Services.game)
	end
	for _, entry in refs do
		for _, name in entry[3] do
			local target = entry[1][name]
			if target ~= nil and map[target] then
				entry[2][1].props[name] = map[target]
			end
		end
	end
	table.clear(refs)
	table.clear(map)
	for _, child in Services.game[1].children do
		local place = if child == Services.workspace then "world" else "game"
		for _, each in child[1].children do
			if each[1].place ~= place then
				Instances.walk(each, function(self)
					local st = self[1]
					st.place = place
					for _, hook in Instances.onPlace do
						hook(self, st, place, nil)
					end
				end)
			end
		end
	end
	Physics.settle()
end

-- the server ------------------------------------------------------------------------------------------------------
local serverEnv = environment(SERVER)
Engine.serverEnv = serverEnv
function Engine.startServer(scriptInstance: any?)
	local source = scriptInstance or Services.service("ServerScriptService").Server
	Core.task.spawn(Engine.load(source, serverEnv))
end
-- a module as the server sees it
function Engine.require(module)
	return serverEnv.require(module)
end

-- players ------------------------------------------------------------------------------------------------------------
local Client = { isServer = false }
Client.__index = Client

-- puppets do what the server tells them, unless a test wants them not to
local function listen(client)
	client.inbox = {}
	client.received = function(name, ...)
		client.inbox[name] = client.inbox[name] or {}
		local list = client.inbox[name]
		table.insert(list, table.pack(...))
		if #list > 400 then
			table.remove(list, 1)
		end
		if client.script or not client.obey then
			return
		end
		local root = client:root()
		if root and name == "Knockback" then
			local velocity = ...
			root.AssemblyLinearVelocity = velocity
		elseif root and name == "Correct" then
			local target = ...
			root.CFrame = target
			root.AssemblyLinearVelocity = M.Vector3.zero
		end
	end
end
--[[ options:
	scripts = true    run the game's LocalScript, as a real player would
	ping = 0.08       seconds there and back
	jitter = 0.02     up to this much more, different for every message
	obey = true       a puppet that flies when the server says so (Knockback) and goes where it is put (Correct)
	device = { TouchEnabled = true, ... }   viewport = Vector2
]]
function Engine.join(name: string, userId: number, options: any?)
	options = options or {}
	local client = setmetatable(
		{ name = name, ping = options.ping, jitter = options.jitter, device = options.device, obey = options.obey ~= false },
		Client
	) :: any
	local player = Instances.make("Player", name, SERVER)
	client.player, player[1].client = player, client
	player[1].teleportData = options.teleportData
	player[1].props.UserId, player[1].props.DisplayName, player[1].props.AccountAge = userId, name, 400
	table.insert(Engine.clients, client)
	listen(client)
	local camera = Instances.make("Camera", "Camera", client)
	camera[1].props.ViewportSize = options.viewport or roblox.Vector2.new(1280, 720)
	camera[1].props.CFrame = M.CFrame.new(0, 150, 0)
	client.camera = camera
	camera[1].parent, camera[1].place = Services.workspace, "world"
	table.insert(Services.workspace[1].children, camera)
	Services.workspace[1].mixed = true
	local gui = Instances.make("PlayerGui", "PlayerGui", client)
	local scripts = Instances.make("PlayerScripts", "PlayerScripts", client)
	client.env = environment(client)
	if options.scripts then
		local before = Core.enter(client)
		local controls = Instances.make("ModuleScript", "PlayerModule", client)
		controls[1].props.Source = "local C = { on = true } function C:Enable(v) self.on = v ~= false end function C:Disable() self.on = false end "
			.. "function C:GetMoveVector() return Vector3.zero end local M = {} function M:GetControls() return C end function M:GetCameras() return {} end return M"
		controls.Parent = scripts
		client.controls = client.env.require(controls):GetControls()
		client.controls.GetMoveVector = function(self)
			local held = client.held
			if not self.on or not held or client.textBox then
				return M.vec(0, 0, 0)
			end
			return M.vec(
				(if held.D or held.Right then 1 else 0) - (if held.A or held.Left then 1 else 0),
				0,
				(if held.S or held.Down then 1 else 0) - (if held.W or held.Up then 1 else 0)
			)
		end
		client.playerModule = controls
		Core.enter(before)
	end
	gui[1].parent, scripts[1].parent = player, player
	player[1].children = { gui, scripts }
	Engine.with(SERVER, function()
		player.Parent = Services.Players
	end)
	for _, each in { gui, scripts } do
		Instances.walk(each, function(self)
			self[1].place = "game"
		end)
	end
	if options.scripts then
		client:start()
	end
	-- ChildAdded has already told everyone in the list; this is the signal games listen to
	Core.fire(Instances.eventOf(Services.Players[1], "PlayerAdded"), nil, player)
	return client
end
function Client.start(self)
	local before = Core.enter(self)
	local starter = Services.service("StarterPlayer"):FindFirstChildOfClass("StarterPlayerScripts")
	for _, each in if starter then starter[1].children else {} do
		local copy = each:Clone()
		copy.Parent = self.player.PlayerScripts
		if copy.ClassName == "LocalScript" then
			self.script = copy
			Core.task.spawn(Engine.load(copy, self.env))
		end
	end
	Core.enter(before)
end
Services.leave = function(player)
	if player[1].left then
		return
	end
	local client = player[1].client
	Core.fire(Instances.eventOf(Services.Players[1], "PlayerRemoving"), nil, player)
	player[1].left = true
	local before = Core.enter(SERVER)
	local character = player[1].props.Character
	if character and not character[1].destroyed then
		Core.fire(Instances.eventOf(player[1], "CharacterRemoving"), nil, character)
		character:Destroy()
	end
	player:Destroy()
	Core.enter(before)
	-- the device goes away: everything it made and every connection with it
	client.gone = true
	client.renderSteps, client.actions = nil, nil
	for self in Instances.everyone do
		if self[1].realm == client and not self[1].destroyed and self[1].parent and self[1].parent[1].realm ~= client then
			local realm = Core.enter(client)
			self:Destroy()
			Core.enter(realm)
		end
	end
	local at = table.find(Engine.clients, client)
	if at then
		table.remove(Engine.clients, at)
	end
	Physics.rescan = true
end
function Client.leave(self)
	Services.leave(self.player)
end
-- Sends a request exactly as the game's own client code would
local function remotes()
	return Services.service("ReplicatedStorage"):FindFirstChild("Remotes")
end
function Client.send(self, name: string, ...)
	Engine.with(self, function(...)
		remotes():FindFirstChild(name):FireServer(...)
	end, ...)
end
-- Asks and steps time until the answer is there
function Client.call(self, name: string, ...)
	return Engine.callAs(self, function(...)
		return remotes():FindFirstChild(name):InvokeServer(...)
	end, ...)
end
function Client.require(self, module)
	return self.env.require(module)
end
-- a module of this client by name: client:module("State"), client:module("Controllers", "EffectsController")
function Client.module(self, ...)
	local at = self.script
	for _, name in { ... } do
		at = Engine.with(self, function()
			return at:FindFirstChild(name)
		end)
		assert(at, `no client module {name}`)
	end
	return self.env.require(at)
end
function Client.with(self, f, ...)
	return Engine.with(self, f, ...)
end
function Client.character(self)
	return self.player[1].props.Character
end
function Client.root(self)
	local character = self:character()
	return character and character:FindFirstChild("HumanoidRootPart")
end
function Client.key(self, code: string, down: boolean)
	Services.input(self, if down then "Begin" else "End", { KeyCode = code })
end
function Client.button(self, button: string, down: boolean)
	Services.input(self, if down then "Begin" else "End", { UserInputType = button })
end
function Client.mouse(self, dx: number, dy: number)
	Services.input(self, "Change", { UserInputType = "MouseMovement", Delta = M.vec(dx, dy, 0) })
end
function Client.press(self, button)
	Services.press(self, button)
end
-- walk in a direction (a puppet has no keys)
function Client.walk(self, direction)
	local character = self:character()
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		Engine.with(self, function()
			humanoid:Move(direction, false)
		end)
	end
end

-- time ---------------------------------------------------------------------------------------------------------------------
local RunService = Services.RunService
local events = {}
for _, name in { "PreRender", "RenderStepped", "PreAnimation", "Stepped", "PreSimulation", "PostSimulation", "Heartbeat" } do
	events[name] = Instances.eventOf(RunService[1], name)
end
local ENGINE = { name = "engine", isServer = true } -- time spent in the engine itself
Engine.frames = 0
local slowest = 0

local function defaultControls(client)
	-- what Roblox's own PlayerModule does with the keyboard
	if not client.controls or not client.controls.on or not client.held or client.textBox then
		return
	end
	local h = client.held
	local move = client.controls:GetMoveVector()
	local x, z = move.X, move.Z
	local humanoid = client:character() and client:character():FindFirstChildOfClass("Humanoid")
	if humanoid then
		local before = Core.enter(client)
		if x ~= 0 or z ~= 0 or client.walking then
			client.walking = x ~= 0 or z ~= 0
			humanoid:Move(M.vec(x, 0, z), true)
		end
		if h.Space then
			humanoid.Jump = true
		end
		Core.enter(before)
	end
end
function Engine.step(dt: number?)
	local d = dt or 1 / 60
	local before = Core.enter(ENGINE)
	local serverBefore = Core.cost[SERVER] or 0
	Core.clock += d
	Engine.frames += 1
	for _, client in Engine.clients do
		defaultControls(client)
	end
	for _, client in table.clone(Engine.clients) do
		for _, bound in table.clone(client.renderSteps or {}) do
			local realm = Core.enter(client)
			Core.task.spawn(bound.f, d)
			Core.enter(realm)
		end
	end
	Core.fire(events.PreRender, nil, d)
	Core.fire(events.RenderStepped, nil, d)
	Core.fire(events.PreAnimation, nil, d)
	Services.stepTweens(d)
	Core.fire(events.Stepped, nil, Core.clock, d)
	Core.fire(events.PreSimulation, nil, d)
	Physics.step(d)
	Core.fire(events.PostSimulation, nil, d)
	Core.fire(events.Heartbeat, nil, d)
	Core.runDue()
	for _, client in Engine.clients do
		client.mouseDelta = nil
	end
	Core.enter(before)
	local spent = (Core.cost[SERVER] or 0) - serverBefore
	if Engine.onServerStep then
		Engine.onServerStep(spent)
	end
	slowest = math.max(slowest, spent)
end
Engine.onServerStep = nil :: any
function Engine.run(seconds: number, dt: number?)
	local stop = Core.clock + seconds - 1e-6
	while Core.clock < stop do
		Engine.step(dt)
	end
end
-- Steps until the condition holds; false if it does not within the time
function Engine.untilTrue(limit: number, condition: () -> any): boolean
	local stop = Core.clock + limit
	while true do
		if condition() then
			return true
		elseif Core.clock >= stop then
			return false
		end
		Engine.step()
	end
end
-- Runs something that may wait, stepping time until it is done
function Engine.callAs(realm, f, ...)
	local result
	local before = Core.enter(realm)
	Core.task.spawn(function(...)
		result = table.pack(pcall(f, ...))
	end, ...)
	Core.enter(before)
	local stop = Core.clock + 60
	while not result do
		if Core.clock > stop then
			error("Engine.call: no answer within 60 seconds", 2)
		end
		Engine.step()
	end
	if not result[1] then
		error(result[2], 2)
	end
	return table.unpack(result, 2, result.n)
end
function Engine.call(f, ...)
	return Engine.callAs(SERVER, f, ...)
end

-- what a client has received
function Client.last(self, name: string)
	local list = self.inbox[name]
	local newest = list and list[#list]
	if newest then
		return table.unpack(newest, 1, newest.n)
	end
	return nil
end
function Client.forget(self, name: string?)
	if name then
		self.inbox[name] = nil
	else
		self.inbox = {}
	end
end

-- counting, for leaks ---------------------------------------------------------------------------------------------------
-- Runs for some seconds and says what each listener to the frame signals cost: { ["Controllers.X"] = ms per frame }.
-- Milliseconds under Lune: vectors and frames are Luau tables here and native in Roblox, so code that is mostly
-- vector maths looks far more expensive than it is. Good for comparing, not for judging.
function Engine.profile(realm: any, seconds: number, during: ((number) -> ())?): { [string]: number }
	local spent: { [string]: number } = {}
	local undo = {}
	for _, name in { "PreSimulation", "PostSimulation", "PreRender", "PreAnimation", "Heartbeat", "Stepped", "RenderStepped" } do
		for _, h in Engine.service("RunService")[name].handlers do
			if h.realm == realm then
				local f = h.f
				local source = debug.info(f, "s")
				local key = source:match('(%w+)"%]$') or source
				h.f = function(...)
					local from = os.clock()
					f(...)
					spent[key] = (spent[key] or 0) + os.clock() - from
				end
				table.insert(undo, function()
					h.f = f
				end)
			end
		end
	end
	local frames = math.round(seconds * 60)
	for i = 1, frames do
		if during then
			during(i)
		end
		Engine.step()
	end
	for _, f in undo do
		f()
	end
	for key, total in spent do
		spent[key] = total / frames * 1000
	end
	return spent
end

function Engine.census()
	local counts = {
		instances = 0,
		clientInstances = 0,
		connections = Core.liveConnections[SERVER] or 0,
		clientConnections = 0,
		threads = Core.pendingThreads(SERVER),
		clientThreads = 0,
		tweens = #Services.tweens,
	}
	Instances.walk(Services.game, function(self)
		if self[1].realm then
			counts.clientInstances += 1
		else
			counts.instances += 1
		end
	end)
	for _, client in Engine.clients do
		counts.clientConnections += Core.liveConnections[client] or 0
		counts.clientThreads += Core.pendingThreads(client)
	end
	return counts
end
function Engine.close()
	local pending = #Services.closing
	for _, f in Services.closing do
		Core.task.spawn(function()
			f(Data.Enum.CloseReason.DeveloperShutdown)
			pending -= 1
		end)
	end
	return Engine.untilTrue(30, function()
		return pending == 0
	end)
end
return Engine
