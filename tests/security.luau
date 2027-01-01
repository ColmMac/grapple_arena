--[[
	lune run tests/security <part>      parts: requests, phases, movement, money
	Hostile clients: every request with values no honest client sends, at the wrong time and far too often. Nothing may
	raise an error on the server or change anything it should not.
]]
local process = require("@lune/process")
local PARTS = { "requests", "phases", "movement", "money" }
local part = process.args[1]
if part == nil then
	local failed = false
	for _, each in PARTS do
		print(`== {each}`)
		local result = process.exec("lune", { "run", "tests/security", each }, { stdio = "inherit" })
		failed = failed or not result.ok
	end
	process.exit(if failed then 1 else 0)
end
assert(table.find(PARTS, part), `no such part: {part}. Parts: {table.concat(PARTS, ", ")}`)

local H = require("./harness") :: any
local Engine, check, group = H.Engine, H.check, H.group
local V, CF, E = Engine.Vector3.new, Engine.CFrame, Engine.Enum
local FIGHT = { "FighterService", "CombatService", "DamageService", "HitboxService", "MatchService", "SpawnService" }
local EAST = -math.pi / 2
local HERE = V(-6, H.STAND, 0)

local function nested(depth: number): any
	local t = {}
	for _ = 1, depth do
		t = { t }
	end
	return t
end
local function hostile(client: any): { { name: string, value: any } }
	return {
		{ name = "nil", value = nil },
		{ name = "NaN", value = 0 / 0 },
		{ name = "inf", value = math.huge },
		{ name = "-inf", value = -math.huge },
		{ name = "1e300", value = 1e300 },
		{ name = "-1", value = -1 },
		{ name = "a fraction", value = 0.123456789 },
		{ name = "empty text", value = "" },
		{ name = "100000 letters", value = string.rep("A", 100000) },
		{ name = "broken UTF-8", value = "\255\254\0" },
		{ name = "__index", value = "__index" },
		{ name = "true", value = true },
		{ name = "an empty table", value = {} },
		{ name = "a list", value = { 1, 2, 3 } },
		{ name = "a mixed table", value = { 1, 2, x = 3 } },
		{ name = "a table of NaN", value = { a = 0 / 0, b = math.huge } },
		{ name = "a deep table", value = nested(60) },
		{ name = "workspace", value = Engine.service("Workspace") },
		{ name = "a player", value = client.player },
		{ name = "a NaN vector", value = V(0 / 0, 0, 0) },
		{ name = "a huge vector", value = V(1e30, 1e30, 1e30) },
		{ name = "a CFrame", value = CF.new(1, 2, 3) },
		{ name = "a function", value = function() end },
		{ name = "an enum", value = E.KeyCode.W },
		{ name = "a buffer", value = buffer.create(2000) },
	}
end
-- one valid set of arguments for every request
local GOOD: { [string]: () -> { any } } = {
	JoinQueue = function()
		return { 1 }
	end,
	LeaveQueue = function()
		return {}
	end,
	InviteParty = function()
		return { 101 }
	end,
	AnswerParty = function()
		return { 101, true }
	end,
	LeaveParty = function()
		return {}
	end,
	TutorialStep = function()
		return { 2 }
	end,
	Rematch = function()
		return {}
	end,
	Attack = function()
		return { "Light", 0, 0, 0, 1 }
	end,
	Special = function()
		return { 0, 0, 0, 1 }
	end,
	Block = function()
		return { true, 0 }
	end,
	Dash = function()
		return { V(1, 0, 0), 1 }
	end,
	Grapple = function()
		return { Engine.service("Workspace").Arena:FindFirstChildWhichIsA("BasePart", true), V(0, 0, 0) }
	end,
	RopeMove = function()
		return { 0, 0, 0, 1 }
	end,
	HookFighter = function()
		return { -1 }
	end,
	Inspect = function()
		return {}
	end,
	LetGo = function()
		return {}
	end,
	Slide = function()
		return { true }
	end,
	AirJump = function()
		return {}
	end,
	Aim = function()
		return { 0, 0 }
	end,
	JoinMatch = function()
		return {}
	end,
	LeaveMatch = function()
		return {}
	end,
	VoteMap = function()
		return { "City" }
	end,
	SelectWeapon = function()
		return { "Spear", false }
	end,
	SaveSettings = function()
		return { { Sensitivity = 1 } }
	end,
	Snapshot = function()
		return {}
	end,
	BuyCosmetic = function()
		return { "nothing" }
	end,
	EquipCosmetic = function()
		return { "nothing", true }
	end,
	Dev = function()
		return { "health 1" }
	end,
}
-- everything that matters, as text, so that two moments can be compared
local function state(client: any): string
	local out = {}
	local function add(value: any)
		table.insert(out, tostring(value))
	end
	add(H.phase())
	for _, row in H.S.Score.rows() do
		add(`{row.id}:{row.score}:{row.deaths}:{row.eliminations}`)
	end
	local profile = client:last("Profile")
	if profile then
		add(profile.currency)
		for id in profile.owned do
			add(id)
		end
		for slot, id in profile.equipped do
			add(slot .. id)
		end
	end
	for _, f in H.S.Fighter.all() do
		add(`{f.id}:{f.weapon}:{f.humanoid.Health}:{f.state}`)
	end
	table.sort(out)
	return table.concat(out, " | ")
end
local function fire(client: any, name: string, args: { any }, n: number)
	Engine.with(client, function()
		local remote = Engine.service("ReplicatedStorage").Remotes[name]
		if remote.ClassName == "RemoteFunction" then
			Engine.task.spawn(function()
				remote:InvokeServer(table.unpack(args, 1, n))
			end)
		else
			remote:FireServer(table.unpack(args, 1, n))
		end
	end)
end

if part == "requests" then
	Engine.services.studio = false -- the live game: Dev must be dead
	H.boot({ patch = { GameConfig = "GameConfig.Match.Duration = 3000" } })
	Engine.net.hostile = true
	local Net = Engine.require(H.Shared.Net)
	group("every request has a test", {}, function()
		for name, request in Net.Requests do
			check(name, GOOD[name] ~= nil and #GOOD[name]() == #request.checks, name)
		end
	end)
	group("the remotes themselves", {}, function()
		-- no handler errors even while most of the game is missing
		local eve = H.join("Eve")
		for name, request in Net.Requests do
			for _, bad in hostile(eve) do
				local n = math.max(1, #request.checks)
				local args = GOOD[name]()
				args[1] = bad.value
				fire(eve, name, args, n)
				Engine.run(1 / request.rate + 0.02)
				if #Engine.errors > 0 then
					check(`{name}({bad.name})`, false, Engine.errors[1])
					table.clear(Engine.errors)
				end
			end
		end
		eve:leave()
	end)
	group("nonsense in a running match", FIGHT, function()
		local eve, bob = H.join("Eve"), H.join("Bob")
		if not H.start({ eve, bob }, { [eve] = "Spear", [bob] = "Spear" }) then
			return
		end
		H.place(H.fighter(eve), HERE, EAST)
		H.place(H.fighter(bob), V(9, H.STAND, 0), -EAST)
		for name, request in Net.Requests do
			local count = #request.checks
			for at = 1, count + 1 do
				for _, bad in hostile(eve) do
					local args = GOOD[name]()
					if at <= count then
						if request.checks[at](bad.value) then
							continue -- happens to be a valid value here
						end
					elseif bad.name == "nil" then
						continue
					end
					args[at] = bad.value
					Engine.run(1 / request.rate + 0.02)
					local before = state(eve)
					fire(eve, name, args, math.max(at, count))
					Engine.run(0.1)
					local after = state(eve)
					if #Engine.errors > 0 then
						check(`{name}: argument {at} = {bad.name} raises nothing`, false, Engine.errors[1])
						table.clear(Engine.errors)
					end
					if after ~= before then
						check(`{name}: argument {at} = {bad.name} changes nothing`, false, `{before}  ->  {after}`)
					end
				end
			end
		end
		check("the match goes on", H.phase() == "Active" and H.fighter(eve) ~= nil)
		-- valid shapes, senseless values
		for _, id in { "Nuke", "Greatsword\0", "Order", "Weapons", "__index", string.rep("x", 40) } do
			eve:send("SelectWeapon", id, true)
			Engine.run(0.3)
		end
		check("no invented weapon", H.Weapons.Weapons[H.fighter(eve).weapon] ~= nil)
	end)
	group("showing off", FIGHT, function()
		local eve, bob = Engine.clients[1], Engine.clients[2]
		local mine = H.fighter(eve)
		if not mine then
			return
		end
		H.fresh(mine, H.fighter(bob))
		Engine.run(1.2)
		eve:forget()
		bob:forget()
		eve:send("Inspect")
		Engine.run(0.3)
		check("everybody else is told", #H.fx(bob, "Inspect", function(fx)
			return fx.id == mine.id
		end) == 1)
		check("and they themselves are not", #H.fx(eve, "Inspect") == 0)
		bob:forget()
		for _ = 1, 40 do
			eve:send("Inspect")
		end
		Engine.run(0.3)
		local relayed = #H.fx(bob, "Inspect")
		check("a flood of it is not passed on", relayed >= 1 and relayed <= 3, relayed)
	end)
	group("floods", FIGHT, function()
		local eve = Engine.clients[1]
		if not H.fighter(eve) then
			return
		end
		H.fresh(H.fighter(eve))
		eve:forget()
		local real = os.clock()
		for frame = 1, 60 do
			for _ = 1, 100 do
				for _, name in
					{ "Attack", "Special", "Dash", "Block", "Grapple", "HookFighter", "RopeMove", "LetGo", "Aim", "Slide", "AirJump" }
				do
					fire(eve, name, GOOD[name](), #GOOD[name]())
				end
			end
			Engine.step()
			if frame == 1 then
				check("a hundred attacks in one frame are one attack", #H.fx(eve, "Swing") <= 1, #H.fx(eve, "Swing"))
			end
		end
		real = os.clock() - real
		check("30000 requests in a second do not stall the server", real < 8, real)
		check("and do not make anybody faster", #H.fx(eve, "Swing") <= 4, #H.fx(eve, "Swing"))
		check("the flooder is still an ordinary player", H.fighter(eve) ~= nil and H.fighter(eve).humanoid.Health <= 100)
	end)
	group("Dev is dead in the live game", { "DevService" }, function()
		local eve = Engine.clients[1] or H.join("Eve")
		Engine.run(2)
		local before = state(eve)
		for _, command in { "health 1", "currency 99999", "phase", "event LowGravity", "god", "dummy", "mastery Spear 20" } do
			eve:send("Dev", command)
			Engine.run(0.3)
			Engine.service("Workspace"):SetAttribute("Dev", command)
			Engine.run(0.3)
		end
		check("nothing changed", state(eve) == before, state(eve))
	end)
end

if part == "phases" then
	H.boot({ patch = { GameConfig = "GameConfig.Match.Duration = 20" } })
	group("requests at the wrong time", FIGHT, function()
		local eve, bob = H.join("Eve"), H.join("Bob")
		local function everything()
			H.light(eve, 0, 0)
			H.press(eve, "ChargeStart", 0, 0)
			H.press(eve, "ChargeRelease", 0, 0)
			H.special(eve, 0, 0)
			H.dash(eve, V(1, 0, 0))
			H.block(eve, true, 0)
			Engine.run(0.6)
		end
		eve:forget()
		everything()
		check("before joining", #H.fx(eve, "Swing") + #H.fx(eve, "Dash") == 0)
		eve:send("SelectWeapon", "BattleAxe", true)
		Engine.run(0.3)
		check("choosing a weapon without a match does nothing", H.fighter(eve) == nil)
		eve:send("JoinMatch")
		bob:send("JoinMatch")
		for _, phase in { "WeaponSelect", "Countdown" } do
			H.waitPhase(phase, 40)
			eve:forget()
			everything()
			local early = H.fx(eve, "Swing", function(fx)
				return fx.id == eve.id
			end)
			check(`no attack during {phase}`, #early == 0 or H.phase() == "Active", #early)
		end
		H.waitPhase("Active", 40)
		Engine.run(1)
		local f = H.fighter(eve)
		if not f then
			check("a fighter", false)
			return
		end
		-- a client that never lets go, and one that lets go without pressing
		H.fresh(f)
		eve:forget()
		H.press(eve, "ChargeRelease", 0, 0)
		Engine.run(0.5)
		check("letting go without pressing is no attack", #H.fx(eve, "Swing") == 0)
		-- another weapon in the middle of a match
		local weapon = f.weapon
		eve:send("SelectWeapon", if weapon == "Spear" then "Greatsword" else "Spear", true)
		Engine.run(0.5)
		check("no other weapon in the middle of a life", H.fighter(eve) and H.fighter(eve).weapon == weapon)
		-- stunned
		H.fresh(f)
		H.S.Damage.apply(f, {
			from = H.fighter(bob),
			amount = 5,
			cause = "Health",
			attack = "Heavy",
			weapon = "Spear",
			knockback = V(10, 5, 0),
			hitstun = 0.6,
		})
		eve:forget()
		check("stunned", f.state == "Stunned", f.state)
		H.light(eve, 0, 0)
		H.special(eve, 0, 0)
		H.dash(eve, V(1, 0, 0))
		H.block(eve, true, 0)
		Engine.run(0.2)
		check("nothing works while stunned", #H.fx(eve, "Swing") + #H.fx(eve, "Dash") == 0 and f.state ~= "Blocking", f.state)
		-- dead
		H.fresh(f)
		H.S.Damage.eliminate(f, "Health")
		eve:forget()
		H.light(eve, 0, 0)
		H.special(eve, 0, 0)
		H.dash(eve, V(1, 0, 0))
		Engine.run(0.3)
		check("nothing works while dead", #H.fx(eve, "Swing") + #H.fx(eve, "Dash") == 0)
		check(
			"joining twice is one participant",
			(function()
				for _ = 1, 3 do
					eve:send("JoinMatch")
					Engine.run(0.6)
				end
				local n = 0
				for _, p in H.S.Match.participants() do
					n += if p.id == eve.id then 1 else 0
				end
				return n == 1
			end)()
		)
		H.waitPhase("Results", 60)
		eve:forget()
		everything()
		check("no attack after the match", #H.fx(eve, "Swing") == 0 or H.phase() == "Active")
		-- in and out as fast as the remote allows
		for _ = 1, 20 do
			eve:send("LeaveMatch")
			eve:send("JoinMatch")
			Engine.run(0.3)
		end
		check("joining and leaving over and over", #H.S.Match.participants() <= 3, #H.S.Match.participants())
	end)
end

if part == "movement" then
	H.boot({ patch = { GameConfig = "GameConfig.Match.Duration = 600" } })
	group(
		"cheating with movement",
		{ "FighterService", "CombatService", "DamageService", "MatchService", "SpawnService", "MovementService", "KnockbackService" },
		function()
			local eve, bob = H.join("Eve"), H.join("Bob")
			if not H.start({ eve, bob }, { [eve] = "Spear", [bob] = "Spear" }) then
				return
			end
			local f, g = H.fighter(eve), H.fighter(bob)
			H.place(g, V(0, H.STAND, 40), 0)
			local top = H.Game.Movement.Sprint * H.Weapons.Weapons[f.weapon].walkScale
			local function run(speed: number, seconds: number, from: any): number
				H.place(f, from, EAST)
				Engine.run(0.5)
				eve:forget()
				local start = f.root.Position
				for _ = 1, math.floor(seconds * 60) do
					eve:with(function()
						f.root.CFrame += V(speed / 60, 0, 0)
					end)
					Engine.step()
				end
				return f.root.Position.X - start.X
			end
			run(top, 1.6, V(-20, H.STAND, 0))
			check("an honest sprint is left alone", eve.inbox.Correct == nil, eve.inbox.Correct and #eve.inbox.Correct)
			local far = run(90, 0.8, V(-35, H.STAND, 0))
			check("running at 90 is noticed", eve.inbox.Correct ~= nil)
			check("and does not get far", far < 70, far)
			eve:send("Slide", true)
			far = run(90, 0.8, V(-35, H.STAND, 0))
			check("nor does it help to say that it is a slide", eve.inbox.Correct ~= nil and far < 70, far)
			eve:send("Slide", false)
			-- the speed of a rope does last, but not for running about with it
			local function after(seconds: number, sliding: boolean): number
				H.place(f, V(-35, H.STAND, 0), EAST)
				Engine.run(0.6)
				H.S.Movement.flyOn(f, 0)
				eve:send("Slide", sliding)
				Engine.run(seconds)
				eve:forget()
				local start = f.root.Position
				for _ = 1, 48 do
					eve:with(function()
						f.root.CFrame += V(90 / 60, 0, 0)
					end)
					Engine.step()
				end
				eve:send("Slide", false)
				return f.root.Position.X - start.X
			end
			local LONG = H.Game.Grapple.FlyOn + 1
			far = after(LONG, true)
			check("somebody who slides still has it", eve.inbox.Correct == nil and far > 70, far)
			far = after(LONG, false)
			check("somebody on their feet does not", eve.inbox.Correct ~= nil and far < 70, far)
			far = after(30, true)
			check("and no slide lasts for ever", eve.inbox.Correct ~= nil and far < 70, far)
			H.place(f, V(-20, H.STAND, 0), EAST)
			Engine.run(1)
			eve:forget()
			eve:with(function()
				f.root.CFrame = CF.new(76, H.STAND, 76)
			end)
			Engine.run(1.5)
			check("a teleport is taken back", (f.root.Position - V(-20, H.STAND, 0)).Magnitude < 25, f.root.Position)
			-- right after being put somewhere the samples are not trusted, which must not be a free ride either
			H.place(f, V(-20, H.STAND, 0), EAST)
			Engine.run(0.15)
			eve:with(function()
				f.root.CFrame = CF.new(76, H.STAND, 76)
			end)
			Engine.run(1.5)
			check("nor is one right after a placement kept", (f.root.Position - V(-20, H.STAND, 0)).Magnitude < 25, f.root.Position)
			-- swinging all the way must not pay for running faster
			H.place(f, V(-35, H.STAND, 0), EAST)
			Engine.run(1)
			eve:forget()
			local way = 1 -- to and fro, clear of the launch pads
			for i = 1, 120 do
				if i % 12 == 1 then
					H.light(eve, 0, EAST)
				end
				way = if f.root.Position.X > 30 then -1 elseif f.root.Position.X < -34 then 1 else way
				eve:with(function()
					f.root.CFrame += V(way * 80 / 60, 0, 0)
				end)
				Engine.step()
			end
			check("swings do not hide speed", eve.inbox.Correct ~= nil, f.root.Position)
			-- a sprinter whose connection stalls for a second and a half arrives in one jump
			H.place(f, V(-20, H.STAND, 0), EAST)
			Engine.run(1.5)
			eve:forget()
			eve:with(function()
				f.root.CFrame += V(H.Game.Movement.Sprint * 1.5, 0, 0)
			end)
			Engine.run(1)
			check("a stalled connection is forgiven", eve.inbox.Correct == nil and f.root.Position.X > 15, f.root.Position)
			-- a client that stays where it is when it is hit
			eve.obey = false
			H.place(f, HERE, EAST)
			Engine.run(1)
			for _ = 1, 3 do
				H.place(f, HERE, EAST)
				Engine.run(0.5)
				H.S.Knockback.launch(f, V(70, 40, 0), 0.4)
				for _ = 1, 70 do
					eve:with(function()
						f.root.AssemblyLinearVelocity = V(0, 0, 0)
					end)
					Engine.step()
				end
			end
			check(
				"ignoring a launch does not work",
				(f.root.Position - HERE).Magnitude > 6 or not f.alive,
				(f.root.Position - HERE).Magnitude
			)
			-- hits come from where the server saw people, not from what a client says
			eve.obey = true
			H.fresh(f, g)
			H.place(f, V(-30, H.STAND, 0), EAST)
			H.place(g, V(30, H.STAND, 0), -EAST)
			Engine.run(1)
			eve:forget()
			H.light(eve, 0, EAST)
			eve:with(function()
				f.root.CFrame = CF.new(25, H.STAND, 0)
			end)
			Engine.run(1)
			check("being put back afterwards", f.root.Position.X < 10 or not f.alive, f.root.Position)
		end
	)
end

if part == "money" then
	H.boot()
	group("shopping without money", { "DataService", "CosmeticsService" }, function()
		local eve = H.join("Eve")
		Engine.call(H.S.Data.waitFor, eve.player, 10)
		local list = {}
		for id, item in H.Progression.Cosmetics do
			table.insert(list, { id = id, item = item })
		end
		table.sort(list, function(a, b)
			return a.id < b.id
		end)
		check("there are cosmetics", #list > 0)
		H.S.Data.update(eve.player, function(p)
			p.currency = 0
		end)
		Engine.run(1)
		local start = {}
		for id in eve:last("Profile").owned do
			start[id] = true
		end
		for _, entry in list do
			eve:call("BuyCosmetic", entry.id)
			Engine.run(0.35)
		end
		local view = eve:last("Profile")
		local gained = 0
		for id in view.owned do
			local price = H.Progression.Cosmetics[id] and H.Progression.Cosmetics[id].price
			gained += if not start[id] and price ~= 0 then 1 else 0
		end
		check("nothing for nothing", gained == 0, gained)
		check("no debts", view.currency == 0, view.currency)
		for _, entry in list do
			if not view.owned[entry.id] then
				eve:call("EquipCosmetic", entry.id, true)
				Engine.run(0.25)
			end
		end
		view = eve:last("Profile")
		for slot, id in view.equipped do
			check(`{slot} holds something owned`, id == "" or view.owned[id] == true or start[id] == true, id)
		end
		-- not for sale at any price
		H.S.Data.update(eve.player, function(p)
			p.currency = 1e7
		end)
		for _, entry in list do
			if entry.item.price == nil and not eve:last("Profile").owned[entry.id] then
				eve:call("BuyCosmetic", entry.id)
				Engine.run(0.35)
				check(`{entry.id} is not for sale`, not eve:last("Profile").owned[entry.id])
			end
		end
		-- the same purchase five times at once, with money for one
		local dear
		for _, entry in list do
			if entry.item.price and entry.item.price > 0 and not eve:last("Profile").owned[entry.id] then
				dear = entry
				break
			end
		end
		if dear then
			H.S.Data.update(eve.player, function(p)
				p.currency = dear.item.price
			end)
			Engine.run(3)
			for _ = 1, 5 do
				fire(eve, "BuyCosmetic", { dear.id }, 1)
			end
			Engine.run(2)
			check(
				"five clicks, one purchase",
				eve:last("Profile").currency == 0 and eve:last("Profile").owned[dear.id] == true,
				eve:last("Profile").currency
			)
		end
	end)
	group("a save cannot be blown up", { "DataService" }, function()
		local eve = Engine.clients[1]
		Engine.net.hostile = true
		for i = 1, 12 do
			local layout = {}
			for j = 1, 300 do
				layout[`Button{i}_{j}`] = { j, j }
			end
			eve:send("SaveSettings", { TouchLayout = layout, [`Extra{i}`] = string.rep("x", 10000) })
			Engine.run(1.2)
		end
		Engine.net.hostile = false
		local id = eve.id
		eve:leave()
		Engine.run(6)
		local biggest = 0
		for _, store in Engine.stores.stores do
			for key, entry in store do
				if key:find(tostring(id), 1, true) then
					biggest = math.max(biggest, #Engine.service("HttpService"):JSONEncode(entry.value))
				end
			end
		end
		check("a save stays small", biggest > 0 and biggest < 30000, `{biggest} bytes`)
	end)
end
H.done()
