--!strict
--[[
	What this screen looks at: the arena while a match is on, and the city (MapConfig.Menu) behind every menu, whichever map is
	being played. If people fight in the city just now, the menu shows that very place. Otherwise it shows a copy of it, far
	away from the arena, that only this device has and that nothing can touch.

	Light, sky and clouds belong to the scene, so they are set here and never by the server.
]]
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ArenaLayout = require(Shared.ArenaLayout) :: any
local ArenaPlaces = require(Shared.Util.ArenaPlaces)
local MapConfig = require(Shared.MapConfig)
local Signal = require(Shared.Util.Signal)
local State = require(script.Parent.Parent.State)

export type Scene = {
	root: Instance,
	map: MapConfig.Map?, -- nil: one that MapConfig does not know
	eye: Vector3, -- where the camera circles
	look: Vector3, -- and what it looks at
	stage: Stage?, -- where the player's own fighter stands behind the home screen
}
export type Stage = { eye: Vector3, look: Vector3 }

local AWAY = Vector3.new(20000, 0, 0) -- too far to be seen from the arena, near enough for exact positions
local STAGE: Stage = MapConfig.Stage
local EFFECTS = { "Atmosphere", "Sky", "Bloom", "Grade", "SunRays" }

local SceneController = {}
SceneController.Changed = Signal.new() -- (scene)

local current: Scene? = nil
local arena: Instance? = nil
local copy: Instance? = nil
local copyIsFinal = false -- made after the server had finished the meshes
local usual: { [string]: { [string]: any } } = {} -- the light of a map without a look of its own, as the project file sets it
local clouds: Clouds? = nil

function SceneController.current(): Scene?
	return current
end

local function vector(list: { number }): Vector3
	return Vector3.new(list[1], list[2], list[3])
end

-- Light -------------------------------------------------------------------------------------------------------------------
local function target(group: string): any
	return if group == "Lighting" then Lighting else Lighting:FindFirstChild(group)
end

local function put(thing: any, values: { [string]: any })
	for property, value in values do
		local ok, problem = pcall(function()
			thing[property] = value
		end)
		if not ok then
			warn(`[Scene] {property}: {problem}`)
		end
	end
end

local function remember()
	for _, map in MapConfig.Maps do
		for _, group in { "Lighting", table.unpack(EFFECTS) } do
			local thing, values = target(group), map.look and (map.look :: any)[group]
			usual[group] = usual[group] or {}
			for property in if thing and values then values else {} do
				usual[group][property] = thing[property]
			end
		end
	end
end

local function light(look: MapConfig.Look?)
	for group, before in usual do
		local thing = target(group)
		if thing then
			put(thing, before)
			put(thing, look and (look :: any)[group] or {})
		end
	end
	if clouds then
		clouds:Destroy()
		clouds = nil
	end
	local terrain = workspace:FindFirstChildOfClass("Terrain")
	if look and look.Clouds and terrain then
		local made = Instance.new("Clouds")
		put(made, look.Clouds)
		made.Parent = terrain
		clouds = made
	end
end

-- The city behind the menus --------------------------------------------------------------------------------------------------
local function meshesReady(): boolean
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	return assets == nil or assets:GetAttribute("MeshesReady") ~= false
end

local function backdrop(): Instance?
	if copy and (copyIsFinal or not meshesReady()) then
		return copy
	end
	local maps = ReplicatedStorage:FindFirstChild("Maps")
	local model = maps and maps:FindFirstChild(MapConfig.Menu)
	if not model or not game:IsLoaded() then -- half a city would be copied
		return copy
	end
	if copy then
		copy:Destroy()
	end
	copyIsFinal = meshesReady()
	local made = model:Clone()
	made.Name = "MenuScene"
	for _, part in made:GetDescendants() do
		if part:IsA("BasePart") then
			part.CanCollide, part.CanQuery, part.CanTouch = false, false, false
			part.CFrame += AWAY
		end
	end
	copy = made
	return made
end

-- Is this player in a match, or on the way back into it? Then the arena is what they should see.
function SceneController.playing(): boolean
	local match = State.get("Match")
	local phase = if match and match.inMatch then match.phase else nil
	return State.get("Fighting") == true or phase == "Countdown" or phase == "Active" or phase == "Ending"
end

local function choose()
	local fight = arena
	local root: Instance? = fight
	local id: string = ArenaLayout.id()
	local offset = Vector3.zero
	if id ~= MapConfig.Menu and not SceneController.playing() then
		local menu = backdrop()
		if menu then
			root, id, offset = menu, MapConfig.Menu, AWAY
		end
	end
	if copy then
		copy.Parent = if root == copy then workspace else nil
	end
	if not root or (current and current.root == root) then
		return
	end
	local view = ArenaLayout.of(id).lobbyCamera
	local scene: Scene = {
		root = root,
		map = MapConfig.Maps[id],
		eye = vector(view.position) + offset,
		look = vector(view.lookAt) + offset,
		stage = if id == MapConfig.Menu then { eye = STAGE.eye + offset, look = STAGE.look + offset } else nil,
	}
	current = scene
	light(if scene.map then scene.map.look else nil)
	SceneController.Changed:Fire(scene)
end

function SceneController.start()
	remember()
	ArenaLayout.watch(function()
		-- the old map has gone back to where the others wait; until the new one is here there is only the menu
		arena = nil
		choose()
	end)
	ArenaPlaces.arena(function(found)
		arena = found
		choose()
	end)
	State.on("Match", choose)
	State.on("Fighting", choose)
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	if assets then
		assets:GetAttributeChangedSignal("MeshesReady"):Connect(choose)
	end
	if not game:IsLoaded() then
		game.Loaded:Once(choose)
	end
end

return SceneController
