--[[
	lune run tests/tutorial <part>      Without a part all of them run, one process each. Needs build/GrappleArena.rbxl.

	The first game of a new player: the lesson with its bots, skipping it, and the way to a server of its own and back.
]]
local process = require("@lune/process")
local PARTS = { "lesson", "client", "skip", "travel", "server" }
local part = process.args[1]
if part == nil then
	local failed = false
	for _, each in PARTS do
		print(`== {each}`)
		failed = not process.exec("lune", { "run", "tests/tutorial", each }, { stdio = "inherit" }).ok or failed
	end
	process.exit(if failed then 1 else 0)
end
assert(table.find(PARTS, part), `no such part: {part}`)

local H = require("./harness") :: any
local Services = require("./engine/services") :: any
local Engine, check, group = H.Engine, H.check, H.group
local Cloud = Services.cloud
local BOTS = "GameConfig.Bots.Enabled = true GameConfig.Bots.WaitInStudio = 1 GameConfig.Bots.WaitBeforeFill = 1"

local function boot()
	H.boot({ tutorial = true, patch = { GameConfig = BOTS } })
end
local function begin(client: any)
	client:send("JoinMatch")
	check("straight to the weapons", H.waitPhase("WeaponSelect", 3), H.phase())
	client:send("SelectWeapon", "Greatsword", true)
	check("the lesson starts", H.waitPhase("Active", 20), H.phase())
	Engine.run(1)
end
local function bots(): { any }
	local list = {}
	for _, fighter in H.S.Fighter.all() do
		if not fighter.player then
			table.insert(list, fighter)
		end
	end
	return list
end
local function nearest(to: any): number
	local best = math.huge
	for _, bot in bots() do
		best = math.min(best, (bot.root.Position - to.root.Position).Magnitude)
	end
	return best
end
local function profile(client: any): any
	return H.S.Data.get(client.player)
end

if part == "lesson" then
	boot()
	group("the lesson", { "TutorialService" }, function()
		local steps = Engine.require(H.Shared.TutorialConfig).Steps
		local ann = H.join("Ann")
		begin(ann)
		check("it is the tutorial", ann:last("Match").mode == "TUTORIAL", ann:last("Match").mode)
		check("three bots", #bots() == 3, #bots())
		local where = {}
		for _, bot in bots() do
			where[bot] = bot.root.Position
		end
		Engine.run(5)
		local still = true
		for bot, at in where do
			still = still and (bot.root.Position - at).Magnitude < 3
		end
		check("they stand still at first", still)
		ann:send("TutorialStep", 7)
		Engine.run(0.2)
		check("no step can be left out", not H.S.Tutorial.complete() and next(H.S.Bot.targets()) == nil)

		local function reach(id: string)
			for i, step in steps do
				ann:send("TutorialStep", i)
				Engine.run(0.5)
				if step.id == id then
					return
				end
			end
		end
		reach("Light")
		local me = H.fighter(ann)
		check(
			"one comes",
			Engine.untilTrue(60, function()
				return nearest(me) < 12
			end),
			nearest(me)
		)
		local count = 0
		for _ in H.S.Bot.targets() do
			count += 1
		end
		check("only one", count == 1, count)
		Engine.run(10)
		check("and does no harm", me.humanoid.Health == 100, me.humanoid.Health)
		local function strike()
			Engine.call(function()
				H.S.Damage.apply(me, { from = bots()[1], amount = 500, cause = "Health", hitstun = 0 })
			end)
		end
		strike()
		strike()
		check("no blow ends it", me.alive and me.humanoid.Health == 20, me.humanoid.Health)
		Engine.run(9)
		check("health comes back", me.humanoid.Health == 100, me.humanoid.Health)
		H.place(me, Engine.Vector3.new(0, H.STAND, 20))
		Engine.run(1)
		for _, at in { Engine.Vector3.new(0, -100, 20), Engine.Vector3.new(900, 100, 0) } do
			Engine.call(function()
				me.root.CFrame = Engine.CFrame.new(at)
			end)
			Engine.run(2)
			local place = me.root.Position
			check("whoever falls is put back", me.alive and math.abs(place.Y - H.STAND) < 2 and place.Magnitude < 250, place)
		end
		check("and it is no death", H.row(ann.id).deaths == 0 and H.fighter(ann) == me)
		ann:forget("CombatFx")
		reach("Block")
		local hurt = Engine.untilTrue(60, function()
			return me.humanoid.Health < 100 or not me.alive
		end)
		check("until it is to hit back", hurt)
		local seen = H.hitsOn(ann, ann.id)[1]
		check("not hard", seen ~= nil and seen.damage <= 16, seen and seen.damage)
		for i = 10, #steps + 1 do
			ann:send("TutorialStep", i)
			Engine.run(0.5)
		end
		check("then it is over", H.waitPhase("Results", 5), H.phase())
		check("and remembered", profile(ann).tutorial == true)
		check("still no deaths", ann:last("Results").rows ~= nil and H.row(ann.id).deaths == 0)
		check("an ordinary match comes next", H.waitPhase("Intermission", 10), H.phase())
		check("with ordinary bots", ann:last("Match").mode == "FFA" and not H.S.Tutorial.active(), ann:last("Match").mode)
	end)
elseif part == "client" then
	boot()
	group("on the screen", { "TutorialService" }, function()
		local ann = H.join("Ann", { scripts = true })
		begin(ann)
		local function card(): string
			local lesson = ann.player.PlayerGui:FindFirstChild("Lesson", true)
			return if lesson then lesson.Title.Text else "none"
		end
		check("the first step", card():find("MOVE") ~= nil, card())
		check("no clock in the way", ann.player.PlayerGui:FindFirstChild("Clock", true) == nil)
		H.place(H.fighter(ann), Engine.Vector3.new(0, H.STAND, 20), 0)
		Engine.run(0.3)
		ann:key("W", true)
		check(
			"walking is noticed",
			Engine.untilTrue(12, function()
				return card():find("DOUBLE JUMP") ~= nil
			end),
			card()
		)
		ann:key("W", false)
		Engine.run(1)
		local function tap(key: string, seconds: number)
			ann:key(key, true)
			Engine.run(seconds)
			ann:key(key, false)
			Engine.run(0.1)
		end
		tap("Space", 0.1)
		Engine.run(0.15)
		tap("Space", 0.1)
		check(
			"the double jump",
			Engine.untilTrue(4, function()
				return card():find("DASH") ~= nil
			end),
			card()
		)
		tap("LeftShift", 0.1)
		check(
			"the dash",
			Engine.untilTrue(4, function()
				return card():find("GRAPPLE") ~= nil
			end),
			card()
		)
		check(
			"the menu offers to skip",
			(function()
				tap("M", 0.1)
				Engine.run(0.3)
				for _, d in ann.player.PlayerGui:GetDescendants() do
					if d.ClassName == "TextLabel" and d.Text == "SKIP TUTORIAL" then
						return true
					end
				end
				return false
			end)()
		)
	end)
elseif part == "skip" then
	boot()
	group("skipping", { "TutorialService" }, function()
		local ann = H.join("Ann")
		begin(ann)
		ann:send("LeaveMatch")
		Engine.run(3)
		check("remembered", profile(ann).tutorial == true)
		check("back in the menu", ann:last("Match").inMatch == false)
		ann:send("JoinMatch")
		check("now an ordinary match", H.waitPhase("Active", 40) and ann:last("Match").mode == "FFA", ann:last("Match").mode)
		Engine.run(1)
		local me = H.fighter(ann)
		me.protectedUntil = 0
		Engine.call(function()
			H.S.Damage.eliminate(me, "RingOut")
		end)
		check("where one can be eliminated again", not me.alive)
	end)
	group("old saves", { "ProfileSchema" }, function()
		local Schema = Engine.require(H.Shared.Util.ProfileSchema)
		check("new", Schema.clean(nil).tutorial == false)
		check("has played before", Schema.clean({ stats = { matches = 3 } }).tutorial == true)
		check("done", Schema.clean({ tutorial = true }).tutorial == true)
	end)
elseif part == "travel" then
	Services.studio = false
	boot()
	group("to a server of its own", { "TutorialService" }, function()
		local ann = H.join("Ann")
		Engine.run(2)
		ann:send("JoinMatch")
		Engine.run(1)
		check("sent once", #Cloud.travels == 1 and Cloud.travels[1].code ~= nil, #Cloud.travels)
		check("which knows what it is for", Cloud.map("Duels_v1").server1.value.tutorial == true)
		check("nothing starts here", H.phase() == "Waiting", H.phase())
	end)
else
	Services.studio = false
	Services.game[1].props.PrivateServerId = "server9"
	Services.game[1].props.PrivateServerOwnerId = 0
	Cloud.map("Duels_v1").server9 = { value = { size = 1, teams = {}, parties = {}, tutorial = true }, untilTime = math.huge }
	boot()
	group("that server", { "TutorialService" }, function()
		check("the big arena", Engine.service("Workspace"):GetAttribute("Kind") == "Tutorial")
		local ann = H.join("Ann", { scripts = true })
		check("it starts by itself", H.waitPhase("WeaponSelect", 20), H.phase())
		ann:send("SelectWeapon", "Spear", true)
		check("the lesson", H.waitPhase("Active", 20), H.phase())
		ann:send("LeaveMatch")
		Engine.run(2)
		check("home again", #Cloud.travels == 1, #Cloud.travels)
		check("and done", profile(ann).tutorial == true)
	end)
end
H.done()
