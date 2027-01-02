--[[ lune run tests/systems
	The rules of the match, saving, progression and the arena, without Roblox: scoring, ties, the mastery curve, challenges, the
	economy, saved data in every state it could be in, moving platforms and launch pads.
]]
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local passed, failed = 0, 0
local function check(name, ok, info)
	if ok then
		passed += 1
	else
		failed += 1
		print(`  FAIL {name}{if info ~= nil then `  ({tostring(info)})` else ""}`)
	end
end
local function section(name)
	print(name)
end
local function near(a, b, by)
	return math.abs(a - b) <= (by or 1e-6)
end

-- Modules -----------------------------------------------------------------------------------------------------------
-- `script.Parent.Util.X` becomes a path; requiring it loads the source from disk, once
local loaded = {}
local function node(path)
	return setmetatable({ path = path }, {
		__index = function(_, name)
			if name == "Parent" then
				return node((path:gsub("/[^/]+$", "")))
			end
			return node(`{path}/{name}`)
		end,
	})
end
local environment = { typeof = typeof }
for _, name in { "Vector3", "CFrame", "Color3", "Enum" } do
	environment[name] = roblox[name]
end
local function load(at)
	local path = rawget(at, "path")
	if loaded[path] == nil then
		if fs.isFile(`{path}.json`) then
			loaded[path] = serde.decode("json", fs.readFile(`{path}.json`))
		else
			local own = table.clone(environment)
			own.script, own.require = node(path), load
			loaded[path] = luau.load(luau.compile(fs.readFile(`{path}.luau`)), { debugName = path, environment = own })()
		end
	end
	return loaded[path]
end
local function shared(name)
	return load(node(`src/shared/{name}`))
end

local GameConfig = shared("GameConfig")
local WeaponConfig = shared("WeaponConfig")
local ArenaConfig = shared("ArenaConfig")
local Progression = shared("ProgressionConfig")
local Monetization = shared("MonetizationConfig")
local ArenaMotion = shared("Util/ArenaMotion")
local ScoreRules = shared("Util/ScoreRules")
local ProgressionRules = shared("Util/ProgressionRules")
local ProfileSchema = shared("Util/ProfileSchema")
local Vector3 = roblox.Vector3
local Score = GameConfig.Score

-- Scoring -------------------------------------------------------------------------------------------------------------
section("Scoring")
local A, B, C, D = 1, 2, 3, -4
local function newBoard()
	local board = ScoreRules.board()
	for _, id in { A, B, C, D } do
		ScoreRules.join(board, { id = id, name = `F{id}`, isBot = id < 0, weapon = "Spear" }, 0)
	end
	return board
end
local function out(board, killer, victim, at, extra)
	extra = extra or {}
	return ScoreRules.eliminate(
		board,
		{ killer = killer, victim = victim, assists = extra.assists or {}, ringOut = extra.ringOut == true },
		at,
		Score
	)
end
do
	local board = newBoard()
	local first = out(board, A, B, 10)
	check("an elimination pays", board.rows[A].score == Score.Elimination and first.points == Score.Elimination)
	check("the first one is marked", first.first == true)
	check("the victim is counted", board.rows[B].deaths == 1)
	local second = out(board, A, C, 20, { ringOut = true, assists = { D, D, A, C, 99 } })
	check("a ring-out pays its own amount", second.points == Score.RingOut and board.rows[A].ringOuts == 1)
	check("only one is the first", second.first == false)
	check("an assist pays once, and never the killer or the victim", board.rows[D].score == Score.Assist and board.rows[D].assists == 1)
	check("nobody else gained from the assist", board.rows[C].score == 0 and board.rows[A].assists == 0)

	board = newBoard()
	out(board, nil, B, 10)
	check("falling off alone costs a death and pays nobody", board.rows[B].deaths == 1 and board.rows[A].score == 0)
	out(board, B, B, 20)
	check("nobody gets a point for themselves", board.rows[B].score == 0 and board.rows[B].deaths == 2)
	check("an unknown victim is ignored", out(board, A, 1234, 30) == nil)
	check(
		"the same elimination twice counts once",
		out(board, A, C, 40) ~= nil and out(board, A, C, 40.1) == nil and board.rows[C].deaths == 1
	)
end
do
	local board = newBoard()
	local window = Score.MultiKillWindow
	out(board, A, B, 10)
	local double = out(board, A, C, 10 + window)
	check("two within the window are a double", double.multi == 2 and double.points == Score.Elimination + Score.MultiKill)
	local triple = out(board, A, D, 10 + 2 * window)
	check("the third extends it, and completes a streak", triple.multi == 3 and triple.bonus and triple.streak == 3)
	check("bonuses add up", triple.points == Score.Elimination + Score.MultiKill + Score.Streak)
	ScoreRules.back(board, B)
	local late = out(board, A, B, 11 + 3 * window)
	check("after the window it starts again", late.multi == 1 and late.points == Score.Elimination)
	check("chains are counted", board.rows[A].multiKills == 1 and board.rows[A].streaks == 1)
	local ended = out(board, B, A, 200)
	check("a streak that ends is reported", ended.ended == 4 and board.rows[A].streak == 0 and board.rows[A].bestStreak == 4)
end
do
	local board = newBoard()
	local bonuses = 0
	for i = 1, Score.StreakLength * 3 do
		ScoreRules.back(board, B)
		bonuses += if out(board, A, B, i * 100).bonus then 1 else 0
	end
	check("a streak pays every few eliminations", bonuses == 3, bonuses)
end
do
	-- A and C take each other out at the same moment, A one short of a streak. The order in which the server hears must not matter.
	local function trade(aFirst)
		local board = newBoard()
		for i = 1, Score.StreakLength - 1 do
			ScoreRules.back(board, B)
			out(board, A, B, i * 100)
		end
		if aFirst then
			out(board, A, C, 1000)
			out(board, C, A, 1000)
		else
			out(board, C, A, 1000)
			out(board, A, C, 1000)
		end
		local a, c = board.rows[A], board.rows[C]
		return `{a.score} {a.streak} {a.deaths} {a.bestStreak} / {c.score} {c.streak} {c.deaths} {c.bestStreak}`
	end
	check("a trade counts for both, whoever is first", trade(true) == trade(false), `{trade(true)} | {trade(false)}`)
	local board = newBoard()
	out(board, C, A, 1000)
	local posthumous = out(board, A, C, 1003)
	check("a late hit still scores, but starts no streak", posthumous.points == Score.Elimination and board.rows[A].streak == 0)
end
do
	local board = newBoard()
	out(board, A, C, 10)
	out(board, B, D, 5)
	local function best()
		return ScoreRules.ranked(board)[1].id
	end
	check("a tie goes to whoever got there first", best() == B)
	out(board, nil, B, 50)
	check("but fewer deaths come before that", best() == A)
	out(board, B, D, 60)
	check("and points before everything", best() == B)
	local fresh = newBoard()
	local ids = {}
	for _, row in ScoreRules.ranked(fresh) do
		table.insert(ids, row.id)
	end
	check("complete ties have a fixed order", table.concat(ids, " ") == "-4 1 2 3", table.concat(ids, " "))
end
do
	local board = newBoard()
	out(board, A, B, 10)
	ScoreRules.leave(board, A)
	check("a leaver is off the table", #ScoreRules.ranked(board) == 3)
	check("points for a leaver are not lost to an error", out(board, A, C, 20).points == 0)
	ScoreRules.join(board, { id = A, name = "F1", isBot = false, weapon = "BattleAxe" }, 30)
	check("whoever comes back keeps the score", board.rows[A].score == Score.Elimination and board.rows[A].weapon == "BattleAxe")
	do
		local few = ScoreRules.board()
		for id = 1, 3 do
			check(`nobody is honoured among {id - 1}`, #ScoreRules.honours(few) == 0)
			ScoreRules.join(few, { id = id, name = `P{id}`, isBot = false, weapon = "Spear" }, 0)
		end
		check("nor for nothing", #ScoreRules.honours(few) == 0)
		few.rows[1].damage, few.rows[2].ringOuts, few.rows[2].bestStreak, few.rows[3].assists = 99, 2, 3, 9
		ScoreRules.hurt(few, 1, 50.6)
		ScoreRules.hurt(few, 3, 120)
		ScoreRules.hurt(few, 77, 500) -- somebody who is not here
		local words = {}
		for _, honour in ScoreRules.honours(few) do
			table.insert(words, `{honour.kind} {honour.name} {honour.value}`)
		end
		check("who did most", table.concat(words, ", ") == "Damage P1 150, RingOuts P2 2, Streak P2 3", table.concat(words, ", "))
	end
	local public = ScoreRules.public(board.rows[A])
	check("clients see no inner workings", public.reachedAt == nil and public.score == Score.Elimination)
end

-- Mastery --------------------------------------------------------------------------------------------------------------
section("Mastery")
do
	local Mastery = Progression.Mastery
	check("no experience is level 1", ProgressionRules.level(0) == 1)
	local rising, exact = true, true
	for level = 2, Mastery.MaxLevel do
		local at = ProgressionRules.xpAt(level)
		rising = rising and ProgressionRules.xpFor(level) > ProgressionRules.xpFor(level - 1)
		exact = exact and ProgressionRules.level(at) == level and ProgressionRules.level(at - 1) == level - 1
	end
	check("every level takes more than the one before", rising)
	check("levels begin exactly where they should", exact)
	check("it stops at the top", ProgressionRules.level(1e9) == Mastery.MaxLevel)
end

-- Rewards ----------------------------------------------------------------------------------------------------------------
section("Rewards")
local function match(changes)
	local played = {
		eliminations = 6,
		botEliminations = 3,
		assists = 3,
		score = 700,
		placement = 2,
		fighters = 6,
		share = 1,
		fought = true,
		finished = true,
	}
	for key, value in changes do
		played[key] = value
	end
	local currency, lines, xp = ProgressionRules.payout(played)
	local sum = 0
	for _, line in lines do
		sum += line.amount
	end
	check("the breakdown adds up", sum == currency, `{sum} {currency}`)
	return currency, xp
end
do
	local full = match({})
	local R = Progression.Rewards
	check("an ordinary match", full == 40 + 45 + 15 + R.Placement[2], full)
	check("bots are worth less", match({ botEliminations = 6 }) < full)
	check("the share cannot be made up", match({ share = 50 }) == full)
	local late = match({ share = 0.15, eliminations = 0, botEliminations = 0, assists = 0, score = 100, placement = 1 })
	check("dropping in for the last minute hardly pays", late <= 6, late)
	check(
		"standing around pays nothing",
		match({ eliminations = 0, botEliminations = 0, assists = 0, score = 0, fought = false, placement = 3 }) == 0
	)
	local quick = match({ share = 0.3, attended = 1, teamWon = true })
	check(
		"a team that wins early is paid for it",
		quick - match({ share = 0.3, attended = 1, teamWon = false }) == math.floor(R.TeamWin * 0.3 + 0.5)
	)
	check(
		"coming late to a short match is no win",
		match({ share = 0.12, attended = 0.4, teamWon = true }) == match({ share = 0.12, attended = 0.4, teamWon = false })
	)
	check(
		"nor is one that broke up at once",
		match({ share = 0.05, attended = 1, teamWon = true }) == match({ share = 0.05, attended = 1, teamWon = false })
	)
	check("last place is not a placing", match({ placement = 2, fighters = 2 }) == full - R.Placement[2])
	check("walking out costs", match({ finished = false }) < full / 2 and match({ finished = false }) > 0)
	local _, xp = match({ finished = false, eliminations = 0, botEliminations = 0, assists = 0 })
	check("walking out at once pays nothing", xp == 0)
	local _, winner = match({ placement = 1 })
	local _, second = match({})
	check("winning gives experience", winner - second == Progression.Mastery.XpPerWin)
end

-- Challenges ----------------------------------------------------------------------------------------------------------------
section("Challenges")
do
	check("there are enough", #Progression.Challenges >= 12, #Progression.Challenges)
	local ids, stats = {}, {}
	for _, name in { "matches", "wins", "topThree", "eliminations", "ringOuts", "assists", "damage", "streaks", "multiKills" } do
		stats[name] = true
	end
	for _, weapon in WeaponConfig.Order do
		stats[weapon] = true
	end
	for _, challenge in Progression.Challenges do
		check(`{challenge.id} is unique and can be counted`, not ids[challenge.id] and stats[challenge.stat] and challenge.goal > 0)
		ids[challenge.id] = true
	end
	local seen, repeats, wrong = {}, 0, 0
	local yesterday = {}
	for day = 20000, 20364 do
		local today = {}
		local set = ProgressionRules.daily(day)
		wrong += if #set == 3 then 0 else 1
		for i, challenge in set do
			wrong += if challenge.group == i and challenge.id == ProgressionRules.daily(day)[i].id then 0 else 1
			seen[challenge.id] = (seen[challenge.id] or 0) + 1
			today[challenge.id] = true
			repeats += if yesterday[challenge.id] then 1 else 0
		end
		yesterday = today
	end
	check("three a day, one of each kind, the same for everybody", wrong == 0, wrong)
	check("never the same one two days running", repeats == 0, repeats)
	local least, most = math.huge, 0
	for _, challenge in Progression.Challenges do
		least, most = math.min(least, seen[challenge.id] or 0), math.max(most, seen[challenge.id] or 0)
	end
	check("all of them come up through a year", least >= 40 and most <= 100, `{least} to {most}`)

	local profile = ProfileSchema.clean(nil)
	check("a new day starts afresh", ProgressionRules.rollDay(profile, 20000) and profile.challenges.day == 20000)
	local tally, reward = {}, 0
	for _, challenge in ProgressionRules.daily(20000) do
		tally[challenge.stat] = challenge.goal / 2
		reward += challenge.reward
	end
	check("half way finishes nothing", #ProgressionRules.advance(profile, tally) == 0 and profile.currency == 0)
	check("the second half finishes all three", #ProgressionRules.advance(profile, tally) == 3 and profile.currency == reward)
	check("they pay once", #ProgressionRules.advance(profile, tally) == 0 and profile.currency == reward)
	profile = ProfileSchema.clean(ProfileSchema.stored(profile))
	check("also after saving and loading", #ProgressionRules.advance(profile, tally) == 0 and profile.currency == reward)
	check("the same day changes nothing", not ProgressionRules.rollDay(profile, 20000) and profile.challenges.day == 20000)
	check("a server whose clock is a day behind does not reset them", not ProgressionRules.rollDay(profile, 19999))
	check("tomorrow they are new", ProgressionRules.rollDay(profile, 20001) and next(profile.challenges.paid) == nil)
	profile.challenges.day = 999999
	check("a nonsense date heals", ProgressionRules.rollDay(profile, 20001) and profile.challenges.day == 20001)
	check("the owner sees three", #ProgressionRules.challengeView(profile) == 3)
end

-- Cosmetics and economy -----------------------------------------------------------------------------------------------------
section("Cosmetics and economy")
local perMatch, xpPerMatch
do
	local materials = {}
	for _, item in roblox.Enum.Material:GetEnumItems() do
		materials[item.Name] = true
	end
	local count, skins, slots, total = {}, {}, {}, 0
	for _, slot in Progression.Slots do
		slots[slot] = true
	end
	local cheapestSkin, byPrice, byMastery = math.huge, 0, 0
	for id, cosmetic in Progression.Cosmetics do
		check(`{id} is filed under its own id`, cosmetic.id == id and #id <= 40)
		check(`{id} fits a slot`, slots[Progression.slotOf(cosmetic)])
		check(`{id} has one way to get it`, (cosmetic.price ~= nil) ~= (cosmetic.mastery ~= nil))
		check(`{id} has words`, #cosmetic.name > 0 and #cosmetic.name <= 24 and #cosmetic.description > 0)
		if cosmetic.mastery then
			byMastery += 1
			check(
				`{id} can be reached`,
				WeaponConfig.Weapons[cosmetic.mastery.weapon] and cosmetic.mastery.level <= Progression.Mastery.MaxLevel
			)
		else
			byPrice += 1
			total += cosmetic.price
		end
		count[cosmetic.kind] = (count[cosmetic.kind] or 0) + 1
		if cosmetic.kind == "Skin" then
			skins[cosmetic.weapon] = (skins[cosmetic.weapon] or 0) + 1
			cheapestSkin = math.min(cheapestSkin, cosmetic.price or math.huge)
			for _, name in { "Blade", "Edge", "Guard", "Grip", "Gem" } do
				local look = cosmetic.parts[name]
				check(`{id}.{name} has a real material`, look and look.color and materials[look.material], look and look.material)
			end
		elseif cosmetic.kind == "Trail" or cosmetic.kind == "ElimEffect" then
			check(`{id} has colours`, #cosmetic.colors >= 2)
		end
	end
	for _, weapon in WeaponConfig.Order do
		check(`{weapon} has skins`, (skins[weapon] or 0) >= 4)
	end
	check("the catalogue", count.Trail == 8 and count.ElimEffect == 6 and count.Title == 10 and count.Inspect == 4 and count.Badge >= 1)
	check("some to buy, some to earn", byPrice >= 20 and byMastery >= 12, `{byPrice} {byMastery}`)
	check("the order lists everything", #Progression.CosmeticOrder == byPrice + byMastery)

	-- the lines at the top of ProgressionConfig
	local M = GameConfig.Match
	local matchesPerHour = 3600 / (M.Duration + M.Intermission + M.WeaponSelect + M.Countdown + M.Ending + M.Results)
	local sum, xpSum, places = 0, 0, 6
	for placement = 1, places do
		local currency, _, xp = ProgressionRules.payout({
			eliminations = 6,
			botEliminations = 3,
			assists = 3,
			score = 700,
			placement = placement,
			fighters = places,
			share = 1,
			fought = true,
			finished = true,
		})
		sum += currency
		xpSum += xp
	end
	perMatch, xpPerMatch = sum / places, xpSum / places
	local best = {}
	for _, challenge in Progression.Challenges do
		best[challenge.group] = math.max(best[challenge.group] or 0, challenge.reward)
	end
	local toTop = ProgressionRules.xpAt(Progression.Mastery.MaxLevel) / xpPerMatch
	print(
		string.format("  a match pays %.0f Shards, %.1f matches an hour, %.0f an hour", perMatch, matchesPerHour, perMatch * matchesPerHour)
	)
	print(string.format("  challenges pay up to %d a day; the shop holds %d", best[1] + best[2] + best[3], total))
	print(
		string.format(
			"  first skin after %.1f matches, all of it after %.1f hours",
			cheapestSkin / perMatch,
			total / (perMatch * matchesPerHour)
		)
	)
	print(
		string.format(
			"  level 5 after %.1f matches, 10 after %.1f, 20 after %.1f (%.1f hours)",
			ProgressionRules.xpAt(5) / xpPerMatch,
			ProgressionRules.xpAt(10) / xpPerMatch,
			toTop,
			toTop / matchesPerHour
		)
	)
	check("an hour's pay is what the comment says", near(perMatch * matchesPerHour, 1300, 80), perMatch * matchesPerHour)
	check("so is a match's", near(perMatch, 125, 5), perMatch)
	check("so are the challenges", best[1] + best[2] + best[3] == 280, best[1] + best[2] + best[3])
	check("the first skin takes about 3 matches", math.ceil(cheapestSkin / perMatch) == 3, cheapestSkin / perMatch)
	check("everything takes about 25 hours", near(total / (perMatch * matchesPerHour), 25, 2), total / (perMatch * matchesPerHour))
	check("mastery level 5 takes 4 matches", math.ceil(ProgressionRules.xpAt(5) / xpPerMatch) == 4, ProgressionRules.xpAt(5) / xpPerMatch)
	check("level 10 about 12", near(ProgressionRules.xpAt(10) / xpPerMatch, 12, 1), ProgressionRules.xpAt(10) / xpPerMatch)
	check("level 20 about 80, 8 hours", near(toTop, 80, 6) and near(toTop / matchesPerHour, 8, 0.7), toTop)
end
do
	local profile = ProfileSchema.clean(nil)
	local id, dear = "SkinDriftwood", "SkinDeepCurrent"
	check("no money, no skin", not ProgressionRules.buy(profile, id) and not profile.owned[id])
	ProgressionRules.earn(profile, 400)
	check("a purchase", ProgressionRules.buy(profile, id) and profile.owned[id] and profile.currency == 50)
	check("not twice", not ProgressionRules.buy(profile, id) and profile.currency == 50)
	check(
		"nor something that is not for sale",
		not ProgressionRules.buy(profile, "SkinJadeReed") and not ProgressionRules.buy(profile, "Nonsense")
	)
	check("wearing it", ProgressionRules.equip(profile, id, true) and ProgressionRules.worn(profile, "Skin:Spear") == id)
	check("not something unowned", not ProgressionRules.equip(profile, dear, true) and ProgressionRules.worn(profile, "Skin:Spear") == id)
	check("taking it off", ProgressionRules.equip(profile, id, false) and ProgressionRules.worn(profile, "Skin:Spear") == nil)
	profile.equipped["Skin:Spear"] = dear
	check("a forged save wears nothing it does not own", ProgressionRules.worn(profile, "Skin:Spear") == nil)
	profile.equipped.Trail = id
	check("nor anything in the wrong place", ProgressionRules.worn(profile, "Trail") == nil)
	profile.mastery.Spear.xp = ProgressionRules.xpAt(12)
	local new = {}
	for _, cosmetic in ProgressionRules.unlock(profile) do
		new[cosmetic.id] = true
	end
	check("mastery unlocks what it should", new.SkinJadeReed and new.BadgePoint and new.ElimLightning and not new.SkinSunpiercer)
	check("and only once", #ProgressionRules.unlock(profile) == 0)
	ProgressionRules.earn(profile, -1e12)
	check("currency never goes below zero", profile.currency == 0)
end
do
	check("nothing is for sale by default", Monetization.Enabled == false)
	local keys = {}
	for _, list in { Monetization.GamePasses, Monetization.Products } do
		for _, item in list do
			local real = item.id == 0 and not keys[item.key]
			keys[item.key] = true
			for _, id in item.grants do
				real = real and Progression.Cosmetics[id] ~= nil
			end
			check(`{item.key} is a placeholder that grants real cosmetics`, real)
		end
	end
end

-- Saved data ------------------------------------------------------------------------------------------------------------------
section("Saved data")
do
	local function sound(profile)
		local ok = profile.version == ProfileSchema.VERSION and profile.currency == profile.currency and profile.currency >= 0
		ok = ok and profile.currency % 1 == 0 and typeof(profile.challenges.day) == "number" and typeof(profile.receipts) == "table"
		for _, stat in ProfileSchema.Stats do
			local value = profile.stats[stat]
			ok = ok and typeof(value) == "number" and value == value and value >= 0 and value % 1 == 0 and value < math.huge
		end
		for _, weapon in WeaponConfig.Order do
			ok = ok and typeof(profile.mastery[weapon].xp) == "number" and profile.mastery[weapon].xp >= 0
		end
		-- everything must survive being written as JSON
		return ok and pcall(serde.encode, "json", ProfileSchema.stored(profile))
	end
	local a, b = ProfileSchema.clean(nil), ProfileSchema.clean(nil)
	a.owned.X, a.stats.wins, a.settings.InvertY = true, 5, true
	check("new players share nothing", b.owned.X == nil and b.stats.wins == 0 and b.settings.InvertY == nil)
	check("a new profile is sound", sound(b))

	local nan, inf = 0 / 0, math.huge
	local hostile = {
		{},
		{ version = 1, currency = nan, owned = "all", equipped = 7, mastery = { "Spear" }, stats = { wins = "many" }, receipts = 5 },
		{
			version = 1,
			currency = -50,
			stats = { wins = -1, damage = inf, playTime = nan },
			mastery = { Spear = { xp = inf }, Sword = { xp = 5 } },
		},
		{
			version = 1,
			currency = 1e300,
			owned = { [1] = true, [("x"):rep(500)] = true, Good = 1 },
			challenges = { day = "today", paid = { true } },
		},
		{
			version = 1,
			currency = 12.7,
			settings = { nested = { deeply = {} } },
			lastWeapon = "Banana",
			receipts = { 1, {}, "ok", ("r"):rep(900) },
		},
		{ version = 1, challenges = { day = -4, progress = { Eliminate12 = 1e9, Unknown = 4 } }, equipped = { Trail = {}, Hat = "x" } },
	}
	for i, raw in hostile do
		local profile = ProfileSchema.clean(raw)
		check(`damaged data {i} becomes a sound profile`, sound(profile))
	end
	local five = ProfileSchema.clean(hostile[5])
	check("parts of amounts are cut off", five.currency == 12)
	check("unknown weapons and settings are dropped", five.lastWeapon == nil and next(five.settings) == nil)
	check("only real receipts stay", #five.receipts == 1 and five.receipts[1] == "ok")
	check("made-up weapons are dropped", ProfileSchema.clean(hostile[3]).mastery.Sword == nil)
	check("progress stops at the goal", ProfileSchema.clean(hostile[6]).challenges.progress.Eliminate12 == 12)
	check("impossible ids are not owned", next(ProfileSchema.clean(hostile[4]).owned) == nil)

	-- a good save comes back exactly as it was
	local good = ProfileSchema.clean(nil)
	good.currency, good.lastWeapon = 1234, "Spear"
	good.owned.SkinDriftwood, good.owned.OnceSoldNowGone = true, true
	good.equipped["Skin:Spear"] = "SkinDriftwood"
	good.mastery.Spear.xp, good.stats.playTime = 777, 98765
	good.settings = { Sensitivity = 1.5, SwingMode = "Movement", TouchLayout = { Dash = { 0.25, -0.5 } } }
	good.receipts = { "a", "b" }
	local text = serde.encode("json", ProfileSchema.stored(good))
	local status, back = ProfileSchema.read(serde.decode("json", text))
	check("saving and loading changes nothing", status == "ok" and serde.encode("json", ProfileSchema.stored(back)) ~= nil)
	check("money, weapon and experience", back.currency == 1234 and back.lastWeapon == "Spear" and back.mastery.Spear.xp == 777)
	check("things no longer in the shop stay owned", back.owned.OnceSoldNowGone == true and back.equipped["Skin:Spear"] == "SkinDriftwood")
	check(
		"settings",
		back.settings.Sensitivity == 1.5 and back.settings.SwingMode == "Movement" and back.settings.TouchLayout.Dash[2] == -0.5
	)
	check("receipts", table.concat(back.receipts, "") == "ab" and back.stats.playTime == 98765)
	check("whether it is being saved is not saved", ProfileSchema.stored(good).saving == nil and back.saving == false)
	local many = {}
	for i = 1, ProfileSchema.MAX_RECEIPTS + 20 do
		many[i] = `r{i}`
	end
	local kept = ProfileSchema.clean({ receipts = many }).receipts
	check("the newest receipts are kept", #kept == ProfileSchema.MAX_RECEIPTS and kept[#kept] == many[#many])
	local crowd = {}
	for i = 1, 5000 do
		crowd[`id{i}`] = true
	end
	local owned = 0
	for _ in ProfileSchema.clean({ owned = crowd }).owned do
		owned += 1
	end
	check("a save cannot grow without end", owned == 500, owned)

	check("no save is a new player", ProfileSchema.read(nil) == "ok")
	for _, raw in { "text", 5, true, {}, { version = "1" }, { version = 0 }, { version = 1.5 }, { version = nan } } do
		local state, profile = ProfileSchema.read(raw)
		check("what is not a save is left alone", state == "corrupt" and profile == nil)
	end
	local state, profile = ProfileSchema.read({ version = ProfileSchema.VERSION + 1, currency = 5 })
	check("a save from a newer game is left alone", state == "newer" and profile == nil)

	-- upgrades
	local steps = {
		[1] = function(data)
			data.currency = data.coins
			data.coins = nil
			return data
		end,
		[2] = function(data)
			data.currency *= 10
			return data
		end,
	}
	local old = { version = 1, coins = 7 }
	local result, upgraded = ProfileSchema.read(old, steps, 3)
	check("upgrades run in order", result == "ok" and upgraded.currency == 70, upgraded and upgraded.currency)
	check("from the middle too", select(2, ProfileSchema.read({ version = 2, currency = 7 }, steps, 3)).currency == 70)
	check("a missing step saves nothing", ProfileSchema.read({ version = 1 }, { [2] = steps[2] }, 3) == "corrupt")
	check("a failing step saves nothing", ProfileSchema.read({ version = 1 }, {
		function()
			error("boom")
		end,
	}, 2) == "corrupt")
	check("the real upgrades reach the current version", ProfileSchema.read({ version = 1 }) == "ok")
end
do
	local given = {
		Sensitivity = 2,
		TouchSensitivity = 0 / 0,
		FieldOfView = 5000,
		CameraShake = "lots",
		MasterVolume = 1.0004,
		InvertY = 1,
		DamageNumbers = false,
		SwingMode = "Telepathy",
		IsAdmin = true,
		TouchLayout = { Dash = { 0.1, 0.2 }, Jump = { 5, 0 }, Block = "left", [4] = { 0, 0 }, [("n"):rep(60)] = { 0, 0 } },
	}
	local settings = ProfileSchema.settings(given)
	check("good settings pass", settings.Sensitivity == 2 and settings.DamageNumbers == false and settings.MasterVolume == 1)
	check("bad ones do not", settings.TouchSensitivity == nil and settings.FieldOfView == nil and settings.CameraShake == nil)
	check("nor wrong kinds, words or names", settings.InvertY == nil and settings.SwingMode == nil and settings.IsAdmin == nil)
	local names = {}
	for name in settings.TouchLayout do
		table.insert(names, name)
	end
	check("a layout keeps its good entries", #names == 1 and names[1] == "Dash")
	local keys = ProfileSchema.settings({ Keys = { Dash = "V", Jump = 5, [3] = "X", Slide = ("n"):rep(60) } }).Keys
	check("keys keep their good entries", keys.Dash == "V" and keys.Jump == nil and keys[3] == nil and keys.Slide == nil)
	check("anything can be sent", next(ProfileSchema.settings("x")) == nil and next(ProfileSchema.settings({ 1, 2, 3 })) == nil)

	-- the list on the client, read as text because it cannot be required here
	local source = fs.readFile("src/client/State.luau"):match("DefaultSettings = (%b{})")
	local defaults = luau.load(`return {source}`, { debugName = "DefaultSettings" })()
	local accepted = ProfileSchema.settings(defaults)
	for name in defaults do
		check(`{name} in State.luau is known to the server, and its default acceptable`, accepted[name] ~= nil)
	end
	for name in ProfileSchema.Settings do
		check(`{name} exists in State.luau`, defaults[name] ~= nil)
	end
end

for _, name in { "Main", "Duel", "DuelCity", "DuelPark", "Flags" } do
	local file = if name == "Flags" then "Main" else name
	local Layout = serde.decode("json", fs.readFile(`src/shared/Layouts/{file}.json`))
	if name == "Flags" then -- the big arena as it is in capture the flag
		local extra = Layout.flagIslands
		for kind, places in extra do
			if typeof(places) == "table" and Layout[kind] then
				local all = {}
				for _, place in Layout[kind] do
					if not table.find(extra.without[kind] or {}, place.name) then
						table.insert(all, place)
					end
				end
				Layout[kind] = table.move(places, 1, #places, #all + 1, all)
			end
		end
	end
	print(`-- {name}`)
	-- Moving platforms ---------------------------------------------------------------------------------------------------------------
	section("Moving platforms")
	for _, place in Layout.movers do
		local mover = ArenaMotion.mover(place)
		local start = 1.8e9 -- server times look like this
		local worst, jump, reach, fastest = 0, 0, math.huge, 0
		local h = 1e-3
		local last = ArenaMotion.sample(mover, start)
		for i = 1, 2000 do
			local t = start + i * mover.period / 1000
			local position, velocity = ArenaMotion.sample(mover, t)
			local measured = (ArenaMotion.sample(mover, t + h) - ArenaMotion.sample(mover, t - h)) / (2 * h)
			worst = math.max(worst, (measured - velocity).Magnitude)
			jump = math.max(jump, (position - last).Magnitude)
			fastest = math.max(fastest, velocity.Magnitude)
			reach = math.min(reach, (position - mover.to).Magnitude)
			last = position
		end
		check(`{place.name}: the velocity is the change of position`, worst < 0.05, worst)
		check(`{place.name}: it never jumps`, jump <= fastest * mover.period / 1000 + 0.01, jump)
		check(`{place.name}: it reaches the far end`, reach < 0.05, reach)
		local a, b = ArenaMotion.sample(mover, start), ArenaMotion.sample(mover, start + mover.period * 7)
		check(`{place.name}: it repeats`, (a - b).Magnitude < 1e-3)
		check(`{place.name}: people can stand on it`, fastest < 25, fastest)
	end

	-- Launch pads ------------------------------------------------------------------------------------------------------------------------
	section("Launch pads")
	do
		local normal = 130
		local low
		for _, event in ArenaConfig.Events.List do
			if event.id == "LowGravity" then
				low = normal * event.values.gravity
			end
		end
		local targets = {}
		for _, high in Layout.elevated do
			targets[high.name] = high
		end
		local BODY = 3 -- the middle of a body above the ground it stands on

		-- flies in small steps, the way physics does, and says where the feet are when they come down to the platform's height
		local function fly(from, velocity, gravity, changeIn, nextGravity, target)
			local position, time, step = from, 0, 1 / 240
			local top, lip = target.position[2] + BODY, nil
			while time < 6 do
				local g = if changeIn and time >= changeIn then nextGravity else gravity
				local before = position
				velocity -= Vector3.new(0, g * step, 0)
				position += velocity * step
				time += step
				local out = Vector3.new(position.X - target.position[1], 0, position.Z - target.position[3]).Magnitude
				if not lip and out <= target.apothem * 1.0824 then
					lip = position.Y - top -- height over the edge when it gets there
				end
				if velocity.Y < 0 and position.Y <= top and before.Y > top then
					return out, lip or -1, time
				end
			end
			return math.huge, -1, time
		end

		local base = ArenaConfig.Pad.FlightTime
		local function throw(pad, gravity, changeIn, nextGravity, offset)
			local target = targets[pad.target]
			local from = ArenaMotion.vector(pad.position) + Vector3.new(0, BODY, 0) + (offset or Vector3.zero)
			local flight = ArenaMotion.flightTime(base, normal, gravity)
			if changeIn and changeIn < flight then
				flight = math.max(flight, ArenaMotion.flightTime(base, normal, nextGravity))
			end
			local to = ArenaMotion.vector(target.position) + Vector3.new(0, BODY, 0)
			local velocity = ArenaMotion.launch(from, to, gravity, flight, changeIn, nextGravity)
			check(
				`{pad.name}: the formula ends on the platform`,
				(ArenaMotion.flight(from, velocity, gravity, flight, changeIn, nextGravity) - to).Magnitude < 1e-2
			)
			return fly(from, velocity, gravity, changeIn, nextGravity, target)
		end
		for _, pad in Layout.pads do
			for name, gravity in { normal = normal, low = low } do
				for _, offset in { Vector3.zero, Vector3.new(pad.radius, 0, 0), Vector3.new(0, 0, -pad.radius) } do
					local off, lip = throw(pad, gravity, nil, nil, offset)
					check(`{pad.name} in {name} gravity lands near the middle`, off < 2.5, off)
					check(`{pad.name} in {name} gravity clears the edge`, lip > 1, lip)
				end
			end
			for _, changeIn in { 0.01, 0.3, 0.8, 1.2 } do
				local off, lip = throw(pad, normal, changeIn, low)
				check(`{pad.name} when gravity drops after {changeIn} s`, off < 2.5 and lip > 1, `{off} {lip}`)
				off, lip = throw(pad, low, changeIn, normal)
				check(`{pad.name} when gravity returns after {changeIn} s`, off < 2.5 and lip > 1, `{off} {lip}`)
			end
		end
	end

	-- Places for the grapple hook -------------------------------------------------------------------------------------------
	section("Places for the grapple hook")
	do
		local range = GameConfig.Grapple.Range
		local hooks = {}
		for _, place in Layout.hooks do
			table.insert(hooks, ArenaMotion.vector(place.position))
		end
		local function within(from, reach)
			local count = 0
			for _, hook in hooks do
				local distance = (hook - from).Magnitude
				count += if distance > 1 and distance <= reach then 1 else 0
			end
			return count
		end
		local BODY = Vector3.new(0, 3, 0)
		for _, group in { Layout.spawns, Layout.outer, Layout.elevated, Layout.perches } do
			for _, place in group do
				local count = within(ArenaMotion.vector(place.position) + BODY, range)
				check(`{place.name}: at least two hook points in reach`, count >= 2, count)
				check(`{place.name} is inside the bounds`, not ArenaMotion.outside(Layout.bounds, ArenaMotion.vector(place.position)))
			end
		end
		for i, hook in hooks do
			-- somebody who hangs on one is up to SwingLength away from it
			local count = within(hook, range - 5)
			check(`{Layout.hooks[i].name} leads on to at least two others`, count >= 2, count)
			for _, high in Layout.elevated do
				local off = hook - ArenaMotion.vector(high.position)
				local clear = math.abs(off.Y) > 8 or Vector3.new(off.X, 0, off.Z).Magnitude > high.apothem * 1.1 + 5
				check(`{Layout.hooks[i].name} is clear of {high.name}`, clear)
			end
		end
		-- on the small city and park something stands in the middle, so the low ones hang over the ways round it and the bridges
		local built = name == "DuelCity" or name == "DuelPark"
		local round, enough = if built then 53 else Layout.centre.apothem, if built then 4 else 8
		local low = 0
		for _, hook in hooks do
			low += if hook.Y <= Layout.top + 24 and Vector3.new(hook.X, 0, hook.Z).Magnitude < round then 1 else 0
		end
		check("low hook points over the middle, to pass at the height of a sword", low >= enough, low)
	end

	-- Arena rules --------------------------------------------------------------------------------------------------------------------------
	section("Arena")
	do
		local bounds = Layout.bounds
		check("the arena is inside its bounds", not ArenaMotion.outside(bounds, Vector3.new(0, 100, 0)))
		check("below the floor is out", ArenaMotion.outside(bounds, Vector3.new(0, bounds.floor - 0.1, 0)))
		check("too far away is out", ArenaMotion.outside(bounds, Vector3.new(bounds.radius, 120, 5)))
		for _, spawn in Layout.spawns do
			check(`{spawn.name} is inside`, not ArenaMotion.outside(bounds, ArenaMotion.vector(spawn.position)))
		end
	end
end

do
	local CFrame = roblox.CFrame
	local box = CFrame.new(10, 0, 0) * CFrame.Angles(0, math.rad(90), 0)
	local size = Vector3.new(2, 2, 8) -- turned: 8 along X
	check("inside a box", ArenaMotion.boxDistance(box, size, Vector3.new(13, 0.5, 0.5)) == 0)
	check("beside a turned box", near(ArenaMotion.boxDistance(box, size, Vector3.new(17, 0, 0)), 3, 1e-4))
	check("off its corner", near(ArenaMotion.boxDistance(box, size, Vector3.new(17, 5, 0)), 5, 1e-4))

	local List, Quiet = ArenaConfig.Events.List, ArenaConfig.Events.QuietAtEnd
	local count, twice, last, state = {}, 0, nil, 12345
	for _ = 1, 1000 do
		state = state * 16807 % 2147483647
		local event = ArenaMotion.chooseEvent(List, last, 200, Quiet, state / 2147483647)
		twice += if event.id == last then 1 else 0
		last = event.id
		count[last] = (count[last] or 0) + 1
	end
	check("no event twice running", twice == 0)
	for _, event in List do
		check(`{event.id} comes up`, (count[event.id] or 0) > 100, count[event.id])
	end
	check("quiet at the end", ArenaMotion.chooseEvent(List, nil, Quiet - 1, Quiet, 0.5) == nil)
	local early = true
	for left = 0, 60 do
		for roll = 0, 9 do
			local event = ArenaMotion.chooseEvent(List, nil, left, Quiet, roll / 10)
			early = early and (event == nil or event.warning + event.duration <= left)
		end
	end
	check("every event is over before the match is", early)
	check("the highest roll still finds one", ArenaMotion.chooseEvent(List, nil, 200, Quiet, 1) ~= nil)
	check("an empty list is no error", ArenaMotion.chooseEvent({}, nil, 200, Quiet, 0.5) == nil)
	-- a misspelt name would simply never match, and nobody would notice
	for _, name in ArenaConfig.HiddenAccessories do
		local known = false
		for _, item in roblox.Enum.AccessoryType:GetEnumItems() do
			known = known or item.Name == name
		end
		check(`{name} is a kind of accessory`, known)
	end
end

print(`{passed} passed, {failed} failed`)
if failed > 0 then
	process.exit(1)
end
