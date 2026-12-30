--[[
	lune run tests/modes <part>      Without a part all of them run, one process each. Needs build/GrappleArena.rbxl.

	Teams, team deathmatch, the hill and the flags, in the imitated engine. The bots-* parts watch bots play the objective.
]]
local process = require("@lune/process")
local PARTS = { "rules", "tdm", "koth", "ctf", "screen", "bots-koth", "bots-ctf" }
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
		hit(a, two[2], 500)
		check("the limit ends the match", H.waitPhase("Ending", 3), H.phase())
		H.waitPhase("Results", 10)
		Engine.run(0.3)
		for _, client in people do
			local got = client:last("Results")
			check("results name the winners", got ~= nil and got.winnerTeam == a.team and got.mode == "TDM")
		end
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
		local mine, theirs = V(86.3, 100, 86.3), V(-86.3, 100, -86.3)
		check("each at home", a.root.Position.X + a.root.Position.Z > 0 and b.root.Position.X + b.root.Position.Z < 0)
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
		check("no point while the own flag is away", info().scores[1] == 1 and info().flags[1].state == "Carried", info().scores[1])
		Engine.run(20)
		check("until the stand-off has lasted too long", info().scores[1] == 2, info().scores[1])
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
		local side = if a.team == 1 then -86.3 else 86.3
		put(a, V(side, 100, side))
		Engine.run(1)
		check("the carrier's side", texts(ann):find("Your team has their flag") ~= nil, texts(ann))
		check("the other side", texts(bob):find("Ann has your flag") ~= nil, texts(bob))
		put(b, V(0, 100, 6))
		put(a, V(-side, 100, -side))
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
else
	local mode = if part == "bots-koth" then "KOTH" else "CTF"
	H.boot({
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
					local home = if i == 1 then -86.3 else 86.3
					closest = math.min(closest, (cloth.Position - V(home, 105, home)).Magnitude)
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
