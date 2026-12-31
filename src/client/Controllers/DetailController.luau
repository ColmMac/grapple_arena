--!strict
--[[
	How much of the scene (SceneController) this device draws, as chosen on the Performance page of the settings: shadows, glow, how many
	lamps are lit, and up to where the clutter of a map is shown. Rain, smoke and what moves: MapController.

	Hidden clutter is only not drawn on this screen. It is never something solid, the look of something solid, or a lantern for the
	hook, and it goes only where the hook does not reach, so nobody sees more or less of a fight than the others.
]]
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")

local SceneController = require(script.Parent.SceneController)
local State = require(script.Parent.Parent.State)

local LIGHTS: { [string]: number } = { Few = 8, Some = 20, All = 40 } -- lit at the same time, the nearest ones
local CALM_LIGHTS = 20 -- at most, with Reduced effects
local DISTANCE: { [string]: number } = { Near = 140, Medium = 240, Far = math.huge } -- studs; the hook reaches 75
local CLUTTER = { "Details", "Facades", "Rooftop", "Ground", "Vegetation", "Signs", "Carnival", "HauntedHouse" } -- folders in Static
local SMALL = 16 -- studs along its longest side: whatever is larger is a landmark
local EVERY = 0.4 -- seconds between looks at what is near

local DetailController = {}

local lights: { [PointLight]: BasePart } = {}
local clutter: { [BasePart]: boolean } = {} -- is it hidden?
local solidLooks: { [string]: boolean } = {} -- meshes that are the look of something solid
local links: { RBXScriptConnection } = {}
local due = 0

local function add(thing: Instance)
	if thing:IsA("PointLight") and thing.Parent and thing.Parent:IsA("BasePart") then
		lights[thing] = thing.Parent :: BasePart
	end
end

local function addClutter(thing: Instance)
	-- a placeholder is about to be replaced by its mesh; what throws a shadow was built to be noticed
	if not thing:IsA("BasePart") or thing:GetAttribute("MeshOnly") or thing.CanCollide or thing.CastShadow then
		return
	end
	local mesh = thing:GetAttribute("Mesh")
	if math.max(thing.Size.X, thing.Size.Y, thing.Size.Z) <= SMALL and not (typeof(mesh) == "string" and solidLooks[mesh]) then
		clutter[thing] = false
	end
end

local function hide(part: BasePart, hidden: boolean)
	clutter[part] = hidden
	part.LocalTransparencyModifier = if hidden then 1 else 0
end

local function look(eye: Vector3)
	local near: { { light: PointLight, away: number } } = {}
	for light, part in lights do
		if part.Parent then
			table.insert(near, { light = light, away = (part.Position - eye).Magnitude })
		end
	end
	table.sort(near, function(a, b)
		return a.away < b.away
	end)
	local most = LIGHTS[State.setting("MapLights")] or LIGHTS.All
	if State.setting("ReducedEffects") == true then
		most = math.min(most, CALM_LIGHTS)
	end
	for i, each in near do
		local on = i <= most
		if each.light.Enabled ~= on then
			each.light.Enabled = on
		end
	end
	local seen = DISTANCE[State.setting("SceneryDistance")] or math.huge
	for part, hidden in clutter do
		local far = (part.Position - eye).Magnitude > seen
		if far ~= hidden then
			hide(part, far)
		end
	end
end

-- Shadows, glow and clouds. How they look belongs to the map (SceneController); here they are only switched on and off.
local function switch()
	Lighting.GlobalShadows = State.setting("Shadows") ~= false
	local glow = State.setting("GlowEffects") ~= false
	for _, name in { "Bloom", "SunRays" } do
		local effect = Lighting:FindFirstChild(name)
		if effect and effect:IsA("PostEffect") then
			effect.Enabled = glow
		end
	end
	local terrain = workspace:FindFirstChildOfClass("Terrain")
	local clouds = terrain and terrain:FindFirstChildOfClass("Clouds")
	if clouds then
		clouds.Enabled = glow
	end
end

local function enter(scene: SceneController.Scene)
	for _, link in links do
		link:Disconnect()
	end
	for part, hidden in clutter do -- the same map can come back as something else
		if hidden then
			hide(part, false)
		end
	end
	table.clear(lights)
	table.clear(clutter)
	table.clear(solidLooks)
	local root = scene.root
	links = {
		root.DescendantAdded:Connect(add),
		root.DescendantRemoving:Connect(function(thing: Instance)
			lights[thing :: PointLight] = nil
			clutter[thing :: BasePart] = nil
		end),
	}
	for _, thing in root:GetDescendants() do
		add(thing)
		local covered = thing:GetAttribute("StandIn")
		if typeof(covered) == "string" then
			solidLooks[covered] = true
		end
	end
	local static = root:FindFirstChild("Static")
	for _, name in CLUTTER do
		local folder = static and static:FindFirstChild(name)
		if folder then
			table.insert(links, folder.DescendantAdded:Connect(addClutter))
			for _, thing in folder:GetDescendants() do
				addClutter(thing)
			end
		end
	end
	switch() -- the clouds are new
	due = 0
end

function DetailController.start()
	SceneController.Changed:Connect(enter)
	local scene = SceneController.current()
	if scene then
		enter(scene)
	end
	State.on("Settings", function()
		switch()
		due = 0
	end)
	RunService.Heartbeat:Connect(function(dt: number)
		due -= dt
		local camera = workspace.CurrentCamera
		if due <= 0 and camera then
			due = EVERY
			look(camera.CFrame.Position)
		end
	end)
end

return DetailController
