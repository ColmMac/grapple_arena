--[[
	lune run tests/movement : limbs, poses, swing directions and the touch layout, without Roblox.
	The poses are checked by building the rig back up from the joint transforms, the way Roblox does it.
]]
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local Vector3, CFrame = roblox.Vector3, roblox.CFrame

-- A require for the project's modules: `script`, `game` and folders are paths that can be walked ---------------
local loaded = {}
local place, fetch
function place(path)
	return setmetatable({ path = path }, {
		__index = function(_, key)
			if key == "Parent" then
				return place((path:gsub("/[^/]+$", "")))
			elseif key == "WaitForChild" or key == "FindFirstChild" then
				return function(_, name)
					return place(`{path}/{name}`)
				end
			end
			return place(`{path}/{key}`)
		end,
	})
end
local game = {
	GetService = function(_, name)
		return place(if name == "ReplicatedStorage" then "storage" else name)
	end,
}
function fetch(module)
	local path = module.path:gsub("^storage/Shared", "src/shared")
	if not loaded[path] then
		local environment = setmetatable({
			script = place(path),
			game = game,
			require = fetch,
			Vector3 = Vector3,
			CFrame = CFrame,
			Color3 = roblox.Color3,
			typeof = typeof,
		}, { __index = getfenv() })
		loaded[path] = { luau.load(fs.readFile(path .. ".luau"), { debugName = path, environment = environment })() }
	end
	return loaded[path][1]
end
local function use(path)
	return fetch(place(path))
end

local IK = use("src/client/Controllers/Animation/IK")
local Skeleton = use("src/client/Controllers/Animation/Skeleton")
local Poses = use("src/client/Controllers/Animation/Poses")
local SwingInput = use("src/client/Controllers/Animation/SwingInput")
local TouchLayout = use("src/client/Controllers/Animation/TouchLayout")
local Swing = use("src/shared/Util/Swing")
local WeaponConfig = use("src/shared/WeaponConfig")

local failed, passed = 0, 0
local function check(ok, text)
	if ok then
		passed += 1
	else
		failed += 1
		if failed <= 25 then
			print("FAIL " .. text)
		end
	end
end
local function finite(cf)
	for _, value in { cf:GetComponents() } do
		if value ~= value or math.abs(value) > 1e5 then
			return false
		end
	end
	return true
end
local function degrees(a, b)
	return math.deg(math.acos(math.clamp(a.Unit:Dot(b.Unit), -1, 1)))
end

-- The default R15 body: part, parent, attachment in the parent, attachment in the part -------------------------
local LINKS = {
	{ "Root", "LowerTorso", "HumanoidRootPart", Vector3.new(0, -1, 0), Vector3.new(0, -0.2, 0) },
	{ "Waist", "UpperTorso", "LowerTorso", Vector3.new(0, 0.2, 0), Vector3.new(0, -0.849, 0) },
	{ "Neck", "Head", "UpperTorso", Vector3.new(0, 0.849, 0), Vector3.new(0, -0.576, 0) },
}
for side, sign in { Right = 1, Left = -1 } do
	for _, link in
		{
			{ "Shoulder", "UpperArm", "UpperTorso", Vector3.new(0.972 * sign, 0.598, 0), Vector3.new(-0.501 * sign, 0.419, 0) },
			{ "Elbow", "LowerArm", side .. "UpperArm", Vector3.new(0, -0.355, 0), Vector3.new(0, 0.275, 0) },
			{ "Wrist", "Hand", side .. "LowerArm", Vector3.new(0, -0.532, 0), Vector3.new(0, 0.132, 0) },
			{ "Hip", "UpperLeg", "LowerTorso", Vector3.new(0.498 * sign, -0.2, 0), Vector3.new(0, 0.471, 0) },
			{ "Knee", "LowerLeg", side .. "UpperLeg", Vector3.new(0, -0.401, 0), Vector3.new(0, 0.379, 0) },
			{ "Ankle", "Foot", side .. "LowerLeg", Vector3.new(0, -0.548, 0), Vector3.new(0, 0.102, 0) },
		}
	do
		table.insert(LINKS, { side .. link[1], side .. link[2], link[3], link[4], link[5] })
	end
end
-- scale: other avatars; turned: attachments that are not square to their parts
-- lengths: how far the weapon reaches from the handle: tip, butt, tip of the second one, cutting edge
local function rig(scale, turned, free, lengths)
	local joints = {}
	for i, link in LINKS do
		local twist = if turned then CFrame.Angles(0.3 * math.sin(i), 0.2 * i, -0.1 * i) else CFrame.new()
		joints[link[1]] = Skeleton.joint(CFrame.new(link[4] * scale) * twist, CFrame.new(link[5] * scale) * twist)
	end
	local grip = { c0 = Skeleton.DEFAULT_GRIP.c0, c1 = CFrame.new(0, 0.2, 0), free = free }
	return Skeleton.spec(joints, grip, grip, -0.9, lengths)
end
local function build(spec, transforms)
	local parts = { HumanoidRootPart = CFrame.new() }
	for _, link in LINKS do
		local joint = spec.joints[link[1]]
		parts[link[2]] = parts[link[3]] * joint.c0 * transforms[link[1]] * joint.c1:Inverse()
	end
	local grip = spec.grip
	parts.Weapon = parts.RightHand * grip.c0 * (transforms.WeaponGrip or CFrame.new()) * grip.c1:Inverse()
	parts.Offhand = parts.LeftHand * grip.c0 * (transforms.OffhandGrip or CFrame.new()) * grip.c1:Inverse()
	return parts
end

-- Inverse kinematics --------------------------------------------------------------------------------------------
do
	local random = { seed = 7 }
	local function roll(low, high)
		random.seed = (random.seed * 16807) % 2147483647
		return low + (high - low) * random.seed / 2147483647
	end
	local limbs = {
		arm = IK.limb(Vector3.new(-0.501, 0.419, 0), Vector3.new(0, -0.355, 0), Vector3.new(0, 0.275, 0), Vector3.new(0, -0.532, 0), 1),
		leg = IK.limb(Vector3.new(0, 0.471, 0), Vector3.new(0, -0.401, 0), Vector3.new(0, 0.379, 0), Vector3.new(0, -0.548, 0), -1),
		crooked = IK.limb(
			Vector3.new(0.3, 0.4, 0.1),
			Vector3.new(0.1, -0.4, -0.05),
			Vector3.new(-0.1, 0.3, 0.08),
			Vector3.new(0.05, -0.5, 0),
			1
		),
	}
	local ends = {
		arm = { Vector3.new(0, -0.355, 0), Vector3.new(0, -0.532, 0) },
		leg = { Vector3.new(0, -0.401, 0), Vector3.new(0, -0.548, 0) },
		crooked = { Vector3.new(0.1, -0.4, -0.05), Vector3.new(0.05, -0.5, 0) },
	}
	for name, limb in limbs do
		local reach = IK.reach(limb)
		local shortest = math.sqrt((math.abs(limb.a - limb.b) * 1.05 + 0.06) ^ 2 + limb.side ^ 2)
		for _ = 1, 3000 do
			local from = Vector3.new(roll(-3, 3), roll(-3, 3), roll(-3, 3))
			local way = Vector3.new(roll(-1, 1), roll(-1, 1), roll(-1, 1))
			local distance = roll(shortest, reach)
			local target = from + way.Unit * distance
			local pole = Vector3.new(roll(-1, 1), roll(-1, 1), roll(-1, 1))
			local upper, lower, reached = IK.solve(limb, from, target, pole)
			check(finite(upper) and finite(lower), `{name}: not a number`)
			check(
				(lower * ends[name][2] - target).Magnitude < 0.01,
				`{name}: the end misses a target it can reach by {(lower * ends[name][2] - target).Magnitude}`
			)
			check((reached - target).Magnitude < 0.01, `{name}: says it reached somewhere else`)
			check((upper * limb.upperJoint - from).Magnitude < 0.01, `{name}: leaves its first joint`)
			check((upper * ends[name][1] - lower * limb.lowerJoint).Magnitude < 0.01, `{name}: comes apart in the middle`)
		end
		-- targets that make no sense must not break it either
		for _, target in { Vector3.zero, Vector3.new(0, 1e-6, 0), Vector3.new(500, 3, 2), Vector3.new(0, 0.2, 0), Vector3.new(0, -5, 0) } do
			for _, pole in { Vector3.zero, Vector3.yAxis, -Vector3.yAxis, Vector3.new(500, 3, 2) } do
				local upper, lower, reached = IK.solve(limb, Vector3.zero, target, pole)
				check(finite(upper) and finite(lower) and reached == reached, `{name}: not a number for {target} {pole}`)
				check((upper * ends[name][1] - lower * limb.lowerJoint).Magnitude < 0.01, `{name}: comes apart for {target} {pole}`)
			end
		end
	end
	-- elbows bend backwards, knees forwards
	local arm = IK.solve(limbs.arm, Vector3.zero, Vector3.new(0.5, 0, -1.2), Vector3.new(0, -1, 0.3))
	check((arm * Vector3.new(0, -0.355, 0)).Y < -0.2, "an elbow does not follow its pole")
	local thigh, shin = IK.solve(limbs.leg, Vector3.zero, Vector3.new(0, -1.5, 0), Vector3.new(0, 0, -1))
	check((thigh * Vector3.new(0, -0.401, 0)).Z < -0.1, "a knee does not point ahead")
	check(shin.LookVector.Z < -0.5, "a shin is back to front")
end

-- The blade on screen is the blade that hits --------------------------------------------------------------------
local worst = 0
do
	local bodies = { rig(1, false, true), rig(1.35, false, true), rig(0.7, true, true), rig(1, false, false) }
	local body, transforms = Skeleton.body(), {}
	local aims = { CFrame.new(), CFrame.fromOrientation(0.4, 0.7, 0), CFrame.fromOrientation(-0.5, -1.4, 0) }
	for _, weapon in WeaponConfig.Order do
		local dual = Poses.style(weapon).dual
		for _, kind in { "Light", "Heavy", "Charged", "Special" } do
			local def = WeaponConfig.attack(weapon, kind, if kind == "Charged" then 0.6 else 1)
			for turn = 0, 23 do
				local angle = -math.pi + turn * math.pi / 12
				for combo = 1, if kind == "Light" then 3 else 1 do
					local attack = Poses.newAttack(weapon, kind, def, angle, combo)
					for i = 0, 10 do
						local s = i / 10
						local spec = bodies[(turn + i) % #bodies + 1]
						local aim = aims[(turn + combo + i) % #aims + 1]
						local weight = Poses.attack(attack, def.windup + s * def.active, 1.3, aim, 12, body)
						Skeleton.solve(spec, body, dual, transforms)
						local parts = build(spec, transforms)
						local blade = if attack.hand == "Left" then parts.Offhand else parts.Weapon
						local off = degrees(blade.UpVector, aim:VectorToWorldSpace((Swing.blade(def, angle, s))))
						worst = math.max(worst, off)
						check(weight == 1, `{weapon} {kind}: only {weight} of the pose is used while it can hit`)
						check(off < 0.5, `{weapon} {kind} {math.deg(angle)} deg at {s}: the blade is {off} degrees off`)
						for name, part in parts do
							check(finite(part), `{weapon} {kind}: {name} is not a number`)
						end
						check(parts.Head.UpVector.Y > -0.2, `{weapon} {kind}: head upside down`)
					end
					-- no jump where the wind-up hands over to the swing, or the swing to the recovery
					for _, at in { def.windup, def.windup + def.active } do
						Poses.attack(attack, at - 0.0005, 1, aims[1], 0, body)
						local spun = CFrame.Angles(0, body.spin, 0)
						local before = spun * (if attack.hand == "Left" then body.off else body.main)
						Poses.attack(attack, at + 0.0005, 1, aims[1], 0, body)
						spun = CFrame.Angles(0, body.spin, 0)
						local after = spun * (if attack.hand == "Left" then body.off else body.main)
						check(
							degrees(before.UpVector, after.UpVector) < 4,
							`{weapon} {kind} {math.deg(angle)}: the blade jumps {degrees(before.UpVector, after.UpVector)}`
						)
						check((before.Position - after.Position).Magnitude < 0.2, `{weapon} {kind} {math.deg(angle)}: the hands jump`)
					end
				end
			end
		end
	end
end

-- Every other pose is made of numbers, and hands stay on the weapon ----------------------------------------------
do
	local spec, body, transforms = rig(1, false, true), Skeleton.body(), {}
	local function sound(name, weapon)
		Skeleton.solve(spec, body, Poses.style(weapon).dual, transforms)
		for part, cf in build(spec, transforms) do
			check(finite(cf), `{weapon} {name}: {part} is not a number`)
		end
	end
	for _, weapon in WeaponConfig.Order do
		local motion = Poses.motion()
		for i = 0, 60 do
			local way = i * 0.7
			motion.time, motion.phase, motion.speed, motion.run = i * 0.13, i * 0.4, (i % 5) * 7, (i % 3) / 2
			motion.velocity = Vector3.new(math.cos(way), 0, math.sin(way)) * motion.speed
			motion.air, motion.rise, motion.squash = (i % 4) / 3, 50 - i * 2, (i % 7) / 7
			motion.aimYaw, motion.aimPitch = math.sin(i) * 3, math.cos(i)
			Poses.stand(weapon, motion, body)
			sound("stand", weapon)
			Poses.block(weapon, motion, body)
			sound("block", weapon)
			local flat = Vector3.new(math.cos(way), 0, math.sin(way))
			Poses.dash(weapon, flat, i / 60, body)
			sound("dash", weapon)
			local to = Vector3.new(math.cos(way), math.sin(i * 0.3), math.sin(way)).Unit
			Poses.swing(weapon, to, flat * i, i * 0.1, body)
			sound("swing", weapon)
			Poses.stun(weapon, i * 0.1, body)
			sound("stun", weapon)
			Poses.slide(weapon, flat, i * 2, i * 0.1, body)
			sound("slide", weapon)
			Poses.tuck(weapon, body)
			body.flip = -i / 60 * 2 * math.pi
			sound("flip", weapon)
			body.flip = 0
			Poses.launched(flat * i * 2 + Vector3.new(0, 30 - i, 0), i / 60, i * 0.1, body)
			sound("launched", weapon)
			Poses.fallen(flat, i / 50, 2.4, body)
			sound("fallen", weapon)
			Poses.victory(weapon, i * 0.1, body)
			sound("victory", weapon)
			Poses.inspect(weapon, i * 0.05, body)
			sound("inspect", weapon)
			for _, style in { "Spin", "Salute", "Toss", "Flourish" } do
				Poses.inspect(weapon, i * 0.05, body, style)
				sound(`inspect {style}`, weapon)
			end
			local attack = Poses.newAttack(weapon, "Charged", WeaponConfig.attack(weapon, "Charged", 1), way, 1)
			Poses.hold(attack, i * 0.04, i * 0.1, CFrame.new(), 0, body)
			sound("hold", weapon)
		end
	end
	-- feet of a standing fighter are on the ground
	Poses.stand("Greatsword", Poses.motion(), body)
	Skeleton.solve(spec, body, false, transforms)
	local parts = build(spec, transforms)
	for _, foot in { "RightFoot", "LeftFoot" } do
		check(math.abs(parts[foot].Position.Y + 2.901) < 0.02, `{foot} of a standing fighter is at {parts[foot].Position.Y}`)
	end
	-- Nothing goes through the ground at rest, walking or running, and a swing leaves its path only where the ground is in the way
	local SIZES = {
		Greatsword = { 7.6, 2.4, 3, 1 },
		DualDaggers = { 3.4, 1.1, 3.4, 0.6 },
		Spear = { 10.6, 5, 3, 1 },
		BattleAxe = { 7.2, 2.6, 3, 2.2 },
	}
	local FLOOR = -3.192
	for weapon, lengths in SIZES do
		local held, dual = rig(1, false, true, lengths), Poses.style(weapon).dual
		body.floor = FLOOR
		local motion = Poses.motion()
		for i = 0, 160 do
			motion.time, motion.phase = i * 0.17, i * 0.37
			motion.speed, motion.run = (i % 4) * 8, math.max(i % 4 - 2, 0)
			motion.velocity = Vector3.new(math.sin(i // 16), 0, -math.cos(i // 16)) * motion.speed
			motion.squash = if i % 9 == 0 then 0.6 else 0
			Poses.stand(weapon, motion, body)
			Skeleton.solve(held, body, dual, transforms)
			local placed = build(held, transforms)
			local tip, butt = placed.Weapon * Vector3.new(0, lengths[1], 0), placed.Weapon * Vector3.new(0, -lengths[2], 0)
			local lowest = math.min(tip.Y, butt.Y, if dual then (placed.Offhand * Vector3.new(0, lengths[3], 0)).Y else 0)
			-- deep in the knees after a fall there is less room: it may scrape the ground for a moment
			check(lowest > FLOOR - 0.05 - 0.2 * motion.squash, `{weapon} is {FLOOR - lowest} studs in the ground at speed {motion.speed}`)
		end
		-- a slide is close to the ground, but not in it
		for i = 0, 47 do
			local way = i * math.pi / 12
			Poses.slide(weapon, Vector3.new(math.sin(way), 0, -math.cos(way)), 20 + i * 1.6, i * 0.13, body)
			Skeleton.solve(held, body, dual, transforms)
			local placed = build(held, transforms)
			local where = `{weapon} sliding towards {i % 24 * 15}`
			local tip, butt = placed.Weapon * Vector3.new(0, lengths[1], 0), placed.Weapon * Vector3.new(0, -lengths[2], 0)
			check(math.min(tip.Y, butt.Y) > FLOOR - 0.05, `{where}: the weapon is in the ground`)
			for _, name in { "RightFoot", "LeftFoot", "LowerTorso", "LeftHand", "RightHand", "RightLowerLeg", "LeftLowerLeg" } do
				check(placed[name].Position.Y > FLOOR + 0.1, `{where}: {name} is in the ground, at {placed[name].Position.Y}`)
			end
			check(placed.LowerTorso.Position.Y < -1.9, `{where}: the hips are too high`)
			local ahead = Vector3.new(math.sin(way), 0, -math.cos(way))
			local first = math.max(placed.RightFoot.Position:Dot(ahead), placed.LeftFoot.Position:Dot(ahead))
			check(first > placed.Head.Position:Dot(ahead) + 0.8, `{where}: the feet do not lead`)
		end
		-- a flip begins and ends upright, and is upside down half way
		Poses.tuck(weapon, body)
		for k, up in { [0] = 1, [0.5] = -1, [1] = 1 } do
			body.flip = -2 * math.pi * k
			body.rootPitch = 0
			Skeleton.solve(held, body, dual, transforms)
			check(build(held, transforms).LowerTorso.UpVector.Y * up > 0.95, `{weapon}: a flip at {k}`)
		end
		body.flip = 0
		for _, kind in { "Light", "Heavy", "Charged", "Special" } do
			local def = WeaponConfig.attack(weapon, kind, 1)
			for turn = 0, 15 do
				local angle = -math.pi + turn * math.pi / 8
				local attack = Poses.newAttack(weapon, kind, def, angle, 1)
				for i = 0, 10 do
					Poses.attack(attack, def.windup + i / 10 * def.active, 1.3, CFrame.new(), 0, body)
					Skeleton.solve(held, body, dual, transforms)
					local placed = build(held, transforms)
					local left = attack.hand == "Left"
					local blade, reach = if left then placed.Offhand else placed.Weapon, if left then lengths[3] else lengths[1]
					local want = Swing.blade(def, angle, i / 10)
					local free = blade.Y + math.min(want.Y, 0) * (reach + lengths[2]) - lengths[4] > FLOOR
					local clear = blade.Y - math.max(want.Y, 0) * (reach + lengths[2]) > FLOOR
					check(finite(blade), `{weapon} {kind}: not a number near the ground`)
					if free and clear then
						check(degrees(blade.UpVector, want) < 0.5, `{weapon} {kind} {math.deg(angle)}: off its path well above the ground`)
					end
				end
			end
		end
		body.floor = -1e3
	end
	-- a rig with a missing joint is refused, not guessed at
	local joints = table.clone(spec.joints)
	joints.LeftKnee = nil
	check(Skeleton.spec(joints) == nil, "a rig without a knee is accepted")
end

-- Swing direction from the mouse --------------------------------------------------------------------------------
do
	local function near(a, b)
		local off = (a - b + math.pi) % (2 * math.pi) - math.pi
		return math.abs(off) < 0.05
	end
	for turn = 0, 23 do
		local angle = -math.pi + turn * math.pi / 12
		local trail, chooser = SwingInput.trail(), SwingInput.chooser()
		for i = 1, 8 do
			SwingInput.push(trail, 10 + i / 120, math.cos(angle) * 5, -math.sin(angle) * 5) -- the mouse's Y grows downwards
		end
		local got = SwingInput.press(chooser, trail, 10 + 8 / 120)
		check(got ~= nil and near(got, angle), `mouse towards {math.deg(angle)} swings towards {got and math.deg(got)}`)
	end
	-- old movement is forgotten, new movement wins
	local trail, chooser = SwingInput.trail(), SwingInput.chooser()
	SwingInput.push(trail, 1, 60, 0)
	check(SwingInput.read(trail, 1.5) == nil, "movement of half a second ago still counts")
	SwingInput.push(trail, 2, 30, 0)
	SwingInput.push(trail, 2.09, 0, -30)
	local latest = SwingInput.read(trail, 2.1)
	check(latest ~= nil and math.sin(latest) > 0.95, "the latest movement does not win")
	-- a click before the drag waits for it
	trail, chooser = SwingInput.trail(), SwingInput.chooser()
	check(
		SwingInput.press(chooser, trail, 5) == nil and SwingInput.waiting(chooser, trail, 5.01) == nil,
		"a still mouse should wait for a drag"
	)
	SwingInput.push(trail, 5.02, 0, 25)
	local dragged = SwingInput.waiting(chooser, trail, 5.021)
	check(dragged ~= nil and near(dragged, -math.pi / 2), "a drag just after the click is not used")
	check(SwingInput.waiting(chooser, trail, 5.03) == nil, "one click gives two swings")
	-- plain clicks alternate, and none waits longer than 70 ms
	local now, side = 20, nil
	SwingInput.clear(trail)
	for i = 1, 8 do
		check(SwingInput.press(chooser, trail, now) == nil, "a still mouse gives a direction")
		local angle = SwingInput.waiting(chooser, trail, now + 0.07)
		check(angle ~= nil, "a plain click waits longer than 70 ms")
		local this = math.cos(angle or 0) > 0
		check(math.abs(math.cos(angle or 0)) > 0.8, "a plain click is not sideways")
		check(side == nil or this ~= side, `plain click {i} goes to the same side as the one before`)
		side = this
		now += 0.5
	end
	-- after a drag to the right the next plain click goes left
	SwingInput.push(trail, 40, 40, 0)
	SwingInput.press(chooser, trail, 40)
	SwingInput.press(chooser, trail, 41)
	check(math.cos(SwingInput.waiting(chooser, trail, 41.07) or 0) < 0, "a plain click after a swing to the right does not go left")
	check(
		near(SwingInput.fromKeys(0, 1) or 0, math.pi / 2) and near(SwingInput.fromKeys(-1, 0) or 0, math.pi),
		"walking keys give the wrong direction"
	)
	check(SwingInput.fromKeys(0, 0) == nil, "no keys should give no direction")
end

-- Touch layout --------------------------------------------------------------------------------------------------
do
	local function test(layout, label)
		for name, spot in layout.buttons do
			local half = spot.size / 2
			check(spot.x - half >= 0 and spot.y - half >= 0, `{label}: {name} leaves the screen at the top or left`)
			check(
				spot.x + half <= layout.width and spot.y + half <= layout.height,
				`{label}: {name} leaves the screen at the bottom or right`
			)
			check(spot.size >= 36, `{label}: {name} is only {spot.size} pixels`)
			check(TouchLayout.hit(layout, spot.x, spot.y) == name, `{label}: the middle of {name} is not {name}`)
			for other, there in layout.buttons do
				check(other == name or not TouchLayout.overlaps(spot, there), `{label}: {name} lies on {other}`)
			end
		end
	end
	for _, size in { { 568, 320 }, { 640, 360 }, { 667, 375 }, { 812, 375 }, { 1024, 768 }, { 1366, 1024 } } do
		for _, scale in { 0.7, 1, 1.4 } do
			local label = `{size[1]}x{size[2]} at {scale}`
			local layout = TouchLayout.compute(size[1], size[2], scale)
			test(layout, label)
			local stick = layout.stick
			check(stick.x - stick.size / 2 >= 0 and stick.y + stick.size / 2 <= size[2], `{label}: the stick leaves the screen`)
			for name, spot in layout.buttons do
				check(spot.x - spot.size / 2 > layout.stickArea, `{label}: {name} reaches into the stick's side`)
			end
			-- dragging buttons about never makes them overlap
			for i, name in TouchLayout.ORDER do
				TouchLayout.move(layout, name, size[1] * ((i * 0.37) % 1), size[2] * ((i * 0.61) % 1))
				test(layout, label .. " moved")
			end
			TouchLayout.move(layout, "Jump", layout.buttons.Attack.x, layout.buttons.Attack.y)
			test(layout, label .. " dropped on another")
			-- and what is saved comes back
			local saved = {}
			for _, name in TouchLayout.ORDER do
				saved[name] = TouchLayout.share(layout, name)
			end
			local again = TouchLayout.compute(size[1], size[2], scale, saved)
			for name, spot in layout.buttons do
				check(
					math.abs(again.buttons[name].x - spot.x) < 2 and math.abs(again.buttons[name].y - spot.y) < 2,
					`{label}: {name} is not restored`
				)
			end
		end
	end
	-- rubbish in the saved settings is ignored
	local odd = TouchLayout.compute(812, 375, 1, { Jump = { 0 / 0, 2 }, Dash = "x", Heavy = { 9, -4 } })
	check(odd.buttons.Heavy.x <= 812 and odd.buttons.Jump.x == odd.buttons.Jump.x, "a broken saved layout breaks the buttons")
end

print(`{passed} of {passed + failed} checks passed; the blade is at most {string.format("%.3f", worst)} degrees off`)
if failed > 0 then
	process.exit(1)
end
