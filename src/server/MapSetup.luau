--!strict
--[[
	Puts the map of this server into Workspace and gives it its light, before anything else looks for either. The big arena with
	the islands is in Workspace from the start; duels and other maps wait in ServerStorage and take its place.
]]
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local MapConfig = require(ReplicatedStorage.Shared.MapConfig)
local Place = require(ReplicatedStorage.Shared.Place)

local MapSetup = {}

-- "Random" becomes one of the maps. Players wait for this (init.client).
function MapSetup.choose()
	local wanted = Workspace:GetAttribute("Map")
	if typeof(wanted) ~= "string" or not MapConfig.Maps[wanted] then
		Workspace:SetAttribute("Map", MapConfig.pick(Random.new():NextNumber()))
	end
end

local function take(name: string)
	local big = Workspace:FindFirstChild("Arena")
	if big then
		big:Destroy()
	end
	local other = ServerStorage:FindFirstChild(name)
	if other then
		other.Name = "Arena"
		other.Parent = Workspace
	end
	local islands = ServerStorage:FindFirstChild("FlagIslands") -- for the big arena only
	if islands then
		islands:Destroy()
	end
end

local function set(target: Instance?, values: { [string]: any }?)
	for property, value in if target and values then values else {} do
		local ok, problem = pcall(function()
			(target :: any)[property] = value
		end)
		if not ok then
			warn(`[Map] {property}: {problem}`)
		end
	end
end

local function light(look: MapConfig.Look)
	set(Lighting, look.Lighting)
	for _, name in { "Atmosphere", "Sky", "Bloom", "Grade", "SunRays" } do
		set(Lighting:FindFirstChild(name), (look :: any)[name])
	end
	local clouds = look.Clouds
	local terrain = Workspace:FindFirstChildOfClass("Terrain")
	if clouds and terrain then
		local made = Instance.new("Clouds")
		set(made, clouds)
		made.Parent = terrain
	end
end

function MapSetup.build()
	local map = Place.map()
	for _, other in MapConfig.Maps do -- this server will never need them
		local spare = if other.model and other ~= map then ServerStorage:FindFirstChild(other.model) else nil
		if spare then
			spare:Destroy()
		end
	end
	if Place.isDuel() then
		take("DuelArena")
		return
	end
	if map.model then
		take(map.model)
	end
	if map.look then
		light(map.look)
	end
end

return MapSetup
