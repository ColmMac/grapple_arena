--!strict
--[[
	The arena in motion, on this device: moving platforms, pieces that shake, crack, fall and come back, the marks on vents and
	pads, and the wind. The server only says what happens and when; nothing here is ever sent back.

	The server never touches position, colour or transparency of anything but the moving platforms' `Hit`, so what is written
	here stays until it is put back.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local ArenaConfig = require(Shared.ArenaConfig)
local ArenaMotion = require(Shared.Util.ArenaMotion)
local ArenaPlaces = require(Shared.Util.ArenaPlaces)
local Layout = require(Shared.ArenaLayout)
local Types = require(Shared.Types)

local Quality = require(script.Parent.Parent.Quality)
local SceneController = require(script.Parent.SceneController)
local State = require(script.Parent.Parent.State)

local ArenaController = {}

local FALL_SPEED = 90 -- studs per second squared; a little slower than real, so that it can be seen
local FALL_TIME = 2.2
local FADE_TIME = 0.4
local STREAKS, FEW_STREAKS = 18, 6
local STREAK_BOX = 70 -- the wind is drawn in a box this wide around the camera
local STREAK_SPEED = 75
local VENT_COLOR, PAD_COLOR = Color3.fromRGB(255, 120, 50), Color3.fromRGB(120, 230, 255)

type Look = { frame: CFrame, transparency: number, color: Color3 }
type Act = { kind: "Shake" | "Fall" | "Fade", from: number, to: number, spin: Vector3, parts: { BasePart } }
type Mover = { hit: BasePart, motion: ArenaMotion.Mover, home: CFrame, offsets: { [BasePart]: CFrame } }
type Mark = { part: Part, kind: "Warn" | "Erupt" | "Pulse", from: number, to: number, radius: number, base: CFrame }

local player = Players.LocalPlayer
local arena: Instance
-- How things are when nothing is happening. Not a weak table: Roblox forgets an Instance in one as soon as no script holds it,
-- even while it is in the world, and then a piece that fell comes back solid but never visible.
local looks: { [BasePart]: Look } = {}
local acts: { [Instance]: Act } = {}
local movers: { Mover } = {}
local known: { [Instance]: Mover } = {} -- also those of maps that are away: where their visuals belong can be read off only once
local marks: { [string]: Mark } = {}
local streaks: { Part } = {}
local streaksShown = false
local effects: Folder
local airPush = 0

local function now(): number
	return workspace:GetServerTimeNow()
end

-- Pieces -----------------------------------------------------------------------------------------------------

-- Everything of a piece that can be seen. Asked for each time: meshes may replace parts after the game has started.
local function visible(model: Instance): { BasePart }
	local parts: { BasePart } = {}
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			if not looks[part] and part.Transparency < 1 then
				looks[part] = { frame = part.CFrame, transparency = part.Transparency, color = part.Color }
			end
			if looks[part] then
				table.insert(parts, part)
			end
		end
	end
	return parts
end

local function dress(parts: { BasePart }, cracked: boolean, hidden: boolean)
	for i, part in parts do
		local look = looks[part]
		-- a cracked plank sags and darkens
		part.CFrame = if cracked then look.frame * CFrame.new(0, -0.18, 0) * CFrame.Angles(0.05 * (-1) ^ i, 0, 0.04) else look.frame
		part.Color = if cracked then look.color:Lerp(Color3.fromRGB(70, 30, 25), 0.4) else look.color
		part.Transparency = if hidden then 1 else look.transparency
	end
end

local function act(model: Instance, kind: "Shake" | "Fall" | "Fade", from: number, to: number)
	local spin = Vector3.new(math.random() - 0.5, (math.random() - 0.5) * 0.5, math.random() - 0.5)
	acts[model] = { kind = kind, from = from, to = to, spin = spin, parts = visible(model) }
end

local function stepActs(time: number)
	for model, doing in acts do
		local age = time - doing.from
		local share = math.clamp(age / math.max(doing.to - doing.from, 0.01), 0, 1)
		for _, part in doing.parts do
			local look = looks[part]
			if doing.kind == "Shake" then
				local size = 0.06 + 0.2 * share -- worse and worse
				part.CFrame = look.frame
					+ Vector3.new(math.sin(time * 71) * size, math.sin(time * 53) * size * 0.6, math.cos(time * 61) * size)
			elseif doing.kind == "Fall" then
				local turn = doing.spin * age
				part.CFrame = (look.frame - Vector3.new(0, FALL_SPEED * age * age / 2, 0)) * CFrame.Angles(turn.X, turn.Y, turn.Z)
				part.Transparency = look.transparency + (1 - look.transparency) * math.clamp(share * 2 - 1, 0, 1)
			else
				part.Transparency = 1 - (1 - look.transparency) * share
			end
		end
		if share >= 1 then
			if doing.kind == "Fall" then
				dress(doing.parts, false, true) -- back in its place, but out of sight
				acts[model] = nil
			elseif doing.kind == "Fade" then
				acts[model] = nil
			end
			-- a shake goes on until the server says what happens next
		end
	end
end

local function onPiece(model: Instance?, state: string, at: number)
	if not model then
		return
	elseif state == "Shake" then
		act(model, "Shake", now(), at)
	elseif state == "Fall" or state == "Break" then
		act(model, "Fall", at, at + FALL_TIME)
	elseif state == "Crack" then
		dress(visible(model), true, false)
	elseif state == "Restore" then
		local wasGone = false
		for _, part in visible(model) do
			wasGone = wasGone or part.Transparency >= 1
		end
		acts[model] = nil
		dress(visible(model), false, wasGone)
		if wasGone then
			act(model, "Fade", now(), now() + FADE_TIME)
		end
	end
end

-- Marks on the ground: a vent about to blow, the blast itself, a pad that was used ------------------------------------
local function markFor(name: string, position: Vector3, color: Color3): Mark
	local mark = marks[name]
	if not mark then
		local part = Instance.new("Part")
		part.Name = name
		part.Shape = Enum.PartType.Cylinder
		part.Material = Enum.Material.Neon
		part.Color = color
		part.Anchored = true
		part.CanCollide, part.CanTouch, part.CanQuery, part.CastShadow = false, false, false, false
		part.Transparency = 1
		part.Parent = effects
		-- a cylinder lies along X; stand it up
		mark =
			{ part = part, kind = "Pulse", from = 0, to = 0, radius = 1, base = CFrame.new(position) * CFrame.Angles(0, 0, math.rad(90)) }
		marks[name] = mark
	end
	return mark
end

local function showMark(
	name: string,
	position: Vector3,
	radius: number,
	color: Color3,
	kind: "Warn" | "Erupt" | "Pulse",
	from: number,
	to: number
)
	local mark = markFor(name, position, color)
	mark.kind, mark.from, mark.to, mark.radius = kind, from, to, radius
end

local function stepMarks(time: number)
	for _, mark in marks do
		local part = mark.part
		if time >= mark.to or time < mark.from then
			if part.Transparency < 1 then
				part.Transparency = 1
			end
		else
			local share = (time - mark.from) / (mark.to - mark.from)
			local height, radius, clear = 0.16, mark.radius, 0.5
			if mark.kind == "Warn" then
				-- fills up to the full size at the moment it blows, blinking faster and faster
				radius *= 0.25 + 0.75 * share
				clear = 0.55 + 0.25 * math.sin(share * share * 60)
			elseif mark.kind == "Erupt" then
				height = ArenaConfig.Vent.Height * math.min(share * 5, 1)
				radius *= 0.9 - 0.3 * share
				clear = 0.45 + 0.55 * share
			else
				radius *= 0.6 + 0.9 * share
				clear = 0.3 + 0.7 * share
			end
			part.Size = Vector3.new(height, radius * 2, radius * 2)
			part.CFrame = mark.base * CFrame.new(height / 2 + 0.05, 0, 0)
			part.Transparency = clear
		end
	end
end

local function placeNamed(list: { any }, name: string): any
	for _, place in list do
		if place.name == name then
			return place
		end
	end
	return nil
end

local function onFx(fx: any)
	if not arena or typeof(fx) ~= "table" then
		return
	end
	if fx.k == "Platform" then
		onPiece(arena.High:FindFirstChild(fx.name) or arena.Core:FindFirstChild(fx.name), fx.state, fx.at)
	elseif fx.k == "Plank" then
		local bridge = (arena :: any).Bridges:FindFirstChild(fx.bridge)
		onPiece(if bridge then bridge:FindFirstChild(fx.plank) else nil, fx.state, now())
	elseif fx.k == "Vent" then
		local place = placeNamed(Layout.vents, fx.vent)
		if place then
			local from, to = now(), fx.at
			if fx.state == "Erupt" then
				from, to = fx.at, fx.at + ArenaConfig.Vent.Active
			end
			showMark(fx.vent, ArenaMotion.vector(place.position), place.radius, VENT_COLOR, fx.state, from, to)
		end
	elseif fx.k == "Pad" then
		local place = placeNamed(ArenaPlaces.list("pads"), fx.pad)
		if place then
			showMark(fx.pad, ArenaMotion.vector(place.position), place.radius, PAD_COLOR, "Pulse", now(), now() + 0.45)
		end
	end
end

-- Moving platforms -----------------------------------------------------------------------------------------------

--[[
	The server moves its copy a few times a second, and those positions arrive here late. Writing our own just before every
	physics step hides them, and the velocity is what carries whoever stands on it.
]]
local function stepMovers(time: number)
	for _, mover in movers do
		local position, velocity = ArenaMotion.sample(mover.motion, time)
		local frame = CFrame.new(position - Vector3.new(0, mover.hit.Size.Y / 2, 0)) * mover.home.Rotation
		mover.hit.CFrame = frame
		mover.hit.AssemblyLinearVelocity = velocity
		for part, offset in mover.offsets do
			part.CFrame = frame * offset
		end
	end
end

local function addMover(place: any)
	local model = (arena :: any).Movers:WaitForChild(place.name, 10)
	local hit = model and model:WaitForChild("Hit", 10)
	if not hit then
		return
	end
	if known[model] then
		table.insert(movers, known[model])
		return
	end
	local home = model:GetAttribute("Home") or hit.CFrame
	local mover: Mover = { hit = hit, motion = ArenaMotion.mover(place), home = home, offsets = {} }
	-- on the server the visuals never leave the place they were built in, so their offset can be read off at any time,
	-- also for a mesh that is put in later
	local function carry(part: Instance)
		if part:IsA("BasePart") and part ~= hit then
			mover.offsets[part] = home:ToObjectSpace(part.CFrame)
		end
	end
	for _, part in model:GetDescendants() do
		carry(part)
	end
	model.DescendantAdded:Connect(carry)
	model.DescendantRemoving:Connect(function(part: Instance)
		mover.offsets[part :: BasePart] = nil
	end)
	known[model] = mover
	table.insert(movers, mover)
end

-- Wind -------------------------------------------------------------------------------------------------------------
local walls = RaycastParams.new()
walls.FilterType = Enum.RaycastFilterType.Exclude
walls.RespectCanCollide = true

-- Carries the own character along, on top of whatever it is doing. Everybody is pushed by the same amount; the server does it
-- for bots.
local function stepWind(dt: number)
	local wind = workspace:GetAttribute("Wind") :: Vector3?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = humanoid and humanoid.RootPart
	if not wind or not character or not humanoid or not root or root.Anchored or humanoid.Health <= 0 then
		return
	end
	local push = if humanoid.FloorMaterial == Enum.Material.Air then wind.Unit * airPush else wind
	walls.FilterDescendantsInstances = { character.Parent or character }
	if not workspace:Raycast(root.Position, push.Unit * 2, walls) then
		root.CFrame += push * dt
	end
end

local function stepStreaks(dt: number)
	local direction = workspace:GetAttribute("WindDirection") :: Vector3?
	if not direction or not SceneController.playing() then
		if streaksShown then
			streaksShown = false
			for _, streak in streaks do
				streak.Transparency = 1
			end
		end
		return
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local blowing = workspace:GetAttribute("Wind") ~= nil
	local centre = camera.CFrame.Position + camera.CFrame.LookVector * 30
	local shown = if Quality.lean(State.get("Settings")) then FEW_STREAKS else STREAKS
	for i, streak in streaks do
		local at = streak.Position + direction * STREAK_SPEED * dt * (0.7 + 0.06 * (i % 10))
		-- whatever blows out of the box comes in again on the other side, somewhere else
		if not streaksShown or (at - centre):Dot(direction) > STREAK_BOX / 2 or (at - centre).Magnitude > STREAK_BOX then
			local side = direction:Cross(Vector3.yAxis)
			local start = if streaksShown then -STREAK_BOX / 2 else (math.random() - 0.5) * STREAK_BOX
			at = centre + direction * start + side * (math.random() - 0.5) * STREAK_BOX + Vector3.new(0, (math.random() - 0.4) * 30, 0)
		end
		streak.CFrame = CFrame.lookAt(at, at + direction)
		streak.Transparency = if i > shown then 1 elseif blowing then 0.55 else 0.8
	end
	streaksShown = true
end

-- Start -------------------------------------------------------------------------------------------------------------

-- What happened before this client arrived
local function catchUp()
	local bridges = (arena :: any).Bridges:GetChildren()
	local pieces = { (arena :: any).High:GetChildren(), (arena :: any).Core:GetChildren() }
	for _, bridge in bridges do
		table.insert(pieces, bridge:GetChildren())
	end
	for _, group in pieces do
		for _, model in group do
			if model:GetAttribute("Fallen") then
				dress(visible(model), false, true)
			elseif model:GetAttribute("Cracked") then
				dress(visible(model), true, false)
			end
		end
	end
end

function ArenaController.init()
	effects = Instance.new("Folder")
	effects.Name = "ArenaMarks"
	effects.Parent = workspace
	for i = 1, STREAKS do
		local streak = Instance.new("Part")
		streak.Name = "Wind"
		streak.Size = Vector3.new(0.08, 0.08, 5 + i % 4 * 2)
		streak.Material = Enum.Material.Neon
		streak.Color = Color3.fromRGB(235, 245, 255)
		streak.Anchored = true
		streak.CanCollide, streak.CanTouch, streak.CanQuery, streak.CastShadow = false, false, false, false
		streak.Transparency = 1
		streak.Parent = effects
		streaks[i] = streak
	end
	for _, def in ArenaConfig.Events.List do
		if def.id == "WindSurge" then
			airPush = def.values.air
		end
	end
	State.ArenaFx:Connect(onFx :: (Types.ArenaFx) -> ())
end

function ArenaController.start()
	task.spawn(function()
		-- the server may still be building it
		while not workspace:GetAttribute("ServerReady") do
			workspace:GetAttributeChangedSignal("ServerReady"):Wait()
		end
		local watched: { [Instance]: boolean } = {}
		ArenaPlaces.arena(function(found)
			arena = found
			table.clear(acts)
			table.clear(movers)
			for _, name in { "High", "Core", "Bridges", "Movers" } do
				arena:WaitForChild(name)
			end
			if not watched[arena] then
				watched[arena] = true
				arena.DescendantRemoving:Connect(function(part: Instance)
					looks[part :: BasePart] = nil -- a mesh took its place
				end)
			end
			catchUp()
			for _, place in Layout.movers do
				addMover(place)
			end
		end)
	end)
	RunService.PreSimulation:Connect(function(dt: number)
		stepMovers(now())
		stepWind(dt)
	end)
	RunService.PreRender:Connect(function(dt: number)
		local time = now()
		stepActs(time)
		stepMarks(time)
		stepStreaks(dt)
	end)
end

return ArenaController
