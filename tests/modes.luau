--[[
	lune run tests/modes <part>      Without a part all of them run, one process each. Needs build/GrappleArena.rbxl.

	Teams, team deathmatch, the hill and the flags, in the imitated engine. The bots-* parts watch bots play the objective.
]]
local process = require("@lune/process")
local PARTS = {
	"rules",
	"tdm",
	"overtime",
	"overtime-draw",
	"koth",
	"ctf",
	"screen",
	"bots-koth",
	"bots-ctf",
	"city-koth",
	"city-ctf",
	"park-koth",
	"park-ctf",
	"duel",
	"duel-end",
	"duel-watch",
	"bot-opening",
	"bots-duel",
}
local part = process.args[1]
if part == nil then
	local failed = false
	for _, each in PARTS do
		print(`== {each}`)
		local result = process.exec("lune", { "run", "tests/modes", each }, { stdio = "inherit" })
		failed = failed or not result.ok
	end
	process.exit(if failed then 1 else 0)
end
assert(table.find(PARTS, part), `no such part: {part}`)

local H = require("./harness") :: any
local Engine, check, group = H.Engine, H.check, H.group
local V, CF = Engine.Vector3.new, Engine.CFrame
local LONG = "GameConfig.Match.Duration = 400"

local function teams(): ({ any }, { any })
	local one, two = {}, {}
	for _, fighter in H.S.Fighter.all() do
		table.insert(if fighter.team == 1 then one else two, fighter)
	end
	return one, two
end
local function put(fighter: any, at: any)
	Engine.call(function()
		fighter.root.CFrame = CF.new(at + V(0, H.STAND - 100, 0))
		fighter.root.AssemblyLinearVelocity = V(0, 0, 0)
		H.S.Movement.placed(fighter)
	end)
end
local function info(): any
	return H.S.Mode.info()
end

if part == "rules" then
	H.boot({})
	group("choosing", { "ModeConfig" }, function()
		local Modes = Engine.require(H.Shared.ModeConfig)
		Modes.Order = { "FFA", "TDM", "KOTH", "CTF" }
		local seen, repeated = {}, false
		for _, last in Modes.Order do
			for roll = 0, 1, 0.05 do
				local id = Modes.next(last, roll)
				seen[id] = true
				repeated = repeated or id == last
			end
		end
		check("never the same twice", not repeated)
		check("every mode comes up", seen.FFA and seen.TDM and seen.KOTH and seen.CTF)
		check("draw", Modes.leader({ 2, 2 }) == nil)
		check("lead", Modes.leader({ 1, 2 }) == 2)
	end)
	group("what stands on the screen when it is over", {}, function()
		local Modes = Engine.require(H.Shared.ModeConfig)
		local Verdict = Engine.require(H.Shared.Util.Verdict)
		local function words(outcome: any, place: string?): string
			local got = Verdict.words(outcome, 1, place)
			return `{got.text}|{got.detail}|{got.style}`
		end
		local function team(mine: number, why: string, one: number, two: number): string
			return words({ why = why, team = mine, scores = { one, two }, winnerTeam = Modes.leader({ one, two }), winnerId = 5 })
		end
		for _, case in
			{
				{ team(1, "Limit", 30, 12), "VICTORY|30 - 12|Big" },
				{ team(2, "Limit", 30, 12), "DEFEAT|12 - 30|Lost" },
				{ team(2, "Time", 1, 2), "VICTORY|Time is up, 2 - 1|Big" },
				{ team(1, "Time", 2, 2), "DRAW|Time is up, 2 - 2|Big" },
				{ team(1, "Overtime", 2, 1), "VICTORY|In overtime, 2 - 1|Big" },
				{ team(1, "Left", 3, 0), "VICTORY|They left|Big" },
				{ words({ why = "Time", winnerId = 1, winner = "Me" }, "1st"), "VICTORY|Nobody did better|Big" },
				{ words({ why = "Time", winnerId = 2, winner = "Bob" }, "3rd"), "TIME|Bob wins, you came 3rd|Big" },
				{ words({ why = "Time" }, "1st"), "TIME|That was the match|Big" },
			}
		do
			check(case[2], case[1] == case[2], case[1])
		end
		check("ahead", Verdict.standing(2, { 1, 4 }, 5, "5th") == "Your team is ahead")
		check("level", Verdict.standing(1, { 2, 2 }) == "It is level")
		check(
			"alone",
			Verdict.standing(nil, { 0, 0 }, 3, "3rd") == "You are 3rd" and Verdict.standing(nil, nil, 1, "1st") == "You are in the lead"
		)
		check("no place yet", Verdict.standing(nil, nil, nil, nil) == nil)
		local rows = { { id = 7, team = 2 }, { id = 1, team = 1 } }
		check(
			"the best one can still lose",
			Verdict.ofResults({ rows = rows, scores = { 3, 1 }, winnerTeam = 1, winnerId = 1 }, 7) == "Lost"
		)
		check("somebody who is not in the table", Verdict.ofResults({ rows = rows }, 99) == nil)
	end)
elseif part == "tdm" then
	H.boot({ mode = "TDM", patch = { GameConfig = LONG, ModeConfig = "ModeConfig.Modes.TDM.limit = 2" } })
	group("team deathmatch", { "ModeService" }, function()
		local people = {}
		for i = 1, 4 do
			people[i] = H.join("P" .. i)
		end
		H.start(people)
		local one, two = teams()
		check("two against two", #one == 2 and #two == 2, `{#one}:{#two}`)
		local a, friend, foe = one[1], one[2], two[1]
		local function hit(from: any, to: any, amount: number): any
			return Engine.call(function()
				return H.S.Damage.apply(to, { from = from, amount = amount, cause = "Health", hitstun = 0 })
			end)
		end
		check("no friendly fire", hit(a, friend, 20).dealt == 0 and friend.humanoid.Health == 100)
		check("enemies are hurt", hit(a, foe, 20).dealt > 0)
		hit(a, foe, 500)
		check("a point for the team", info().scores[a.team] == 1 and info().scores[foe.team] == 0)
		H.Game.Match.Duration = 40 -- so that the few seconds of this match are more than nothing, and less than half
		Engine.run(5)
		hit(a, two[2], 500)
		check("the limit ends the match", H.waitPhase("Ending", 3), H.phase())
		Engine.run(0.2)
		for _, client in people do
			local outcome = client:last("Match").outcome
			local own = client.player == a.player or client.player == friend.player
			check(
				"everybody learns at once who won, and why",
				outcome ~= nil and outcome.why == "Limit" and (outcome.winnerTeam == outcome.team) == own and outcome.place ~= nil
			)
		end
		H.waitPhase("Results", 10)
		Engine.run(0.3)
		for _, client in people do
			local got = client:last("Results")
			check("results name the winners", got ~= nil and got.winnerTeam == a.team and got.mode == "TDM")
			if client.player == a.player then
				local stats = H.S.Data.get(client.player).stats
				check("a match that was won early counts", stats.matches == 1 and stats.wins == 1, `{stats.matches} {stats.wins}`)
				local paid = false
				for _, line in got.mine.breakdown do
					paid = paid or line.label == "Team victory"
				end
				check("and pays for the victory", paid)
			end
		end
	end)
elseif part == "overtime" then
	H.boot({ mode = "TDM", patch = { GameConfig = "GameConfig.Match.Duration = 6" } })
	group("level when the clock runs out", { "ModeService" }, function()
		local ann, bob = H.join("Ann"), H.join("Bob")
		H.start({ ann, bob })
		local a, b = H.fighter(ann), H.fighter(bob)
		local first = ann:last("Match").endsAt
		check("it goes on", not H.waitPhase("Ending", 8) and H.phase() == "Active", H.phase())
		check("with a new clock", ann:last("Match").endsAt > first + 50)
		check("everybody is told", info().overtime and ann:last("Objective").overtime == true)
		local cleo = H.join("Cleo")
		cleo:send("JoinMatch")
		Engine.run(0.5)
		check("nobody gets in any more", cleo:last("Match").phase == "Intermission", cleo:last("Match").phase)
		Engine.call(function()
			H.S.Damage.apply(b, { from = a, amount = 500, cause = "Health", hitstun = 0 })
		end)
		check("one elimination decides it", H.waitPhase("Ending", 2), H.phase())
		Engine.run(0.2)
		local outcome = ann:last("Match").outcome
		check("and that is what it says", outcome.why == "Overtime" and outcome.winnerTeam == a.team, outcome.why)
		H.waitPhase("Countdown", 60)
		check("the next match begins without it", not info().overtime)
	end)
elseif part == "overtime-draw" then
	H.boot({
		mode = "KOTH",
		patch = {
			GameConfig = "GameConfig.Match.Duration = 4",
			ModeConfig = "ModeConfig.Overtime = 9 ModeConfig.Modes.KOTH.overtime.lead = 3",
		},
	})
	group("nobody wins the overtime either", { "ModeService" }, function()
		local ann, bob = H.join("Ann"), H.join("Bob")
		H.start({ ann, bob })
		local a, b = H.fighter(ann), H.fighter(bob)
		put(a, V(76, 100, 70))
		put(b, V(-76, 100, -70))
		Engine.run(5)
		check("overtime", info().overtime == true and H.phase() == "Active")
		put(a, V(4, 100, 0))
		Engine.run(1.5)
		check("one point is not enough on the hill", H.phase() == "Active" and info().scores[a.team] >= 1)
		put(a, V(76, 100, 70))
		put(b, V(4, 100, 0))
		Engine.untilTrue(4, function()
			return info().scores[b.team] == info().scores[a.team]
		end)
		put(b, V(-76, 100, -70))
		check("it ends after all", H.waitPhase("Ending", 12), H.phase())
		Engine.run(0.2)
		local outcome = ann:last("Match").outcome
		check("as a draw", outcome.why == "Time" and outcome.winnerTeam == nil, `{outcome.why} {outcome.scores[1]}:{outcome.scores[2]}`)
	end)
elseif part == "koth" then
	H.boot({ mode = "KOTH", patch = { GameConfig = LONG } })
	group("king of the hill", { "ModeService" }, function()
		local people = { H.join("Ann"), H.join("Bob") }
		H.start(people)
		local one, two = teams()
		local a, b = one[1], two[1]
		put(a, V(4, 100, 0))
		put(b, V(76, 100, 70))
		Engine.run(3.3)
		local points = info().scores[1]
		check("holding it scores", points >= 2 and points <= 4, points)
		check("and only for them", info().scores[2] == 0)
		check("personal points too", H.S.Score.row(a.id).score >= 20)
		put(b, V(-4, 100, 0))
		Engine.run(0.3)
		points = info().scores[1]
		Engine.run(3)
		check("nobody scores while it is contested", info().scores[1] == points and info().hill.contested)
		local before = info().hill.movesAt
		Engine.run(45)
		check("it moves", info().hill.movesAt > before)
		local ring = Engine.service("Workspace").Objectives.Hill
		check("away from the middle", ring.Position.Magnitude > 120, ring.Position)
	end)
elseif part == "ctf" then
	H.boot({ mode = "CTF", patch = { GameConfig = LONG } })
	group("capture the flag", { "ModeService" }, function()
		local people = { H.join("Ann"), H.join("Bob") }
		H.start(people)
		local one, two = teams()
		local a, b = one[1], two[1]
		local mine, theirs = V(165.7, 100, 0), V(-165.7, 100, 0)
		check("each at home", a.root.Position.X > 60 and b.root.Position.X < -60, `{a.root.Position} {b.root.Position}`)
		local World, Storage = Engine.service("Workspace"), Engine.service("ServerStorage")
		local function ground(x: number, z: number): boolean
			return H.S.Hitbox.ground(V(x, 104, z), 8) ~= nil
		end
		check(
			"the islands of the flags are there",
			ground(150, 0) and ground(-150, 0) and World.Arena.Bridges:FindFirstChild("Bridge5") ~= nil
		)
		check("and bridges to them", ground(114.6, 38.2) and ground(114.6, -38.2) and ground(-114.6, 38.2) and ground(-114.6, -38.2))
		check("the rocks in their place are gone", World.Arena.Static.Perches:FindFirstChild("Perch1") == nil)
		check("nothing is left behind", Storage.FlagIslands.Bridges:FindFirstChild("Bridge5") == nil)
		local count = #World.Arena:GetDescendants()
		Engine.call(function()
			H.S.Arena.extend(false)
		end)
		check("other modes have the arena they had", not ground(150, 0) and not ground(114.6, 38.2) and ground(76, 60))
		local Perches, Collision = World.Arena.Static.Perches, World.Arena.Collision
		check(
			"with its rocks and pads",
			Perches:FindFirstChild("Perch1") and Collision:FindFirstChild("Perch11") and World.Arena.Pads:FindFirstChild("Pad8")
		)
		check(
			"and only those bridges",
			World.Arena.Bridges:FindFirstChild("Bridge5") == nil and #Storage.ArenaAside.Pads:GetChildren() == 0
		)
		Engine.call(function()
			H.S.Arena.extend(true)
		end)
		check("and back again", #World.Arena:GetDescendants() == count and ground(150, 0))
		put(b, V(-30, 100, 0))
		put(a, theirs)
		Engine.run(0.3)
		check("taken", info().flags[2].state == "Carried" and a.model:GetAttribute("Carrying") == 2, info().flags[2].state)
		put(a, V(0, 100, 6))
		Engine.run(0.2)
		Engine.call(function()
			H.S.Grapple.Cut:Fire(a)
		end)
		Engine.run(0.2)
		check("a blow off the rope drops it", info().flags[2].state == "Dropped" and a.model:GetAttribute("Carrying") == nil)
		Engine.run(1.6)
		check("and it can be taken again", info().flags[2].state == "Carried", info().flags[2].state)
		put(a, mine)
		Engine.run(0.3)
		check("captured", info().scores[1] == 1 and info().flags[2].state == "Home", info().scores[1])
		put(a, theirs)
		put(b, mine)
		Engine.run(0.3)
		put(a, mine)
		put(b, V(30, 100, 0))
		Engine.run(1)
		check("a point even while the own flag is away", info().scores[1] == 2 and info().flags[1].state == "Carried", info().scores[1])
		Engine.call(function()
			H.S.Grapple.Cut:Fire(b)
		end)
		put(b, V(-30, 100, 0))
		put(a, theirs)
		Engine.run(0.3)
		put(a, V(0, 100, 6))
		Engine.run(0.2)
		Engine.call(function()
			H.S.Damage.eliminate(a, "Health")
		end)
		Engine.run(0.2)
		check("dropped by the fallen", info().flags[2].state == "Dropped", info().flags[2].state)
		put(b, V(0, 100, 6))
		Engine.run(0.3)
		check("brought back by its own team", info().flags[2].state == "Home", info().flags[2].state)
	end)
elseif part == "screen" then
	H.boot({ mode = "CTF", patch = { GameConfig = LONG } })
	group("what players see", { "ModeService", "Hud", "Nameplates" }, function()
		local ann = H.join("Ann", { scripts = true })
		local bob = H.join("Bob", { scripts = true })
		H.start({ ann, bob })
		Engine.run(1)
		local function texts(client: any): string
			local all = {}
			for _, d in client.player.PlayerGui:GetDescendants() do
				if d.ClassName == "TextLabel" and #d.Text > 3 then
					table.insert(all, d.Text)
				end
			end
			return table.concat(all, " | ")
		end
		check("the objective is shown", texts(ann):find("Take their flag") ~= nil, texts(ann))
		check("and the teams", texts(ann):find("your team") ~= nil)
		local a, b = H.fighter(ann), H.fighter(bob)
		local side = if a.team == 1 then -165.7 else 165.7
		put(a, V(side, 100, 0))
		Engine.run(1)
		check("the carrier's side", texts(ann):find("Your team has their flag") ~= nil, texts(ann))
		check("the other side", texts(bob):find("Ann has your flag") ~= nil, texts(bob))
		put(b, V(0, 100, 6))
		put(a, V(-side, 100, 0))
		Engine.run(1)
		check("the point is counted", info().scores[a.team] == 1)
		H.waitPhase("Results", 1) -- not yet over: end it
		for _ = 1, 3 do
			Engine.call(function()
				H.S.Match.skip()
			end)
			Engine.run(1.2)
			if H.phase() == "Results" then
				break
			end
		end
		Engine.run(0.5)
		check("victory", texts(ann):find("VICTORY 1%-0") ~= nil, texts(ann))
		check("defeat", texts(bob):find("DEFEAT 0%-1") ~= nil, texts(bob))
	end)
elseif part == "duel" then
	H.boot({ duel = 1, patch = { ModeConfig = "ModeConfig.Duel.Round = 20" } })
	group("a duel", { "ModeService", "Hud" }, function()
		local ann = H.join("Ann", { scripts = true })
		local bob = H.join("Bob", { scripts = true })
		H.start({ ann, bob })
		local function shown(client: any, text: string): boolean
			for _, d in client.player.PlayerGui:GetDescendants() do
				if d.ClassName == "TextLabel" and d.Text:find(text, 1, true) then
					return true
				end
			end
			return false
		end
		local function beat(winner: any, loser: any)
			local from, to = H.fighter(winner), H.fighter(loser)
			Engine.call(function()
				H.S.Damage.apply(to, { from = from, amount = 500, cause = "Health", hitstun = 0 })
			end)
		end
		local a, b = H.fighter(ann), H.fighter(bob)
		local first = a.team
		check("the small arena", Engine.service("Workspace").Arena.Static:FindFirstChild("Outer3") == nil)
		check("each on the own island", (a.root.Position.X > 0) == (a.team == 1) and a.root.Position.X * b.root.Position.X < 0)
		check("mode", info().mode == "DUEL" and info().round == 1 and info().limit == 3)
		Engine.run(0.5)
		check("the round is shown", shown(ann, "Round 1"))

		beat(ann, bob)
		Engine.run(1.5)
		check("a point for the round", info().scores[first] == 1 and info().scores[3 - first] == 0)
		check("no way back before the next round", H.fighter(bob) == nil or not H.fighter(bob).alive)
		check("the one who is out is told", shown(bob, "Out until the next round"))
		check("round two", H.waitPhase("Countdown", 6) and info().round == 2, info().round)
		check("it begins", H.waitPhase("Active", 8))
		Engine.run(0.6)
		a, b = H.fighter(ann), H.fighter(bob)
		check("both are back with full health", a and b and a.alive and b.alive and a.humanoid.Health == 100 and b.humanoid.Health == 100)

		-- time runs out: the one with more health wins
		Engine.call(function()
			H.S.Damage.apply(a, { from = b, amount = 30, cause = "Health", hitstun = 0 })
		end)
		check("time runs out", H.waitPhase("Countdown", 30) and info().scores[3 - first] == 1, info().scores[3 - first])
		H.waitPhase("Active", 8)
		Engine.run(0.6)

		-- both at once: nobody gets it
		beat(ann, bob)
		Engine.call(function()
			H.S.Damage.eliminate(H.fighter(ann), "RingOut")
		end)
		check("a draw is played again", H.waitPhase("Countdown", 8) and info().scores[1] == 1 and info().scores[2] == 1)
		for _ = 1, 2 do
			H.waitPhase("Active", 8)
			Engine.run(0.6)
			beat(ann, bob)
			for _ = 1, 60 do -- the next round, or the end
				Engine.run(0.1)
				if H.phase() == "Countdown" or H.phase() == "Results" then
					break
				end
			end
		end
		check("three rounds win", info().scores[first] == 3 and (H.phase() == "Results" or H.waitPhase("Results", 8)), H.phase())
		Engine.run(0.3)
		local got = ann:last("Results")
		check("results name the winner", got ~= nil and got.winnerTeam == first and got.mode == "DUEL")
	end)
elseif part == "duel-end" then
	H.boot({ duel = 1 })
	group("somebody leaves a duel", { "ModeService" }, function()
		local ann, bob = H.join("Ann"), H.join("Bob")
		H.start({ ann, bob })
		local first = H.fighter(ann).team
		bob:send("LeaveMatch")
		check("the other one wins", H.waitPhase("Results", 10), H.phase())
		Engine.run(0.3)
		local got = ann:last("Results")
		check("and is told", got ~= nil and got.winnerTeam == first)
		local outcome = ann:last("Match").outcome
		check("and why", outcome ~= nil and outcome.why == "Left" and outcome.team == first)
	end)
elseif part == "duel-watch" then
	H.boot({ duel = 3 })
	group("out of a round, looking on", { "ModeService", "Hud", "CameraController" }, function()
		local people = { H.join("Ann", { scripts = true }) }
		for i = 2, 6 do
			people[i] = H.join("P" .. i)
		end
		H.start(people)
		local ann = people[1]
		local me = H.fighter(ann)
		local friends, foe = {}, nil
		for _, fighter in H.S.Fighter.all() do
			if fighter.team ~= me.team then
				foe = fighter
			elseif fighter ~= me then
				friends[fighter.name] = fighter
			end
		end
		local function out(fighter: any)
			Engine.call(function()
				H.S.Damage.apply(fighter, { from = foe, amount = 500, cause = "Health", hitstun = 0 })
			end)
		end
		local function strip(): any
			return ann.player.PlayerGui:FindFirstChild("Watching", true)
		end
		local function who(): string
			return strip().Who.Text:sub(#"Watching " + 1)
		end
		Engine.run(0.5)
		check("nothing while fighting", not strip().Visible)
		out(me)
		Engine.run(1)
		check("first what happened", ann.player.PlayerGui:FindFirstChild("Respawn", true).Visible)
		Engine.run(2)
		check("then a friend", strip().Visible and friends[who()] ~= nil, who())
		check("with nothing in the way", not ann.player.PlayerGui:FindFirstChild("Respawn", true).Visible)
		local first = who()
		Engine.run(2)
		check("the same one all the time", who() == first, who())
		ann:press(strip())
		Engine.run(0.3)
		local second = who()
		check("the other one when asked", friends[second] ~= nil and second ~= first, second)
		out(friends[second])
		Engine.run(0.5)
		check("somebody else once they are out", who() == first, who())
		out(friends[first])
		H.waitPhase("Countdown", 8)
		Engine.run(1)
		check("gone in the next round", not strip().Visible)
	end)
elseif part == "bot-opening" then
	H.boot({ duel = 1, patch = { GameConfig = "GameConfig.Bots.Enabled = true GameConfig.Bots.WaitBeforeFill = 1" } })
	group("a bot comes over the bridge at the start of every round", { "ModeService", "BotService" }, function()
		local ann = H.join("Ann")
		H.start({ ann })
		for round = 1, 3 do
			if round > 1 then
				H.waitPhase("Countdown", 10)
				check(`round {round} begins`, H.waitPhase("Active", 10), H.phase())
			end
			local me, bot = H.fighter(ann), nil
			for _, f in H.S.Fighter.all() do
				bot = if f.player then bot else f
			end
			local from, start, roped, lowest = bot.root.Position, Engine.now(), false, math.huge
			while Engine.now() - start < 4 and bot.alive do
				Engine.step()
				me.humanoid.Health = 100
				roped = roped or H.S.Grapple.isRoped(bot)
				lowest = math.min(lowest, bot.root.Position.Y)
			end
			check(`round {round}: it is still there`, bot.alive and lowest > 102, lowest)
			check(`round {round}: no hook yet`, not roped)
			check(`round {round}: it is on its way`, (bot.root.Position - from).Magnitude > 40, bot.root.Position)
			Engine.call(function()
				H.S.Damage.apply(bot, { from = me, amount = 500, cause = "Health", hitstun = 0 })
			end)
		end
	end)
elseif part == "bots-duel" then
	H.boot({
		fast = false,
		duel = 3,
		patch = { GameConfig = "GameConfig.Match.Intermission = 2 GameConfig.Match.WeaponSelect = 4 GameConfig.Bots.WaitBeforeFill = 2" },
	})
	group("bots fill a duel of three against three", { "ModeService", "BotService" }, function()
		local ann = H.join("Ann")
		ann:send("JoinMatch")
		H.waitPhase("WeaponSelect", 60)
		ann:send("SelectWeapon", "Spear", true)
		check("the duel starts", H.waitPhase("Active", 60), H.phase())
		local one, two = teams()
		check("three on each side", #one == 3 and #two == 3, `{#one}:{#two}`)
		local near = true
		for _, fighter in H.S.Fighter.all() do
			near = near and (fighter.root.Position.X > 0) == (fighter.team == 1)
			for _, other in H.S.Fighter.all() do
				near = near and (other == fighter or (other.root.Position - fighter.root.Position).Magnitude > 3)
			end
		end
		check("beside each other on the own side", near)
		local fallen, alone = 0, 0
		H.S.Damage.Eliminated:Connect(function(e)
			fallen += 1
			alone += if e.cause == "RingOut" and not e.killer and e.victim.id < 0 then 1 else 0
		end)
		local until_ = 0
		while H.phase() ~= "Results" and info().round < 3 and until_ < 200 do
			Engine.run(0.5)
			until_ += 0.5
		end
		print(`  {until_} s, round {info().round}, {info().scores[1]}:{info().scores[2]}, {fallen} out, {alone} of them fell alone`)
		check("rounds are decided", info().round >= 3 or H.phase() == "Results", info().round)
		check("by fighting", fallen >= 4 and alone <= fallen * 0.5, `{alone} of {fallen}`)
	end)
else
	local city = part:sub(1, 4) == "city" or part:sub(1, 4) == "park"
	local mode = if part:find("koth") then "KOTH" else "CTF"
	H.boot({
		map = if part:sub(1, 4) == "park" then "Park" elseif city then "City" else nil,
		fast = false,
		mode = mode,
		patch = {
			GameConfig = "GameConfig.Match.Duration = 150 GameConfig.Match.Intermission = 2 GameConfig.Match.WeaponSelect = 4 GameConfig.Bots.WaitBeforeFill = 2",
		},
	})
	group("bots play " .. mode, { "ModeService", "BotService" }, function()
		local ann = H.join("Ann")
		ann:send("JoinMatch")
		H.waitPhase("WeaponSelect", 60)
		ann:send("SelectWeapon", "Spear", true)
		check("the match starts", H.waitPhase("Active", 60), H.phase())
		local one, two = teams()
		check("even teams", #one == #two and #one >= 3, `{#one}:{#two}`)
		local falls, alone, taken = 0, 0, 0
		H.S.Damage.Eliminated:Connect(function(e)
			falls += if e.cause == "RingOut" then 1 else 0
			alone += if e.cause == "RingOut" and not e.killer and e.victim.id < 0 then 1 else 0
		end)
		local carried, closest = { false, false }, math.huge
		for _ = 1, 480 do
			Engine.run(0.25)
			for i, flag in info().flags or {} do
				local on = flag.state == "Carried"
				taken += if on and not carried[i] then 1 else 0
				carried[i] = on
				local cloth = Engine.service("Workspace").Objectives:FindFirstChild("Flag" .. i)
				if on and cloth then
					local home = (if i == 1 then -1 else 1) * (if city then 156 else 165.7)
					closest = math.min(closest, (cloth.Position - V(home, 105, 0)).Magnitude)
				end
			end
		end
		local scores = info().scores
		print(`  after 120 s: {scores[1]}:{scores[2]}, flags taken {taken}, {falls} falls, {alone} of them alone`)
		if mode == "KOTH" then
			check("they hold the hill", scores[1] + scores[2] > 15, scores[1] + scores[2])
		else
			-- a good defence can keep it at 0:0 for two minutes, so what counts is how far they get; the flags are 244 studs apart
			check("they take flags", taken >= 4, taken)
			check("and carry them most of the way home", closest < 60, closest)
		end
		check("they do not simply walk off the edge", alone <= math.max(4, falls * 0.5), `{alone} of {falls}`)
	end)
end
H.done()
