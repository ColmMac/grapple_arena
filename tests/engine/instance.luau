--!native
--!optimize 2
--[[
	Instances. One tree is shared by the server and every client:

	* An instance made by the server is seen by all. One made by a client (st.realm) is seen by that client only.
	* A client's write to a server instance stays on that client (st.over[realm]), as in Roblox, until the server writes
	  the same property again. Physics of the client's own character is the exception; physics.luau deals with it.
	* Property names and types are checked against the API database that comes with Lune, so a typo fails like in Studio.

	`self[1]` is the state behind an instance; tests should not need it.
]]
local Core = require("./core")
local Data = require("./datatypes")
local M = require("./math")

local db = Data.db
local typeofR = Data.typeof
local fire, newSignal = Core.fire, Core.newSignal

local Instances = {}
local Inst = {}
Data.named[Inst] = "Instance"
local NIL = {} -- stands for nil in an overlay

local function isInstance(v)
	return type(v) == "table" and getmetatable(v) == Inst
end
Instances.isInstance = isInstance

-- Properties and events the database does not list, or lists as unreadable although scripts can read them
local EXTRA: { [string]: { [string]: string } } = {
	Players = { LocalPlayer = "Ref" },
	Humanoid = { Health = "Float32", RootPart = "Ref", MoveDirection = "Vector3" },
	Workspace = { CurrentCamera = "Ref", Terrain = "Ref" },
	DataModel = {
		JobId = "String",
		PlaceId = "Int64",
		GameId = "Int64",
		PlaceVersion = "Int32",
		PrivateServerId = "String",
		PrivateServerOwnerId = "Int64",
	},
	Camera = { ViewportSize = "Vector2" },
	BasePart = {
		Position = "Vector3",
		Orientation = "Vector3",
		Rotation = "Vector3",
		Mass = "Float32",
		AssemblyMass = "Float32",
		AssemblyCenterOfMass = "Vector3",
		AssemblyLinearVelocity = "Vector3",
		AssemblyAngularVelocity = "Vector3",
		AssemblyRootPart = "Ref",
		Velocity = "Vector3",
		RotVelocity = "Vector3",
		BrickColor = "BrickColor",
	},
	Part = { Shape = "Enum.PartType" },
	Attachment = {
		WorldPosition = "Vector3",
		WorldCFrame = "CFrame",
		WorldOrientation = "Vector3",
		WorldAxis = "Vector3",
		WorldSecondaryAxis = "Vector3",
		Position = "Vector3",
		Orientation = "Vector3",
		Axis = "Vector3",
		SecondaryAxis = "Vector3",
	},
	GuiObject = { AbsoluteSize = "Vector2", AbsolutePosition = "Vector2", AbsoluteRotation = "Float32", Transparency = "Float32" },
	LayerCollector = { AbsoluteSize = "Vector2", AbsolutePosition = "Vector2" },
	ScrollingFrame = { AbsoluteCanvasSize = "Vector2", AbsoluteWindowSize = "Vector2" },
	ViewportFrame = { CurrentCamera = "Ref" },
	UIListLayout = { AbsoluteContentSize = "Vector2" },
	UIGridStyleLayout = { AbsoluteContentSize = "Vector2" },
	TextLabel = { TextBounds = "Vector2", TextFits = "Bool", Font = "Enum.Font", ContentText = "String" },
	TextButton = { TextBounds = "Vector2", TextFits = "Bool", Font = "Enum.Font", ContentText = "String" },
	TextBox = { TextBounds = "Vector2", TextFits = "Bool", Font = "Enum.Font", ContentText = "String" },
	GuiService = { TopbarInset = "Rect", ViewportDisplaySize = "Any" },
	UserInputService = {
		TouchEnabled = "Bool",
		MouseEnabled = "Bool",
		GamepadEnabled = "Bool",
		KeyboardEnabled = "Bool",
		VREnabled = "Bool",
		PreferredInput = "Enum.PreferredInput",
	},
	Sound = { IsPlaying = "Bool", IsLoaded = "Bool", TimeLength = "Float64", PlaybackLoudness = "Float64", TimePosition = "Float64" },
	Tween = { PlaybackState = "Enum.PlaybackState", Instance = "Ref", TweenInfo = "Any" },
	RemoteFunction = { OnServerInvoke = "Callback", OnClientInvoke = "Callback" },
	BindableFunction = { OnInvoke = "Callback" },
	MarketplaceService = { ProcessReceipt = "Callback" },
	TextChatService = { OnIncomingMessage = "Callback", OnBubbleAdded = "Callback" },
	TextChannel = { OnIncomingMessage = "Callback", ShouldDeliverCallback = "Callback" },
	Player = { AccountAge = "Int32", UserId = "Int64" },
	Lighting = { TimeOfDay = "String" },
	InputObject = {
		KeyCode = "Enum.KeyCode",
		UserInputType = "Enum.UserInputType",
		UserInputState = "Enum.UserInputState",
		Position = "Vector3",
		Delta = "Vector3",
	},
	JointInstance = { Part1Internal = "Ref" },
	AnimationTrack = {
		IsPlaying = "Bool",
		Length = "Float32",
		TimePosition = "Float32",
		Speed = "Float32",
		WeightCurrent = "Float32",
		WeightTarget = "Float32",
	},
	Trail = { Texture = "ContentId" },
}
local EVENTS: { [string]: { string } } = {
	Instance = {
		"ChildAdded",
		"ChildRemoved",
		"DescendantAdded",
		"DescendantRemoving",
		"AncestryChanged",
		"Changed",
		"Destroying",
		"AttributeChanged",
	},
	BasePart = { "Touched", "TouchEnded" },
	Players = { "PlayerAdded", "PlayerRemoving", "PlayerMembershipChanged", "UserSubscriptionStatusChanged" },
	Player = { "CharacterAdded", "CharacterRemoving", "CharacterAppearanceLoaded", "Idled", "Chatted", "OnTeleport" },
	RunService = { "Heartbeat", "Stepped", "RenderStepped", "PreRender", "PreSimulation", "PostSimulation", "PreAnimation" },
	RemoteEvent = { "OnServerEvent", "OnClientEvent" },
	UnreliableRemoteEvent = { "OnServerEvent", "OnClientEvent" },
	BindableEvent = { "Event" },
	TeleportService = { "TeleportInitFailed" },
	ProximityPrompt = { "Triggered", "TriggerEnded", "PromptShown", "PromptHidden" },
	GuiButton = {
		"Activated",
		"MouseButton1Click",
		"MouseButton1Down",
		"MouseButton1Up",
		"MouseButton2Click",
		"MouseButton2Down",
		"MouseButton2Up",
		"SecondaryActivated",
	},
	GuiObject = {
		"InputBegan",
		"InputEnded",
		"InputChanged",
		"MouseEnter",
		"MouseLeave",
		"MouseMoved",
		"MouseWheelForward",
		"MouseWheelBackward",
		"SelectionGained",
		"SelectionLost",
		"TouchTap",
		"TouchPan",
		"TouchPinch",
		"TouchSwipe",
		"TouchLongPress",
		"TouchRotate",
	},
	UIPageLayout = { "PageEnter", "PageLeave", "Stopped" },
	UIDragDetector = { "DragStart", "DragContinue", "DragEnd" },
	TextBox = { "FocusLost", "Focused", "ReturnPressedFromOnScreenKeyboard" },
	UserInputService = {
		"InputBegan",
		"InputEnded",
		"InputChanged",
		"JumpRequest",
		"LastInputTypeChanged",
		"TouchStarted",
		"TouchMoved",
		"TouchEnded",
		"TouchTap",
		"TouchTapInWorld",
		"TouchPan",
		"TouchPinch",
		"TouchSwipe",
		"TouchLongPress",
		"TouchRotate",
		"PointerAction",
		"WindowFocused",
		"WindowFocusReleased",
		"GamepadConnected",
		"GamepadDisconnected",
		"TextBoxFocused",
		"TextBoxFocusReleased",
		"DeviceRotationChanged",
	},
	ContextActionService = { "BoundActionAdded", "BoundActionRemoved", "BoundActionChanged", "LocalToolEquipped", "LocalToolUnequipped" },
	GuiService = { "MenuOpened", "MenuClosed", "SelectedObjectChanged" },
	Humanoid = {
		"Died",
		"HealthChanged",
		"Seated",
		"StateChanged",
		"StateEnabledChanged",
		"Running",
		"Jumping",
		"FreeFalling",
		"Climbing",
		"Swimming",
		"FallingDown",
		"GettingUp",
		"Ragdoll",
		"PlatformStanding",
		"MoveToFinished",
		"Touched",
		"AnimationPlayed",
		"ApplyDescriptionFinished",
	},
	Animator = { "AnimationPlayed" },
	AnimationTrack = { "Stopped", "Ended", "DidLoop", "KeyframeReached" },
	MarketplaceService = {
		"PromptGamePassPurchaseFinished",
		"PromptProductPurchaseFinished",
		"PromptPurchaseFinished",
		"PromptBundlePurchaseFinished",
	},
	Tween = { "Completed" },
	TweenBase = { "Completed" },
	Sound = { "Ended", "Loaded", "Played", "Stopped", "Paused", "Resumed", "DidLoop" },
	Camera = { "InterpolationFinished" },
	TextChatService = { "MessageReceived", "SendingMessage" },
	LogService = { "MessageOut" },
	ScriptContext = { "Error" },
	DataModel = { "Loaded", "Close" },
	Model = {},
	Lighting = { "LightingChanged" },
	InputAction = { "Pressed", "Released", "StateChanged" },
}

-- class information ------------------------------------------------------------------------------------
type Class = { [string]: any }
local classes: { [string]: Class } = {}
Instances.getters = {} :: { [string]: { [string]: any } } -- class -> property -> function(self, st)
Instances.setters = {} :: { [string]: { [string]: any } } -- class -> property -> function(self, st, value)
Instances.after = {} :: { [string]: { [string]: any } } -- class -> property -> function(self, st, value), run after an ordinary write
Instances.methods = {} :: { [string]: { [string]: any } }

local function classNamed(name: string): Class
	local c = classes[name]
	if c then
		return c
	end
	local info = db:GetClass(name)
	if not info then
		error(`unknown class {name}`, 2)
	end
	c = { name = name, isA = {}, chain = {}, props = {}, defaults = {}, read = {}, write = {}, tags = {}, events = {} }
	for _, tag in info.Tags do
		c.tags[tag] = true
	end
	local at = name
	while at do
		local level = db:GetClass(at)
		table.insert(c.chain, at)
		c.isA[at] = true
		for prop, p in level.Properties do
			c.props[prop] = c.props[prop] or { kind = p.Datatype, access = p.Scriptability }
		end
		for prop, value in level.DefaultProperties do
			if c.defaults[prop] == nil then
				c.defaults[prop] = Data.fromLune(value)
			end
		end
		for prop, kind in EXTRA[at] or {} do
			c.props[prop] = { kind = kind, access = if c.props[prop] and c.props[prop].access == "Read" then "Read" else "ReadWrite" }
		end
		for _, event in EVENTS[at] or {} do
			c.events[event] = true
		end
		at = level.Superclass
	end
	classes[name] = c
	return c
end
Instances.classNamed = classNamed

local function inherited(from, c: Class, key: string)
	for _, level in c.chain do
		local list = from[level]
		if list and list[key] ~= nil then
			return list[key]
		end
	end
	return nil
end

local EMPTY = {
	Bool = false,
	Float32 = 0,
	Float64 = 0,
	Int32 = 0,
	Int64 = 0,
	String = "",
	ContentId = "",
	Vector3 = M.Vector3.zero,
	CFrame = M.CFrame.identity,
	Vector2 = (require("@lune/roblox") :: any).Vector2.new(0, 0),
}
-- values a fresh instance has in Studio although the database says otherwise
local BETTER: { [string]: { [string]: any } } = {
	Humanoid = { Health = 100, WalkSpeed = 16 },
	BasePart = { CanCollide = true, CanQuery = true, CanTouch = true, CollisionGroup = "Default" },
}

local PROP, GET, METHOD, EVENT = 1, 2, 3, 4
local function resolve(c: Class, key: string)
	local entry
	local f = inherited(Instances.getters, c, key)
	if f then
		entry = { kind = GET, f = f }
	else
		f = inherited(Instances.methods, c, key)
		if f then
			entry = { kind = METHOD, f = f }
		elseif c.events[key] then
			entry = { kind = EVENT }
		else
			local p = c.props[key]
			if p and p.access ~= "None" then
				local default = inherited(BETTER, c, key)
				if default == nil then
					default = c.defaults[key]
				end
				if default == nil then
					default = EMPTY[p.kind]
				end
				if default == nil and p.kind:sub(1, 5) == "Enum." then
					local set = Data.enumNamed(p.kind:sub(6))
					default = set and set.list[1] or nil
				end
				entry = { kind = PROP, default = default }
			end
		end
	end
	c.read[key] = entry or false
	return entry
end

-- type checks for writes ----------------------------------------------------------------------------------
local function wrong(expected, value)
	error(`invalid argument #3 ({expected} expected, got {typeofR(value)})`, 0)
end
local function number(value)
	if type(value) ~= "number" then
		if type(value) == "string" and tonumber(value) then
			return tonumber(value)
		end
		wrong("number", value)
	end
	if value ~= value then
		error("NaN assigned to a number property", 0)
	end
	return value
end
local checkers: { [string]: any } = {
	Bool = function(value)
		if type(value) ~= "boolean" then
			wrong("boolean", value)
		end
		return value
	end,
	Float32 = number,
	Float64 = number,
	Int32 = number,
	Int64 = number,
	String = function(value)
		if type(value) == "number" then
			return tostring(value)
		elseif type(value) ~= "string" then
			wrong("string", value)
		end
		return value
	end,
	ContentId = function(value)
		if type(value) ~= "string" then
			wrong("ContentId", value)
		end
		return value
	end,
	Ref = function(value)
		if value ~= nil and not isInstance(value) then
			wrong("Instance", value)
		end
		return value
	end,
	Vector3 = function(value)
		if not M.isVec(value) then
			wrong("Vector3", value)
		elseif M.broken(value) then
			error("a Vector3 with NaN or infinity was assigned", 0)
		end
		return value
	end,
	CFrame = function(value)
		if not M.isCF(value) then
			wrong("CFrame", value)
		elseif M.broken(value) then
			error("a CFrame with NaN or infinity was assigned", 0)
		end
		return value
	end,
	PhysicalProperties = function(value)
		if value ~= nil and typeofR(value) ~= "PhysicalProperties" then
			wrong("PhysicalProperties", value)
		end
		return value
	end,
	Color3uint8 = function(value)
		if typeof(value) ~= "Color3" then
			wrong("Color3", value)
		end
		return value
	end,
	Callback = function(value)
		if value ~= nil and type(value) ~= "function" then
			wrong("function", value)
		end
		return value
	end,
	Any = function(value)
		return value
	end,
}
local function checkerFor(kind: string)
	local check = checkers[kind]
	if check then
		return check
	end
	if kind:sub(1, 5) == "Enum." then
		local set = Data.enumNamed(kind:sub(6))
		check = function(value)
			if Data.isEnumItem(value) then
				if value.EnumType ~= set then
					error(`invalid argument #3 (EnumItem of {kind} expected, got {tostring(value)})`, 0)
				end
				return value
			end
			local item = if type(value) == "string" then set.byName[value] elseif type(value) == "number" then set.byValue[value] else nil
			return item or error(`invalid argument #3 ({kind} expected, got {tostring(value)})`, 0)
		end
	else
		check = function(value)
			if typeofR(value) ~= kind then
				wrong(kind, value)
			end
			return value
		end
	end
	checkers[kind] = check
	return check
end
Instances.checkerFor = checkerFor

local function resolveWrite(c: Class, key: string)
	local entry
	local p = c.props[key]
	if p and (p.access == "ReadWrite" or inherited(Instances.setters, c, key)) then
		entry = { check = checkerFor(p.kind), set = inherited(Instances.setters, c, key), after = inherited(Instances.after, c, key) }
	end
	c.write[key] = entry or false
	return entry
end

-- reading and writing ----------------------------------------------------------------------------------------
local function visible(child, realm)
	local st = child[1]
	if st.realm ~= nil and st.realm ~= realm then
		return false
	end
	local over = st.over
	if over then
		local mine = over[realm]
		return not (mine and mine.hidden)
	end
	return true
end
local PRIVATE = { ServerStorage = true, ServerScriptService = true }
-- the children a realm sees; the real list when there is nothing to leave out, so never change the result
local function childrenFor(st, realm)
	if PRIVATE[st.c.name] and not realm.isServer then
		return {}
	elseif not st.mixed then
		return st.children
	end
	local list = {}
	for _, child in st.children do
		if visible(child, realm) then
			table.insert(list, child)
		end
	end
	return list
end
Instances.childrenFor = childrenFor

local function eventOf(st, key)
	local signal = st.signals[key]
	if not signal then
		signal = newSignal(`{st.c.name}.{key}`)
		if st.destroyed then
			signal.closed = true
		end
		st.signals[key] = signal
		local made = Instances.onEvent[key]
		if made then
			made(st, signal)
		end
	end
	return signal
end
Instances.beforeLeave = nil :: any -- function(self), before something leaves the workspace
Instances.onCopy = nil :: any -- function(state, state of the copy, realm)
Instances.onEvent = {} :: { [string]: any } -- event name -> function(st, signal): special behaviour for a new signal
Instances.eventOf = eventOf

local function fullName(self)
	local names, at = {}, self
	while at and at[1].c.name ~= "DataModel" do
		table.insert(names, 1, at[1].props.Name)
		at = at[1].parent
	end
	return table.concat(names, ".")
end
Instances.fullName = fullName

Inst.__index = function(self, key)
	local st = self[1]
	local c = st.c
	local entry = c.read[key]
	if entry == nil then
		entry = resolve(c, key)
	end
	if entry then
		local kind = entry.kind
		if kind == PROP then
			local over = st.over
			if over then
				local mine = over[Core.current]
				if mine then
					local v = mine.props[key]
					if v ~= nil then
						return if v == NIL then nil else v
					end
				end
			end
			local v = st.props[key]
			if v == nil then
				return entry.default
			end
			return v
		elseif kind == GET then
			return entry.f(self, st)
		elseif kind == METHOD then
			return entry.f
		end
		return eventOf(st, key)
	end
	local realm = Core.current
	if not (PRIVATE[c.name] and not realm.isServer) then
		for _, child in st.children do
			if child[1].props.Name == key and (not st.mixed or visible(child, realm)) then
				return child
			end
		end
	end
	error(`{tostring(key)} is not a valid member of {c.name} "{fullName(self)}"`, 2)
end

local function overlay(st, realm)
	local over = st.over
	if not over then
		over = {}
		st.over = over
	end
	local mine = over[realm]
	if not mine then
		mine = { props = {}, attributes = {} }
		over[realm] = mine
	end
	return mine
end
Instances.overlay = overlay

local function changed(self, st, key, realm)
	local signal = st.changed and st.changed[key]
	if signal then
		fire(signal, realm)
	end
	signal = st.signals.Changed
	if signal then
		fire(signal, realm, key)
	end
end
Instances.changed = changed

-- What `realm` sees, without going through a script
local function view(st, key, realm)
	local over = st.over
	if over then
		local mine = over[realm]
		if mine then
			local v = mine.props[key]
			if v ~= nil then
				return if v == NIL then nil else v
			end
		end
	end
	local v = st.props[key]
	if v ~= nil then
		return v
	end
	local entry = st.c.read[key]
	if entry == nil then
		entry = resolve(st.c, key)
	end
	return if entry and entry.kind == PROP then entry.default else nil
end
Instances.view = view

-- An ordinary write by the running realm. shared = true: seen by everyone even though a client wrote it.
local function put(self, st, key, value, shared)
	local realm = Core.current
	if realm.isServer or shared or st.realm == realm then
		local old = st.props[key]
		if old == nil then
			old = view(st, key, Core.SERVER)
		end
		st.props[key] = value
		if st.over then
			for _, mine in st.over do
				mine.props[key] = nil
			end
		end
		if old ~= value then
			changed(self, st, key, nil)
		end
	else
		local old = view(st, key, realm)
		overlay(st, realm).props[key] = if value == nil then NIL else value
		if old ~= value then
			changed(self, st, key, realm)
		end
	end
end
Instances.put = put

local setParent
Inst.__newindex = function(self, key, value)
	local st = self[1]
	if key == "Parent" then
		if value ~= nil and not isInstance(value) then
			error(`invalid argument #3 (Instance expected, got {typeofR(value)})`, 2)
		end
		return setParent(self, st, value)
	end
	local c = st.c
	local entry = c.write[key]
	if entry == nil then
		entry = resolveWrite(c, key)
	end
	if not entry then
		if c.props[key] then
			error(`Unable to assign property {key}. Property is read only or cannot be scripted ({c.name})`, 2)
		end
		error(`{tostring(key)} is not a valid member of {c.name} "{fullName(self)}"`, 2)
	end
	local ok, checked = pcall(entry.check, value)
	if not ok then
		error(`{c.name}.{key}: {checked}`, 2)
	end
	if entry.set then
		entry.set(self, st, checked)
	else
		put(self, st, key, checked)
		if entry.after then
			entry.after(self, st, checked)
		end
	end
end
Inst.__tostring = function(self)
	return self[1].props.Name
end

-- making -------------------------------------------------------------------------------------------------------
Instances.everyone = setmetatable({}, { __mode = "k" }) :: any -- all instances still in memory
Instances.created = 0
local function make(class: string, name: string?, realm: any?)
	Instances.created += 1
	local c = classNamed(class)
	local self = {
		{
			c = c,
			id = Instances.created,
			props = { Name = name or class },
			children = {},
			attributes = {},
			signals = {},
			parent = nil,
			realm = if realm == nil then (if Core.current.isServer then nil else Core.current) elseif realm.isServer then nil else realm,
		},
	}
	setmetatable(self, Inst)
	Instances.everyone[self] = true
	local made = Instances.onMake[class]
	if made then
		made(self, self[1])
	end
	return self
end
Instances.make = make
Instances.onMake = {} :: { [string]: any }

local CANNOT =
	{ Player = true, Workspace = true, DataModel = true, Players = true, Tween = true, AnimationTrack = true, InputObject = true }
function Instances.new(class, parent)
	if type(class) ~= "string" then
		error(`invalid argument #1 to 'new' (string expected, got {typeofR(class)})`, 2)
	end
	local info = db:GetClass(class)
	if not info or CANNOT[class] then
		error(`Unable to create an Instance of type "{class}"`, 2)
	end
	for _, tag in info.Tags do
		if tag == "NotCreatable" or tag == "Service" then
			error(`Unable to create an Instance of type "{class}"`, 2)
		end
	end
	local self = make(class)
	if parent ~= nil then
		self.Parent = parent
	end
	return self
end
function Instances.fromExisting(source)
	return source:Clone()
end

-- the tree -------------------------------------------------------------------------------------------------------
Instances.onPlace = {} :: { any } -- functions(self, st, place): an instance came into ("world" or "game") or left (nil) the game
local function walk(self, f, ...)
	f(self, ...)
	for _, child in self[1].children do
		walk(child, f, ...)
	end
end
Instances.walk = walk

local function relocate(self, place)
	local st = self[1]
	local old = st.place
	st.place = place
	for _, hook in Instances.onPlace do
		hook(self, st, place, old)
	end
end
local function announceAncestry(self, moved, parent)
	local signal = self[1].signals.AncestryChanged
	if signal then
		fire(signal, nil, moved, parent)
	end
	for _, child in self[1].children do
		announceAncestry(child, moved, parent)
	end
end
local function listenersAbove(at, event)
	local found = nil
	while at do
		local signal = at[1].signals[event]
		if signal and #signal.handlers > 0 then
			found = found or {}
			table.insert(found, signal)
		end
		at = at[1].parent
	end
	return found
end

function setParent(self, st, parent)
	local realm = Core.current
	if not realm.isServer and st.realm == nil then
		-- A client moving something the server made: only taking it away is imitated
		if parent == nil then
			overlay(st, realm).hidden = true
			if st.parent then
				st.parent[1].mixed = true
			end
		elseif parent ~= st.parent then
			table.insert(Core.warnings, `engine: a client moving a server instance ({fullName(self)}) is not imitated`)
		end
		return
	end
	if st.destroyed then
		if parent == nil then
			return
		end
		error(`The Parent property of {st.props.Name} is locked, current parent: NULL, new parent {parent[1].props.Name}`, 3)
	end
	local old = st.parent
	if old == parent then
		return
	end
	local at = parent
	while at do
		if at == self then
			error(`Attempt to set parent of {fullName(self)} to {fullName(parent)} would result in circular reference`, 3)
		end
		at = at[1].parent
	end
	local seenBy = st.realm
	if
		st.place == "world"
		and Instances.beforeLeave
		and (parent == nil or (parent[1].place ~= "world" and parent[1].c.name ~= "Workspace"))
	then
		Instances.beforeLeave(self)
	end
	if old then
		local listeners = listenersAbove(old, "DescendantRemoving")
		if listeners then
			walk(self, function(each)
				for _, signal in listeners do
					fire(signal, seenBy, each)
				end
			end)
		end
		local list = old[1].children
		local index = table.find(list, self)
		if index then
			table.remove(list, index)
		end
		st.parent = nil
		local signal = old[1].signals.ChildRemoved
		if signal then
			fire(signal, seenBy, self)
		end
	end
	st.parent = parent
	if parent then
		local above = parent[1]
		table.insert(above.children, self)
		if st.realm ~= above.realm then
			above.mixed = true
		end
	end
	local place = if parent then parent[1].place else nil
	if parent and parent[1].c.name == "Workspace" then
		place = "world"
	end
	if place ~= st.place then
		walk(self, relocate, place)
	end
	if parent then
		local signal = parent[1].signals.ChildAdded
		if signal then
			fire(signal, seenBy, self)
		end
		local listeners = listenersAbove(parent, "DescendantAdded")
		if listeners then
			walk(self, function(each)
				for _, each_signal in listeners do
					fire(each_signal, seenBy, each)
				end
			end)
		end
	end
	changed(self, st, "Parent", nil)
	announceAncestry(self, self, parent)
end
Instances.setParent = setParent

local function destroy(self)
	local st = self[1]
	if st.destroyed then
		return
	end
	if not Core.current.isServer and st.realm == nil then
		setParent(self, st, nil)
		return
	end
	if st.signals.Destroying then
		fire(st.signals.Destroying, nil)
	end
	setParent(self, st, nil)
	st.destroyed = true
	for _, signal in st.signals do
		Core.closeSignal(signal)
	end
	for _, signal in st.changed or {} do
		Core.closeSignal(signal)
	end
	for _, signal in st.attributeChanged or {} do
		Core.closeSignal(signal)
	end
	for _, child in table.clone(st.children) do
		local mine = child[1]
		-- the server's Destroy takes along what clients put inside
		local before = Core.enter(mine.realm or Core.SERVER)
		destroy(child)
		Core.enter(before)
	end
	local after = Instances.onDestroy[st.c.name]
	if after then
		after(self, st)
	end
end
Instances.destroy = destroy
Instances.onDestroy = {} :: { [string]: any }

Instances.getters.Instance = {
	Parent = function(_, st)
		local realm = Core.current
		local over = st.over and st.over[realm]
		return if over and over.hidden then nil else st.parent
	end,
	ClassName = function(_, st)
		return st.c.name
	end,
}

-- methods of every instance ------------------------------------------------------------------------------------------
local function method(class, name, f)
	Instances.methods[class] = Instances.methods[class] or {}
	Instances.methods[class][name] = f
end
Instances.method = method

local function descend(st, realm, out)
	for _, child in childrenFor(st, realm) do
		table.insert(out, child)
		descend(child[1], realm, out)
	end
	return out
end
local function named(st, name, realm)
	for _, child in childrenFor(st, realm) do
		if child[1].props.Name == name then
			return child
		end
	end
	return nil
end
method("Instance", "GetChildren", function(self)
	return table.clone(childrenFor(self[1], Core.current))
end)
method("Instance", "GetDescendants", function(self)
	return descend(self[1], Core.current, {})
end)
method("Instance", "FindFirstChild", function(self, name, recursive)
	if type(name) ~= "string" then
		error(`Argument 1 missing or nil (FindFirstChild needs a name, got {typeofR(name)})`, 2)
	end
	local found = named(self[1], name, Core.current)
	if not found and recursive then
		for _, d in descend(self[1], Core.current, {}) do
			if d[1].props.Name == name then
				return d
			end
		end
	end
	return found
end)
method("Instance", "FindFirstChildOfClass", function(self, class)
	for _, child in childrenFor(self[1], Core.current) do
		if child[1].c.name == class then
			return child
		end
	end
	return nil
end)
method("Instance", "FindFirstChildWhichIsA", function(self, class, recursive)
	for _, child in if recursive then descend(self[1], Core.current, {}) else childrenFor(self[1], Core.current) do
		if child[1].c.isA[class] then
			return child
		end
	end
	return nil
end)
method("Instance", "FindFirstDescendant", function(self, name)
	return self:FindFirstChild(name, true)
end)
method("Instance", "FindFirstAncestor", function(self, name)
	local at = self[1].parent
	while at and at[1].props.Name ~= name do
		at = at[1].parent
	end
	return at
end)
method("Instance", "FindFirstAncestorOfClass", function(self, class)
	local at = self[1].parent
	while at and at[1].c.name ~= class do
		at = at[1].parent
	end
	return at
end)
method("Instance", "FindFirstAncestorWhichIsA", function(self, class)
	local at = self[1].parent
	while at and not at[1].c.isA[class] do
		at = at[1].parent
	end
	return at
end)
method("Instance", "WaitForChild", function(self, name, timeout)
	if type(name) ~= "string" then
		error("Argument 1 missing or nil", 2)
	end
	local deadline = Core.clock + (timeout or 5)
	local warned = false
	while true do
		local found = named(self[1], name, Core.current)
		if found then
			return found
		end
		if Core.clock >= deadline then
			if timeout then
				return nil
			elseif not warned then
				warned = true
				table.insert(Core.warnings, `Infinite yield possible on '{fullName(self)}:WaitForChild("{name}")'`)
			end
		end
		Core.task.wait(1 / 60)
	end
end)
method("Instance", "IsA", function(self, class)
	if type(class) ~= "string" then
		error("Argument 1 missing or nil", 2)
	end
	if not db:GetClass(class) then
		table.insert(Core.errors, `IsA("{class}"): there is no such class`)
	end
	return self[1].c.isA[class] == true
end)
method("Instance", "IsDescendantOf", function(self, other)
	local at = self[1].parent
	while at and at ~= other do
		at = at[1].parent
	end
	return at ~= nil
end)
method("Instance", "IsAncestorOf", function(self, other)
	return other:IsDescendantOf(self)
end)
method("Instance", "GetFullName", fullName)
method("Instance", "GetDebugId", function(self)
	return `0_{self[1].id}`
end)
method("Instance", "GetActor", function()
	return nil
end)
method("Instance", "ClearAllChildren", function(self)
	for _, child in self:GetChildren() do
		child:Destroy()
	end
end)
method("Instance", "Destroy", destroy)
method("Instance", "Remove", function(self)
	self.Parent = nil
end)
method("Instance", "GetPropertyChangedSignal", function(self, name)
	local st = self[1]
	if not st.c.props[name] and name ~= "Parent" then
		error(`{tostring(name)} is not a valid property name.`, 2)
	end
	st.changed = st.changed or {}
	if not st.changed[name] then
		st.changed[name] = newSignal(`{st.c.name}.{name} changed`)
		st.changed[name].closed = st.destroyed == true
	end
	return st.changed[name]
end)

-- attributes
local ATTRIBUTE_TYPES = {}
for _, kind in
	{
		"string",
		"boolean",
		"number",
		"UDim",
		"UDim2",
		"BrickColor",
		"Color3",
		"Vector2",
		"Vector3",
		"CFrame",
		"NumberSequence",
		"ColorSequence",
		"NumberRange",
		"Rect",
		"Font",
		"EnumItem",
		"nil",
	}
do
	ATTRIBUTE_TYPES[kind] = true
end
method("Instance", "GetAttribute", function(self, name)
	local st = self[1]
	local mine = st.over and st.over[Core.current]
	if mine then
		local v = mine.attributes[name]
		if v ~= nil then
			return if v == NIL then nil else v
		end
	end
	return st.attributes[name]
end)
method("Instance", "GetAttributes", function(self)
	local all = table.clone(self[1].attributes)
	local mine = self[1].over and self[1].over[Core.current]
	for name, v in if mine then mine.attributes else {} do
		all[name] = if v == NIL then nil else v
	end
	return all
end)
method("Instance", "SetAttribute", function(self, name, value)
	local st = self[1]
	if type(name) ~= "string" or #name == 0 or #name > 100 or name:find("[^%w_%.%-/]") or name:sub(1, 3) == "RBX" then
		error(`"{tostring(name)}" is not a valid attribute name`, 2)
	end
	if not ATTRIBUTE_TYPES[typeofR(value)] then
		error(`{typeofR(value)} is not a supported attribute type`, 2)
	end
	if M.broken(value) then
		table.insert(Core.errors, `attribute {name} on {fullName(self)} was set to NaN`)
	end
	local old = self:GetAttribute(name)
	local realm = Core.current
	if realm.isServer or st.realm == realm then
		st.attributes[name] = value
		for _, mine in st.over or {} do
			mine.attributes[name] = nil
		end
		realm = nil
		Instances.attributeWrites += 1
	else
		overlay(st, realm).attributes[name] = if value == nil then NIL else value
	end
	if old ~= value then
		local signal = st.attributeChanged and st.attributeChanged[name]
		if signal then
			fire(signal, realm)
		end
		if st.signals.AttributeChanged then
			fire(st.signals.AttributeChanged, realm, name)
		end
	end
end)
Instances.attributeWrites = 0
method("Instance", "GetAttributeChangedSignal", function(self, name)
	local st = self[1]
	st.attributeChanged = st.attributeChanged or {}
	if not st.attributeChanged[name] then
		st.attributeChanged[name] = newSignal(`attribute {name} changed`)
		st.attributeChanged[name].closed = st.destroyed == true
	end
	return st.attributeChanged[name]
end)

-- cloning: a client's copy has what the client sees
local function copyOf(self, map, realm)
	local st = self[1]
	if view(st, "Archivable", realm) == false then
		return nil
	end
	local copy = make(st.c.name)
	local mine = copy[1]
	map[self] = copy
	for key, value in st.props do
		mine.props[key] = value
	end
	local over = st.over and st.over[realm]
	if over then
		for key, value in over.props do
			mine.props[key] = if value == NIL then nil else value
		end
		for key, value in over.attributes do
			mine.attributes[key] = if value == NIL then nil else value
		end
	end
	for key, value in st.attributes do
		if mine.attributes[key] == nil then
			mine.attributes[key] = value
		end
	end
	if st.tags then
		mine.tags = table.clone(st.tags)
	end
	if Instances.onCopy then
		Instances.onCopy(st, mine, realm)
	end
	for _, child in childrenFor(st, realm) do
		local below = copyOf(child, map, realm)
		if below then
			below[1].parent = copy
			table.insert(mine.children, below)
		end
	end
	return copy
end
method("Instance", "Clone", function(self)
	local map = {}
	local copy = copyOf(self, map, Core.current)
	for _, new in map do
		local props = new[1].props
		for key, value in props do
			if map[value] then
				props[key] = map[value]
			end
		end
		local ready = Instances.onClone[new[1].c.name]
		if ready then
			ready(new, new[1])
		end
	end
	return copy
end)
Instances.onClone = {} :: { [string]: any }

Instances.NIL = NIL
return Instances
