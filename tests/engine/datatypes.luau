--!native
--!optimize 2
-- Enums, parameter objects and the other small Roblox types that scripts touch. Enum items are interned here because
-- scripts use them as table keys, which Lune's own do not support.
local roblox = require("@lune/roblox") :: any
local Core = require("./core")
local M = require("./math")

local db = roblox.getReflectionDatabase()
local Datatypes = { db = db }

-- enums --------------------------------------------------------------------------------------------
local ItemMeta, EnumMeta, EnumsMeta = {}, {}, {}
local enums = {}
ItemMeta.__index = function(self, key)
	if key == "IsA" then
		return function(_, name)
			return self.EnumType.name == name
		end
	end
	error(`{key} is not a valid member of "{tostring(self)}"`, 2)
end
ItemMeta.__tostring = function(self)
	return `Enum.{self.EnumType.name}.{self.Name}`
end
EnumMeta.__tostring = function(self)
	return `Enum.{self.name}`
end
local enumMethods = {
	GetEnumItems = function(self)
		return table.clone(self.list)
	end,
	FromName = function(self, name)
		return self.byName[name]
	end,
	FromValue = function(self, value)
		return self.byValue[value]
	end,
}
EnumMeta.__index = function(self, key)
	local item = rawget(self, "byName")[key]
	if item then
		return item
	end
	if enumMethods[key] then
		return enumMethods[key]
	end
	error(`{tostring(key)} is not a valid member of "Enum.{rawget(self, "name")}"`, 2)
end
-- Items newer than the database that comes with Lune
local NEWER: { [string]: { [string]: number } } = {}
local function enumNamed(name)
	local made = enums[name]
	if made ~= nil then
		return made
	end
	local ok, source = pcall(function()
		return db:GetEnum(name)
	end)
	local items = if ok and source then source.Items else nil
	if not items and not NEWER[name] then
		enums[name] = false
		return false
	end
	made = setmetatable({ name = name, byName = {}, byValue = {}, list = {} }, EnumMeta)
	for _, from in { items or {}, NEWER[name] or {} } do
		for itemName, value in from do
			local item = setmetatable({ Name = itemName, Value = value, EnumType = made }, ItemMeta)
			made.byName[itemName] = item
			table.insert(made.list, item)
		end
	end
	table.sort(made.list, function(a, b)
		return a.Value < b.Value or (a.Value == b.Value and a.Name < b.Name)
	end)
	for _, item in made.list do
		made.byValue[item.Value] = made.byValue[item.Value] or item
	end
	if name == "KeyCode" then
		-- the same item under its old and its new name
		made.byName.Unknown = made.byName.Unknown or made.byName.None
		made.byName.None = made.byName.None or made.byName.Unknown
	end
	enums[name] = made
	return made
end
EnumsMeta.__index = function(_, name)
	local found = enumNamed(name)
	if not found then
		error(`{tostring(name)} is not a valid member of "Enum"`, 2)
	end
	return found
end
Datatypes.Enum = setmetatable({}, EnumsMeta)
Datatypes.enumNamed = enumNamed
function Datatypes.isEnumItem(v)
	return type(v) == "table" and getmetatable(v) == ItemMeta
end
function Datatypes.toLuneEnum(item)
	return roblox.Enum[item.EnumType.name][item.Name]
end

-- Lune value -> the type used here
function Datatypes.fromLune(value)
	local kind = typeof(value)
	if kind == "Vector3" then
		return M.fromLuneVector(value)
	elseif kind == "CFrame" then
		return M.fromLuneCFrame(value)
	elseif kind == "EnumItem" then
		local set = enumNamed(tostring(value.EnumType):match("[^.]+$"))
		return if set then set.byName[value.Name] else nil
	end
	return value
end

-- parameter objects ----------------------------------------------------------------------------------
local function record(typeName, fields, methods)
	local meta = {}
	meta.__index = function(_, key)
		if methods and methods[key] then
			return methods[key]
		end
		error(`{tostring(key)} is not a valid member of {typeName}`, 2)
	end
	meta.__tostring = function()
		return typeName
	end
	meta.typeName = typeName
	return function(values)
		local self = {}
		for key, default in fields do
			self[key] = if values and values[key] ~= nil
				then values[key]
				elseif type(default) == "table" and getmetatable(default) == nil then {}
				else default
		end
		return setmetatable(self, meta)
	end,
		meta
end
local E = Datatypes.Enum
local filterMethods = {
	AddToFilter = function(self, more)
		local list = table.clone(self.FilterDescendantsInstances)
		for _, item in if type(more) == "table" and getmetatable(more) == nil then more else { more } do
			table.insert(list, item)
		end
		self.FilterDescendantsInstances = list
	end,
}
local newRaycastParams = record("RaycastParams", {
	FilterType = E.RaycastFilterType.Exclude,
	FilterDescendantsInstances = {},
	IgnoreWater = false,
	CollisionGroup = "Default",
	RespectCanCollide = false,
	BruteForceAllSlow = false,
}, filterMethods)
local newOverlapParams = record("OverlapParams", {
	FilterType = E.RaycastFilterType.Exclude,
	FilterDescendantsInstances = {},
	MaxParts = 0,
	CollisionGroup = "Default",
	RespectCanCollide = false,
	BruteForceAllSlow = false,
}, filterMethods)
Datatypes.RaycastParams = {
	new = function()
		return newRaycastParams()
	end,
}
Datatypes.OverlapParams = {
	new = function()
		return newOverlapParams()
	end,
}
local newTweenInfo = record("TweenInfo", {
	Time = 1,
	EasingStyle = E.EasingStyle.Quad,
	EasingDirection = E.EasingDirection.Out,
	RepeatCount = 0,
	Reverses = false,
	DelayTime = 0,
})
Datatypes.TweenInfo = {
	new = function(time, style, direction, count, reverses, delay)
		if (time ~= nil and type(time) ~= "number") or (style ~= nil and not Datatypes.isEnumItem(style)) then
			error("invalid argument to TweenInfo.new", 2)
		end
		return newTweenInfo({
			Time = time,
			EasingStyle = style,
			EasingDirection = direction,
			RepeatCount = count,
			Reverses = reverses,
			DelayTime = delay,
		})
	end,
}
Datatypes.raycastResult = record("RaycastResult", { Instance = false, Position = false, Normal = false, Distance = 0, Material = false })

-- the calendar runs on virtual time too, from this moment on
Datatypes.epoch = 1798675200 -- 31 December 2026
local dateMethods = {
	ToIsoDate = function(self)
		return os.date("!%Y-%m-%dT%H:%M:%SZ", self.UnixTimestamp) :: any
	end,
	ToUniversalTime = function(self)
		local d = os.date("!*t", self.UnixTimestamp) :: any
		return { Year = d.year, Month = d.month, Day = d.day, Hour = d.hour, Minute = d.min, Second = d.sec, Millisecond = 0 }
	end,
	FormatUniversalTime = function(self, _format: string)
		return os.date("!%Y-%m-%d", self.UnixTimestamp) :: any
	end,
}
dateMethods.ToLocalTime = dateMethods.ToUniversalTime
dateMethods.FormatLocalTime = dateMethods.FormatUniversalTime
local newDate = record("DateTime", { UnixTimestamp = 0, UnixTimestampMillis = 0 }, dateMethods)
Datatypes.DateTime = {
	now = function()
		local t = Datatypes.epoch + Core.clock
		return newDate({ UnixTimestamp = math.floor(t), UnixTimestampMillis = math.floor(t * 1000) })
	end,
	fromUnixTimestamp = function(t)
		return newDate({ UnixTimestamp = math.floor(t), UnixTimestampMillis = math.floor(t) * 1000 })
	end,
	fromUnixTimestampMillis = function(t)
		return newDate({ UnixTimestamp = math.floor(t / 1000), UnixTimestampMillis = t })
	end,
}

-- Content that holds an object (an EditableMesh) or a uri
local ContentMeta = {}
ContentMeta.__index = ContentMeta
ContentMeta.typeName = "Content"
Datatypes.Content = {
	none = setmetatable({ SourceType = "None" }, ContentMeta),
	fromUri = function(uri)
		return setmetatable({ SourceType = "Uri", Uri = uri }, ContentMeta)
	end,
	fromObject = function(object)
		return setmetatable({ SourceType = "Object", Object = object }, ContentMeta)
	end,
	fromAssetId = function(id)
		return setmetatable({ SourceType = "Uri", Uri = `rbxassetid://{id}` }, ContentMeta)
	end,
}

-- typeof and type as a Roblox script sees them ----------------------------------------------------------
local named = {
	[M.V] = "Vector3",
	[M.C] = "CFrame",
	[ItemMeta] = "EnumItem",
	[EnumMeta] = "Enum",
	[EnumsMeta] = "Enums",
	[Core.Signal] = "RBXScriptSignal",
	[Core.Connection] = "RBXScriptConnection",
	[Core.RandomClass] = "Random",
}
Datatypes.named = named
function Datatypes.typeof(...)
	if select("#", ...) == 0 then
		error("missing argument #1", 2)
	end
	local value = ...
	local kind = typeof(value)
	if kind == "table" then
		local meta = getmetatable(value)
		if meta then
			local name = named[meta]
			if name then
				return name
			elseif type(meta) == "table" and rawget(meta, "typeName") then
				return meta.typeName
			end
		end
	end
	return kind
end
function Datatypes.type(...)
	local kind = Datatypes.typeof(...)
	if kind == "Vector3" then
		return "vector"
	end
	local plain = type((...))
	return if plain == "table" and kind ~= "table" then "userdata" else plain
end
return Datatypes
