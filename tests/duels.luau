--[[
	lune run tests/duels <part>      parts: states, specials, hostile, client-1 .. client-4, client-rules, bots, routes
	The fighting system alone, without a match around it: fighters are put into the arena directly. It catches mistakes in
	combat before the match, spawning and data exist or when they are broken.
	Ported from the throwaway tests the author of the combat system wrote while building it.
]]
local process = require("@lune/process")
local PARTS = { "states", "specials", "hostile", "client-1", "client-2", "client-3", "client-4", "client-rules", "bots", "routes" }
local part = process.args[1]
if part == nil then
	local failed = false
	for _, each in PARTS do
		print(`== {each}`)
		local result = process.exec("lune", { "run", "tests/duels", each }, { stdio = "inherit" })
		failed = failed or not result.ok
	end
	process.exit(if failed then 1 else 0)
end
assert(table.find(PARTS, part), `no such part: {part}. Parts: {table.concat(PARTS, ", ")}`)

local H = require("./harness") :: any
local Engine, check, group = H.Engine, H.check, H.group
local V = Engine.Vector3.new
local NEEDS = { "FighterService", "CombatService", "DamageService", "HitboxService", "KnockbackService" }
local BACK = math.pi -- the yaw that looks along +Z; 0 looks along -Z

H.boot({ fast = false })
local F, C, D, K = H.S.Fighter, H.S.Combat, H.S.Damage, H.S.Knockback
local W = H.Weapons.Weapons

-- what the server tells everybody, read from a puppet that only watches
local ear = H.join("Ear")
local function fx(kind: string, filter: ((any) -> boolean)?): { any }
	Engine.step()
	return H.fx(ear, kind, filter)
end
local function last(kind: string): any
	local list = fx(kind)
	return list[#list]
end
local out: { any } = {}
local function reset()
	H.removeAll()
	Engine.step()
	ear:forget()
	table.clear(out)
end
local function put(f: any, x: number, z: number)
	H.place(f, V(x, H.STAND, z))
end
local function health(f: any): number
	return f.humanoid.Health
end
local function near(a: number, b: number, e: number?): boolean
	return math.abs(a - b) <= (e or 0.6)
end
local function duration(attack: any): number
	return attack.windup + attack.active + attack.recovery
end

if part == "states" then
	group("states of a fighter", NEEDS, function()
		D.Eliminated:Connect(function(e)
			table.insert(out, e)
		end)
		local G, light = W.Greatsword, W.Greatsword.light
		local a, b = H.bare(-1, 0, 0), H.bare(-2, 0, -6)
		Engine.run(0.2)
		C.setEnabled(false)
		check("refused while disabled", C.attack(a, "Light", 0, 0, 0) == false)
		C.setEnabled(true)
		check("light accepted", C.attack(a, "Light", 0, 0, 0) == true)
		check("winding up", a.state == "Windup", a.state)
		check("a second light is refused in the wind-up", C.attack(a, "Light", 0, 0, 0) == false)
		Engine.run(light.windup + light.active + 0.04)
		check("the victim is hurt", near(health(b), 100 - light.damage), health(b))
		check("one hit is announced", #fx("Hit") == 1, #fx("Hit"))
		check("with its stun", last("Hit").stun > light.hitstun * 0.9, last("Hit").stun)
		check("recovery refuses an early press", C.attack(a, "Light", 0, 0, 0) == false, a.state)
		check("a dash cancels recovery", C.dash(a, V(1, 0, 0)) == true, a.state)
		check("dashing", a.state == "Dashing", a.state)
		Engine.run(1.5)
		check("idle again", a.state == "Idle", a.state)
		check("a bot flies right and away", b.root.Position.X > 2 and b.root.Position.Z < -10, b.root.Position)
		reset()

		-- how far a launch goes, against the formula the balance tables are made with
		local rules = Engine.require(H.Shared.Util.CombatRules)
		b = H.bare(-2, 25, 0)
		K.launch(b, V(-60, 30, 0), 0.4)
		Engine.run(1.5)
		local want, flew = rules.flight(V(-60, 30, 0), Engine.service("Workspace").Gravity), 25 - b.root.Position.X
		check("a flight is as long as the balance tables say", near(flew, want, 5), `{flew} / {want}`)
		reset()

		-- a whole combo
		a, b = H.bare(-1, 0, 0, "DualDaggers"), H.bare(-2, 0, -3, "DualDaggers")
		Engine.run(0.1)
		for _ = 1, 400 do
			put(a, 0, 0)
			put(b, 0, -3)
			if a.state == "Idle" or a.state == "Recovery" then
				C.attack(a, "Light", 0, 0, 0)
			end
			Engine.step()
			if not b.alive then
				break
			end
		end
		check("light attacks alone eliminate in the end", #out == 1 and not b.alive, #out)
		check("credited to the attacker", out[1] and out[1].killer == a and out[1].cause == "Health" and out[1].weapon == "DualDaggers")
		local steps = ""
		for _, swing in fx("Swing") do
			steps ..= swing.combo
		end
		check("combo 1 2 3 1 2 3", steps:sub(1, 6) == "123123", steps)
		check("no health, dead, the body stays", health(b) == 0 and b.state == "Dead" and b.model.Parent ~= nil, `{health(b)} {b.state}`)
		D.eliminate(b, "RingOut")
		check("nobody is eliminated twice", #out == 1, #out)
		reset()

		a, b = H.bare(-1, 0, 0), H.bare(-2, 0, -6, nil, BACK)
		a.humanoid.Health, b.humanoid.Health = 5, 5
		Engine.run(0.1)
		C.attack(a, "Light", 0, 0, 0)
		C.attack(b, "Light", 0, BACK, 0)
		Engine.run(0.6)
		check("both strike at once, both go", #out == 2 and not a.alive and not b.alive, #out)
		check("both are credited", #out == 2 and out[1].killer ~= nil and out[2].killer ~= nil)
		reset()

		a, b = H.bare(-1, 0, 0), H.bare(-2, 0, -12, nil, BACK)
		local c = H.bare(-3, 0, -6)
		c.humanoid.Health = 5
		C.attack(a, "Light", 0, 0, 0)
		C.attack(b, "Light", 0, BACK, 0)
		Engine.run(0.6)
		check("two attackers, one victim, one elimination", #out == 1, #out)
		reset()

		-- block
		local Guard = H.Game.Guard
		a, b = H.bare(-1, 0, 0), H.bare(-2, 0, -6, nil, BACK)
		Engine.run(0.1)
		C.block(b, true)
		check("blocking", b.state == "Blocking", b.state)
		Engine.run(0.5)
		C.attack(a, "Light", 0, 0, 0)
		Engine.run(0.6)
		check("a share gets through", near(health(b), 100 - light.damage * Guard.Damage), health(b))
		check("guard goes down", b.guard < 100 - light.guardDamage + 5 and b.guard > 100 - light.guardDamage - 15, b.guard)
		check("announced as blocked, without stun", last("Hit").blocked == true and last("Hit").stun == 0)
		C.block(b, false)
		check("idle after letting go", b.state == "Idle", b.state)
		-- parry
		put(b, 0, -6)
		Engine.run(1.2)
		local before = health(b)
		C.attack(a, "Light", 0, 0, 0)
		Engine.run(light.windup - 0.06)
		C.block(b, true)
		Engine.run(0.25)
		check("parried", #fx("Parry") == 1 and a.state == "Stunned", `{#fx("Parry")} {a.state}`)
		check("a parried blow does no damage", health(b) == before, health(b))
		check("the parried swing is cancelled for everybody", #fx("Cancel") >= 1)
		Engine.run(Guard.ParryStun + 0.3)
		check("the attacker recovers", a.state == "Idle", a.state)
		reset()
		-- from behind
		a, b = H.bare(-1, 0, 0), H.bare(-2, 0, -6)
		C.block(b, true)
		Engine.run(0.5)
		C.attack(a, "Light", 0, 0, 0)
		Engine.run(0.6)
		check("a guard does not cover the back", near(health(b), 100 - light.damage), health(b))
		reset()
		-- guard break
		a, b = H.bare(-1, 0, 0, "BattleAxe"), H.bare(-2, 0, -6, nil, BACK)
		b.guard = 20
		C.block(b, true)
		Engine.run(0.5)
		C.attack(a, "Light", 0, 0, 0)
		Engine.run(0.45)
		check("a broken guard stuns", #fx("GuardBreak") == 1 and b.state == "Stunned", `{#fx("GuardBreak")} {b.state}`)
		C.block(b, false)
		Engine.run(Guard.BreakStun + 0.3)
		check("and comes back in part", b.guard >= Guard.BreakRestore and b.state == "Idle", `{b.guard} {b.state}`)
		reset()

		-- heavy and charged
		a, b = H.bare(-1, 0, 0), H.bare(-2, 0, -7)
		check("a charge starts", C.attack(a, "ChargeStart", 0, 0, 0))
		Engine.run(0.1)
		check("and is let go", C.attack(a, "ChargeRelease", 1, 0, 0))
		check("a tap is a heavy attack", last("Swing").attack == "Heavy")
		Engine.run(G.heavy.windup + G.heavy.active + 0.1) -- longer, and the launch carries the victim out of the arena
		check("heavy damage", near(health(b), 100 - G.heavy.damage), health(b))
		put(b, 0, -7)
		Engine.run(1.2)
		b.humanoid.Health = 100
		put(b, 0, -7)
		C.attack(a, "ChargeStart", 0, 0, 0)
		Engine.run((H.Game.Fighter.ChargeStart + H.Game.Fighter.ChargeFull) / 2)
		C.attack(a, "ChargeRelease", 1, 0, 0)
		check("held half way", last("Swing").attack == "Charged" and near(last("Swing").charge, 0.5, 0.06), last("Swing").charge)
		Engine.run(2.5)
		put(b, 0, -7)
		C.attack(a, "ChargeStart", 0, 0, 0)
		local n = #fx("Swing")
		Engine.run(H.Game.Fighter.ChargeMax + 0.1)
		check("held too long it lets go by itself", #fx("Swing") == n + 1 and last("Swing").charge == 1, #fx("Swing") - n)
		check("letting go without holding is refused", C.attack(a, "ChargeRelease", 1, 0, 0) == false)
		Engine.run(2)
		C.attack(a, "ChargeStart", 0, 0, 0)
		check("a dash cancels a charge", C.dash(a, V(0, 0, 0)))
		check("then letting go is refused", C.attack(a, "ChargeRelease", 1, 0, 0) == false)
		reset()

		-- protection, credit, an early press, the end
		a, b = H.bare(-1, 0, 0), H.bare(-2, 0, -6)
		F.protect(b, 2)
		check("protection shows", b.model:GetAttribute("Protected") == true)
		C.attack(a, "Light", 0, 0, 0)
		Engine.run(0.6)
		check("and holds", health(b) == 100, health(b))
		C.attack(b, "Light", 0, 0, 0)
		check("attacking ends it", b.model:GetAttribute("Protected") == false)
		reset()
		a, b = H.bare(-1, 0, 0), H.bare(-2, 0, -6)
		C.attack(a, "Light", 0, 0, 0)
		Engine.run(1)
		D.eliminate(b, "RingOut")
		check("a ring-out belongs to whoever launched", #out == 1 and out[1].killer == a and out[1].cause == "RingOut")
		reset()
		a = H.bare(-1, 0, 0)
		C.attack(a, "Light", 0, 0, 0)
		Engine.run(duration(light) - 0.12)
		check("a press just before the end is kept", C.attack(a, "Light", 0, 0, 0) == true and #fx("Swing") == 1, a.state)
		Engine.run(0.3)
		local swings = fx("Swing")
		check(
			"and starts exactly when the last one ends",
			#swings == 2 and near(swings[2].t0 - swings[1].t0, duration(light), 1e-3),
			#swings == 2 and swings[2].t0 - swings[1].t0
		)
		C.setEnabled(false)
		check("the end stops everything", a.state == "Idle" and C.attack(a, "Light", 0, 0, 0) == false, a.state)
		C.setEnabled(true)
		reset()
	end)
end

if part == "specials" then
	group("specials", NEEDS, function()
		C.setEnabled(true)
		local arena = H.S.Arena
		local real, strikes = arena.strike, 0
		arena.strike = function(position: any, radius: number, damage: number)
			assert(position == position and radius > 0 and damage > 0)
			strikes += 1
			return real(position, radius, damage)
		end
		-- a life starts with half the cooldown still to go
		local atSpawn = Engine.require(H.Shared.Util.CombatRules).SpecialAtSpawn
		local function charge(special: any)
			Engine.run(special.cooldown * atSpawn + 0.1)
		end
		local slam = W.Greatsword.special
		local a, b, side, far = H.bare(-1, 0, 0), H.bare(-2, 0, -5), H.bare(-3, 12, 0), H.bare(-4, 30, 0)
		Engine.run(slam.cooldown * atSpawn - 0.3)
		check("no special right after a respawn", C.special(a, 1, 0, 0) == false)
		Engine.run(0.4)
		check("Groundbreaker starts", C.special(a, 1, 0, 0))
		check("its cooldown refuses the next", C.special(a, 1, 0, 0) == false)
		Engine.run(1.4)
		check("the blade hits in front", near(health(b), 100 - slam.damage), health(b))
		check("the ring hits at the side", health(side) < 95 and health(side) >= 100 - slam.shock.damage - 0.6, health(side))
		check("and ends", health(far) == 100, health(far))
		check("it always comes down", near(last("Swing").angle, -math.pi / 2, 0.01), last("Swing").angle)
		check("the ring is shown and strikes the planks", #fx("Shock") == 1 and strikes >= 1, strikes)
		reset()

		local cyclone = W.Spear.special
		a, b = H.bare(-1, 0, 0, "Spear"), H.bare(-2, 0, -6)
		charge(cyclone)
		C.special(a, 0, 0, 0)
		Engine.run(1.6)
		local hits = #fx("Hit")
		check("Cyclone hits again and again, but not every frame", hits >= 2 and hits <= math.ceil(cyclone.active / cyclone.rehit), hits)
		check("with its damage each time", near(health(b), 100 - hits * cyclone.damage, 1), health(b))
		reset()

		local flash = W.DualDaggers.special
		a, b = H.bare(-1, 0, 20, "DualDaggers"), H.bare(-2, 0, 8)
		charge(flash)
		C.special(a, 0, 0, 0)
		check("Flashstep cannot be hit at first", a.invulnerableUntil > Engine.serverTime() + flash.invulnerable * 0.8)
		Engine.run(0.45)
		check(
			"Flashstep goes through and cuts on the way",
			a.root.Position.Z < 2 and near(health(b), 100 - flash.damage),
			`{a.root.Position} {health(b)}`
		)
		Engine.run(0.6)
		put(b, a.root.Position.X, a.root.Position.Z - 3)
		C.attack(a, "Light", 0, 0, 0)
		Engine.run(0.5)
		check(
			"the cut after it is stronger",
			near(last("Hit").damage, W.DualDaggers.light.damage * H.Game.Fighter.FlashstepBonus, 1),
			last("Hit").damage
		)
		reset()

		local axe = W.BattleAxe.special
		a, b = H.bare(-1, 0, 0, "BattleAxe"), H.bare(-2, 0, -5, "DualDaggers", BACK)
		charge(axe)
		C.special(a, 0, 0, 0)
		Engine.run(0.2)
		C.attack(b, "Light", 0, BACK, 0)
		Engine.run(1.2)
		check("Executioner is not interrupted by a light cut", health(b) <= 100 - axe.damage + 0.6, health(b))
		check("which still hurts", health(a) < 100, health(a))
		reset()
		arena.strike = real
	end)
	group("players and the server", NEEDS, function()
		C.setEnabled(true)
		-- a player who ignores a launch is pushed by the server and gets the character back
		local cheat = H.join("Cheat", { obey = false, ping = 0.08 })
		local q, a = H.barePlayer(cheat, 0, -6, "Spear"), H.bare(-1, 0, 0)
		Engine.run(0.3)
		C.attack(a, "ChargeStart", 0, 0, 0)
		C.attack(a, "ChargeRelease", 0, 0, 0)
		Engine.run(0.75)
		local message = cheat.inbox.Knockback and cheat.inbox.Knockback[1]
		check("a player is told to fly", message ~= nil and message[1].Magnitude > 50 and message[2] > 0.2, message and message[1])
		check("and not moved by the server yet", near(q.root.Position.Z, -6, 1.5), q.root.Position)
		Engine.run(0.7)
		check("one who stays is pushed", q.root.Position.Z < -10, q.root.Position)
		Engine.run(1.5)
		check("and keeps the control of the character", q.root:GetNetworkOwner() == cheat.player, q.root:GetNetworkOwner())
		reset()
		-- one who flies is left alone
		local fair = H.join("Fair", { ping = 0.08 })
		q, a = H.barePlayer(fair, 0, -6, "Spear"), H.bare(-1, 0, 0)
		Engine.run(0.3)
		C.attack(a, "ChargeStart", 0, 0, 0)
		C.attack(a, "ChargeRelease", 0, 0, 0)
		local taken = false
		for _ = 1, 150 do
			Engine.step()
			taken = taken or q.root:GetNetworkOwner() == nil
		end
		check("one who flies is not touched", not taken and q.root.Position.Z < -12, q.root.Position)
		reset()
		-- a dodge counts for the moment the attacker saw
		q, a = H.barePlayer(fair, 0, 0, "Spear"), H.bare(-1, 0, -9)
		Engine.run(0.5)
		local light = W.Spear.light
		C.attack(q, "Light", 0, 0, 0, 0.08)
		Engine.run(0.02)
		a.invulnerableUntil = Engine.serverTime() + light.windup - 0.08
		Engine.run(0.6)
		check("a dodge covers what the attacker saw", health(a) == 100, health(a))
		C.attack(q, "Light", 0, 0, 0, 0.08)
		Engine.run(0.6)
		check("and is over after that", near(health(a), 100 - light.damage), health(a))
		reset()
	end)
end

if part == "hostile" then
	group("4000 random requests in a fight", NEEDS, function()
		C.setEnabled(true)
		Engine.net.hostile = true
		local random = Engine.core.newRandom(5)
		local eve = H.join("Eve", { ping = 0.05 })
		local q, a = H.barePlayer(eve, 0, 0, "Spear"), H.bare(-1, 0, -6)
		local kinds = { "Light", "ChargeStart", "ChargeRelease", "Nonsense", 5 }
		local values: { any } = { 0, 1, -3, 0 / 0, math.huge, "x", false, V(0, 0, 0), V(0 / 0, 0, 0), V(1, 0, 0), true, {}, -1e9 }
		local function any(): any
			local i = random:NextInteger(0, #values)
			return if i == 0 then nil else values[i]
		end
		local function angle(): number
			return random:NextNumber(-6, 6)
		end
		for i = 1, 4000 do
			local which = random:NextInteger(1, 5)
			if which == 1 then
				eve:send("Attack", kinds[random:NextInteger(1, 5)], angle(), angle(), random:NextNumber(-1.5, 1.5), i)
			elseif which == 2 then
				eve:send("Special", angle(), 0, 0, i)
			elseif which == 3 then
				eve:send("Block", random:NextNumber() < 0.5, 0)
			elseif which == 4 then
				eve:send("Dash", V(random:NextNumber(-0.7, 0.7), 0, random:NextNumber(-0.7, 0.7)), i)
			else
				eve:send("Attack", any(), any(), any(), any(), any())
				eve:send("Dash", any(), any())
				eve:send("Aim", any(), any())
			end
			if i % 7 == 0 then
				a.humanoid.Health = 100
				if q.alive then
					q.humanoid.Health = 100
				end
			end
			if i % 60 == 0 then
				put(q, 0, 0)
				put(a, 0, -6)
			end
			Engine.step()
			if #Engine.errors > 0 then
				break
			end
		end
		local p = q.root.Position
		check("still a place in the world", p == p and q.yaw == q.yaw and p.Magnitude < 1e4, p)
		check(
			"a known state",
			table.find({ "Idle", "Windup", "Active", "Recovery", "Blocking", "Stunned", "Dashing" }, q.state) ~= nil,
			q.state
		)
		eve:leave()
		Engine.run(0.5)
		check("forgotten after leaving", F.get(eve.id) == nil)
	end)
end

-- the real client against the real server, with a delay between them
local function realClient(ping: number, jitter: number): (any, any, any, any)
	local me = H.join("Me", { scripts = true, ping = ping, jitter = jitter })
	H.clean("the client starts")
	local State, Intents = me:module("State"), me:module("Intents")
	local seen = { swings = {}, cancels = 0 }
	local Animation = me:module("Controllers", "AnimationController")
	local swing, cancel = Animation.swing, Animation.cancel
	Animation.swing = function(id, info)
		if id == me.id then
			table.insert(seen.swings, info)
		end
		return swing(id, info)
	end
	Animation.cancel = function(id)
		if id == me.id then
			seen.cancels += 1
		end
		return cancel(id)
	end
	return me, State, Intents, seen
end
local function fighting(me: any, State: any)
	me:with(function()
		State.set("Match", { phase = "Active", joined = 2, needed = 2, inMatch = true, matchId = 1 })
	end)
end
local function answers(me: any): (number, number)
	local refused, all = 0, 0
	for _, args in me.inbox.AttackResult or {} do
		all += 1
		refused += if args[2] then 0 else 1
	end
	return refused, all
end
local function fire(me: any, intent: any, ...)
	me:with(function(...)
		intent:Fire(...)
	end, ...)
end

if part:match("^client%-%d$") then
	local weapon = H.Weapons.Order[tonumber(part:sub(-1)) :: number]
	group(`prediction with {weapon}`, { "CombatController", table.unpack(NEEDS) }, function()
		C.setEnabled(true)
		local random = Engine.core.newRandom(3)
		local me, State, Intents, seen = realClient(0.08, 0.02)
		local f = H.barePlayer(me, 0, 0, weapon)
		fighting(me, State)
		Engine.run(0.6)
		check(
			"the client knows it fights, and with what",
			State.get("Fighting") == true and State.get("Weapon") == weapon,
			State.get("Weapon")
		)
		local function mine(): { any }
			return H.fx(ear, "Swing", function(swing)
				return swing.id == me.id
			end)
		end
		me:forget()
		ear:forget()
		table.clear(seen.swings)
		for _ = 1, 100 do
			fire(me, Intents.Light, random:NextNumber(-3, 3))
			Engine.run(0.05)
		end
		Engine.run(1)
		local refused, all = answers(me)
		local server = mine()
		check(
			"hammering light: everything shown also happens",
			refused == 0 and #seen.swings == #server and #server > 5,
			`{refused} of {all} refused, {#seen.swings} shown, {#server} real`
		)
		local worst = 0
		for i, info in seen.swings do
			if server[i] then
				worst = math.max(worst, math.abs(info.t0 - server[i].t0))
			end
		end
		check("at nearly the same time", worst < 0.13, worst)

		me:forget()
		ear:forget()
		table.clear(seen.swings)
		local total, no = 0, 0
		local compared, different = 0, 0
		for i = 1, 300 do
			local roll = random:NextNumber()
			if roll < 0.35 then
				fire(me, Intents.Light, 0)
			elseif roll < 0.5 then
				fire(me, Intents.HeavyDown, 1)
				Engine.run(random:NextNumber(0, 1.6))
				fire(me, Intents.HeavyUp, 1)
			elseif roll < 0.6 then
				fire(me, Intents.Special, 1)
			elseif roll < 0.75 then
				fire(me, Intents.Dash, V(1, 0, 0))
			elseif roll < 0.95 then
				fire(me, Intents.Block, true)
				Engine.run(random:NextNumber(0, 0.6))
				fire(me, Intents.Block, false)
			end
			Engine.run(random:NextNumber(0, 0.5))
			if i % 10 == 0 then
				H.place(f, V(0, H.STAND, 0), 0) -- dashes would carry it off the arena
			end
			if i % 50 == 0 then
				Engine.run(2.5)
				local r, a = answers(me)
				no, total = no + r, total + a
				local real = mine()
				for k, info in seen.swings do
					compared += 1
					different += if real[k] and real[k].attack == info.attack then 0 else 1
				end
				me:forget("AttackResult")
				ear:forget()
				table.clear(seen.swings)
			end
		end
		check("mixed input: hardly anything is refused", no <= total * 0.02, `{no} of {total}`)
		check("both sides see the same attacks", different <= compared * 0.02 + 1, `{different} of {compared}`)
		check("idle at the end", f.state == "Idle", f.state)
		F.remove(me.id)
		f.model:Destroy()
		Engine.run(0.5)
		check("not fighting any more", State.get("Fighting") == false, State.get("Fighting"))
	end)
end
if part == "client-rules" then
	group("what the client may show", { "CombatController", table.unpack(NEEDS) }, function()
		C.setEnabled(true)
		local me, State, Intents, seen = realClient(0.08, 0.02)
		local f, b = H.barePlayer(me, 0, 0, "Greatsword"), H.bare(-1, 0, 5)
		fighting(me, State)
		Engine.run(0.5)
		me:forget()
		C.attack(b, "Light", 0, 0, 0)
		Engine.run(0.1)
		fire(me, Intents.HeavyDown, 0)
		Engine.run(0.6)
		check("a hit cancels the own charge", seen.cancels >= 1 and health(f) < 100, `{seen.cancels} {health(f)}`)
		fire(me, Intents.HeavyUp, 0)
		Engine.run(2)
		check("nothing refused after a stun", (answers(me)) == 0, (answers(me)))
		F.remove(-1)
		b.model:Destroy()
		H.place(f, V(0, H.STAND, 0), 0)

		fire(me, Intents.Block, true)
		Engine.run(0.3)
		check("the server sees the block", f.state == "Blocking", f.state)
		Engine.run(H.Game.Guard.Max / H.Game.Guard.Drain + 3)
		check("the guard runs out for both", f.state == "Idle" and f.guard > 0, `{f.state} {f.guard}`)
		fire(me, Intents.Block, false)
		Engine.run(5)

		local function tries(name: string, wanted: number)
			local n = #seen.swings
			fire(me, Intents.Light, 0)
			Engine.run(1.2)
			check(name, #seen.swings - n == wanted, #seen.swings - n)
		end
		local function phase(name: string)
			me:with(function()
				State.set("Match", { phase = name, joined = 2, needed = 2, inMatch = true, matchId = 1 })
			end)
		end
		tries("an ordinary attack", 1)
		me:with(function()
			State.set("MenuOpen", true)
		end)
		tries("nothing with a menu open", 0)
		me:with(function()
			State.set("MenuOpen", false)
		end)
		phase("Countdown")
		tries("nothing during the countdown", 0)
		phase("Active")
		tries("again when it starts", 1)
		local n = #seen.swings
		fire(me, Intents.HeavyDown, 0)
		Engine.run(0.5)
		phase("Ending")
		C.setEnabled(false)
		Engine.run(3)
		check("the end stops a held attack", #seen.swings == n and f.state == "Idle", `{#seen.swings - n} {f.state}`)
	end)
end

if part == "bots" then
	group("eight bots for two minutes", { "BotService", table.unpack(NEEDS) }, function()
		C.setEnabled(true)
		local Bot = H.S.Bot
		local random = Engine.core.newRandom()
		local spawns = Engine.service("Workspace").Arena.Spawns:GetChildren()
		local people = {}
		local stats = { eliminations = 0, alone = 0, hits = 0, by = {} :: { [string]: number }, cause = {} :: { [string]: number } }
		local function spawn(p: any)
			local model = Engine.call(Bot.createCharacter, p)
			model:PivotTo(spawns[random:NextInteger(1, #spawns)].CFrame + V(0, 3, 0))
			model.Parent = Engine.service("Workspace").Fighters
			F.protect(F.add(model, { id = p.id, name = p.name, player = nil, weapon = p.weapon }), 2)
		end
		D.Damaged:Connect(function(_, from)
			stats.hits += if from then 1 else 0
		end)
		local gone: { any } = {}
		D.Eliminated:Connect(function(e)
			stats.eliminations += 1
			stats.cause[e.cause] = (stats.cause[e.cause] or 0) + 1
			if e.killer then
				stats.by[e.killer.weapon] = (stats.by[e.killer.weapon] or 0) + 1
			else
				stats.alone += 1
			end
			table.insert(gone, { at = Engine.now() + 2.5, victim = e.victim })
		end)
		for i = 1, 8 do
			local p = Bot.newParticipant()
			p.weapon = H.Weapons.Order[(i - 1) % 4 + 1]
			people[p.id] = p
			spawn(p)
		end
		local real = os.clock()
		for _ = 1, 120 * 60 do
			Engine.step()
			for _, f in F.all() do
				local p = f.root.Position
				if p ~= p then
					error("a bot is nowhere")
				elseif p.Y < 58 then
					D.eliminate(f, "RingOut")
				end
			end
			for i = #gone, 1, -1 do
				if Engine.now() >= gone[i].at then
					local victim = table.remove(gone, i).victim
					F.remove(victim.id)
					victim.model:Destroy()
					spawn(people[victim.id])
				end
			end
		end
		local causes, by = {}, {}
		for name, n in stats.cause do
			table.insert(causes, `{name} {n}`)
		end
		for name, n in stats.by do
			table.insert(by, `{name} {n}`)
		end
		print(
			`  {stats.hits} hits, {stats.eliminations} eliminations ({table.concat(causes, ", ")}), {stats.alone} without anybody's help; by weapon: {table.concat(
				by,
				", "
			)}`
		)
		print(`  120 seconds took {string.format("%.1f", os.clock() - real)} s`)
		check("they hit each other", stats.hits > 60, stats.hits)
		check("and eliminate each other", stats.eliminations - stats.alone >= 10, stats.eliminations - stats.alone)
		check(
			"they seldom fall off by themselves",
			stats.alone <= math.max(2, stats.eliminations * 0.25),
			`{stats.alone} of {stats.eliminations}`
		)
	end)
end
if part == "routes" then
	group("bots find their way", { "BotService", table.unpack(NEEDS) }, function()
		C.setEnabled(true)
		local Bot = H.S.Bot
		local target = H.join("Target")
		local function try(name: string, from: any, to: any, seconds: number)
			local d = H.barePlayer(target, to.X, to.Z, "Spear")
			local p = Bot.newParticipant()
			p.weapon = "Spear"
			local model = Engine.call(Bot.createCharacter, p)
			model:PivotTo(H.Engine.CFrame.new(from))
			model.Parent = Engine.service("Workspace").Fighters
			local b = F.add(model, { id = p.id, name = p.name, player = nil, weapon = p.weapon })
			local best, from_ = math.huge, Engine.now()
			while Engine.now() - from_ < seconds and best >= 13 and b.root.Position.Y > 58 do
				H.place(d, to, 0)
				d.humanoid.Health = 100
				Engine.step()
				best = math.min(best, (b.root.Position - to).Magnitude)
			end
			check(`{name}: gets there`, best < 13, `nearest {best} studs, ended at {b.root.Position}`)
			F.remove(b.id)
			model:Destroy()
			F.remove(target.id)
		end
		try("from one outer island to the opposite one", V(76, 103, 76), V(-76, 103, -76), 30)
		try("from the middle to an outer island", V(0, 103, 0), V(-80, 103, 80), 30)
		try("from a high platform to the middle", V(84, 127, 0), V(0, 103, 0), 30)
		try("round a pillar", V(40, 103, 16.5), V(0, 103, 0), 30)
		try("from the middle to the next island", V(0, 103, 20), V(76, 103, -76), 30)
	end)
end
H.done()
