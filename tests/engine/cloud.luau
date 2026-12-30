--[[
	What servers share and how players travel between them: MemoryStoreService and TeleportService.
	Cloud.maps[name]           what is in a map: key -> { value, order, untilTime }. Tests write here to play another server.
	Cloud.travels              every TeleportAsync: { players, code, data }
	Cloud.failTravel = n       the next n teleports fail
	Cloud.failing = true       every MemoryStore request fails
]]
local Core = require("./core")
local Instances = require("./instance")
local copy = require("./datastore").copy
local method = Instances.method

local Cloud = { maps = {} :: { [string]: any }, travels = {} :: { any }, reserved = 0, failTravel = 0, failing = false, requests = 0 }

local function request()
	Cloud.requests += 1
	Core.task.wait(0.05)
	if Cloud.failing then
		error("InternalError: MemoryStore is not available", 0)
	end
end
function Cloud.map(name: string)
	Cloud.maps[name] = Cloud.maps[name] or {}
	return Cloud.maps[name]
end
local function live(data, key)
	local entry = data[key]
	if entry and entry.untilTime <= Core.clock then
		data[key] = nil
		return nil
	end
	return entry
end
local function open(name: string, sorted: boolean)
	local data = Cloud.map(name)
	local map = {}
	function map:GetAsync(key)
		assert(type(key) == "string", "key must be a string")
		request()
		local entry = live(data, key)
		return entry and copy(entry.value), entry and entry.order
	end
	function map:SetAsync(key, value, seconds, order)
		assert(type(key) == "string" and type(seconds) == "number", "bad arguments")
		request()
		data[key] = { value = copy(value), order = order, untilTime = Core.clock + seconds }
	end
	function map:UpdateAsync(key, change, seconds)
		assert(type(key) == "string" and type(seconds) == "number", "bad arguments")
		request()
		local entry = live(data, key)
		local value, order = change(entry and copy(entry.value), entry and entry.order)
		if value == nil then
			return nil
		end
		data[key] = { value = copy(value), order = order, untilTime = Core.clock + seconds }
		return copy(value), order
	end
	function map:RemoveAsync(key)
		request()
		data[key] = nil
	end
	if sorted then
		function map:GetRangeAsync(_direction, count)
			assert(count <= 200, "at most 200")
			request()
			local list = {}
			for key in table.clone(data) do
				local entry = live(data, key)
				if entry then
					table.insert(list, { key = key, value = copy(entry.value), sortKey = entry.order })
				end
			end
			table.sort(list, function(a, b)
				local x, y = a.sortKey or math.huge, b.sortKey or math.huge
				return if x == y then a.key < b.key else x < y
			end)
			return table.move(list, 1, math.min(count, #list), 1, {})
		end
	end
	return map
end
method("MemoryStoreService", "GetSortedMap", function(_, name)
	return open(name, true)
end)
method("MemoryStoreService", "GetHashMap", function(_, name)
	return open(name, false)
end)

method("TeleportService", "ReserveServer", function()
	Core.task.wait(0.1)
	Cloud.reserved += 1
	return `code{Cloud.reserved}`, `server{Cloud.reserved}`
end)
method("TeleportOptions", "SetTeleportData", function(self, data)
	self[1].teleportData = copy(data)
end)
method("TeleportService", "TeleportAsync", function(_, place, players, options)
	assert(type(place) == "number" and #players > 0, "bad arguments")
	Core.task.wait(0.1)
	if Cloud.failTravel > 0 then
		Cloud.failTravel -= 1
		error("HTTP 429 (Too Many Requests)", 0)
	end
	table.insert(Cloud.travels, {
		players = table.clone(players),
		code = options and options.ReservedServerAccessCode,
		data = options and options[1].teleportData,
	})
end)
return Cloud
