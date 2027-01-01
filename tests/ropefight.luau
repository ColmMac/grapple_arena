--[[
	lune run tests/ropefight <part>      parts: rules, play
	Fighting from the rope: speed in a blow, the swing strike, hooking a fighter, the rope moves. rules: what the server allows and
	works out. play: a real client against the real server with a delay between them.
]]
local process = require("@lune/process")
local PARTS = { "rules", "play" }
local part = process.args[1]
if part == nil then
	local failed = false
	for _, each in PARTS do
		print(`== {each}`)
		local result = process.exec("lune", { "run", "tests/ropefight", each }, { stdio = "inherit" })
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
local C, G = H.S.Combat, H.S.Grapple
local RULES, RUSH = H.Game.Grapple, H.Game.Rush
local Workspace = Engine.service("Workspace")
local Rules = Engine.require(H.Shared.Util.CombatRules)
local ear = H.join("Ear") -- only watches
local NORTH = 0 -- yaw that looks along -Z
local GROUND = H.STAND - 3.2

if part == "rules" then
	group("numbers", {}, function()
		local ahead = V(0, 0, -1)
		check("straight at somebody all the speed counts", Rules.closing(ahead * 80, ahead * 5) > 79)
		check("in passing too", Rules.closing(ahead * 80, V(3, 0, -4)) > 79)
		check("but not flying away from them", Rules.closing(ahead * -80, ahead * 5) == 0)
		check("nothing for running", Rules.rush(H.Game.Movement.Sprint) == 0)
		check("everything at full speed", Rules.rush(95) == 1 and Rules.rush(60) > 0.3 and Rules.rush(60) < 0.7)
		check("a speed that is no number is none", Rules.closing(V(0 / 0, 0, 0), ahead) == 0 and Rules.rush(0 / 0) == 0)

		-- fly a pull through, frame by frame
		for _, distance in { 10, 30, 50 } do
			local from, to, t = V(distance, 110, 0), V(0, 104, 0), Rules.pullTime(distance)
			local p, v = from, Rules.pull(from, to, t, 130)
			for _ = 1, 100 do
				p += v * (t / 100) - V(0, 65 * (t / 100) ^ 2, 0)
				v -= V(0, 130 * t / 100, 0)
			end
			check(`a pull over {distance} studs ends where it should`, (p - to).Magnitude < 0.5, p)
		end

		for _, id in H.Weapons.Order do
			local def = H.Weapons.Weapons[id]
			local weak, whole = H.Weapons.attack(id, "Strike", 0), H.Weapons.attack(id, "Strike", 1)
			check(`{id}: a strike that was held is stronger`, weak.damage < whole.damage and whole.damage == def.strike.damage)
			check(`{id}: it cuts almost at once`, whole.windup <= 0.12)
			check(`{id}: the fastest strike does not finish anybody unhurt`, whole.damage * (1 + RUSH.Damage) <= 50)
			local rope = def.rope
			-- the middle of the island is 48 studs from its edge
			for name, blow in { strike = whole, rope = rope } do
				-- a slam comes down, and whoever dives or hangs in the air has no speed left to add
				local launch = Rules.launch(ahead, if blow.shock then V(0, -1, 0) else V(1, 0, 0), blow.knockback, blow.lift)
				local gain = if blow.fall or blow.drag then 0 else blow.rush or 1
				local far = Rules.flight(Rules.scaled(launch, 1 + RUSH.Knockback * gain), 130)
				check(`{id}: {name} at full speed throws nobody unhurt out from the middle`, far < 48, far)
			end
			if rope.shock then
				local ring = Rules.launch(ahead, ahead, rope.shock.knockback, rope.shock.lift)
				local far = Rules.flight(ring, 130)
				check(`{id}: nor does the ring`, far < 48, far)
				check(`{id}: which takes no more than the blade`, rope.shock.damage <= rope.damage)
			end
			local most = rope.damage * (1 + RUSH.Damage * (rope.rush or 1)) * H.Swing.maxHits(rope)
			check(`{id}: nor does the rope move`, most <= 55, most)
		end
		local low, high = H.Weapons.attack("Greatsword", "RopeMove", 0.1), H.Weapons.attack("Greatsword", "RopeMove", 0.7)
		check("a dive takes as long as the fall", high.windup > low.windup + 0.2)
		check("the higher, the bigger the ring", high.shock.radius > low.shock.radius * 1.3 and high.shock.damage > low.shock.damage)
		check("the table itself stays as it is", H.Weapons.Weapons.Greatsword.rope.shock.radius == 22)
	end)

	group("who a blow from the rope goes to", {}, function()
		local Assist = Engine.require(H.Shared.Util.Assist)
		local Swing = H.Swing
		local weapons = H.Weapons.Weapons
		local ahead, still = V(0, 0, -1), V(0, 0, 0)
		local function own(velocity: any, look: any): any
			return { position = still, velocity = velocity, bend = still, look = look }
		end
		local function foe(at: any): any
			return { position = at, velocity = still }
		end
		local lance, reel, slip, fall = weapons.Spear.rope, weapons.BattleAxe.rope, weapons.DualDaggers.rope, weapons.Greatsword.rope

		local who, way = Assist.pick(lance, own(ahead * 10, ahead), { foe(V(0, -12, -3)) })
		check("somebody below, while looking ahead", who == 1, who)
		local yaw, pitch = Assist.aim(lance, way, 0, 0)
		local goes = Swing.frame(still, yaw, pitch).LookVector
		check("the blade really goes down to them", goes:Dot(way.Unit) > 0.999, goes)
		check("nobody in reach", Assist.pick(lance, own(ahead * 10, ahead), { foe(V(0, 0, -60)) }) == nil)
		local near, _, lands = Assist.pick(weapons.BattleAxe.strike, own(still, ahead), { foe(V(0, 0, -14)) })
		check("just out of reach: aimed at, but not marked", near == 1 and lands == false, near)
		check(
			"the nearer aim gives way to somebody who can be hit",
			Assist.pick(weapons.BattleAxe.strike, own(still, ahead), { foe(V(0, 0, -14)), foe(V(6, 0, -4)) }) == 2
		)
		check("nobody behind the player", Assist.pick(lance, own(ahead * 10, ahead), { foe(V(0, 0, 9)) }) == nil)
		check("nobody behind a wall", Assist.pick(lance, own(still, ahead), { foe(V(0, 0, -9)) }, nil, function()
			return false
		end) == nil)
		local two = { foe(V(5, 0, -8)), foe(V(-4, 0, -8)) }
		check("the one closer to the aim", Assist.pick(lance, own(still, ahead), two) == 2)
		check("but not for a hair's breadth", Assist.pick(lance, own(still, ahead), two, 1) == 1)
		check("Reel In reaches further, at a wider angle", Assist.pick(reel, own(still, ahead), { foe(V(20, 0, -25)) }) == 1)
		check("not to the side", Assist.pick(reel, own(still, ahead), { foe(V(25, 0, -5)) }) == nil)
		local _, bent = Assist.pick(slip, own(still, ahead), { foe(V(6, 0, -16)) })
		local turned = bent and math.deg(math.acos(bent.Unit:Dot(ahead)))
		check("Slipstream is bent a little and no more", turned and turned > 5 and turned <= H.Game.Assist.BurstTurn + 0.5, turned)
		check("Skyfall goes to somebody below", Assist.pick(fall, own(ahead * 60, ahead), { foe(V(6, -30, -4)) }) == 1)
		check("not to somebody far away from the landing", Assist.pick(fall, own(ahead * 60, ahead), { foe(V(0, -30, -40)) }) == nil)

		-- fly-bys on a curve, looking along the flight; the real blade decides
		local seed = 7
		local function roll(from: number, to: number): number
			seed = (seed * 16807) % 2147483647
			return from + (to - from) * seed / 2147483647
		end
		for _, id in H.Weapons.Order do
			for name, def in { strike = weapons[id].strike, rope = weapons[id].rope } do
				if def.fall or def.drag or def.burst then
					continue
				end
				local tries, plain, helped = 0, 0, 0
				for _ = 1, 400 do
					local speed, a = roll(40, 90), roll(0, 2 * math.pi)
					local me = own(ahead * speed, ahead)
					me.bend = V(math.cos(a), math.sin(a), 0) * roll(0, 200)
					local them = V(roll(-9, 9), roll(-14, 2), roll(-28, 0))
					local toward = nil
					if them.Magnitude > 5 then
						local _, found, lands = Assist.pick(def, me, { foe(them) })
						toward = if lands then found else nil
					end
					if toward then
						tries += 1
						local cut = roll(-math.pi, math.pi)
						local function hits(y: number, p: number): boolean
							local log = {}
							for i = 0, 11 do
								local function place(s: number): any
									local t = def.windup + def.active * s
									return Swing.frame(me.velocity * t + me.bend * (t * t / 2), y, p)
								end
								local s0, s1 = i / 12, (i + 1) / 12
								if #Swing.sweep(def, cut, place(s0), place(s1), s0, s1, { them }, nil, nil, log) > 0 then
									return true
								end
							end
							return false
						end
						plain += if hits(0, 0) then 1 else 0
						helped += if hits(Assist.aim(def, toward, 0, 0)) then 1 else 0
					end
				end
				print(
					string.format(
						"      %-12s %-6s hits %.0f%% without help, %.0f%% with it",
						id,
						name,
						plain / tries * 100,
						helped / tries * 100
					)
				)
				check(`{id}: the {name} finds somebody in reach`, helped / tries > 0.9 and helped > plain, { tries, plain, helped })
			end
		end
	end)

	group("what the server makes of it", NEEDS, function()
		C.setEnabled(true)
		local eve = H.join("Eve")
		local f = H.barePlayer(eve, 0, 30, "Greatsword")
		local other = H.bare(-1, 0, 0, "Spear")
		Engine.run(0.4)
		local rock = Engine.call(function()
			local p = Engine.serverEnv.Instance.new("Part")
			p.Size, p.Anchored, p.Position = V(4, 4, 4), true, V(0, 150, 0)
			p.Parent = Workspace
			return p
		end)
		local function ready(at: any, weapon: string?)
			G.letGo(f)
			if not other.alive then -- thrown out by the last blow
				H.S.Fighter.remove(other.id)
				other.model:Destroy()
				other = H.bare(-1, -20, 0, "Spear")
			end
			H.place(f, V(20, H.STAND, 20), NORTH)
			H.place(other, V(-20, H.STAND, 0), math.pi)
			Engine.run(RULES.CutCooldown + 0.5)
			H.fresh(f, other)
			f.weapon = weapon or "Greatsword"
			other.yaw = math.pi
			H.place(f, at, NORTH)
			H.place(other, V(0, H.STAND, 0), math.pi)
			Engine.run(0.3)
			H.fresh(f, other)
			eve:forget()
			ear:forget()
		end
		-- flies at the other one and lets go of a held blow in time. real: does the body move, or does the device only say so?
		local function attack(speed: number, roped: boolean, real: boolean): any
			ready(V(0, H.STAND + 1, if real then 45 else 7))
			if roped then
				eve:send("Grapple", rock, V(0, 0, 0))
			else
				H.S.Movement.allow(f, 100, 6) -- so that nobody minds the speed
			end
			H.press(eve, "ChargeStart", 0, NORTH)
			Engine.run(1.2)
			check("the hold is still going", f.state == "Windup", f.state)
			local released, windup = false, if roped then 0.1 else 0.3
			local stop = -15 -- right through them
			local z = 45 -- the engine moves the body as well, so the way is counted here
			for _ = 1, 90 do
				eve:with(function()
					if real and z > stop then
						z -= speed / 60
						f.root.CFrame = Engine.CFrame.new(0, H.STAND + 1, z)
					elseif not real then
						f.root.CFrame = Engine.CFrame.new(0, H.STAND + 1, 7)
					end
					f.root.AssemblyLinearVelocity = V(0, 0, if real and f.root.Position.Z <= stop then 0 else -speed)
				end)
				if not released and f.root.Position.Z < 12 + speed * (windup + 0.08) or not released and not real then
					released = true
					H.press(eve, "StrikeRelease", 0, NORTH)
				end
				Engine.step()
			end
			-- nobody else brakes this body
			H.place(f, V(0, H.STAND, 20), NORTH)
			return H.hitsOn(ear, other.id)[1], H.fx(ear, "Swing")[1]
		end

		local fast, swing = attack(85, true, true)
		check("held on the rope and let go: a swing strike", swing ~= nil and swing.attack == "Strike", swing and swing.attack)
		check("which hits", fast ~= nil)
		local whole = H.Weapons.Weapons.Greatsword.strike.damage
		check("harder for the speed", fast and fast.damage > whole * 1.25 and fast.rush > 0.5, fast and { fast.damage, fast.rush })
		local back = H.fx(eve, "GrappleReady")
		check("and the hook is given back", #back >= 1 and back[1].roped == true, #back)
		eve:send("LetGo")
		Engine.run(0.1)
		H.place(f, V(0, H.STAND, 30), NORTH)
		Engine.run(0.1)
		check("so the next rope can follow at once", G.throw(f, rock, V(0, 0, 0)))

		local slow, plain = attack(85, false, true)
		check("without a rope it is an ordinary charged attack", plain ~= nil and plain.attack == "Charged", plain and plain.attack)
		check("which gains nothing from speed", slow ~= nil and slow.rush == 0 and #H.fx(eve, "GrappleReady") == 0, slow and slow.rush)
		local liar = attack(85, true, false)
		check("a speed that is only claimed counts for nothing", liar == nil or liar.rush < 0.35, liar and liar.rush)

		-- rope moves need a rope
		ready(V(0, H.STAND, 8))
		eve.seq += 1
		eve:send("RopeMove", 0, NORTH, 0, eve.seq)
		Engine.run(0.2)
		check("no rope move without a rope", #H.fx(ear, "Swing") == 0 and eve.inbox.AttackResult[1][2] == false)

		-- a parry
		ready(V(0, H.STAND, 7))
		local function parried(speed: number): number
			H.fresh(f, other)
			H.place(f, V(0, H.STAND, 7), NORTH)
			Engine.run(1)
			eve:forget()
			C.block(other, true)
			H.S.Damage.apply(other, {
				from = f,
				amount = 10,
				cause = "Health",
				knockback = V(0, 10, -20),
				hitstun = 0.2,
				guardDamage = 10,
				speed = speed,
			})
			C.block(other, false)
			Engine.run(0.1)
			local launched = eve.inbox.Knockback
			Engine.run(2)
			return if launched then launched[1][1].Z else 0
		end
		local soft, hard = parried(0), parried(80)
		check("a parry turns the speed against its owner", soft > 10 and hard > soft + 40, { soft, hard })

		-- the hook and other fighters
		local function hook(): any
			eve:send("HookFighter", other.id)
			Engine.run(0.1)
			local answer = H.fx(eve, "Hooked")
			return answer[1] and answer[1].how
		end
		ready(V(0, H.STAND, 30))
		check("somebody who stands is flown to", hook() == "Fly" and G.isRoped(f))
		check("others see the rope", #H.fx(ear, "Grapple") == 1 and H.fx(ear, "Grapple")[1].part == other.root)
		Engine.run(RULES.FighterTime + 1)
		check("but not for ever", not G.isRoped(f))

		ready(V(0, H.STAND, 30))
		H.place(other, V(0, H.STAND + 12, 0), math.pi)
		check("somebody in the air is pulled in", hook() == "Pull" and not G.isRoped(f))
		local nearest = math.huge
		for _ = 1, 60 do
			Engine.step()
			nearest = math.min(nearest, (other.root.Position - f.root.Position).Magnitude)
		end
		check("to right in front of the thrower", nearest < 9, nearest)
		check("unhurt", other.humanoid.Health == H.Game.Fighter.Health, other.humanoid.Health)
		check("not again before the cooldown is over", hook() ~= nil and H.fx(eve, "Hooked")[2].how == "Refused")

		ready(V(0, H.STAND, 30))
		C.block(other, true)
		check("a guard knocks it away", hook() == "Blocked" and not G.isRoped(f))
		C.block(other, false)
		eve:forget()
		check("and the whole cooldown is spent", hook() == "Refused")
		ready(V(0, H.STAND, 30))
		other.invulnerableUntil = Workspace:GetServerTimeNow() + 1
		check("a dodge lets it pass", hook() == "Miss")
		ready(V(0, H.STAND, 30))
		H.place(other, V(0, H.STAND, -45), math.pi)
		check("out of reach", hook() == "Refused")
		eve:forget()
		H.place(other, V(0, H.STAND, 0), math.pi)
		Engine.run(0.1)
		check("which costs nothing", hook() == "Fly")

		-- dragged into the axe
		ready(V(0, H.STAND, 30), "BattleAxe")
		eve:send("Grapple", rock, V(0, 0, 0))
		Engine.run(0.6)
		eve.seq += 1
		eve:send("RopeMove", 0, NORTH, 0, eve.seq)
		Engine.run(1)
		H.place(f, V(20, H.STAND, 20), NORTH)
		local hits = H.hitsOn(ear, other.id)
		check("the axe drags somebody into the blow", #hits == 2 and hits[1].damage == 0 and hits[2].damage > 25, #hits)
		check("which is a rope move", H.fx(ear, "Swing")[1].attack == "RopeMove")

		-- the dive
		local function dive(height: number): (any, any)
			H.place(f, V(20, H.STAND, 20), NORTH)
			Engine.run(5) -- the cooldown of the last rope move
			ready(V(0, H.STAND + height, 14))
			H.place(f, V(0, H.STAND + height, 14), NORTH)
			H.place(other, V(9, H.STAND, 0), math.pi)
			eve:send("Grapple", rock, V(0, 0, 0))
			for _ = 1, 3 do
				Engine.step()
			end
			eve.seq += 1
			eve:send("RopeMove", 0, NORTH, 0, eve.seq)
			for _ = 1, 60 do
				eve:with(function()
					local p = f.root.Position
					f.root.CFrame = Engine.CFrame.new(p.X, math.max(p.Y - 130 / 60, H.STAND), p.Z - (if p.Y > H.STAND then 26 / 60 else 0))
				end)
				Engine.step()
			end
			return H.fx(ear, "Shock")[1], H.hitsOn(ear, other.id)[1]
		end
		local small = dive(10)
		local big, blow = dive(38)
		check("a dive ends in a shock ring", small ~= nil and big ~= nil)
		check("on the ground", big and math.abs(big.pos.Y - GROUND) < 0.6, big and big.pos)
		check("a bigger one from higher up", small and big and big.radius > small.radius * 1.2, { small, big })
		check("that hits", blow ~= nil)

		rock:Destroy()
		eve:leave()
		Engine.run(0.3)
	end)
end

if part == "play" then
	group("with a delay of 80 ms", { "GrappleController", table.unpack(NEEDS) }, function()
		C.setEnabled(true)
		local me = H.join("Me", { scripts = true, ping = 0.08, jitter = 0.02 })
		H.clean("the client starts")
		local State, Intents = me:module("State"), me:module("Intents")
		local Move, Camera = me:module("Controllers", "MovementController"), me:module("Controllers", "CameraController")
		me:with(function()
			State.set("Match", { phase = "Active", joined = 2, needed = 2, inMatch = true, matchId = 1 })
		end)
		local f, other
		local function begin(weapon: string, mine: any, theirs: any)
			H.removeAll()
			Engine.run(0.2)
			f = H.barePlayer(me, mine.X, mine.Z, weapon)
			other = H.bare(-1, theirs.X, theirs.Z, "Spear")
			Engine.run(0.5)
			H.place(f, mine, 0)
			H.place(other, theirs, math.pi)
			Engine.run(0.4)
			H.fresh(f, other)
			me:forget()
			ear:forget()
		end
		local function look(target: any, held: any?)
			for _ = 1, 40 do
				if held then
					H.place(f, held, 0)
				end
				me:with(function()
					local eye = Engine.clientCamera and Engine.clientCamera(me) or Workspace.CurrentCamera
					local way = target - eye.CFrame.Position
					local yaw, pitch = Camera.aim()
					local wantPitch = math.atan2(way.Y, math.sqrt(way.X ^ 2 + way.Z ^ 2))
					Camera.turn((yaw - math.atan2(-way.X, -way.Z) + math.pi) % (2 * math.pi) - math.pi, wantPitch - pitch)
				end)
				Engine.step()
			end
		end
		local function fire(name: string, ...: any)
			local args = { ... }
			me:with(function()
				Intents[name]:Fire(table.unpack(args))
			end)
		end

		-- hook somebody, hold the blow on the way, let go when they are close
		for _, weapon in H.Weapons.Order do
			begin(weapon, V(12, H.STAND, 36), V(0, H.STAND, 0))
			look(other.root.Position)
			Engine.run(0.2)
			check(`{weapon}: the reticle shows a fighter`, State.get("Hook") == "Fighter", State.get("Hook"))
			check(`{weapon}: and knows which one`, State.get("HookFoe") == other.root.Parent, State.get("HookFoe"))
			fire("HeavyDown", 0)
			Engine.run(0.5)
			fire("Grapple", true)
			local flew, fastest, let = false, 0, false
			local reach = H.Weapons.Weapons[weapon].strike.range
			for _ = 1, 100 do
				Engine.step()
				flew = flew or (Move.roped() and G.isRoped(f))
				local speed = f.root.AssemblyLinearVelocity.Magnitude
				fastest = math.max(fastest, speed)
				if not let and flew and (f.root.Position - other.root.Position).Magnitude < reach + speed * 0.16 then
					let = true
					fire("HeavyUp", 0)
				end
			end
			fire("Grapple", false)
			local swing, hit = H.fx(ear, "Swing")[1], H.hitsOn(ear, other.id)[1]
			print(
				string.format(
					"      %-12s up to %.0f studs/s, damage %s, rush %s",
					weapon,
					fastest,
					tostring(hit and hit.damage),
					tostring(hit and hit.rush)
				)
			)
			check(`{weapon}: flies to them`, flew and fastest > 60, fastest)
			check(`{weapon}: strikes on the way`, swing and swing.attack == "Strike", swing and swing.attack)
			check(`{weapon}: and hits with speed behind it`, hit ~= nil and hit.rush > 0.2, hit and hit.rush)
			check(`{weapon}: the hook is ready again`, State.get("Cooldowns").Grapple.length == 0, State.get("Cooldowns").Grapple.length)
			check(`{weapon}: the server has nothing against it`, me.inbox.Correct == nil)
			Engine.run(0.5)
			check(`{weapon}: still on the island`, f.alive and f.root.Position.Y > 102, f.root.Position)
		end

		-- the rope moves, from a real swing under a real hook point
		local point = V(68.37, 132, 28.32)
		local start = V(43, H.STAND, 13)
		for _, weapon in H.Weapons.Order do
			begin(weapon, start, V(20, H.STAND, 0))
			Engine.run(7) -- the special is not ready at the start of a life
			look(point)
			fire("Grapple", true)
			Engine.run(0.35)
			check(`{weapon}: on the rope`, Move.roped() and G.isRoped(f))
			-- back over the island, so that there is ground below, and look at the other one
			local above = V(38, H.STAND + 14, 6)
			H.place(f, above, 0)
			if weapon ~= "Greatsword" then
				H.place(other, V(24, H.STAND, 0), math.pi)
			else
				H.place(other, V(30, H.STAND, 2), math.pi)
			end
			look(other.root.Position, above)
			me:forget()
			ear:forget()
			if not Move.roped() then
				H.place(f, above, 0)
			end
			fire("Special", 0)
			local fastest = 0
			for _ = 1, 70 do
				Engine.step()
				fastest = math.max(fastest, f.root.AssemblyLinearVelocity.Magnitude)
			end
			local swing, hits = H.fx(ear, "Swing")[1], H.hitsOn(ear, other.id)
			print(
				string.format(
					"      %-12s %s, up to %.0f studs/s, %d hits, ends at %s",
					weapon,
					tostring(swing and swing.attack),
					fastest,
					#hits,
					tostring(f.root.Position)
				)
			)
			check(`{weapon}: the special is the rope move`, swing and swing.attack == "RopeMove", swing and swing.attack)
			check(`{weapon}: accepted and never put back`, me.inbox.Correct == nil and #H.fx(me, "Cancel") == 0)
			if weapon == "Greatsword" or weapon == "BattleAxe" then
				check(`{weapon}: it hits`, #hits >= 1, #hits)
			end
			fire("Grapple", false)
		end

		-- flying over somebody, with the camera along the flight the whole time
		for _, case in { { "Spear", "Special" }, { "Greatsword", "Strike" }, { "BattleAxe", "Strike" } } do
			local weapon, how = case[1], case[2]
			begin(weapon, start, V(20, H.STAND, 0))
			Engine.run(7)
			look(point)
			fire("Grapple", true)
			Engine.run(0.35)
			if how == "Strike" then
				fire("HeavyDown", 0)
				Engine.run(0.6)
			end
			-- off the rope and over them: a flight that is the same every time
			local at = V(30, H.STAND + 11, 20)
			H.place(other, V(30, H.STAND, 2), math.pi)
			look(V(30, H.STAND + 11, -200), at)
			local yaw, pitch = Camera.aim()
			fire("Grapple", false)
			Engine.step()
			me:forget()
			ear:forget()
			H.place(f, at, 0)
			me:with(function()
				f.root.AssemblyLinearVelocity = V(0, 10, -60)
			end)
			for _ = 1, 25 do
				Engine.step()
				if State.get("StrikeFoe") then
					break
				end
			end
			check(`{weapon}: the mark is on them`, State.get("StrikeFoe") == other.root.Parent, f.root.Position - other.root.Position)
			Engine.run(0.03) -- nobody presses at once
			fire(if how == "Strike" then "HeavyUp" else "Special", 0)
			Engine.run(0.8)
			local swing, hits = H.fx(ear, "Swing")[1], H.hitsOn(ear, other.id)
			check(`{weapon}: the blow goes down to them`, swing and swing.pitch < -0.4, swing and swing.pitch)
			check(`{weapon}: and hits, without looking`, #hits >= 1, #hits)
			local yawNow, pitchNow = Camera.aim()
			check(`{weapon}: the camera stays where it was`, yawNow == yaw and pitchNow == pitch)
			check(`{weapon}: the server has nothing against it`, #H.fx(me, "Cancel") == 0)
			Engine.run(2)
			check(`{weapon}: no mark off the rope`, State.get("StrikeFoe") == nil)
		end
		H.clean("no errors")
	end)
end

H.done()
