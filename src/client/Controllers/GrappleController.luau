--!strict
--[[
	The grapple hook of the own fighter: finds what the player aims at, throws, and asks the server. The rope is there at once;
	if the server refuses it, it comes off again. MovementController does the flying, GrappleService has the last word.

	While the rope is out its dial counts the seconds that are left on it, after that the cooldown.

	Writes the State key "Hook": true while there is something to hook onto in the middle of the screen and the hook is ready.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ArenaLayout = require(Shared.ArenaLayout) :: any
local GameConfig = require(Shared.GameConfig)
local Net = require(Shared.Net)
local State = require(script.Parent.Parent.State)
local Intents = require(script.Parent.Parent.Intents)
local AudioController = require(script.Parent.AudioController)
local MovementController = require(script.Parent.MovementController)

local GrappleController = {}

local RULES = GameConfig.Grapple
local player = Players.LocalPlayer
local BEHIND = 18 -- studs the camera may be behind the fighter
local HELP, HELP_TOUCH = 2.5, 4.5 -- radius of the ball that finds what the aim just misses
local LOOK_EVERY = 0.1
local POINT_HELP, POINT_HELP_STICK = math.cos(math.rad(5)), math.cos(math.rad(9)) -- a floating hook point is caught this far beside the aim
local STAND = 4 -- studs above an edge at which the middle of a body clears it
local HIGHEST = 13 -- studs of wall above the hook that somebody is still drawn up
local ROCK_DEPTH = { centre = 42, outer = 30, elevated = 15 } -- of the scenery under the islands
local BUFFER = 0.25 -- a press this long before the hook is ready still counts, as long as the key is held

type Aim = { part: BasePart, point: Vector3, normal: Vector3 }
type Rock = { middle: Vector3, radius: number, thickness: number, depth: number }

local points: { BasePart } = {} -- the floating ones
local rocks: { Rock } = {}
local function addRock(island: any, depth: number)
	local at = island.position
	table.insert(rocks, {
		middle = Vector3.new(at[1], at[2], at[3]),
		radius = island.apothem,
		thickness = island.thickness,
		depth = depth,
	})
end
addRock(ArenaLayout.centre, ROCK_DEPTH.centre)
for _, island in ArenaLayout.outer do
	addRock(island, ROCK_DEPTH.outer)
end
for _, island in ArenaLayout.elevated do
	addRock(island, ROCK_DEPTH.elevated)
end

local readyAt = 0
local wantedUntil = -1e9
local quiet = false -- the rope that ends now was ended by the server, which need not be told
local sinceLook = 0

local rays = RaycastParams.new()
rays.FilterType = Enum.RaycastFilterType.Exclude
rays.RespectCanCollide = true

local function rootOf(): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function mayAct(): boolean
	local match = State.get("Match")
	local on = match == nil or match.phase == "Active" or match.phase == "Waiting" -- as in CombatController
	return on and State.get("Fighting") == true and not State.get("MenuOpen")
end

-- What the dial shows from now on
local function count(length: number)
	local now = os.clock()
	local all = table.clone(State.get("Cooldowns") or {})
	all.Grapple = { now, length, start = now, length = length }
	State.set("Cooldowns", all)
end

local function cooldown(length: number)
	readyAt = os.clock() + length
	count(length)
end

local function isPoint(part: Instance): boolean
	return part:GetAttribute("HookPoint") == true
end

-- Can the hook go there from where the fighter is? What stands in between is hooked instead.
local function reach(root: BasePart, point: Vector3): Aim?
	local from = root.Position
	local hit = workspace:Raycast(from, (point - from) * 1.03, rays)
	if not hit then
		return nil
	end
	local distance = (hit.Position - from).Magnitude
	if distance < RULES.MinRange or distance > RULES.Range then
		return nil
	end
	-- the ground a fighter stands on is nothing to swing from
	if hit.Normal.Y > 0.7 and hit.Position.Y < from.Y and MovementController.state().grounded then
		return nil
	end
	return { part = hit.Instance :: BasePart, point = hit.Position, normal = hit.Normal }
end

-- The floating hook point closest to the middle of the screen, if one is close enough and in reach. They are there to be
-- found at full speed, so they are caught well beside the aim.
local function pointNear(root: BasePart, from: Vector3, look: Vector3): Aim?
	local best: BasePart? = nil
	local most = if State.get("Device") == "Keyboard" then POINT_HELP else POINT_HELP_STICK
	for _, part in points do
		local way = part.Position - from
		local k = way.Magnitude
		if k > 1 and way:Dot(look) / k > most and (part.Position - root.Position).Magnitude <= RULES.Range then
			best, most = part, way:Dot(look) / k
		end
	end
	local aim = if best then reach(root, best.Position) else nil
	return if aim and isPoint(aim.part) then aim else nil
end

--[[
	The rock under the islands is scenery without a body, so a hook would fly through it. Whoever aims at it from below means the
	island, and gets its edge straight above.
]]
local function edgeOf(root: BasePart, from: Vector3, look: Vector3): Aim?
	local flatLook = Vector3.new(look.X, 0, look.Z)
	local spread = flatLook.Magnitude
	if spread < 0.05 then
		return nil
	end
	local nearest = math.huge
	local edge: Vector3? = nil
	for _, rock in rocks do
		-- where the line of sight enters the upright cylinder round the island
		local toMiddle = Vector3.new(rock.middle.X - from.X, 0, rock.middle.Z - from.Z)
		local along = toMiddle:Dot(flatLook) / spread
		local beside = toMiddle.Magnitude ^ 2 - along * along
		if along > 0 and beside < rock.radius * rock.radius then
			local into = (along - math.sqrt(rock.radius * rock.radius - beside)) / spread
			local at = from + look * into
			local below = rock.middle.Y - at.Y
			if into > 0 and into < nearest and below > 0 and below < rock.depth then
				local out = Vector3.new(at.X - rock.middle.X, 0, at.Z - rock.middle.Z).Unit
				local corner = (math.atan2(out.Z, out.X) + math.pi / 8) % (math.pi / 4) - math.pi / 8
				nearest = into
				-- just inside the outline of the octagon and just below its top, or the hook would catch the underside
				edge = rock.middle + out * (rock.radius / math.cos(corner) - 0.3) - Vector3.new(0, 0.8, 0)
			end
		end
	end
	return if edge then reach(root, edge) else nil
end

-- What the middle of the screen points at, or what is close to it
local function find(root: BasePart): Aim?
	local camera = workspace.CurrentCamera
	if not camera then
		return nil
	end
	local from, look = camera.CFrame.Position, camera.CFrame.LookVector
	local floating = pointNear(root, from, look)
	if floating then
		return floating
	end
	local way = look * (RULES.Range + BEHIND)
	local hit = workspace:Raycast(from, way, rays)
	local aim = if hit then reach(root, hit.Position) else nil
	if aim and aim.normal.Y < -0.5 and aim.point.Y < ArenaLayout.top then
		return edgeOf(root, from, look) or aim -- that was through the rock
	elseif aim then
		return aim
	end
	local ball = workspace:Spherecast(from, if State.get("Device") == "Touch" then HELP_TOUCH else HELP, way, rays)
	aim = if ball then reach(root, ball.Position) else nil
	return aim or edgeOf(root, from, look)
end

-- How far above the hook there is room to stand, if it is in the side of something or on top of it
local function riseOf(aim: Aim): number?
	if aim.normal.Y > 0.7 then
		return STAND
	end
	local inward = Vector3.new(-aim.normal.X, 0, -aim.normal.Z)
	local over = aim.point + (if inward.Magnitude > 0.1 then inward.Unit * 1.2 else Vector3.zero) + Vector3.new(0, HIGHEST, 0)
	local top = workspace:Raycast(over, Vector3.new(0, -HIGHEST - 1, 0), rays)
	return if top and top.Normal.Y > 0.7 then top.Position.Y - aim.point.Y + STAND else nil
end

local function throw()
	local root = rootOf()
	if not root or not mayAct() or MovementController.roped() or MovementController.stunned() then
		return
	end
	local aim = find(root)
	if not aim then
		wantedUntil = -1e9
		AudioController.play("UIError")
		return
	end
	local part, open = aim.part, isPoint(aim.part)
	-- a floating one is held in its middle, however it was hit
	local at = if open then Vector3.zero else part.CFrame:PointToObjectSpace(aim.point)
	local hangs = open or aim.normal.Y < -0.5
	if not MovementController.rope(part, at, if hangs then nil else riseOf(aim), hangs) then
		return
	end
	wantedUntil = -1e9
	readyAt = math.huge -- until the rope comes off
	count(RULES.MaxTime)
	State.CombatFx:Fire({ k = "Grapple", id = player.UserId, part = part, at = at, t0 = workspace:GetServerTimeNow() })
	Net.send("Grapple", part, at)
end

local function onGrapple(down: boolean)
	if down then
		wantedUntil = os.clock() + BUFFER
		if os.clock() >= readyAt then
			throw()
		end
	else
		wantedUntil = -1e9
		MovementController.letGo(true)
	end
end

local function update(dt: number)
	local now = os.clock()
	if now < wantedUntil and now >= readyAt then
		throw()
	end
	sinceLook += dt
	if sinceLook < LOOK_EVERY then
		return
	end
	sinceLook = 0
	local root = rootOf()
	local seen = false
	if root and now >= readyAt and mayAct() and not MovementController.roped() then
		seen = find(root) ~= nil
	end
	if State.get("Hook") ~= seen then
		State.set("Hook", seen)
	end
end

function GrappleController.init()
	Intents.Grapple:Connect(onGrapple)
	MovementController.RopeEnded:Connect(function(cut: boolean)
		cooldown(if cut then RULES.CutCooldown else RULES.Cooldown)
		if not quiet then
			State.CombatFx:Fire({ k = "GrappleEnd", id = player.UserId })
			Net.send("LetGo")
		end
	end)
	State.CombatFx:Connect(function(fx: any)
		if fx.k ~= "GrappleEnd" or fx.id ~= player.UserId then
			return
		end
		quiet = true
		MovementController.letGo(false)
		quiet = false
		if fx.refused then
			cooldown(0) -- there was no rope, so nothing has been used up
		elseif fx.cut then
			cooldown(RULES.CutCooldown) -- also if this device had let go just before
		end
	end)
	-- a new life begins with the hook ready, as on the server
	State.on("Fighting", function(on)
		if on then
			cooldown(0)
		end
	end)
end

function GrappleController.start()
	task.spawn(function()
		rays.FilterDescendantsInstances = { workspace:WaitForChild("Fighters") }
	end)
	task.spawn(function()
		local folder = workspace:WaitForChild("Arena"):WaitForChild("Hooks")
		local function add(model: Instance)
			local hit = model:WaitForChild("Hit", 10)
			if hit and hit:IsA("BasePart") then
				table.insert(points, hit)
			end
		end
		folder.ChildAdded:Connect(add)
		for _, model in folder:GetChildren() do
			task.spawn(add, model)
		end
	end)
	RunService.Heartbeat:Connect(update)
end

return GrappleController
