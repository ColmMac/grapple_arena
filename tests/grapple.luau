--[[
	lune run tests/grapple <part>      parts: rules, swing, map, slide
	The grapple hook. rules: what the server allows, asked by a client that does not play fair. swing: the real client on the
	real arena against the real server, with a delay between them. map: the same client at the places made for the hook. slide: what a slide does
	with the speed of a rope, and the second jump in the air.
]]
local process = require("@lune/process")
local PARTS = { "rules", "swing", "map", "slide" }
local part = process.args[1]
if part == nil then
	local failed = false
	for _, each in PARTS do
		print(`== {each}`)
		local result = process.exec("lune", { "run", "tests/grapple", each }, { stdio = "inherit" })
		failed = failed or not result.ok
	end
	process.exit(if failed then 1 else 0)
end
assert(table.find(PARTS, part), `no such part: {part}. Parts: {table.concat(PARTS, ", ")}`)

local H = require("./harness") :: any
local Engine, check, group = H.Engine, H.check, H.group
local V = Engine.Vector3.new
local NEEDS = { "FighterService", "CombatService", "DamageService", "MovementService", "GrappleService" }

H.boot({ patch = { GameConfig = "GameConfig.Match.Duration = 600" } })
local F, C, G = H.S.Fighter, H.S.Combat, H.S.Grapple
local RULES = H.Game.Grapple
local Workspace = Engine.service("Workspace")
local ear = H.join("Ear") -- only watches

local through = Engine.serverEnv.RaycastParams.new()
through.RespectCanCollide = true
through.FilterDescendantsInstances = { Workspace.Fighters }
-- the part and the point on it that a ray finds
local function aim(from: any, to: any): (any, any)
	local hit = Workspace:Raycast(from, (to - from) * 1.1, through)
	assert(hit, "the test aims at nothing")
	return hit.Instance, hit.Instance.CFrame:PointToObjectSpace(hit.Position)
end
local HIGH = V(75, 119.5, 3) -- the underside of the raised platform east of the middle
-- a real blow from nobody in particular
local function blow(f: any, push: any)
	H.S.Damage.apply(f, { amount = 1, cause = "Health", knockback = push, hitstun = 0.5, point = f.root.Position })
end
local START = V(43, H.STAND, 13) -- beside the launch pad

if part == "rules" then
	group("what the server allows", NEEDS, function()
		local eve = H.join("Eve")
		C.setEnabled(true)
		local f = H.barePlayer(eve, START.X, START.Z, "Spear")
		local other = H.bare(-1, -20, 20)
		Engine.run(0.3)
		local high, at = aim(START, HIGH)
		local function ready()
			H.S.Grapple.letGo(f)
			Engine.run(RULES.CutCooldown + 0.2)
			H.place(f, START, 0)
			H.fresh(f)
			eve:forget()
			ear:forget()
		end
		local function throw(p: any, where: any): boolean
			eve:send("Grapple", p, where)
			Engine.run(0.1)
			return G.isRoped(f)
		end

		check("an honest throw", throw(high, at))
		local seen = H.fx(ear, "Grapple")
		check("others see it", #seen == 1 and seen[1].id == eve.id and seen[1].part == high, #seen)
		check("the thrower is not told what they know", #H.fx(eve, "Grapple") == 0)
		eve:send("LetGo")
		Engine.run(0.1)
		check("letting go", not G.isRoped(f) and #H.fx(ear, "GrappleEnd") == 1)
		check("not again at once", not throw(high, at) and H.fx(eve, "GrappleEnd")[1].refused == true)
		Engine.run(RULES.Cooldown - 1)
		check("nor just before the cooldown is over", not throw(high, at))

		ready()
		check("a point in the empty air beside a part", not throw(high, V(0, 60, 0)))
		check("a point that is not a number", not throw(high, V(0 / 0, 0, 0)))
		local far = aim(V(-60, 130, 0), V(-84, 122, 0))
		assert((far.Position - START).Magnitude > RULES.Range + 20, "not far enough")
		check("something out of reach", not throw(far, V(0, 0, 0)))
		check("another fighter", not G.throw(f, other.root, V(0, 0, 0)))
		local loose = Engine.call(function()
			local p = Engine.serverEnv.Instance.new("Part")
			p.Size, p.CanCollide, p.Anchored = V(4, 4, 4), false, true
			p.Position = START + V(0, 15, 0)
			p.Parent = Workspace
			return p
		end)
		check("something that is not solid", not throw(loose, V(0, 0, 0)))
		loose.CanCollide = true
		check("a refusal costs nothing", throw(loose, V(0, 0, 0)))
		loose.CanCollide = false
		Engine.run(0.1)
		check("what the hook is in gives way", not G.isRoped(f))
		loose:Destroy()

		ready()
		throw(high, at)
		Engine.run(RULES.MaxTime - 0.5)
		check("a rope lasts ten seconds", RULES.MaxTime == 10 and G.isRoped(f))
		Engine.run(1.3)
		check("nobody hangs on for ever", not G.isRoped(f))

		ready()
		throw(high, at)
		blow(f, V(-40, 30, 0))
		Engine.run(0.05)
		check("a stun cuts the rope", not G.isRoped(f))
		Engine.run(0.1)
		local ends = H.fx(eve, "GrappleEnd")
		check("and the player is told", #ends >= 1 and ends[1].cut == true and f.state == "Stunned", f.state)
		Engine.run(RULES.Cooldown + 0.3)
		H.place(f, START, 0)
		Engine.run(0.3)
		check("it takes longer until the next one than after letting go", not throw(high, at))
		Engine.run(RULES.CutCooldown - RULES.Cooldown)
		check("but it comes", throw(high, at))

		ready()
		blow(f, V(-40, 30, 0))
		check("no hook while stunned", not throw(high, at))

		ready()
		throw(high, at)
		C.setEnabled(false)
		Engine.run(0.1)
		check("the end of the fight cuts it", not G.isRoped(f))
		check("and there is no new one", not throw(high, at))
		C.setEnabled(true)

		-- cheating with a rope: the rope pays for a swing, not for a leap
		local EAST = V(1, 0, 0)
		local function fly(speed: number, seconds: number): number
			local from = f.root.Position
			for _ = 1, math.floor(seconds * 60) do
				eve:with(function()
					f.root.CFrame += EAST * (speed / 60)
				end)
				Engine.step()
			end
			return (f.root.Position - from).Magnitude
		end
		ready()
		H.place(f, V(-40, H.STAND, 13), 0)
		Engine.run(0.6)
		local near, spot = aim(V(-40, H.STAND, 13), V(-75, 119.5, 3))
		check("another honest throw", throw(near, spot))
		eve:forget()
		check("somebody who stands is not flying", H.S.Movement.flying(f) == 0)
		f.root.AssemblyLinearVelocity = V(0, 0, 90)
		check("not even if their device says so", H.S.Movement.flying(f) == 0)
		f.root.AssemblyLinearVelocity = V(0, 0, 0)
		fly(70, 0.5)
		local measured = H.S.Movement.flying(f)
		check("the server measures the speed that blades are helped by", math.abs(measured - 70) < 8, measured)
		check("the speed of a swing is allowed", eve.inbox.Correct == nil)
		fly(90, 1.2)
		check("the rope snaps when its end is out of reach", not G.isRoped(f))
		ready()
		H.place(f, V(-40, H.STAND, 13), 0)
		Engine.run(0.6)
		throw(near, spot)
		eve:forget()
		eve:with(function()
			f.root.CFrame += EAST * 110
		end)
		Engine.run(0.4)
		check("a leap across the arena is still undone", eve.inbox.Correct ~= nil)

		ready()
		throw(high, at)
		F.remove(eve.id)
		Engine.run(0.1)
		check("a rope goes with its fighter", #H.fx(ear, "GrappleEnd") >= 1)
		f.model:Destroy()
		eve:leave()
		Engine.run(0.3)
	end)
end

if part ~= "rules" then
	group("swinging with a delay of 80 ms", { "GrappleController", table.unpack(NEEDS) }, function()
		C.setEnabled(true)
		local me = H.join("Me", { scripts = true, ping = 0.08, jitter = 0.02 })
		H.clean("the client starts")
		local State, Intents = me:module("State"), me:module("Intents")
		local Move, Camera = me:module("Controllers", "MovementController"), me:module("Controllers", "CameraController")
		local f = H.barePlayer(me, START.X, START.Z, "Greatsword")
		me:with(function()
			State.set("Match", { phase = "Active", joined = 2, needed = 2, inMatch = true, matchId = 1 })
		end)
		Engine.run(0.6)
		check("the client knows it fights", State.get("Fighting") == true)
		local keys = Engine.Vector3.zero
		me.controls.GetMoveVector = function()
			return keys
		end
		local function press(down: boolean)
			me:with(function()
				Intents.Grapple:Fire(down)
			end)
		end
		-- turns the camera until the middle of the screen is on the target; it moves while it turns, so in steps
		local function look(target: any, held: any?)
			for _ = 1, 40 do
				if held then
					H.place(f, held, 0)
				end
				me:with(function()
					local eye = Engine.clientCamera and Engine.clientCamera(me) or Workspace.CurrentCamera
					local way = target - eye.CFrame.Position
					local yaw, pitch = Camera.aim()
					local wantYaw = math.atan2(-way.X, -way.Z)
					local wantPitch = math.atan2(way.Y, math.sqrt(way.X ^ 2 + way.Z ^ 2))
					Camera.turn((yaw - wantYaw + math.pi) % (2 * math.pi) - math.pi, wantPitch - pitch)
				end)
				Engine.step()
			end
		end
		local function rested(position: any)
			press(false)
			keys = Engine.Vector3.zero
			H.place(f, position, 0)
			Engine.run(RULES.CutCooldown + 0.4)
			H.place(f, position, 0)
			Engine.run(0.5)
			me:forget()
			ear:forget()
		end
		-- holds the key until done() or the end; returns what happened on the way
		local function swing(seconds: number, done: (any, number) -> boolean): any
			local out = { fastest = 0, roped = false, low = math.huge, server = false, time = 0 }
			press(true)
			for i = 1, math.floor(seconds * 60) do
				Engine.step()
				local p, v = f.root.Position, f.root.AssemblyLinearVelocity
				out.roped = out.roped or Move.roped()
				out.server = out.server or G.isRoped(f)
				out.fastest = math.max(out.fastest, v.Magnitude)
				out.low = math.min(out.low, p.Y)
				out.time = i / 60
				if done(p, i / 60) then
					break
				end
			end
			out.velocity = f.root.AssemblyLinearVelocity
			press(false)
			Engine.step()
			out.after = f.root.AssemblyLinearVelocity
			return out
		end

		local function flat(v: any): number
			return V(v.X, 0, v.Z).Magnitude
		end
		local function told(what: string, out: any)
			print(
				string.format(
					"      %-9s %.2f s, fastest %.0f, lowest %.0f, goes on with %.0f flat and %.0f up, now at %.0f %.0f %.0f",
					what,
					out.time,
					out.fastest,
					out.low,
					flat(out.after),
					out.after.Y,
					f.root.Position.X,
					f.root.Position.Y,
					f.root.Position.Z
				)
			)
		end
		local point = V(68.37, 132, 28.32) -- a floating hook point over the gap
		local FORWARD = V(0, 0, -1)

		if part == "slide" then
			local MOVE = H.Game.Movement
			local SLIDE = MOVE.Slide
			local function slide(down: boolean)
				me:with(function()
					Intents.Slide:Fire(down)
				end)
			end
			local function jump()
				me:with(function()
					Intents.Jump:Fire()
				end)
			end
			local function aimEast()
				me:with(function()
					local yaw, pitch = Camera.aim()
					Camera.turn((yaw + math.pi / 2 + math.pi) % (2 * math.pi) - math.pi, -pitch)
				end)
			end
			local function speed(): number
				return flat(f.root.AssemblyLinearVelocity)
			end
			-- off a rope at 70 studs/s, low over the middle
			local function touchDown(held: boolean): number
				slide(false)
				rested(V(-44, H.STAND, 8))
				look(V(-22, 124, 0))
				keys = FORWARD
				press(true)
				Engine.run(0.3)
				check("on the rope", Move.roped())
				aimEast()
				f.root.AssemblyLinearVelocity = V(70, -40, 0)
				slide(held)
				press(false)
				check(
					"lands",
					Engine.untilTrue(1, function()
						return Move.state().grounded
					end)
				)
				return speed()
			end

			local came = touchDown(false)
			Engine.run(0.5)
			local plain = speed()
			came = touchDown(true)
			Engine.run(0.1)
			check("held through the landing, it slides at once", Move.state().sliding)
			check("others are told", #H.fx(ear, "Slide") == 1 and H.fx(ear, "Slide")[1].on == true, #H.fx(ear, "Slide"))
			Engine.run(0.4)
			local slid = speed()
			print(string.format("      landing with %.0f studs/s, 0.5 s later %.0f in a slide and %.0f without", came, slid, plain))
			check("a slide keeps the speed of a rope", slid > came - 0.5 * SLIDE.Brake - 5 and slid > plain + 6, { came, slid, plain })
			jump()
			Engine.run(0.1)
			check("a jump out of it takes nearly all of it along", not Move.state().sliding and speed() > slid * SLIDE.Hop - 4, speed())
			check("and leaves the ground", f.root.AssemblyLinearVelocity.Y > 15, f.root.AssemblyLinearVelocity.Y)
			check("the server has nothing against it", me.inbox.Correct == nil)

			-- letting go ends it, and the speed is braked as before
			touchDown(true)
			Engine.run(0.1)
			slide(false)
			Engine.run(0.1)
			check("letting go ends it", not Move.state().sliding)
			local ends = H.fx(ear, "Slide")
			check("others hear of the end", ends[#ends] and ends[#ends].on == false)

			-- hop after hop round the middle, longer than the rope itself was ever good for
			touchDown(true)
			local slowest, hops = math.huge, 0
			for i = 1, 60 * 6 do
				-- in a circle, so that nobody leaves the island
				me:with(function()
					local p = f.root.Position
					local out = V(p.X, 0, p.Z)
					local way = V(-p.Z, 0, p.X).Unit - out * ((out.Magnitude - 18) / 18 / math.max(out.Magnitude, 1))
					local yaw = Camera.aim()
					Camera.turn((yaw - math.atan2(-way.X, -way.Z) + math.pi) % (2 * math.pi) - math.pi, 0)
				end)
				if Move.state().sliding and i % 20 == 0 then
					jump()
					hops += 1
				end
				Engine.step()
				if i < 120 then
					slowest = math.min(slowest, speed())
				end
			end
			print(string.format("      %d hops, never below %.0f studs/s in the first two seconds, %.0f after six", hops, slowest, speed()))
			check("hops carry the speed on", hops >= 4 and slowest > 40, { hops, slowest })
			check("and nobody is put back for it", me.inbox.Correct == nil, me.inbox.Correct and #me.inbox.Correct)
			slide(false)

			-- without a rope: a push, that runs out, and does not start by itself again
			rested(V(-30, H.STAND, 0))
			aimEast()
			look(V(200, H.STAND, 0))
			keys = FORWARD
			Engine.run(0.6)
			slide(true)
			Engine.run(0.05)
			check("a run becomes a slide with a push", Move.state().sliding and math.abs(speed() - SLIDE.Push) < 4, speed())
			keys = Engine.Vector3.zero
			Engine.run(2.2)
			check("which runs out", not Move.state().sliding, speed())
			keys = FORWARD
			Engine.run(0.7)
			check("and does not begin again while the key is only held", not Move.state().sliding)
			slide(false)
			rested(START)
			slide(true)
			Engine.run(0.2)
			check("nobody slides from standing still", not Move.state().sliding)
			slide(false)
			check("still no complaint", me.inbox.Correct == nil)

			-- a blow ends it
			rested(V(-30, H.STAND, 0))
			look(V(200, H.STAND, 0))
			keys = FORWARD
			Engine.run(0.5)
			slide(true)
			Engine.run(0.1)
			check("sliding again", Move.state().sliding)
			blow(f, V(0, 20, 0))
			Engine.run(0.2)
			check("a blow ends a slide", not Move.state().sliding)
			slide(false)

			-- the second jump
			local function highest(press2: number?, press3: number?): number
				rested(START)
				jump()
				local top = 0
				for i = 1, 110 do
					if i == press2 or i == press3 then
						jump()
					end
					Engine.step()
					top = math.max(top, f.root.Position.Y - H.STAND)
				end
				return top
			end
			local one, two = highest(), highest(20)
			local told2 = #H.fx(ear, "AirJump")
			local three = highest(20, 40)
			print(string.format("      one jump %.1f studs, two %.1f, a third press %.1f", one, two, three))
			check("a second jump goes higher", two > one + MOVE.AirJumpHeight - 1.5, { one, two })
			check("but there is only one", math.abs(three - two) < 0.6, { two, three })
			check("others see it", told2 == 1, told2)
			local early = highest(5)
			check("however early, never higher than the server allows", early < 19, early)
			check("and the server allows it", me.inbox.Correct == nil)

			-- pressed just before the ground it is an ordinary jump, and the one in the air is kept
			rested(START)
			H.place(f, START + V(0, 6, 0), 0)
			Engine.untilTrue(1, function()
				return f.root.Position.Y < H.STAND + 1.6
			end)
			me:forget()
			ear:forget()
			jump()
			Engine.run(0.2)
			check(
				"a press just before landing waits for the ground",
				#H.fx(ear, "AirJump") == 0 and f.root.Position.Y > H.STAND + 1,
				f.root.Position.Y
			)

			-- it turns whoever is slow, and leaves the speed of somebody fast alone
			rested(V(0, H.STAND, 0))
			look(V(200, H.STAND, 0))
			keys = FORWARD
			Engine.run(0.3)
			jump()
			Engine.run(0.3)
			keys = V(0, 0, 1)
			Engine.step()
			jump()
			Engine.run(0.05)
			check("it turns round", f.root.AssemblyLinearVelocity.X < -10, f.root.AssemblyLinearVelocity.X)

			H.clean("no errors")
			return
		end

		if part == "map" then
			local Layout = Engine.require(H.Shared.ArenaLayout)
			local function hookAt(x: number, y: number, z: number): any
				for _, place in Layout.hooks do
					local at = V(table.unpack(place.position))
					if (at - V(x, y, z)).Magnitude < 1 then
						return at
					end
				end
				error(`no hook point at {x} {y} {z}`)
			end
			-- looks level from the throw on, and counts the time at the height of somebody who stands
			local function strafe(from: any, hook: any, seconds: number): any
				rested(from)
				look(hook)
				keys = FORWARD
				press(true)
				local out = { low = 0, roped = false, fastest = 0 }
				for i = 1, math.floor(seconds * 60) do
					if i == 10 then
						me:with(function()
							local _, pitch = Camera.aim()
							Camera.turn(0, -pitch)
						end)
					end
					Engine.step()
					out.roped = out.roped or (Move.roped() and G.isRoped(f))
					out.fastest = math.max(out.fastest, f.root.AssemblyLinearVelocity.Magnitude)
					if i > 20 and f.root.Position.Y < H.STAND + 6 then
						out.low += 1 / 60
					end
				end
				out.at, out.speed = f.root.Position, flat(f.root.AssemblyLinearVelocity)
				press(false)
				return out
			end

			local a = strafe(V(-22, H.STAND, 4), hookAt(22, 124, 0), 1.4)
			print(string.format("      over the middle: %.2f s low, up to %.0f studs/s, at %s", a.low, a.fastest, tostring(a.at)))
			check("a low hook point carries people past at the height of a sword", a.roped and a.low > 0.4 and a.fastest > 65, a.low)

			a = strafe(V(66, H.STAND, 66), hookAt(27.93, 118, 27.93), 1)
			print(string.format("      through the arch: %.0f studs/s, at %s", a.speed, tostring(a.at)))
			check("in through the arch over a bridge", a.roped and flat(a.at) < 40 and a.fastest > 60, a.at)

			-- off the rope at 70 studs/s, low over the Crown: what is left of it on the ground?
			local function touchDown(after: any, seconds: number, act: (() -> ())?): (number, number)
				rested(V(-44, H.STAND, 8))
				look(hookAt(-22, 124, 0))
				keys = FORWARD
				press(true)
				Engine.run(0.3)
				check("on the rope over the Crown", Move.roped())
				me:with(function()
					local yaw, pitch = Camera.aim()
					Camera.turn((yaw + math.pi / 2 + math.pi) % (2 * math.pi) - math.pi, -pitch) -- along the flight
				end)
				f.root.AssemblyLinearVelocity = V(70, -40, 0)
				press(false)
				keys = after
				local landed = Engine.untilTrue(1, function()
					return Move.state().grounded
				end)
				check("lands", landed)
				local came = flat(f.root.AssemblyLinearVelocity)
				if act then
					me:with(act)
				end
				Engine.run(seconds)
				return came, flat(f.root.AssemblyLinearVelocity)
			end
			local came, left = touchDown(FORWARD, 0.4)
			print(string.format("      landing with %.0f studs/s, 0.4 s later %.0f", came, left))
			check("the speed of a rope is still there on landing", came > 55, came)
			check("and goes on over the ground", left > came - 0.4 * RULES.Glide - 6, left)
			came, left = touchDown(Engine.Vector3.zero, 0.5)
			check("letting go of the keys stops it", left < 25, left)
			came, left = touchDown(FORWARD, 0.25, function()
				Intents.Jump:Fire(true)
			end)
			check("a jump takes it along", left > came * RULES.Bounce - 6 and not Move.state().grounded, left)
			me:with(function()
				Intents.Jump:Fire(false)
			end)
			came, left = touchDown(FORWARD, 0.35, function()
				Move.dash(V(1, 0, 0), H.Game.Movement.DashSpeed, H.Game.Movement.DashTime)
			end)
			check("a dash that way goes on with it", left > 45, left)
			check("and the server lets them", me.inbox.Correct == nil)

			-- from a raised platform to the rock outside it, and to stay there
			local perch = Layout.perches[1]
			local rock = V(table.unpack(perch.position))
			rested(V(94, 127.2, 0))
			look(rock + V(-perch.apothem, -0.8, 0))
			keys = Engine.Vector3.zero
			local out = swing(3, function(_, t)
				return t > 0.2 and not Move.roped()
			end)
			Engine.run(1.2)
			told("rock", out)
			local p = f.root.Position
			check("onto a rock outside, and to stand there", out.roped and p.Y > rock.Y + 2 and flat(p - rock) < perch.apothem + 1, p)

			-- fallen between the islands: a rock below is a last chance
			local deep = Layout.perches[9]
			local under = V(table.unpack(deep.position))
			local fallenAt = under + V(-24, 2, 0)
			rested(START)
			look(under, fallenAt)
			H.place(f, fallenAt, 0)
			out = swing(2, function(_, t)
				return t > 0.2 and not Move.roped()
			end)
			Engine.run(1)
			p = f.root.Position
			told("last rock", out)
			check("a rock below catches somebody who fell", out.roped and p.Y > under.Y + 2 and flat(p - under) < deep.apothem + 1, p)

			-- round the outside: from the rock to the outer lane and on to the next hook point
			rested(rock + V(0, 3.2, 0))
			look(hookAt(110.87, 126, 45.92))
			keys = FORWARD
			local b = swing(0.8, function()
				return false
			end)
			told("lane", b)
			check("there is a way round the outside", b.roped and b.server and b.fastest > 55, b.fastest)
			check("the server has nothing against any of it", me.inbox.Correct == nil)
			H.clean("no errors")
			return
		end

		-- straight in, past it, and off
		rested(START)
		look(point)
		Engine.run(0.3)
		check("the reticle shows that there is something to hook", State.get("Hook") == true)
		keys = FORWARD
		local speeds = {}
		local a = swing(3, function(p, t)
			table.insert(speeds, f.root.AssemblyLinearVelocity.Magnitude)
			return t > 0.2 and (point - p):Dot(point - START) < 0
		end)
		told("in", a)
		check("a rope on both sides", a.roped and a.server)
		check("it pulls hard: past the hook in about a second", a.time < 1.3, a.time)
		check("faster and faster", speeds[30] > speeds[12] + 10 and a.fastest > 70, { speeds[12], speeds[30], a.fastest })
		check("but not without end", a.fastest <= RULES.MaxSpeed + 4, a.fastest)
		check("nothing is lost by letting go", flat(a.after) >= flat(a.velocity) - 1 and a.after.Y > a.velocity.Y, a.after)
		Engine.run(0.35)
		check("and it stays that way in the air", flat(f.root.AssemblyLinearVelocity) > flat(a.after) * 0.9)
		check("the server let it go too", not G.isRoped(f))
		check("never put back", me.inbox.Correct == nil, me.inbox.Correct and #me.inbox.Correct)
		check("nor refused", #H.fx(me, "GrappleEnd") == 0, #H.fx(me, "GrappleEnd"))
		check("others see rope and end", #H.fx(ear, "Grapple") == 1 and #H.fx(ear, "GrappleEnd") == 1)
		check("then the dial counts the cooldown", State.get("Cooldowns").Grapple.length == RULES.Cooldown)

		-- the same throw twice, straight on and then looking to the side: round the hook instead of at it
		local function flight(turn: number): (any, number)
			rested(START)
			look(point)
			press(true)
			Engine.run(0.25)
			check("the dial counts the seconds on the rope", State.get("Cooldowns").Grapple.length == RULES.MaxTime)
			local slowest = math.huge
			for i = 1, 30 do
				me:with(function()
					if i <= 20 then
						Camera.turn(math.rad(turn), 0)
					end
				end)
				Engine.step()
				slowest = math.min(slowest, f.root.AssemblyLinearVelocity.Magnitude)
			end
			press(false)
			return f.root.Position, slowest
		end
		local straight = flight(0)
		local right, speedRight = flight(4)
		local left, speedLeft = flight(-4)
		local across = V(point.X - START.X, 0, point.Z - START.Z).Unit:Cross(V(0, 1, 0)) -- to the right of the way there
		local toRight, toLeft = (right - straight):Dot(across), (straight - left):Dot(across)
		print(string.format("      looking aside for half a second leads %.0f studs right, %.0f studs left", toRight, toLeft))
		check("looking aside swings round the hook", toRight > 8 and toLeft > 8, { toRight, toLeft })
		check("without losing the speed", speedRight > 45 and speedLeft > 45, { speedRight, speedLeft })

		-- off with the jump key: more than just letting go
		rested(START)
		look(point)
		press(true)
		Engine.run(0.6)
		local was = f.root.AssemblyLinearVelocity
		me:with(function()
			Intents.Jump:Fire()
		end)
		Engine.run(0.05)
		local now = f.root.AssemblyLinearVelocity
		check("a jump lets go", not Move.roped())
		check("and adds to the speed", now.Magnitude > was.Magnitude + 3 or was.Magnitude > 95, { was.Magnitude, now.Magnitude })
		press(false)

		-- ten seconds, looking about all the time, without touching the ground or upsetting the server
		rested(START)
		look(point)
		keys = FORWARD
		press(true)
		local far, slowest, sum, n = 0, math.huge, 0, 0
		for i = 1, math.floor((RULES.MaxTime - 0.4) * 60) do
			me:with(function()
				Camera.turn(math.rad(2.2), 0)
			end)
			Engine.step()
			if i > 60 then
				local speed = f.root.AssemblyLinearVelocity.Magnitude
				far = math.max(far, (f.root.Position - point).Magnitude)
				slowest = math.min(slowest, speed)
				sum, n = sum + speed, n + 1
			end
		end
		print(string.format("      ten seconds: %.0f studs a second on average, never more than %.0f studs away", sum / n, far))
		check("still on the rope after nearly ten seconds", Move.roped() and G.isRoped(f))
		check("and still flying about", sum / n > 25, sum / n)
		check("within the rope's reach", far < RULES.SwingLength + RULES.MaxSpeed ^ 2 / (2 * RULES.Strength), far)
		Engine.run(1)
		check("then it is over for both", not Move.roped() and not G.isRoped(f))
		check("and the server has nothing against any of it", me.inbox.Correct == nil)
		press(false)

		-- up onto a raised platform by the side of it
		rested(START)
		local side = V(71.2, 122, 3)
		look(side)
		keys = FORWARD
		local up = swing(3, function(_, t)
			return t > 0.2 and not Move.roped()
		end)
		Engine.run(0.9)
		told("platform", up)
		local p = f.root.Position
		check("over the edge of a raised platform", p.Y > 126 or p.X > 97, p)
		check("in one go", up.time < 1.6, up.time)

		-- knocked off: hook the edge, be drawn up, land on the Crown again
		rested(START)
		local edge = V(48.5, 97, 14)
		look(edge, V(60, 88, 14))
		keys = FORWARD
		local b = swing(2.9, function(_, t)
			return t > 0.2 and not Move.roped()
		end)
		Engine.run(1)
		p = f.root.Position
		told("rescue", b)
		check("the edge is hooked while falling", b.roped and b.server, b.low)
		check("and it brings the fighter back onto the Crown", p.Y > 102 and p.X < 49, p)
		check("by itself, while the key is still held", b.time < 1.2, b.time)
		check("without being put back by the server", me.inbox.Correct == nil)

		-- further out, faster and deeper, and nobody touches the keys. The aim is on the rock below the edge, which is only scenery.
		rested(START)
		local deep = V(80, 72, 14)
		look(V(44, 86, 14), deep)
		f.root.AssemblyLinearVelocity = V(50, -45, 0)
		keys = Engine.Vector3.zero
		b = swing(2.9, function(_, t)
			return t > 0.2 and not Move.roped()
		end)
		Engine.run(1)
		p = f.root.Position
		told("deep", b)
		check("a deep fall can be survived too", p.Y > 102 and p.X < 49 and b.time < 2, p)
		check("and the server has nothing against it", me.inbox.Correct == nil)

		-- run off the edge, turn round roughly, press: from close to the wall to far out, aiming well beside and above or below it
		local tries, caught, back = 0, 0, 0
		for _, out in { 1.5, 4, 10, 22 } do
			for _, off in { { -50, 25 }, { 0, -35 }, { 50, 0 } } do
				rested(START)
				local fallenAt = V(48 + out, 97 - out * 0.6, 14)
				look(fallenAt + V(-20, 0, 0), fallenAt)
				me:with(function()
					Camera.turn(math.rad(off[1]), math.rad(off[2]))
				end)
				H.place(f, fallenAt, 0)
				f.root.AssemblyLinearVelocity = V(15, -25, 0)
				keys = Engine.Vector3.zero
				local r = swing(1.5, function(_, t)
					return t > 0.2 and not Move.roped()
				end)
				Engine.run(0.8)
				local ended = f.root.Position
				tries += 1
				caught += if r.roped then 1 else 0
				if ended.Y > 102 and ended.X < 49 then
					back += 1
				else
					print(
						string.format(
							"      missed: %.1f out, aim off by %d and %d, roped %s, ends at %s",
							out,
							off[1],
							off[2],
							tostring(r.roped),
							tostring(ended)
						)
					)
				end
				check("alive and not put back", me.inbox.Correct == nil)
				if not f.alive then
					f = H.barePlayer(me, START.X, START.Z, "Greatsword")
					Engine.run(0.5)
				end
			end
		end
		print(string.format("      rough aim in a fall: %d of %d caught, %d back on the island", caught, tries, back))
		check("a rough aim at the edge is enough", back == tries, back)

		-- the whole thing as it is played: run off the edge, turn round in a third of a second, press at some moment
		tries, back = 0, 0
		for _, sideways in { 0, 35 } do
			for _, at in { 0.05, 0.2, 0.35, 0.5 } do
				rested(START)
				look(V(100, 101, 14 + sideways))
				keys = FORWARD
				for _ = 1, 60 do -- until the ground is gone
					Engine.step()
					if f.root.Position.Y < 102.5 then
						break
					end
				end
				keys = Engine.Vector3.zero
				local r = false
				for i = 1, 66 do
					if i == math.floor(at * 60) then
						press(true)
					end
					me:with(function()
						if i > 6 and i <= 26 then
							Camera.turn(math.rad(9), math.rad(-1))
						end
					end)
					Engine.step()
					r = r or Move.roped()
				end
				press(false)
				Engine.run(0.6)
				local ended = f.root.Position
				tries += 1
				if ended.Y > 102 and f.alive then
					back += 1
				else
					print(string.format("      lost: pressed after %.2f s, roped %s, ends at %s", at, tostring(r), tostring(ended)))
				end
				if not f.alive then
					f = H.barePlayer(me, START.X, START.Z, "Greatsword")
					Engine.run(0.5)
				end
			end
		end
		print(string.format("      off the edge and round: %d of %d back on the island", back, tries))
		check("jumping off and hooking the edge works whenever the key is pressed", back == tries, back)

		-- but not with the back to it
		rested(START)
		look(V(100, 95, 14), V(52, 95, 14))
		ear:forget()
		press(true)
		Engine.run(0.2)
		press(false)
		local rope = H.fx(ear, "Grapple")[1]
		print(`      looking away from the edge: {if rope then "hooked " .. rope.part:GetFullName() else "nothing hooked"}`)
		check("not an edge behind them", rope == nil or not rope.part:IsDescendantOf(Workspace.Arena.Collision))

		-- across a gap: the edge of an outer island, seen from the Crown
		local rim = V(38, H.STAND, 26) -- beside the bridge
		rested(rim)
		look(V(70, 98, 54.6))
		keys = FORWARD
		b = swing(2, function(_, t)
			return t > 0.15 and not Move.roped()
		end)
		Engine.run(0.8)
		p = f.root.Position
		told("gap", b)
		check("across a gap at one go", b.roped and p.Y > 100 and p.Z > 54, p)

		-- a hit takes the rope away on both sides, for longer
		rested(START)
		look(point)
		press(true)
		Engine.run(0.4)
		check("on the rope", Move.roped() and G.isRoped(f))
		blow(f, V(-40, 30, 0))
		Engine.run(0.3)
		check("a hit ends it for both", not Move.roped() and not G.isRoped(f))
		check("and the hook takes longer to come back", State.get("Cooldowns").Grapple.length == RULES.CutCooldown)
		press(false)

		-- fighters fly through the floating rocks
		rested(START)
		H.place(f, point + V(-6, 0, 0), 0)
		f.root.AssemblyLinearVelocity = V(60, 20, 0)
		Engine.run(0.2)
		check("hook points stop nobody", f.root.Position.X > point.X + 2, f.root.Position)

		-- standing: the ground in front is nothing to swing from
		rested(START)
		look(V(20, 100, 0))
		press(true)
		Engine.run(0.2)
		check("no hook into the floor one stands on", not Move.roped())
		press(false)
		Engine.run(0.2)
		H.clean("no errors")
	end)
end

H.done()
