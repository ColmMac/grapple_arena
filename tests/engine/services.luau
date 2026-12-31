--!native
--!optimize 2
-- The services this game talks to. A method that is missing here fails with "is not a valid member", so nothing is
-- quietly ignored; add it when the game starts to use it.
local roblox = require("@lune/roblox") :: any
local serde = require("@lune/serde") :: any
local Core = require("./core")
local Data = require("./datatypes")
local Instances = require("./instance")
local M = require("./math")
local Net = require("./net")
local Physics = require("./physics")
local Rig = require("./rig")

local method, make, view, put, fire, eventOf = Instances.method, Instances.make, Instances.view, Instances.put, Core.fire, Instances.eventOf
local getters, setters, after = Instances.getters, Instances.setters, Instances.after
local SERVER, E = Core.SERVER, Data.Enum
local V, V2, CF = M.Vector3.new, roblox.Vector2.new, M.CFrame

local Services = {
	studio = true, -- RunService:IsStudio()
	stores = require("./datastore"),
	cloud = require("./cloud"),
	sounds = {} :: { any }, -- every Sound:Play: { t, realm, name, id }
	emitted = 0, -- particles asked for with Emit
	coreCalls = {} :: { any },
}

-- the tree of services -----------------------------------------------------------------------------------
local game = make("DataModel", "Game", SERVER)
game[1].place = "game"
game[1].props.JobId = "00000000-test-job"
game[1].props.PlaceId, game[1].props.GameId = 1, 1
Services.game = game
local made: { [string]: any } = {}
local function service(name: string)
	local found = made[name]
	if not found then
		local info = Data.db:GetClass(name)
		if not info then
			error(`'{name}' is not a valid Service name`, 2)
		end
		found = make(name, name, SERVER)
		made[name] = found
		found[1].parent = game
		found[1].place = if name == "Workspace" then "world" else "game"
		table.insert(game[1].children, found)
	end
	return found
end
Services.service = service
Services.made = made
method("ServiceProvider", "GetService", function(_, name)
	return service(name)
end)
method("ServiceProvider", "FindService", function(_, name)
	return made[name]
end)
Services.closing = {} :: { any }
method("DataModel", "BindToClose", function(_, f)
	assert(type(f) == "function", "BindToClose needs a function")
	table.insert(Services.closing, f)
end)
method("DataModel", "IsLoaded", function()
	return true
end)
local workspace = service("Workspace")
Physics.workspace = workspace
local terrain = make("Terrain", "Terrain", SERVER)
terrain[1].parent, terrain[1].place = workspace, "world"
table.insert(workspace[1].children, terrain)
workspace[1].props.Terrain = terrain
method("Workspace", "GetServerTimeNow", function()
	return Data.epoch + Core.clock
end)
method("Workspace", "GetRealPhysicsFPS", function()
	return 60
end)
getters.Workspace = {
	DistributedGameTime = function()
		return Core.clock
	end,
	CurrentCamera = function()
		return Core.current.camera
	end,
}
setters.Workspace = {
	CurrentCamera = function(_, _, value)
		if value then
			Core.current.camera = value
		end
	end,
}

-- players ----------------------------------------------------------------------------------------------------
local Players = service("Players")
Net.players = Players
getters.Players = {
	LocalPlayer = function()
		return Core.current.player
	end,
	NumPlayers = function(_, st)
		return #st.children
	end,
	MaxPlayers = function(_, st)
		return st.props.MaxPlayers or 10
	end,
}
method("Players", "GetPlayers", function(self)
	return table.clone(self[1].children)
end)
method("Players", "GetPlayerByUserId", function(self, id)
	for _, player in self[1].children do
		if player[1].props.UserId == id then
			return player
		end
	end
	return nil
end)
method("Players", "GetPlayerFromCharacter", function(self, model)
	for _, player in self[1].children do
		if model ~= nil and player[1].props.Character == model then
			return player
		end
	end
	return nil
end)
Physics.playerOf = function(model)
	return Players:GetPlayerFromCharacter(model)
end
Services.rigDelay = 0.05
Services.rigFails = false
local function rigYield()
	if coroutine.isyieldable() and Services.rigDelay > 0 then
		Core.task.wait(Services.rigDelay)
	end
	if Services.rigFails then
		error("HTTP 500 (injected): the avatar could not be loaded", 0)
	end
end
for _, name in { "CreateHumanoidModelFromDescription", "CreateHumanoidModelFromDescriptionAsync" } do
	method("Players", name, function(_, description, rigType)
		if not Instances.isInstance(description) or description[1].c.name ~= "HumanoidDescription" then
			error(`{name} needs a HumanoidDescription`, 2)
		end
		assert(rigType and rigType.Name == "R15", "the engine only builds R15")
		rigYield()
		local rig = Rig.build("Model")
		return if Services.dress then Services.dress(rig) else rig
	end)
end
for _, name in { "GetHumanoidDescriptionFromUserId", "GetHumanoidDescriptionFromUserIdAsync" } do
	method("Players", name, function(_, id)
		assert(type(id) == "number" and id > 0, "GetHumanoidDescriptionFromUserId needs a user id")
		rigYield()
		return make("HumanoidDescription")
	end)
end
for _, name in { "CreateHumanoidModelFromUserId", "CreateHumanoidModelFromUserIdAsync" } do
	method("Players", name, function(_, id)
		assert(type(id) == "number" and id > 0, "CreateHumanoidModelFromUserId needs a user id")
		rigYield()
		return Rig.build("Model")
	end)
end
method("Players", "GetUserThumbnailAsync", function(_, id)
	Core.task.wait(0.05)
	return `rbxthumb://type=AvatarHeadShot&id={id}&w=150&h=150`, true
end)
method("Players", "GetNameFromUserIdAsync", function(_, id)
	Core.task.wait(0.05)
	return `User{id}`
end)

setters.Player = {
	Character = function(self, st, value)
		local old = st.props.Character
		if old == value then
			return
		end
		if old and not old[1].destroyed and eventOf(st, "CharacterRemoving") then
			fire(eventOf(st, "CharacterRemoving"), nil, old)
		end
		put(self, st, "Character", value, true)
		Physics.settle()
		local ch = value and Physics.characters[value]
		if ch and not ch.ownerSet then
			ch.owner, ch.player = st.client or SERVER, self
		end
		if value then
			fire(eventOf(st, "CharacterAdded"), nil, value)
		end
	end,
}
local function loadCharacter(self)
	if not Core.current.isServer then
		error("LoadCharacter can only be called by the backend server", 3)
	end
	local st = self[1]
	if st.left or not st.parent then
		error("LoadCharacter: the player has left", 3)
	end
	rigYield()
	if st.left then
		return
	end
	local old = st.props.Character
	if old then
		self.Character = nil
		old:Destroy()
	end
	local model = Rig.build(st.props.Name)
	local starter = service("StarterPlayer")
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	humanoid.DisplayName = st.props.DisplayName
	humanoid.WalkSpeed = starter.CharacterWalkSpeed
	humanoid.JumpHeight = starter.CharacterJumpHeight
	humanoid.JumpPower = starter.CharacterJumpPower
	humanoid.UseJumpPower = starter.CharacterUseJumpPower
	humanoid.MaxSlopeAngle = starter.CharacterMaxSlopeAngle
	humanoid.AutoJumpEnabled = starter.AutoJumpEnabled
	make("LocalScript", "Animate", SERVER).Parent = model
	local scripts = starter:FindFirstChildOfClass("StarterCharacterScripts")
	for _, each in if scripts then scripts:GetChildren() else {} do
		each:Clone().Parent = model
	end
	-- the character appears at a SpawnLocation, or here if there is none
	model:PivotTo(CF.new(Services.defaultSpawn or V(0, 104, 0)))
	model.Parent = workspace
	self.Character = model
	fire(eventOf(st, "CharacterAppearanceLoaded"), nil, model)
end
method("Player", "LoadCharacter", loadCharacter)
method("Player", "LoadCharacterAsync", loadCharacter)
method("Player", "LoadCharacterWithHumanoidDescription", loadCharacter)
method("Player", "LoadCharacterWithHumanoidDescriptionAsync", loadCharacter)
method("Player", "GetNetworkPing", function(self)
	return self[1].client.ping or 0
end)
method("Player", "Kick", function(self, message)
	table.insert(Services.coreCalls, { "Kick", self[1].props.Name, message })
	Services.leave(self)
end)
Services.leave = nil :: any
method("Player", "HasAppearanceLoaded", function()
	return true
end)
method("Player", "ClearCharacterAppearance", function() end)
method("Player", "GetJoinData", function(self)
	return { TeleportData = self[1].teleportData }
end)
method("Player", "DistanceFromCharacter", function(self, p)
	local c = self.Character
	return if c and c.PrimaryPart then (c.PrimaryPart.Position - p).Magnitude else 0
end)
method("Player", "Move", function(self, direction, relative)
	local c = self.Character
	local humanoid = c and c:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid:Move(direction, relative)
	end
end)
for _, name in { "GetRankInGroup", "GetRankInGroupAsync" } do
	method("Player", name, function()
		return 0
	end)
end
for _, name in { "IsFriendsWith", "IsFriendsWithAsync", "IsInGroup", "IsInGroupAsync" } do
	method("Player", name, function()
		return false
	end)
end
method("Player", "GetMouse", function()
	return Core.current.mouse
end)
method("Player", "RequestStreamAroundAsync", function() end)

-- humanoids
local function track(self, animation)
	local new = make("AnimationTrack", if animation then animation.Name else "Animation")
	new[1].props.Animation = animation
	new[1].props.Length = 1
	self[1].tracks = self[1].tracks or {}
	table.insert(self[1].tracks, new)
	return new
end
method("Animator", "LoadAnimation", track)
method("Humanoid", "LoadAnimation", track)
for _, class in { "Animator", "Humanoid" } do
	method(class, "GetPlayingAnimationTracks", function(self)
		local out = {}
		for _, each in self[1].tracks or {} do
			if each[1].props.IsPlaying then
				table.insert(out, each)
			end
		end
		return out
	end)
end
method("Animator", "StepAnimations", function() end)
method("AnimationTrack", "Play", function(self, _, _, speed)
	self[1].props.IsPlaying = true
	self[1].props.Speed = speed or 1
end)
method("AnimationTrack", "Stop", function(self)
	if self[1].props.IsPlaying then
		self[1].props.IsPlaying = false
		fire(eventOf(self[1], "Stopped"), nil)
	end
end)
method("AnimationTrack", "AdjustSpeed", function(self, speed)
	self[1].props.Speed = speed
end)
method("AnimationTrack", "AdjustWeight", function() end)
method("AnimationTrack", "GetMarkerReachedSignal", function(self, name)
	return eventOf(self[1], "Marker" .. name)
end)
method("AnimationTrack", "GetTimeOfKeyframe", function()
	return 0
end)
method("Humanoid", "GetAppliedDescription", function()
	return make("HumanoidDescription")
end)
for _, name in { "ApplyDescription", "ApplyDescriptionAsync", "ApplyDescriptionReset", "ApplyDescriptionResetAsync" } do
	method("Humanoid", name, function(_, description)
		assert(Instances.isInstance(description) and description[1].c.name == "HumanoidDescription", `{name} needs a HumanoidDescription`)
	end)
end
method("HumanoidDescription", "SetAccessories", function() end)
method("HumanoidDescription", "GetAccessories", function()
	return {}
end)
method("HumanoidDescription", "SetEmotes", function() end)
method("Humanoid", "GetAccessories", function(self)
	local out = {}
	for _, child in if self.Parent then self.Parent:GetChildren() else {} do
		if child:IsA("Accoutrement") then
			table.insert(out, child)
		end
	end
	return out
end)
method("Humanoid", "AddAccessory", function(self, accessory)
	accessory.Parent = self.Parent
end)
method("Humanoid", "RemoveAccessories", function(self)
	for _, each in self:GetAccessories() do
		each:Destroy()
	end
end)
method("Humanoid", "UnequipTools", function() end)
method("Humanoid", "BuildRigFromAttachments", function() end)
method("Humanoid", "GetLimb", function(_, part)
	local name = part.Name
	return if name:find("Arm") or name:find("Hand")
		then (if name:find("Left") then E.Limb.LeftArm else E.Limb.RightArm)
		elseif name:find("Leg") or name:find("Foot") then (if name:find("Left") then E.Limb.LeftLeg else E.Limb.RightLeg)
		elseif name == "Head" then E.Limb.Head
		else E.Limb.Torso
end)

-- time and frames ----------------------------------------------------------------------------------------------
local RunService = service("RunService")
method("RunService", "IsServer", function()
	return Core.current.isServer == true
end)
method("RunService", "IsClient", function()
	return not Core.current.isServer
end)
method("RunService", "IsStudio", function()
	return Services.studio
end)
method("RunService", "IsRunning", function()
	return true
end)
method("RunService", "IsRunMode", function()
	return false
end)
method("RunService", "IsEdit", function()
	return false
end)
for _, event in { "RenderStepped", "PreRender", "PreAnimation" } do
	eventOf(RunService[1], event).clientOnly = event ~= "PreAnimation"
end
method("RunService", "BindToRenderStep", function(_, name, priority, f)
	local client = Core.current
	if client.isServer then
		error("BindToRenderStep can only be used from local scripts", 2)
	elseif type(name) ~= "string" or type(priority) ~= "number" or type(f) ~= "function" then
		error("BindToRenderStep(name, priority, function) got something else", 2)
	end
	client.renderSteps = client.renderSteps or {}
	table.insert(client.renderSteps, { name = name, priority = priority, f = f, order = #client.renderSteps })
	table.sort(client.renderSteps, function(a, b)
		return a.priority < b.priority or (a.priority == b.priority and a.order < b.order)
	end)
end)
method("RunService", "UnbindFromRenderStep", function(_, name)
	local steps = Core.current.renderSteps or {}
	for i = #steps, 1, -1 do
		if steps[i].name == name then
			table.remove(steps, i)
		end
	end
end)

-- tweens ---------------------------------------------------------------------------------------------------------
local PI = math.pi
local function bounce(t)
	if t < 1 / 2.75 then
		return 7.5625 * t * t
	elseif t < 2 / 2.75 then
		t -= 1.5 / 2.75
		return 7.5625 * t * t + 0.75
	elseif t < 2.5 / 2.75 then
		t -= 2.25 / 2.75
		return 7.5625 * t * t + 0.9375
	end
	t -= 2.625 / 2.75
	return 7.5625 * t * t + 0.984375
end
local EASE = {
	Linear = function(t)
		return t
	end,
	Sine = function(t)
		return 1 - math.cos(t * PI / 2)
	end,
	Quad = function(t)
		return t * t
	end,
	Cubic = function(t)
		return t ^ 3
	end,
	Quart = function(t)
		return t ^ 4
	end,
	Quint = function(t)
		return t ^ 5
	end,
	Exponential = function(t)
		return if t <= 0 then 0 else 2 ^ (10 * (t - 1))
	end,
	Circular = function(t)
		return 1 - math.sqrt(math.max(0, 1 - t * t))
	end,
	Back = function(t)
		return t * t * (2.70158 * t - 1.70158)
	end,
	Bounce = function(t)
		return 1 - bounce(1 - t)
	end,
	Elastic = function(t)
		return if t <= 0 then 0 elseif t >= 1 then 1 else -(2 ^ (10 * (t - 1))) * math.sin((t - 1.075) * 2 * PI / 0.3)
	end,
}
local function eased(style, direction, t)
	local f = EASE[style.Name]
	if direction.Name == "In" then
		return f(t)
	elseif direction.Name == "Out" then
		return 1 - f(1 - t)
	end
	return if t < 0.5 then f(t * 2) / 2 else 1 - f(2 - t * 2) / 2
end
local function mix(a, b, t)
	local kind = Data.typeof(a)
	if t >= 1 then
		return b
	elseif kind == "number" then
		return a + (b - a) * t
	elseif kind == "Vector3" or kind == "CFrame" or kind == "Color3" or kind == "UDim2" or kind == "Vector2" then
		return a:Lerp(b, math.clamp(t, if kind == "Color3" then 0 else -1e9, if kind == "Color3" then 1 else 1e9))
	elseif kind == "UDim" then
		return roblox.UDim.new(a.Scale + (b.Scale - a.Scale) * t, a.Offset + (b.Offset - a.Offset) * t)
	end
	return if t >= 0.5 then b else a
end
local TWEENABLE = {
	number = true,
	boolean = true,
	Vector3 = true,
	CFrame = true,
	Color3 = true,
	UDim2 = true,
	UDim = true,
	Vector2 = true,
	Rect = true,
	EnumItem = true,
}
local running: { any } = {} -- tweens in progress
Services.tweens = running
local busy: { [any]: { [string]: any } } = setmetatable({}, { __mode = "k" }) :: any -- which tween drives a property now
method("TweenService", "Create", function(_, object, info, goal)
	if not Instances.isInstance(object) then
		error("Unable to cast value to Object", 2)
	elseif Data.typeof(info) ~= "TweenInfo" then
		error("TweenService:Create needs a TweenInfo", 2)
	elseif type(goal) ~= "table" then
		error("TweenService:Create needs a table of goals", 2)
	end
	for key, value in goal do
		if not object[1].c.props[key] then
			error(`TweenService:Create no property named '{tostring(key)}' for object '{object.Name}'`, 2)
		end
		local kind, want = Data.typeof(object[key]), Data.typeof(value)
		if kind ~= want or not TWEENABLE[kind] then
			error(
				`TweenService:Create property named '{key}' cannot be tweened due to type mismatch (property is a '{kind}', but given type is '{want}')`,
				2
			)
		end
	end
	local tween = make("Tween")
	local st = tween[1]
	st.object, st.info, st.goal, st.elapsed = object, info, goal, 0
	st.props.Instance, st.props.TweenInfo = object, info
	return tween
end)
method("TweenService", "GetValue", function(_, t, style, direction)
	return eased(style, direction, math.clamp(t, 0, 1))
end)
local function finish(self, state)
	local st = self[1]
	st.running = false
	st.props.PlaybackState = E.PlaybackState[state]
	local at = table.find(running, self)
	if at then
		table.remove(running, at)
	end
	if st.signals.Completed then
		fire(st.signals.Completed, nil, E.PlaybackState[state])
	end
end
method("TweenBase", "Play", function(self)
	local st = self[1]
	if st.running then
		return
	end
	if not st.start or st.elapsed == 0 then
		st.start = {}
		for key in st.goal do
			st.start[key] = st.object[key]
		end
	end
	st.running, st.by = true, Core.current
	st.props.PlaybackState = E.PlaybackState.Playing
	busy[st.object] = busy[st.object] or {}
	for key in st.goal do
		local other = busy[st.object][key]
		if other and other ~= self and other[1].running then
			finish(other, "Cancelled") -- a newer tween of the same property takes over
		end
		busy[st.object][key] = self
	end
	table.insert(running, self)
end)
method("TweenBase", "Pause", function(self)
	if self[1].running then
		finish(self, "Paused")
	end
end)
method("TweenBase", "Cancel", function(self)
	local st = self[1]
	local was = st.running
	st.elapsed, st.start = 0, nil
	if was then
		finish(self, "Cancelled")
	end
end)
function Services.stepTweens(dt)
	for _, self in table.clone(running) do
		local st = self[1]
		if not st.running then
			continue
		elseif st.object[1].destroyed then
			finish(self, "Cancelled")
			continue
		end
		st.elapsed += dt
		local info = st.info
		local t = st.elapsed - info.DelayTime
		if t < 0 then
			continue
		end
		local length = math.max(info.Time, 1e-6)
		local rounds = (if info.RepeatCount < 0 then math.huge else info.RepeatCount + 1) * (if info.Reverses then 2 else 1)
		local round = math.floor(t / length)
		local done = round >= rounds
		local k = if done then 1 else (t % length) / length
		local back = info.Reverses and (if done then true else round % 2 == 1)
		local value = eased(info.EasingStyle, info.EasingDirection, k)
		local before = Core.enter(st.by)
		for key, goal in st.goal do
			st.object[key] = if back then mix(goal, st.start[key], value) else mix(st.start[key], goal, value)
		end
		if done then
			st.elapsed = 0
			finish(self, "Completed")
		end
		Core.enter(before)
	end
end

-- things that belong to instances ----------------------------------------------------------------------------------
method("Debris", "AddItem", function(_, item, time)
	assert(Instances.isInstance(item), "Debris:AddItem needs an Instance")
	Core.task.delay(time or 10, function()
		item:Destroy()
	end)
end)

local tagged: { [string]: { [any]: boolean } } = {}
local tagSignals: { [string]: any } = {}
local function tagSignal(tag, kind)
	local key = kind .. tag
	tagSignals[key] = tagSignals[key] or Core.newSignal(`tag {tag} {kind}`)
	return tagSignals[key]
end
local function setTag(self, tag, on)
	local st = self[1]
	assert(type(tag) == "string", "a tag is a string")
	st.tags = st.tags or {}
	if (st.tags[tag] == true) == on then
		return
	end
	st.tags[tag] = on or nil
	if st.place then
		tagged[tag] = tagged[tag] or {}
		tagged[tag][self] = on or nil
		fire(tagSignal(tag, if on then "added" else "removed"), st.realm, self)
	end
end
table.insert(Instances.onPlace, function(self, st, place, old)
	if st.tags and (place ~= nil) ~= (old ~= nil) then
		for tag in st.tags do
			tagged[tag] = tagged[tag] or {}
			tagged[tag][self] = if place then true else nil
			fire(tagSignal(tag, if place then "added" else "removed"), st.realm, self)
		end
	end
end)
method("Instance", "AddTag", function(self, tag)
	setTag(self, tag, true)
end)
method("Instance", "RemoveTag", function(self, tag)
	setTag(self, tag, false)
end)
method("Instance", "HasTag", function(self, tag)
	return (self[1].tags or {})[tag] == true
end)
method("Instance", "GetTags", function(self)
	local out = {}
	for tag in self[1].tags or {} do
		table.insert(out, tag)
	end
	table.sort(out)
	return out
end)
method("CollectionService", "AddTag", function(_, self, tag)
	setTag(self, tag, true)
end)
method("CollectionService", "RemoveTag", function(_, self, tag)
	setTag(self, tag, false)
end)
method("CollectionService", "HasTag", function(_, self, tag)
	return self:HasTag(tag)
end)
method("CollectionService", "GetTags", function(_, self)
	return self:GetTags()
end)
method("CollectionService", "GetTagged", function(_, tag)
	local out = {}
	for self in tagged[tag] or {} do
		if self[1].realm == nil or self[1].realm == Core.current then
			table.insert(out, self)
		end
	end
	table.sort(out, function(a, b)
		return a[1].id < b[1].id
	end)
	return out
end)
method("CollectionService", "GetInstanceAddedSignal", function(_, tag)
	return tagSignal(tag, "added")
end)
method("CollectionService", "GetInstanceRemovedSignal", function(_, tag)
	return tagSignal(tag, "removed")
end)

method("PhysicsService", "RegisterCollisionGroup", function(_, name)
	assert(type(name) == "string" and #name > 0, "a collision group needs a name")
	Physics.groups[name] = true
end)
method("PhysicsService", "IsCollisionGroupRegistered", function(_, name)
	return Physics.groups[name] == true
end)
method("PhysicsService", "CollisionGroupSetCollidable", function(_, a, b, on)
	if not Physics.groups[a] or not Physics.groups[b] then
		error("Both collision groups must be registered", 2)
	elseif type(on) ~= "boolean" then
		error("CollisionGroupSetCollidable needs a boolean", 2)
	end
	Physics.setTogether(a, b, on)
end)
method("PhysicsService", "CollisionGroupsAreCollidable", function(_, a, b)
	return Physics.together(a, b)
end)
method("PhysicsService", "GetRegisteredCollisionGroups", function()
	local out = {}
	for name in Physics.groups do
		table.insert(out, { name = name })
	end
	return out
end)

-- sound: a sound lasts a second
Services.soundLength = 1
getters.Sound = {
	TimeLength = function()
		return Services.soundLength
	end,
	IsLoaded = function(_, st)
		return (st.props.SoundId or "") ~= ""
	end,
}
local function silence(self, event)
	local st = self[1]
	st.playing = nil
	if st.props.IsPlaying then
		st.props.IsPlaying = false
		if st.signals[event] then
			fire(st.signals[event], nil, st.props.SoundId or "")
		end
	end
end
method("Sound", "Play", function(self)
	local st = self[1]
	table.insert(Services.sounds, { t = Core.clock, realm = Core.current, name = st.props.Name, id = st.props.SoundId or "" })
	st.props.IsPlaying = true
	local token = {}
	st.playing = token
	if st.signals.Played then
		fire(st.signals.Played, nil, st.props.SoundId or "")
	end
	if not st.props.Looped then
		Core.task.delay(Services.soundLength / math.max(st.props.PlaybackSpeed or 1, 0.05), function()
			if st.playing == token and not st.destroyed then
				silence(self, "Ended")
			end
		end)
	end
end)
method("Sound", "Stop", function(self)
	silence(self, "Stopped")
end)
method("Sound", "Pause", function(self)
	silence(self, "Paused")
end)
method("Sound", "Resume", function(self)
	self:Play()
end)
setters.Sound = {
	Playing = function(self, st, value)
		if value and not st.props.IsPlaying then
			self:Play()
		elseif not value then
			self:Stop()
		end
	end,
}
method("SoundService", "PlayLocalSound", function(_, sound)
	sound:Play()
end)
method("SoundService", "SetListener", function() end)
method("SoundService", "GetListener", function()
	return E.ListenerType.Camera, nil
end)

method("ParticleEmitter", "Emit", function(self, count)
	if count ~= nil and type(count) ~= "number" then
		error("ParticleEmitter:Emit needs a number", 2)
	end
	Services.emitted += count or 16
	self[1].emitted = (self[1].emitted or 0) + (count or 16)
end)
method("ParticleEmitter", "Clear", function() end)
method("Trail", "Clear", function() end)
method("Beam", "SetTextureOffset", function() end)
method("Highlight", "GetFullName", Instances.fullName)

-- cameras --------------------------------------------------------------------------------------------------------------
getters.Camera = {
	ViewportSize = function(_, st)
		return st.props.ViewportSize or V2(1280, 720)
	end,
}
local function lens(self)
	local size = self.ViewportSize
	local half = math.tan(math.rad(self.FieldOfView) / 2)
	return size, half * size.X / size.Y, half
end
local function toScreen(self, point)
	local size, wide, high = lens(self)
	local p = self.CFrame:PointToObjectSpace(point)
	local depth = -p.Z
	local k = if math.abs(depth) < 1e-6 then 1e-6 else math.abs(depth)
	local x, y = (p.X / k / wide + 1) / 2 * size.X, (1 - p.Y / k / high) / 2 * size.Y
	return V(x, y, depth), depth > 0 and x >= 0 and y >= 0 and x <= size.X and y <= size.Y
end
method("Camera", "WorldToViewportPoint", toScreen)
method("Camera", "WorldToScreenPoint", toScreen)
local function fromScreen(self, x, y, depth)
	local size, wide, high = lens(self)
	local direction = self.CFrame:VectorToWorldSpace(V((x / size.X * 2 - 1) * wide, (1 - y / size.Y * 2) * high, -1)).Unit
	return { Origin = self.CFrame.Position + direction * (depth or 0), Direction = direction, Unit = nil }
end
method("Camera", "ViewportPointToRay", fromScreen)
method("Camera", "ScreenPointToRay", fromScreen)
method("Camera", "GetRenderCFrame", function(self)
	return self.CFrame
end)

-- input: tests act through Services.input(client, ...) ------------------------------------------------------------------------
local UIS, CAS, GuiService = service("UserInputService"), service("ContextActionService"), service("GuiService")
UIS[1].props.TouchEnabled, UIS[1].props.KeyboardEnabled, UIS[1].props.MouseEnabled = false, true, true
UIS[1].props.GamepadEnabled = false
UIS[1].props.PreferredInput = E.PreferredInput.KeyboardAndMouse
getters.UserInputService = {}
for _, key in { "TouchEnabled", "KeyboardEnabled", "MouseEnabled", "GamepadEnabled", "PreferredInput" } do
	getters.UserInputService[key] = function(_, st)
		local own = Core.current.device
		if own and own[key] ~= nil then
			return own[key]
		end
		return st.props[key]
	end
end
local function held()
	Core.current.held = Core.current.held or {}
	return Core.current.held
end
local function keyName(code)
	return if Data.isEnumItem(code) then code.Name else tostring(code)
end
method("UserInputService", "IsKeyDown", function(_, code)
	return held()[keyName(code)] ~= nil
end)
method("UserInputService", "IsMouseButtonPressed", function(_, button)
	return held()[keyName(button)] ~= nil
end)
method("UserInputService", "IsGamepadButtonDown", function(_, _, button)
	return held()[keyName(button)] ~= nil
end)
method("UserInputService", "GetKeysPressed", function()
	local out = {}
	for _, input in held() do
		if input.UserInputType.Name == "Keyboard" then
			table.insert(out, input)
		end
	end
	return out
end)
method("UserInputService", "GetMouseButtonsPressed", function()
	return {}
end)
method("UserInputService", "GetMouseLocation", function()
	return Core.current.mouseAt or V2(640, 360)
end)
method("UserInputService", "GetMouseDelta", function()
	return Core.current.mouseDelta or V2(0, 0)
end)
method("UserInputService", "GetLastInputType", function()
	return Core.current.lastInput or E.UserInputType.Keyboard
end)
method("UserInputService", "GetConnectedGamepads", function()
	return if Core.current.device and Core.current.device.GamepadEnabled then { E.UserInputType.Gamepad1 } else {}
end)
method("UserInputService", "GetNavigationGamepads", function()
	return {}
end)
method("UserInputService", "GetGamepadConnected", function()
	return Core.current.device ~= nil and Core.current.device.GamepadEnabled == true
end)
method("UserInputService", "GetGamepadState", function()
	return {}
end)
method("UserInputService", "GetSupportedGamepadKeyCodes", function()
	return {}
end)
method("UserInputService", "GetFocusedTextBox", function()
	return Core.current.textBox
end)
method("UserInputService", "GetStringForKeyCode", function(_, code)
	return if #code.Name == 1 then code.Name else ""
end)
method("UserInputService", "GetImageForKeyCode", function()
	return ""
end)
method("UserInputService", "GetPlatform", function()
	return E.Platform.Windows
end)

local function bind(_, name, f, touch, priority, inputs)
	assert(
		type(name) == "string" and type(f) == "function" and type(touch) == "boolean",
		"BindAction(name, function, touchButton, ...) got something else"
	)
	local client = Core.current
	client.actions = client.actions or {}
	for i = #client.actions, 1, -1 do
		if client.actions[i].name == name then
			table.remove(client.actions, i)
		end
	end
	client.actionOrder = (client.actionOrder or 0) + 1
	table.insert(client.actions, { name = name, f = f, touch = touch, priority = priority, order = client.actionOrder, inputs = inputs })
	table.sort(client.actions, function(a, b)
		return a.priority > b.priority or (a.priority == b.priority and a.order > b.order)
	end)
end
method("ContextActionService", "BindAction", function(self, name, f, touch, ...)
	bind(self, name, f, touch, 2000, { ... })
end)
method("ContextActionService", "BindActionAtPriority", function(self, name, f, touch, priority, ...)
	bind(self, name, f, touch, priority, { ... })
end)
method("ContextActionService", "BindCoreAction", nil)
method("ContextActionService", "UnbindAction", function(_, name)
	local actions = Core.current.actions or {}
	for i = #actions, 1, -1 do
		if actions[i].name == name then
			table.remove(actions, i)
		end
	end
end)
method("ContextActionService", "UnbindAllActions", function()
	Core.current.actions = {}
end)
method("ContextActionService", "GetAllBoundActionInfo", function()
	local out = {}
	for _, action in Core.current.actions or {} do
		out[action.name] = { inputTypes = action.inputs, createTouchButton = action.touch }
	end
	return out
end)
method("ContextActionService", "GetBoundActionInfo", function(_, name)
	return CAS:GetAllBoundActionInfo()[name] or {}
end)
for _, name in { "SetTitle", "SetImage", "SetDescription", "SetPosition" } do
	method("ContextActionService", name, function() end)
end
method("ContextActionService", "GetButton", function()
	return nil
end)

-- kind: "Begin", "Change" or "End"; input: { KeyCode = "W" } or { UserInputType = "MouseButton1" }, ...
function Services.input(client, kind: string, spec: any)
	local before = Core.enter(client)
	local name = spec.KeyCode or spec.UserInputType
	local id = spec.id or name
	client.held = client.held or {}
	local input = client.held[id]
	if not input then
		input = make("InputObject", "InputObject", client)
		input[1].props.KeyCode = E.KeyCode[spec.KeyCode or "Unknown"]
		input[1].props.UserInputType = E.UserInputType[spec.UserInputType or "Keyboard"]
	end
	local props = input[1].props
	props.UserInputState = E.UserInputState[if kind == "Change" and spec.UserInputType == "MouseWheel" then "Change" else kind]
	props.Position = spec.Position or props.Position or M.Vector3.zero
	props.Delta = spec.Delta or M.Vector3.zero
	if kind == "Begin" then
		client.held[id] = input
	elseif kind == "End" then
		client.held[id] = nil
	end
	local typeItem = props.UserInputType
	if client.lastInput ~= typeItem then
		client.lastInput = typeItem
		fire(eventOf(UIS[1], "LastInputTypeChanged"), client, typeItem)
	end
	if spec.UserInputType == "MouseMovement" and spec.Delta then
		client.mouseDelta = V2(spec.Delta.X, spec.Delta.Y)
	end
	local sunk = spec.processed == true
	for _, action in table.clone(client.actions or {}) do
		local match = false
		for _, each in action.inputs do
			local label = keyName(each)
			match = match or label == spec.KeyCode or label == (spec.UserInputType or "Keyboard")
		end
		if match and not sunk then
			local result
			Core.task.spawn(function()
				result = action.f(action.name, props.UserInputState, input)
			end)
			sunk = result == nil or result ~= E.ContextActionResult.Pass
		end
	end
	local event = if kind == "Begin" then "InputBegan" elseif kind == "End" then "InputEnded" else "InputChanged"
	fire(eventOf(UIS[1], event), client, input, sunk)
	if spec.UserInputType == "Touch" then
		fire(
			eventOf(UIS[1], if kind == "Begin" then "TouchStarted" elseif kind == "End" then "TouchEnded" else "TouchMoved"),
			client,
			input,
			sunk
		)
	end
	Core.enter(before)
	return input
end
-- A press on a button of the interface, the way a finger or a mouse does it
function Services.press(client, button)
	local before = Core.enter(client)
	local st = button[1]
	local input = make("InputObject", "InputObject", client)
	input[1].props.UserInputType, input[1].props.KeyCode = E.UserInputType.MouseButton1, E.KeyCode.Unknown
	input[1].props.UserInputState, input[1].props.Position = E.UserInputState.Begin, M.Vector3.zero
	for _, event in { "InputBegan", "MouseButton1Down", "InputEnded", "MouseButton1Up", "MouseButton1Click", "Activated" } do
		if st.signals[event] then
			if event == "InputEnded" then
				input[1].props.UserInputState = E.UserInputState.End
			end
			fire(st.signals[event], client, if event:find("Mouse") then nil else input, if event == "Activated" then 1 else nil)
		end
	end
	Core.enter(before)
end

method("GuiService", "GetGuiInset", function()
	return V2(0, 58), V2(0, 0)
end)
GuiService[1].props.TopbarInset = roblox.Rect.new(V2(170, 11), V2(1268, 58))
method("GuiService", "IsTenFootInterface", function()
	return false
end)
method("GuiService", "Select", function() end)
method("GuiService", "GetEmotesMenuOpen", function()
	return false
end)
method("GuiService", "GetScreenResolution", function()
	return V2(1280, 720)
end)
method("HapticService", "IsVibrationSupported", function()
	return false
end)
method("HapticService", "IsMotorSupported", function()
	return false
end)
method("HapticService", "SetMotor", function() end)
method("HapticEffect", "Play", function() end)
method("HapticEffect", "Stop", function() end)
method("HapticEffect", "SetWaveformKeys", function() end)

for _, name in { "SetCore", "SetCoreGuiEnabled", "RegisterSetCore" } do
	method("StarterGui", name, function(_, ...)
		table.insert(Services.coreCalls, { name, ... })
	end)
end
method("StarterGui", "GetCore", function()
	return nil
end)
method("StarterGui", "GetCoreGuiEnabled", function()
	return true
end)

-- interface sizes: scale and offset are worked out, automatic layouts are not
local function screenOf(client)
	return client and client.camera and client.camera.ViewportSize or V2(1280, 720)
end
local function absoluteSize(self): any
	local st = self[1]
	if st.c.isA.LayerCollector then
		if st.c.name == "ScreenGui" then
			return screenOf(st.realm)
		end
		local size = view(st, "Size", Core.current)
		return if size then V2(size.X.Offset, size.Y.Offset) else V2(100, 100)
	end
	local parent = st.parent
	local around = V2(0, 0)
	if parent and (parent[1].c.isA.GuiObject or parent[1].c.isA.LayerCollector) then
		around = absoluteSize(parent)
	end
	local size = view(st, "Size", Core.current)
	return V2(size.X.Scale * around.X + size.X.Offset, size.Y.Scale * around.Y + size.Y.Offset)
end
local function absolutePosition(self): any
	local st = self[1]
	local parent = st.parent
	if st.c.isA.LayerCollector or not parent or not (parent[1].c.isA.GuiObject or parent[1].c.isA.LayerCollector) then
		return V2(0, 0)
	end
	local at, around, own = absolutePosition(parent), absoluteSize(parent), absoluteSize(self)
	local p, anchor = view(st, "Position", Core.current), view(st, "AnchorPoint", Core.current)
	return V2(at.X + p.X.Scale * around.X + p.X.Offset - anchor.X * own.X, at.Y + p.Y.Scale * around.Y + p.Y.Offset - anchor.Y * own.Y)
end
local G = { AbsoluteSize = absoluteSize, AbsolutePosition = absolutePosition }
getters.GuiObject = {
	AbsoluteSize = G.AbsoluteSize,
	AbsolutePosition = G.AbsolutePosition,
	AbsoluteRotation = function(self)
		return self.Rotation
	end,
}
getters.LayerCollector = { AbsoluteSize = G.AbsoluteSize, AbsolutePosition = G.AbsolutePosition }
getters.ScrollingFrame = { AbsoluteCanvasSize = G.AbsoluteSize, AbsoluteWindowSize = G.AbsoluteSize }
local function textSize(text, size, wide)
	local plain = (text:gsub("<[^>]*>", ""))
	local long = #plain * size * 0.5
	local lines = if wide and wide > 0 then math.max(1, math.ceil(long / wide)) else 1
	return V2(if lines > 1 then wide else long, lines * size * 1.2)
end
for _, class in { "TextLabel", "TextButton", "TextBox" } do
	getters[class] = {
		TextBounds = function(self)
			return textSize(self.Text, self.TextSize, if self.TextWrapped then absoluteSize(self).X else nil)
		end,
		TextFits = function()
			return true
		end,
		ContentText = function(self)
			return (self.Text:gsub("<[^>]*>", ""))
		end,
	}
end
method("TextBox", "CaptureFocus", function(self)
	Core.current.textBox = self
	fire(eventOf(self[1], "Focused"), nil)
end)
method("TextBox", "ReleaseFocus", function(self, enter)
	Core.current.textBox = nil
	fire(eventOf(self[1], "FocusLost"), nil, enter == true)
end)
method("TextBox", "IsFocused", function(self)
	return Core.current.textBox == self
end)
for _, name in { "TweenPosition", "TweenSize", "TweenSizeAndPosition" } do
	method("GuiObject", name, nil)
end
method("UIPageLayout", "JumpTo", function() end)
method("ScrollingFrame", "ScrollToTop", function() end)
method("TextService", "GetTextSize", function(_, text, size, _, frame)
	return textSize(text, size, frame.X)
end)
method("TextService", "GetTextBoundsAsync", function(_, params)
	return textSize(params.Text, params.Size, params.Width)
end)
method("TextService", "FilterStringAsync", function(_, text)
	Core.task.wait(0.05)
	return {
		GetNonChatStringForBroadcastAsync = function()
			return text
		end,
		GetNonChatStringForUserAsync = function()
			return text
		end,
	}
end)

-- web and platform services -----------------------------------------------------------------------------------------------
local guid = 0
method("HttpService", "GenerateGUID", function(_, braces)
	guid += 1
	local text = string.format("%08X-0000-4000-8000-%012X", guid * 7919, guid)
	return if braces == false then text else `\{{text}\}`
end)
method("HttpService", "JSONEncode", function(_, value)
	return serde.encode("json", value)
end)
method("HttpService", "JSONDecode", function(_, text)
	return serde.decode("json", text)
end)
Services.owned = {} :: { [string]: boolean } -- "userId:passId" = true
Services.prompts = {} :: { any }
method("MarketplaceService", "UserOwnsGamePassAsync", function(_, userId, id)
	Core.task.wait(0.05)
	return Services.owned[`{userId}:{id}`] == true
end)
for _, name in { "PromptProductPurchase", "PromptGamePassPurchase", "PromptPurchase" } do
	method("MarketplaceService", name, function(_, player, id)
		table.insert(Services.prompts, { name = name, player = player, id = id })
	end)
end
for _, name in { "GetProductInfo", "GetProductInfoAsync" } do
	method("MarketplaceService", name, function(_, id)
		Core.task.wait(0.05)
		return { AssetId = id, Name = `Product {id}`, PriceInRobux = 25, IsForSale = true }
	end)
end
method("PolicyService", "GetPolicyInfoForPlayerAsync", function()
	Core.task.wait(0.05)
	return { ArePaidRandomItemsRestricted = false, AllowedExternalLinkReferences = {}, IsPaidItemTradingAllowed = true }
end)
for _, name in { "LogCustomEvent", "LogEconomyEvent", "LogFunnelStepEvent", "LogOnboardingFunnelStepEvent", "LogProgressionEvent" } do
	method("AnalyticsService", name, function() end)
end
for _, name in { "AwardBadge", "AwardBadgeAsync", "UserHasBadgeAsync" } do
	method("BadgeService", name, function()
		Core.task.wait(0.05)
		return false
	end)
end
method("ContentProvider", "PreloadAsync", function(_, list, callback)
	assert(type(list) == "table", "PreloadAsync needs a list")
	Core.task.wait(0.05)
	for _, item in list do
		if callback then
			callback(tostring(item), E.AssetFetchStatus.Success)
		end
	end
end)
getters.ContentProvider = {
	RequestQueueSize = function()
		return 0
	end,
}
method("LocalizationService", "GetTranslatorForPlayerAsync", function()
	return nil
end)
method("Stats", "GetTotalMemoryUsageMb", function()
	return collectgarbage("count") / 1024
end)
method("Stats", "GetMemoryUsageMbForTag", function()
	return 0
end)
method("LogService", "GetLogHistory", function()
	return {}
end)
method("TextChatService", "DisplayBubble", function() end)
method("TextChannel", "DisplaySystemMessage", function() end)
method("Lighting", "GetMinutesAfterMidnight", function(self)
	return self.ClockTime * 60
end)
method("Lighting", "SetMinutesAfterMidnight", function(self, minutes)
	self.ClockTime = minutes / 60
end)
method("Lighting", "GetSunDirection", function()
	return V(0.4, 0.7, 0.2).Unit
end)
method("Lighting", "GetMoonDirection", function()
	return V(-0.4, -0.7, -0.2).Unit
end)

-- packed data and meshes made at run time -------------------------------------------------------------------------------------
method("EncodingService", "Base64Encode", function(_, data)
	return buffer.fromstring(Services.base64(buffer.tostring(data), true))
end)
method("EncodingService", "Base64Decode", function(_, data)
	return buffer.fromstring(Services.base64(buffer.tostring(data), false))
end)
method("EncodingService", "CompressBuffer", function(_, data, algorithm, _level)
	assert(algorithm and algorithm.Name == "Zstd", "only Zstd exists")
	return buffer.fromstring(serde.compress("zstd", buffer.tostring(data)))
end)
method("EncodingService", "DecompressBuffer", function(_, data, algorithm)
	assert(type(data) == "buffer", "DecompressBuffer needs a buffer")
	assert(algorithm and algorithm.Name == "Zstd", "only Zstd exists")
	return buffer.fromstring(serde.decompress("zstd", buffer.tostring(data)))
end)
method("EncodingService", "GetDecompressedBufferSize", function(_, data)
	return #serde.decompress("zstd", buffer.tostring(data))
end)
local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
function Services.base64(text: string, encode: boolean): string
	if encode then
		local out = {}
		for i = 1, #text, 3 do
			local a, b, c = text:byte(i, i + 2)
			local n = a * 65536 + (b or 0) * 256 + (c or 0)
			for j = 3, 0, -1 do
				local at = bit32.extract(n, j * 6, 6) + 1
				table.insert(out, if (j == 1 and not b) or (j == 0 and not c) then "=" else ALPHABET:sub(at, at))
			end
		end
		return table.concat(out)
	end
	local values = {}
	for i = 1, 64 do
		values[ALPHABET:byte(i)] = i - 1
	end
	local size = 0
	local out = buffer.create(#text)
	local n, bits = 0, 0
	for i = 1, #text do
		local value = values[text:byte(i)]
		if value then
			n = n * 64 + value
			bits += 6
			if bits >= 8 then
				bits -= 8
				buffer.writeu8(out, size, bit32.band(n // 2 ^ bits, 255))
				n %= 2 ^ bits
				size += 1
			end
		end
	end
	return buffer.readstring(out, 0, size)
end

Services.meshes = { made = 0, triangles = 0, fail = false }
local function mesh(self)
	if self[1].destroyed then
		error("The EditableMesh was destroyed", 3)
	end
	return self[1].mesh
end
Instances.onMake.EditableMesh = function(_, st)
	st.mesh = { vertices = {}, normals = {}, uvs = {}, colors = {}, faces = {} }
end
method("AssetService", "CreateEditableMesh", function(_, options)
	if Services.meshes.fail then
		error("Failed to create EditableMesh: out of memory budget (injected)", 2)
	end
	assert(options == nil or type(options) == "table", "CreateEditableMesh(options) got something else")
	return make("EditableMesh")
end)
method("EditableMesh", "AddVertex", function(self, p)
	assert(M.isVec(p) and not M.broken(p), "AddVertex needs a Vector3")
	local list = mesh(self).vertices
	assert(#list < 60000, "an EditableMesh holds 60000 vertices at most")
	table.insert(list, p)
	return #list
end)
for _, spec in { { "AddNormal", "normals" }, { "AddUV", "uvs" }, { "AddColor", "colors" } } do
	method("EditableMesh", spec[1], function(self, value)
		local list = mesh(self)[spec[2]]
		table.insert(list, value or false)
		return #list
	end)
end
method("EditableMesh", "AddTriangle", function(self, a, b, c)
	local m = mesh(self)
	assert(m.vertices[a] and m.vertices[b] and m.vertices[c], "AddTriangle: no such vertex")
	assert(#m.faces < 20000, "an EditableMesh holds 20000 triangles at most")
	table.insert(m.faces, { a, b, c })
	return #m.faces
end)
for _, name in { "SetFaceNormals", "SetFaceUVs", "SetFaceColors" } do
	method("EditableMesh", name, function(self, face, ids)
		assert(mesh(self).faces[face], `{name}: no such face`)
		assert(type(ids) == "table" and #ids == 3, `{name} needs three ids`)
	end)
end
for _, name in
	{ "SetPosition", "SetNormal", "SetUV", "SetColor", "SetColorAlpha", "ResetNormal", "RemoveUnused", "Triangulate", "MergeVertices" }
do
	method("EditableMesh", name, function(self)
		mesh(self)
	end)
end
method("EditableMesh", "GetVertices", function(self)
	local out = {}
	for i in mesh(self).vertices do
		out[i] = i
	end
	return out
end)
method("EditableMesh", "GetFaces", function(self)
	local out = {}
	for i in mesh(self).faces do
		out[i] = i
	end
	return out
end)
method("EditableMesh", "GetPosition", function(self, id)
	return mesh(self).vertices[id]
end)
method("EditableMesh", "GetSize", function(self)
	local low, high = V(math.huge, math.huge, math.huge), V(-math.huge, -math.huge, -math.huge)
	for _, p in mesh(self).vertices do
		low, high = low:Min(p), high:Max(p)
	end
	return high - low
end)
for _, name in { "CreateMeshPartAsync", "CreateMeshPart" } do
	method("AssetService", name, function(_, content)
		assert(Data.typeof(content) == "Content", "CreateMeshPartAsync needs a Content")
		if coroutine.isyieldable() then
			Core.task.wait()
		end
		if Services.meshes.fail then
			error("Failed to create MeshPart (injected)", 2)
		end
		local part = make("MeshPart")
		if content.Object then
			local size = content.Object:GetSize()
			part[1].props.Size = V(math.max(size.X, 0.05), math.max(size.Y, 0.05), math.max(size.Z, 0.05))
			part[1].props.MeshSize = size
			Services.meshes.triangles += #mesh(content.Object).faces
		end
		part[1].props.MeshContent = content
		Services.meshes.made += 1
		return part
	end)
end
Instances.onMake.EditableImage = function(_, st)
	st.image = { size = nil, pixels = nil }
end
method("AssetService", "CreateEditableImage", function(_, options)
	if Services.meshes.fail then
		return nil
	end
	local size = options and options.Size or roblox.Vector2.new(512, 512)
	assert(size.X >= 1 and size.X <= 1024 and size.Y >= 1 and size.Y <= 1024, "an EditableImage has at most 1024 x 1024 pixels")
	local image = make("EditableImage")
	image[1].image.size = size
	return image
end)
method("EditableImage", "WritePixelsBuffer", function(self, at, size, pixels)
	assert(buffer.len(pixels) == size.X * size.Y * 4, "WritePixelsBuffer: four bytes for each pixel")
	assert(at.X + size.X <= self[1].image.size.X and at.Y + size.Y <= self[1].image.size.Y, "WritePixelsBuffer: outside of the image")
	self[1].image.pixels = pixels
end)
method("EditableImage", "Destroy", function() end) -- the content made from it lives on
method("AssetService", "CreateDataModelContentAsync", function(_, content)
	Core.task.wait()
	return E.CreateContentResult.Success, content
end)
method("MeshPart", "ApplyMesh", function(self, other)
	self[1].props.MeshContent, self[1].props.MeshSize = other[1].props.MeshContent, other[1].props.MeshSize
end)

-- Lua input actions (the newer input system)
Services.UIS = UIS
Services.RunService = RunService
Services.Players = Players
Services.workspace = workspace
Services.after = after
return Services
