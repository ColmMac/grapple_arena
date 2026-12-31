--[[
	lune run tests/queue <part>      Without a part all of them run, one process each. Needs build/GrappleArena.rbxl.

	The queue for duels, parties, the server of a duel, ratings and the rematch, with an imitated MemoryStore and imitated travel.
]]
local process = require("@lune/process")
local PARTS = { "rules", "queue", "party", "server", "quit" }
local part = process.args[1]
if part == nil then
	local failed = false
	for _, each in PARTS do
		print(`== {each}`)
		failed = not process.exec("lune", { "run", "tests/queue", each }, { stdio = "inherit" }).ok or failed
	end
	process.exit(if failed then 1 else 0)
end
assert(table.find(PARTS, part), `no such part: {part}`)

local H = require("./harness") :: any
local Services = require("./engine/services") :: any
local Engine, check, group = H.Engine, H.check, H.group
local Cloud = Services.cloud

local function lobby()
	Services.studio = false
	H.boot({})
end
local function state(client: any): any
	return client:last("Queue")
end
-- Another server's ticket
local function other(size: number, key: string, ids: { number }, since: number, rating: number?): any
	local value = { ids = ids, rating = rating or 1000, since = since, seen = os.time() + 1e6, server = "elsewhere" }
	Cloud.map(`DuelQueue_v1_{size}`)[key] = { value = value, order = since, untilTime = math.huge }
	return value
end
local function now(): number
	return Engine.serverEnv.os.time()
end

if part == "rules" then
	H.boot({})
	group("pairing and rating", { "DuelRules" }, function()
		local Rules = Engine.require(H.Shared.Util.DuelRules)
		local function ticket(key: string, n: number, since: number, rating: number?): any
			return { key = key, ids = table.create(n, 1), since = since, rating = rating or 1000 }
		end
		local function names(pairing: any): string
			local out = {}
			for _, team in pairing.teams do
				local keys = {}
				for _, each in team do
					table.insert(keys, each.key)
				end
				table.insert(out, table.concat(keys, "+"))
			end
			return table.concat(out, " v ")
		end
		local got = Rules.pair({ ticket("b", 1, 2), ticket("a", 1, 1), ticket("c", 1, 3) }, 1, 5)
		check("the two who wait longest meet", #got == 1 and names(got[1]) == "a v b", got[1] and names(got[1]))
		check("nobody alone yet", #Rules.pair({ ticket("a", 1, 0) }, 1, 19) == 0)
		got = Rules.pair({ ticket("a", 1, 0) }, 1, 20)
		check("then with a bot", #got == 1 and got[1].people == 1)
		check("far apart: not at once", #Rules.pair({ ticket("a", 1, 0, 1000), ticket("b", 1, 0, 1300) }, 1, 2) == 0)
		check("but later", #Rules.pair({ ticket("a", 1, 0, 1000), ticket("b", 1, 0, 1300) }, 1, 9) == 1)
		got = Rules.pair({ ticket("p", 2, 0), ticket("a", 1, 1), ticket("q", 2, 2), ticket("b", 1, 3) }, 3, 4)
		local fine = #got == 1 and got[1].people == 6
		for _, team in if fine then got[1].teams else {} do
			local n = 0
			for _, each in team do
				n += #each.ids
			end
			fine = fine and n == 3
		end
		check("parties stay whole and sides are full", fine, got[1] and names(got[1]))
		check("a party too big for the size waits for ever", #Rules.pair({ ticket("p", 3, 0) }, 2, 100) == 0)
		check("even: half of what is possible", Rules.change(1000, 1000, 1, 50) == 16 and Rules.change(1000, 1000, 0, 50) == -16)
		check("beating a better one is worth more", Rules.change(1000, 1300, 1, 50) > 25)
		check("never below the floor", 110 + Rules.change(110, 100, 0, 0) >= 100)
		check("a win always pays", Rules.change(3000, 100, 1, 50) >= 1 and Rules.change(2000, 100, 1, 0, -1) >= 1)
		check("a loss never does", Rules.change(100, 3000, 0, 50) <= 0 and Rules.change(200, 3000, 0, 0, 1) <= -1)
		check("placements move further", Rules.change(1000, 1000, 1, 4) == 60 and Rules.change(1000, 1000, 1, 5) == 16)
		check("and count how well you fought", Rules.change(1000, 1000, 1, 0, 1) == 80 and Rules.change(1000, 1000, 0, 0, 0.5) == -50)
		check("later only the result counts", Rules.change(1000, 1000, 1, 5, 1) == 16)
		local scores = { [1] = 300, [2] = 100 }
		check("performance", Rules.performance(scores, { 1, 2 }, 1) == 0.5 and Rules.performance(scores, { 1, 2 }, 2) == -0.5)
		check("nobody scored", Rules.performance({ [1] = 0, [2] = 0 }, { 1, 2 }, 1) == 0)
		check("somebody left", Rules.performance({ [1] = 300 }, { 1, 2 }, 1) == 0)
	end)
	group("ranks", { "DuelRules" }, function()
		local Ranks = Engine.require(H.Shared.Util.Ranks)
		check("six tiers of three and one on top", #Ranks.List == 19)
		check("unranked until placed", Ranks.shown(1500, 4).name == "Unranked" and Ranks.shown(1500, 5).name ~= "Unranked")
		check("the ends", Ranks.of(0).name == "Bronze I" and Ranks.of(9999).name == "Legend")
		check("each begins where it says", Ranks.of(1000).name == "Gold I" and Ranks.of(999).name == "Silver III")
		local fine = true
		for i, rank in Ranks.List do
			fine = fine and rank.index == i and Ranks.of(rank.from) == rank and (i == 1 or rank.from > Ranks.List[i - 1].from)
		end
		check("in order, without gaps", fine)
		local share, above, missing = Ranks.progress(1025)
		check("half way", share == 0.5 and above.name == "Gold II" and missing == 25)
		share, above = Ranks.progress(5000)
		check("nothing above the top", share == 1 and above == nil)
	end)
elseif part == "queue" then
	lobby()
	group("two on one server", { "DuelQueue" }, function()
		local ann, bob = H.join("Ann"), H.join("Bob")
		check("at rest", state(ann).state == "Idle" and state(ann).available)
		ann:send("JoinQueue", 1)
		Engine.run(0.5)
		check("queued", state(ann).state == "Queued" and state(ann).size == 1)
		Engine.run(4)
		check("still waiting alone", #Cloud.travels == 0)
		bob:send("JoinQueue", 1)
		Engine.untilTrue(12, function()
			return #Cloud.travels >= 2
		end)
		check("both travel", #Cloud.travels == 2, #Cloud.travels)
		check("to the same server", Cloud.travels[1] and Cloud.travels[2] and Cloud.travels[1].code == Cloud.travels[2].code)
		check("one server only", Cloud.reserved == 1, Cloud.reserved)
		local duel = Cloud.map("Duels_v1").server1
		local teams = duel and duel.value.teams or {}
		check("on two sides", teams[tostring(ann.id)] and teams[tostring(bob.id)] and teams[tostring(ann.id)] ~= teams[tostring(bob.id)])
		check("they are told", state(ann).state == "Sending")
		Engine.run(1)
		check("no tickets are left", next(Cloud.map("DuelQueue_v1_1")) == nil)
	end)
	group("with other servers", { "DuelQueue" }, function()
		table.clear(Cloud.travels)
		local cat = H.join("Cat")
		-- the other one is older, so the other server makes the match
		local before = Cloud.reserved
		local theirs = other(1, "x", { 5 }, now() - 5)
		cat:send("JoinQueue", 1)
		Engine.run(6)
		check("the newer server waits for the older", Cloud.reserved == before and not theirs.taken)
		local key, entry = nil, nil
		for k, e in Cloud.map("DuelQueue_v1_1") do
			if k ~= "x" then
				key, entry = k, e
			end
		end
		assert(entry, "no ticket")
		entry.value.taken = { id = "m", at = now() }
		entry.value.found = { code = "theircode" }
		Cloud.map("DuelQueue_v1_1").x = nil
		Engine.run(4)
		check("found on the own ticket", Cloud.travels[1] and Cloud.travels[1].code == "theircode", key)
	end)
	group("when things go wrong", { "DuelQueue" }, function()
		table.clear(Cloud.travels)
		local dan, eve = H.join("Dan"), H.join("Eve")
		dan:send("JoinQueue", 2)
		Engine.run(1)
		dan:send("LeaveQueue")
		Engine.run(1)
		check("stopping", state(dan).state == "Idle" and next(Cloud.map("DuelQueue_v1_2")) == nil)
		Cloud.failing = true
		eve:send("JoinQueue", 1)
		Engine.run(8)
		check("an outage changes nothing", state(eve).state == "Queued" and #Cloud.travels == 0)
		Cloud.failing = false
		Cloud.failTravel = 2
		check(
			"alone long enough: a duel against a bot, after two failed journeys",
			Engine.untilTrue(50, function()
				return #Cloud.travels == 1
			end)
		)
		local Instances = require("./engine/instance") :: any
		local travel = Engine.service("TeleportService")
		Engine.core.fire(Instances.eventOf(travel[1], "TeleportInitFailed"), nil, eve.player)
		check(
			"Roblox says it failed: tried again",
			Engine.untilTrue(12, function()
				return #Cloud.travels == 2
			end),
			#Cloud.travels
		)
		dan:send("JoinQueue", 1)
		Engine.run(1)
		dan:leave()
		Engine.run(1)
		check("leaving takes the ticket along", next(Cloud.map("DuelQueue_v1_1")) == nil)
		for i = #Engine.warnings, 1, -1 do -- the failures were ours
			if Engine.warnings[i]:find("Queue") or Engine.warnings[i]:find("Travel") then
				table.remove(Engine.warnings, i)
			end
		end
	end)
elseif part == "party" then
	lobby()
	group("a party", { "DuelQueue" }, function()
		local ann, bob, cat = H.join("Ann"), H.join("Bob"), H.join("Cat")
		bob:send("AnswerParty", ann.id, true)
		Engine.run(0.3)
		check("nobody joins uninvited", #state(bob).party == 1)
		ann:send("InviteParty", bob.id)
		Engine.run(0.3)
		check("invited", state(bob).invites[1] and state(bob).invites[1].id == ann.id)
		bob:send("AnswerParty", ann.id, true)
		Engine.run(0.3)
		check("together", #state(ann).party == 2 and #state(bob).party == 2 and #state(bob).invites == 0)
		check("the one who asked leads", state(bob).party[1].id == ann.id)
		bob:send("JoinQueue", 2)
		Engine.run(0.3)
		check("only the leader starts", state(bob).state == "Idle")
		ann:send("JoinQueue", 1)
		Engine.run(0.3)
		check("two do not fit into 1v1", state(ann).state == "Idle")
		ann:send("JoinQueue", 2)
		Engine.run(0.3)
		check("both wait", state(ann).state == "Queued" and state(bob).state == "Queued")
		cat:send("JoinQueue", 2)
		check(
			"a duel is found",
			Engine.untilTrue(40, function()
				return #Cloud.travels >= 2
			end)
		)
		local duel = Cloud.map("Duels_v1").server1.value
		check("the party is on one side", duel.teams[tostring(ann.id)] == duel.teams[tostring(bob.id)])
		check("and the third on the other", duel.teams[tostring(cat.id)] ~= duel.teams[tostring(ann.id)])
	end)
	group("back from a duel", { "DuelQueue" }, function()
		local dan = H.join("Dan", { teleportData = { party = { 104, 105 } } })
		check("alone so far", #state(dan).party == 1, dan.id)
		local eve = H.join("Eve", { teleportData = { party = { 104, 105 } } })
		check("a party again", #state(dan).party == 2 and #state(eve).party == 2, `{dan.id} {eve.id}`)
		H.join("Fay", { teleportData = { party = { 104, 106 } } })
		check("nobody can claim to belong", #state(dan).party == 2)
		eve:send("LeaveParty")
		Engine.run(0.3)
		check("and out", #state(dan).party == 1 and #state(eve).party == 1)
	end)
else
	-- the server of a duel; ids of the harness start at 101
	Services.studio = false
	Services.game[1].props.PrivateServerId = "server9"
	Services.game[1].props.PrivateServerOwnerId = 0
	Cloud.map("Duels_v1").server9 = {
		value = { size = 1, teams = { ["101"] = 2, ["102"] = 1 }, parties = { ["101"] = "a", ["102"] = "b" } },
		untilTime = math.huge,
	}
	H.boot({ patch = { ModeConfig = "ModeConfig.Modes.DUEL.limit = 1 ModeConfig.Duel.Results = 6" } })
	local function duels(client: any): any
		return H.S.Data.get(client.player).duels["1"]
	end
	local function begin(ann: any, bob: any)
		Engine.untilTrue(30, function()
			return H.phase() == "WeaponSelect"
		end)
		ann:send("SelectWeapon", "Spear", true)
		bob:send("SelectWeapon", "Spear", true)
		check("the duel begins", H.waitPhase("Active", 40), H.phase())
		Engine.run(0.7)
	end
	group("a duel server", { "DuelService" }, function()
		check("it knows what it is", Engine.service("Workspace"):GetAttribute("Kind") == "Duel")
		local ann = H.join("Ann", { scripts = true })
		Engine.run(3)
		check("it waits for the other", H.phase() == "Waiting", H.phase())
		local bob = H.join("Bob", { scripts = true })
		begin(ann, bob)
		local a, b = H.fighter(ann), H.fighter(bob)
		check("sides as matched", a.team == 2 and b.team == 1, `{a.team} {b.team}`)
		if part == "quit" then
			bob:leave()
			check("the one who stayed has won", H.waitPhase("Results", 10), H.phase())
			Engine.run(0.3)
			check("and gains", duels(ann).rating == 1060 and duels(ann).wins == 1, duels(ann).rating)
			local saved = nil
			for _, store in Services.stores.stores do
				for key, entry in store do
					if key:find("102") then
						saved = entry.value.data.duels["1"]
					end
				end
			end
			Engine.run(3)
			check("the one who ran has lost", saved and saved.rating == 920 and saved.losses == 1, saved and saved.rating)
			check("home afterwards", Engine.untilTrue(12, function()
				return #Cloud.travels == 1 and Cloud.travels[1].code == nil
			end) or (Cloud.travels[1] and Cloud.travels[1].code == ""), #Cloud.travels)
			return
		end
		local function beat()
			local from, to = H.fighter(ann), H.fighter(bob)
			Engine.call(function()
				H.S.Damage.apply(to, { from = from, amount = 500, cause = "Health", hitstun = 0 })
			end)
			check("results", H.waitPhase("Results", 15), H.phase())
			Engine.run(0.4)
		end
		beat()
		check("ratings move against each other", duels(ann).rating == 1080 and duels(bob).rating == 920, duels(ann).rating)
		check("and are shown", ann:last("Results").duel.change == 80 and bob:last("Results").duel.change == -80)
		local function says(client: any, text: string): boolean
			for _, d in client.player.PlayerGui:GetDescendants() do
				if d.ClassName == "TextLabel" and d.Text:find(text, 1, true) then
					return true
				end
			end
			return false
		end
		check("rank on the results", says(ann, "Placement duels 1/5"))
		check("rematch is offered", says(ann, "Rematch"))
		ann:press(ann.player.PlayerGui:FindFirstChild("Continue", true))
		Engine.run(0.4)
		check("one of two", says(bob, "Rematch 1/2") and says(ann, "Waiting 1/2"))
		bob:send("Rematch")
		begin(ann, bob)
		check("nobody was sent away", #Cloud.travels == 0)
		beat()
		check(
			"home when nobody asks",
			Engine.untilTrue(12, function()
				return #Cloud.travels == 2
			end),
			#Cloud.travels
		)
		ann:press(ann.player.PlayerGui:FindFirstChild("Leave", true))
		Engine.run(1)
		check("nobody is sent twice at once", #Cloud.travels == 2, #Cloud.travels)
		-- Roblox did not move her: the menu has a way out
		Engine.run(16)
		local button = ann.player.PlayerGui:FindFirstChild("MainArena", true)
		check("the menu offers the main arena", button ~= nil)
		if button then
			ann:press(button)
			Engine.run(1)
			local last = Cloud.travels[3]
			check("and it leads there", #Cloud.travels == 3 and (last.code == nil or last.code == ""), #Cloud.travels)
		end
	end)
end
H.done()
