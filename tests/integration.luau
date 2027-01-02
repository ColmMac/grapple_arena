--[[
	lune run tests/integration <part>      parts: match, leave, weapons-1 .. weapons-4, rules, credit, data, shop, arena, events, bots, clients
	Without a part all of them run, one process each. Needs build/GrappleArena.rbxl (rojo build -o build/GrappleArena.rbxl).

	The real server and client scripts play whole matches in the imitated engine (tests/engine). Every group names the
	parts of the game it depends on; if one of them is still a stub the group is reported as waiting.
]]
local process = require("@lune/process")
local PARTS = {
	"match",
	"leave",
	"nonstop",
	"change",
	"weapons-1",
	"weapons-2",
	"weapons-3",
	"weapons-4",
	"rules",
	"credit",
	"data",
	"shop",
	"arena",
	"events",
	"bots",
	"clients",
	"away",
}
local part = process.args[1]
if part == nil then
	local failed = false
	for _, each in PARTS do
		print(`== {each}`)
		local result = process.exec("lune", { "run", "tests/integration", each }, { stdio = "inherit" })
		failed = failed or not result.ok
	end
	process.exit(if failed then 1 else 0)
end
assert(table.find(PARTS, part), `no such part: {part}. Parts: {table.concat(PARTS, ", ")}`)

local H = require("./harness") :: any
local Engine, check, group = H.Engine, H.check, H.group
local V, CF = Engine.Vector3.new, Engine.CFrame
local TAU = math.pi * 2
local FIGHT = { "FighterService", "CombatService", "DamageService", "HitboxService", "MatchService", "SpawnService" }
local function with(list: { string }, ...: string): { string }
	local out = table.clone(list)
	for _, name in { ... } do
		table.insert(out, name)
	end
	return out
end
local EAST = -math.pi / 2 -- the yaw that looks along +X
local HERE = V(-6, H.STAND, 0) -- an open spot on the Crown, looking east there is nothing in the way for 25 studs
local function ahead(distance: number, side: number?): any
	return HERE + V(distance, 0, side or 0)
end

-- a match from beginning to end ----------------------------------------------------------------------------------------
if part == "match" then
	H.boot({ patch = { GameConfig = "GameConfig.Match.Duration = 25 GameConfig.Match.JoinUntilLeft = 8" } })
	group("joining", { "MatchService" }, function()
		local ann = H.join("Ann")
		local info = ann:last("Match")
		check("a newcomer is told about the match", info ~= nil and type(info.phase) == "string", info and info.phase)
		check("and is not part of it yet", info ~= nil and info.inMatch == false)
		check("nobody fights before pressing Play", ann:character() == nil or H.fighter(ann) == nil)
		local shot = ann:call("Snapshot")
		check(
			"Snapshot answers with match and scoreboard",
			type(shot) == "table" and shot.match ~= nil and type(shot.scoreboard) == "table"
		)
	end)
	group("one match and the next", with(FIGHT, "ScoreService", "ProgressionService"), function()
		local ann = Engine.clients[1]
		local bob, cat = H.join("Bob"), H.join("Cat")
		local seen = {}
		H.S.Match.PhaseChanged:Connect(function(phase)
			table.insert(seen, phase)
		end)
		ann:send("JoinMatch")
		Engine.run(0.5)
		check("joining is confirmed", ann:last("Match").inMatch == true)
		check("one alone does not start a match", H.phase() == "Waiting" or H.phase() == "Intermission")
		bob:send("JoinMatch")
		check("weapon selection opens", H.waitPhase("WeaponSelect", 30), H.phase())
		local opened = Engine.now()
		local info = ann:last("Match")
		check(
			"the clock on screen is right",
			info.phase == "WeaponSelect" and info.endsAt and H.near(info.endsAt - Engine.serverTime(), H.Game.Match.WeaponSelect, 0.5),
			info.endsAt and info.endsAt - Engine.serverTime()
		)
		ann:send("SelectWeapon", "Spear", false)
		Engine.run(0.2)
		ann:send("SelectWeapon", "BattleAxe", true)
		bob:send("SelectWeapon", "DualDaggers", true)
		check("countdown", H.waitPhase("Countdown", 20), H.phase())
		check("everybody confirmed, so nobody waits", Engine.now() - opened <= H.Game.Match.WeaponSelect, Engine.now() - opened)
		Engine.untilTrue(3, function()
			return H.fighter(ann) and H.fighter(bob)
		end)
		local a, b = H.fighter(ann), H.fighter(bob)
		if not check("both have a character", a ~= nil and b ~= nil) then
			return
		end
		check("the last choice counts", a.weapon == "BattleAxe" and b.weapon == "DualDaggers", `{a.weapon} {b.weapon}`)
		check("in workspace.Fighters", a.model:IsDescendantOf(Engine.service("Workspace").Fighters))
		for name, kind in
			{ FighterId = "number", Weapon = "string", State = "string", Guard = "number", Protected = "boolean", DisplayName = "string" }
		do
			check(`attribute {name}`, type(a.model:GetAttribute(name)) == kind, a.model:GetAttribute(name))
		end
		check("full health", a.humanoid.Health == 100 and a.humanoid.MaxHealth == 100, a.humanoid.Health)
		check("not on the same spot", (a.root.Position - b.root.Position).Magnitude > 15, (a.root.Position - b.root.Position).Magnitude)
		check("standing on the arena", a.root.Position.Y > 100 and b.root.Position.Y > 100, a.root.Position)
		check(
			"no attacks during the countdown",
			(function()
				ann:forget()
				H.light(ann, 0, 0)
				Engine.run(0.4)
				return #H.fx(ann, "Swing") == 0 or H.phase() == "Active"
			end)()
		)
		check("fight", H.waitPhase("Active", 20), H.phase())
		local first = ann:last("Match").matchId

		-- somebody arrives late
		cat:send("JoinMatch")
		Engine.run(0.5)
		cat:send("SelectWeapon", "Greatsword", true)
		check(
			"a running match can be joined",
			Engine.untilTrue(6, function()
				return H.fighter(cat) ~= nil
			end)
		)
		check(
			"and shows on the scoreboard",
			Engine.untilTrue(2, function()
				return H.row(cat.id) ~= nil
			end)
		)
		Engine.run(1)
		H.place(a, HERE, EAST)
		H.place(b, ahead(4.5), -EAST)
		H.fresh(a, b)
		H.light(ann, 0, EAST)
		Engine.run(1)
		check("a hit in the running match", b.humanoid.Health < 100, b.humanoid.Health)

		check("time runs out", H.waitPhase("Ending", 60), H.phase())
		check("results", H.waitPhase("Results", 20), H.phase())
		Engine.run(0.3)
		local results = ann:last("Results")
		check("results arrive", results ~= nil and #results.rows == 3, results and #results.rows)
		if results then
			local sorted = true
			for i = 2, #results.rows do
				sorted = sorted and results.rows[i - 1].score >= results.rows[i].score
			end
			check("best first", sorted)
			check("with something for the player", results.mine ~= nil and results.mine.placement >= 1 and results.mine.currency >= 0)
		end
		check(
			"no fighters after the match",
			Engine.untilTrue(8, function()
				return #H.S.Fighter.all() == 0
			end),
			#H.S.Fighter.all()
		)
		check("the next match starts by itself", H.waitPhase("Active", 60), H.phase())
		check("with a new number", ann:last("Match").matchId > first)
		check("and scores from zero", H.row(ann.id) ~= nil and H.row(ann.id).score == 0)
		local order = table.concat(seen, " ")
		check("phases in order", order:find("WeaponSelect Countdown Active Ending Results", 1, true) ~= nil, order)
	end)
	group("too late to join", FIGHT, function()
		local dan = H.join("Dan")
		H.waitPhase("Active", 40)
		Engine.untilTrue(30, function()
			local info = Engine.clients[1]:last("Match")
			return info.endsAt and info.endsAt - Engine.serverTime() < 5
		end)
		if H.phase() == "Active" then
			dan:send("JoinMatch")
			Engine.run(1)
			dan:send("SelectWeapon", "Spear", true)
			Engine.run(1)
			check("the last seconds are closed", H.phase() ~= "Active" or H.fighter(dan) == nil)
		end
		check("but the next match has them", H.waitPhase("WeaponSelect", 60) and dan:last("Match").inMatch == true)
	end)
	group("leaving the match, not the game", FIGHT, function()
		local dan = Engine.clients[#Engine.clients]
		H.waitPhase("Active", 60)
		Engine.run(1)
		dan:send("LeaveMatch")
		Engine.run(1)
		check("LeaveMatch takes the fighter out", H.fighter(dan) == nil)
		check("and says so", dan:last("Match").inMatch == false)
		local still = 0
		for _, p in H.S.Match.participants() do
			still += if p.id == dan.id then 1 else 0
		end
		check("no longer a participant", still == 0)
	end)
end

-- people leaving at every moment -----------------------------------------------------------------------------------------
if part == "leave" then
	H.boot({ patch = { GameConfig = "GameConfig.Match.Duration = 12" } })
	for _, phase in { "Waiting", "Intermission", "WeaponSelect", "Countdown", "Active", "Ending", "Results" } do
		group(`leaving during {phase}`, with(FIGHT, "ScoreService", "DataService"), function()
			local people = {}
			for i = 1, if phase == "Waiting" then 1 else 3 do
				local client = H.join(`{phase}{i}`)
				table.insert(people, client)
				client:send("JoinMatch")
			end
			local reached = Engine.untilTrue(80, function()
				if H.phase() == "WeaponSelect" then
					for _, client in people do
						if not client.chosen then
							client.chosen = true
							client:send("SelectWeapon", "Spear", true)
						end
					end
				end
				return H.phase() == phase
			end)
			check(`{phase} is reached`, reached, H.phase())
			Engine.run(0.3)
			people[1]:leave()
			Engine.run(0.5)
			check("the others go on", #Engine.clients == #people - 1)
			for _, row in H.S.Match.participants() do
				check("nobody who left is a participant", row.id ~= people[1].id)
			end
			check("and has no fighter", H.S.Fighter.get(people[1].id) == nil)
			for i = 2, #people do
				people[i]:leave()
			end
			Engine.run(2)
			check(
				"an empty server rests",
				Engine.untilTrue(60, function()
					return #H.S.Match.participants() == 0 and #H.S.Fighter.all() == 0
				end),
				`{H.phase()} {#H.S.Match.participants()} {#H.S.Fighter.all()}`
			)
		end)
	end
	group("leaving and coming back in one breath", FIGHT, function()
		for i = 1, 6 do
			local client = Engine.join("Quick" .. i, 900 + i, {})
			client:send("JoinMatch")
			client:leave()
		end
		Engine.run(4)
		check("nobody stays behind", #H.S.Match.participants() == 0, #H.S.Match.participants())
	end)
end

-- one weapon -----------------------------------------------------------------------------------------------------------------
local function ring(count: number): { any }
	local people = {}
	for i = 1, count do
		table.insert(people, H.join("P" .. i))
	end
	return people
end
if part:match("^weapons%-%d$") then
	local id = ({ "Greatsword", "DualDaggers", "Spear", "BattleAxe" })[tonumber(part:sub(-1)) :: number]
	H.boot({ patch = { GameConfig = "GameConfig.Match.Duration = 400" } })
	group(id, FIGHT, function()
		local def = H.Weapons.Weapons[id]
		local ann, bob, cat = table.unpack(ring(3))
		if not H.start({ ann, bob, cat }, { [ann] = id, [bob] = "Spear", [cat] = "Spear" }) then
			return
		end
		local a, b, c = H.fighter(ann), H.fighter(bob), H.fighter(cat)
		-- a at HERE looking east; b in front of it, c behind it
		local function set(distance: number, side: number?)
			-- a strong hit can throw somebody off the island; whoever comes back is a new fighter
			local all = Engine.untilTrue(H.Game.Match.RespawnDelay + 6, function()
				a, b, c = H.fighter(ann), H.fighter(bob), H.fighter(cat)
				return a ~= nil and b ~= nil and c ~= nil and a.alive and b.alive and c.alive
			end)
			if not all then
				check("everybody is there for the next attack", false)
			end
			H.fresh(a, b, c)
			Engine.run(H.Game.Fighter.StunReset + 0.1)
			H.fresh(a, b, c)
			H.place(a, HERE, EAST)
			H.place(b, ahead(distance, side), -EAST)
			H.place(c, ahead(-4.5), EAST)
			Engine.run(0.1)
			ann:forget()
		end
		local function takes(attack: any): number
			return attack.windup + attack.active + attack.recovery + 0.1
		end
		local function middle(attack: any): number
			return math.max(attack.inner + 1, math.min(attack.range * 0.7, attack.range - 1))
		end

		local light = def.light
		for k = 0, 15 do
			local angle = k * TAU / 16 - math.pi
			set(middle(light))
			H.light(ann, angle, EAST)
			Engine.run(takes(light))
			local hits = H.hitsOn(ann, b.id)
			check(`light at {k * 22.5 - 180} degrees hits once in front`, #hits == 1, #hits)
			if hits[1] then
				check(`with its damage`, H.near(hits[1].damage, light.damage, 0.6), hits[1].damage)
				check(`and not blocked`, hits[1].blocked == false and hits[1].weapon == id and hits[1].attack == "Light")
			end
			check(`and nobody behind`, #H.hitsOn(ann, c.id) == 0 and c.humanoid.Health == 100)
			check(`health went down by as much`, hits[1] == nil or H.near(100 - b.humanoid.Health, hits[1].damage, 0.6), b.humanoid.Health)
		end
		local swings = H.fx(ann, "Swing")
		check(
			"the swing is announced with its angle and weapon",
			swings[1] and swings[1].id == a.id and swings[1].weapon == id and H.near(swings[1].angle, 15 * TAU / 16 - math.pi, 1e-3)
		)

		set(light.range + H.Swing.BODY_RADIUS + light.radius + 2 + light.lunge * 0.2)
		H.light(ann, 0, EAST)
		Engine.run(takes(light))
		check("out of reach is out of reach", #H.hitsOn(ann, b.id) == 0)

		set(middle(light))
		b.root.CFrame = CF.new(ahead(0, middle(light)))
		Engine.run(0.1)
		ann:forget()
		H.light(ann, math.pi / 2, EAST)
		Engine.run(takes(light))
		check("an upward cut does not hit somebody at the side", #H.hitsOn(ann, b.id) == 0)

		-- launches follow the blade
		local function launch(angle: number): any
			set(middle(light))
			bob:forget()
			H.light(ann, angle, EAST)
			Engine.run(takes(light))
			local velocity = bob:last("Knockback")
			return velocity
		end
		local right, left, up = launch(0), launch(math.pi), launch(math.pi / 2)
		if check("a hit launches", right and left and up) then
			check("away from the attacker", right.X > 0 and left.X > 0 and up.X > 0, right)
			check("a cut to the right pushes right, to the left pushes left", right.Z > left.Z + 1, `{right} | {left}`)
			check("an upward cut launches higher", up.Y > right.Y, `{up.Y} {right.Y}`)
		end

		-- heavy: pressed and let go at once
		set(middle(def.heavy))
		H.press(ann, "ChargeStart", 0, EAST)
		Engine.run(0.1)
		H.press(ann, "ChargeRelease", 0, EAST)
		Engine.run(takes(def.heavy))
		local hits = H.hitsOn(ann, b.id)
		check("heavy hits once", #hits == 1 and hits[1].attack == "Heavy", #hits)
		check("heavy damage", hits[1] and H.near(hits[1].damage, def.heavy.damage, 0.6), hits[1] and hits[1].damage)

		-- charged: held until it is full
		set(middle(def.charged))
		H.press(ann, "ChargeStart", 0, EAST)
		Engine.run(0.3)
		check("charging is shown to everyone", #H.fx(cat, "Charge") >= 1)
		Engine.run(H.Game.Fighter.ChargeFull)
		H.press(ann, "ChargeRelease", 0, EAST)
		Engine.run(takes(def.charged))
		hits = H.hitsOn(ann, b.id)
		check("a charged attack hits", #hits >= 1 and hits[1].attack == "Charged", #hits)
		check("with full damage", hits[1] and H.near(hits[1].damage, def.charged.damage, 0.6), hits[1] and hits[1].damage)
		set(middle(def.charged))
		H.press(ann, "ChargeStart", 0, EAST)
		Engine.run(H.Game.Fighter.ChargeMax + takes(def.charged) + 0.2)
		check("held too long it lets go by itself", #H.fx(ann, "Swing") == 1, #H.fx(ann, "Swing"))

		-- special
		local special = def.special
		local far = if special.dash then special.dash.speed * special.dash.duration * 0.5 else middle(special)
		set(far)
		H.special(ann, 0, EAST)
		-- a puppet does not dash by itself; its client would
		if special.dash then
			a.root.AssemblyLinearVelocity = V(special.dash.speed, 0, 0)
		end
		Engine.run(takes(special) + 0.3)
		hits = H.hitsOn(ann, b.id)
		check(`{special.name} hits`, #hits >= 1, #hits)
		if special.rehit then
			local most = math.ceil(special.active / special.rehit) + 1
			check(`{special.name} strikes again, but not every frame`, #hits <= most, `{#hits} of at most {most}`)
		elseif special.shock then
			check(`{special.name} hits at most twice: blade and shockwave`, #hits <= 2, #hits)
			check("the shockwave is shown", #H.fx(ann, "Shock") == 1, #H.fx(ann, "Shock"))
			check("and reaches somebody behind", c.humanoid.Health < 100, c.humanoid.Health)
		else
			check(`{special.name} hits once`, #hits == 1, #hits)
		end
		ann:forget()
		H.fresh(a)
		H.special(ann, 0, EAST)
		Engine.run(0.4)
		check("the special has to recharge", #H.fx(ann, "Swing") == 0)
		local accepted
		for _, args in ann.inbox.AttackResult or {} do
			if args[1] == ann.seq then
				accepted = args[2]
			end
		end
		check("and the client is told so", accepted == false, accepted)
		Engine.run(special.cooldown)
		H.fresh(a)
		ann:forget()
		H.special(ann, 0, EAST)
		Engine.run(0.4)
		check("it is back after its cooldown", #H.fx(ann, "Swing", function(fx)
			return fx.attack == "Special"
		end) == 1)

		-- pressing as fast as the remote allows
		set(40)
		local began = Engine.now()
		while Engine.now() - began < 5 do
			H.light(ann, 0, EAST)
			Engine.run(0.09)
		end
		local fastest = light.windup + light.active + light.recovery - H.Game.Net.MaxWindupCredit
		local count = #H.fx(ann, "Swing")
		check("hammering the button is no faster than the weapon", count <= 5 / fastest + 2, `{count} swings in 5 s, one takes {fastest}`)
		check("but does attack", count >= 5 / (fastest + H.Game.Net.MaxWindupCredit) * 0.6, count)
		check(
			"one combo after another",
			(function()
				local steps = {}
				for _, fx in H.fx(ann, "Swing") do
					steps[fx.combo] = true
				end
				return steps[1] ~= nil and steps[2] ~= nil
			end)()
		)
		Engine.run(1)

		-- on the move
		set(middle(light))
		ann:walk(V(0, 0, 1))
		bob:walk(V(0, 0, 1))
		Engine.run(0.3)
		H.light(ann, 0, EAST)
		Engine.run(takes(light))
		check("side by side while walking", #H.hitsOn(ann, b.id) == 1, #H.hitsOn(ann, b.id))
		ann:walk(V(0, 0, 0))
		bob:walk(V(0, 0, 0))
		set(middle(light))
		ann:with(function()
			a.humanoid.Jump = true
		end)
		bob:with(function()
			b.humanoid.Jump = true
		end)
		Engine.run(0.12)
		H.light(ann, math.pi / 2, EAST)
		Engine.run(takes(light) + 0.2)
		check("in the air", #H.hitsOn(ann, b.id) == 1, #H.hitsOn(ann, b.id))

		-- several at once
		local wide = if def.charged.motion == "Spin" then def.charged else def.heavy
		if wide.motion == "Arc" or wide.motion == "Spin" then
			set(middle(wide), 1.6)
			H.place(c, ahead(middle(wide), -1.6), -EAST)
			Engine.run(0.1)
			H.press(ann, "ChargeStart", 0, EAST)
			Engine.run(if wide == def.charged then H.Game.Fighter.ChargeFull + 0.1 else 0.1)
			H.press(ann, "ChargeRelease", 0, EAST)
			Engine.run(takes(wide))
			check(
				"one swing hits two people, once each",
				#H.hitsOn(ann, b.id) == 1 and #H.hitsOn(ann, c.id) == 1,
				`{#H.hitsOn(ann, b.id)} {#H.hitsOn(ann, c.id)}`
			)
		end

		-- a wall in between: Pillar1 stands at (26.79, 11.1)
		H.fresh(a, b)
		Engine.run(H.Game.Fighter.StunReset + 0.1)
		if light.range > 6.5 then
			H.place(a, V(26.79 - 3.4, H.STAND, 11.1), EAST)
			H.place(b, V(26.79 + 3.4, H.STAND, 11.1), -EAST)
			Engine.run(0.1)
			ann:forget()
			H.light(ann, math.pi / 2, EAST)
			Engine.run(takes(light))
			check("a pillar stops the blade", #H.hitsOn(ann, b.id) == 0)
		end
	end)
end

-- guard, parry, dash, stun ----------------------------------------------------------------------------------------------------
if part == "rules" then
	H.boot({ patch = { GameConfig = "GameConfig.Match.Duration = 400" } })
	group("defence", FIGHT, function()
		local ann, bob, cat = table.unpack(ring(3))
		if not H.start({ ann, bob, cat }, { [ann] = "Greatsword", [bob] = "Greatsword", [cat] = "DualDaggers" }) then
			return
		end
		local a, b, c = H.fighter(ann), H.fighter(bob), H.fighter(cat)
		local light = H.Weapons.Weapons.Greatsword.light
		local G = H.Game.Guard
		local reach = 5.5
		local function set(yaw: number?)
			H.block(bob, false, 0)
			H.fresh(a, b, c)
			Engine.run(H.Game.Fighter.StunReset + 0.2)
			H.fresh(a, b, c)
			H.place(a, HERE, EAST)
			H.place(b, ahead(reach), yaw or -EAST)
			H.place(c, V(0, H.STAND, 38), 0)
			Engine.run(0.1)
			ann:forget()
			bob:forget()
		end
		local whole = light.windup + light.active + light.recovery + 0.1

		set()
		H.block(bob, true, -EAST)
		Engine.run(G.ParryWindow + 0.1)
		check("blocking shows", b.state == "Blocking" and b.model:GetAttribute("State") == "Blocking", b.state)
		H.light(ann, 0, EAST)
		Engine.run(whole)
		local hit = H.hitsOn(ann, b.id)[1]
		check("a block facing the blow holds", hit and hit.blocked == true)
		check("and lets a share through", hit and H.near(hit.damage, light.damage * G.Damage, 0.6), hit and hit.damage)
		check("and costs guard", b.guard < G.Max - light.guardDamage + 15, b.guard)

		set(EAST)
		H.block(bob, true, EAST)
		Engine.run(G.ParryWindow + 0.1)
		H.light(ann, 0, EAST)
		Engine.run(whole)
		hit = H.hitsOn(ann, b.id)[1]
		check("a block does not cover the back", hit and hit.blocked == false and H.near(hit.damage, light.damage, 0.6), hit and hit.damage)

		-- parry: the block goes up just before the blade arrives
		set()
		H.light(ann, 0, EAST)
		Engine.run(light.windup + light.active * 0.5 - G.ParryWindow * 0.5)
		H.block(bob, true, -EAST)
		Engine.run(0.35)
		local parry = H.fx(ann, "Parry")[1]
		check("a block raised in time parries", parry and parry.by == b.id and parry.against == a.id)
		check("no damage", b.humanoid.Health == 100, b.humanoid.Health)
		check("the attacker is stunned", a.state == "Stunned", a.state)
		H.light(ann, 0, EAST)
		Engine.run(0.1)
		check("and cannot attack", #H.fx(ann, "Swing") == 1, #H.fx(ann, "Swing"))
		H.block(bob, false, -EAST)

		-- block mashing does not parry everything
		set()
		H.light(ann, 0, EAST)
		local press = 0
		while press < light.windup + light.active do
			H.block(bob, true, -EAST)
			Engine.run(0.08)
			H.block(bob, false, -EAST)
			Engine.run(0.04)
			press += 0.12
		end
		Engine.run(0.3)
		check("a parry spent early is gone when the blade comes", #H.fx(ann, "Parry") == 0)

		-- guard break
		set()
		H.block(bob, true, -EAST)
		Engine.run(G.ParryWindow + 0.05)
		local broke = false
		for _ = 1, 6 do
			H.place(a, HERE, EAST)
			H.place(b, ahead(reach), -EAST)
			H.press(ann, "ChargeStart", 0, EAST)
			Engine.run(0.1)
			H.press(ann, "ChargeRelease", 0, EAST)
			Engine.run(1.25)
			if #H.fx(ann, "GuardBreak") > 0 then
				broke = true
				break
			end
		end
		check("guard breaks under heavy blows", broke)
		check("and leaves the blocker open", b.state == "Stunned" or b.guard <= G.BreakRestore + 1, `{b.state} {b.guard}`)

		-- dash
		set()
		H.light(ann, 0, EAST)
		Engine.run(light.windup - 0.02)
		H.dash(bob, V(1, 0, 0))
		Engine.run(0.5)
		check("a dash at the right moment slips through", #H.hitsOn(ann, b.id) == 0 and b.humanoid.Health == 100, b.humanoid.Health)
		check("dashes are shown", #H.fx(ann, "Dash") == 1)
		set()
		H.dash(bob, V(0, 0, 0))
		Engine.run(H.Game.Movement.DashTime + 0.25)
		H.light(ann, 0, EAST)
		H.dash(bob, V(1, 0, 0))
		Engine.run(whole)
		check("a second dash has to wait, and does not protect", #H.hitsOn(ann, b.id) == 1, #H.hitsOn(ann, b.id))

		-- interrupts and stun
		set()
		H.light(ann, 0, EAST)
		Engine.run(0.1)
		H.press(bob, "ChargeStart", 0, -EAST)
		local stunned = Engine.untilTrue(light.windup + light.active, function()
			return b.state == "Stunned"
		end)
		check("being hit stuns", stunned, b.state)
		-- letting go of the button while stunned: the charge is gone, now and when the stun is over
		H.press(bob, "ChargeRelease", 0, -EAST)
		Engine.run(light.hitstun * 0.6)
		check("for as long as it should", b.state == "Stunned", b.state)
		Engine.run(light.hitstun)
		local own = #H.fx(ann, "Swing", function(fx)
			return fx.id == b.id
		end)
		check("and stops the own attack", own == 0, own)
		check(
			"stun ends",
			Engine.untilTrue(1.5, function()
				return b.state == "Idle"
			end),
			b.state
		)

		-- an endless combo is impossible
		set()
		H.place(c, ahead(reach + 4), -EAST)
		local stunned, longest = 0, 0
		for _ = 1, 60 * 6 do
			H.S.Combat.attack(c, "Light", 0, -EAST, 0)
			H.S.Combat.attack(a, "Light", 0, EAST, 0)
			b.humanoid.Health = 100
			H.place(b, ahead(reach), b.yaw)
			Engine.step()
			stunned = if b.state == "Stunned" then stunned + 1 / 60 else 0
			longest = math.max(longest, stunned)
		end
		check("nobody can be kept stunned", longest <= H.Game.Fighter.MaxStunChain + 0.6, longest)

		-- protection
		set()
		H.S.Fighter.protect(b, 1.5)
		check("protection shows", b.model:GetAttribute("Protected") == true)
		H.light(ann, 0, EAST)
		Engine.run(whole)
		check("and holds", b.humanoid.Health == 100, b.humanoid.Health)
		H.S.Fighter.protect(b, 3)
		H.light(bob, 0, -EAST)
		Engine.run(0.3)
		check("attacking ends it", b.model:GetAttribute("Protected") == false)
		Engine.run(0.6)

		-- two blows in the same frame
		set()
		H.light(ann, 0, EAST)
		H.light(bob, 0, -EAST)
		Engine.run(whole)
		check(
			"two people strike at once: somebody is hit, nobody twice",
			#H.hitsOn(ann, a.id) <= 1 and #H.hitsOn(ann, b.id) <= 1 and #H.fx(ann, "Hit") >= 1,
			#H.fx(ann, "Hit")
		)
	end)
	group("lag", with(FIGHT, "HitboxService"), function()
		-- the attacker sees the target where it was a moment ago; the server looks back in time for it
		local ann, bob = Engine.clients[1], Engine.clients[2]
		H.waitPhase("Active", 60)
		local a, b = H.fighter(ann), H.fighter(bob)
		if not (a and b) then
			return
		end
		H.fresh(a, b)
		H.place(a, HERE, EAST)
		H.place(b, V(6, H.STAND, -12), 0)
		bob:walk(V(0, 0, 1))
		Engine.run(0.5)
		local then_ = Engine.serverTime()
		local where = b.root.Position
		Engine.run(0.15)
		local remembered = H.S.Hitbox.positionAt(b, then_)
		check("the server remembers where people were", (remembered - where).Magnitude < 0.8, (remembered - where).Magnitude)
		check("and not for ever", (H.S.Hitbox.positionAt(b, then_ - 100) - b.root.Position).Magnitude < 40)
		bob:walk(V(0, 0, 0))
	end)
end

-- eliminations and who gets them -----------------------------------------------------------------------------------------------
if part == "credit" then
	H.boot({ patch = { GameConfig = "GameConfig.Match.Duration = 400" } })
	group("eliminations", with(FIGHT, "ScoreService", "ArenaService", "KnockbackService"), function()
		local ann, bob, cat, dan = table.unpack(ring(4))
		if
			not H.start({ ann, bob, cat, dan }, { [ann] = "Greatsword", [bob] = "Greatsword", [cat] = "Greatsword", [dan] = "Greatsword" })
		then
			return
		end
		local light = H.Weapons.Weapons.Greatsword.light
		local S = H.Game.Score
		local function alive(client): any
			Engine.untilTrue(8, function()
				local f = H.fighter(client)
				return f ~= nil and f.alive
			end)
			Engine.run(H.Game.Match.SpawnProtection + 0.1)
			return H.fighter(client)
		end
		local function set()
			local a, b, c = alive(ann), alive(bob), alive(cat)
			H.fresh(a, b, c)
			H.place(a, HERE, EAST)
			H.place(b, ahead(5.5), -EAST)
			H.place(c, V(0, H.STAND, 38), 0)
			Engine.run(0.2)
			ann:forget()
			return a, b, c
		end
		local function strike()
			H.light(ann, 0, EAST)
			Engine.run(light.windup + light.active + 0.1)
		end
		local OUT = V(0, 90, 150)

		local a, b, c = set()
		b.humanoid.Health = 5
		strike()
		local mine, theirs = H.row(a.id), H.row(b.id)
		check(
			"beaten: killer and victim are counted",
			mine.eliminations == 1 and theirs.deaths == 1 and mine.ringOuts == 0,
			`{mine.eliminations} {theirs.deaths}`
		)
		check("points", mine.score == S.Elimination, mine.score)
		local feed = cat:last("KillFeed")
		check(
			"the kill feed names both",
			feed and feed.killerId == a.id and feed.victimId == b.id and feed.cause == "Health" and feed.weapon == "Greatsword"
		)
		check("and says what the winner had left", feed.health == 100 and feed.ended == 0, feed.health)
		check("and the effect is shown", #H.fx(ann, "Elim") == 1, #H.fx(ann, "Elim"))
		local at = Engine.now()
		check("back after the respawn delay", Engine.untilTrue(8, function()
			local f = H.fighter(bob)
			return f and f.alive
		end) and H.near(Engine.now() - at, H.Game.Match.RespawnDelay, 1.2), Engine.now() - at)
		local back = H.fighter(bob)
		check("protected at first", back.model:GetAttribute("Protected") == true)
		check("with full health and the same weapon", back.humanoid.Health == 100 and back.weapon == "Greatsword")

		a, b, c = set()
		strike()
		H.place(b, OUT)
		Engine.run(1)
		mine, theirs = H.row(a.id), H.row(b.id)
		check(
			"a ring-out after a hit belongs to the hitter",
			mine.ringOuts == 1 and mine.eliminations >= 1 and theirs.deaths == 2,
			`{mine.ringOuts} {mine.eliminations} {theirs.deaths}`
		)
		feed = cat:last("KillFeed")
		check("and is called that", feed.cause == "RingOut" and feed.killerId == a.id, feed.cause)

		a, b, c = set()
		local before = { H.row(a.id).score, H.row(c.id).score }
		Engine.run(S.CreditWindow + 0.5)
		H.place(b, OUT)
		Engine.run(1)
		check(
			"walking off alone gives nobody points",
			H.row(a.id).score == before[1] and H.row(c.id).score == before[2] and H.row(b.id).deaths == 3
		)
		feed = cat:last("KillFeed")
		check("and names nobody", feed.killerId == nil and feed.victimId == b.id)

		a, b, c = set()
		strike()
		Engine.run(S.CreditWindow + 1)
		local kills = H.row(a.id).ringOuts
		H.place(b, OUT)
		Engine.run(1)
		check("an old hit is forgotten", H.row(a.id).ringOuts == kills)

		-- assist: c wounds, a finishes
		a, b, c = set()
		H.place(a, V(0, H.STAND, 38), 0)
		H.place(c, HERE, EAST)
		Engine.run(0.1)
		H.light(cat, 0, EAST)
		Engine.run(light.windup + light.active + light.recovery + 0.2)
		H.place(c, V(0, H.STAND, 38), 0)
		H.place(a, HERE, EAST)
		H.fresh(a)
		H.place(b, ahead(5.5), -EAST)
		b.humanoid.Health = 5
		Engine.run(0.7)
		local was = H.row(c.id).assists
		strike()
		check("whoever wounded gets an assist", H.row(c.id).assists == was + 1, H.row(c.id).assists)
		feed = cat:last("KillFeed")
		check("which the feed mentions", feed and #feed.assists == 1, feed and #feed.assists)

		-- a streak
		a = alive(ann)
		local start = H.row(a.id).streak
		for _ = 1, 3 do
			a, b, c = set()
			Engine.run(S.MultiKillWindow + 0.2)
			b.humanoid.Health = 5
			strike()
		end
		check("streaks grow", H.row(a.id).streak == start + 3, H.row(a.id).streak)
		a, b, c = set()
		H.place(a, OUT)
		Engine.run(1)
		check("and end with an elimination", H.row(ann.id).streak == 0, H.row(ann.id).streak)

		-- both at once
		a, b, c = set()
		a.humanoid.Health, b.humanoid.Health = 1, 1
		local da, db = H.row(a.id).deaths, H.row(b.id).deaths
		H.light(ann, 0, EAST)
		H.light(bob, 0, -EAST)
		Engine.run(1)
		da, db = H.row(ann.id).deaths - da, H.row(bob.id).deaths - db
		check("two people strike at once: nobody is eliminated twice", da <= 1 and db <= 1 and da + db >= 1, `{da} {db}`)
		a, b, c = set()
		H.place(a, OUT)
		H.place(b, OUT + V(5, 0, 0))
		da, db = H.row(a.id).deaths, H.row(b.id).deaths
		Engine.run(1)
		check("two people fall at once", H.row(ann.id).deaths == da + 1 and H.row(bob.id).deaths == db + 1)
		check("everybody comes back", alive(ann) ~= nil and alive(bob) ~= nil)
	end)
	group("launched players fly", with(FIGHT, "KnockbackService", "MovementService"), function()
		local ann, bob = Engine.clients[1], Engine.clients[2]
		Engine.run(3)
		local a, b = H.fighter(ann), H.fighter(bob)
		H.fresh(a, b)
		H.place(a, HERE, EAST)
		H.place(b, ahead(5.5), -EAST)
		Engine.run(0.3)
		bob:forget()
		H.S.Knockback.launch(b, V(60, 40, 0), 0.4)
		Engine.run(0.1)
		check("the client is told", bob:last("Knockback") ~= nil)
		local from, high = ahead(5.5), 0
		Engine.untilTrue(1.5, function()
			high = math.max(high, b.root.Position.Y - from.Y)
			return false
		end)
		check("it went up and away", high > 3 and b.root.Position.X > from.X + 8, `{high} {b.root.Position}`)
		check("and is not pulled back for it", b.root.Position.X > from.X + 8 and bob.inbox.Correct == nil)
	end)
end

-- saving --------------------------------------------------------------------------------------------------------------------------
if part == "data" then
	Engine.services.studio = false -- a live server: in Studio one failed load switches saving off for good
	H.boot()
	local stores = Engine.stores
	local function saved(id: number): any
		for _, store in stores.stores do
			for key, entry in store do
				if key:find(tostring(id), 1, true) then
					return entry.value, key
				end
			end
		end
		return nil
	end
	local function anyNumber(value: any, wanted: number): boolean
		if type(value) == "table" then
			for _, v in value do
				if anyNumber(v, wanted) then
					return true
				end
			end
			return false
		end
		return value == wanted
	end
	group("saving and loading", { "DataService", "ProfileSchema" }, function()
		local ann = H.join("Ann")
		local profile = Engine.call(H.S.Data.waitFor, ann.player, 10)
		if not check("a new player gets a profile", profile ~= nil) then
			return
		end
		local view = ann:last("Profile")
		check("the client is told", view ~= nil and type(view.currency) == "number" and view.saving == true)
		check(
			"an update is accepted",
			H.S.Data.update(ann.player, function(p)
				p.currency = 1234
			end)
		)
		Engine.run(1)
		check("and shown", ann:last("Profile").currency == 1234)
		ann:leave()
		Engine.run(5)
		check("leaving saves", anyNumber(saved(ann.id), 1234))
		local again = Engine.join("Ann", ann.id, {})
		again.id, again.seq = ann.id, 0
		profile = Engine.call(H.S.Data.waitFor, again.player, 15)
		check("coming back loads", profile and profile.currency == 1234, profile and profile.currency)

		-- a store that fails now and then
		H.S.Data.update(again.player, function(p)
			p.currency = 1300
		end)
		stores.fail(2)
		again:leave()
		Engine.run(30)
		check("a save is tried again after failures", anyNumber(saved(ann.id), 1300))
		stores.fail(0)

		-- a store that is down while loading: play, but never overwrite
		stores.failing = true
		local third = Engine.join("Ann", ann.id, {})
		third.id, third.seq = ann.id, 0
		Engine.run(45)
		view = third:last("Profile")
		check("without data the player can still play", view ~= nil)
		check("and is told nothing will be saved", view ~= nil and view.saving == false, view and view.saving)
		stores.failing = false
		H.S.Data.update(third.player, function(p)
			p.currency = 7
		end)
		Engine.run(5)
		third:leave()
		Engine.run(10)
		check("a failed load never overwrites the save", anyNumber(saved(ann.id), 1300) and not anyNumber(saved(ann.id), 7))

		-- the server closes
		local dan = H.join("Dan")
		Engine.call(H.S.Data.waitFor, dan.player, 10)
		H.S.Data.update(dan.player, function(p)
			p.currency = 4321
		end)
		check("closing finishes in time", Engine.close())
		check("and saved everybody", anyNumber(saved(dan.id), 4321))
	end)
	group("settings", { "DataService", "ProfileSchema" }, function()
		local eve = H.join("Eve")
		Engine.call(H.S.Data.waitFor, eve.player, 10)
		eve:send("SaveSettings", { Sensitivity = 1.7, ReducedEffects = true })
		Engine.run(2)
		-- the server does not send them back (the client has them already), so ask the server
		local function kept(): any
			return H.S.Data.get(eve.player).settings
		end
		check("settings are kept", kept().Sensitivity == 1.7 and kept().ReducedEffects == true)
		Engine.net.hostile = true
		eve:send(
			"SaveSettings",
			{ Sensitivity = 0 / 0, Junk = string.rep("x", 5000), ReducedEffects = "yes", TouchLayout = { A = { 1, 2, 3, 4, 5 } } }
		)
		Engine.net.hostile = false
		Engine.run(2)
		check(
			"nonsense is not",
			kept().Sensitivity == kept().Sensitivity and kept().Junk == nil and kept().ReducedEffects == true,
			`{kept().Sensitivity} {kept().Junk} {kept().ReducedEffects}`
		)
		eve:leave()
		Engine.run(5)
		local again = Engine.join("Eve", eve.id, {})
		again.id, again.seq = eve.id, 0
		Engine.call(H.S.Data.waitFor, again.player, 15)
		Engine.run(1)
		local view = again:last("Profile")
		check("and they are there the next time", view ~= nil and view.settings.Sensitivity == 1.7 and view.settings.ReducedEffects == true)
	end)
	group("junk in the store", { "DataService", "ProfileSchema" }, function()
		local _, key = saved(101)
		local storeName
		for name, store in stores.stores do
			if key and store[key] then
				storeName = name
			end
		end
		if not storeName then
			return
		end
		for i, junk in { 5, "text", {}, { currency = "lots", owned = 3, equipped = false, version = 99999 }, { data = { currency = -5 } } } do
			local id = 7000 + i
			stores.stores[storeName][key:gsub("101", tostring(id))] = { value = junk, version = 1, created = 0, updated = 0 }
			local client = Engine.join("Junk" .. i, id, {})
			local profile = Engine.call(H.S.Data.waitFor, client.player, 45)
			check(`broken save {i} does not break the game`, profile == nil or type(profile.currency) == "number")
			client:leave()
			Engine.run(3)
		end
	end)
end

-- cosmetics -------------------------------------------------------------------------------------------------------------------------
if part == "shop" then
	H.boot()
	group("buying and wearing", with(FIGHT, "DataService", "CosmeticsService"), function()
		local priced = {}
		for id, item in H.Progression.Cosmetics do
			if item.price and item.price > 0 then
				table.insert(priced, { id = id, price = item.price, item = item })
			end
		end
		table.sort(priced, function(p, q)
			return p.price < q.price or (p.price == q.price and p.id < q.id)
		end)
		if not check("there is something to buy", #priced > 0) then
			return
		end
		local ann, bob = H.join("Ann"), H.join("Bob")
		Engine.call(H.S.Data.waitFor, ann.player, 10)
		local want = priced[1]
		H.S.Data.update(ann.player, function(p)
			p.currency = want.price - 1
		end)
		ann:call("BuyCosmetic", want.id)
		check("one Shard short is not enough", ann:last("Profile").currency == want.price - 1 and not ann:last("Profile").owned[want.id])
		ann:call("EquipCosmetic", want.id, true)
		local slot = H.Progression.slotOf(want.item)
		check("what is not owned cannot be worn", ann:last("Profile").equipped[slot] ~= want.id)
		H.S.Data.update(ann.player, function(p)
			p.currency = want.price + 10
		end)
		ann:call("BuyCosmetic", want.id)
		Engine.run(0.5)
		check("bought", ann:last("Profile").owned[want.id] == true and ann:last("Profile").currency == 10, ann:last("Profile").currency)
		Engine.run(1)
		ann:call("BuyCosmetic", want.id)
		check("not twice", ann:last("Profile").currency == 10)
		ann:call("EquipCosmetic", want.id, true)
		Engine.run(0.5)
		check("worn", ann:last("Profile").equipped[slot] == want.id, ann:last("Profile").equipped[slot])

		-- one of every kind shows on the fighter
		local worn = {}
		H.S.Data.update(ann.player, function(p)
			p.currency = 1e6
		end)
		for _, entry in priced do
			local kind = entry.item.kind
			local fits = kind ~= "Skin" or entry.item.weapon == "Spear"
			if not worn[kind] and fits then
				worn[kind] = entry.id
				Engine.run(1)
				ann:call("BuyCosmetic", entry.id)
				ann:call("EquipCosmetic", entry.id, true)
			end
		end
		if H.start({ ann, bob }, { [ann] = "Spear", [bob] = "Spear" }) then
			local f = H.fighter(ann)
			for _, kind in { "Skin", "Trail", "ElimEffect" } do
				if worn[kind] then
					check(`{kind} is on the fighter`, f.model:GetAttribute(kind) == worn[kind], f.model:GetAttribute(kind))
				end
			end
		end
		-- the same strength for everyone
		check(
			"nothing on sale changes a fight",
			(function()
				for _, item in H.Progression.Cosmetics do
					if item.damage or item.speed or item.health then
						return false
					end
				end
				return true
			end)()
		)
	end)
end

-- the arena -----------------------------------------------------------------------------------------------------------------------------
local function snapshot(): { [any]: any }
	local out = {}
	for _, d in Engine.service("Workspace").Arena:GetDescendants() do
		if d:IsA("BasePart") and d.Parent.Parent.Name ~= "Movers" then
			out[d] = { d.CFrame, d.CanCollide, d.Transparency, d.Parent }
		end
	end
	return out
end
local function differences(before: { [any]: any }): number
	local n = 0
	for d, was in before do
		if
			d.Parent == nil
			or (d.CFrame.Position - was[1].Position).Magnitude > 0.05
			or d.CanCollide ~= was[2]
			or math.abs(d.Transparency - was[3]) > 0.01
		then
			n += 1
		end
	end
	return n
end
if part == "arena" then
	H.boot({
		patch = {
			GameConfig = "GameConfig.Match.Duration = 400",
			ArenaConfig = "ArenaConfig.Vent.Every = 8 ArenaConfig.Bridge.RestoreAfter = 6",
		},
	})
	group("ground, bridges, pads, vents", with(FIGHT, "ArenaService"), function()
		local ann, bob = table.unpack(ring(2))
		if not H.start({ ann, bob }) then
			return
		end
		local Arena = H.S.Arena
		local a = H.fighter(ann)
		check("on the Crown is inside", not Arena.isOutside(V(0, 103, 0)))
		check("below the floor is outside", Arena.isOutside(V(0, 40, 0)))
		check("far away is outside", Arena.isOutside(V(400, 103, 0)))
		-- every spawn has ground under it
		for _, spawn in Engine.service("Workspace").Arena.Spawns:GetChildren() do
			local hit = Engine.service("Workspace"):Raycast(spawn.Position + V(0, 4, 0), V(0, -14, 0))
			check(`{spawn.Name} is above ground`, hit ~= nil)
			local look = H.S.Spawn.ahead(spawn.Position) - spawn.Position
			local way, missing = V(look.X, 0, look.Z).Unit, 0
			for step = 2, 30, 2 do
				local at = spawn.Position + way * step
				if not Engine.service("Workspace"):Raycast(V(at.X, spawn.Position.Y + 4, at.Z), V(0, -14, 0)) then
					missing += 1
				end
			end
			check(`running straight ahead from {spawn.Name} is safe`, missing == 0, missing)
		end
		-- bots hand over the ground they have found already: the answer has to be the same as without it
		local function agree(where: string)
			local asked, differ, unsafe = 0, 0, 0
			for x = -150, 150, 5 do
				for z = -150, 150, 5 do
					for _, y in { 100.5, 103, 109, 116, 124 } do
						local ground = H.S.Hitbox.ground(V(x, y, z), 9)
						if ground then
							local full = Arena.isSafe(V(x, y, z))
							asked += 1
							unsafe += if full then 0 else 1
							differ += if Arena.isSafe(V(x, y, z), ground) == full then 0 else 1
						end
					end
				end
			end
			check(`{where}: one look at the ground says the same as two`, asked > 500 and differ == 0, `{differ} of {asked}`)
			return unsafe
		end
		local quiet = agree("all is calm")
		-- a bridge
		local before = snapshot()
		local bridge = Engine.service("Workspace").Arena.Bridges.Bridge1
		local plank = bridge:GetChildren()[4].PrimaryPart
		Arena.strike(plank.Position + V(0, 1, 0), 2, 50)
		Engine.run(0.3)
		local cracked = false
		for _, args in ann.inbox.ArenaFx or {} do
			cracked = cracked or (args[1].k == "Plank" and args[1].state == "Crack")
		end
		check("a plank cracks at half health", cracked)
		check("and still carries", plank.CanCollide == true)
		Arena.strike(plank.Position + V(0, 1, 0), 2, 60)
		check("what is about to fall is not safe", not Arena.isSafe(plank.Position + V(0, 3, 0)))
		local below = H.S.Hitbox.ground(plank.Position + V(0, 3, 0), 9)
		check("nor with the ground at hand", below ~= nil and not Arena.isSafe(plank.Position + V(0, 3, 0), below))
		agree(`a plank is falling ({quiet} unsafe before)`)
		Engine.run(1.5)
		check("then it breaks", plank.CanCollide == false or plank.Parent == nil or plank.Position.Y < 95)
		Engine.run(8)
		check("and comes back", differences(before) == 0, differences(before))
		-- vents
		local erupted, lifted = 0, 0
		Engine.untilTrue(20, function()
			local vent = Engine.service("Workspace").Arena.Vents.Vent1.PrimaryPart.Position
			if (a.root.Position - (vent + V(0, 3, 0))).Magnitude > 3 and erupted == 0 and a.alive then
				H.place(a, V(vent.X, H.STAND, vent.Z), 0)
			end
			erupted = 0
			for _, args in ann.inbox.ArenaFx or {} do
				if args[1].k == "Vent" and args[1].state == "Erupt" then
					erupted += 1
				end
			end
			lifted = math.max(lifted, a.root.AssemblyLinearVelocity.Y)
			return erupted > 0 and lifted > 20
		end)
		check("vents erupt", erupted > 0)
		check("and throw people up", lifted > 20, lifted)
		-- pads and movers work without a match too
		Arena.setRunning(false)
		local mover = Engine.service("Workspace").Arena.Movers.Mover1.PrimaryPart
		local from = mover.Position
		Engine.run(3)
		check("platforms keep moving", (mover.Position - from).Magnitude > 3, (mover.Position - from).Magnitude)
		Arena.setRunning(true)
		Arena.reset()
		Engine.run(1)
		check("reset puts everything back", differences(before) == 0, differences(before))
	end)
end
if part == "events" then
	H.boot({
		patch = {
			GameConfig = "GameConfig.Match.Duration = 400",
			ArenaConfig = "for _, e in ArenaConfig.Events.List do e.warning, e.duration = 2, 6 end",
		},
	})
	group("arena events", with(FIGHT, "ArenaService"), function()
		local ann, bob = table.unpack(ring(2))
		if not H.start({ ann, bob }) then
			return
		end
		local workspace = Engine.service("Workspace")
		local before, gravity = snapshot(), workspace.Gravity
		for _, event in H.Arena.Events.List do
			ann:forget()
			check(`{event.id} starts`, H.S.Arena.startEvent(event.id) == true)
			check(`{event.id}: no second event at the same time`, H.S.Arena.startEvent(event.id) == false)
			Engine.run(0.3)
			local info = ann:last("ArenaEvent")
			check(`{event.id} is announced`, info and info.id == event.id and info.phase == "Warning", info and info.phase)
			local changed, active = false, false
			local a, b = H.fighter(ann), H.fighter(bob)
			if a and b then
				H.fresh(a, b)
				H.place(a, V(40, H.STAND, 20), 0)
				H.place(b, V(-40, H.STAND, 20), 0)
			end
			local stood = a and a.root.Position
			local blown = 0
			Engine.untilTrue(event.warning + event.duration + 12, function()
				local now = ann:last("ArenaEvent")
				active = active or now.phase == "Active"
				if now.phase == "Active" then
					changed = changed or workspace.Gravity ~= gravity or differences(before) > 0
					if a and a.alive and stood then
						blown = math.max(blown, V(a.root.Position.X - stood.X, 0, a.root.Position.Z - stood.Z).Magnitude)
					end
				end
				return now.phase == "Over"
			end)
			check(`{event.id} becomes active and ends`, active and ann:last("ArenaEvent").phase == "Over", ann:last("ArenaEvent").phase)
			if event.id == "LowGravity" or event.id == "FallingPlatforms" or event.id == "CentralCollapse" then
				check(`{event.id} changes the arena`, changed)
			elseif event.id == "WindSurge" then
				check("the wind pushes (each client moves itself; a puppet stands)", active, blown)
			end
			Engine.run(6)
			check(
				`{event.id} leaves nothing behind`,
				workspace.Gravity == gravity and differences(before) == 0,
				`gravity {workspace.Gravity}, {differences(before)} parts changed`
			)
		end
		check("an unknown event is refused", H.S.Arena.startEvent("Nonsense") == false)
		-- Double Impact really doubles
		local a, b = H.fighter(ann), H.fighter(bob)
		H.fresh(a, b)
		H.S.Damage.setKnockbackScale(1)
		local function thrown(): number
			H.fresh(a, b)
			Engine.run(2.5)
			H.place(a, HERE, EAST)
			H.place(b, ahead(5), -EAST)
			H.fresh(a, b)
			bob:forget()
			H.S.Damage.apply(
				b,
				{ from = a, amount = 5, cause = "Health", attack = "Light", weapon = a.weapon, knockback = V(40, 20, 0), hitstun = 0.1 }
			)
			Engine.run(0.1)
			local v = bob:last("Knockback")
			return if v then v.Magnitude else 0
		end
		local normal = thrown()
		H.S.Damage.setKnockbackScale(1.6)
		local strong = thrown()
		H.S.Damage.setKnockbackScale(1)
		check("a knockback scale works", normal > 0 and H.near(strong / normal, 1.6, 0.1), strong / normal)
		-- an event running when the match ends
		H.S.Arena.startEvent("LowGravity")
		Engine.run(4)
		H.S.Match.skip()
		H.waitPhase("Results", 20)
		Engine.run(3)
		check("the end of a match ends its event", workspace.Gravity == gravity, workspace.Gravity)
	end)
end

-- bots -----------------------------------------------------------------------------------------------------------------------------------
if part == "bots" then
	H.boot({
		nonstop = true,
		fast = false,
		patch = {
			GameConfig = "GameConfig.Match.Duration = 90 GameConfig.Match.Intermission = 2 GameConfig.Match.WeaponSelect = 4 GameConfig.Match.Results = 2 GameConfig.Bots.WaitBeforeFill = 2",
		},
	})
	group("bots fill a match and fight", with(FIGHT, "BotService", "ScoreService", "KnockbackService", "ArenaService"), function()
		local ann = H.join("Ann")
		ann:send("JoinMatch")
		H.waitPhase("WeaponSelect", 60)
		ann:send("SelectWeapon", "Spear", true)
		check("the match starts with bots", H.waitPhase("Active", 60), H.phase())
		local bots = 0
		for _, p in H.S.Match.participants() do
			bots += if p.isBot then 1 else 0
		end
		check("filled up to the number in the configuration", bots + 1 == H.Game.Bots.FillTo, bots)
		local swings, hits, alone, falls = 0, 0, 0, 0
		H.S.Damage.Damaged:Connect(function(_, from)
			hits += if from then 1 else 0
		end)
		H.S.Damage.Eliminated:Connect(function(e)
			falls += if e.cause == "RingOut" then 1 else 0
			alone += if e.cause == "RingOut" and not e.killer then 1 else 0
		end)
		local real = os.clock()
		local stuck: { [number]: { any } } = {}
		local still = 0
		for second = 1, 60 do
			Engine.run(1)
			for _, f in H.S.Fighter.all() do
				if f.id < 0 then
					local last = stuck[f.id]
					if last and (last[1] - f.root.Position).Magnitude < 0.5 then
						last[2] += 1
						still = math.max(still, last[2])
					else
						stuck[f.id] = { f.root.Position, 0 }
					end
				end
			end
			if second % 10 == 0 then
				swings += #H.fx(ann, "Swing")
				ann:forget("CombatFx")
			end
		end
		real = os.clock() - real
		check("bots attack", swings > 30, swings)
		check("and hit", hits > 10, hits)
		check("no bot stands still for long", still < 12, `{still} seconds`)
		local best, deaths = 0, 0
		for _, row in H.S.Score.rows() do
			best = math.max(best, row.score)
			deaths += row.deaths
		end
		check("somebody scores", best > 0, best)
		check(
			"bots do not simply walk off the edge",
			alone <= math.max(3, falls * 0.5),
			`{alone} of {falls} falls alone, {deaths} eliminations`
		)
		print(`  60 seconds with {bots} bots took {string.format("%.1f", real)} s; {hits} hits, {deaths} eliminations, best score {best}`)
		check("fast enough to test with", real < 60, real)
		check(
			"bots leave as people arrive",
			(function()
				local more = {}
				for i = 1, 3 do
					table.insert(more, H.join("New" .. i))
					more[i]:send("JoinMatch")
				end
				H.waitPhase("Results", 60)
				H.waitPhase("WeaponSelect", 60)
				Engine.run(1)
				local people, robots = 0, 0
				for _, p in H.S.Match.participants() do
					if p.isBot then
						robots += 1
					else
						people += 1
					end
				end
				return people == 4 and robots == H.Game.Bots.FillTo - 4
			end)()
		)
	end)
end

-- real clients ------------------------------------------------------------------------------------------------------------------------------
-- a server that plays on by itself ------------------------------------------------------------------------------------------------------
if part == "nonstop" then
	H.boot({
		nonstop = true,
		patch = {
			GameConfig = "GameConfig.Bots.Enabled = true GameConfig.Match.Duration = 60 GameConfig.Match.JoinUntilLeft = 10",
		},
	})
	group("matches with nobody there", with(FIGHT, "BotService", "ScoreService"), function()
		check("a match begins without anybody", H.waitPhase("Active", 30), H.phase())
		check("as full as any", #H.S.Match.participants() == H.Game.Bots.FillTo, #H.S.Match.participants())
		Engine.run(10)
		local seen = 0
		H.S.Match.PhaseChanged:Connect(function(phase)
			seen += if phase == "Active" then 1 else 0
		end)
		local ann = H.join("Ann")
		check("a visitor sees it running", ann:last("Match").phase == "Active" and not ann:last("Match").inMatch)
		ann:send("JoinMatch")
		Engine.run(0.3)
		check("and chooses a weapon at once", ann:last("Match").phase == "WeaponSelect" and H.phase() == "Active")
		ann:send("SelectWeapon", "Spear", true)
		check(
			"and is in it",
			Engine.untilTrue(5, function()
				return H.fighter(ann) ~= nil
			end)
		)
		check("the same match", seen == 0)
		Engine.run(5)
		ann:send("LeaveMatch")
		Engine.run(1)
		check("it goes on when they leave", H.phase() == "Active", H.phase())
		check("they are in the menu", not ann:last("Match").inMatch and H.fighter(ann) == nil)
		Engine.run(8)
		check("the field stays full", #H.S.Match.participants() == H.Game.Bots.FillTo, #H.S.Match.participants())
		check("and fights on", H.phase() == "Active" and #H.S.Fighter.all() >= 2, #H.S.Fighter.all())
		ann:send("JoinMatch")
		Engine.run(0.3)
		ann:send("SelectWeapon", "Spear", true)
		Engine.run(2)
		check("the way back is open", H.fighter(ann) ~= nil and seen == 0)
		ann:leave()
		Engine.run(1)
		check("nor does it stop when they leave the server", H.phase() == "Active", H.phase())
		check(
			"the next match follows by itself",
			Engine.untilTrue(120, function()
				return seen >= 1
			end),
			H.phase()
		)
		check("with the usual number", #H.S.Match.participants() == H.Game.Bots.FillTo, #H.S.Match.participants())
	end)
	group("nobody waits long for bots", { "MatchService" }, function()
		check(
			"a match is nearly over",
			Engine.untilTrue(200, function()
				local left = (H.S.Match.info({ UserId = 0 }).endsAt or 0) - Engine.serverTime()
				return H.phase() == "Active" and left < 24 and left > 20
			end)
		)
		H.Game.Match.JoinUntilLeft = 30
		local late = H.join("Late")
		late:send("JoinMatch")
		Engine.run(0.5)
		check("too late for this one", late:last("Match").inMatch and late:last("Match").phase == "Intermission", late:last("Match").phase)
		check("it is still going on", H.phase() == "Active", H.phase())
		check(
			"but not for long",
			Engine.untilTrue(H.Game.Match.HurryUp + 1, function()
				return H.phase() ~= "Active"
			end),
			H.phase()
		)
		check("and then it is their turn", H.waitPhase("WeaponSelect", 10) and late:last("Match").phase == "WeaponSelect", H.phase())
		late:leave()
	end)
	group("without bots nobody fights alone", { "MatchService" }, function()
		H.Game.Bots.Enabled = false
		Engine.run(10)
		check("the match ends", H.phase() == "Waiting", H.phase())
		check("and the arena is empty", #H.S.Fighter.all() == 0, #H.S.Fighter.all())
	end)
end

-- another weapon in the middle of a match -------------------------------------------------------------------------------------------------
if part == "change" then
	H.boot({ patch = { GameConfig = "GameConfig.Match.Duration = 60" } })
	group("changing weapons during a match", with(FIGHT, "ScoreService", "ProgressionService"), function()
		local ann, bob = H.join("Ann", { scripts = true }), H.join("Bob")
		if not H.start({ ann, bob }, { [ann] = "Greatsword", [bob] = "Spear" }) then
			return
		end
		local State = ann:module("State")
		local function fall(client: any)
			local before = H.fighter(client)
			Engine.call(function()
				H.S.Damage.eliminate(before, "RingOut")
			end)
			Engine.untilTrue(10, function()
				local fighter = H.fighter(client)
				return fighter ~= nil and fighter ~= before and fighter.alive
			end)
			Engine.run(0.5)
		end
		Engine.run(5)
		local a = H.fighter(ann)
		ann:send("SelectWeapon", "BattleAxe", false)
		ann:send("SelectWeapon", "NoSuchThing", true)
		Engine.run(0.3)
		fall(ann)
		check("only a confirmed choice counts", H.fighter(ann).weapon == "Greatsword", H.fighter(ann).weapon)
		a = H.fighter(ann)
		ann:send("SelectWeapon", "BattleAxe", true)
		Engine.run(0.5)
		check("not in the middle of a fight", a.weapon == "Greatsword" and a.model:GetAttribute("Weapon") == "Greatsword")
		check("they are told when", tostring(ann:last("Notify").detail):find("next come back") ~= nil, ann:last("Notify").detail)
		check("the table shows what is in the hands", H.row(ann.id).weapon == "Greatsword", H.row(ann.id).weapon)
		fall(ann)
		a = H.fighter(ann)
		check("they come back with it", a.weapon == "BattleAxe" and a.model:GetAttribute("Weapon") == "BattleAxe", a.weapon)
		check("their own screen knows", State.get("Weapon") == "BattleAxe", State.get("Weapon"))
		check("so does the table", H.row(ann.id).weapon == "BattleAxe", H.row(ann.id).weapon)
		check("the others keep theirs", H.fighter(bob).weapon == "Spear")
		ann:send("SelectWeapon", "Spear", true)
		Engine.run(0.3)
		ann:send("SelectWeapon", "BattleAxe", true)
		Engine.run(0.3)
		fall(ann)
		check("the old one again: nothing changes", H.fighter(ann).weapon == "BattleAxe", H.fighter(ann).weapon)
		-- longest with the axe; the daggers only come towards the end
		Engine.run(28)
		ann:send("SelectWeapon", "DualDaggers", true)
		Engine.run(0.3)
		fall(ann)
		check("as often as they like", H.fighter(ann).weapon == "DualDaggers", H.fighter(ann).weapon)
		bob:send("SelectWeapon", "Greatsword", true)
		check("results", H.waitPhase("Results", 60), H.phase())
		Engine.run(0.3)
		check("mastery goes to the one held longest", H.row(ann.id).weapon == "BattleAxe", H.row(ann.id).weapon)
		check("the next match", H.waitPhase("Countdown", 60), H.phase())
		local carried = {}
		for _, who in H.S.Match.participants() do
			carried[who.id] = who.weapon
		end
		check("a choice that came too late counts there", carried[bob.id] == "Greatsword", carried[bob.id])
		Engine.untilTrue(5, function()
			return H.fighter(bob) ~= nil
		end)
		Engine.run(0.3)
		bob:send("SelectWeapon", "DualDaggers", true)
		Engine.run(0.3)
		local b = H.fighter(bob)
		check(
			"before the start it changes at once",
			H.phase() == "Countdown" and b.weapon == "DualDaggers" and b.model:GetAttribute("Weapon") == "DualDaggers",
			`{H.phase()} {b.weapon}`
		)
	end)
end

if part == "away" then
	H.boot({ patch = { GameConfig = "GameConfig.Match.Away = { Ask = 8, Leave = 5 }" } })
	group("somebody walks away", with(FIGHT, "MovementController"), function()
		local ann, bob = H.join("Ann", { scripts = true }), H.join("Bob")
		if not H.start({ ann, bob, H.join("Cleo") }) then -- two have to be left afterwards, or the match is over
			return
		end
		local State = ann:module("State")
		local Away = ann:module("Controllers", "AwayController")
		local function asked(): boolean
			for _, item in ann.player.PlayerGui:GetDescendants() do
				if item.ClassName == "TextLabel" and item.Text == "ARE YOU THERE?" then
					return true
				end
			end
			return false
		end
		Engine.run(16)
		check("nobody is sent away in Studio", State.get("Match").inMatch and not asked())
		Away.enabled = true
		ann:key("W", true)
		Engine.run(10)
		check("a key that is held is somebody", State.get("Match").inMatch and not asked())
		ann:key("W", false)
		Engine.run(9.6)
		check("then we ask", asked())
		ann:key("C", true)
		ann:key("C", false)
		Engine.run(7)
		check("any key is an answer", State.get("Match").inMatch)
		Engine.run(9)
		check("without one they are out", State.get("Match").inMatch == false)
		local rest = Engine.call(function()
			return H.S.Match.info(bob.player)
		end)
		check("the others fight on", H.phase() == "Active" and rest and rest.inMatch, H.phase())
		H.clean("somebody walks away")
	end)
end

if part == "clients" then
	H.boot({ patch = { GameConfig = "GameConfig.Match.Duration = 120" } })
	group("two real clients", with(FIGHT, "InputController", "CombatController", "MovementController", "CameraController"), function()
		local ann = H.join("Ann", { scripts = true, ping = 0.06 })
		local bob = H.join("Bob", {
			scripts = true,
			ping = 0.12,
			device = { TouchEnabled = true, KeyboardEnabled = false, MouseEnabled = false },
			viewport = Engine.roblox.Vector2.new(844, 390),
		})
		Engine.run(1)
		H.clean("both clients start")
		if not H.start({ ann, bob }, { [ann] = "Greatsword", [bob] = "Spear" }) then
			return
		end
		local State = ann:module("State")
		check("State knows the match", State.get("Match") and State.get("Match").phase == "Active")
		check("and that we are fighting", State.get("Fighting") == true, State.get("Fighting"))
		check("and the weapon", State.get("Weapon") == "Greatsword", State.get("Weapon"))
		local a, b = H.fighter(ann), H.fighter(bob)
		H.place(a, V(0, H.STAND, 0), 0)
		Engine.run(0.3)
		local from = a.root.Position
		ann:key("W", true)
		Engine.run(1)
		ann:key("W", false)
		local gone = a.root.Position - from
		check("W walks", V(gone.X, 0, gone.Z).Magnitude > 8, gone)
		Engine.run(0.5)
		check("and lets go", a.root.AssemblyLinearVelocity.Magnitude < 3, a.root.AssemblyLinearVelocity)
		check("the server did not object", ann.inbox.Correct == nil)
		ann:key("Space", true)
		Engine.run(0.2)
		ann:key("Space", false)
		check("Space jumps", a.root.Position.Y > H.STAND + 1, a.root.Position.Y)
		Engine.run(1)

		-- another key for it
		local settings = table.clone(State.get("Settings"))
		settings.Keys = { Jump = "V" }
		State.set("Settings", settings)
		local function jumps(key: string): boolean
			H.place(a, V(0, H.STAND, 0), 0)
			Engine.run(0.5)
			ann:key(key, true)
			Engine.run(0.2)
			ann:key(key, false)
			local up = a.root.Position.Y > H.STAND + 1
			Engine.run(1)
			return up
		end
		check("V jumps when it is chosen", jumps("V"))
		local spaced = jumps("Space")
		check("and Space no more", not spaced, a.root.Position)
		settings = table.clone(settings)
		settings.Keys = { Jump = "W", Dash = "NoSuchKey" }
		State.set("Settings", settings)
		check("a key that cannot be had is not taken", jumps("Space"))

		-- the mouse: a click after moving it to the right swings right
		H.fresh(a, b)
		ann:forget()
		for _ = 1, 6 do
			ann:mouse(30, 0)
			Engine.step()
		end
		ann:button("MouseButton1", true)
		Engine.run(0.05)
		ann:button("MouseButton1", false)
		Engine.run(0.6)
		local swing = H.fx(bob, "Swing", function(fx)
			return fx.id == a.id
		end)[1]
		check("a click is a light attack", swing ~= nil and swing.attack == "Light")
		check("in the direction the mouse moved", swing and math.cos(swing.angle) > 0.7, swing and swing.angle)
		Engine.run(0.6)

		-- fly from a hit
		H.fresh(a, b)
		H.place(a, HERE, EAST)
		H.place(b, ahead(6), -EAST)
		Engine.run(0.3)
		local start = b.root.Position
		H.S.Knockback.launch(b, V(70, 45, 0), 0.4)
		local high = 0
		for _ = 1, 60 do
			Engine.step()
			high = math.max(high, b.root.Position.Y - start.Y)
		end
		check("a launched client flies up", high > 4, high)
		check("and away", b.root.Position.X - start.X > 20, b.root.Position.X - start.X)
		Engine.run(2)

		-- blind play: whatever people press, nothing may break
		local random = Engine.core.newRandom(5)
		local keys = { "W", "A", "S", "D", "Space", "LeftShift", "Q", "E", "F", "R", "Tab", "C", "One", "Two" }
		for _ = 1, 400 do
			local client = if random:NextInteger(1, 3) == 1 then bob else ann
			local key = keys[random:NextInteger(1, #keys)]
			local roll = random:NextInteger(1, 5)
			if roll <= 2 then
				client:key(key, true)
			elseif roll == 3 then
				client:key(key, false)
			elseif roll == 4 then
				local button = if random:NextInteger(1, 2) == 1 then "MouseButton1" else "MouseButton2"
				client:button(button, true)
				Engine.run(random:NextNumber(0.02, 0.4))
				client:button(button, false)
			else
				client:mouse(random:NextNumber(-80, 80), random:NextNumber(-40, 40))
			end
			Engine.run(random:NextNumber(0.02, 0.12))
			if #Engine.errors > 0 then
				break
			end
		end
		H.clean("400 random inputs")
		check("a match ends for real clients too", H.waitPhase("Results", 150), H.phase())
		Engine.run(3)
		check("and the next one comes", H.waitPhase("WeaponSelect", 30), H.phase())
		ann:leave()
		bob:leave()
		Engine.run(1)
	end)
end

H.done()
