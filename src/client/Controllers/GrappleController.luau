--!strict
--[[
	The grapple hook of the own fighter: finds what the player aims at, throws, and asks the server. The rope is there at once;
	if the server refuses it, it comes off again. MovementController does the flying, GrappleService has the last word.

	Another fighter in the middle of the screen is hooked too, but there the server decides what comes of it: the rope is shown at
	once and nothing else happens until it has answered ("Hooked").

	While the rope is out its dial counts the seconds that are left on it, after that the cooldown.

	Writes the State key "Hook": true (or "Fighter") while there is something to hook onto in the middle of the screen and the hook is ready.
	"HookFoe" is the model of that fighter, or nil.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ArenaLayout = require(Shared.ArenaLayout) :: any
local ArenaPlaces = require(Shared.Util.ArenaPlaces)
local GameConfig = require(Shared.GameConfig)
local Ledges = require(Shared.Util.Ledges)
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
local CATCH, CATCH_STICK = math.cos(math.rad(65)), math.cos(math.rad(80)) -- to either side: how roughly a falling fighter may aim at an edge
local CATCH_NEAR = 0.5 -- studs: an edge may be right beside them
local CATCH_BELOW = 2 -- studs above the top of an island below which somebody in the air counts as fallen off it
local CATCH_BUFFER = 0.6 -- a press in a fall goes on looking for an edge this long, as long as the key is held
local BUFFER = 0.25 -- a press this long before the hook is ready still counts, as long as the key is held

local FOE_HELP, FOE_HELP_STICK = 1.6, 3.2 -- studs beside a body that the aim may be
local FOE_HALF = 2 -- studs from the middle of a body to its head
local ANSWER = 1 -- seconds to wait for what became of a hook in a fighter
local SHOWN = 0.3 -- seconds its rope stays if it did not hold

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
ArenaPlaces.watch(function()
	table.clear(rocks)
	if not ArenaLayout.ledges then -- a city has streets there, and quays instead of rims
		addRock(ArenaLayout.centre, ArenaLayout.centre.depth or ROCK_DEPTH.centre)
	end
	for _, island in if ArenaLayout.ledges then {} else ArenaPlaces.list("outer") do
		addRock(island, island.depth or ROCK_DEPTH.outer)
	end
	for _, island in ArenaPlaces.list("elevated") do
		addRock(island, ROCK_DEPTH.elevated)
	end
	for _, perch in ArenaPlaces.list("perches") do
		addRock(perch, perch.depth)
	end
end)

local readyAt = 0
local wantedUntil = -1e9
local free = false -- no cooldown after the rope in use
local asking = 0 -- counts hooks thrown at fighters, so that an old answer or timeout means nothing
local waitingFor: number? = nil -- the fighter the server has not answered about yet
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
local function reach(root: BasePart, point: Vector3, nearest: number?): Aim?
	local from = root.Position
	local hit = workspace:Raycast(from, (point - from) * 1.03, rays)
	if not hit then
		return nil
	end
	local distance = (hit.Position - from).Magnitude
	if distance < (nearest or RULES.MinRange) or distance > RULES.Range then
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

-- The fighter the player aims at, and how closely (cosine of the angle). Nobody while falling: then only an edge can help.
local function foeNear(root: BasePart, from: Vector3, look: Vector3): (Model?, number)
	local fighters = workspace:FindFirstChild("Fighters")
	if not fighters or root.Position.Y < ArenaLayout.top then
		return nil, 0
	end
	local help = if State.get("Device") == "Keyboard" then FOE_HELP else FOE_HELP_STICK
	local best: Model?, most = nil, 0
	local own = if player.Character then player.Character:GetAttribute("Team") else nil
	for _, model in fighters:GetChildren() do
		local body = model:FindFirstChild("HumanoidRootPart")
		local id = model:GetAttribute("FighterId")
		if
			model:IsA("Model")
			and body
			and body:IsA("BasePart")
			and typeof(id) == "number"
			and id ~= player.UserId
			and not (own and model:GetAttribute("Team") == own)
			and model:GetAttribute("State") ~= "Dead"
			and not model:GetAttribute("Protected")
		then
			local way = body.Position - from
			local along = way:Dot(look)
			local beside = look * along - way
			beside -= Vector3.new(0, math.clamp(beside.Y, -FOE_HALF, FOE_HALF), 0)
			local distance = (body.Position - root.Position).Magnitude
			if
				along > 1
				and beside.Magnitude <= help
				and distance <= RULES.FighterRange
				and distance >= RULES.FighterArrive
				and along / way.Magnitude > most
				and not workspace:Raycast(root.Position, body.Position - root.Position, rays)
			then
				best, most = model, along / way.Magnitude
			end
		end
	end
	return best, most
end

-- Where the outline of an island runs in a direction from its middle, just inside it and just below its top: any lower and the
-- hook would catch the underside
local function rimOf(rock: Rock, bearing: number): Vector3
	local corner = (bearing + math.pi / 8) % (math.pi / 4) - math.pi / 8
	local out = rock.radius / math.cos(corner) - 0.3
	return rock.middle + Vector3.new(math.cos(bearing) * out, -0.8, math.sin(bearing) * out)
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
				nearest = into
				edge = rimOf(rock, math.atan2(out.Z, out.X))
			end
		end
	end
	return if edge then reach(root, edge) else nil
end

local function fallen(root: BasePart, rock: Rock): boolean
	return root.Position.Y < rock.middle.Y + CATCH_BELOW
end

--[[
	Somebody who has fallen off has less than a second to turn round and aim, so any edge roughly in front of them will do. Only
	left and right count, not up and down.
]]
local function catch(root: BasePart, look: Vector3): Aim?
	local flatLook = Vector3.new(look.X, 0, look.Z)
	if flatLook.Magnitude < 0.05 or MovementController.state().grounded then
		return nil
	end
	flatLook = flatLook.Unit
	local least = if State.get("Device") == "Keyboard" then CATCH else CATCH_STICK
	local from = root.Position
	local found: { { point: Vector3, score: number, exact: boolean } } = {}
	local function try(point: Vector3, exact: boolean)
		local way = point - from
		local flat = Vector3.new(way.X, 0, way.Z)
		local aimed = if flat.Magnitude > 0.05 then flat.Unit:Dot(flatLook) else 0
		if aimed > least and way.Magnitude <= RULES.Range then
			-- the near one, unless another is clearly what they look at
			table.insert(found, { point = point, score = aimed - way.Magnitude / RULES.Range, exact = exact })
		end
	end
	if ArenaLayout.ledges and from.Y < ArenaLayout.top + CATCH_BELOW then
		for _, spot in Ledges.quays(ArenaLayout.ledges, ArenaLayout.top, from, RULES.Range) do
			try(spot.point, true)
		end
	end
	for _, rock in rocks do
		local away = from - rock.middle
		if fallen(root, rock) and Vector3.new(away.X, 0, away.Z).Magnitude < rock.radius * 1.1 + RULES.Range then
			local bearing = math.atan2(away.Z, away.X)
			for i = -4, 4 do
				try(rimOf(rock, bearing + i * math.rad(12)), false)
			end
		end
	end
	table.sort(found, function(a, b)
		return a.score > b.score
	end)
	for i = 1, math.min(#found, 5) do
		local aim = reach(root, found[i].point, CATCH_NEAR)
		-- exact: between two quays another wall may be in the way, and that one leads nowhere
		if aim and aim.normal.Y > -0.5 and not (found[i].exact and (aim.point - found[i].point).Magnitude > 4) then
			return aim
		end
	end
	return nil
end

-- A fighter in the middle of the screen, unless a floating hook point is closer to it
local function findFoe(root: BasePart): Model?
	local camera = workspace.CurrentCamera
	if not camera then
		return nil
	end
	local from, look = camera.CFrame.Position, camera.CFrame.LookVector
	local foe, closely = foeNear(root, from, look)
	local floating = if foe then pointNear(root, from, look) else nil
	if floating and (floating.point - from).Unit:Dot(look) > closely then
		return nil
	end
	return foe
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
		return edgeOf(root, from, look) or catch(root, look) or aim -- that was through the rock
	elseif aim then
		return aim
	end
	local ball = workspace:Spherecast(from, if State.get("Device") == "Touch" then HELP_TOUCH else HELP, way, rays)
	aim = if ball then reach(root, ball.Position) else nil
	if aim and aim.normal.Y < -0.5 and aim.point.Y < ArenaLayout.top then
		aim = nil
	end
	return aim or edgeOf(root, from, look) or catch(root, look)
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

-- The hook at another fighter: the server says what comes of it
local function throwAt(foe: Model, body: BasePart)
	local id = foe:GetAttribute("FighterId") :: number
	asking += 1
	local mine = asking
	waitingFor = id
	wantedUntil = -1e9
	readyAt = math.huge
	State.CombatFx:Fire({ k = "Grapple", id = player.UserId, part = body, at = Vector3.zero, t0 = workspace:GetServerTimeNow() })
	Net.send("HookFighter", id)
	task.delay(ANSWER, function()
		if asking == mine and waitingFor then
			waitingFor = nil
			cooldown(RULES.Cooldown)
			State.CombatFx:Fire({ k = "GrappleEnd", id = player.UserId })
		end
	end)
end

local function onHooked(fx: any)
	if fx.id ~= player.UserId or fx.victim ~= waitingFor then
		return
	end
	waitingFor = nil
	if fx.how == "Fly" then
		local fighters = workspace:FindFirstChild("Fighters")
		for _, model in if fighters then fighters:GetChildren() else {} do
			local body = model:FindFirstChild("HumanoidRootPart")
			if model:GetAttribute("FighterId") == fx.victim and body and body:IsA("BasePart") then
				if MovementController.rope(body, Vector3.zero, nil, false, nil, true) then
					count(RULES.FighterTime)
					return
				end
			end
		end
		Net.send("LetGo") -- gone, or hit in the meantime
	end
	cooldown(if fx.how == "Refused" then 0 else RULES.Cooldown)
	local mine = asking
	task.delay(if fx.how == "Refused" then 0 else SHOWN, function()
		if asking == mine and not MovementController.roped() then
			State.CombatFx:Fire({ k = "GrappleEnd", id = player.UserId, refused = if fx.how == "Refused" then true else nil })
		end
	end)
end

local function throw()
	local root = rootOf()
	if not root or not mayAct() or MovementController.roped() or MovementController.stunned() then
		return
	end
	local foe = findFoe(root)
	local body = foe and foe:FindFirstChild("HumanoidRootPart")
	if foe and body and body:IsA("BasePart") then
		throwAt(foe, body)
		return
	end
	local aim = find(root)
	if not aim then
		if MovementController.state().grounded or os.clock() >= wantedUntil - 1 / 30 then
			wantedUntil = -1e9
			AudioController.play("UIError")
		end
		return -- in the air: update() tries again
	end
	local part, open = aim.part, isPoint(aim.part)
	-- a floating one is held in its middle, however it was hit
	local at = if open then Vector3.zero else part.CFrame:PointToObjectSpace(aim.point)
	local hangs = open or aim.normal.Y < -0.5
	if not MovementController.rope(part, at, if hangs then nil else riseOf(aim), hangs, aim.normal) then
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
		wantedUntil = os.clock() + (if MovementController.state().grounded then BUFFER else CATCH_BUFFER)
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
	local seen: boolean | string = false
	local foe: Model? = nil
	if root and now >= readyAt and mayAct() and not MovementController.roped() then
		foe = findFoe(root)
		seen = if foe then "Fighter" else find(root) ~= nil
	end
	State.set("HookFoe", foe)
	if State.get("Hook") ~= seen then
		State.set("Hook", seen)
	end
end

function GrappleController.init()
	Intents.Grapple:Connect(onGrapple)
	MovementController.RopeEnded:Connect(function(cut: boolean)
		cooldown(if cut then RULES.CutCooldown elseif free then 0 else RULES.Cooldown)
		free = false
		if not quiet then
			State.CombatFx:Fire({ k = "GrappleEnd", id = player.UserId })
			Net.send("LetGo")
		end
	end)
	State.CombatFx:Connect(function(fx: any)
		if fx.k == "Hooked" then
			onHooked(fx)
			return
		elseif fx.k == "GrappleReady" and fx.id == player.UserId then
			-- a fast hit or an elimination
			if MovementController.roped() then
				free = free or fx.roped
			elseif not waitingFor then
				cooldown(0)
				AudioController.play("ChargeReady", 0.7, 1.3)
			end
			return
		elseif fx.k ~= "GrappleEnd" or fx.id ~= player.UserId then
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
		free, waitingFor = false, nil
		if on then
			cooldown(0)
		end
	end)
end

function GrappleController.start()
	task.spawn(function()
		rays.FilterDescendantsInstances = { workspace:WaitForChild("Fighters") }
	end)
	local links: { RBXScriptConnection } = {}
	ArenaPlaces.arena(function(arena)
		for _, link in links do
			link:Disconnect()
		end
		table.clear(points)
		local folder = (arena :: any).Hooks
		local function add(model: Instance)
			local hit = model:WaitForChild("Hit", 10)
			if hit and hit:IsA("BasePart") and model.Parent == folder and folder.Parent == workspace:FindFirstChild("Arena") then
				table.insert(points, hit)
			end
		end
		links = { folder.ChildAdded:Connect(add) }
		local gone = folder.ChildRemoved:Connect(function(model: Instance) -- those of the flag islands come and go
			for i = #points, 1, -1 do
				if points[i].Parent == nil or points[i].Parent == model then
					table.remove(points, i)
				end
			end
		end)
		table.insert(links, gone)
		for _, model in folder:GetChildren() do
			task.spawn(add, model)
		end
	end)
	RunService.Heartbeat:Connect(update)
end

return GrappleController
