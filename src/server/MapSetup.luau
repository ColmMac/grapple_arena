--!strict
--[[
	Which map is in Workspace. The one people fight on is workspace.Arena; the others wait in ReplicatedStorage.Maps, so that
	every client has them already when the vote is over, and so that the menu can show the city at any time. Each carries its id
	in the attribute MapId. How a map is lit is up to each client (SceneController): menu and fight may be in different places.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local ArenaLayout = require(ReplicatedStorage.Shared.ArenaLayout) :: any
local MapConfig = require(ReplicatedStorage.Shared.MapConfig)
local Place = require(ReplicatedStorage.Shared.Place)

local MapSetup = {}

local store: Folder

-- "Vote" becomes, until the first vote, the map of the menu, or on a server for duels any of theirs. Players wait for this
-- (init.client).
function MapSetup.choose()
	local wanted = Workspace:GetAttribute("Map")
	if Place.isDuel() then
		if wanted == "Vote" then
			Workspace:SetAttribute("MapVote", true)
			Workspace:SetAttribute("Map", MapConfig.draw(nil, math.random()))
		end
	elseif typeof(wanted) ~= "string" or not MapConfig.Maps[wanted] then
		Workspace:SetAttribute("MapVote", true)
		Workspace:SetAttribute("Map", MapConfig.Menu)
	end
	ArenaLayout.refresh()
end

local function show(id: string)
	local arena = store:FindFirstChild(id) :: Instance
	arena.Name = "Arena"
	arena.Parent = Workspace
end

function MapSetup.build()
	store = Instance.new("Folder")
	store.Name = "Maps"
	local now = ArenaLayout.id()
	local models: { [string]: Instance? } = { Islands = Workspace:FindFirstChild("Arena") }
	for id, map in MapConfig.Maps do
		if map.model then
			models[id] = ServerStorage:FindFirstChild(map.model)
		end
	end
	local wanted = { [now] = true }
	for _, id in if Place.votes() then Place.choices() else {} do
		wanted[id] = true
	end
	for id in wanted do -- without a model, ArenaService builds it from plain parts
		models[id] = models[id] or Instance.new("Folder")
	end
	for id, model in models :: { [string]: Instance } do
		if wanted[id] or id == MapConfig.Menu then
			model.Name = id
			model:SetAttribute("MapId", id)
			model.Parent = store
		else
			model:Destroy()
		end
	end
	local islands = ServerStorage:FindFirstChild("FlagIslands")
	if islands and not wanted.Islands then
		islands:Destroy()
	end
	show(now)
	store.Parent = ReplicatedStorage
end

-- Every map there is: the one in use first
function MapSetup.all(): { Instance }
	local list = store:GetChildren()
	table.insert(list, 1, Workspace:FindFirstChild("Arena") :: Instance)
	return list
end

-- Puts another map in place. Only ArenaService.change may call this, and only while nobody is in the arena.
function MapSetup.swap(id: string)
	local old = Workspace:FindFirstChild("Arena") :: Instance
	old.Name = old:GetAttribute("MapId") :: string
	old.Parent = store
	show(id)
	Workspace:SetAttribute("Map", id)
end

return MapSetup
