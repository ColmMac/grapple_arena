--[[
	DataStores: JSON-like copies, the limits Roblox checks, and failures on demand.
	DataStore.fail(n)          the next n requests fail
	DataStore.failing = true   all of them fail until it is set back
]]
local Core = require("./core")
local Data = require("./datatypes")
local Instances = require("./instance")
local method = Instances.method

local DataStore = { stores = {} :: { [string]: any }, failures = 0, failing = false, delay = 0.08, requests = {} :: { any } }
function DataStore.fail(n: number)
	DataStore.failures = n
end

local function deep(value)
	if type(value) == "table" then
		local out = {}
		for k, v in value do
			out[k] = deep(v)
		end
		return out
	end
	return value
end
DataStore.copy = deep
-- What Roblox refuses to store
local function check(value, path)
	local kind = Data.typeof(value)
	if kind == "table" then
		local numbered, named, most = 0, 0, 0
		for k, v in value do
			if type(k) == "number" then
				numbered += 1
				most = math.max(most, k)
			elseif type(k) == "string" then
				named += 1
				if not utf8.len(k) then
					error(`104: Cannot store Dictionary in data store: key at {path} is not UTF-8`, 0)
				end
			else
				error(`104: Cannot store Dictionary in data store at {path}`, 0)
			end
			check(v, `{path}.{tostring(k)}`)
		end
		if numbered > 0 and (named > 0 or most ~= numbered) then
			error(`104: Cannot store a mixed or sparse table in data store at {path}`, 0)
		end
	elseif kind == "number" then
		if value ~= value or value == math.huge or value == -math.huge then
			error(`104: Cannot store {value} in data store at {path}`, 0)
		end
	elseif kind == "string" then
		if not utf8.len(value) then
			error(`104: Cannot store a string that is not UTF-8 at {path}`, 0)
		end
	elseif kind ~= "boolean" and kind ~= "nil" then
		error(`104: Cannot store {kind} in data store at {path}. Data stores can only accept valid UTF-8 characters.`, 0)
	end
end

local function request(kind, name, key)
	if type(key) ~= "string" then
		error(`invalid argument #1 to '{kind}' (string expected, got {type(key)})`, 3)
	elseif #key == 0 or #key > 50 then
		error("105: Key name exceeds the 50 character limit, or is empty.", 3)
	end
	table.insert(DataStore.requests, { t = Core.clock, kind = kind, store = name, key = key })
	Core.task.wait(DataStore.delay)
	if DataStore.failing or DataStore.failures > 0 then
		DataStore.failures = math.max(0, DataStore.failures - 1)
		error("502: API Services rejected request with error. HTTP 500 (Internal Server Error)", 3)
	end
end
local function open(name, scope, ordered)
	local full = `{name}/{scope or "global"}`
	DataStore.stores[full] = DataStore.stores[full] or {}
	local data = DataStore.stores[full]
	local store = {}
	local function info(entry)
		return {
			Version = tostring(entry.version),
			CreatedTime = entry.created,
			UpdatedTime = entry.updated,
			GetUserIds = function()
				return entry.userIds or {}
			end,
			GetMetadata = function()
				return entry.metadata or {}
			end,
		}
	end
	local function write(key, value, userIds, options)
		check(value, key)
		if ordered and (type(value) ~= "number" or value % 1 ~= 0) then
			error("103: OrderedDataStore values must be integers", 0)
		end
		local now = math.floor((Data.epoch + Core.clock) * 1000)
		local old = data[key]
		data[key] = {
			value = deep(value),
			version = (old and old.version or 0) + 1,
			created = old and old.created or now,
			updated = now,
			userIds = userIds,
			metadata = options,
		}
		return tostring(data[key].version)
	end
	function store:GetAsync(key)
		request("GetAsync", full, key)
		local entry = data[key]
		if not entry or entry.value == nil then
			return nil
		end
		return deep(entry.value), info(entry)
	end
	function store:SetAsync(key, value, userIds)
		request("SetAsync", full, key)
		return write(key, value, userIds)
	end
	function store:UpdateAsync(key, change)
		request("UpdateAsync", full, key)
		local entry = data[key]
		local value, userIds, metadata = change(entry and deep(entry.value), entry and info(entry))
		if value == nil then
			return nil
		end
		write(key, value, userIds, metadata)
		return deep(value), info(data[key])
	end
	function store:RemoveAsync(key)
		request("RemoveAsync", full, key)
		local entry = data[key]
		data[key] = nil
		return entry and deep(entry.value)
	end
	function store:IncrementAsync(key, by)
		request("IncrementAsync", full, key)
		local value = (data[key] and data[key].value or 0) + (by or 1)
		write(key, value)
		return value
	end
	function store:GetSortedAsync(ascending, size)
		request("GetSortedAsync", full, "page")
		local list = {}
		for key, entry in data do
			table.insert(list, { key = key, value = entry.value })
		end
		table.sort(list, function(a, b)
			if a.value == b.value then
				return a.key < b.key
			end
			return if ascending then a.value < b.value else a.value > b.value
		end)
		local page = table.move(list, 1, math.min(size, #list), 1, {})
		return {
			IsFinished = true,
			GetCurrentPage = function()
				return page
			end,
			AdvanceToNextPageAsync = function() end,
		}
	end
	return store
end
method("DataStoreService", "GetDataStore", function(_, name, scope)
	assert(type(name) == "string" and #name > 0 and #name <= 50, "DataStore name is empty or too long")
	return open(name, scope)
end)
method("DataStoreService", "GetOrderedDataStore", function(_, name, scope)
	return open(name, scope or "ordered", true)
end)
method("DataStoreService", "GetGlobalDataStore", function()
	return open("global")
end)
method("DataStoreService", "GetRequestBudgetForRequestType", function()
	return 60 + 10 * 4
end)
return DataStore
