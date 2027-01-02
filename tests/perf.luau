--[[
	lune run tests/perf <part>      parts: fight, leaks, client, menu
	Numbers from Lune are not numbers from Roblox: they show what grows, what repeats and what costs far more than its
	neighbours. The limits below are generous; a failure means something changed by a lot.
]]
local process = require("@lune/process")
local PARTS = { "fight", "leaks", "client", "menu" }
local part = process.args[1]
if part == nil then
	local failed = false
	for _, each in PARTS do
		print(`== {each}`)
		local result = process.exec("lune", { "run", "tests/perf", each }, { stdio = "inherit" })
		failed = failed or not result.ok
	end
	process.exit(if failed then 1 else 0)
end
assert(table.find(PARTS, part), `no such part: {part}. Parts: {table.concat(PARTS, ", ")}`)

local H = require("./harness") :: any
local Engine, check, group = H.Engine, H.check, H.group
local V = Engine.Vector3.new
local FIGHT = { "FighterService", "CombatService", "DamageService", "HitboxService", "MatchService", "SpawnService", "ScoreService" }
local function plus(...: string): { string }
	local out = table.clone(FIGHT)
	for _, name in { ... } do
		table.insert(out, name)
	end
	return out
end
local function f1(n: number): string
	return string.format("%.1f", n)
end

if part == "fight" then
	H.boot({
		fast = false,
		patch = {
			GameConfig = "GameConfig.Match.Duration = 120 GameConfig.Match.Intermission = 2 GameConfig.Match.WeaponSelect = 4 GameConfig.Bots.WaitBeforeFill = 2 GameConfig.Bots.FillTo = 10",
		},
	})
	group("ten fighters for a minute", plus("BotService"), function()
		local people = {}
		for i = 1, 4 do
			people[i] = H.join("P" .. i)
			people[i]:send("JoinMatch")
		end
		H.waitPhase("WeaponSelect", 60)
		for i, client in people do
			client:send("SelectWeapon", H.Weapons.Order[i], true)
		end
		H.waitPhase("Active", 60)
		Engine.run(3)
		check("ten fighters", #H.S.Fighter.all() == 10, #H.S.Fighter.all())
		local steps = {}
		Engine.onServerStep = function(seconds)
			table.insert(steps, seconds)
		end
		Engine.net.traffic.up, Engine.net.traffic.down = {}, {}
		local writes = require("./engine/instance").attributeWrites
		local random = Engine.core.newRandom(3)
		local seconds = 60
		for _ = 1, seconds * 2 do -- the four people do something twice a second
			for _, client in people do
				local yaw = random:NextNumber(-math.pi, math.pi)
				client:walk(V(-math.sin(yaw), 0, -math.cos(yaw)))
				client:send("Aim", yaw, 0)
				local roll = random:NextInteger(1, 6)
				if roll <= 3 then
					H.light(client, random:NextNumber(-3, 3), yaw)
				elseif roll == 4 then
					H.special(client, 0, yaw)
				elseif roll == 5 then
					H.dash(client, V(math.cos(yaw), 0, math.sin(yaw)))
				end
			end
			Engine.run(0.5)
		end
		Engine.onServerStep = nil
		table.sort(steps)
		local total = 0
		for _, s in steps do
			total += s
		end
		local mean, high, worst = total / #steps * 1000, steps[math.floor(#steps * 0.99)] * 1000, steps[#steps] * 1000
		print(
			`  server scripts per step under Lune: mean {string.format("%.2f", mean)} ms, 99% below {string.format("%.2f", high)} ms, worst {string.format(
				"%.2f",
				worst
			)} ms`
		)
		check("a step leaves room at 60 a second", mean < 6, mean)
		local messages, bytes = 0, 0
		local lines = {}
		for name, entry in Engine.net.traffic.down do
			messages += entry.count
			bytes += entry.bytes
			table.insert(lines, { name = name, count = entry.count / seconds / #people, bytes = entry.bytes / seconds / #people })
		end
		table.sort(lines, function(a, b)
			return a.bytes > b.bytes
		end)
		for i = 1, math.min(6, #lines) do
			print(`    {lines[i].name}: {f1(lines[i].count)} a second, {f1(lines[i].bytes)} bytes a second for each client`)
		end
		local each = bytes / seconds / #people
		print(
			`  to each client: {f1(messages / seconds / #people)} messages and {f1(each / 1024)} KB a second; attribute writes {f1(
				(require("./engine/instance").attributeWrites - writes) / seconds
			)} a second`
		)
		check("a client gets less than 30 KB a second from remotes", each < 30 * 1024, each)
		check("and fewer than 80 messages", messages / seconds / #people < 80, messages / seconds / #people)
	end)
end

if part == "leaks" then
	H.boot({
		patch = { GameConfig = "GameConfig.Match.Duration = 40 GameConfig.Match.RespawnDelay = 0.3 GameConfig.Match.SpawnProtection = 0.1" },
	})
	group("respawns, matches and people come and go", plus("ProgressionService"), function()
		local people = {}
		for i = 1, 4 do
			people[i] = H.join("P" .. i)
		end
		-- the same moment of every match: two seconds in, everybody alive
		local function cycle(): any
			if not H.waitPhase("Active", 90) then
				return nil
			end
			for _ = 1, 25 do
				for _, f in H.S.Fighter.all() do
					H.S.Damage.eliminate(f, "RingOut")
				end
				Engine.run(1)
			end
			H.waitPhase("WeaponSelect", 90)
			for i, client in people do
				client:send("SelectWeapon", H.Weapons.Order[i], true)
			end
			H.waitPhase("Active", 40)
			Engine.run(2)
			return Engine.census()
		end
		H.start(people)
		cycle()
		local first = cycle()
		local last
		for _ = 1, 4 do
			-- somebody leaves and somebody new comes
			people[4]:leave()
			people[4] = H.join("New")
			people[4]:send("JoinMatch")
			last = cycle()
		end
		if not check("matches keep coming", first ~= nil and last ~= nil) then
			return
		end
		print(`  after 2 matches: {first.instances} instances, {first.connections} connections, {first.threads} waiting threads`)
		print(
			`  after 6 matches and 400 more respawns: {last.instances} instances, {last.connections} connections, {last.threads} waiting threads`
		)
		check("instances do not pile up", last.instances <= first.instances * 1.03 + 20, last.instances - first.instances)
		check("connections do not pile up", last.connections <= first.connections + 8, last.connections - first.connections)
		check("threads do not pile up", last.threads <= first.threads + 8, last.threads - first.threads)
		for _, client in people do
			client:leave()
		end
		Engine.run(20)
		local empty = Engine.census()
		check("an empty server lets go of its people", empty.connections <= first.connections, `{empty.connections} / {first.connections}`)
	end)
end

if part == "client" then
	H.boot({
		nonstop = true,
		patch = {
			GameConfig = "GameConfig.Match.Duration = 25 GameConfig.Bots.Enabled = true GameConfig.Bots.FillTo = 6 GameConfig.Bots.WaitBeforeFill = 1 GameConfig.Bots.WaitInStudio = 1",
		},
	})
	group("one real client over several matches", plus("BotService", "EffectsController"), function()
		local ann = H.join("Ann", { scripts = true })
		ann:send("JoinMatch")
		local function cycle(): any
			H.waitPhase("WeaponSelect", 90)
			ann:send("SelectWeapon", "Greatsword", true)
			H.waitPhase("Active", 60)
			ann:key("W", true)
			for _ = 1, 18 do
				ann:mouse(20, 5)
				ann:button("MouseButton1", true)
				Engine.run(0.1)
				ann:button("MouseButton1", false)
				Engine.run(0.9)
			end
			ann:key("W", false)
			-- effects come and go with every hit; what is there at the quietest moment is what stays
			local least = Engine.census()
			for _ = 1, 8 do
				Engine.run(0.25)
				for name, n in Engine.census() do
					if type(n) == "number" then
						least[name] = math.min(least[name], n)
					end
				end
			end
			return least
		end
		cycle()
		local first = cycle()
		cycle()
		local last = cycle()
		local spent, rest = Engine.profile(ann, 5), 0
		for name, ms in spent do
			print(string.format("  %7.3f ms per frame under Lune: %s", ms, name))
			-- posing the bodies is nothing but CFrames, which are native in Roblox and slow here: only Studio can judge it
			rest += if name == "AnimationController" then 0 else ms
		end
		print(
			`  client: {first.clientInstances} -> {last.clientInstances} instances, {first.clientConnections} -> {last.clientConnections} connections, {first.clientThreads} -> {last.clientThreads} threads`
		)
		check(
			"client instances level off",
			last.clientInstances <= first.clientInstances * 1.1 + 40,
			last.clientInstances - first.clientInstances
		)
		check(
			"client connections level off",
			last.clientConnections <= first.clientConnections + 15,
			last.clientConnections - first.clientConnections
		)
		check("client threads level off", last.clientThreads <= first.clientThreads + 15, last.clientThreads - first.clientThreads)
		check("a frame leaves room, animation aside", rest < 8, rest)
	end)
end

if part == "menu" then
	H.boot({
		nonstop = true,
		map = "Vote",
		poses = 1,
		patch = {
			GameConfig = "GameConfig.Match.Duration = 120 GameConfig.Bots.Enabled = true",
			MapConfig = "MapConfig.winner = function() return 'Islands' end",
		},
	})
	group("somebody in the menu while others fight", plus("BotService", "EffectsController"), function()
		local ann = H.join("Ann", { scripts = true })
		check("a match runs", H.waitPhase("Active", 60), H.phase())
		Engine.run(4)
		local away = ann:with(function()
			return ann.camera.CFrame.Position.X
		end)
		check("they look at the city, far from it", away > 15000, away)
		local function moves(): boolean
			local bot
			for _, fighter in H.S.Fighter.all() do
				bot = bot or (if fighter.player then nil else fighter)
			end
			local function pose(): { any }
				return ann:with(function()
					local list = {}
					for _, joint in bot.model:GetDescendants() do
						if joint:IsA("Motor6D") then
							table.insert(list, joint.Transform)
						end
					end
					return list
				end)
			end
			local before = pose()
			Engine.run(0.5)
			for i, now in pose() do
				if before[i] ~= now then
					return true
				end
			end
			return false
		end
		local State = ann:module("State")
		local function warned(): boolean
			local before = #Engine.services.sounds
			ann:with(function()
				for _, phase in { "Warning", "Active" } do
					local info = { id = "WindSurge", name = "", phase = phase, endsAt = Engine.serverTime() + 5, detail = "" }
					State.set("ArenaEvent", info)
				end
			end)
			Engine.run(0.2)
			local heard = false
			for i = before + 1, #Engine.services.sounds do
				heard = heard or Engine.services.sounds[i].name == "EventWarning"
			end
			return heard
		end
		check("nobody poses for them", not moves())
		check("and no alarm is heard", not warned())
		local total = 0
		for name, ms in Engine.profile(ann, 5) do
			print(string.format("  %7.3f ms per frame under Lune: %s", ms, name))
			total += ms
		end
		check("the fight costs them next to nothing", total < 1, total)
		ann:send("JoinMatch")
		Engine.run(0.5)
		ann:send("SelectWeapon", "Spear", true)
		check(
			"in the arena",
			Engine.untilTrue(10, function()
				return State.get("Fighting") == true
			end)
		)
		Engine.run(1)
		check("everybody moves", moves())
		check("and the alarm is heard", warned())
	end)
end
H.done()
