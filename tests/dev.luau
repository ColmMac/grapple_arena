--[[
	lune run tests/dev
	The commands of DevService in Studio. That it is dead in the live game is checked in tests/security (part "requests").
]]
local H = require("./harness") :: any
local Engine, check, group = H.Engine, H.check, H.group
local V = Engine.Vector3.new
local FIGHT = { "DevService", "FighterService", "CombatService", "DamageService", "BotService" }

H.boot({ fast = false })
local Workspace = Engine.service("Workspace")
local ann = H.join("Ann")
local function say(line: string, wait: number?): string
	Workspace:SetAttribute("DevAnswer", nil)
	Workspace:SetAttribute("Dev", line)
	Engine.untilTrue(wait or 12, function()
		return Workspace:GetAttribute("DevAnswer") ~= nil
	end)
	return Workspace:GetAttribute("DevAnswer") or ""
end
local function dummy(): any
	for _, f in H.S.Fighter.all() do
		if f.name == "Dummy" then
			return f
		end
	end
	return nil
end

group("talking to it", { "DevService" }, function()
	check("the attribute works", say("help"):find("dummy") ~= nil)
	check("and can be used again with the same words", say("help"):find("dummy") ~= nil)
	check("an unknown word gets an answer", say("nonsense"):find("no command") ~= nil)
	check("several at once", say("help; nonsense"):find("no command") ~= nil)
	ann:send("Dev", "nonsense")
	Engine.run(0.2)
	check("a client can ask too and is answered", ann:last("Notify") ~= nil and ann:last("Notify").text:find("no command") ~= nil)
	for _, line in
		{
			"dummy",
			"health",
			"guard 5",
			"place 1 2",
			"place a b c",
			"currency",
			"currency x",
			"mastery",
			"mastery Spear",
			"rank",
			"rank x",
			"ranked off",
			"event",
			"strike",
			"god",
			"god off",
			"freeze off",
			"phase",
			"print",
		}
	do
		check(`"{line}" without what it needs does not break`, say(line, 40):find("failed") == nil, Workspace:GetAttribute("DevAnswer"))
	end
end)
group("ranks", { "DevService", "DuelService" }, function()
	say("rank 1300 5 2")
	local own = H.S.Data.get(ann.player).duels["2"]
	check("the rating is set", own.rating == 1300 and own.wins == 5, Workspace:GetAttribute("DevAnswer"))
	check("and named", Workspace:GetAttribute("DevAnswer"):find("Diamond I", 1, true) ~= nil, Workspace:GetAttribute("DevAnswer"))
	check("bots can count", say("ranked on"):find("do not") == nil and H.S.Duel.botsCount == true)
	say("ranked off")
end)
group("dummies", FIGHT, function()
	H.S.Combat.setEnabled(true)
	local f = H.barePlayer(ann, 0, 0, "Greatsword")
	Engine.run(0.3)
	say("dummy Spear 6")
	local d = dummy()
	if not check("a dummy stands in front", d ~= nil and d.weapon == "Spear") then
		return
	end
	check("where it should", (d.root.Position - f.root.Position - V(0, 0, -6)).Magnitude < 1, d.root.Position)
	Engine.run(4)
	check("and stays there", (d.root.Position - f.root.Position - V(0, 0, -6)).Magnitude < 1 and d.state == "Idle", d.root.Position)
	H.light(ann, 0, 0)
	Engine.run(1)
	check("it can be hit", d.humanoid.Health < 100, d.humanoid.Health)
	Engine.run(5)
	check("it heals and goes back", d.humanoid.Health == 100 and (d.root.Position - V(0, H.STAND, -6)).Magnitude < 1.5, d.root.Position)
	say("strike Light 90")
	Engine.run(1)
	check("it strikes when told to", f.humanoid.Health < 100, f.humanoid.Health)
	H.place(f, V(0, H.STAND, 0), 0)
	f.humanoid.Health = 100
	say("god on")
	Engine.run(0.5)
	say("strike Light 0")
	Engine.run(1)
	check("god mode", f.humanoid.Health == 100, f.humanoid.Health)
	say("god off")
	say("health 40 dummies")
	check("health", d.humanoid.Health == 40, d.humanoid.Health)
	say("health 0 dummies")
	check("health 0 eliminates", not d.alive)
	Engine.run(H.Game.Match.RespawnDelay + 1)
	check("and it comes back", dummy() ~= nil and dummy() ~= d and dummy().alive)
	local all = Engine.service("HttpService"):JSONDecode(say("print"))
	check("print gives JSON", type(all.fighters) == "table" and #all.fighters == 2, #all.fighters)
	say("dummy off")
	check("gone", dummy() == nil)
	say("place 20 103.2 10 90")
	check("place", (f.root.Position - V(20, 103.2, 10)).Magnitude < 1, f.root.Position)
end)
group("frozen bots", FIGHT, function()
	H.removeAll()
	local Bot = H.S.Bot
	local bots = {}
	for i = 1, 3 do
		local p = Bot.newParticipant()
		local model = Engine.call(Bot.createCharacter, p)
		model:PivotTo(H.Engine.CFrame.new(i * 8, H.STAND, 0))
		model.Parent = Workspace.Fighters
		bots[i] = H.S.Fighter.add(model, { id = p.id, name = p.name, player = nil, weapon = p.weapon })
	end
	say("freeze on")
	Engine.run(0.5)
	local places = {}
	for i, b in bots do
		places[i] = b.root.Position
		b.humanoid.Health = 100
	end
	ann:forget()
	Engine.run(5)
	local moved, swings = 0, #H.fx(ann, "Swing")
	for i, b in bots do
		moved = math.max(moved, (b.root.Position - places[i]).Magnitude)
	end
	check("they stand still", moved < 0.5, moved)
	check("and do not attack", swings == 0, swings)
	say("freeze off")
	Engine.run(6)
	check("and fight again afterwards", #H.fx(ann, "Swing") > 0)
end)
group("match and money", { "DevService", "MatchService", "SpawnService", "DataService" }, function()
	H.removeAll()
	Engine.call(H.S.Data.waitFor, ann.player, 10)
	say("currency 777")
	Engine.run(0.5)
	check("currency", ann:last("Profile").currency == 777, ann:last("Profile").currency)
	say("mastery Spear 7")
	Engine.run(0.5)
	check(
		"mastery",
		ann:last("Profile").mastery.Spear.level == 7,
		ann:last("Profile").mastery.Spear and ann:last("Profile").mastery.Spear.level
	)
	say("fight Spear")
	check("fight without a match", H.fighter(ann) ~= nil and H.fighter(ann).weapon == "Spear")
	say("weapon Battle")
	local f = H.fighter(ann)
	check("another weapon in the hands", f.weapon == "BattleAxe" and f.model:GetAttribute("Weapon") == "BattleAxe", f.weapon)
	local held = f.model:FindFirstChild("Weapon")
	local weapons = 0
	for _, item in f.model:GetChildren() do
		weapons += if item.Name == "Weapon" then 1 else 0
	end
	check("one weapon, not two", held ~= nil and weapons == 1, weapons)
	check("nobody has pressed Play, and still", say("phase Active", 60):find("Active") ~= nil, Workspace:GetAttribute("DevAnswer"))
	check(
		"the player is in it",
		Engine.untilTrue(8, function()
			return H.fighter(ann) ~= nil and H.fighter(ann).alive
		end)
	)
	check("with the weapon asked for", H.fighter(ann).weapon == "BattleAxe", H.fighter(ann).weapon)
	check("an event", say("event LowGravity"):find("starts") ~= nil, Workspace:GetAttribute("DevAnswer"))
	say("phase Results", 60)
	check("and to the results", H.phase() == "Results", H.phase())
end)
H.done()
