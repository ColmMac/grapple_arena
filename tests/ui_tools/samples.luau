-- Made-up players, results and cosmetics for tests/ui.luau and preview.luau.
local Samples = {}

function Samples.rows(count)
	local names = { "Rowan", "Mirabel_77", "StormBreaker2014", "Ash", "TheVeryLongNamedKnight", "Pip", "Isolde", "Kestrel", "Juno", "Bram" }
	local weapons = { "Greatsword", "Spear", "BattleAxe", "DualDaggers" }
	local rows = {}
	for i = 1, count do
		table.insert(rows, {
			id = if i == 1 then 1 elseif i % 3 == 0 then -i else 100 + i,
			name = names[i],
			isBot = i ~= 1 and i % 3 == 0,
			weapon = weapons[(i - 1) % 4 + 1],
			score = if i == 1 then 640 else 1180 - i * 95,
			eliminations = if i == 1 then 5 else math.max(0, 9 - i),
			ringOuts = math.max(0, 4 - i // 2),
			assists = i % 4,
			deaths = i % 5 + 1,
			streak = if i == 2 then 4 else 0,
		})
	end
	return rows
end

function Samples.profile()
	return {
		currency = 1240,
		owned = { EmberSword = true, TitleDuelist = true, TrailDawn = true },
		equipped = { ["Skin:Greatsword"] = "EmberSword", Title = "TitleDuelist" },
		mastery = {
			Greatsword = { xp = 72, level = 4 },
			DualDaggers = { xp = 20, level = 1 },
			Spear = { xp = 640, level = 5 },
			BattleAxe = { xp = 0, level = 1 },
		},
		stats = {
			Matches = 42,
			Wins = 9,
			Eliminations = 218,
			RingOuts = 131,
			Assists = 87,
			Deaths = 164,
			BestStreak = 7,
			DamageDealt = 48210,
			PlayTime = 13200,
		},
		settings = { QualityAsked = true },
		challenges = {
			{ id = "a", text = "Knock 5 fighters off the edge", progress = 3, goal = 5, reward = 60, done = false },
			{ id = "b", text = "Win a match with the Spear", progress = 0, goal = 1, reward = 120, done = false },
			{ id = "c", text = "Parry 10 attacks", progress = 10, goal = 10, reward = 80, done = true },
		},
		duels = {
			["1"] = { rating = 1124, wins = 9, losses = 4 },
			["2"] = { rating = 1000, wins = 0, losses = 0 },
			["3"] = { rating = 1612, wins = 1204, losses = 988 },
		},
		saving = true,
	}
end

function Samples.results(count)
	return {
		matchId = 7,
		rows = Samples.rows(count or 8),
		winnerId = 102,
		honours = {
			{ kind = "Damage", id = 102, name = "Mirabel_77", value = 1284 },
			{ kind = "RingOuts", id = 1, name = "Rowan", value = 4 },
			{ kind = "Streak", id = 105, name = "TheVeryLongNamedKnight", value = 7 },
		},
		mine = {
			placement = 5,
			currency = 145,
			breakdown = {
				{ label = "Taking part", amount = 40 },
				{ label = "5 eliminations", amount = 50 },
				{ label = "5 assists", amount = 25 },
				{ label = "5th place", amount = 30 },
			},
			masteryXp = 145,
			unlocked = { "EmberSword" },
		},
	}
end

-- Puts cosmetics into the configuration: the real list is written by someone else
function Samples.cosmetics(roblox)
	local rgb = roblox.Color3.fromRGB
	local list = {
		{
			id = "EmberSword",
			kind = "Skin",
			name = "Emberfall",
			weapon = "Greatsword",
			price = 400,
			parts = { Blade = { color = rgb(255, 120, 60) } },
			description = "Forged in the last light of the day. It still glows a little.",
		},
		{
			id = "FrostSword",
			kind = "Skin",
			name = "Winter Oath",
			weapon = "Greatsword",
			price = 900,
			parts = { Blade = { color = rgb(150, 220, 255) } },
			description = "Cold to the touch, colder to be on the wrong end of.",
		},
		{
			id = "SpearGold",
			kind = "Skin",
			name = "Sunpiercer",
			weapon = "Spear",
			mastery = { weapon = "Spear", level = 8 },
			parts = { Blade = { color = rgb(255, 214, 90) } },
			description = "For those who have learned to keep their distance.",
		},
		{
			id = "AxeRuby",
			kind = "Skin",
			name = "Red Harvest",
			weapon = "BattleAxe",
			price = 2400,
			parts = { Blade = { color = rgb(220, 50, 70) } },
			description = "It has a reputation.",
		},
		{
			id = "DaggerJade",
			kind = "Skin",
			name = "Jade Whisper",
			weapon = "DualDaggers",
			price = 650,
			parts = { Blade = { color = rgb(90, 220, 150) } },
			description = "You will not hear it coming.",
		},
		{
			id = "TrailDawn",
			kind = "Trail",
			name = "First Light",
			price = 300,
			colors = { rgb(255, 120, 90), rgb(255, 214, 120) },
			description = "A warm streak behind every swing.",
		},
		{
			id = "TrailVoid",
			kind = "Trail",
			name = "Deep Violet",
			price = 500,
			colors = { rgb(120, 60, 220), rgb(240, 130, 255) },
			description = "The colour of the drop.",
		},
		{
			id = "ElimStars",
			kind = "ElimEffect",
			name = "Falling Stars",
			price = 800,
			colors = { rgb(255, 230, 140), rgb(255, 255, 255) },
			description = "They leave with a sparkle.",
		},
		{ id = "TitleDuelist", kind = "Title", name = "Duelist", price = 150, description = "Shown above your head." },
		{
			id = "TitleEdge",
			kind = "Title",
			name = "Lord of the Edge",
			mastery = { weapon = "Greatsword", level = 10 },
			description = "Shown above your head.",
		},
		{ id = "InspectSpin", kind = "Inspect", name = "Slow Turn", price = 250, description = "Show it off while nobody is hitting you." },
		{
			id = "BadgeCrown",
			kind = "Badge",
			name = "Crown",
			style = "Crown",
			colors = { rgb(255, 196, 60) },
			price = 2000,
			description = "Heavy, they say.",
		},
		{
			id = "BadgeAnchor",
			kind = "Badge",
			name = "Anchor",
			style = "Anchor",
			colors = { rgb(120, 190, 255) },
			price = 500,
			description = "Not going anywhere.",
		},
		{
			id = "BadgeSpark",
			kind = "Badge",
			name = "Spark",
			style = "Spark",
			colors = { rgb(255, 210, 90) },
			price = 200,
			description = "Small but bright.",
		},
		{
			id = "BadgeSpear",
			kind = "Badge",
			name = "Point",
			style = "Point",
			colors = { rgb(110, 178, 255) },
			mastery = { weapon = "Spear", level = 5 },
			description = "Worn beside your name.",
		},
	}
	local out = {}
	for _, item in list do
		out[item.id] = item
	end
	return out
end

-- A rough weapon out of a few parts, built the way WeaponModels promises
function Samples.weaponModel(E, weapon)
	local R = E.roblox
	local V, CF, C = R.Vector3, R.CFrame, R.Color3
	local function model(shapes)
		local out = E.make("Model", weapon)
		for i, shape in shapes do
			local part = E.make("Part", shape[1])
			part.Size, part.Color = shape[2], shape[4]
			E.raw[part].props.CFrame = CF.new(shape[3])
			part.Parent = out
			if i == 1 then
				E.raw[out].props.PrimaryPart = part
			end
		end
		return out
	end
	local steel, wood, gold = C.fromRGB(206, 214, 230), C.fromRGB(110, 72, 56), C.fromRGB(240, 180, 80)
	if weapon == "Greatsword" then
		return model({
			{ "Handle", V.new(0.3, 1.8, 0.3), V.new(0, 0, 0), wood },
			{ "Guard", V.new(2.2, 0.3, 0.4), V.new(0, 1, 0), gold },
			{ "Blade", V.new(0.9, 5.4, 0.2), V.new(0, 3.8, 0), steel },
		})
	elseif weapon == "Spear" then
		return model({
			{ "Handle", V.new(0.22, 8, 0.22), V.new(0, 1, 0), wood },
			{ "Blade", V.new(0.7, 1.6, 0.2), V.new(0, 5.8, 0), steel },
			{ "Guard", V.new(0.9, 0.2, 0.3), V.new(0, 4.9, 0), gold },
		})
	elseif weapon == "BattleAxe" then
		return model({
			{ "Handle", V.new(0.28, 5.4, 0.28), V.new(0, 1, 0), wood },
			{ "Blade", V.new(0.25, 1.9, 1.5), V.new(0, 3, -0.9), steel },
			{ "Guard", V.new(0.4, 0.8, 0.5), V.new(0, 3, 0), gold },
		})
	end
	local dagger = {
		{ "Handle", V.new(0.22, 0.8, 0.22), V.new(0, 0, 0), wood },
		{ "Guard", V.new(0.8, 0.16, 0.26), V.new(0, 0.5, 0), gold },
		{ "Blade", V.new(0.36, 1.9, 0.12), V.new(0, 1.5, 0), steel },
	}
	local main, off = model(dagger), model(dagger)
	E.raw[off].props.Name = "Offhand"
	off.Parent = main
	return main
end

-- The queue with a full party and somebody asking
function Samples.queue(state: string?): any
	return {
		available = true,
		state = state or "Idle",
		size = if state then 2 else nil,
		since = if state then os.time() - 75 else nil,
		party = { { id = 1, name = "Wanderer" }, { id = 77, name = "Longest_Name_Allowed" } },
		invites = { { id = 78, name = "Another_Long_Name_20" } },
	}
end

return Samples
