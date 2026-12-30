--[[
	lune run tests/grapple <part>      parts: rules, swing
	The grapple hook. rules: what the server allows, asked by a client that does not play fair. swing: the real client on the
	real arena against the real server, with a delay between them.
]]
local process = require("@lune/process")
local PARTS = { "rules", "swing" }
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
			Engine.run(RULES.Cooldown + 0.2)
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
		Engine.run(RULES.MaxTime + 0.8)
		check("nobody hangs on for ever", not G.isRoped(f))

		ready()
		throw(high, at)
		blow(f, V(-40, 30, 0))
		Engine.run(0.05)
		check("a stun cuts the rope", not G.isRoped(f))
		Engine.run(0.1)
		local stunned = f.state == "Stunned"
		check("and the player is told", #H.fx(eve, "GrappleEnd") >= 1 and stunned, f.state)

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
		fly(70, 0.5)
		check("the speed of a swing is allowed", eve.inbox.Correct == nil)
		fly(70, 1)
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

if part == "swing" then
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
			Engine.run(RULES.Cooldown + 0.5)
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

		rested(START)
		look(HIGH)
		Engine.run(0.3)
		check("the reticle shows that there is something to hook", State.get("Hook") == true)
		keys = V(0, 0, -1)
		local a = swing(2.5, function(p, t)
			return t > 0.5 and p.X > 82
		end)
		print(string.format("      swing: %.2f s, fastest %.0f, lowest %.0f, leaves %s", a.time, a.fastest, a.low, tostring(a.after)))
		check("a rope on both sides", a.roped and a.server)
		check("it swings: under the platform and out on the other side", f.root.Position.X > 80, f.root.Position)
		check("with speed", a.fastest > 40 and a.fastest <= RULES.MaxSpeed + 8, a.fastest)
		check("letting go throws upwards", a.after.Y > 40, a.after.Y)
		local flat = V(a.after.X, 0, a.after.Z).Magnitude
		Engine.run(0.35)
		local later = f.root.AssemblyLinearVelocity
		check("and keeps the speed", V(later.X, 0, later.Z).Magnitude > flat * 0.8, V(later.X, 0, later.Z).Magnitude / flat)
		check("the server let it go too", not G.isRoped(f))
		check("it is never put back", me.inbox.Correct == nil, me.inbox.Correct and #me.inbox.Correct)
		check("nor refused", #H.fx(me, "GrappleEnd") == 0, #H.fx(me, "GrappleEnd"))
		check("others see rope and end", #H.fx(ear, "Grapple") == 1 and #H.fx(ear, "GrappleEnd") == 1)
		check("the dial counts down", State.get("Cooldowns").Grapple.length == RULES.Cooldown)

		-- knocked off: hook the edge, be drawn up, let go, land on the Crown again
		rested(START)
		local edge = V(48.5, 97, 14)
		look(edge, V(60, 88, 14))
		local start = f.root.Position
		keys = V(0, 0, -1)
		local b = swing(2.9, function(_, t)
			return t > 0.2 and not Move.roped()
		end)
		Engine.run(1)
		local p = f.root.Position
		print(string.format("      rescue: from %s, %.2f s on the rope, ends at %s", tostring(start), b.time, tostring(p)))
		check("the edge is hooked while falling", b.roped and b.server, b.low)
		check("and it brings the fighter back onto the Crown", p.Y > 102 and p.X < 49, p)
		check("by itself, while the key is still held", b.time < 1.2, b.time)
		check("without being put back by the server", me.inbox.Correct == nil)

		-- further out, faster and deeper, and nobody touches the keys
		rested(START)
		local deep = V(80, 72, 14)
		look(edge, deep)
		f.root.AssemblyLinearVelocity = V(50, -45, 0)
		keys = Engine.Vector3.zero
		b = swing(2.9, function(_, t)
			return t > 0.2 and not Move.roped()
		end)
		Engine.run(1)
		p = f.root.Position
		print(string.format("      deep rescue: %.2f s on the rope, lowest %.0f, ends at %s", b.time, b.low, tostring(p)))
		check("a deep fall can be survived too", p.Y > 102 and p.X < 49 and b.time < 2, p)
		check("and the server has nothing against it", me.inbox.Correct == nil)

		-- a hit takes the rope away on both sides
		rested(START)
		look(HIGH)
		press(true)
		Engine.run(0.4)
		check("on the rope", Move.roped() and G.isRoped(f))
		blow(f, V(-40, 30, 0))
		Engine.run(0.3)
		check("a hit ends it for both", not Move.roped() and not G.isRoped(f))
		press(false)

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
