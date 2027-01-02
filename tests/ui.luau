--[[
	lune run tests/ui          everything
	lune run tests/ui <part>   parts: rules, a screen size, details
	First the plain maths (layout zones, formatting, table rows, which screen is on top), then the real interface: it is started
	against a stand-in for Roblox (ui_tools/engine.luau) and taken through a whole match on every screen size. Exit code 1 on failure.
]]
local process = require("@lune/process")
local PARTS = { "rules", "568x320", "667x375", "812x375", "965x423", "1024x768", "1280x720", "1920x1080", "3440x1440", "details" }
local part = process.args[1]
if part == nil then
	local failed = false
	for _, each in PARTS do
		print(`== {each}`)
		local result = process.exec("lune", { "run", "tests/ui", each }, { stdio = "inherit" })
		failed = failed or not result.ok
	end
	process.exit(if failed then 1 else 0)
end
assert(table.find(PARTS, part), `no such part: {part}. Parts: {table.concat(PARTS, ", ")}`)

local Board = require("../src/client/UI/Board")
local Flow = require("../src/client/UI/Flow")
local Format = require("../src/client/UI/Format")
local Layout = require("../src/client/UI/Layout")
local Mastery = require("../src/client/UI/Mastery")
local Rarity = require("../src/client/UI/Rarity")
local E = require("./ui_tools/engine")
local Samples = require("./ui_tools/samples")
local TouchLayout = (require :: any)("../src/client/Controllers/Animation/TouchLayout")

local checks, failures = 0, 0
local function check(ok, text)
	checks += 1
	if not ok then
		failures += 1
		print("FAIL " .. text)
	end
end
local function equal(got, want, text)
	check(got == want, `{text}: expected {want}, got {got}`)
end

local function finish()
	if part ~= "rules" and not E.hasFonts then
		print("Roblox is not installed here: widths of words were not checked")
	end
	print(`{checks - failures} of {checks} interface checks passed`)
	process.exit(if failures > 0 then 1 else 0)
end

-- Layout -----------------------------------------------------------------------------------------------
-- 965x423 is a small window on a computer, such as the one in Studio
local SIZES =
	{ { 568, 320 }, { 667, 375 }, { 812, 375 }, { 965, 423 }, { 1024, 768 }, { 1280, 720 }, { 1920, 1080 }, { 3440, 1440 }, { 3840, 2160 } }
local function rules()
	local BARS = { { 0, 0 }, { 164, 58 }, { 208, 58 } } -- Roblox's own buttons: none, usual, with the chat and voice buttons
	for _, size in SIZES do
		for _, touch in { true, false } do
			for _, bar in BARS do
				local canvas = Layout.canvas(size[1], size[2], touch, bar[1], bar[2])
				local where = `{size[1]}x{size[2]}{if touch then " touch" else ""} bar {bar[1]}`
				local zones = Layout.hud(canvas)
				local names = {}
				for name, zone in zones do
					table.insert(names, name)
					check(zone.w > 0 and zone.h > 0, `{where}: {name} has no size`)
					check(Layout.inside(zone, canvas.width, canvas.height), `{where}: {name} leaves the screen`)
					check(
						not Layout.overlap(zone, { x = 0, y = 0, w = canvas.barLeft, h = canvas.barHeight }),
						`{where}: {name} lies under Roblox's buttons`
					)
					if name ~= "callout" then -- the reticle has 40 units around it to itself
						local eye = { x = canvas.width / 2 - 20, y = canvas.height / 2 - 20, w = 40, h = 40 }
						check(not Layout.overlap(zone, eye), `{where}: {name} covers the reticle`)
					end
					if touch then
						for thumb, corner in Layout.touchZones(canvas) do
							check(not Layout.overlap(zone, corner), `{where}: {name} lies under the {thumb}`)
						end
					end
				end
				table.sort(names)
				for i, a in names do
					for k = i + 1, #names do
						check(not Layout.overlap(zones[a], zones[names[k]]), `{where}: {a} and {names[k]} overlap`)
					end
				end
				if touch then
					check(
						zones.menu.w * canvas.scale >= 44 and zones.menu.h * canvas.scale >= 44,
						`{where}: the menu button is too small to tap`
					)
				end
				check(canvas.target * canvas.scale >= 44, `{where}: touch target below 44 pixels`)
				check(math.abs(canvas.width * canvas.scale - size[1]) < 0.01, `{where}: the canvas does not fill the width`)
				equal(canvas.compact, size[2] < 500, `{where}: compact`)
				local menus = Layout.canvas(size[1], size[2], touch, bar[1], bar[2], true)
				equal(menus.compact, size[2] < (if touch then 500 else 396), `{where}: compact menus`)
				check(touch or menus.compact or menus.width >= 1280 and menus.height >= 720, `{where}: too little room for roomy menus`)
			end
		end
	end
	-- the corners kept free for thumbs are as large as the real buttons
	for _, size in SIZES do
		for _, wish in { 0.7, 1, 1.4 } do
			local canvas = Layout.canvas(size[1], size[2], true, 0, 0)
			local zones, s = Layout.touchZones(canvas, wish), canvas.scale
			local real = TouchLayout.compute(size[1], size[2], wish)
			local spots = table.clone(real.buttons)
			spots.Stick = real.stick
			for name, spot in spots do
				local zone = if name == "Stick" then zones.stick else zones.buttons
				check(
					spot.x - spot.size / 2 >= zone.x * s - 1
						and spot.x + spot.size / 2 <= (zone.x + zone.w) * s + 1
						and spot.y - spot.size / 2 >= zone.y * s - 1,
					`{size[1]}x{size[2]} at {wish}: the touch control {name} is outside its corner`
				)
			end
		end
	end
	-- whatever size the player wants, no button lies on a part of the match display. The third number: a notch, both sides.
	for _, size in { { 568, 320 }, { 667, 375 }, { 812, 375, 44 }, { 932, 430, 59 }, { 1024, 768 }, { 1180, 820 }, { 1366, 1024 } } do
		local width, height = size[1] - 2 * (size[3] or 0), size[2] - (if size[3] then 21 else 0)
		local canvas = Layout.canvas(width, height, true, 208, 58)
		local limit = Layout.touchLimit(canvas)
		check(limit >= 1.2, `{size[1]}x{size[2]}: buttons can only grow to {limit}`)
		for _, wish in { 0.7, 1, 1.2, 1.35, 1.5, 2.5 } do
			local where = `{size[1]}x{size[2]} with buttons at {wish}`
			local zones, s = Layout.hud(canvas, wish), canvas.scale
			check(zones.callout.w >= 159.9, `{where}: a callout has only {zones.callout.w} units`)
			check(zones.banner.w >= 150, `{where}: an announcement has only {zones.banner.w} units`)
			for button, spot in TouchLayout.compute(width, height, math.min(wish, limit)).buttons do
				for name, zone in zones do
					local dx = spot.x / s - math.clamp(spot.x / s, zone.x, zone.x + zone.w)
					local dy = spot.y / s - math.clamp(spot.y / s, zone.y, zone.y + zone.h)
					check(math.sqrt(dx * dx + dy * dy) >= spot.size / 2 / s, `{where}: {button} lies on the {name}`)
				end
			end
		end
	end
	check(Layout.canvas(0, 0, false, 0, 0).scale > 0, "a window without size does not divide by zero")
	do
		local count, width = Layout.columns(500, 150, 10)
		equal(count, 3, "columns that fit")
		check(math.abs(width * 3 + 20 - 500) < 1e-6, "columns fill the width")
		equal((Layout.columns(50, 150, 10)), 1, "there is always one column")
		local near, far = Layout.cameraDistance(2, 1, 40, 1), Layout.cameraDistance(6, 1, 40, 1)
		check(far > near, "a longer weapon is looked at from further away")
		check(Layout.cameraDistance(1, 6, 40, 0.5) > Layout.cameraDistance(1, 6, 40, 2), "a narrow frame needs more distance")
	end

	-- Formatting ---------------------------------------------------------------------------------------------
	for _, case in
		{
			{ Format.clock(300), "5:00" },
			{ Format.clock(59.2), "1:00" },
			{ Format.clock(9), "0:09" },
			{ Format.clock(0), "0:00" },
			{ Format.clock(-3), "0:00" },
			{ Format.number(0), "0" },
			{ Format.number(999), "999" },
			{ Format.number(1000), "1,000" },
			{ Format.number(1234567), "1,234,567" },
			{ Format.number(-1500), "-1,500" },
			{ Format.short(9999), "9,999" },
			{ Format.short(10000), "10K" },
			{ Format.short(12345), "12.3K" },
			{ Format.short(999999), "999K" },
			{ Format.short(2500000), "2.5M" },
			{ Format.cooldown(0), "" },
			{ Format.cooldown(0.44), "0.4" },
			{ Format.cooldown(6.1), "7" },
			{ Format.place(0), "–" },
			{ Format.place(3), "3" },
			{ Format.ordinal(0), "–" },
			{ Format.ordinal(1), "1st" },
			{ Format.ordinal(2), "2nd" },
			{ Format.ordinal(3), "3rd" },
			{ Format.ordinal(4), "4th" },
			{ Format.ordinal(11), "11th" },
			{ Format.ordinal(22), "22nd" },
			{ Format.ordinal(113), "113th" },
			{ Format.percent(0.755), "76%" },
			{ Format.words("RingOuts"), "Ring outs" },
			{ Format.clip("Rowan", 8), "Rowan" },
			{ Format.clip("TheVeryLongNamedKnight", 8), "TheVery.." },
			{ Format.clip("Žluťoučký kůň", 6), "Žluťo.." },
			{ Format.duration(42), "42 s" },
			{ Format.duration(120), "2 min" },
			{ Format.duration(3725), "1 h 2 min" },
		}
	do
		equal(case[1], case[2], "format")
	end

	-- Table --------------------------------------------------------------------------------------------------
	local function row(id, score, eliminations, deaths)
		return {
			id = id,
			name = "p" .. id,
			isBot = id < 0,
			score = score,
			eliminations = eliminations or 0,
			ringOuts = 0,
			assists = 0,
			deaths = deaths or 0,
			streak = 0,
		}
	end
	local function picture(placed)
		local out = {}
		for _, item in placed do
			table.insert(out, `{item.place}:{item.row.id}{if item.mine then "*" else ""}`)
		end
		return table.concat(out, " ")
	end
	do
		local rows = { row(1, 100), row(2, 300), row(3, 200, 2), row(4, 200, 2), row(5, 50), row(6, 200, 3) }
		equal(picture(Board.places(rows, 1)), "1:2 2:3 3:4 4:6 5:1* 6:5", "equal scores stand as the server sent them")
		equal(picture(Board.top(rows, 1, 4)), "1:2 2:3 3:4 4:6 5:1*", "the best four and me")
		equal(picture(Board.top(rows, 6, 4)), "1:2 2:3 3:4 4:6*", "me among the best four")
		equal(picture(Board.top(rows, 5, 4)), "1:2 2:3 3:4 4:6 6:5*", "me in last place")
		equal(picture(Board.top(rows, 99, 4)), "1:2 2:3 3:4 4:6", "me not taking part")
		equal(picture(Board.top({}, 1, 4)), "", "nobody there yet")
		equal(picture(Board.top({ row(1, 0) }, 1, 4)), "0:1*", "alone, nothing scored")
		equal(picture(Board.top({ row(1, 10) }, 1, 4)), "1:1*", "alone in the lead")
		equal(picture(Board.places({ row(1, 0), row(2, 0), row(3, 0) }, 3)), "0:1 0:2 0:3*", "nobody has a place before somebody scores")
		equal(rows[1].id, 1, "the given table keeps its order")
		local mine = Board.find(rows, 4)
		check(mine ~= nil and mine.place == 3, "finding my place in a tie")
		check(Board.find(rows, 99) == nil, "finding nobody")
	end

	-- Screens ------------------------------------------------------------------------------------------------
	local function root(phase, more)
		local facts = { phase = phase, inMatch = false, matchId = 7, resultsReady = false, fighting = false, settledFor = nil }
		for key, value in more or {} do
			facts[key] = value
		end
		return Flow.root(facts)
	end
	equal(root(nil), "Home", "before the server says anything")
	equal(root("Active"), "Home", "watching a match")
	equal(root("Intermission", { inMatch = true }), "Home", "signed up and waiting")
	equal(root("MapVote", { inMatch = true, resultsReady = true }), "MapVote", "voting, whatever the last results were")
	equal(root("MapVote"), "Home", "somebody else votes")
	equal(root("WeaponSelect", { inMatch = true }), "WeaponSelect", "choosing")
	equal(root("WeaponSelect", { inMatch = true, resultsReady = true }), "WeaponSelect", "old results do not hide the choice")
	equal(root("Countdown", { inMatch = true, settledFor = 7 }), "Hud", "countdown")
	equal(root("Active", { inMatch = true, settledFor = 6 }), "WeaponSelect", "joined a running match")
	equal(root("Active", { inMatch = true, settledFor = 6, fighting = true }), "Hud", "already fighting")
	equal(root("Ending", { inMatch = true }), "Hud", "time is up")
	equal(root("Results", { inMatch = true }), "Home", "results closed")
	equal(root("Results", { inMatch = true, resultsReady = true }), "Results", "results")
	equal(root("Results", { resultsReady = true }), "Results", "results after leaving late")
	equal(Flow.countdown(3.7), "GET READY", "countdown 4")
	equal(Flow.countdown(3), "3", "countdown 3")
	equal(Flow.countdown(0.2), "1", "countdown 1")
	equal(Flow.countdown(-1), "1", "countdown never shows 0")

	-- Mastery ------------------------------------------------------------------------------------------------
	do
		local rules = { MaxLevel = 5, BaseXp = 100, Growth = 1.5 }
		local have, need = Mastery.progress(rules, 40, 1)
		equal(`{have}/{need}`, "40/100", "mastery inside the first level")
		have, need = Mastery.progress(rules, 30, 2)
		equal(`{have}/{need}`, "30/150", "mastery counted inside the level")
		have, need = Mastery.progress(rules, 130, 2)
		equal(`{have}/{need}`, "30/150", "mastery counted in total")
		have, need = Mastery.progress(rules, 9999, 5)
		equal(`{have}/{need}`, "0/0", "mastery at the highest level")
	end

	-- Rarity -------------------------------------------------------------------------------------------------
	equal(Rarity.of(0), "Common", "rarity of something free")
	equal(Rarity.of(300), "Common", "rarity at a limit")
	equal(Rarity.of(301), "Rare", "rarity just above a limit")
	equal(Rarity.of(99999), "Mythic", "rarity of the dearest")
	equal(Rarity.of(nil, 8), "Epic", "rarity by mastery")
	equal(Rarity.of(nil, 99), "Mythic", "rarity of the highest mastery")
	equal(Rarity.of(nil, nil), "Legendary", "rarity of a gift")
end
if part == "rules" then
	rules()
	finish()
end

-- The real thing -------------------------------------------------------------------------------------------
local sharedFolder: any = nil
local V3 = E.roblox.Vector3
E.start({
	before = function(shared)
		sharedFolder = shared
		E.require(shared.ProgressionConfig).Cosmetics = Samples.cosmetics(E.roblox)
		E.require(shared.WeaponModels).create = function(weapon)
			return if weapon == "Spear" then nil else Samples.weaponModel(E, weapon) -- one without a model: the drawn icon steps in
		end
	end,
})
local gui = E.player.PlayerGui
local State = E.require(E.client.State)
local Router = E.require(E.client.UI.Router)
local Intents = E.require(E.client.Intents)

local function find(name)
	return gui:FindFirstChild(name, true)
end
local function sent(name)
	local out = {}
	for _, message in E.sent do
		if message.name == name then
			table.insert(out, message.args)
		end
	end
	return out
end

local names = {} -- made-up player names may be cut off, nothing else may
for _, item in Samples.rows(8) do
	names[item.name] = true
end
local function inList(object)
	local at = object.Parent
	while at and at ~= gui do
		if at.ClassName == "ScrollingFrame" then
			return true
		end
		at = at.Parent
	end
	return false
end

-- What must hold for every screen: big enough to tap, on the glass, no words cut off
local function inspect(where, touch)
	E.solve()
	for _, object in gui:GetDescendants() do
		local class = object.ClassName
		if class ~= "TextButton" and class ~= "TextLabel" or not E.shown(object) then
			continue
		end
		local at = E.rect(object)
		if not at or not at.w then
			continue
		end
		local world = object:FindFirstAncestorOfClass("BillboardGui") ~= nil
		if class == "TextButton" and not world then
			if touch then
				check(
					at.w >= 43.5 and at.h >= 43.5,
					`{where}: {object:GetFullName()} is {math.floor(at.w)} x {math.floor(at.h)}, too small to tap`
				)
			end
			if not inList(object) then
				check(
					at.x >= -1 and at.y >= -1 and at.x + at.w <= E.view.width + 1 and at.y + at.h <= E.view.height + 1,
					`{where}: {object:GetFullName()} leaves the screen`
				)
			end
		elseif class == "TextLabel" and E.hasFonts and not world and object.Text ~= "" and not names[object.Text] then
			local text = object.Text:sub(1, 50)
			if object.TextWrapped then
				check((at.textHeight or 0) <= at.h + 3, `{where}: "{text}" is higher than its place`)
			elseif object.AutomaticSize == E.roblox.Enum.AutomaticSize.None then
				check(
					(at.textWidth or 0) <= at.w + 2,
					`{where}: "{text}" is cut off ({math.floor(at.textWidth or 0)} of {math.floor(at.w)})`
				)
			end
		end
	end
	for _, problem in E.errors do
		check(false, `{where}: script error {problem}`)
	end
	table.clear(E.errors)
end

local function match(phase, seconds, inMatch, id, vote, outcome)
	E.receive("Match", {
		phase = phase,
		endsAt = if seconds then E.serverTime() + seconds else nil,
		joined = 5,
		needed = 4,
		inMatch = inMatch,
		matchId = id,
		mode = if vote then "KOTH" else nil,
		vote = vote,
		outcome = outcome,
	})
	E.run(0.4)
end

local function count()
	return #gui:GetDescendants()
end

local INSETS = { ["812x375"] = { 44, 0, 44, 21 } }
local round = 10
local function playThrough(size, touch)
	round += 1
	local tag = `{size[1]}x{size[2]}`
	local where = tag .. (if touch then " touch" else "")
	E.setView(size[1], size[2], { touch = touch, insets = if touch then INSETS[tag] else nil })
	State.set("Device", if touch then "Touch" else "Keyboard")
	E.run(0.4)
	E.receive("Profile", Samples.profile())
	State.set("Weapon", "Greatsword")
	E.receive("Scoreboard", Samples.rows(8))

	match("Intermission", 11, false, round - 1)
	equal(Router.top(), "Home", `{where}: the menu`)
	equal(State.get("MenuOpen"), true, `{where}: the menu frees the mouse`)
	Router.push("FirstQuality")
	E.run(0.4)
	inspect(`{where} first quality`, touch)
	Router.back()
	E.run(0.4)
	inspect(`{where} home`, touch)
	local before = count()
	for _, page in { "Weapons", "Cosmetics", "Duels", "Statistics", "Settings", "Controls" } do
		Router.push(page)
		E.run(0.5)
		inspect(`{where} {page}`, touch)
		if page == "Duels" then
			E.receive("Queue", Samples.queue())
			E.run(0.4)
			inspect(`{where} {page} party`, touch)
			table.clear(E.sent)
			E.press(find("Size2"))
			E.press(find("Find"))
			equal(#sent("JoinQueue"), 1, `{where}: the button searches`)
			E.receive("Queue", Samples.queue("Queued"))
			E.run(0.4)
			inspect(`{where} {page} searching`, touch)
			E.press(find("Find"))
			equal(#sent("LeaveQueue"), 1, `{where}: and stops`)
			E.receive("Queue", { available = true, state = "Idle", party = {}, invites = {} })
		end
		if page == "Settings" then
			for _, tab in { "Keys", "Camera", "Sound", "Display", "Performance", "Touch" } do
				local button = find("Tab" .. tab)
				if button then
					E.press(button)
					inspect(`{where} {page} {tab}`, touch)
				end
			end
		elseif page == "Cosmetics" then
			for _, id in { "SpearGold", "TitleEdge", "ElimStars", "BadgeSpear" } do
				local card = find(id)
				if card and E.shown(card) then
					E.press(card)
					inspect(`{where} {page} {id}`, touch)
				end
			end
		end
		Router.back()
		E.run(0.4)
	end
	equal(Router.top(), "Home", `{where}: back from the pages`)
	check(count() <= before + 2, `{where}: closed pages left {count() - before} things behind`)

	table.clear(E.sent)
	E.press(find("Play"))
	equal(#sent("JoinMatch"), 1, `{where}: PLAY signs up`)
	match("Intermission", 5, true, round - 1)
	E.press(find("Play"))
	equal(#sent("LeaveMatch"), 1, `{where}: LEAVE signs off`)

	-- the vote for the map
	match("MapVote", 14, true, round - 1, { counts = {} })
	equal(Router.top(), "MapVote", `{where}: the vote`)
	local maps = find("Maps")
	equal(#maps:GetChildren(), 3, `{where}: three slots`)
	check(
		maps:FindFirstChild("Islands") and maps:FindFirstChild("City") and maps:FindFirstChild("Park") and not maps:FindFirstChild("Empty"),
		`{where}: three maps`
	)
	inspect(`{where} vote`, touch)
	table.clear(E.sent)
	E.press(maps.City)
	local votes = sent("VoteMap")
	check(#votes == 1 and votes[1][1] == "City", `{where}: a click votes`)
	match("MapVote", 14, true, round - 1, { counts = { City = 2, Islands = 1 }, mine = "City" })
	equal(maps.City:FindFirstChild("Count", true).Text, "2 votes", `{where}: the votes are counted`)
	equal(maps.Islands:FindFirstChild("Count", true).Text, "1 vote", `{where}: one vote`)
	match("MapVote", 3, true, round - 1, { counts = { City = 2, Islands = 1 }, mine = "City", winner = "City" })
	check(find("MapVote"):FindFirstChild("Title", true).Text:find("BLACKWATER") ~= nil, `{where}: the winner is named`)
	check(maps.Islands.Veil.Visible and not maps.City.Veil.Visible, `{where}: the other map goes dark`)
	inspect(`{where} vote over`, touch)

	-- the same before a duel, about other maps
	match("WeaponSelect", 18, true, round)
	E.service("Workspace"):SetAttribute("Kind", "Duel")
	match("MapVote", 9, true, round - 1, { counts = {} })
	maps = find("Maps")
	equal(#maps:GetChildren(), 3, `{where}: three maps for duels`)
	check(maps:FindFirstChild("Duel") and maps:FindFirstChild("DuelCity") and maps:FindFirstChild("DuelPark"), `{where}: those of duels`)
	inspect(`{where} duel vote`, touch)
	table.clear(E.sent)
	E.press(maps.DuelCity)
	votes = sent("VoteMap")
	check(#votes == 1 and votes[1][1] == "DuelCity", `{where}: a click votes before a duel`)
	match("MapVote", 3, true, round - 1, { counts = { DuelCity = 1, Duel = 1 }, mine = "DuelCity", winner = "DuelCity" })
	check(find("MapVote"):FindFirstChild("Title", true).Text:find("BLACKWATER SQUARE") ~= nil, `{where}: the winner is named in a duel`)
	inspect(`{where} duel vote over`, touch)
	E.service("Workspace"):SetAttribute("Kind", nil)

	match("WeaponSelect", 18, true, round)
	equal(Router.top(), "WeaponSelect", `{where}: the weapon choice`)
	local cards = find("Cards")
	if cards then -- side by side: everything must line up
		local heading = E.rect(find("WeaponSelect"):FindFirstChild("Title", true))
		local first, last = E.rect(cards.Greatsword), E.rect(cards.BattleAxe)
		local clock = E.rect(find("WeaponSelect"):FindFirstChild("Clock", true))
		check(math.abs(heading.x - first.x) <= 1, `{where}: the title starts at {heading.x}, the first card at {first.x}`)
		check(
			math.abs(clock.x + clock.w - last.x - last.w) <= 1,
			`{where}: the clock ends at {clock.x + clock.w}, the last card at {last.x + last.w}`
		)
		local wanted = nil
		for _, id in { "Greatsword", "DualDaggers", "Spear", "BattleAxe" } do
			local special = E.rect(cards[id]:FindFirstChild("Special", true))
			local top = special.y - E.rect(cards[id]).y
			wanted = wanted or top
			check(math.abs(top - wanted) <= 1, `{where}: the special of {id} starts at {top}, not {wanted}`)
		end
	end
	inspect(`{where} weapon choice`, touch)
	table.clear(E.sent)
	E.press(find("DualDaggers"))
	E.press(find("Spear"))
	local last = sent("SelectWeapon")
	check(#last > 0 and last[#last][1] == "Spear" and last[#last][2] == false, `{where}: the choice is sent, not yet confirmed`)
	E.press(find("Confirm"))
	last = sent("SelectWeapon")
	check(#last > 0 and last[#last][1] == "Spear" and last[#last][2] == true, `{where}: the confirmed choice is sent`)
	inspect(`{where} confirmed`, touch)
	State.set("Weapon", "Spear")

	local me = E.addFighter(1, "Rowan", V3.new(0, 3, 0), { Weapon = "Spear", Guard = 62, Protected = true }, 100)
	E.addFighter(102, "Mirabel_77", V3.new(9, 4, -14), { Weapon = "Spear", Title = "TitleDuelist" }, 64)
	E.addFighter(-3, "Ash", V3.new(-14, 3, -30), { Weapon = "BattleAxe" }, 30)
	match("Countdown", 3.5, true, round)
	equal(Router.top(), nil, `{where}: the fight has no menu`)
	equal(State.get("MenuOpen"), false, `{where}: the fight has the mouse`)
	inspect(`{where} countdown`, touch)
	State.set("Fighting", true) -- as CombatController does
	match("Active", 300, true, round)
	E.run(1)
	equal(gui.TouchControls.Enabled, touch, `{where}: the touch buttons are there only for fingers`)

	-- busy: many hits, eliminations and notices at once
	me:SetAttribute("Protected", false)
	State.set("Cooldowns", {
		Special = { start = E.env.os.clock(), length = 11 },
		Dash = { start = E.env.os.clock(), length = 1.8 },
		Grapple = { start = E.env.os.clock(), length = 6 },
	})
	-- the hook: a frame round the dot for a thing, brackets on the body for a fighter
	local reticle, brackets = gui:FindFirstChild("Reticle"), gui:FindFirstChild("HookBrackets")
	local diamond = reticle and reticle:FindFirstChild("Hook", true)
	check(brackets ~= nil and diamond ~= nil, `{where}: the reticle can show the hook`)
	if brackets and diamond then
		local foe = E.env.workspace.Fighters:FindFirstChild("Mirabel_77")
		check(foe ~= nil, `{where}: there is somebody to hook`)
		State.set("HookFoe", foe)
		State.set("Hook", "Fighter")
		check(brackets.Enabled and brackets.Adornee == foe.HumanoidRootPart, `{where}: the brackets are round the fighter`)
		check(not diamond.Visible, `{where}: a fighter gets no frame round the dot`)
		inspect(`{where} hook on a fighter`, touch)
		State.set("HookFoe", nil)
		State.set("Hook", true)
		check(not brackets.Enabled and diamond.Visible, `{where}: a thing gets the frame and no brackets`)
		local mark = gui:FindFirstChild("StrikeMark")
		State.set("StrikeFoe", foe)
		check(mark ~= nil and mark.Enabled and mark.Adornee == foe.HumanoidRootPart, `{where}: the mark is on who the blow goes to`)
		inspect(`{where} strike mark`, touch)
		State.set("StrikeFoe", nil)
		check(mark ~= nil and not mark.Enabled, `{where}: and goes away again`)
	end
	do -- which way a blow came from
		local camera, CFrame = E.env.workspace.CurrentCamera, E.roblox.CFrame
		local foe = E.env.workspace.Fighters:FindFirstChild("Mirabel_77")
		local own, old, oldFoe = me.HumanoidRootPart.Position, camera.CFrame, foe.HumanoidRootPart.CFrame
		camera.CFrame = CFrame.new(own + V3.new(0, 6, 12), own) -- looks along -Z and a little down
		local function struck(offset, blocked)
			foe.HumanoidRootPart.CFrame = CFrame.new(own + offset)
			E.receive("CombatFx", {
				k = "Hit",
				from = 102,
				to = 1,
				damage = 5,
				pos = own,
				dir = V3.new(1, 0, 0),
				blocked = blocked,
				stun = 0,
			})
			E.run(0.05)
			for _, arc in gui:GetDescendants() do
				if arc.Name == "From" and arc.Visible then
					return arc.Rotation
				end
			end
			return nil
		end
		check(struck(V3.new(0, 0, -6)) == nil, `{where}: no arc for somebody in front`)
		for _, case in { { V3.new(6, 0, 0), 90 }, { V3.new(-6, 0, 0), -90 }, { V3.new(6, 0, 6), 135 } } do
			local turned = struck(case[1])
			check(turned ~= nil and math.abs(turned - case[2]) < 1, `{where}: the arc points at them, {turned} for {case[2]}`)
		end
		E.run(1.3)
		check(not find("From").Visible, `{where}: the arc fades`)
		camera.CFrame, foe.HumanoidRootPart.CFrame = old, oldFoe
	end
	local function storm()
		for i = 1, 40 do
			local mine = i % 3 == 0
			E.receive("CombatFx", {
				k = "Hit",
				from = if mine then 1 else 102,
				to = if mine then 102 else 1,
				damage = i % 40 + 1,
				pos = V3.new(i % 5, 4, -10),
				dir = V3.new(1, 0, 0),
				blocked = i % 4 == 0,
				stun = 0.2,
			})
			E.receive("KillFeed", {
				killerId = if mine then 1 else 102,
				killer = "Mirabel_77",
				victimId = 105,
				victim = "TheVeryLongNamedKnight",
				weapon = "Spear",
				cause = if i % 2 == 0 then "RingOut" else "Health",
				assists = {},
				streak = i % 9,
			})
			E.receive("Notify", { text = `News {i}`, style = "Info" })
			E.step(1 / 30)
		end
		E.run(0.2)
	end
	storm()
	inspect(`{where} storm`, touch)
	E.run(12)
	local calm = count()
	storm()
	E.run(12)
	check(count() <= calm + 2, `{where}: a second busy moment left {count() - calm} things behind`)

	-- the parts of the display as they really are
	local parts = {}
	check(touch or find("Dials") ~= nil, `{where}: Dials is not shown`)
	check(not touch or find("Dials") == nil, `{where}: the touch buttons show the cooldowns already`)
	for _, name in if touch then { "Top", "Board", "Health", "MenuButton" } else { "Top", "Board", "Health", "Dials", "MenuButton" } do
		local object = gui:FindFirstChild("Hud", true):FindFirstChild("Hud", true)
		object = (object or gui):FindFirstChild(name, true)
		check(object ~= nil and E.shown(object), `{where}: {name} is not shown`)
		if object then
			local at = E.rect(object)
			parts[name] = { x = at.x, y = at.y, w = at.w, h = at.h }
		end
	end
	local canvas = E.require(E.client.UI.Root).canvas()
	local inset = if touch and INSETS[tag] then INSETS[tag] else { 0, 0, 0, 0 }
	for a, first in parts do
		for b, second in parts do
			check(a >= b or not Layout.overlap(first, second), `{where}: {a} and {b} overlap on screen`)
		end
		if touch then
			for thumb, corner in Layout.touchZones(canvas) do
				local s = canvas.scale
				local real = { x = corner.x * s + inset[1], y = corner.y * s + inset[2], w = corner.w * s, h = corner.h * s }
				check(not Layout.overlap(first, real), `{where}: {a} lies under the {thumb} on screen`)
			end
		end
	end

	E.receive(
		"ArenaEvent",
		{ id = "CentralCollapse", name = "CENTRAL COLLAPSE", phase = "Warning", endsAt = E.serverTime() + 5, detail = "Get off the core!" }
	)
	E.receive("CombatFx", { k = "GuardBreak", id = 1, pos = V3.new(0, 3, 0) })
	me.Humanoid.Health = 15
	E.run(0.4)
	inspect(`{where} warning`, touch)
	if touch then
		local shown = 0
		local heard = Intents.Inspect:Connect(function()
			shown += 1
		end)
		E.press(find("ShowWeapon"))
		heard:Disconnect()
		equal(shown, 1, `{where}: a tap on the health shows the weapon`)
	else
		check(find("ShowWeapon") == nil, `{where}: a key does that here`)
	end
	Intents.Scoreboard:Fire(true)
	E.run(0.4)
	check(find("Scoreboard") ~= nil and find("Table") ~= nil, `{where}: the scoreboard opens`)
	inspect(`{where} scoreboard`, touch)
	Intents.Scoreboard:Fire(false)
	E.run(0.1)
	check(find("Table") == nil, `{where}: the scoreboard closes`)
	if touch then
		E.press(find("OpenScoreboard"))
		check(find("Table") ~= nil, `{where}: a tap opens the scoreboard`)
		E.press(find("Close"))
		check(find("Table") == nil, `{where}: a tap closes the scoreboard`)
	end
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
	E.run(0.6)
	check(E.shown(find("Respawn")), `{where}: who did it is shown`)
	local close = false
	for _, label in find("Respawn"):GetDescendants() do
		close = close or label:IsA("TextLabel") and label.Text == "23 health left"
	end
	check(close, `{where}: and how close it was`)
	inspect(`{where} eliminated`, touch)
	State.set("Watching", E.env.workspace.Fighters:FindFirstChildWhichIsA("Model"))
	E.run(0.2)
	check(E.shown(find("Watching")) and not find("Respawn").Visible, `{where}: looking on from a round`)
	inspect(`{where} watching`, touch)
	State.set("Watching", nil)
	E.run(0.2)
	check(not find("Watching").Visible, `{where}: and no longer`)
	for i, want in { "REVENGE", "STREAK ENDED", "ELIMINATED" } do
		E.receive("KillFeed", {
			killerId = 1,
			killer = "Rowan",
			victimId = 102,
			victim = "Mirabel_77",
			weapon = "Spear",
			cause = "Health",
			assists = {},
			streak = 1,
			ended = if i == 2 then 4 else 0,
		})
		E.run(0.1)
		local callout = find("Callout")
		check(callout ~= nil and callout.Text.Text:find(want, 1, true) ~= nil, `{where}: {want}`)
	end

	E.receive("Notify", { text = "HALF TIME", style = "Big" })
	E.run(0.2)
	check(find("Banner") ~= nil, `{where}: a banner is shown`)
	E.key("M")
	equal(Router.top(), "Pause", `{where}: M opens the menu`)
	equal(State.get("MenuOpen"), true, `{where}: the menu during a match frees the mouse`)
	inspect(`{where} pause`, touch)
	check(find("Banner") == nil and find("Callout") == nil, `{where}: nothing covers the menu`)
	local carried = State.get("Weapon")
	local other = if carried == "BattleAxe" then "Spear" else "BattleAxe"
	local function entry(words)
		for _, button in gui:GetDescendants() do
			if button.ClassName == "TextButton" and E.shown(button) then
				for _, part in button:GetDescendants() do
					if part.ClassName == "TextLabel" and part.Text == words then
						return button
					end
				end
			end
		end
		return nil
	end
	E.press(entry("Change weapon"))
	E.run(0.5)
	equal(Router.top(), "ChangeWeapon", `{where}: a page to change the weapon`)
	inspect(`{where} change weapon`, touch)
	check(entry("IN YOUR HANDS") ~= nil, `{where}: it begins with the one in the hands`)
	table.clear(E.sent)
	E.press(find(other))
	E.run(0.3)
	equal(#sent("SelectWeapon"), 0, `{where}: looking at a weapon takes nothing`)
	inspect(`{where} change weapon, another one`, touch)
	E.press(find("Take"))
	local taken = sent("SelectWeapon")
	check(#taken == 1 and taken[1][1] == other and taken[1][2] == true, `{where}: the button asks for it`)
	equal(Router.top(), nil, `{where}: and back to the fight`)
	equal(State.get("Weapon"), carried, `{where}: the old one stays in the hands until the server changes it`)
	E.key("M")
	E.key("M")
	equal(Router.top(), nil, `{where}: M closes the menu`)
	for _, model in E.service("Workspace").Fighters:GetChildren() do
		model:Destroy()
	end
	E.run(0.2)
	check(find("Nameplate") == nil, `{where}: nameplates go with their fighters`)

	match("Ending", 4, true, round, nil, { why = "Time", winnerId = 102, winner = "Somebody_With_20_Abc", place = 10 })
	local words = find("Banner")
	check(words ~= nil and words.Detail.Text:find("you came 10th", 1, true) ~= nil, `{where}: the end says who won`)
	inspect(`{where} ending`, touch)
	local results = Samples.results(8)
	results.matchId = round
	E.receive("Results", results)
	match("Results", 14, true, round)
	equal(Router.top(), "Results", `{where}: results`)
	local nearest = find("RewardsBox"):FindFirstChild("Challenge", true)
	check(
		nearest ~= nil and nearest:FindFirstChildWhichIsA("TextLabel").Text == "Knock 5 fighters off the edge",
		`{where}: the challenge that is closest to done`
	)
	E.run(3)
	inspect(`{where} results`, touch)
	E.press(find("Continue"))
	equal(Router.top(), "Home", `{where}: Continue closes the results`)
	match("Intermission", 9, true, round)
	equal(Router.top(), "Home", `{where}: closed results stay closed`)
end

-- Details that do not depend on the size ------------------------------------------------------------------
-- The first match: the card with every step, on every kind of device
local function lesson(size, touch)
	local where = `{size[1]}x{size[2]}{if touch then " touch" else ""} tutorial`
	local Tutorial = E.require(E.client.UI.Tutorial)
	local steps = E.require(sharedFolder.TutorialConfig).Steps
	E.setView(size[1], size[2], { touch = touch, insets = if touch then INSETS[`{size[1]}x{size[2]}`] else nil })
	for _, device in if touch then { "Touch" } else { "Keyboard", "Gamepad" } do
		State.set("Device", device)
		round += 1
		E.receive("Match", { phase = "Active", endsAt = E.serverTime() + 900, inMatch = true, matchId = round, mode = "TUTORIAL" })
		Tutorial.setActive(true)
		E.run(0.5)
		check(find("Lesson") ~= nil, `{where}: the card is there`)
		for i, step in steps do
			local title = find("Lesson"):FindFirstChild("Title")
			check(title and title.Text:find(step.title, 1, true) ~= nil, `{where} {device}: step {i} is {step.title}`)
			inspect(`{where} {device} {step.id}`, touch)
			Tutorial.advance(step.goal)
			E.run(1.6)
		end
		Tutorial.setActive(false)
	end
	match("Intermission", 11, false, round)
end

local function detailed()
	E.setView(1280, 720)
	State.set("Device", "Keyboard")
	match("Intermission", 20, false, 90)
	do -- a new player is asked once how the game should look
		equal(Router.top(), "Home", "nobody is asked before their save is there")
		local new = Samples.profile()
		new.settings = {}
		E.receive("Profile", new)
		E.run(0.4)
		equal(Router.top(), "FirstQuality", "a new player is asked")
		equal(State.setting("Shadows"), true, "it is High until they answer")
		table.clear(E.sent)
		E.press(find("Low"))
		E.run(0.4)
		equal(Router.top(), "Home", "one press and they are in the menu")
		equal(State.setting("Shadows"), false, "with what they chose")
		local answer = sent("SaveSettings")
		check(#answer == 1 and answer[1][1].QualityAsked == true and answer[1][1].MapLights == "Few", "saved at once")
		E.receive("Profile", Samples.profile())
		Router.push("Settings")
		E.run(0.4)
		E.press(find("Reset"))
		Router.back()
		E.run(0.4)
		equal(State.setting("QualityAsked"), true, "resetting the settings does not ask again")
		equal(Router.top(), "Home", "so they stay in the menu")
	end
	do
		local Settings = E.require(E.client.UI.Settings)
		table.clear(E.sent)
		for i = 1, 5 do
			Settings.change("FieldOfView", 70 + i)
			E.run(0.2)
		end
		equal(State.setting("FieldOfView"), 75, "a setting works at once")
		equal(#sent("SaveSettings"), 0, "nothing is saved while the slider moves")
		E.receive("Profile", Samples.profile()) -- the server does not know the change yet
		equal(State.setting("FieldOfView"), 75, "a new profile does not undo a change that is not saved yet")
		E.run(1.5)
		local saved = sent("SaveSettings")
		equal(#saved, 1, "settings are saved once")
		equal(saved[1] and saved[1][1].FieldOfView, 75, "the last value is saved")

		local Quality = E.require(E.client.Quality)
		equal(Quality.of(State.DefaultSettings), "High", "the defaults are the preset High")
		Router.push("Settings")
		E.run(0.4)
		E.press(find("TabPerformance"))
		table.clear(E.sent)
		E.press(find("TabLow"))
		equal(Quality.of(State.get("Settings")), "Low", "a preset sets everything at once")
		equal(State.setting("FieldOfView"), 75, "and leaves the rest alone")
		E.press(find("Shadows"):FindFirstChild("Toggle"))
		equal(State.setting("Shadows"), true, "one of them can be changed after that")
		equal(Quality.of(State.get("Settings")), "Custom", "which is no preset any more")
		E.press(find("TabLow"))
		equal(State.setting("Shadows"), false, "the same preset can be pressed again")
		E.run(1.5)
		saved = sent("SaveSettings")
		equal(saved[#saved] and saved[#saved][1].MapLights, "Few", "and it is saved")
		E.press(find("TabHigh"))
		E.press(find("TabControls"))
		Router.back()
		E.run(0.4)
	end
	do -- buying takes two presses and asks the server
		Router.push("Cosmetics")
		E.run(0.4)
		table.clear(E.sent)
		E.answer.BuyCosmetic = function()
			return true, "Yours"
		end
		E.press(find("TrailVoid"))
		E.press(find("Act"))
		equal(#sent("BuyCosmetic"), 0, "the first press only asks")
		E.press(find("Act"))
		local bought = sent("BuyCosmetic")
		check(#bought == 1 and bought[1][1] == "TrailVoid", "the second press buys")
		E.answer.EquipCosmetic = function()
			return true
		end
		E.press(find("TrailDawn"))
		E.press(find("Act"))
		local worn = sent("EquipCosmetic")
		check(#worn == 1 and worn[1][1] == "TrailDawn" and worn[1][2] == true, "putting on what I own")
		Router.back()
	end
	do -- the menu says so when nothing is saved, and the challenges fill their panel
		match("Waiting", nil, false, 80)
		do
			local play = find("Play")
			check(
				play:FindFirstChild("Note", true).Text == "" and not play:FindFirstChild("Divider", true).Visible,
				"with nothing to wait for the button only says Play"
			)
		end
		local profile = Samples.profile()
		E.receive("Profile", profile)
		E.run(0.3)
		check(not E.shown(find("NotSaved")), "nothing is said while saving works")
		profile.saving = false
		for amount = 3, 0, -1 do
			profile.challenges = table.move(profile.challenges, 1, amount, 1, {})
			E.receive("Profile", profile)
			E.run(0.3)
			local panel, bottom = E.rect(find("Challenges")), 0
			for _, child in find("Challenges"):GetDescendants() do
				if child.Name == "Challenge" then
					local at = E.rect(child)
					bottom = math.max(bottom, at.y + at.h)
				end
			end
			check(amount == 0 or (bottom > panel.y and bottom <= panel.y + panel.h), `{amount} challenges have room`)
		end
		check(E.shown(find("NotSaved")), "it is said when nothing is saved")
		E.receive("Profile", Samples.profile())
	end
	do -- both abilities of every weapon can be read without scrolling
		for _, size in { { 1280, 720 }, { 1024, 768, touch = true }, { 667, 375, touch = true }, { 568, 320, touch = true } } do
			E.setView(size[1], size[2], size)
			Router.push("Weapons")
			E.run(0.5)
			for _, id in { "Greatsword", "DualDaggers", "Spear", "BattleAxe" } do
				E.press(find("Strip"):FindFirstChild(id))
				E.run(0.3)
				local info = find("Info")
				local list = E.rect(info)
				for _, kind in { "Special", "Rope" } do
					local at = E.rect(info:FindFirstChild(kind))
					check(at.h > 20 and at.y >= list.y and at.y + at.h <= list.y + list.h + 0.5, `{size[1]}x{size[2]}: {id} shows {kind}`)
				end
			end
			Router.back()
			E.run(0.3)
		end
		E.setView(1280, 720, {})
		E.run(0.3)
	end
	do -- the own fighter stands behind the home screen, and steps aside for the pages
		equal(State.get("Stage"), "Avatar", "on the home screen")
		Router.push("Settings")
		equal(State.get("Stage"), "Empty", "behind a page")
		Router.back()
		match("MapVote", 10, true, 80)
		equal(State.get("Stage"), nil, "not behind the map vote")
		match("Waiting", nil, false, 80)
		equal(State.get("Stage"), "Avatar", "and back")
	end
	do -- a badge and a title over a head
		local fighter = E.addFighter(150, "Kestrel", V3.new(4, 3, -8), { Weapon = "Spear", Title = "TitleDuelist" }, 90)
		match("Active", 200, true, 81)
		E.addFighter(1, "Rowan", V3.new(0, 3, 0), { Weapon = "Spear" }, 100)
		E.run(0.6)
		check(find("Nameplate") ~= nil and find("Nameplate"):FindFirstChild("Badge", true) == nil, "no badge, none shown")
		fighter:SetAttribute("Badge", "BadgeCrown")
		E.run(0.3)
		check(find("Nameplate"):FindFirstChild("Badge", true) ~= nil, "a badge appears beside the name")
		fighter:SetAttribute("Badge", "NoSuchThing")
		E.run(0.3)
		check(find("Nameplate"):FindFirstChild("Badge", true) == nil, "an unknown badge is left out")
		for _, model in E.service("Workspace").Fighters:GetChildren() do
			model:Destroy()
		end
		match("Intermission", 20, false, 82)
	end
	do -- keys: choosing one, two that change places, and what cannot be had
		local Keys = E.require(E.client.Keys)
		local Controls = E.require(E.client.UI.Controls)
		local function of(id)
			for _, action in Keys.Actions do
				if action.id == id then
					return Keys.of(action)
				end
			end
			return nil
		end
		local function choose(id, key)
			E.press(find(`Key{id}`):FindFirstChildWhichIsA("TextButton", true))
			check(State.get("ChoosingKey") == true, `{id} waits for a key`)
			E.key(key)
			check(State.get("ChoosingKey") == false, `{id} waits no more`)
		end
		Router.push("Settings")
		E.run(0.4)
		E.press(find("TabKeys"))
		choose("Dash", "V")
		equal(of("Dash"), "V", "another key")
		choose("Slide", "E")
		check(of("Slide") == "E" and of("Grapple") == "C", "two keys change places")
		choose("Slide", "M")
		equal(of("Slide"), "E", "the key of the menu cannot be had")
		equal(Router.top(), "Settings", "and does not close the page while a key is chosen")
		E.press(find("KeySlide"):FindFirstChildWhichIsA("TextButton", true))
		E.press(find("KeyDash"):FindFirstChildWhichIsA("TextButton", true))
		E.key("G")
		check(of("Slide") == "E" and of("Dash") == "G", "only the last one asked gets it")
		local shown = {}
		for _, row in Controls.rows("Keyboard") do
			shown[row[1]] = row[2]
		end
		check(shown.Dash == "G" and shown["Slide, hold"] == "E" and shown.Scoreboard == "Tab", "the page with the controls knows")
		equal(Controls.rows("Gamepad")[4][2], "B", "a gamepad stays as it is")
		choose("Slide", "C")
		choose("Dash", "LeftShift")
		equal(next(State.setting("Keys")), nil, "back to where it was, nothing is stored")
		Router.back()
		E.run(0.4)
	end
	do -- sliders: with the mouse, and step by step with a gamepad
		local Input = E.roblox.Enum.UserInputType
		local mouse = E.service("UserInputService")
		Router.push("Settings")
		E.run(0.4)
		E.press(find("TabCamera"))
		local slider = find("FieldOfView"):FindFirstChild("Slider", true)
		local at = E.rect(slider)
		local function input(kind, x)
			return { UserInputType = kind, KeyCode = E.roblox.Enum.KeyCode.World95, Position = V3.new(x, at.y + at.h / 2, 0) }
		end
		E.fire(slider, "InputBegan", input(Input.MouseButton1, at.x))
		local low = State.setting("FieldOfView")
		E.fire(mouse, "InputChanged", input(Input.MouseMovement, at.x + at.w), false)
		local high = State.setting("FieldOfView")
		check(low < 75 and high > low + 10, `dragging a slider goes from {low} to {high}`)
		E.fire(mouse, "InputEnded", input(Input.MouseButton1, at.x + at.w), false)
		E.fire(mouse, "InputChanged", input(Input.MouseMovement, at.x), false)
		equal(State.setting("FieldOfView"), high, "a slider lets go")
		State.set("Device", "Gamepad")
		E.service("GuiService").SelectedObject = slider
		E.key("DPadLeft")
		check(State.setting("FieldOfView") < high, "a gamepad steps a slider")
		E.service("GuiService").SelectedObject = nil
		local now = State.setting("FieldOfView")
		E.key("DPadLeft")
		equal(State.setting("FieldOfView"), now, "only while it is selected")
		State.set("Device", "Keyboard")
		Router.back()
	end
	do -- the touch buttons show what they can do
		E.setView(812, 375, { touch = true, insets = { 44, 0, 44, 21 } })
		State.set("Device", "Touch")
		match("WeaponSelect", 20, true, 90)
		E.press(find("Confirm"))
		match("Active", 200, true, 90)
		State.set("Weapon", "Spear")
		State.set("Cooldowns", {})
		State.set("Fighting", true)
		E.run(0.6)
		local area = gui.TouchControls.Area
		local function face(name)
			local dial = area[name].Face.Dial
			return dial.Disc.BackgroundColor3, dial.Middle.TextLabel.Text, dial.Ring.Whole.Visible
		end
		local rest, text, full = face("Special")
		equal(text, "", "a special that is ready shows no number")
		equal(full, true, "and a full ring")
		State.set("Cooldowns", { Special = { start = E.env.os.clock(), length = 8 } })
		E.run(1.1)
		_, text, full = face("Special")
		equal(text, "7", "a cooldown counts down in seconds")
		equal(full, false, "and the ring fills up")
		E.run(7.2)
		_, text, full = face("Special")
		check(text == "" and full, "then the button is ready again")

		local spear = area.Special.Face.Dial.Ring.Whole.UIStroke.Color
		State.set("Weapon", "BattleAxe")
		check(area.Special.Face.Dial.Ring.Whole.UIStroke.Color ~= spear, "the special button takes the colour of the weapon")

		local swings = {}
		local listening = Intents.Light:Connect(function(angle)
			table.insert(swings, angle)
		end)
		local at = E.rect(area.Attack)
		local before = at.w
		local finger = E.touch(at.x + at.w / 2, at.y + at.h / 2)
		check((face("Attack")) ~= rest, "a pressed button lights up")
		check(E.rect(area.Attack.Face).w < before * 0.95, "and gives way")
		equal(area.Attack.Face.Arrow.Visible, false, "no direction yet")
		finger.move(at.x + at.w / 2 - 60, at.y + at.h / 2)
		equal(area.Attack.Face.Arrow.Visible, true, "a dragged attack shows its direction")
		finger.lift()
		equal(#swings, 1, "letting go swings once")
		E.run(0.5)
		check((face("Attack")) == rest, "and the button rests again")
		listening:Disconnect()

		-- as large as the setting goes, on the smallest phone
		E.setView(568, 320, { touch = true })
		local settings = State.get("Settings")
		local large = table.clone(settings)
		large.TouchScale = 1.5
		State.set("Settings", large)
		E.receive("Scoreboard", Samples.rows(8))
		E.addFighter(1, "Rowan", V3.new(0, 3, 0), { Weapon = "BattleAxe" }, 100)
		E.run(2)
		E.receive("CombatFx", { k = "GuardBreak", id = 1, pos = V3.new(0, 4, 0) })
		E.run(0.4)
		local function apart(a, b)
			return a.x + a.w <= b.x or b.x + b.w <= a.x or a.y + a.h <= b.y or b.y + b.h <= a.y
		end
		local news = find("Callout")
		check(news ~= nil and apart(E.rect(news), E.rect(area.Special)), "large buttons leave the callout alone")
		check(apart(E.rect(gui.Hud:FindFirstChild("Board", true)), E.rect(area.Block)), "and the standings")
		State.set("Settings", settings)

		E.key("M")
		equal(gui.TouchControls.Enabled, false, "a menu takes the buttons away")
		E.key("M")
		equal(gui.TouchControls.Enabled, true, "and gives them back")
		State.set("Fighting", false)
		for _, model in E.service("Workspace").Fighters:GetChildren() do
			model:Destroy()
		end
		match("Intermission", 20, false, 91)
	end
	do -- moving the touch buttons about hides the menus; the match has the last word
		E.setView(568, 320, { touch = true })
		State.set("Device", "Touch")
		E.run(0.4)
		local editing = {}
		State.on("EditingTouch", function(on)
			table.insert(editing, tostring(on))
		end)
		local Settings = E.require(E.client.UI.Settings)
		local controls = gui.TouchControls
		Router.push("Settings")
		Settings.editTouch()
		E.run(0.3)
		check(find("Settings") == nil, "editing hides the settings")
		equal(State.get("MenuOpen"), false, "the touch buttons are live while they are moved")
		equal(controls.Enabled, true, "and can be seen")
		for _, screen in gui:GetChildren() do
			if screen.ClassName == "ScreenGui" and screen ~= controls then
				check(screen.DisplayOrder < controls.DisplayOrder, `{screen.Name} would cover the buttons while they are moved`)
			end
		end
		inspect("editing the touch buttons", true)
		local bar = E.rect(find("Bar"))
		check(bar.x >= 164 or bar.y >= 58, "the bar lies under Roblox's own buttons")

		local jump = controls.Area.Jump
		local at = E.rect(jump)
		local x, y = at.x + at.w / 2, at.y + at.h / 2
		local jumps = 0
		local listening = Intents.Jump:Connect(function()
			jumps += 1
		end)
		local finger = E.touch(x, y)
		finger.move(x - 200, y - 30) -- past the button for the hook, where there is room
		finger.lift()
		listening:Disconnect()
		equal(jumps, 0, "a button that is moved does nothing else")
		check(State.setting("TouchLayout").Jump ~= nil, "its new place is kept")
		check(math.abs(E.rect(jump).x - (at.x - 200)) < 2, "it stays where it was put")
		E.press(find("Reset"))
		equal(next(State.setting("TouchLayout")), nil, "Reset forgets the places")
		check(math.abs(E.rect(jump).x - at.x) < 1, "and puts the button back")

		local saved = #sent("SaveSettings")
		E.press(find("Done"))
		check(#sent("SaveSettings") > saved, "Done saves")
		check(find("Settings") ~= nil, "and returns to the settings")
		equal(State.get("MenuOpen"), true, "with the mouse free again")
		equal(find("Bar"), nil, "the bar is gone")
		equal(controls.Enabled, false, "and the buttons are out of the way")
		check(controls.DisplayOrder < gui.Hud.DisplayOrder, "they lie below the match display again")
		Settings.editTouch()
		E.run(0.3)
		match("WeaponSelect", 20, true, 91)
		equal(State.get("EditingTouch"), false, "the weapon choice ends the editing")
		equal(Router.top(), "WeaponSelect", "and is on top")
		equal(table.concat(editing, " "), "true false true false", "the buttons are told")
		match("Intermission", 20, false, 92)
	end
	do -- icons in a list must not stick out of it
		E.setView(568, 320, { touch = true })
		State.set("Device", "Touch")
		E.run(0.5)
		Router.push("Cosmetics")
		E.run(0.5)
		local grid = find("Grid")
		for _, y in { 0, 37, 80, 400 } do
			grid.CanvasPosition = E.roblox.Vector2.new(0, y)
			E.solve()
			E.run(0.3)
			E.solve()
			local box = E.rect(grid)
			local seen = 0
			for _, item in grid:GetDescendants() do
				local kind = item:GetAttribute("Turned")
				local drawn = if kind == "Inside" then item:FindFirstChildWhichIsA("GuiObject") elseif kind == "Self" then item else nil
				if drawn and E.shown(drawn) then
					local at = E.rect(item)
					seen += 1
					check(at.y >= box.y - 3 and at.y + at.h <= box.y + box.h + 3, `scrolled to {y}: an icon sticks out of the list`)
				end
			end
			check(seen > 0, `scrolled to {y}: icons are still shown`)
		end
		Router.back()
	end
	do -- a gamepad always has something selected
		E.setView(1280, 720)
		State.set("Device", "Gamepad")
		E.run(0.5)
		local guiService = E.service("GuiService")
		check(guiService.SelectedObject ~= nil, "the menu selects something for a gamepad")
		Router.push("Settings")
		E.run(0.5)
		local selected = guiService.SelectedObject
		check(selected ~= nil and selected:IsDescendantOf(find("Settings")), "so does a page")
		E.key("ButtonB")
		equal(Router.top(), "Home", "B goes back")
		State.set("Device", "Keyboard")
		E.run(0.2)
		check(guiService.SelectedObject == nil, "no selection frame for the mouse")
	end
	do -- the clock of a match speaks up, once for each thing
		match("WeaponSelect", 20, true, 94)
		E.press(find("Confirm"))
		match("Countdown", 1, true, 94)
		E.receive("Scoreboard", Samples.rows(4))
		match("Active", 64, true, 94)
		State.set("Fighting", true)
		E.run(2)
		local function said(): boolean
			local banner = find("Banner")
			return banner ~= nil and banner:FindFirstChild("Text") ~= nil and banner.Text.Text == "1 MINUTE LEFT"
		end
		check(not said(), "nothing is said before its time")
		E.run(2)
		check(said(), "one minute left")
		E.run(50)
		local function ticks(): number
			local n = 0
			for _, name in E.sounds do
				n += if name == "CountdownTick" then 1 else 0
			end
			return n
		end
		local before = ticks()
		match("Active", 30, true, 94) -- the end has moved
		E.run(20)
		check(ticks() == before, `no ticks for a clock that was replaced: {ticks() - before}`)
		E.run(9.8)
		check(ticks() == before + 5, `five ticks at the end: {ticks() - before}`)
		State.set("Fighting", false)
		match("Results", 5, false, 94)
	end
	do -- joining a match that is already running
		match("Active", 200, true, 95)
		equal(Router.top(), "WeaponSelect", "a late joiner chooses a weapon first")
		E.press(find("Confirm"))
		equal(Router.top(), nil, "and then waits in the arena")
		match("Active", 190, false, 95)
		equal(Router.top(), "Home", "leaving goes home")
	end
end

if part == "details" then
	detailed()
else
	for _, size in SIZES do
		if `{size[1]}x{size[2]}` == part then
			local touch = size[1] <= 1024 and size[1] ~= 965
			playThrough(size, touch)
			lesson(size, touch)
		end
	end
end
for _, problem in E.errors do
	check(false, `script error {problem}`)
end
for _, warning in E.warnings do
	check(false, `warning {warning}`)
end

finish()
