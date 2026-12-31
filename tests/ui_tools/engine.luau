--[[
	A small stand-in for the parts of Roblox the interface uses, so the real UI scripts run under Lune.

	* Property names and types are checked against the API database that comes with Lune: a typo fails here as it would in Studio.
	* Sizes and positions are worked out the way Roblox does it (scale and offset, UIScale, lists, grids, padding, automatic size),
	  with text measured from the real font files when Roblox is installed. So tests can ask where things end up.
	* Time is virtual: E.run(seconds).
	* E.html() draws the interface as a web page, for looking at it without Studio.
	It is not Roblox: no replication, no physics, no 3D beyond a sketch of ViewportFrames.
]]
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local db = roblox.getReflectionDatabase()
local Vector2, Vector3, CFrame, UDim, UDim2 = roblox.Vector2, roblox.Vector3, roblox.CFrame, roblox.UDim, roblox.UDim2

local E = { errors = {}, warnings = {}, sent = {}, sounds = {}, roblox = roblox }

-- Time --------------------------------------------------------------------------------------------
local clock, queue, order = 0, {}, 0
local function resume(co, ...)
	local ok, problem = coroutine.resume(co, ...)
	if not ok then
		table.insert(E.errors, `{problem}\n{debug.traceback(co)}`)
	end
end
local function thread(f)
	return if type(f) == "thread" then f else coroutine.create(f)
end
local function schedule(at, co, ...)
	order += 1
	table.insert(queue, { at = at, order = order, co = co, args = table.pack(...) })
end
local task = {}
function task.spawn(f, ...)
	local co = thread(f)
	resume(co, ...)
	return co
end
function task.defer(f, ...)
	local co = thread(f)
	schedule(clock, co, ...)
	return co
end
function task.delay(seconds, f, ...)
	local co = thread(f)
	schedule(clock + (seconds or 0), co, ...)
	return co
end
function task.wait(seconds)
	local start = clock
	schedule(clock + math.max(seconds or 0, 1 / 60), coroutine.running())
	coroutine.yield()
	return clock - start
end
function task.cancel(co)
	for i = #queue, 1, -1 do
		if queue[i].co == co then
			table.remove(queue, i)
		end
	end
end
E.task = task
local function runDue()
	while true do
		local best
		for i, entry in queue do
			if
				entry.at <= clock + 1e-9
				and (not best or entry.at < queue[best].at or (entry.at == queue[best].at and entry.order < queue[best].order))
			then
				best = i
			end
		end
		if not best then
			return
		end
		local entry = table.remove(queue, best)
		resume(entry.co, table.unpack(entry.args, 1, entry.args.n))
	end
end

-- Events ------------------------------------------------------------------------------------------
local Signal = {}
Signal.__index = Signal
local function newSignal()
	return setmetatable({ handlers = {} }, Signal)
end
function Signal:Connect(f)
	assert(type(f) == "function", "Connect needs a function")
	local connection = { f = f, Connected = true }
	table.insert(self.handlers, connection)
	function connection.Disconnect()
		connection.Connected = false
		local at = table.find(self.handlers, connection)
		if at then
			table.remove(self.handlers, at)
		end
	end
	return connection
end
function Signal:Once(f)
	local connection
	connection = self:Connect(function(...)
		connection:Disconnect()
		f(...)
	end)
	return connection
end
function Signal:Wait()
	local co = coroutine.running()
	self:Once(function(...)
		task.spawn(co, ...)
	end)
	return coroutine.yield()
end
function Signal:Fire(...)
	for _, connection in table.clone(self.handlers) do
		if connection.Connected then
			task.spawn(connection.f, ...)
		end
	end
end

-- Classes -----------------------------------------------------------------------------------------
local chains, properties = {}, {}
local function chain(class)
	if not chains[class] then
		local list, at = {}, class
		while at do
			local info = db:GetClass(at)
			assert(info, `unknown class {at}`)
			table.insert(list, at)
			at = info.Superclass
		end
		chains[class] = list
	end
	return chains[class]
end
local function propertyInfo(class, name)
	local known = properties[class]
	if not known then
		known = {}
		for _, at in chain(class) do
			for property, info in db:GetClass(at).Properties do
				known[property] = known[property] or info
			end
		end
		properties[class] = known
	end
	return known[name]
end
local isACache = {}
local function isA(class, base)
	local known = isACache[class]
	if not known then
		known = {}
		for _, at in chain(class) do
			known[at] = true
		end
		isACache[class] = known
	end
	return known[base] == true
end

local EVENTS = {
	Instance = { "ChildAdded", "ChildRemoved", "DescendantAdded", "AncestryChanged", "Destroying" },
	GuiButton = { "Activated", "MouseButton1Down", "MouseButton1Up" },
	GuiObject = { "InputBegan", "InputEnded", "InputChanged", "MouseEnter", "MouseLeave", "SelectionGained", "SelectionLost" },
	UserInputService = { "InputBegan", "InputEnded", "InputChanged", "LastInputTypeChanged" },
	RunService = { "Heartbeat", "RenderStepped", "PreRender", "Stepped" },
	Players = { "PlayerAdded", "PlayerRemoving" },
	Player = { "CharacterAdded", "CharacterRemoving" },
	Humanoid = { "HealthChanged", "Died" },
	Tween = { "Completed" },
	RemoteEvent = { "OnClientEvent", "OnServerEvent" },
}
local RUNTIME = { -- real, but missing from the database or read-only in it
	Players = { "LocalPlayer" },
	Player = { "Character", "UserId", "DisplayName" },
	Humanoid = { "Health" },
	Workspace = { "CurrentCamera" },
	Camera = { "ViewportSize" },
	GuiObject = { "AbsoluteSize", "AbsolutePosition" },
	LayerCollector = { "AbsoluteSize", "AbsolutePosition" },
	ScrollingFrame = { "AbsoluteCanvasSize", "AbsoluteWindowSize" },
	TextLabel = { "TextBounds" },
	TextButton = { "TextBounds" },
	UserInputService = { "TouchEnabled", "MouseEnabled", "GamepadEnabled", "KeyboardEnabled", "MouseBehavior", "PreferredInput" },
	GuiService = { "TopbarInset", "SelectedObject", "ReducedMotionEnabled" },
	ViewportFrame = { "CurrentCamera" },
	Attachment = { "WorldPosition" },
	BasePart = { "Position" },
	UICorner = { "CornerRadius" },
}
local listedCache = setmetatable({}, { __mode = "k" })
local function listed(where, class, name)
	local known = listedCache[where]
	if not known then
		known = {}
		listedCache[where] = known
	end
	local key = class .. "." .. name
	if known[key] == nil then
		known[key] = false
		for _, at in chain(class) do
			if where[at] and table.find(where[at], name) then
				known[key] = true
			end
		end
	end
	return known[key]
end
-- shared by lists and grids, and left out of the database
local LAYOUT_DEFAULTS = {
	HorizontalAlignment = roblox.Enum.HorizontalAlignment.Left,
	VerticalAlignment = roblox.Enum.VerticalAlignment.Top,
	SortOrder = roblox.Enum.SortOrder.Name,
	FillDirection = roblox.Enum.FillDirection.Horizontal,
	AutomaticSize = roblox.Enum.AutomaticSize.None,
}
local defaults, NONE = {}, {}
local function defaultOf(class, name)
	if class == "UIListLayout" and name == "FillDirection" then
		return roblox.Enum.FillDirection.Vertical
	elseif LAYOUT_DEFAULTS[name] then
		return LAYOUT_DEFAULTS[name]
	end
	local key = class .. "." .. name
	if defaults[key] == nil then
		defaults[key] = NONE
		for _, at in chain(class) do
			local value = db:GetClass(at).DefaultProperties[name]
			if value ~= nil then
				defaults[key] = value
				break
			end
		end
	end
	return if defaults[key] == NONE then nil else defaults[key]
end

-- Instances ---------------------------------------------------------------------------------------
local raw = setmetatable({}, { __mode = "k" }) -- stand-in -> its data
E.raw = raw
local Methods, meta = {}, {}
local dirty = true
local samples = {}

local function check(class, name, value)
	local info = propertyInfo(class, name)
	if not info then
		error(`{name} is not a valid member of {class}`, 4)
	end
	if info.Datatype == "Ref" then
		assert(value == nil or raw[value], `{class}.{name} expects an Instance`)
		return
	end
	if value == nil then
		error(`{class}.{name} cannot be nil`, 4)
	end
	if info.Scriptability == "Read" or info.Scriptability == "None" then
		error(`{class}.{name} cannot be set by a script`, 4)
	end
	if samples[class] == nil then
		local ok, made = pcall(roblox.Instance.new, class)
		samples[class] = ok and made or false
	end
	if samples[class] then
		local ok, problem = pcall(function()
			samples[class][name] = value
		end)
		if not ok then
			error(`{class}.{name} = {tostring(value)} ({typeof(value)}): {tostring(problem):match("[^\n]*\n([^\n]*)") or problem}`, 4)
		end
	end
end

local function make(class, name)
	local self = setmetatable({}, meta)
	raw[self] = { class = class, props = { Name = name or class }, children = {}, attributes = {}, signals = {}, changed = {} }
	return self
end
E.make = make
local function fire(self, name, ...)
	local signal = raw[self].signals[name]
	if signal then
		signal:Fire(...)
	end
end
E.fire = fire

local function setParent(self, parent)
	local data = raw[self]
	if data.destroyed and parent then
		error("The Parent property of a destroyed instance is locked", 3)
	end
	if data.parent == parent then
		return
	end
	dirty = true
	local old = data.parent
	if old then
		local list = raw[old].children
		table.remove(list, table.find(list, self))
		data.parent = nil
		fire(old, "ChildRemoved", self)
	end
	data.parent = parent
	if parent then
		table.insert(raw[parent].children, self)
		fire(parent, "ChildAdded", self)
		local at = parent
		while at do
			if raw[at].signals.DescendantAdded then
				local function tell(item)
					fire(at, "DescendantAdded", item)
					for _, child in raw[item].children do
						tell(child)
					end
				end
				tell(self)
			end
			at = raw[at].parent
		end
	end
	fire(self, "AncestryChanged", self, parent)
end

local solve
local solvedAt = -1
local GUI_READ = { AbsoluteSize = true, AbsolutePosition = true, TextBounds = true, AbsoluteCanvasSize = true, AbsoluteWindowSize = true }
meta.__index = function(self, key)
	local data = raw[self]
	if key == "Parent" then
		return data.parent
	elseif key == "ClassName" then
		return data.class
	end
	local class = data.class
	if GUI_READ[key] and (isA(class, "GuiObject") or isA(class, "LayerCollector")) then
		-- laying everything out is slow here, so a script that asks every frame gets an answer up to a fifth of a second old
		if not data.at or not data.at.x or clock - solvedAt > 0.2 then
			solve()
		end
		local at = data.at or { x = 0, y = 0, w = 0, h = 0 }
		if key == "AbsolutePosition" then
			return Vector2.new(at.x, at.y)
		elseif key == "TextBounds" then
			return Vector2.new(at.textWidth or 0, at.textHeight or 0)
		elseif key == "AbsoluteCanvasSize" then
			return Vector2.new(at.canvasWidth or at.w, at.canvasHeight or at.h)
		end
		return Vector2.new(at.w, at.h)
	end
	local value = data.props[key]
	if value ~= nil then
		return value
	end
	if key == "Position" and isA(class, "BasePart") then
		return self.CFrame.Position
	elseif key == "WorldPosition" and class == "Attachment" then
		return Vector3.zero
	elseif key == "CornerRadius" and class == "UICorner" then
		return UDim.new(0, 8)
	end
	for _, at in chain(class) do
		if Methods[at] and Methods[at][key] then
			return Methods[at][key]
		end
	end
	if listed(EVENTS, class, key) then
		data.signals[key] = data.signals[key] or newSignal()
		return data.signals[key]
	end
	if propertyInfo(class, key) or listed(RUNTIME, class, key) then
		return defaultOf(class, key)
	end
	for _, child in data.children do
		if raw[child].props.Name == key then
			return child
		end
	end
	error(`{key} is not a valid member of {class} "{self:GetFullName()}"`, 2)
end
meta.__newindex = function(self, key, value)
	local data = raw[self]
	if key == "Parent" then
		return setParent(self, value)
	end
	local class = data.class
	if key == "Position" and isA(class, "BasePart") then
		self.CFrame = CFrame.new(value) * (self.CFrame - self.CFrame.Position)
		return
	end
	if not listed(RUNTIME, class, key) then
		check(class, key, value)
	elseif (key == "AbsoluteSize" or key == "AbsolutePosition" or key == "TextBounds") or (key == "LocalPlayer") then
		error(`{class}.{key} is read-only`, 2)
	end
	if type(value) == "number" and value ~= value then
		error(`NaN assigned to {class}.{key}`, 2)
	end
	local old = data.props[key]
	if old == value and old ~= nil then
		return
	end
	if class == "UICorner" and key == "CornerRadius" then
		for _, corner in { "TopLeftRadius", "TopRightRadius", "BottomLeftRadius", "BottomRightRadius" } do
			data.props[corner] = value
		end
	end
	data.props[key] = value
	dirty = true
	if data.changed[key] then
		data.changed[key]:Fire()
	end
	if class == "Humanoid" and key == "Health" then
		fire(self, "HealthChanged", value)
	elseif class == "GuiService" and key == "SelectedObject" then
		if old and not raw[old].destroyed then
			fire(old, "SelectionLost")
		end
		if value then
			fire(value, "SelectionGained")
		end
	end
end
meta.__tostring = function(self)
	return raw[self].props.Name
end

local function method(class, name, f)
	Methods[class] = Methods[class] or {}
	Methods[class][name] = f
end
E.method = method
local function descend(self, out)
	for _, child in raw[self].children do
		table.insert(out, child)
		descend(child, out)
	end
	return out
end
method("Instance", "GetChildren", function(self)
	return table.clone(raw[self].children)
end)
method("Instance", "GetDescendants", function(self)
	return descend(self, {})
end)
method("Instance", "FindFirstChild", function(self, name, deep)
	for _, child in if deep then descend(self, {}) else raw[self].children do
		if raw[child].props.Name == name then
			return child
		end
	end
	return nil
end)
method("Instance", "FindFirstChildOfClass", function(self, class)
	for _, child in raw[self].children do
		if raw[child].class == class then
			return child
		end
	end
	return nil
end)
method("Instance", "FindFirstChildWhichIsA", function(self, class, deep)
	for _, child in if deep then descend(self, {}) else raw[self].children do
		if isA(raw[child].class, class) then
			return child
		end
	end
	return nil
end)
method("Instance", "FindFirstAncestorWhichIsA", function(self, class)
	local at = raw[self].parent
	while at and not isA(raw[at].class, class) do
		at = raw[at].parent
	end
	return at
end)
method("Instance", "FindFirstAncestorOfClass", function(self, class)
	local at = raw[self].parent
	while at and raw[at].class ~= class do
		at = raw[at].parent
	end
	return at
end)
method("Instance", "WaitForChild", function(self, name, timeout)
	local stop = clock + (timeout or 10)
	while true do
		local child = self:FindFirstChild(name)
		if child then
			return child
		end
		if clock >= stop then
			assert(timeout, `Infinite yield possible on {self:GetFullName()}:WaitForChild("{name}")`)
			return nil
		end
		task.wait()
	end
end)
method("Instance", "IsA", function(self, class)
	assert(db:GetClass(class), `IsA: unknown class {class}`)
	return isA(raw[self].class, class)
end)
method("Instance", "IsDescendantOf", function(self, other)
	local at = raw[self].parent
	while at and at ~= other do
		at = raw[at].parent
	end
	return at ~= nil
end)
method("Instance", "GetFullName", function(self)
	local names, at = {}, self
	while at do
		table.insert(names, 1, raw[at].props.Name)
		at = raw[at].parent
	end
	return table.concat(names, ".")
end)
method("Instance", "GetAttribute", function(self, name)
	return raw[self].attributes[name]
end)
method("Instance", "SetAttribute", function(self, name, value)
	local data = raw[self]
	if data.attributes[name] ~= value then
		data.attributes[name] = value
		if data.changed["@" .. name] then
			data.changed["@" .. name]:Fire()
		end
	end
end)
method("Instance", "GetAttributeChangedSignal", function(self, name)
	local data = raw[self]
	data.changed["@" .. name] = data.changed["@" .. name] or newSignal()
	return data.changed["@" .. name]
end)
method("Instance", "GetPropertyChangedSignal", function(self, name)
	local data = raw[self]
	assert(propertyInfo(data.class, name) or listed(RUNTIME, data.class, name), `{name} is not a property of {data.class}`)
	data.changed[name] = data.changed[name] or newSignal()
	return data.changed[name]
end)
method("Instance", "ClearAllChildren", function(self)
	for _, child in self:GetChildren() do
		child:Destroy()
	end
end)
method("Instance", "Destroy", function(self)
	fire(self, "Destroying")
	for _, child in table.clone(raw[self].children) do
		child:Destroy()
	end
	setParent(self, nil)
	local data = raw[self]
	data.destroyed = true
	for _, signals in { data.signals, data.changed } do
		for _, signal in signals do
			table.clear(signal.handlers)
		end
	end
end)
local function clone(self, map)
	local data = raw[self]
	local copy = make(data.class)
	map[self] = copy
	raw[copy].props = table.clone(data.props)
	raw[copy].attributes = table.clone(data.attributes)
	for _, child in data.children do
		clone(child, map).Parent = copy
	end
	return copy
end
method("Instance", "Clone", function(self)
	local map = {}
	local copy = clone(self, map)
	for _, new in map do
		for key, value in raw[new].props do
			if raw[value] and map[value] then
				raw[new].props[key] = map[value]
			end
		end
	end
	return copy
end)
local function instanceNew(class, parent)
	assert(db:GetClass(class) and class ~= "Player" and class ~= "Workspace", `Unable to create an Instance of type "{class}"`)
	local self = make(class)
	if parent then
		self.Parent = parent
	end
	return self
end

-- 3D, as far as previews need it
local function pivotOf(self)
	if isA(raw[self].class, "BasePart") then
		return self.CFrame
	end
	local primary = raw[self].props.PrimaryPart
	return if primary then primary.CFrame else CFrame.new()
end
method("PVInstance", "GetPivot", pivotOf)
method("PVInstance", "PivotTo", function(self, target)
	local delta = target * pivotOf(self):Inverse()
	for _, part in descend(self, { self }) do
		if raw[part].props.CFrame then
			raw[part].props.CFrame = delta * raw[part].props.CFrame
		end
	end
end)
method("Model", "GetBoundingBox", function(self)
	local pivot, low, high = pivotOf(self), Vector3.one * math.huge, Vector3.one * -math.huge
	for _, part in self:GetDescendants() do
		if part:IsA("BasePart") then
			local at, half = pivot:ToObjectSpace(part.CFrame), part.Size / 2
			for _, corner in { Vector3.new(1, 1, 1), Vector3.new(-1, 1, 1), Vector3.new(1, -1, 1), Vector3.new(1, 1, -1) } do
				for _, sign in { 1, -1 } do
					local p = at * (half * corner * sign)
					low, high = low:Min(p), high:Max(p)
				end
			end
		end
	end
	return pivot * CFrame.new((low + high) / 2), high - low
end)
method("Camera", "WorldToViewportPoint", function(self, point)
	local size = self.ViewportSize
	local at = self.CFrame:PointToObjectSpace(point)
	local depth = -at.Z
	local k = (size.Y / 2) / math.tan(math.rad(self.FieldOfView) / 2) / math.max(depth, 0.01)
	local x, y = size.X / 2 + at.X * k, size.Y / 2 - at.Y * k
	return Vector3.new(x, y, depth), depth > 0 and x > 0 and y > 0 and x < size.X and y < size.Y
end)

-- Services ----------------------------------------------------------------------------------------
local services = {}
local game = make("DataModel", "Game")
local function service(name)
	if not services[name] then
		assert(db:GetClass(name), `{name} is not a service`)
		services[name] = make(name, name)
		setParent(services[name], game)
	end
	return services[name]
end
E.service = service
method("ServiceProvider", "GetService", function(_, name)
	return service(name)
end)
method("Workspace", "GetServerTimeNow", function()
	return 1.8e9 + clock
end)
E.serverTime = function()
	return 1.8e9 + clock
end
method("RunService", "IsServer", function()
	return false
end)
method("RunService", "IsClient", function()
	return true
end)
method("RunService", "IsStudio", function()
	return true
end)
method("Players", "GetPlayers", function(self)
	return table.clone(raw[self].children)
end)
method("Players", "GetPlayerByUserId", function(self, id)
	for _, player in raw[self].children do
		if player.UserId == id then
			return player
		end
	end
	return nil
end)
method("UserInputService", "GetFocusedTextBox", function()
	return nil
end)
method("UserInputService", "IsKeyDown", function()
	return false
end)
method("UserInputService", "GetGamepadState", function()
	return {}
end)
method("UserInputService", "GetConnectedGamepads", function()
	return {}
end)
method("UserInputService", "GetMouseLocation", function()
	return Vector2.new(0, 0)
end)
method("GuiService", "GetGuiInset", function()
	return Vector2.new(0, 58), Vector2.zero
end)
E.coreGui = {}
method("StarterGui", "SetCore", function() end)
method("StarterGui", "SetCoreGuiEnabled", function(_, kind, on)
	assert(type(on) == "boolean")
	E.coreGui[tostring(kind):match("[^.]+$")] = on
end)

local tweens = {}
local function eased(k, info)
	local style = tostring(info.EasingStyle)
	local function out(x)
		if style:find("Linear") then
			return x
		elseif style:find("Back") then
			return 1 + 2.70158 * (x - 1) ^ 3 + 1.70158 * (x - 1) ^ 2
		elseif style:find("Quint") then
			return 1 - (1 - x) ^ 5
		end
		return 1 - (1 - x) ^ 2
	end
	return if tostring(info.EasingDirection):find("%.In$") then 1 - out(1 - k) else out(k)
end
local function mix(a, b, k)
	if type(a) == "number" then
		return a + (b - a) * k
	elseif typeof(a) == "UDim2" or typeof(a) == "Vector2" or typeof(a) == "Vector3" or typeof(a) == "Color3" or typeof(a) == "CFrame" then
		return a:Lerp(b, k)
	end
	return if k >= 1 then b else a
end
method("TweenService", "Create", function(_, object, info, goal)
	assert(raw[object] and info and info.Time, "Create needs an instance and a TweenInfo")
	for key, value in goal do
		check(raw[object].class, key, value)
		assert(object[key] ~= nil, `{raw[object].class}.{key} has no value to start from`)
	end
	local tween = make("Tween")
	raw[tween].run = { object = object, info = info, goal = goal }
	return tween
end)
method("TweenBase", "Play", function(self)
	local run = raw[self].run
	for i = #tweens, 1, -1 do -- a new tween takes over the properties it shares with an older one
		local other = tweens[i]
		if other == self or raw[other].run.object == run.object and next(run.goal) == next(raw[other].run.goal) then
			table.remove(tweens, i)
		end
	end
	run.from, run.start = {}, clock + (run.info.DelayTime or 0)
	table.insert(tweens, self)
end)
method("TweenBase", "Cancel", function(self)
	local at = table.find(tweens, self)
	if at then
		table.remove(tweens, at)
	end
end)
local function stepTweens()
	for _, tween in table.clone(tweens) do
		local run = raw[tween].run
		local at = table.find(tweens, tween)
		if raw[run.object].destroyed then
			table.remove(tweens, at)
		elseif clock >= run.start then
			local k = if run.info.Time <= 0 then 1 else math.clamp((clock - run.start) / run.info.Time, 0, 1)
			for key, value in run.goal do
				if run.from[key] == nil then
					run.from[key] = run.object[key]
				end
				run.object[key] = if k >= 1 then value else mix(run.from[key], value, eased(k, run.info))
			end
			if k >= 1 then
				if (run.info.RepeatCount or 0) ~= 0 then
					run.start = clock
				else
					table.remove(tweens, at)
					fire(tween, "Completed", roblox.Enum.PlaybackState.Completed)
				end
			end
		end
	end
end

-- Fonts -------------------------------------------------------------------------------------------
-- Widths come from the font files themselves (tables cmap, head, hhea, hmtx).
local contentFolder: string? = nil
do
	local base = (process.env.LOCALAPPDATA or "") .. "/Roblox/Versions"
	base = base:gsub("\\", "/")
	if fs.isDir(base) then
		for _, name in fs.readDir(base) do
			if fs.isDir(`{base}/{name}/content/fonts/families`) then
				contentFolder = `{base}/{name}/content`
			end
		end
	end
end
E.hasFonts = contentFolder ~= nil
local faces = {}
-- Lune cannot read files in the middle of a property read, so the font families the source names are read first
local files = {}
local function readFamily(family)
	local file = `{contentFolder}/fonts/families/{family}`
	if files[file] or not fs.isFile(file) then
		return files[file] ~= nil
	end
	files[file] = fs.readFile(file)
	for font in files[file]:gmatch('rbxasset://(fonts/[^"]+)') do
		local full = `{contentFolder}/{font}`
		if fs.isFile(full) then
			files[full] = files[full] or buffer.fromstring(fs.readFile(full))
		end
	end
	return true
end
local function preload(folder)
	for _, name in fs.readDir(folder) do
		local path = `{folder}/{name}`
		if fs.isDir(path) then
			preload(path)
		elseif name:match("%.luau$") then
			for family in fs.readFile(path):gmatch("rbxasset://fonts/families/([%w_%-]+%.json)") do
				assert(readFamily(family), `{path}: there is no font family {family}`)
			end
		end
	end
end
if contentFolder then
	readFamily("LegacyArial.json") -- buttons without words of their own still carry Roblox's default font
	preload("src/client/UI")
end
local function readFace(path)
	if faces[path] ~= nil then
		return faces[path]
	end
	local data = files[path]
	local function u8(o)
		return buffer.readu8(data, o)
	end
	local function u16(o)
		return u8(o) * 256 + u8(o + 1)
	end
	local function i16(o)
		local v = u16(o)
		return if v >= 32768 then v - 65536 else v
	end
	local function u32(o)
		return u16(o) * 65536 + u16(o + 2)
	end
	local tables = {}
	for i = 0, u16(4) - 1 do
		local at = 12 + i * 16
		tables[string.char(u8(at), u8(at + 1), u8(at + 2), u8(at + 3))] = u32(at + 8)
	end
	local upem = u16(tables.head + 18)
	local up, down, metrics = i16(tables.hhea + 4), i16(tables.hhea + 6), u16(tables.hhea + 34)
	local face = { path = path, em = upem / (up - down), advance = {} }
	local function width(glyph)
		return u16(tables.hmtx + math.min(glyph, metrics - 1) * 4) / upem
	end
	for i = 0, u16(tables.cmap + 2) - 1 do
		local sub = tables.cmap + u32(tables.cmap + 4 + i * 8 + 4)
		if u16(sub) == 4 then
			local count = u16(sub + 6) / 2
			for s = 0, count - 1 do
				local stop, start = u16(sub + 14 + s * 2), u16(sub + 16 + count * 2 + s * 2)
				local delta = u16(sub + 16 + count * 4 + s * 2)
				local rangeAt = sub + 16 + count * 6 + s * 2
				local range = u16(rangeAt)
				for code = start, math.min(stop, 0x2122) do
					local glyph = if range == 0 then (code + delta) % 65536 else u16(rangeAt + range + (code - start) * 2)
					if range ~= 0 and glyph ~= 0 then
						glyph = (glyph + delta) % 65536
					end
					face.advance[code] = width(glyph)
				end
			end
			break
		end
	end
	faces[path] = face
	return face
end
local families = {}
local FALLBACK_FACE = { em = 0.75, advance = {} }
local function faceFor(font)
	if not contentFolder or not font then
		return FALLBACK_FACE
	end
	local key = `{font.Family}|{tostring(font.Weight)}`
	if families[key] == nil then
		local file = `{contentFolder}/fonts/families/{font.Family:match("([^/]+)$")}`
		assert(files[file], `font family not found: {font.Family}`)
		local wanted = font.Weight.Value
		local best, gap = nil, math.huge
		for _, face in serde.decode("json", files[file]).faces do
			local localPath = tostring(face.assetId):match("^rbxasset://(.+)$")
			if localPath and face.style == "normal" and math.abs(face.weight - wanted) < gap then
				best, gap = `{contentFolder}/{localPath}`, math.abs(face.weight - wanted)
			end
		end
		local face = if best then readFace(best) else FALLBACK_FACE
		if gap ~= math.huge and gap > 100 then
			-- the heavier letters of this family are only in the game itself; they are about this much wider
			face = table.clone(face)
			face.bold = true
			face.advance = {}
			for code, width in faces[best].advance do
				face.advance[code] = width * (1 + gap * 0.0002)
			end
		end
		families[key] = face
	end
	return families[key]
end
local function plain(text)
	return (text:gsub("<[^>]->", ""):gsub("&lt;", "<"):gsub("&amp;", "&"))
end
local function measure(text, face, size)
	local total = 0
	for _, code in utf8.codes(text) do
		total += face.advance[code] or 0.55
	end
	return total * size * face.em
end

-- Layout ------------------------------------------------------------------------------------------
local function childOf(self, class)
	for _, child in raw[self].children do
		if raw[child].class == class then
			return child
		end
	end
	return nil
end
local function short(value)
	return tostring(value):match("[^.]+$")
end
local function wrapText(text, face, size, width)
	local lines, widest = 0, 0
	for _, paragraph in text:split("\n") do
		local line = ""
		for word in (paragraph .. " "):gmatch("(%S*)%s") do
			local longer = if line == "" then word else line .. " " .. word
			if line ~= "" and measure(longer, face, size) > width + 0.5 then
				lines += 1
				widest = math.max(widest, measure(line, face, size))
				line = word
			else
				line = longer
			end
		end
		lines += 1
		widest = math.max(widest, measure(line, face, size))
	end
	return widest, lines
end

local layoutChildren
-- Works out the size of a GuiObject inside a parent content area; positions are given afterwards.
local function sizeOf(self, pw, ph, scale)
	local data = raw[self]
	local own = childOf(self, "UIScale")
	local k = if own then own.Scale else 1
	local s = scale * k
	local size = self.Size
	local w, h = pw * size.X.Scale * k + size.X.Offset * s, ph * size.Y.Scale * k + size.Y.Offset * s
	local at = { w = w, h = h, scale = s }
	data.at = at
	local isText = data.class:match("^Text") ~= nil
	local auto = short(self.AutomaticSize)
	if isText then
		local face = faceFor(self.FontFace)
		local textSize = self.TextSize * s
		local text = if self.RichText then plain(self.Text) else self.Text
		local pad = childOf(self, "UIPadding")
		local px = if pad then (pad.PaddingLeft.Offset + pad.PaddingRight.Offset) * s else 0
		local py = if pad then (pad.PaddingTop.Offset + pad.PaddingBottom.Offset) * s else 0
		local widest, lines
		if self.TextWrapped then
			widest, lines = wrapText(text, face, textSize, if auto:find("X") then math.huge else w - px)
		else
			widest, lines = 0, 0
			for _, line in text:split("\n") do
				widest = math.max(widest, measure(line, face, textSize))
				lines += 1
			end
		end
		at.textWidth, at.textHeight = widest, lines * textSize * self.LineHeight
		if auto:find("X") then
			at.w = math.max(w, widest + px)
		end
		if auto == "Y" or auto == "XY" then
			at.h = math.max(h, at.textHeight + py)
		end
	end
	if auto ~= "None" then
		local cw, ch = layoutChildren(self, 0, 0, at.w, at.h, s, true)
		if auto:find("X") then
			at.w = math.max(at.w, cw)
		end
		if auto == "Y" or auto == "XY" then
			at.h = math.max(at.h, ch)
		end
	end
	local ratio = childOf(self, "UIAspectRatioConstraint")
	if ratio then
		if at.w / math.max(at.h, 0.001) > ratio.AspectRatio then
			at.w = at.h * ratio.AspectRatio
		else
			at.h = at.w / ratio.AspectRatio
		end
	end
	local limit = childOf(self, "UISizeConstraint")
	if limit then
		at.w = math.clamp(at.w, limit.MinSize.X, math.max(limit.MinSize.X, limit.MaxSize.X))
		at.h = math.clamp(at.h, limit.MinSize.Y, math.max(limit.MinSize.Y, limit.MaxSize.Y))
	end
	return at
end

local function place(self, x, y)
	local data = raw[self]
	local at = data.at
	at.x, at.y = x, y
	if data.class == "ScrollingFrame" then
		local canvas = self.CanvasSize
		local auto = short(self.AutomaticCanvasSize)
		local cw, ch = canvas.X.Scale * at.w + canvas.X.Offset * at.scale, canvas.Y.Scale * at.h + canvas.Y.Offset * at.scale
		if auto ~= "None" then
			local w, h = layoutChildren(self, 0, 0, at.w, at.h, at.scale, true)
			if auto:find("X") then
				cw = math.max(cw, w)
			end
			if auto == "Y" or auto == "XY" then
				ch = math.max(ch, h)
			end
		end
		at.canvasWidth, at.canvasHeight = math.max(cw, at.w), math.max(ch, at.h)
		local scroll = self.CanvasPosition
		local sx, sy = math.clamp(scroll.X, 0, at.canvasWidth - at.w), math.clamp(scroll.Y, 0, at.canvasHeight - at.h)
		layoutChildren(self, x - sx, y - sy, at.canvasWidth, if auto == "None" then at.canvasHeight else math.max(ch, at.h), at.scale)
	else
		layoutChildren(self, x, y, at.w, at.h, at.scale)
	end
end

local ALIGN = { Left = 0, Top = 0, Center = 0.5, Right = 1, Bottom = 1 }
-- Places the children of an object whose own rectangle is known. Returns the room they need (for automatic sizes).
function layoutChildren(self, x, y, w, h, s, dry)
	local pad = childOf(self, "UIPadding")
	local left, right, top, bottom = 0, 0, 0, 0
	if pad then
		left, right = pad.PaddingLeft.Offset * s + pad.PaddingLeft.Scale * w, pad.PaddingRight.Offset * s + pad.PaddingRight.Scale * w
		top, bottom = pad.PaddingTop.Offset * s + pad.PaddingTop.Scale * h, pad.PaddingBottom.Offset * s + pad.PaddingBottom.Scale * h
	end
	local cx, cy, cw, ch = x + left, y + top, w - left - right, h - top - bottom
	local list, grid = childOf(self, "UIListLayout"), childOf(self, "UIGridLayout")
	local items = {}
	for index, child in raw[self].children do
		if isA(raw[child].class, "GuiObject") and child.Visible then
			table.insert(items, { child = child, index = index, order = child.LayoutOrder })
		end
	end
	local layout = list or grid
	if layout then
		assert(short(layout.SortOrder) == "LayoutOrder", `{self:GetFullName()}: set SortOrder to LayoutOrder`)
		table.sort(items, function(a, b)
			return if a.order == b.order then a.index < b.index else a.order < b.order
		end)
	end
	local needW, needH = 0, 0
	if list then
		local across = short(list.FillDirection) == "Horizontal"
		local gap = list.Padding.Offset * s + list.Padding.Scale * (if across then cw else ch)
		local lines = { { items = {}, main = 0, cross = 0 } }
		for _, item in items do
			local at = sizeOf(item.child, cw, ch, s)
			local main, cross = if across then at.w else at.h, if across then at.h else at.w
			local line = lines[#lines]
			if list.Wraps and #line.items > 0 and line.main + gap + main > (if across then cw else ch) + 0.5 then
				line = { items = {}, main = 0, cross = 0 }
				table.insert(lines, line)
			end
			line.main += main + (if #line.items > 0 then gap else 0)
			line.cross = math.max(line.cross, cross)
			table.insert(line.items, item)
		end
		local crossTotal, mainMost = 0, 0
		for i, line in lines do
			crossTotal += line.cross + (if i > 1 then gap else 0)
			mainMost = math.max(mainMost, line.main)
		end
		needW, needH = if across then mainMost else crossTotal, if across then crossTotal else mainMost
		if not dry then
			local ha, va = ALIGN[short(list.HorizontalAlignment)], ALIGN[short(list.VerticalAlignment)]
			local crossAt = if across then cy + (ch - crossTotal) * va else cx + (cw - crossTotal) * ha
			for _, line in lines do
				local at = if across then cx + (cw - line.main) * ha else cy + (ch - line.main) * va
				for _, item in line.items do
					local size = raw[item.child].at
					if across then
						place(item.child, at, crossAt + (line.cross - size.h) * va)
						at += size.w + gap
					else
						place(item.child, crossAt + (line.cross - size.w) * ha, at)
						at += size.h + gap
					end
				end
				crossAt += line.cross + gap
			end
		end
	elseif grid then
		local gw, gh = grid.CellSize.X.Scale * cw + grid.CellSize.X.Offset * s, grid.CellSize.Y.Scale * ch + grid.CellSize.Y.Offset * s
		local px, py = grid.CellPadding.X.Offset * s, grid.CellPadding.Y.Offset * s
		local columns = math.max(1, math.floor((cw + px + 0.5) / (gw + px)))
		if grid.FillDirectionMaxCells > 0 then
			columns = math.min(columns, grid.FillDirectionMaxCells)
		end
		local rows = math.ceil(#items / columns)
		needW, needH = math.min(#items, columns) * (gw + px) - px, rows * (gh + py) - py
		if not dry then
			local ox = cx + (cw - (columns * (gw + px) - px)) * ALIGN[short(grid.HorizontalAlignment)]
			for i, item in items do
				sizeOf(item.child, cw, ch, s)
				local at = raw[item.child].at
				at.w, at.h = gw, gh
				place(item.child, ox + ((i - 1) % columns) * (gw + px), cy + math.floor((i - 1) / columns) * (gh + py))
			end
		end
	else
		for _, item in items do
			local child = item.child
			local at = sizeOf(child, cw, ch, s)
			local position, anchor = child.Position, child.AnchorPoint
			local px, py = position.X.Scale * cw + position.X.Offset * s, position.Y.Scale * ch + position.Y.Offset * s
			if dry then
				needW, needH = math.max(needW, px + at.w * (1 - anchor.X)), math.max(needH, py + at.h * (1 - anchor.Y))
			else
				place(child, cx + px - at.w * anchor.X, cy + py - at.h * anchor.Y)
			end
		end
	end
	return needW + left + right, needH + top + bottom
end

local view = { width = 1280, height = 720, insets = { 0, 0, 0, 0 } } -- insets: left, top, right, bottom of the notch
function solve()
	if not dirty then
		return
	end
	dirty = false
	solvedAt = clock
	local player = service("Players").LocalPlayer
	local gui = player and player:FindFirstChildOfClass("PlayerGui")
	if not gui then
		return
	end
	for _, screen in raw[gui].children do
		if raw[screen].class == "ScreenGui" then
			local left, top, right, bottom = table.unpack(view.insets)
			local kind = short(screen.ScreenInsets)
			if kind == "None" then
				left, top, right, bottom = 0, 0, 0, 0
			elseif kind ~= "DeviceSafeInsets" then
				top += 58
			end
			raw[screen].at = { x = left, y = top, w = view.width - left - right, h = view.height - top - bottom, scale = 1 }
			if screen.Enabled then
				local at = raw[screen].at
				layoutChildren(screen, at.x, at.y, at.w, at.h, 1)
			end
		elseif raw[screen].class == "BillboardGui" then
			local size, camera = screen.Size, service("Workspace").CurrentCamera
			local anchor = screen.Adornee
				or (if raw[screen].parent and isA(raw[raw[screen].parent].class, "PVInstance") then raw[screen].parent else nil)
			if anchor and screen.Enabled then
				local world = if raw[anchor].class == "Attachment" then anchor.WorldPosition else pivotOf(anchor).Position
				local spot, seen = camera:WorldToViewportPoint(world + screen.StudsOffsetWorldSpace + screen.StudsOffset)
				local w, h = size.X.Offset, size.Y.Offset
				local x, y = spot.X + (screen.SizeOffset.X - 0.5) * w, spot.Y - (screen.SizeOffset.Y + 0.5) * h
				raw[screen].at = { x = x, y = y, w = w, h = h, scale = 1, seen = seen }
				layoutChildren(screen, x, y, w, h, 1)
			end
		end
	end
end
E.solve = solve

-- Tells scripts about new sizes, for frames directly inside a ScreenGui. Hidden screens stay silent until they are shown.
local reported = {}
local function reportSizes()
	for _, screen in raw[service("Players").LocalPlayer:FindFirstChildOfClass("PlayerGui")].children do
		if raw[screen].class ~= "ScreenGui" or not screen.Enabled then
			continue
		end
		for _, frame in raw[screen].children do
			local signal = raw[frame].changed.AbsoluteSize
			if signal then
				if clock - solvedAt > 0.2 then
					solve()
				end
				local at = raw[frame].at
				local size = if at and at.w then `{at.w} {at.h}` else nil
				if size and reported[frame] ~= size then
					reported[frame] = size
					signal:Fire()
				end
			end
		end
	end
end
function E.rect(self)
	solve()
	return raw[self].at
end
-- Shown on screen: visible itself and in every parent
function E.shown(self)
	local at = self
	while at do
		local class = raw[at].class
		if isA(class, "GuiObject") and not at.Visible or isA(class, "LayerCollector") and not at.Enabled then
			return false
		end
		at = raw[at].parent
	end
	return true
end

function E.setView(width, height, options)
	options = options or {}
	view.width, view.height, view.insets = width, height, options.insets or { 0, 0, 0, 0 }
	dirty = true
	solvedAt = -math.huge -- sizes from the old window are worthless
	local input, guiService = raw[service("UserInputService")], raw[service("GuiService")]
	local touch = options.touch == true
	input.props.TouchEnabled, input.props.MouseEnabled, input.props.KeyboardEnabled = touch, not touch, not touch
	input.props.PreferredInput = if touch then roblox.Enum.PreferredInput.Touch else roblox.Enum.PreferredInput.KeyboardAndMouse
	local usable = width - view.insets[1] - view.insets[3]
	guiService.props.TopbarInset = roblox.Rect.new(164, 0, usable, 58)
	local camera = service("Workspace").CurrentCamera
	raw[camera].props.ViewportSize = Vector2.new(width, height)
	for self, name in { [camera] = "ViewportSize", [service("GuiService")] = "TopbarInset" } do
		if raw[self].changed[name] then
			raw[self].changed[name]:Fire()
		end
	end
	for _, screen in raw[service("Players").LocalPlayer:FindFirstChildOfClass("PlayerGui")].children do
		if raw[screen].changed.AbsoluteSize then
			raw[screen].changed.AbsoluteSize:Fire()
		end
	end
	E.run(0.5)
end
E.view = view

-- Scripts -----------------------------------------------------------------------------------------
local env
local cache = {}
local function load(module)
	local own = table.clone(env)
	own.script = module
	local source = raw[module].source
	return luau.load(luau.compile(source, { optimizationLevel = 1, debugLevel = 2 }), { debugName = raw[module].path, environment = own })
end
local function requireModule(module)
	assert(raw[module] and raw[module].class == "ModuleScript", `require needs a ModuleScript, got {tostring(module)}`)
	if raw[module].value then
		return raw[module].value
	end
	local entry = cache[module]
	assert(entry ~= "loading", `modules require each other: {module:GetFullName()}`)
	if not entry then
		cache[module] = "loading"
		entry = table.pack(load(module)())
		assert(entry.n == 1, `{module:GetFullName()} must return one value`)
		cache[module] = entry
	end
	return entry[1]
end
E.require = requireModule
env = {
	game = game,
	Instance = { new = instanceNew },
	Enum = roblox.Enum,
	task = task,
	require = requireModule,
	TweenInfo = {
		new = function(seconds, style, direction, repeats, reverses, delay)
			return {
				Time = seconds or 1,
				EasingStyle = style or roblox.Enum.EasingStyle.Quad,
				EasingDirection = direction or roblox.Enum.EasingDirection.Out,
				RepeatCount = repeats or 0,
				Reverses = reverses or false,
				DelayTime = delay or 0,
			}
		end,
	},
	Random = {
		new = function()
			local n = 7
			return {
				NextNumber = function(_, a, b)
					n = (n * 48271) % 2147483647
					local u = n / 2147483647
					return if a then a + (b - a) * u else u
				end,
			}
		end,
	},
	os = {
		clock = function()
			return clock
		end,
		time = function()
			return math.floor(1.8e9 + clock)
		end,
		date = os.date,
	},
	typeof = function(value)
		return if raw[value] then "Instance" else typeof(value)
	end,
	warn = function(...)
		local parts = {}
		for _, value in { ... } do
			table.insert(parts, tostring(value))
		end
		table.insert(E.warnings, table.concat(parts, " "))
	end,
}
for _, name in
	{
		"Vector3",
		"Vector2",
		"CFrame",
		"Color3",
		"UDim",
		"UDim2",
		"Font",
		"NumberRange",
		"NumberSequence",
		"NumberSequenceKeypoint",
		"ColorSequence",
		"ColorSequenceKeypoint",
		"Rect",
	}
do
	env[name] = (roblox :: any)[name]
end

-- Puts a folder of source files into the tree, the way Rojo would
local function mount(path, name, parent)
	local folder
	if fs.isFile(`{path}/init.client.luau`) then
		folder = make("LocalScript", name)
		raw[folder].source, raw[folder].path = fs.readFile(`{path}/init.client.luau`), `{path}/init.client.luau`
	else
		folder = make("Folder", name)
	end
	setParent(folder, parent)
	for _, entry in fs.readDir(path) do
		local full = `{path}/{entry}`
		if fs.isDir(full) then
			mount(full, entry, folder)
		elseif entry:match("%.luau$") and not entry:match("^init%.") then
			local module = make("ModuleScript", (entry:gsub("%.luau$", "")))
			raw[module].source, raw[module].path = fs.readFile(full), full
			setParent(module, folder)
		elseif entry:match("%.json$") then
			local module = make("ModuleScript", (entry:gsub("%.json$", "")))
			raw[module].value = serde.decode("json", fs.readFile(full))
			setParent(module, folder)
		end
	end
	return folder
end

--[[
	Starts the client's UI without a server:
	E.receive("Match", {...}) plays the server's part, E.sent lists what the client sent, E.answer[name] answers Net.call.

	Fighting, camera, sound and effects have their own tests and need far more of Roblox than there is here. So their controllers
	are replaced by the few functions that the interface and TouchController call; E.calls lists those calls. Each must exist in
	the real source, so a function that is renamed there fails here. realControllers = true loads everything as it is.
]]
E.answer = {}
E.calls = {}
local REAL = { TouchController = true } -- draws, so it is on trial as well
local USED = {
	AudioController = { "play" },
	CameraController = { "drag" },
	InputController = { "dash", "show", "take" },
	MovementController = { "holdJump", "stick" },
}
local ANSWERS = {
	take = function(angle)
		return angle or 0
	end,
}
local function replaceControllers(folder)
	for _, module in raw[folder].children do
		local name = raw[module].props.Name
		if raw[module].class ~= "ModuleScript" or REAL[name] then
			continue
		end
		local stub = { init = function() end, start = function() end }
		for _, used in USED[name] or {} do
			assert(raw[module].source:find(`function {name}.{used}(`, 1, true), `{name}.{used} is used by the interface and is gone`)
			stub[used] = function(...)
				table.insert(E.calls, { name = `{name}.{used}`, args = table.pack(...) })
				if ANSWERS[used] then
					return ANSWERS[used](...)
				end
				return nil
			end
		end
		raw[module].value = stub
	end
end
function E.start(options)
	options = options or {}
	local shared = mount("src/shared", "Shared", service("ReplicatedStorage"))
	raw[service("RunService")].props.Name = "Run Service"
	local remotes = make("Folder", "Remotes")
	setParent(remotes, service("ReplicatedStorage"))
	local workspace = service("Workspace")
	env.workspace = workspace
	local camera = make("Camera", "Camera")
	raw[camera].props.CFrame, raw[camera].props.FieldOfView = CFrame.new(0, 8, 20) * CFrame.Angles(-0.15, 0, 0), 70
	raw[workspace].props.CurrentCamera = camera
	setParent(camera, workspace)
	setParent(make("Terrain", "Terrain"), workspace)
	setParent(make("Folder", "Fighters"), workspace)
	local player = make("Player", options.name or "Rowan")
	raw[player].props.UserId, raw[player].props.DisplayName = 1, options.name or "Rowan"
	setParent(make("PlayerGui", "PlayerGui"), player)
	local scripts = make("PlayerScripts", "PlayerScripts")
	setParent(scripts, player)
	setParent(player, service("Players"))
	raw[service("Players")].props.LocalPlayer = player
	E.player = player
	E.setView(options.width or 1280, options.height or 720, options)

	-- the real Net needs a server; this one keeps its names and checks
	local handlers = {}
	local real = fs.readFile("src/shared/Net.luau")
	local function known(list, name)
		local body = real:match(`local {list}[^\n]*= (%b\{\})`)
		return body ~= nil and body:find(`\n\t{name} = `) ~= nil
	end
	raw[shared:FindFirstChild("Net")].value = {
		on = function(name, handler)
			assert(known("Messages", name), `no message called {name}`)
			handlers[name] = handlers[name] or newSignal()
			return handlers[name]:Connect(handler)
		end,
		send = function(name, ...)
			assert(known("Requests", name), `no request called {name}`)
			table.insert(E.sent, { name = name, args = table.pack(...) })
		end,
		call = function(name, ...)
			assert(known("Requests", name), `no request called {name}`)
			table.insert(E.sent, { name = name, args = table.pack(...) })
			task.wait(0.1)
			if E.answer[name] then
				return E.answer[name](...)
			end
			return nil
		end,
	}
	function E.receive(name, ...)
		if handlers[name] then
			handlers[name]:Fire(...)
		end
	end
	if options.before then
		options.before(shared)
	end
	local client = mount("src/client", "Client", scripts)
	E.client = client
	if not options.realControllers then
		replaceControllers(client.Controllers)
		raw[E.client.OwnAvatar].value = { load = function() end } -- there are no avatars here
		raw[client.Controllers.AudioController].value.play = function(name)
			table.insert(E.sounds, name)
		end
	end
	if options.beforeClient then
		options.beforeClient(client)
	end
	task.spawn(load(client))
	E.run(0.5)
	return player
end

function E.step(dt)
	clock += dt
	runDue()
	stepTweens()
	local run = service("RunService")
	fire(run, "RenderStepped", dt)
	fire(run, "PreRender", dt)
	fire(run, "Heartbeat", dt)
	reportSizes()
	runDue()
end
function E.run(seconds, dt)
	dt = dt or 1 / 30
	for _ = 1, math.max(1, math.ceil(seconds / dt - 1e-6)) do
		E.step(dt)
	end
end

-- Pretend input
function E.press(button)
	assert(E.shown(button), `{button:GetFullName()} is not on screen`)
	if button.Active and button.Interactable then
		fire(button, "Activated", { UserInputType = roblox.Enum.UserInputType.MouseButton1 }, 1)
	end
	E.run(0.4)
end
function E.key(code)
	local input = { UserInputType = roblox.Enum.UserInputType.Keyboard, KeyCode = roblox.Enum.KeyCode[code], Position = Vector3.zero }
	fire(service("UserInputService"), "InputBegan", input, false)
	fire(service("UserInputService"), "InputEnded", input, false)
	E.run(0.4)
end

-- A finger put down at a point of the glass, in pixels
function E.touch(x, y)
	local users = service("UserInputService")
	local input = { UserInputType = roblox.Enum.UserInputType.Touch, Position = Vector3.new(x, y, 0) }
	fire(users, "InputBegan", input, false)
	E.run(0.2)
	return {
		move = function(toX, toY)
			input.Position = Vector3.new(toX, toY, 0)
			fire(users, "InputChanged", input, false)
			E.run(0.1)
		end,
		lift = function()
			fire(users, "InputEnded", input, false)
			E.run(0.3)
		end,
	}
end

-- A fighter in workspace.Fighters, as FighterService would make it
function E.addFighter(id, name, position, attributes, health)
	local model = make("Model", name)
	local root = make("Part", "HumanoidRootPart")
	root.Size = Vector3.new(2, 2, 1)
	raw[root].props.CFrame = CFrame.new(position)
	setParent(root, model)
	raw[model].props.PrimaryPart = root
	local head = make("Part", "Head")
	head.Size = Vector3.new(1.2, 1.2, 1.2)
	raw[head].props.CFrame = CFrame.new(position + Vector3.new(0, 1.8, 0))
	setParent(head, model)
	local humanoid = make("Humanoid", "Humanoid")
	raw[humanoid].props.Health, raw[humanoid].props.MaxHealth = health or 100, 100
	setParent(humanoid, model)
	raw[model].attributes = { FighterId = id, DisplayName = name, Guard = 100, State = "Idle", Weapon = "Spear", Protected = false }
	for key, value in attributes or {} do
		raw[model].attributes[key] = value
	end
	setParent(model, service("Workspace").Fighters)
	if id == E.player.UserId then
		raw[E.player].props.Character = model
		fire(E.player, "CharacterAdded", model)
	end
	return model, humanoid
end

-- Drawing as a web page ---------------------------------------------------------------------------
local function rgb(color, alpha)
	return string.format("rgba(%d,%d,%d,%.3f)", color.R * 255 + 0.5, color.G * 255 + 0.5, color.B * 255 + 0.5, alpha)
end
local function sample(points, t)
	for i, point in points do
		if t <= point.Time then
			local before = points[i - 1]
			if not before or point.Time - before.Time < 1e-6 then
				return point.Value
			end
			local k = (t - before.Time) / (point.Time - before.Time)
			return if type(point.Value) == "number"
				then before.Value + (point.Value - before.Value) * k
				else before.Value:Lerp(point.Value, k)
		end
	end
	return points[#points].Value
end
local function paint(color, transparency, gradient)
	if not gradient or not gradient.Enabled then
		return rgb(color, 1 - transparency), false
	end
	local times, seen = {}, {}
	for _, points in { gradient.Color.Keypoints, gradient.Transparency.Keypoints } do
		for _, point in points do
			if not seen[point.Time] then
				seen[point.Time] = true
				table.insert(times, point.Time)
			end
		end
	end
	table.sort(times)
	local stops = {}
	for _, t in times do
		local tint, clear = sample(gradient.Color.Keypoints, t), sample(gradient.Transparency.Keypoints, t)
		local mixed = roblox.Color3.new(color.R * tint.R, color.G * tint.G, color.B * tint.B)
		local offset = gradient.Offset
		local shift = (offset.X * math.cos(math.rad(gradient.Rotation)) + offset.Y * math.sin(math.rad(gradient.Rotation))) * 100
		table.insert(stops, `{rgb(mixed, (1 - transparency) * (1 - clear))} {string.format("%.2f", t * 100 + shift)}%`)
	end
	return `linear-gradient({gradient.Rotation + 90}deg,{table.concat(stops, ",")})`, true
end
local function escape(text)
	return (text:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end
local function rich(text)
	return (text:gsub('<font color="([^"]+)">', '<span style="color:%1">'):gsub("</font>", "</span>"))
end
local usedFonts = {}
local function hull(points)
	table.sort(points, function(a, b)
		return if a[1] == b[1] then a[2] < b[2] else a[1] < b[1]
	end)
	local function half(list)
		local out = {}
		for _, p in list do
			while #out >= 2 do
				local a, b = out[#out - 1], out[#out]
				if (b[1] - a[1]) * (p[2] - a[2]) - (b[2] - a[2]) * (p[1] - a[1]) <= 0 then
					table.remove(out)
				else
					break
				end
			end
			table.insert(out, p)
		end
		table.remove(out)
		return out
	end
	local back = {}
	for i = #points, 1, -1 do
		table.insert(back, points[i])
	end
	local out = half(points)
	for _, p in half(back) do
		table.insert(out, p)
	end
	return out
end
local function sketch(viewport, at)
	local camera = viewport.CurrentCamera
	local shapes = {}
	if camera then
		for _, part in viewport:GetDescendants() do
			if part:IsA("BasePart") then
				local points, depth = {}, 0
				for sx = -1, 1, 2 do
					for sy = -1, 1, 2 do
						for sz = -1, 1, 2 do
							local p = camera.CFrame:PointToObjectSpace(part.CFrame * (part.Size / 2 * Vector3.new(sx, sy, sz)))
							local k = (at.h / 2) / math.tan(math.rad(camera.FieldOfView) / 2) / math.max(-p.Z, 0.1)
							table.insert(points, { at.w / 2 + p.X * k, at.h / 2 - p.Y * k })
							depth += p.Z
						end
					end
				end
				local list = {}
				for _, p in hull(points) do
					table.insert(list, string.format("%.1f,%.1f", p[1], p[2]))
				end
				table.insert(
					shapes,
					{ depth = depth, svg = `<polygon points="{table.concat(list, " ")}" fill="{rgb(part.Color, 1)}" stroke="#0004"/>` }
				)
			end
		end
	end
	table.sort(shapes, function(a, b)
		return a.depth < b.depth
	end)
	local out = {}
	for _, shape in shapes do
		table.insert(out, shape.svg)
	end
	return `<svg style="position:absolute;inset:0;overflow:hidden" width="{at.w}" height="{at.h}">{table.concat(out)}</svg>`
end

local function draw(self, ox, oy)
	local data = raw[self]
	if not self.Visible or not data.at or not data.at.x then
		return ""
	end
	local at, s = data.at, data.at.scale
	local gradient, corner = childOf(self, "UIGradient"), childOf(self, "UICorner")
	local radius = "0"
	if corner then
		local list = {}
		for _, name in { "TopLeftRadius", "TopRightRadius", "BottomRightRadius", "BottomLeftRadius" } do
			local r = data.props and corner[name]
			table.insert(list, string.format("%.2fpx", math.min(r.Offset * s + r.Scale * math.min(at.w, at.h), math.min(at.w, at.h) / 2)))
		end
		radius = table.concat(list, " ")
	end
	local out = {}
	local style = string.format("left:%.2fpx;top:%.2fpx;width:%.2fpx;height:%.2fpx;", at.x - ox, at.y - oy, at.w, at.h)
	if self.Rotation ~= 0 then
		style ..= `transform:rotate({self.Rotation}deg);`
	end
	if self.ClipsDescendants or data.class == "ScrollingFrame" then
		style ..= "overflow:hidden;"
	end
	table.insert(out, `<div data-n="{data.props.Name}" style="{style}">`)
	if self.BackgroundTransparency < 1 then
		table.insert(
			out,
			`<i style="inset:0;border-radius:{radius};background:{(paint(self.BackgroundColor3, self.BackgroundTransparency, gradient))}"></i>`
		)
	end
	local textStroke = ""
	for _, stroke in data.children do
		if raw[stroke].class == "UIStroke" and stroke.Enabled and stroke.Transparency < 1 then
			local t = stroke.Thickness * s
			if short(stroke.ApplyStrokeMode) == "Contextual" and data.class:match("^Text") then
				textStroke = string.format(
					"-webkit-text-stroke:%.2fpx %s;paint-order:stroke fill;",
					t * 2,
					rgb(stroke.Color, 1 - stroke.Transparency)
				)
			else
				local fill = paint(stroke.Color, stroke.Transparency, childOf(stroke, "UIGradient"))
				local ring = {}
				for part in radius:gmatch("%S+") do
					local r = tonumber((part:gsub("px", ""))) :: number
					table.insert(ring, string.format("%.2fpx", if r > 0 then r + t else 0))
				end
				table.insert(
					out,
					string.format(
						'<i style="inset:%.2fpx;padding:%.2fpx;border-radius:%s;background:%s;mask:linear-gradient(#000 0 0) content-box exclude,linear-gradient(#000 0 0)"></i>',
						-t,
						t,
						table.concat(ring, " "),
						fill
					)
				)
			end
		end
	end
	if data.class:match("^Text") and self.Text ~= "" and self.TextTransparency < 1 then
		local face = faceFor(self.FontFace)
		local family = "sans-serif"
		if face.path then
			family = "f" .. face.path:match("([%w%-]+)%.%w+$"):gsub("%-", "")
			usedFonts[family] = face.path
			family ..= if face.bold then ";font-weight:800" else ""
		end
		local pad = childOf(self, "UIPadding")
		local inset = if pad
			then string.format(
				"%.2fpx %.2fpx %.2fpx %.2fpx",
				pad.PaddingTop.Offset * s,
				pad.PaddingRight.Offset * s,
				pad.PaddingBottom.Offset * s,
				pad.PaddingLeft.Offset * s
			)
			else "0"
		local flex = { Left = "flex-start", Center = "center", Right = "flex-end", Top = "flex-start", Bottom = "flex-end" }
		local color, isGradient = paint(self.TextColor3, self.TextTransparency, gradient)
		local look = if isGradient then `background:{color};-webkit-background-clip:text;color:transparent;` else `color:{color};`
		if self.TextStrokeTransparency < 1 then
			textStroke = string.format(
				"-webkit-text-stroke:2px %s;paint-order:stroke fill;",
				rgb(self.TextStrokeColor3, 1 - self.TextStrokeTransparency)
			)
		end
		local wrap = if self.TextWrapped
			then "white-space:pre-wrap;"
			elseif short(self.TextTruncate) == "AtEnd" then "white-space:pre;overflow:hidden;text-overflow:ellipsis;"
			else "white-space:pre;"
		local size = self.TextSize * s
		local layers = { { look, textStroke } }
		if isGradient and textStroke ~= "" then -- the outline would shine through see-through letters: it goes on a layer below
			layers = { { "color:transparent;", textStroke }, { look, "" } }
		end
		for _, layer in layers do
			table.insert(
				out,
				string.format(
					'<i style="inset:%s;display:flex;justify-content:%s;align-items:%s"><b style="max-width:%s;text-align:%s;font:%.2fpx/%.2fpx %s;%s%s%s">%s</b></i>',
					inset,
					flex[short(self.TextXAlignment)],
					flex[short(self.TextYAlignment)],
					if self.TextWrapped or short(self.TextTruncate) == "AtEnd" then "100%" else "none",
					short(self.TextXAlignment):lower(),
					size * face.em,
					size * self.LineHeight,
					family,
					layer[1],
					wrap,
					layer[2],
					if self.RichText then rich(self.Text) else escape(self.Text)
				)
			)
		end
	end
	if data.class == "ImageLabel" and data.attributes.File then -- only the previews have files instead of content
		table.insert(
			out,
			`<i style="inset:0;background:url({data.attributes.File}) center/cover;border-radius:{data.attributes.Round or 0}px"></i>`
		)
	end
	if data.class == "ViewportFrame" then
		table.insert(out, sketch(self, at))
	end
	local children = {}
	for index, child in data.children do
		if isA(raw[child].class, "GuiObject") then
			table.insert(children, { child = child, index = index, z = child.ZIndex })
		end
	end
	table.sort(children, function(a, b)
		return if a.z == b.z then a.index < b.index else a.z < b.z
	end)
	for _, entry in children do
		table.insert(out, draw(entry.child, at.x, at.y))
	end
	if data.class == "ScrollingFrame" and at.canvasHeight > at.h + 1 and self.ScrollBarThickness > 0 then
		local t = self.ScrollBarThickness
		table.insert(
			out,
			string.format(
				'<i style="right:0;width:%dpx;top:%.1f%%;height:%.1f%%;background:%s"></i>',
				t,
				math.clamp(self.CanvasPosition.Y, 0, at.canvasHeight - at.h) / at.canvasHeight * 100,
				at.h / at.canvasHeight * 100,
				rgb(self.ScrollBarImageColor3, 1 - self.ScrollBarImageTransparency)
			)
		)
	end
	table.insert(out, "</div>")
	return table.concat(out)
end

-- The whole interface as one page. `behind`: HTML for the picture behind it.
function E.html(behind)
	dirty = true
	solve()
	local screens = {}
	for index, screen in raw[E.player:FindFirstChildOfClass("PlayerGui")].children do
		local class = raw[screen].class
		if (class == "ScreenGui" or class == "BillboardGui") and screen.Enabled and raw[screen].at then
			if class == "ScreenGui" or raw[screen].at.seen then
				table.insert(
					screens,
					{ screen = screen, order = if class == "ScreenGui" then screen.DisplayOrder else -1000, index = index }
				)
			end
		end
	end
	table.sort(screens, function(a, b)
		return if a.order == b.order then a.index < b.index else a.order < b.order
	end)
	local body = {}
	for _, entry in screens do
		local children = raw[entry.screen].children
		local sorted = {}
		for index, child in children do
			if isA(raw[child].class, "GuiObject") then
				table.insert(sorted, { child = child, index = index, z = child.ZIndex })
			end
		end
		table.sort(sorted, function(a, b)
			return if a.z == b.z then a.index < b.index else a.z < b.z
		end)
		for _, item in sorted do
			table.insert(body, draw(item.child, 0, 0))
		end
	end
	local css = {}
	for family, path in usedFonts do
		table.insert(css, `@font-face\{font-family:{family};src:url("file:///{path}")}`)
	end
	return `<!doctype html><meta charset="utf-8"><style>{table.concat(css)}*\{margin:0;box-sizing:border-box}html,body\{width:{view.width}px;height:{view.height}px;overflow:hidden;position:relative}`
		.. `div,i\{position:absolute;display:block;font-style:normal}i\{pointer-events:none}b\{font-weight:normal;stroke-linejoin:round}</style>{behind or ""}{table.concat(
			body
		)}`
end

E.game = game
E.env = env
return E
