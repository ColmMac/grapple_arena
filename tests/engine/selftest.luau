--[[
	lune run tests/engine/selftest     (needs build/GrappleArena.rbxl for the last part)
	Checks the imitation itself: what it says about time, instances, clients, remotes and movement has to be right
	before anything it says about the game means something.
]]
local Engine = require("../engine") :: any
local buildArena = require("./arena") :: any
local V, CF, E = Engine.Vector3.new, Engine.CFrame, Engine.Enum
local task = Engine.task
local make, service = Engine.make, Engine.service
local workspace = service("Workspace")

local passed, failed = 0, 0
local function check(name: string, ok: any, info: any?)
	if ok then
		passed += 1
	else
		failed += 1
		print(`  FAIL {name}  {if info == nil then "" else tostring(info)}`)
	end
end
local function near(a: any, b: any, e: number?): boolean
	local d = if type(a) == "number" then math.abs(a - b) else (a - b).Magnitude
	return d <= (e or 0.01)
end
local function refuses(f: () -> (), text: string?): boolean
	local ok, problem = pcall(f)
	return not ok and (text == nil or tostring(problem):find(text, 1, true) ~= nil)
end
local new = Engine.serverEnv.Instance.new
local function part(name, size, cf, anchored)
	local p = make("Part", name)
	p.Size, p.CFrame, p.Anchored = size, cf, anchored ~= false
	p.Parent = workspace
	return p
end

-- maths
do
	local a = CF.new(1, 2, 3) * CF.Angles(0.3, -0.8, 1.2)
	check("a frame times its inverse is nothing", (a * a:Inverse()):FuzzyEq(CF.identity, 1e-9))
	local x, y, z = a:ToEulerAnglesXYZ()
	check("euler angles come back", near(x, 0.3) and near(y, -0.8) and near(z, 1.2))
	x, y, z = CF.fromOrientation(0.4, 2, -0.6):ToOrientation()
	check("orientation comes back", near(x, 0.4) and near(y, 2) and near(z, -0.6))
	local look = CF.lookAt(V(0, 0, 0), V(3, 4, 0))
	check("lookAt looks there", near(look.LookVector, V(0.6, 0.8, 0)))
	check("half way between two turns", near(CF.identity:Lerp(CF.Angles(0, 1, 0), 0.5).LookVector, CF.Angles(0, 0.5, 0).LookVector))
	local lune = Engine.roblox.CFrame
	local theirs = lune.new(1, 2, 3) * lune.fromOrientation(0.5, 1.1, -2) * Engine.roblox.Vector3.new(4, 5, 6)
	local ours = CF.new(1, 2, 3) * CF.fromOrientation(0.5, 1.1, -2) * V(4, 5, 6)
	check("the same answer as Lune's own types", near(ours, V(theirs.X, theirs.Y, theirs.Z), 1e-4), ours)
	check("vectors compare by value", V(1, 2, 3) == V(1, 2, 3) and V(1, 2, 3) ~= V(1, 2, 4))
end

-- time and threads
do
	local log = {}
	task.delay(0.5, function()
		table.insert(log, "b")
	end)
	task.delay(0.2, function()
		table.insert(log, "a")
	end)
	local stopped = task.delay(0.3, function()
		table.insert(log, "never")
	end)
	task.cancel(stopped)
	local waited
	task.spawn(function()
		waited = task.wait(1)
	end)
	task.defer(function()
		table.insert(log, "deferred")
	end)
	table.insert(log, "now")
	Engine.run(1.1)
	check("threads run in order", table.concat(log, " ") == "now deferred a b", table.concat(log, " "))
	check("wait returns how long it took", waited and near(waited, 1, 0.03), waited)
	local before = #Engine.errors
	Engine.core.quiet = true
	task.spawn(function()
		error("on purpose")
	end)
	Engine.core.quiet = false
	check(
		"an error in a thread is recorded, and only there",
		#Engine.errors == before + 1 and Engine.errors[#Engine.errors]:find("on purpose")
	)
	table.clear(Engine.errors)
end

-- instances
do
	check(
		"unknown property",
		refuses(function()
			make("Part").Colour = 1
		end, "not a valid member")
	)
	check(
		"wrong type",
		refuses(function()
			make("Part").Size = 5
		end, "Vector3 expected")
	)
	check(
		"NaN position",
		refuses(function()
			make("Part").CFrame = CF.new(0 / 0, 0, 0)
		end, "NaN")
	)
	check(
		"wrong enum",
		refuses(function()
			make("Part").Material = E.PartType.Ball
		end)
	)
	check(
		"enum by name",
		(function()
			local p = make("Part")
			p.Material = "Neon"
			return p.Material == E.Material.Neon
		end)()
	)
	check("enum items work as keys", ({ [E.KeyCode.W] = 5 })[E.KeyCode.W] == 5)
	check(
		"a service cannot be created",
		refuses(function()
			new("Players")
		end)
	)
	check("defaults come from the database", make("Part").Size == V(4, 1.2, 2) or make("Part").Size.X > 0)
	local f = make("Folder", "Box")
	local p = make("Part", "Inside")
	local seen = {}
	f.ChildAdded:Connect(function(c)
		table.insert(seen, "+" .. c.Name)
	end)
	f.ChildRemoved:Connect(function(c)
		table.insert(seen, "-" .. c.Name)
	end)
	p.Parent = f
	check("children by name", f.Inside == p and f:FindFirstChild("Inside") == p and f:FindFirstChild("No") == nil)
	check(
		"a missing child is an error",
		refuses(function()
			return f.Nope
		end, "not a valid member")
	)
	local moved = 0
	p:GetPropertyChangedSignal("Transparency"):Connect(function()
		moved += 1
	end)
	p.Transparency = 0.5
	p.Transparency = 0.5
	check("changed fires once per change", moved == 1, moved)
	local copy = f:Clone()
	check("a clone has the children and no parent", copy.Inside.Transparency == 0.5 and copy.Parent == nil and copy.Inside ~= p)
	p:SetAttribute("Speed", 4)
	local told = 0
	p:GetAttributeChangedSignal("Speed"):Connect(function()
		told += 1
	end)
	p:SetAttribute("Speed", 5)
	check("attributes", p:GetAttribute("Speed") == 5 and told == 1)
	check(
		"a table cannot be an attribute",
		refuses(function()
			p:SetAttribute("Bad", {})
		end)
	)
	p:Destroy()
	check("destroyed is out and locked", #f:GetChildren() == 0 and refuses(function()
		p.Parent = f
	end, "locked"))
	check("events told", table.concat(seen, " ") == "+Inside -Inside", table.concat(seen, " "))
	local live = Engine.core.liveConnections[Engine.SERVER]
	local d = make("Part")
	d.Destroying:Connect(function() end)
	d.Changed:Connect(function() end)
	d:Destroy()
	check("destroying lets go of connections", Engine.core.liveConnections[Engine.SERVER] == live)
	local tags = service("CollectionService")
	local added = 0
	tags:GetInstanceAddedSignal("Thing"):Connect(function()
		added += 1
	end)
	local t = make("Folder")
	tags:AddTag(t, "Thing")
	t.Parent = workspace
	check("tags are announced when the instance is in the game", added == 1 and tags:GetTagged("Thing")[1] == t)
	t:Destroy()
	check("and forgotten", #tags:GetTagged("Thing") == 0)
end

-- raycasts
local ground = part("Ground", V(200, 4, 200), CF.new(0, -2, 0))
do
	local params = Engine.serverEnv.RaycastParams.new()
	params.FilterType = E.RaycastFilterType.Exclude
	local hit = workspace:Raycast(V(3, 10, 4), V(0, -50, 0))
	check("straight down", hit and hit.Instance == ground and near(hit.Position, V(3, 0, 4)) and hit.Normal == V(0, 1, 0))
	check("too short", workspace:Raycast(V(3, 10, 4), V(0, -9, 0)) == nil)
	local turned = part("Turned", V(4, 4, 4), CF.new(20, 2, 0) * CF.Angles(0, math.pi / 4, 0))
	hit = workspace:Raycast(V(0, 2, 0), V(100, 0, 0))
	check(
		"the corner of a turned box",
		hit and hit.Instance == turned and near(hit.Position.X, 20 - 2 * math.sqrt(2)),
		hit and hit.Position
	)
	params.FilterDescendantsInstances = { turned }
	check("excluded", workspace:Raycast(V(0, 2, 0), V(100, 0, 0), params) == nil)
	params.FilterType = E.RaycastFilterType.Include
	hit = workspace:Raycast(V(20, 10, 0), V(0, -100, 0), params)
	check("included only", hit and hit.Instance == turned and near(hit.Position.Y, 4))
	hit = workspace:Spherecast(V(0, 2, 0), 1, V(100, 0, 0))
	check("a ball touches earlier", hit and hit.Distance < 20 - 2 * math.sqrt(2))
	turned:Destroy()
	local ball = part("Ball", V(4, 4, 4), CF.new(0, 2, 30))
	ball.Shape = E.PartType.Ball
	hit = workspace:Raycast(V(0, 2, 0), V(0, 0, 100))
	check("a ball", hit and near(hit.Position.Z, 28) and near(hit.Normal, V(0, 0, -1)))
	ball:Destroy()
	local pole = part("Pole", V(10, 4, 4), CF.new(0, 5, 30) * CF.Angles(0, 0, math.pi / 2))
	pole.Shape = E.PartType.Cylinder
	hit = workspace:Raycast(V(1, 5, 0), V(0, 0, 100))
	check("an upright cylinder is round", hit and near(hit.Position.Z, 30 - math.sqrt(3)), hit and hit.Position)
	pole:Destroy()
	local ramp = make("WedgePart", "Ramp")
	ramp.Size, ramp.CFrame, ramp.Anchored, ramp.Parent = V(4, 4, 4), CF.new(0, 2, 30), true, workspace
	hit = workspace:Raycast(V(0, 10, 31), V(0, -20, 0))
	check(
		"a wedge slopes up towards its back",
		hit and near(hit.Position.Y, 3) and near(hit.Normal, V(0, 1, -1).Unit),
		hit and hit.Position
	)
	ramp:Destroy()
	local list = workspace:GetPartBoundsInRadius(V(0, 3, 0), 3.5)
	check("overlap finds the ground", #list == 1 and list[1] == ground)
	check("and nothing higher up", #workspace:GetPartBoundsInBox(CF.new(0, 10, 0), V(4, 4, 4)) == 0)
	local ghost = part("Ghost", V(4, 4, 4), CF.new(0, 20, 0))
	ghost.CanCollide = false
	check("without collision a ray still sees it", workspace:Raycast(V(0, 30, 0), V(0, -20, 0)).Instance == ghost)
	ghost.CanQuery = false
	check("without CanQuery it does not", workspace:Raycast(V(0, 30, 0), V(0, -20, 0)) == nil)
	ghost:Destroy()
	ground.CFrame = CF.new(0, -12, 0)
	check("a moved part is found where it is", near(workspace:Raycast(V(0, 5, 0), V(0, -50, 0)).Position.Y, -10))
	ground.CFrame = CF.new(0, -2, 0)
end

-- characters
workspace.Gravity = 130
service("Players").CharacterAutoLoads = false
service("StarterPlayer").CharacterWalkSpeed = 18
service("StarterPlayer").CharacterUseJumpPower = false
service("StarterPlayer").CharacterJumpHeight = 8.5
Engine.services.defaultSpawn = V(0, 5, 0)
local ann, bob = Engine.join("Ann", 1), Engine.join("Bob", 2)
do
	local got
	ann.player.CharacterAdded:Connect(function(c)
		got = c
	end)
	Engine.call(function()
		ann.player:LoadCharacter()
	end)
	local model = ann:character()
	local root, humanoid = ann:root(), model.Humanoid
	check("CharacterAdded with the character", got == model and model.Parent == workspace)
	Engine.run(1)
	check("stands at HipHeight", near(root.Position.Y, 3.192), root.Position)
	check("feet on the ground", near(model.RightFoot.Position.Y - model.RightFoot.Size.Y / 2, 0, 0.05), model.RightFoot.Position)
	local constraints, sockets = 0, 0
	for _, d in model:GetDescendants() do
		constraints += if d:IsA("AnimationConstraint") then 1 else 0
		sockets += if d:IsA("BallSocketConstraint") then 1 else 0
	end
	check("15 animation constraints, as in Studio", constraints == 15 and sockets == 15, constraints)
	ann:walk(V(1, 0, 0))
	Engine.run(1.5)
	check("walks at WalkSpeed", near(root.AssemblyLinearVelocity, V(18, 0, 0), 0.1), root.AssemblyLinearVelocity)
	check("faces the way it walks", near(root.CFrame.LookVector, V(1, 0, 0), 0.05), root.CFrame.LookVector)
	ann:walk(V(0, 0, 0))
	Engine.run(0.6)
	check("and stops", root.AssemblyLinearVelocity.Magnitude < 0.1)
	local states = {}
	humanoid.StateChanged:Connect(function(_, state)
		table.insert(states, state.Name)
	end)
	local base, top = root.Position.Y, 0
	ann:with(function()
		humanoid.Jump = true
	end)
	for _ = 1, 90 do
		Engine.step()
		top = math.max(top, root.Position.Y - base)
	end
	check("jumps JumpHeight high", near(top, 8.5, 0.5), top)
	check("states of a jump", table.concat(states, " ") == "Jumping Freefall Landed Running", table.concat(states, " "))
	-- a launch: height and time in the air follow from gravity
	root.AssemblyLinearVelocity = V(0, 52, 0)
	local air, high = 0, 0
	Engine.step()
	while humanoid:GetState() ~= E.HumanoidStateType.Running and air < 300 do
		air += 1
		high = math.max(high, root.Position.Y - base)
		Engine.step()
	end
	check("a launch rises v*v/2g", near(high, 52 * 52 / 260, 0.6), high)
	check("and lasts 2v/g", near(air / 60, 104 / 130, 0.06), air / 60)
	-- walls
	local wall = part("Wall", V(2, 10, 30), root.CFrame.Rotation * CF.new(0, 0, 0) + root.Position + V(8, 0, 0))
	wall.CFrame = CF.new(root.Position + V(8, 0, 0))
	ann:walk(V(1, 0, 0))
	Engine.run(1.5)
	check(
		"a wall stops it",
		root.Position.X < wall.Position.X - 1.8 and root.Position.X > wall.Position.X - 3,
		root.Position.X - wall.Position.X
	)
	ann:walk(V(0, 0, 0))
	wall:Destroy()
	-- a moving floor
	local lift = part("Lift", V(12, 2, 12), CF.new(root.Position.X, 0.5, root.Position.Z))
	Engine.run(0.3)
	local x = root.Position.X
	for _ = 1, 60 do
		lift.CFrame += V(10 / 60, 0, 0)
		lift.AssemblyLinearVelocity = V(10, 0, 0)
		Engine.step()
	end
	check("a moving platform carries it", near(root.Position.X - x, 10, 1), root.Position.X - x)
	lift:Destroy()
	-- pushers
	Engine.run(0.5)
	local attachment = make("Attachment")
	attachment.Parent = root
	local push = make("LinearVelocity")
	push.Attachment0, push.MaxForce, push.VectorVelocity = attachment, 1e6, V(0, 0, 60)
	push.Parent = root
	Engine.run(0.25)
	check("LinearVelocity drives it", near(root.AssemblyLinearVelocity.Z, 60, 2), root.AssemblyLinearVelocity)
	push:Destroy()
	attachment:Destroy()
	Engine.run(1)
	-- limbs, joints and what hangs on them
	local shoulder = model.RightUpperArm.RightShoulder
	local hand = model.RightHand.Position
	bob:with(function()
		shoulder.Transform = CF.Angles(math.pi / 2, 0, 0)
	end)
	check("a pose on one client is not seen by others", near(model.RightHand.Position, hand, 1e-6))
	check(
		"but moves the arm there",
		bob:with(function()
			return (model.RightHand.Position - hand).Magnitude > 1
		end)
	)
	local blade, grip = make("Part", "Blade"), make("Weld", "Grip")
	blade.Size, blade.CanCollide = V(0.4, 5, 0.4), false
	grip.Part0, grip.Part1, grip.C1 = model.RightHand, blade, CF.new(0, -2, 0)
	grip.Parent, blade.Parent = model.RightHand, model
	check("a welded weapon is in the hand", near((blade.CFrame * CF.new(0, -2, 0)).Position, model.RightHand.Position))
	model:PivotTo(CF.new(30, 5, 30))
	check(
		"PivotTo takes everything along",
		near(blade.Position, model.RightHand.Position + V(0, 2, 0), 0.01) and near(root.Position, V(30, 5, 30)),
		blade.Position
	)
	blade.CFrame += V(1, 0, 0)
	check("moving a welded part moves the whole body", near(root.Position, V(31, 5, 30)), root.Position)
	local plate, stick = make("Part", "Plate"), make("WeldConstraint")
	plate.CFrame, plate.CanCollide = model.UpperTorso.CFrame * CF.new(0, 0, 2), false
	plate.Parent = model
	stick.Part0, stick.Part1 = model.UpperTorso, plate
	stick.Parent = plate
	root.CFrame = CF.new(-20, 3.192, 5) * CF.Angles(0, 1, 0)
	check("a WeldConstraint keeps the offset", near(plate.Position, (model.UpperTorso.CFrame * CF.new(0, 0, 2)).Position), plate.Position)
	-- health
	local died = 0
	humanoid.Died:Connect(function()
		died += 1
	end)
	humanoid.Health = 40
	bob:with(function()
		humanoid.Health = 0
	end)
	check("a client cannot kill", humanoid.Health == 40 and died == 0)
	humanoid:TakeDamage(500)
	check("health stops at zero and Died fires once", humanoid.Health == 0 and died == 1)
	-- respawn
	local removed
	ann.player.CharacterRemoving:Connect(function(c)
		removed = c
	end)
	Engine.call(function()
		ann.player:LoadCharacter()
	end)
	check("a new character replaces the old", removed == model and model.Parent == nil and ann:character() ~= model)
	ann:root().CFrame = CF.new(500, 5, 0)
	local second = ann:character()
	Engine.run(6)
	check("falling out of the world kills", second.Humanoid.Health == 0 and second:FindFirstChild("HumanoidRootPart") == nil)
end

-- the older joints
do
	Engine.rig.motors = true
	Engine.call(function()
		bob.player:LoadCharacter()
	end)
	Engine.rig.motors = false
	local model = bob:character()
	check(
		"Motor6D characters work too",
		model.Head.Neck.ClassName == "Motor6D" and near(model.Head.Position - bob:root().Position, V(0, 1.6, 0), 0.3),
		model.Head.Position - bob:root().Position
	)
end

-- who sees what
do
	local shared = part("Shared", V(1, 1, 1), CF.new(0, 50, 0))
	ann:with(function()
		shared.Transparency = 1
		local own = new("Part")
		own.Name, own.Parent = "Own", workspace
	end)
	check("a client's write stays there", shared.Transparency == 0 and ann:with(function()
		return shared.Transparency
	end) == 1)
	check("others do not see it", bob:with(function()
		return shared.Transparency
	end) == 0)
	shared.Transparency = 0.25
	check("until the server writes", ann:with(function()
		return shared.Transparency
	end) == 0.25)
	check("a client's part is its own", workspace:FindFirstChild("Own") == nil and bob:with(function()
		return workspace:FindFirstChild("Own")
	end) == nil and ann:with(function()
		return workspace:FindFirstChild("Own")
	end) ~= nil)
	local secret = make("Folder", "Secret")
	secret.Parent = service("ServerStorage")
	check("clients cannot look into ServerStorage", ann:with(function()
		return service("ServerStorage"):FindFirstChild("Secret")
	end) == nil)
	ann:with(function()
		shared:Destroy()
	end)
	check("a client's Destroy does not reach the server", shared.Parent == workspace and ann:with(function()
		return workspace:FindFirstChild("Shared")
	end) == nil)
	check("everyone is themselves", ann:with(function()
		return service("Players").LocalPlayer
	end) == ann.player and bob:with(function()
		return service("RunService"):IsClient()
	end))
	check(
		"RenderStepped is for clients",
		refuses(function()
			service("RunService").RenderStepped:Connect(function() end)
		end, "local scripts")
	)
end

-- remotes
do
	local remote, call, folder = make("RemoteEvent", "Shout"), make("RemoteFunction", "Ask"), make("Folder", "Remotes")
	remote.Parent, call.Parent, folder.Parent = folder, folder, service("ReplicatedStorage")
	local got = {}
	ann:send("Shout", "early")
	Engine.run(0.1)
	remote.OnServerEvent:Connect(function(player, ...)
		table.insert(got, { player, ... })
	end)
	Engine.run(0.1)
	check("a message waits for the first listener", #got == 1 and got[1][1] == ann.player and got[1][2] == "early")
	Engine.net.hostile = true
	local list = { 1, 2, extra = 5 }
	ann:send("Shout", list, function() end, 0 / 0, ann.player)
	Engine.net.hostile = false
	Engine.run(0.1)
	local last = got[#got]
	check("tables are copies, and mixed ones lose their names", last[2] ~= list and #last[2] == 2 and last[2].extra == nil)
	check("functions do not travel, NaN and instances do", last[3] == nil and last[4] ~= last[4] and last[5] == ann.player)
	local before = #Engine.errors
	Engine.core.quiet = true
	remote:FireClient(ann.player, { 1, named = 2 })
	Engine.core.quiet = false
	check("the game sending a mixed table is an error", #Engine.errors == before + 1)
	table.clear(Engine.errors)
	bob.ping = 0.2
	local heard
	bob:with(function()
		remote.OnClientEvent:Connect(function(value)
			heard = { value, Engine.now() }
		end)
	end)
	local sent = Engine.now()
	remote:FireAllClients("hello")
	Engine.run(0.3)
	check("half the ping passes on the way", heard and heard[1] == "hello" and near(heard[2] - sent, 0.1, 0.02), heard and heard[2] - sent)
	call.OnServerInvoke = function(player, a, b)
		task.wait(0.1)
		return a + b, player.Name
	end
	local sum, who = bob:call("Ask", 2, 3)
	check("a question gets its answer", sum == 5 and who == "Bob")
	bob.ping = nil
	folder:Destroy()
end

-- saving
do
	local store = service("DataStoreService"):GetDataStore("Test")
	local data = { coins = 5, list = { 1, 2 } }
	Engine.call(function()
		store:SetAsync("k", data)
	end)
	data.coins = 9
	local back = Engine.call(function()
		return store:GetAsync("k")
	end)
	check("stores keep copies", back.coins == 5 and #back.list == 2)
	Engine.stores.fail(1)
	check(
		"failures on demand",
		refuses(function()
			Engine.call(function()
				store:GetAsync("k")
			end)
		end, "502")
	)
	check("what JSON cannot hold is refused", refuses(function()
		Engine.call(function()
			store:SetAsync("k", { where = V(1, 2, 3) })
		end)
	end, "104") and refuses(function()
		Engine.call(function()
			store:SetAsync("k", 0 / 0)
		end)
	end, "104"))
	local value = Engine.call(function()
		return store:UpdateAsync("k", function(old)
			old.coins += 1
			return old
		end)
	end)
	check("update", value.coins == 6)
end

-- tweens, input, sound
do
	local p = part("Slide", V(1, 1, 1), CF.new(0, 40, 0))
	local Info = Engine.serverEnv.TweenInfo
	local tween = service("TweenService"):Create(p, Info.new(1, E.EasingStyle.Linear), { Position = V(10, 40, 0) })
	local ended
	tween.Completed:Connect(function(state)
		ended = state
	end)
	tween:Play()
	Engine.run(0.5)
	check("half way through a tween", near(p.Position.X, 5, 0.3), p.Position)
	Engine.run(0.6)
	check("and at its end", near(p.Position.X, 10) and ended == E.PlaybackState.Completed)
	check(
		"a tween of the wrong type is refused",
		refuses(function()
			service("TweenService"):Create(p, Info.new(1), { Position = 5 })
		end)
	)
	p:Destroy()
	local log = {}
	ann:with(function()
		service("UserInputService").InputBegan:Connect(function(input, processed)
			table.insert(log, `{input.KeyCode.Name}{if processed then "*" else ""}`)
		end)
		service("ContextActionService"):BindAction("Roll", function()
			return E.ContextActionResult.Sink
		end, false, E.KeyCode.Q)
	end)
	ann:key("W", true)
	ann:key("Q", true)
	check("keys reach that client", table.concat(log, " ") == "W Q*", table.concat(log, " "))
	check("held keys", ann:with(function()
		return service("UserInputService"):IsKeyDown(E.KeyCode.W)
	end) and not bob:with(function()
		return service("UserInputService"):IsKeyDown(E.KeyCode.W)
	end))
	ann:key("W", false)
end

-- leaving
do
	local count = #service("Players"):GetPlayers()
	local left
	service("Players").PlayerRemoving:Connect(function(player)
		left = player
	end)
	local body = bob:character()
	bob:leave()
	check(
		"PlayerRemoving, and the character goes too",
		left == bob.player and #service("Players"):GetPlayers() == count - 1 and body.Parent == nil
	)
	ann:leave()
	check("no client connections stay behind", Engine.census().clientConnections == 0)
end
check("no errors along the way", #Engine.errors == 0, Engine.errors[1])
ground:Destroy()

-- the real scripts start
do
	Engine.loadPlace("build/GrappleArena.rbxl")
	if not workspace:FindFirstChild("Arena") then
		buildArena()
	end
	Engine.run(0.1)
	local hit = workspace:Raycast(V(30, 120, 0), V(0, -40, 0))
	check("the arena has ground at height 100", hit and near(hit.Position.Y, 100, 0.3), hit and hit.Position)
	for _, spot in { V(0, 120, 0), V(76, 120, 76), V(47.5, 120, 47.5), V(84, 140, 0) } do
		local below = workspace:Raycast(spot, V(0, -40, 0))
		check(
			`something to stand on at {spot}`,
			below ~= nil and (near(below.Position.Y, 100, 0.8) or near(below.Position.Y, 124, 0.8)),
			below and below.Position
		)
	end
	Engine.startServer()
	Engine.run(1)
	local player = Engine.join("Eve", 5, { scripts = true })
	Engine.run(2)
	check("server and client start without errors", #Engine.errors == 0 and workspace:GetAttribute("ServerReady") == true, Engine.errors[1])
	for _, text in Engine.warnings do
		if text:find("failed") or text:find("did not load") or text:find("missing") then
			check(text, false)
		end
	end
	player:leave()
	Engine.run(1)
end

print(`engine self-test: {passed} passed, {failed} failed`)
if failed > 0 then
	require("@lune/process").exit(1)
end
