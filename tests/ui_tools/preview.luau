--[[
	Not a test: puts the real interface into many situations and draws each as a web page in build/ui. How to run it: docs/UI.md.
	Approximate: Chromium with Roblox's own fonts, laid out by engine.luau. Names look like phone_fight or pc_home.
]]
local fs = require("@lune/fs")
local process = require("@lune/process")
local E = require("./engine")
local Samples = require("./samples")
local V3, CF = E.roblox.Vector3, E.roblox.CFrame

local wanted = {}
for _, arg in process.args do
	table.insert(wanted, arg)
end
E.start({
	before = function(shared)
		local config = E.require(shared.ProgressionConfig)
		config.Cosmetics = Samples.cosmetics(E.roblox)
		local models = E.require(shared.WeaponModels)
		models.create = function(weapon)
			return Samples.weaponModel(E, weapon)
		end
	end,
})
local cards = E.make("Folder", "Cards")
for _, id in { "Islands", "City", "Park", "Duel", "DuelCity", "DuelPark" } do
	local photo = E.make("ImageLabel", id)
	photo:SetAttribute("File", `../../assets/cards/{id}.jpg`)
	photo:SetAttribute("Round", 7)
	photo.Parent = cards
end
cards.Parent = E.service("ReplicatedStorage")
local client = E.client
local State = E.require(client.State)
local Router = E.require(client.UI.Router)
local Intents = E.require(client.Intents)
fs.writeDir("build/ui")

-- late afternoon over an island, enough to judge contrast against
local BEHIND = [[<div style="inset:0;background:linear-gradient(180deg,#6f78c9 0%,#c79ac4 38%,#ffc59a 58%,#e79a86 68%,#7c5c92 100%)"></div>
<div style="left:12%;right:8%;top:56%;height:60%;background:linear-gradient(#a5b86e 0 9%,#8f7a86 9% 14%,#5f4c74);clip-path:polygon(4% 0,96% 0,100% 6%,82% 60%,55% 100%,40% 90%,12% 40%,0 6%)"></div>
<div style="left:47%;top:42%;width:3.2%;height:24%;background:linear-gradient(#e9c9a0,#59436e);border-radius:30% 30% 10% 10%"></div>
<div style="left:63%;top:44%;width:2.2%;height:15%;background:linear-gradient(#cfa,#4a5a4e);border-radius:30%"></div>]]

-- behind the menus lies the city, and on the home screen somebody stands in front of it (Controllers/MenuAvatar)
local CITY = [[<div style="inset:0;background:#1d2733 url(../../assets/cards/City.jpg) center 30%/cover;filter:brightness(.75)"></div>]]
local SOMEBODY = [[<div style="left:0;right:0;top:66%;bottom:0;background:linear-gradient(#5a6472 0 34%,#363d48 34%)"></div>
<div style="left:50%;top:9%;height:68%;aspect-ratio:.42;transform:translateX(-50%)"><div style="left:33%;top:0;width:34%;height:19%;background:#d9a57c;border-radius:30%"></div><div style="left:22%;top:20%;width:56%;height:37%;background:#39506b;border-radius:8%"></div><div style="left:0;top:20%;width:20%;height:38%;background:#d9a57c;border-radius:20%"></div><div style="right:0;top:20%;width:20%;height:38%;background:#d9a57c;border-radius:20%"></div><div style="left:23%;top:58%;width:26%;height:42%;background:#232c3a"></div><div style="right:23%;top:58%;width:26%;height:42%;background:#232c3a"></div></div>]]

local SIZES = {
	pc = { 1280, 720 },
	hd = { 1920, 1080 },
	studio = { 965, 423 }, -- a small window on a computer
	phone = { 568, 320, touch = true },
	tall = { 812, 375, touch = true, insets = { 44, 0, 44, 21 } },
	tablet = { 1024, 768, touch = true },
	wide = { 3440, 1440 },
}
local count = 0
local function shot(name)
	if #wanted > 0 then
		local yes = false
		for _, want in wanted do
			yes = yes or name:find(want, 1, true) ~= nil
		end
		if not yes then
			return
		end
	end
	local path = `build/ui/{name}`
	local home = State.get("Stage") == "Avatar"
	fs.writeFile(path .. ".html", E.html(if home then CITY .. SOMEBODY elseif Router.showsGame() then BEHIND else CITY))
	count += 1
end

local function match(phase, seconds, inMatch, id, vote, outcome)
	E.receive("Match", {
		phase = phase,
		endsAt = if seconds then E.serverTime() + seconds else nil,
		joined = 5,
		needed = 4,
		inMatch = inMatch,
		matchId = id or 7,
		mode = if vote then "KOTH" else nil,
		vote = vote,
		outcome = outcome,
	})
	E.run(0.4)
end

local function screens(size, tag)
	E.setView(size[1], size[2], size)
	State.set("Device", if size.touch then "Touch" else "Keyboard")
	E.receive("Profile", Samples.profile())
	State.set("Weapon", "Greatsword")
	E.receive("Scoreboard", Samples.rows(8))
	match("Intermission", 11, false, 6)
	E.run(0.4)
	shot(`{tag}_home`)
	Router.push("FirstQuality")
	E.run(0.6)
	shot(`{tag}_first_quality`)
	Router.back()
	E.run(0.6)
	E.service("Workspace"):SetAttribute("Kind", "Duel")
	match("Waiting", nil, false, 6)
	Router.push("Settings")
	Router.back()
	E.run(0.6)
	shot(`{tag}_home_duel`)
	E.service("Workspace"):SetAttribute("Kind", nil)
	Router.push("Settings")
	Router.back()
	E.run(0.6)
	match("Intermission", 9, true, 6)
	shot(`{tag}_home_queued`)
	local unsaved = Samples.profile()
	unsaved.saving = false
	E.receive("Profile", unsaved)
	match("Waiting", nil, false, 6)
	shot(`{tag}_home_unsaved`)
	E.receive("Profile", Samples.profile())
	for _, page in { "Weapons", "Cosmetics", "Duels", "Statistics", "Settings", "Controls" } do
		Router.push(page)
		E.run(0.6)
		shot(`{tag}_{page:lower()}`)
		if page == "Duels" then
			E.receive("Queue", Samples.queue("Queued"))
			E.run(0.4)
			shot(`{tag}_duels_party`)
		end
		if page == "Cosmetics" then
			E.press(E.player.PlayerGui:FindFirstChild("SpearGold", true))
			shot(`{tag}_cosmetics_skin`)
			E.press(E.player.PlayerGui:FindFirstChild("TitleEdge", true))
			E.press(E.player.PlayerGui:FindFirstChild("TrailVoid", true))
			shot(`{tag}_cosmetics_trail`)
			E.press(E.player.PlayerGui:FindFirstChild("TabBadge", true))
			E.run(0.4)
			shot(`{tag}_cosmetics_badge`)
			E.press(E.player.PlayerGui:FindFirstChild("TabAll", true))
		elseif page == "Settings" then
			for _, tab in { "Keys", "Sound", "Performance", "Touch" } do
				local button = E.player.PlayerGui:FindFirstChild("Tab" .. tab, true)
				if button then
					E.press(button)
					shot(`{tag}_settings_{tab:lower()}`)
				end
				if tab == "Touch" and size.touch then
					E.require(client.UI.Settings).editTouch()
					E.run(0.4)
					shot(`{tag}_touch_edit`)
					State.set("EditingTouch", false)
					E.require(client.Controllers.TouchController).editLayout(false)
					E.run(0.4)
				end
			end
		end
		Router.back()
	end
	match("MapVote", 12, true, 6, { counts = { City = 3, Islands = 1 }, mine = "City" })
	E.run(0.6)
	shot(`{tag}_vote`)
	match("MapVote", 3, true, 6, { counts = { City = 3, Islands = 1 }, mine = "City", winner = "City" })
	shot(`{tag}_vote_over`)
	match("WeaponSelect", 17, true)
	E.service("Workspace"):SetAttribute("Kind", "Duel")
	match("MapVote", 9, true, 6, { counts = { DuelCity = 1, Duel = 1 }, mine = "DuelCity" })
	E.run(0.6)
	shot(`{tag}_duelvote`)
	E.service("Workspace"):SetAttribute("Kind", nil)
	match("WeaponSelect", 17, true)
	E.run(0.5)
	shot(`{tag}_select`)
	E.press(E.player.PlayerGui:FindFirstChild("Spear", true))
	E.press(E.player.PlayerGui:FindFirstChild("Confirm", true))
	shot(`{tag}_select_confirmed`)

	State.set("Weapon", "Greatsword")
	Router.push("ChangeWeapon")
	E.press(E.player.PlayerGui:FindFirstChild("BattleAxe", true))
	E.run(0.6)
	shot(`{tag}_change`)
	Router.back()

	-- the fight
	local me = E.addFighter(1, "Rowan", V3.new(0, 3, 0), { Weapon = "Greatsword", Guard = 62, Protected = true }, 100)
	E.addFighter(102, "Mirabel_77", V3.new(9, 4, -14), { Weapon = "Spear", Title = "TitleDuelist", Badge = "BadgeCrown" }, 64)
	E.addFighter(-3, "Ash", V3.new(-14, 3, -30), { Weapon = "BattleAxe" }, 30)
	E.run(0.3)
	match("Countdown", 2.6, true)
	shot(`{tag}_countdown`)
	local rows = Samples.rows(6)
	for _, row in rows do
		row.score, row.eliminations, row.ringOuts, row.deaths = 0, 0, 0, 0
	end
	E.receive("Scoreboard", rows)
	State.set("Fighting", true) -- as CombatController does
	match("Active", 300, true)
	shot(`{tag}_fight_go`)
	E.receive("Scoreboard", Samples.rows(8))
	E.run(1.4)
	me:SetAttribute("Protected", false)
	State.set(
		"Cooldowns",
		{ Special = { start = E.env.os.clock() - 4, length = 11 }, Dash = { start = E.env.os.clock() - 0.5, length = 1.8 } }
	)
	E.receive("KillFeed", {
		killerId = 102,
		killer = "Mirabel_77",
		victimId = 110,
		victim = "Bram",
		weapon = "Spear",
		cause = "RingOut",
		assists = {},
		streak = 2,
	})
	E.receive("KillFeed", {
		killerId = -3,
		killer = "Ash",
		victimId = 105,
		victim = "TheVeryLongNamedKnight",
		weapon = "BattleAxe",
		cause = "Health",
		assists = {},
		streak = 1,
	})
	E.receive("KillFeed", {
		killerId = 1,
		killer = "Rowan",
		victimId = 104,
		victim = "Pip",
		weapon = "Greatsword",
		cause = "RingOut",
		assists = {},
		streak = 1,
	})
	Intents.Aiming:Fire(0.7, true)
	Intents.HeavyDown:Fire(0.7)
	E.receive("CombatFx", {
		k = "Hit",
		from = 1,
		to = 102,
		damage = 18,
		pos = V3.new(9, 4, -14),
		dir = V3.new(1, 0, 0),
		attack = "Light",
		weapon = "Greatsword",
		blocked = false,
		stun = 0.3,
	})
	E.receive("CombatFx", {
		k = "Hit",
		from = 1,
		to = 102,
		damage = 38,
		pos = V3.new(9, 4.5, -14),
		dir = V3.new(1, 0, 0),
		attack = "Charged",
		weapon = "Greatsword",
		blocked = false,
		stun = 0.3,
	})
	E.receive("CombatFx", {
		k = "Hit",
		from = 1,
		to = -3,
		damage = 6,
		pos = V3.new(-14, 3, -30),
		dir = V3.new(1, 0, 0),
		attack = "Light",
		weapon = "Greatsword",
		blocked = true,
		stun = 0.3,
	})
	me.Humanoid.Health = 74
	E.receive(
		"CombatFx",
		{ k = "Hit", from = 107, to = 1, damage = 26, pos = V3.new(10, 3, 8), dir = V3.new(1, 0, 0), blocked = false, stun = 0 }
	)
	E.run(0.25)
	State.set("Settings", table.clone(State.get("Settings")))
	Intents.Aiming:Fire(0.7, true)
	local thumb
	if size.touch then -- a held heavy attack, dragged up and to the left
		E.solve()
		local at = E.rect(E.player.PlayerGui.TouchControls.Area.Heavy)
		thumb = E.touch(at.x + at.w / 2, at.y + at.h / 2)
		thumb.move(at.x + at.w / 2 - 24, at.y + at.h / 2 - 20)
	end
	E.receive("ArenaEvent", { id = "LowGravity", name = "LOW GRAVITY", phase = "Active", endsAt = E.serverTime() + 14 })
	E.run(0.2)
	shot(`{tag}_fight`)
	if thumb then
		thumb.lift()
		local settings = State.get("Settings")
		for name, value in { small = 0.7, large = 1.5 } do
			local other = table.clone(settings)
			other.TouchScale = value
			State.set("Settings", other)
			E.receive("CombatFx", { k = "GuardBreak", id = 1, pos = V3.new(3, 5, -4) })
			E.run(0.3)
			shot(`{tag}_fight_{name}`)
		end
		State.set("Settings", settings)
	end
	Intents.HeavyUp:Fire(0.7)
	E.run(2)
	E.receive(
		"ArenaEvent",
		{ id = "CentralCollapse", name = "CENTRAL COLLAPSE", phase = "Warning", endsAt = E.serverTime() + 5, detail = "Get off the core!" }
	)
	me.Humanoid.Health = 19
	E.receive("CombatFx", { k = "Parry", by = 1, against = 102, pos = V3.new(3, 5, -4) })
	E.run(0.5)
	shot(`{tag}_fight_low`)
	State.set("HookFoe", E.env.workspace.Fighters:FindFirstChild("Mirabel_77")) -- the hook would catch this one
	State.set("Hook", "Fighter")
	E.run(0.5)
	shot(`{tag}_fight_hook`)
	State.set("HookFoe", nil)
	State.set("Hook", false)
	Intents.Scoreboard:Fire(true)
	E.run(0.4)
	shot(`{tag}_scoreboard`)
	Intents.Scoreboard:Fire(false)
	E.receive("CombatFx", { k = "Elim", victim = 1, killer = 102, cause = "RingOut", pos = V3.new(0, 0, 0) })
	E.receive("KillFeed", {
		killerId = 102,
		killer = "Mirabel_77",
		victimId = 1,
		victim = "Rowan",
		weapon = "Spear",
		cause = "RingOut",
		assists = {},
		streak = 3,
		ended = 0,
		health = 23,
	})
	me.Humanoid.Health = 0
	State.set("Fighting", false)
	E.run(1.2)
	E.run(0.8)
	shot(`{tag}_eliminated`)
	State.set("Watching", E.env.workspace.Fighters:FindFirstChild("Mirabel_77"))
	E.run(0.3)
	shot(`{tag}_watching`)
	State.set("Watching", nil)
	E.key("M")
	E.run(0.5)
	shot(`{tag}_pause`)
	E.key("M")
	for _, model in E.service("Workspace").Fighters:GetChildren() do
		model:Destroy()
	end
	match("Ending", 4, true, nil, nil, { why = "Time", winnerId = 102, winner = "Mirabel_77", place = 3 })
	shot(`{tag}_ending`)
	E.run(4)
	match("Active", 60, true)
	match(
		"Ending",
		4,
		true,
		nil,
		nil,
		{ why = "Limit", winnerId = 102, winner = "Mirabel_77", place = 3, team = 1, scores = { 1, 3 }, winnerTeam = 2 }
	)
	shot(`{tag}_defeat`)
	E.run(4)
	E.receive("Results", Samples.results(8))
	match("Results", 14, true)
	E.run(3)
	shot(`{tag}_results`)
	E.press(E.player.PlayerGui:FindFirstChild("Continue", true))
	E.receive("Notify", { text = "Challenge done: Parry 10 attacks", style = "Good" })
	E.run(0.4)
	shot(`{tag}_toast`)
	do
		local duel = Samples.results(2)
		duel.mode, duel.scores, duel.winnerTeam, duel.duel = "DUEL", { 3, 1 }, 1, { rating = 1124, change = 16, games = 14, placed = false }
		for i, row in duel.rows do
			row.team = i
		end
		E.receive("Results", duel)
		match("Results", 14, true)
		E.receive("RematchVotes", { open = true, yes = 1, all = 2, mine = false })
		E.run(2.5)
		shot(`{tag}_duel_results`)
		duel = table.clone(duel)
		duel.matchId += 1
		duel.duel = { rating = 1210, change = 74, games = 5, placed = true }
		E.press(E.player.PlayerGui:FindFirstChild("Leave", true))
		E.receive("Results", duel)
		match("Results", 14, true, duel.matchId)
		E.run(1)
		shot(`{tag}_duel_placed`)
		E.run(4)
		E.press(E.player.PlayerGui:FindFirstChild("Leave", true)) -- or the next size begins on this screen
	end
end

-- Every badge, large and as small as it gets
if #wanted == 0 or table.find(wanted, "ranks") then
	E.setView(1280, 720, {})
	local Ranks = E.require(E.service("ReplicatedStorage").Shared.Util.Ranks)
	local RankBadge = E.require(client.UI.RankBadge)
	local sheet = E.make("ScreenGui", "Ranks")
	sheet.DisplayOrder = 100
	sheet.Parent = E.player.PlayerGui
	local all = { Ranks.Unranked, table.unpack(Ranks.List) }
	for i, rank in all do
		local x, y = (i - 1) % 7 * 180 + 10, (i - 1) // 7 * 225 + 10
		RankBadge.make(sheet, rank, 130, { Position = E.roblox.UDim2.fromOffset(x, y + 10) })
		RankBadge.make(sheet, rank, 34, { Position = E.roblox.UDim2.fromOffset(x + 136, y + 100) })
	end
	E.run(0.2)
	shot("ranks")
	sheet:Destroy()
end

for tag, size in SIZES do
	local yes = #wanted == 0
	for _, want in wanted do
		yes = yes or want:sub(1, #tag) == tag
	end
	if yes then
		screens(size, tag)
	end
end

print(`{count} pages in build/ui`)
for _, problem in E.errors do
	print("SCRIPT ERROR:", problem)
end
for _, warning in E.warnings do
	print("warning:", warning)
end
if #E.errors > 0 then
	process.exit(1)
end
