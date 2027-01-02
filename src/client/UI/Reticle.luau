--!strict
--[[
	The middle of the screen and its edges: which way the next swing goes, how far a heavy attack is charged, whether
	the grapple hook would find something, whether a hit landed, where one came from, and red edges when hurt. Drawn on the whole glass so that it sits exactly where the camera aims.
	Out in the world are only the brackets round a fighter the hook would catch, and the mark on one a blow from the rope would go to.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.GameConfig)
local Maid = require(Shared.Util.Maid)
local Intents = require(script.Parent.Parent.Intents)
local State = require(script.Parent.Parent.State)
local Icons = require(script.Parent.Icons)
local Kit = require(script.Parent.Kit)
local Own = require(script.Parent.Own)
local Parts = require(script.Parent.Parts)
local Root = require(script.Parent.Root)
local Theme = require(script.Parent.Theme)

local Color = Theme.Color
local LOW = 0.3 -- share of health at which the edges turn red

local Reticle = {}

local stage: Frame
local current: { frame: Frame, maid: Maid.Maid }? = nil
local active = false

local function buildEdges(frame: Frame, maid: Maid.Maid)
	local edges = {}
	for _, side in { { 0, 0, 1, 0.2, 90 }, { 0, 0.8, 1, 0.2, -90 }, { 0, 0, 0.14, 1, 0 }, { 0.86, 0, 0.14, 1, 180 } } do
		local edge = Kit.frame(frame, {
			Name = "Edge",
			BackgroundColor3 = Color.Bad,
			BackgroundTransparency = 1,
			Position = UDim2.fromScale(side[1], side[2]),
			Size = UDim2.fromScale(side[3], side[4]),
		})
		Kit.fade(edge, 0.25, 1, side[5])
		table.insert(edges, edge)
	end
	local base, low = 1, false
	local function settle(seconds: number)
		for _, edge in edges do
			Kit.tween(edge, seconds, { BackgroundTransparency = base })
		end
	end
	local before = Own.health
	local function update()
		local share = Own.health / Own.maxHealth
		low = Own.alive and share <= LOW
		base = if low then 0.62 - 0.22 * (1 - share / LOW) else 1
		if Own.health < before - 0.5 then
			local hit = math.clamp((before - Own.health) / 40, 0.15, 1)
			local flash = base - (if Theme.calm() then 0.25 else 0.55) * hit
			for _, edge in edges do
				edge.BackgroundTransparency = math.max(0.1, flash)
			end
		end
		before = Own.health
		settle(0.4)
	end
	update()
	maid:give(Own.Changed:Connect(function(what)
		if what == "Health" or what == "Alive" then
			update()
		end
	end))
	-- a slow beat while health is low; nothing at all otherwise
	maid:give(task.spawn(function()
		local up = false
		while true do
			task.wait(0.6)
			if low and not Theme.calm() then
				up = not up
				for _, edge in edges do
					Kit.tween(edge, 0.55, { BackgroundTransparency = base + (if up then 0.14 else 0) }, Enum.EasingStyle.Sine)
				end
			end
		end
	end))
end

--[[
	Arcs round the middle that point at whoever has just hit the player: up is ahead, down is behind. They turn with the camera
	and follow the attacker until they have faded. A blow from the front gets none, there is somebody to be seen there.
]]
local ARCS = 3 -- at once; the oldest gives way
local ARC_SECONDS = 1.1
local AHEAD = math.rad(35)
type Arc = { root: Frame, stroke: UIStroke, from: number, at: Vector3, born: number }
local function buildArcs(frame: Frame, maid: Maid.Maid)
	local compact = Root.canvas().compact
	local size, thick = if compact then 190 else 300, if compact then 7 else 10
	local arcs: { Arc } = {}
	for i = 1, ARCS do
		local root = Kit.frame(frame, {
			Name = "From",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(size, size),
			Visible = false,
		})
		Kit.round(root, size / 2)
		local stroke = Kit.stroke(root, Color.Bad, thick)
		-- a whole circle, of which the gradient only leaves the top
		Kit.new("UIGradient", {
			Rotation = 90,
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(0.06, 0.15),
				NumberSequenceKeypoint.new(0.1, 1),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}, stroke)
		arcs[i] = { root = root, stroke = stroke, from = 0, at = Vector3.zero, born = -1e9 }
	end

	local function place(id: number, otherwise: Vector3): Vector3
		local folder = workspace:FindFirstChild("Fighters")
		for _, model in if folder then folder:GetChildren() else {} do
			if model:GetAttribute("FighterId") == id then
				local root = model:FindFirstChild("HumanoidRootPart")
				return if root and root:IsA("BasePart") then root.Position else otherwise
			end
		end
		return otherwise
	end
	-- How far to the right of straight ahead that is, in radians. Nil right on top of the player.
	local function bearing(at: Vector3): number?
		local own = Own.character and Own.character:FindFirstChild("HumanoidRootPart")
		local camera = workspace.CurrentCamera
		if not own or not own:IsA("BasePart") or not camera then
			return nil
		end
		local away = at - own.Position
		local right = camera.CFrame.RightVector
		local x, ahead = away:Dot(right), away:Dot(Vector3.yAxis:Cross(right))
		return if math.abs(x) + math.abs(ahead) < 0.5 then nil else math.atan2(x, ahead)
	end

	local function turn(arc: Arc)
		arc.at = place(arc.from, arc.at)
		local angle = bearing(arc.at)
		if angle then
			arc.root.Rotation = math.deg(angle)
		end
	end
	maid:give(State.CombatFx:Connect(function(fx)
		if fx.k ~= "Hit" or fx.to ~= Own.id or not fx.from or fx.from == Own.id then
			return
		end
		local at = place(fx.from, fx.pos)
		local angle = bearing(at)
		if not angle or math.abs(angle) < AHEAD then
			return
		end
		local arc = arcs[1]
		for _, other in arcs do
			if other.from == fx.from then
				arc = other
				break
			elseif other.born < arc.born then
				arc = other
			end
		end
		arc.from, arc.at, arc.born = fx.from, at, os.clock()
		arc.stroke.Color = if fx.blocked then Color.Guard else Color.Bad
		arc.root.Visible = true
		turn(arc)
	end))
	maid:give(RunService.Heartbeat:Connect(function()
		for _, arc in arcs do
			if arc.root.Visible then
				local age = (os.clock() - arc.born) / ARC_SECONDS
				if age >= 1 or not Own.alive then
					arc.root.Visible = false
				else
					arc.stroke.Transparency = 0.1 + 0.9 * age * age
					turn(arc)
				end
			end
		end
	end))
end

-- Square brackets round the fighter the hook would catch. Sized in studs, so they shrink with distance, plus a fixed part that
-- keeps them wider than what stands round the dot.
local function buildBrackets(maid: Maid.Maid)
	local canvas = Root.canvas()
	local k = canvas.scale
	local extra = (if canvas.compact then 30 else 40) * k
	local thick = math.max(2, (if canvas.compact then 2.5 else 3) * k)
	local gui = Kit.new("BillboardGui", {
		Name = "HookBrackets",
		AlwaysOnTop = true,
		LightInfluence = 0,
		ResetOnSpawn = false,
		ClipsDescendants = false,
		Enabled = false,
		Size = UDim2.new(4.4, extra, 5.8, extra),
	}, nil) :: BillboardGui
	maid:give(gui)
	local box = Kit.frame(
		gui,
		{ Name = "Box", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1) }
	)
	-- each side is an upright with a short foot at both ends; first all of it dark and a little larger, then in red
	for layer, color in { Color.Ink, Color.Bad } do
		local edge = if layer == 1 then 1.5 else 0
		for _, x in { 0, 1 } do
			local function bar(y: number, size: UDim2)
				Kit.frame(box, {
					Name = "Bar",
					BackgroundColor3 = color,
					BackgroundTransparency = if layer == 1 then 0.45 else 0.05,
					AnchorPoint = Vector2.new(x, y),
					Position = UDim2.new(x, edge * (2 * x - 1), y, edge * (2 * y - 1)),
					Size = size + UDim2.fromOffset(2 * edge, 2 * edge),
					ZIndex = layer,
				})
			end
			bar(0.5, UDim2.new(0, thick, 1, 0))
			bar(0, UDim2.new(0.18, 0, 0, thick))
			bar(1, UDim2.new(0.18, 0, 0, thick))
		end
	end
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	maid:give(State.on("HookFoe", function(foe: Model?)
		local root = foe and foe:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			gui.Adornee = root
			gui.Enabled = true
			Kit.pop(box, 1.25)
		else
			gui.Enabled = false
			gui.Adornee = nil
		end
	end))
end

-- A gold diamond on the fighter that the swing strike or the rope move would go to
local function buildStrikeMark(maid: Maid.Maid)
	local canvas = Root.canvas()
	local size = (if canvas.compact then 15 else 18) * canvas.scale
	local gui = Kit.new("BillboardGui", {
		Name = "StrikeMark",
		AlwaysOnTop = true,
		LightInfluence = 0,
		ResetOnSpawn = false,
		ClipsDescendants = false,
		Enabled = false,
		Size = UDim2.fromOffset(size * 2, size * 2),
	}, nil) :: BillboardGui
	maid:give(gui)
	local mark = Kit.diamond(gui, size, Color.Gold, { Name = "Mark", Position = UDim2.fromScale(0.5, 0.5), BackgroundTransparency = 0.1 })
	Kit.stroke(mark, Color.Ink, 2, 0.3)
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	local function show(foe: Model?)
		local root = foe and foe:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			gui.Adornee = root
			gui.Enabled = true
			if not Theme.calm() then
				Kit.pop(mark, 1.4)
			end
		else
			gui.Enabled = false
			gui.Adornee = nil
		end
	end
	maid:give(State.on("StrikeFoe", show))
end

local function build()
	if current then
		current.maid:clean()
		current.frame:Destroy()
	end
	local maid = Maid.new()
	local frame = Kit.frame(stage, { Name = "Reticle", Size = UDim2.fromScale(1, 1) })
	current = { frame = frame, maid = maid }
	buildEdges(frame, maid)
	buildArcs(frame, maid)
	buildBrackets(maid)
	buildStrikeMark(maid)

	local small = Root.canvas().compact
	local size = if small then 74 else 96
	local centre = Kit.frame(
		frame,
		{ Name = "Centre", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(size, size) }
	)
	local dot =
		Kit.diamond(centre, if small then 5 else 6, Color.Text, { Position = UDim2.fromScale(0.5, 0.5), BackgroundTransparency = 0.1 })
	Kit.stroke(dot, Color.Ink, 1.5, 0.45)

	-- something to throw the grapple hook at: a frame round the dot. A fighter gets brackets instead.
	local hook = Kit.diamond(
		centre,
		if small then 13 else 16,
		Color.Gold,
		{ Name = "Hook", Position = UDim2.fromScale(0.5, 0.5), BackgroundTransparency = 1, Visible = false }
	)
	Kit.stroke(hook, Color.Gold, 2, 0.1)
	maid:give(State.on("Hook", function(there)
		if there == true and not hook.Visible and not Theme.calm() then
			Kit.pop(hook, 1.3)
		end
		hook.Visible = there == true
	end))

	-- direction: the whole square turns, the arrow sits at its right side (angle 0 = right)
	local turner = Kit.frame(centre, { Name = "Direction", Size = UDim2.fromScale(1, 1) })
	local bright: { Frame } = {}
	local dark: { Frame } = {}
	local grown = 1.55 -- the dark copy; its middle, not its corner, must stay on the arrow's: see the shape in Icons
	local side = size * 0.24
	local function pointer(color: Color3, scale: number, into: { Frame }): Frame
		local icon = Icons.make(turner, "Play", side * scale, color, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.86, side * 0.025 * (scale - 1), 0.5, 0),
		}, true)
		for _, part in icon:GetDescendants() do
			if part:IsA("Frame") then
				table.insert(into, part)
			end
		end
		return icon
	end
	local function line(color: Color3, thick: number, into: { Frame }): Frame
		local path = Kit.frame(turner, {
			Name = "Path",
			BackgroundColor3 = color,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.45, 0.5),
			Size = UDim2.new(0.62, 0, 0, thick),
		})
		Kit.new("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.45, 0.6),
				NumberSequenceKeypoint.new(0.46, 1),
				NumberSequenceKeypoint.new(0.6, 1),
				NumberSequenceKeypoint.new(0.61, 0.3),
				NumberSequenceKeypoint.new(1, 0),
			}),
		}, path)
		table.insert(into, path)
		return path
	end
	local thick = if small then 3 else 4
	line(Color.Ink, thick + 4, dark)
	pointer(Color.Ink, grown, dark)
	local path = line(Color.Gold, thick, bright)
	local arrow = pointer(Color.Gold, 1, bright)
	local dim: thread? = nil
	local now = -1
	local function brightness(transparency: number, seconds: number)
		if transparency ~= now then
			now = transparency
			for _, part in bright do
				Kit.tween(part, seconds, { BackgroundTransparency = transparency })
			end
			for _, part in dark do
				Kit.tween(part, seconds, { BackgroundTransparency = 0.25 + 0.75 * transparency })
			end
		end
	end
	local REST = 0.35
	brightness(REST, 0)
	maid:give(Intents.Aiming:Connect(function(angle)
		turner.Rotation = -math.deg(angle)
		brightness(0, 0.08)
		if dim then
			task.cancel(dim)
		end
		dim = task.delay(0.7, function()
			dim = nil
			brightness(REST, 0.3)
		end)
	end))
	maid:give(function()
		if dim then
			task.cancel(dim)
		end
	end)

	-- charge: a ring that closes, then flashes when full
	local ring = Kit.ring(centre, size, if small then 4 else 5, Color.Gold, { Name = "Charge", Visible = false })
	local started: number? = nil
	local full = false
	local function stopCharge()
		started = nil
		full = false
		ring.root.Visible = false
	end
	maid:give(Intents.HeavyDown:Connect(function()
		if Own.alive and (Own.state == "Idle" or Own.state == "Recovery" or Own.state == "Windup") then
			started = os.clock()
			full = false
		end
	end))
	maid:give(Intents.HeavyUp:Connect(stopCharge))
	maid:give(Own.Changed:Connect(function(what)
		if
			what == "Alive"
			or (what == "State" and (Own.state == "Stunned" or Own.state == "Dead" or Own.state == "Dashing" or Own.state == "Blocking"))
		then
			stopCharge()
		end
	end))
	maid:give(RunService.Heartbeat:Connect(function()
		if not started then
			return
		end
		local held = os.clock() - started
		local rules = GameConfig.Fighter
		if held >= rules.ChargeMax and not State.get("Strike") then
			stopCharge()
		elseif held >= rules.ChargeStart then
			local share = math.min(1, (held - rules.ChargeStart) / (rules.ChargeFull - rules.ChargeStart))
			ring.root.Visible = true
			ring.setShare(share)
			ring.setColor(Color.Gold:Lerp(Color.Bad, share))
			if share >= 1 and not full then
				full = true
				Kit.pop(ring.root, 1.25)
			end
		end
	end))

	-- hit mark: four strokes around the dot
	local marks: { Frame } = {}
	local mark = Kit.frame(
		centre,
		{ Name = "Hit", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(size, size) }
	)
	for i = 0, 3 do
		local turned = 45 + i * 90
		local away = math.rad(turned)
		local bar = Kit.frame(mark, {
			BackgroundColor3 = Color.White,
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, math.cos(away) * size * 0.2, 0.5, math.sin(away) * size * 0.2),
			Size = UDim2.fromOffset(size * 0.16, if small then 3 else 4),
			Rotation = turned,
		})
		Kit.round(bar, 1.5)
		table.insert(marks, bar)
	end
	local function hit(color: Color3, big: boolean)
		for _, bar in marks do
			bar.BackgroundColor3 = color
			bar.BackgroundTransparency = 0
			Kit.tween(bar, if big then 0.5 else 0.28, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		end
		Kit.pop(mark, if big then 1.8 else 1.35, 0.2)
	end
	maid:give(State.CombatFx:Connect(function(fx)
		if fx.k == "Hit" and fx.from == Own.id and fx.to ~= Own.id then
			hit(if fx.blocked then Color.Guard else Color.White, false)
		elseif (fx.k == "Hit" and fx.to == Own.id and not fx.blocked) or (fx.k == "Cancel" and fx.id == Own.id) then
			stopCharge()
		elseif fx.k == "Elim" and fx.killer == Own.id and fx.victim ~= Own.id then
			hit(Color.Gold, true)
		end
	end))

	local function showWeapon()
		local def = Parts.weapon(Own.weapon)
		if def then
			local color = def.color:Lerp(Color.White, 0.2)
			Icons.tint(arrow, color)
			path.BackgroundColor3 = color
		end
	end
	showWeapon()
	local function showAlive()
		centre.Visible = Own.alive
	end
	showAlive()
	maid:give(Own.Changed:Connect(function(what)
		if what == "Weapon" then
			showWeapon()
		elseif what == "Alive" then
			showAlive()
		end
	end))
end

function Reticle.setActive(on: boolean)
	if on == active then
		return
	end
	active = on
	if on then
		build()
	elseif current then
		current.maid:clean()
		current.frame:Destroy()
		current = nil
	end
end

function Reticle.init()
	stage = Root.layer("Reticle", Theme.Order.Backdrop, true)
	Root.Changed:Connect(function()
		if active then
			build()
		end
	end)
end

return Reticle
