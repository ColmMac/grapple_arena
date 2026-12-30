--!nocheck
--[[
	lune run tests/combat            the rules of fighting: blade paths, knockback, guard, stun, credit, weapon numbers
	lune run tests/combat balance    prints the tables of docs/BALANCE.md

	The modules under test are pure, so they run here exactly as they do in the game. Only `require` is ours: it reads the
	files from src/shared.
]]
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local Vector3, CFrame = roblox.Vector3, roblox.CFrame

-- loading -----------------------------------------------------------------------------------------
-- script.Parent.Parent.Types and the like: a path that is built up by indexing
local loaded = {}
local function node(path)
	return setmetatable({ path = path }, {
		__index = function(self, key)
			if key == "Parent" then
				return node((rawget(self, "path"):match("^(.*)/[^/]+$")))
			end
			return node(`{rawget(self, "path")}/{key}`)
		end,
	})
end
local function load(path)
	if loaded[path] == nil then
		local environment = {
			script = node(path),
			require = function(target)
				return load(rawget(target, "path"))
			end,
		}
		for _, name in { "Vector3", "CFrame", "Color3", "Enum" } do
			environment[name] = roblox[name]
		end
		environment.typeof = typeof
		loaded[path] = luau.load(luau.compile(fs.readFile(path .. ".luau")), { debugName = path, environment = environment })()
	end
	return loaded[path]
end
local Swing = load("src/shared/Util/Swing")
local Rules = load("src/shared/Util/CombatRules")
local Credit = load("src/shared/Util/Credit")
local Weapons = load("src/shared/WeaponConfig")
local Config = load("src/shared/GameConfig")

local GRAVITY, APOTHEM = 130, 48
local RESIST = 80 * Config.Movement.LaunchedControl -- how hard a launched fighter can lean against the flight

-- balance tables ----------------------------------------------------------------------------------
local ATTACKS = { "light", "heavy", "charged", "special" }

-- The launch from a blow dead ahead by a sideways swing (a slam always comes down), with the victim at this health
local function launchOf(def, health)
	local angle = if def.shock then -math.pi / 2 else 0
	local s = 0.5
	if def.motion == "Spin" then
		s = 1
	end
	local blade = Swing.travel(def, angle, s)
	if def.motion == "Spin" then
		blade = Vector3.new(1, 0, 0)
	end
	return Rules.scaled(Rules.launch(Vector3.new(0, 0, -1), blade, def.knockback, def.lift), Rules.missingHealth(health))
end
local function shockOf(def, health)
	local v = Rules.launch(Vector3.new(0, 0, -1), Vector3.zero, def.shock.knockback, def.shock.lift)
	return Rules.scaled(v, Rules.missingHealth(health))
end
-- Total damage one target can take from one use of it
local function total(def)
	return def.damage * Swing.maxHits(def)
end
local function length(def)
	return def.windup + def.active + def.recovery
end
-- Repeated light attacks on somebody who does nothing: damage a second, hits and seconds until they are out
local function lights(weapon)
	local sum, period = 0, length(weapon.light)
	for i = 1, #Config.Fighter.ComboDamage do
		sum += Rules.damage(weapon.light.damage * Rules.comboDamage(i), false)
	end
	local dealt, hits = 0, 0
	while dealt < Config.Fighter.Health do
		hits += 1
		dealt += Rules.damage(weapon.light.damage * Rules.comboDamage((hits - 1) % #Config.Fighter.ComboDamage + 1), false)
	end
	return sum / (period * #Config.Fighter.ComboDamage), hits, (hits - 1) * period + weapon.light.windup
end
-- The most health at which this launch carries somebody `room` studs, even if they lean against it. nil: never.
local function ringOutHealth(launch, room)
	for health = 100, 1, -1 do
		if Rules.flight(launch(health), GRAVITY, RESIST) >= room then
			return health
		end
	end
	return nil
end

local function balance()
	local function row(...)
		print("| " .. table.concat({ ... }, " | ") .. " |")
	end
	local function n(x, digits)
		return string.format(`%.{digits or 0}f`, x)
	end
	print("### Speed and damage\n")
	row("Weapon", "Attack", "Damage", "Wind-up", "Active", "Recovery", "Total s", "Reach", "Stun", "Guard damage")
	row("---", "---", "---", "---", "---", "---", "---", "---", "---", "---")
	for _, id in Weapons.Order do
		local weapon = Weapons.Weapons[id]
		for _, name in ATTACKS do
			local def = weapon[name]
			local damage = if def.rehit
				then `{def.damage} x {Swing.maxHits(def)}`
				elseif def.shock then `{def.damage}, ring {def.shock.damage}`
				else tostring(def.damage)
			row(
				weapon.name,
				if def.name then def.name else name,
				damage,
				n(def.windup, 2),
				n(def.active, 2),
				n(def.recovery, 2),
				n(length(def), 2),
				n(def.range, 1),
				n(def.hitstun, 2),
				n(def.guardDamage)
			)
		end
	end
	print("\n### Light attacks on a target that does nothing\n")
	row("Weapon", "Damage a second", "Hits to eliminate", "Seconds to eliminate", "Blocks until the guard breaks")
	row("---", "---", "---", "---", "---")
	for _, id in Weapons.Order do
		local weapon = Weapons.Weapons[id]
		local dps, hits, seconds = lights(weapon)
		row(weapon.name, n(dps, 1), n(hits), n(seconds, 1), n(math.ceil(Config.Guard.Max / weapon.light.guardDamage)))
	end
	print("\n### Launches\n")
	row("Weapon", "Attack", "Flight at 100 / 60 / 20 health", "Leaning against it", "Out from 8 studs", "From 24", "From the middle (48)")
	row("---", "---", "---", "---", "---", "---", "---")
	for _, id in Weapons.Order do
		local weapon = Weapons.Weapons[id]
		local function add(label, launch)
			local free, leaning = {}, {}
			for _, health in { 100, 60, 20 } do
				table.insert(free, n((Rules.flight(launch(health), GRAVITY))))
				table.insert(leaning, n((Rules.flight(launch(health), GRAVITY, RESIST))))
			end
			local out = {}
			for _, room in { 8, APOTHEM / 2, APOTHEM } do
				local health = ringOutHealth(launch, room)
				table.insert(out, if health == 100 then "always" elseif health then `under {health + 1} health` else "never")
			end
			row(weapon.name, label, table.concat(free, " / "), table.concat(leaning, " / "), table.unpack(out))
		end
		for _, name in ATTACKS do
			local def = weapon[name]
			add(def.name or name, function(health)
				return launchOf(def, health)
			end)
			if def.shock then
				add(`{def.name}, ring`, function(health)
					return shockOf(def, health)
				end)
			end
		end
	end
end
if process.args[1] == "balance" then
	balance()
	process.exit(0)
end

-- checks --------------------------------------------------------------------------------------------
local passed, failed = 0, 0
local function check(name, ok, info)
	if ok then
		passed += 1
	else
		failed += 1
		print(`  FAIL {name}  {if info == nil then "" else tostring(info)}`)
	end
end
local function near(a, b, slack)
	return math.abs(a - b) <= (slack or 1e-3)
end
local function section(name)
	print(name)
end

-- A whole attack at a frame rate, the way HitboxService does it: both ends of every piece are worked out for their own moment.
-- Returns body index -> number of hits, and the touches.
local function run(def, angle, fps, bodies, options)
	options = options or {}
	local origin, yaw, pitch = options.at or Vector3.new(0, 100, 0), options.yaw or 0, options.pitch or 0
	local velocity, drift = options.velocity or Vector3.zero, options.drift
	local log, hits, touches = {}, {}, {}
	local time, last = options.offset or 0, 0
	local function at(s)
		local seconds, places = s * def.active, bodies
		if drift then
			places = {}
			for i, body in bodies do
				places[i] = body + drift[i] * seconds
			end
		end
		return Swing.frame(origin + velocity * seconds, yaw, pitch), places
	end
	local from, before = at(0)
	while last < 1 do
		time += 1 / fps
		local s = math.min(time / def.active, 1)
		local to, after = at(s)
		for _, contact in Swing.sweep(def, angle, from, to, last, s, before, after, nil, log) do
			hits[contact.index] = (hits[contact.index] or 0) + 1
			table.insert(touches, contact)
		end
		last, from, before = s, to, after
	end
	return hits, touches
end
-- How near the blade is to somebody at one moment of a swing, less its reach: below 0 it touches
local function gap(def, angle, body, velocity, drift, s)
	local seconds = s * def.active
	local frame = Swing.frame(Vector3.new(0, 100, 0) + velocity * seconds, 0, 0)
	local place, up = body + drift * seconds, Vector3.new(0, Swing.BODY_HALF, 0)
	local dir, inner, outer = Swing.blade(def, angle, s)
	local way = frame:VectorToWorldSpace(dir)
	local distance = Swing.segments(frame.Position + way * inner, frame.Position + way * outer, place - up, place + up)
	return distance - def.radius - Swing.BODY_RADIUS
end
-- The nearest it comes in the whole swing. Looks roughly first, then closely around the best moment.
local function margin(def, angle, body, velocity, drift)
	local best, at = math.huge, 0
	for i = 0, 150 do
		local near = gap(def, angle, body, velocity, drift, i / 150)
		if near < best then
			best, at = near, i / 150
		end
	end
	if best < 0.6 then
		for i = -40, 40 do
			best = math.min(best, gap(def, angle, body, velocity, drift, math.clamp(at + i / 6000, 0, 1)))
		end
	end
	return best
end

section("a swing reaches what is in its path, in every direction")
do
	-- 72 directions; the target floats where the tip passes, some way off the middle of the swing
	for _, id in Weapons.Order do
		local def = Weapons.Weapons[id].light
		local missed, wrong = {}, {}
		for step = 0, 71 do
			local angle = -math.pi + step * math.pi / 36
			local reach = (def.inner + def.range) / 2
			local off = math.rad(def.arc) / 2 * 0.8
			local origin = Vector3.new(0, 100 + Swing.CHEST_HEIGHT, 0)
			-- one target late in the swing, one straight ahead, and one off to the side the swing does not go
			local late = origin + Swing.along(angle, off) * reach
			local ahead = origin + Vector3.new(0, 0, -reach)
			local behind = origin + Vector3.new(0, 0, reach)
			local far = origin + Vector3.new(0, 0, -(def.range + def.radius + Swing.BODY_RADIUS + 0.3))
			local hits = run(def, angle, 60, { late, ahead, behind, far })
			if hits[1] ~= 1 or hits[2] ~= 1 then
				table.insert(missed, step * 5)
			end
			if hits[3] or hits[4] then
				table.insert(wrong, step * 5)
			end
		end
		check(`{id}: light hits along all 72 directions`, #missed == 0, table.concat(missed, " "))
		check(`{id}: light never hits behind or out of reach`, #wrong == 0, table.concat(wrong, " "))
	end
	-- off the path: a sideways cut passes under somebody high above, an upright one passes somebody at the side
	local def = Weapons.Weapons.Greatsword.light
	local above, side = Vector3.new(0, 108, -5), Vector3.new(7, 100, -2)
	check(
		"sideways cut: misses above, hits the side",
		run(def, 0, 60, { above, side })[1] == nil and run(def, 0, 60, { above, side })[2] == 1
	)
	local upright = run(def, math.pi / 2, 60, { above, side })
	check("upright cut: hits above, misses the side", upright[1] == 1 and upright[2] == nil)
	-- the spear's weak spot
	local spear = Weapons.Weapons.Spear.light
	check("spear: the shaft does not cut somebody who got inside", run(spear, 0, 60, { Vector3.new(0, 100, -1.2) })[1] == nil)
	-- tilt follows the camera
	local up = run(def, 0, 60, { Vector3.new(0, 107, -4) }, { pitch = 1.4 })
	check("looking up lifts a sideways cut", up[1] == 1)
	check("looking level does not", run(def, 0, 60, { Vector3.new(0, 107, -4) })[1] == nil)
	-- any yaw: the same picture turned round
	local turned = 0
	for step = 0, 15 do
		local yaw = step * math.pi / 8
		local ahead = Vector3.new(-math.sin(yaw), 0, -math.cos(yaw)) * 6 + Vector3.new(0, 100, 0)
		turned += if run(def, 0.7, 60, { ahead }, { yaw = yaw })[1] == 1 then 1 else 0
	end
	check("the same for every way the attacker looks", turned == 16, turned)
end

section("hits do not depend on the frame rate")
do
	local rng = 12345
	local function random(low, high)
		rng = (rng * 48271) % 2147483647
		return low + (high - low) * rng / 2147483647
	end
	local RATES = { 20, 30, 45, 60, 144 }
	local GRAZE = 0.1 -- studs: a touch shallower than this may fall between two checked points
	local differ, double, missed, invented, total, first = 0, 0, 0, 0, 0, nil
	for _, id in Weapons.Order do
		for _, name in ATTACKS do
			local def = Weapons.Weapons[id][name]
			for _ = 1, 15 do
				-- everybody runs about, the attacker too
				local bodies, drift = {}, {}
				for i = 1, 6 do
					bodies[i] = Vector3.new(random(-1, 1), random(-0.25, 0.25), random(-1, 1)) * (def.range + 4) + Vector3.new(0, 100, 0)
					drift[i] = Vector3.new(random(-25, 25), random(-20, 20), random(-25, 25))
				end
				local angle, velocity = random(-math.pi, math.pi), Vector3.new(random(-25, 25), 0, random(-25, 25))
				local results, touches = {}, {}
				for k, fps in RATES do
					results[k], touches[k] =
						run(def, angle, fps, bodies, { velocity = velocity, drift = drift, offset = random(-1, 0) / fps })
				end
				for i = 1, 6 do
					total += 1
					local hits = results[1][i] or 0
					for k = 2, #RATES do
						if (results[k][i] or 0) ~= hits then
							differ += 1
							first = first or `{id} {name}: {hits} at {RATES[1]} fps, {results[k][i] or 0} at {RATES[k]}`
							break
						end
					end
					double += if not def.rehit and hits > 1 then 1 else 0
					missed += if hits == 0 and margin(def, angle, bodies[i], velocity, drift[i]) < -GRAZE then 1 else 0
				end
				for _, list in touches do
					for _, contact in list do
						local near = gap(def, angle, bodies[contact.index], velocity, drift[contact.index], contact.s)
						invented += if near > 0.01 then 1 else 0
					end
				end
			end
		end
	end
	check(`the same hits at {table.concat(RATES, ", ")} frames a second`, differ == 0, `{differ} of {total} differ, {first}`)
	check("nobody is hit twice by one swing", double == 0, double)
	check(`only touches shallower than {GRAZE} studs are missed`, missed == 0, `{missed} of {total}`)
	check("nobody is hit without a touch", invented == 0, `{invented} of {total}`)
end

section("spins hit again, and throw at the end")
do
	local def = Weapons.Weapons.Spear.special
	local body = { Vector3.new(0, 100, -6) }
	for _, fps in { 30, 60, 144 } do
		local hits, touches = run(def, 0, fps, body)
		check(`Cyclone hits {Swing.maxHits(def)} times at {fps} fps`, hits[1] == Swing.maxHits(def), hits[1])
		local last = 0
		for i, touch in touches do
			if touch.last then
				last += 1
				check("only the last one throws", i == #touches)
			end
			check("not sooner than rehit", i == 1 or (touch.s - touches[i - 1].s) * def.active >= def.rehit - 1e-6)
		end
		check("one hit of a full spin throws", last == 1, last)
	end
	local close = run(def, 0, 60, { Vector3.new(0, 100, -1.5) })
	check("somebody the blade never leaves is not hit more often", close[1] == Swing.maxHits(def), close[1])
	local daggers = Weapons.Weapons.DualDaggers.charged
	check("a spin without rehit hits once", run(daggers, 0, 60, { Vector3.new(0, 100, -5) })[1] == 1)
	local log = {}
	Swing.counts(def, log, 1, 0.9)
	local _, final = Swing.counts(def, {}, 1, 0.9)
	check("a late first touch throws at once", final == true)
end

section("the way a blade moves")
do
	local def = Weapons.Weapons.Greatsword.light
	check("right", Swing.travel(def, 0, 0.5).X > 0.99)
	check("left", Swing.travel(def, math.pi, 0.5).X < -0.99)
	check("up", Swing.travel(def, math.pi / 2, 0.5).Y > 0.99)
	check("down", Swing.travel(def, -math.pi / 2, 0.5).Y < -0.99)
	local thrust = Weapons.Weapons.Spear.heavy
	check("a thrust drives forwards", Swing.travel(thrust, 0, 0.5).Z < -0.85)
	check("and still leans where it was swung", Swing.travel(thrust, 0, 0.5).X > 0.2 and Swing.travel(thrust, math.pi, 0.5).X < -0.2)
	local sound = true
	for _, id in Weapons.Order do
		for _, name in ATTACKS do
			for s = 0, 1, 0.05 do
				sound = sound and near(Swing.travel(Weapons.Weapons[id][name], 1, s).Magnitude, 1, 1e-3)
			end
		end
	end
	check("always a direction, also at both ends", sound)
end

section("launches")
do
	local out = Vector3.new(0, 0, -1)
	local right, left = Rules.launch(out, Vector3.xAxis, 50, 20), Rules.launch(out, -Vector3.xAxis, 50, 20)
	check("a cut to the right carries right", right.X > 25 and right.Z < -25, right)
	check("a cut to the left carries left", left.X < -25 and left.Z < -25, left)
	check("the push keeps its strength", near(Vector3.new(right.X, 0, right.Z).Magnitude, 50, 0.01))
	local level, up, down = right.Y, Rules.launch(out, Vector3.yAxis, 50, 20), Rules.launch(out, -Vector3.yAxis, 50, 20)
	check("upwards lifts more, downwards less", up.Y > level * 1.4 and down.Y < level * 0.7 and down.Y > 0)
	check("upwards pushes straight out, a little less", near(up.X, 0) and up.Z > -50 and up.Z < -35)
	local pulled = false
	for step = 0, 71 do
		local a = step * math.pi / 36
		local v = Rules.launch(out, Vector3.new(math.cos(a), 0, math.sin(a)), 50, 20)
		pulled = pulled or v.Z > 0
	end
	check("nobody is pulled towards the attacker", not pulled)
	local on = Rules.launch(Vector3.zero, Vector3.zero, 50, 20)
	check("standing inside each other still gives numbers", on == on and on.Magnitude > 0)
	check("full health: no bonus", near(Rules.missingHealth(100), 1))
	check("no health: all of it", near(Rules.missingHealth(0), 1 + Config.Fighter.KnockbackByMissingHealth))
	check("momentum: never more than its share", near(Rules.momentum(Vector3.new(0, 0, -900), out), 1 + Config.Fighter.MomentumBonus))
	check("momentum: nothing for running away", near(Rules.momentum(Vector3.new(0, 0, 40), out), 1))
	check("momentum: not a number is ignored", near(Rules.momentum(Vector3.new(0 / 0, 0, 0), out), 1))
	check("flight: 20 up is about a third of a second", near(select(2, Rules.flight(Vector3.new(0, 20, -50), 130)), 0.3077, 1e-3))
end

section("time, charge and combo")
do
	local F = Config.Fighter
	check("a tap is a heavy attack", Rules.charge(F.ChargeStart - 0.01) == nil)
	check(
		"a hold is a charge from 0 to 1",
		near(Rules.charge(F.ChargeStart), 0) and Rules.charge(F.ChargeFull) == 1 and Rules.charge(99) == 1
	)
	check("combo goes 1, 2, 3, 1", Rules.nextCombo(0, 0, 0) == 1 and Rules.nextCombo(1, 5, 4) == 2 and Rules.nextCombo(3, 5, 4) == 1)
	check("a pause starts it again", Rules.nextCombo(2, 5, 5.1) == 1)
	check(
		"credit is capped",
		near(Rules.credit(5, 1), Config.Net.MaxWindupCredit) and Rules.credit(-1, 1) == 0 and Rules.credit(0 / 0, 1) == 0
	)
	check("some wind-up always stays", Rules.credit(5, 0.1) <= 0.0701)
	check("rewind is capped", Rules.rewind(3, 0) == Config.Net.MaxRewind and Rules.rewind(0 / 0, 0) == 0 and Rules.rewind(0, 0.1) == 0)
	check("rewind of a normal connection", near(Rules.rewind(0.08, 0.04), 0.04 + Rules.Interpolation))
	check("slams always come down", Rules.specialAngle(Weapons.Weapons.Greatsword.special, 1) == -math.pi / 2)
	check("other specials go where they are sent", Rules.specialAngle(Weapons.Weapons.Spear.special, 1) == 1)
end

section("guard")
do
	local G = Config.Guard
	local covered = 0
	for degrees = 0, 359 do
		local a = math.rad(degrees)
		-- yaw 0 looks towards -Z; the attacker stands `degrees` round from there
		covered += if Rules.covers(0, Vector3.new(-math.sin(a), 0, -math.cos(a)) * 5) then 1 else 0
	end
	check(`covers {G.Arc} degrees`, math.abs(covered - G.Arc) <= 1, covered)
	check("covers the front, not the back", Rules.covers(0, Vector3.new(0, 3, -5)) and not Rules.covers(0, Vector3.new(0, 0, 5)))
	check("turns with the aim", Rules.covers(math.pi / 2, Vector3.new(-5, 0, 0)) and not Rules.covers(math.pi / 2, Vector3.new(5, 0, 0)))
	check("a fresh press parries", Rules.parryUntil(10, nil) == 10 + G.ParryWindow)
	check("hammering does not", Rules.parryUntil(10, 10 - G.ParryRetry + 0.05) < 10)
	check("waiting long enough does again", Rules.parryUntil(10, 10 - G.ParryRetry - 0.05) == 10 + G.ParryWindow)
	local left, broke = Rules.guardHit(30, 26)
	check("a blow takes guard", left == 4 and not broke)
	left, broke = Rules.guardHit(20, 26)
	check("too much breaks it", left == 0 and broke)
	check("holding drains", near(Rules.guardTick(50, 1, true, 0), 50 - G.Drain))
	check(
		"rest gives it back, after a while",
		Rules.guardTick(50, 1, false, 0.5) == 50 and near(Rules.guardTick(50, 1, false, 5), 50 + G.Regen)
	)
	check("never over full or under empty", Rules.guardTick(99, 9, false, 9) == G.Max and Rules.guardTick(1, 9, true, 0) == 0)
	check("blocked damage", Rules.damage(20, true) == 5 and Rules.damage(1, true) == 1 and Rules.damage(0, false) == 0)
end

section("stun")
do
	local F = Config.Fighter
	local chain = Rules.newChain()
	local now, held, before, falling = 0, 0, math.huge, true
	for _ = 1, 30 do
		local time = Rules.stun(chain, 0.4, now)
		falling = falling and time <= before + 1e-9
		before = time
		held += time
		now += math.max(time, 0.1)
	end
	check("every hit in a row stuns less", falling)
	check(`a chain never holds longer than {F.MaxStunChain} s`, held <= F.MaxStunChain + 1e-6, held)
	check("after a break it counts from the start", near(Rules.stun(chain, 0.4, now + F.StunReset + 0.1), 0.4))
	local slow = Rules.newChain()
	local most = 0
	for i = 0, 40 do -- hits too weak to decay away: only the cap can stop them
		most += Rules.stun(slow, 1.5, i * 0.2)
	end
	check("the cap holds against long stuns too", slow.total <= F.MaxStunChain + 1e-6, slow.total)
	local both = Rules.newChain()
	Rules.stun(both, 0.4, 0)
	Rules.stun(both, 0.4, 0)
	check("two hits at once are not counted twice", near(both.total, 0.4), both.total)
	local forced = Rules.newChain()
	for i = 0, 8 do
		Rules.stun(forced, 0.4, i * 0.3)
	end
	check("a parry stuns in full whatever came before", near(Rules.stun(forced, 0.75, 3, true), 0.75))
	check("armour shrugs off a light hit and not a big one", Rules.armoured(0.3, 0.6) == 0 and Rules.armoured(0.9, 0.6) > 0.3)
	check("no armour, no change", Rules.armoured(0.05, 0) == 0.05)
end

section("shock rings")
do
	check(
		"strong in the middle, weaker at the rim",
		Rules.shock(10, Vector3.zero, 0, 1) == 1 and near(Rules.shock(10, Vector3.new(11, 0, 0), 0, 1), Rules.ShockRim)
	)
	check("not outside", Rules.shock(10, Vector3.new(11.1, 0, 0), 0, 1) == nil)
	check("jumping over it works", Rules.shock(10, Vector3.new(3, 0, 0), 6, 1) == nil)
end

section("credit")
do
	local S = Config.Score
	local function verdict(cause, now, blows)
		local ledger = Credit.new()
		for _, blow in blows do
			Credit.record(ledger, blow[1], blow[2], blow[3], blow[4] or 0, blow[5])
		end
		return Credit.resolve(ledger, now, cause)
	end
	local v = verdict("Health", 10, { { 1, 5, 60, 0, "Spear" }, { 2, 10, 40, 0, "BattleAxe" } })
	check("the last blow gets it, with its weapon", v.killer == 2 and v.weapon == "BattleAxe")
	check("the other one assisted", #v.assists == 1 and v.assists[1] == 1)
	v = verdict("RingOut", 10, { { 1, 8, 30, 80 }, { 2, 9, 3, 6 } })
	check("a tap does not steal a ring-out", v.killer == 1 and #v.assists == 0)
	v = verdict("RingOut", 10, { { 1, 9, 3, 40 } })
	check("a hard push counts without damage", v.killer == 1)
	v = verdict("RingOut", 10 + S.RingOutCreditWindow, { { 1, 9, 30, 80 } })
	check("a stale launch does not", v.killer == nil)
	v = verdict("Health", 20, { { 1, 20 - S.CreditWindow - 0.1, 90, 0 }, { 2, 20, 10, 0 } })
	check("nor does stale damage assist", v.killer == 2 and #v.assists == 0)
	v = verdict("Health", 10, { { 1, 9, S.AssistMinDamage - 1, 0 }, { 3, 9.5, S.AssistMinDamage, 0 }, { 2, 10, 30, 0 } })
	check(`an assist needs {S.AssistMinDamage} damage`, #v.assists == 1 and v.assists[1] == 3)
	v = verdict("Health", 10, { { 1, 6, 8, 0 }, { 1, 7, 8, 0 }, { 2, 10, 30, 0 } })
	check("which may come from several blows", #v.assists == 1 and v.assists[1] == 1)
	v = verdict("Health", 10, { { 1, 9, 50, 0 }, { 2, 10, 3, 2 } })
	check("the blow that empties the bar always counts", v.killer == 2)
	v = verdict("Hazard", 10, { { 1, 9, 30, 0 } })
	check("the arena finishing somebody credits the last fighter", v.killer == 1)
	v = verdict("RingOut", 10, {})
	check("jumping off credits nobody", v.killer == nil and #v.assists == 0)
	local ledger = Credit.new()
	for i = 1, 500 do
		Credit.record(ledger, 1, i, 10, 0)
	end
	check("a long life does not grow the list", #ledger < 20, #ledger)
end

section("weapons")
do
	local W = Weapons.Weapons
	for _, id in Weapons.Order do
		local w = W[id]
		check(`{id}: light 12 to 18`, w.light.damage >= 12 and w.light.damage <= 18)
		check(`{id}: heavy 25 to 32`, w.heavy.damage >= 25 and w.heavy.damage <= 32)
		check(`{id}: special 20 to 35 in all`, total(w.special) >= 20 and total(w.special) <= 35, total(w.special))
		check(`{id}: a charge is worth it`, w.charged.damage > w.heavy.damage and w.charged.knockback > w.heavy.knockback)
		local dps, _, seconds = lights(w)
		check(`{id}: 3 to 6 seconds of light hits to eliminate`, seconds >= 3 and seconds <= 6, seconds)
		check(`{id}: light hits do {math.round(dps)} a second`, dps >= 18 and dps <= 32)
		-- the first light may not hold the victim until the second lands
		check(`{id}: no endless light combo`, w.light.hitstun < length(w.light) - w.light.active)
		-- a heavy blow must not empty the arena by itself, but must be frightening near an edge or late in a fight
		local function heavy(health)
			return launchOf(w.heavy, health)
		end
		check(`{id}: a heavy hit in the middle does not reach the edge at full health`, Rules.flight(heavy(100), GRAVITY) < APOTHEM * 0.75)
		if id ~= "DualDaggers" then
			check(`{id}: a heavy hit throws a weak victim out from half way`, Rules.flight(heavy(20), GRAVITY, RESIST) > APOTHEM / 2)
		end
		-- mixing heavy and charged
		local none, full = Weapons.attack(id, "Charged", 0), Weapons.attack(id, "Charged", 1)
		local half = Weapons.attack(id, "Charged", 0.5)
		check(`{id}: charges grow evenly`, near(none.damage, w.heavy.damage) and full == w.charged and half.damage > none.damage)
	end
	for _, name in { "light", "heavy", "charged" } do
		for _, id in Weapons.Order do
			local function away(def)
				return (Rules.flight(launchOf(def, 100), GRAVITY))
			end
			if id ~= "Greatsword" then
				check(`greatsword {name} throws further than {id}`, away(W.Greatsword[name]) > away(W[id][name]))
			end
			if id ~= "DualDaggers" then
				check(`daggers {name} throws less than {id}`, away(W.DualDaggers[name]) < away(W[id][name]))
			end
			if id ~= "Spear" then
				check(`spear {name} reaches further than {id}`, W.Spear[name].range > W[id][name].range)
			end
		end
	end
end

print(`{passed} passed, {failed} failed`)
process.exit(if failed > 0 then 1 else 0)
