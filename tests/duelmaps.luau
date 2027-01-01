--!nocheck
--[[
	lune run tests/duelmaps <part>      parts: pool, fair, vote, bots-city, bots-park
	The maps of duels. pool: which ones there are, and what the vote makes of the votes. fair: neither side is better off, and the health pads lie where they should. vote:
	people choose one before every duel and every rematch. bots: two teams of three on a map, until rounds have been decided.
	What the maps are made of, and the routes through them: tests/city duel-city-model and so on.
]]
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local PARTS = { "pool", "fair", "vote", "bots-city", "bots-park" }
local part = process.args[1]
if part == nil then
	local failed = false
	for _, each in PARTS do
		print(`== {each}`)
		local result = process.exec("lune", { "run", "tests/duelmaps", each }, { stdio = "inherit" })
		failed = failed or not result.ok
	end
	process.exit(if failed then 1 else 0)
end
assert(table.find(PARTS, part), `no such part: {part}. Parts: {table.concat(PARTS, ", ")}`)

local H = require("./harness")
local Engine, check, group = H.Engine, H.check, H.group
local V = Engine.Vector3.new

if part == "pool" then
	H.boot({ duel = 1, map = "Vote" })
	local MapConfig = Engine.require(H.Shared.MapConfig)
	local Layout = Engine.require(H.Shared.ArenaLayout)
	local Workspace = Engine.service("Workspace")
	group("drawing", {}, function()
		local seen, repeated = {}, false
		for _, last in MapConfig.Duels do
			for roll = 0, 1, 0.05 do
				local id = MapConfig.draw(last, roll)
				seen[id] = true
				repeated = repeated or id == last
			end
		end
		check("never the same twice", not repeated)
		for _, id in MapConfig.Duels do
			check(`{id} comes up`, seen[id])
			check(`{id} can be first`, MapConfig.draw(nil, (table.find(MapConfig.Duels, id) - 0.5) / #MapConfig.Duels) == id)
			check(`{id} is never in the vote of the main game`, not table.find(MapConfig.Order, id))
			check(`{id} can be shown and played`, MapConfig.Maps[id].id == id and Layout.of(id).lobbyCamera ~= nil)
			check(
				`{id} has a model`,
				Engine.service("ReplicatedStorage").Maps:FindFirstChild(id) or Workspace.Arena:GetAttribute("MapId") == id
			)
		end
	end)
	group("who wins", {}, function()
		local tie, seen = { Duel = 1, DuelPark = 1 }, {}
		for roll = 0, 1, 0.05 do
			seen[MapConfig.winner(tie, roll, MapConfig.Duels)] = true
		end
		check("a tie goes either way, never to the third", seen.Duel and seen.DuelPark and not seen.DuelCity)
		check("the most votes", MapConfig.winner({ Duel = 1, DuelCity = 2 }, 0, MapConfig.Duels) == "DuelCity")
		check("a card for each", #MapConfig.Duels <= MapConfig.Slots)
	end)
	group("pictures", {}, function()
		local cards = Engine.service("ReplicatedStorage").Cards
		Engine.untilTrue(60, function()
			return #cards:GetChildren() >= #MapConfig.Duels
		end)
		Engine.run(1)
		for _, id in MapConfig.Duels do
			check(`{id} has one`, cards:FindFirstChild(id) ~= nil)
		end
		check("none of the big maps is unpacked here", #cards:GetChildren() == #MapConfig.Duels, #cards:GetChildren())
	end)
	group("on the server", {}, function()
		local now = Workspace:GetAttribute("Map")
		check("one is drawn", table.find(MapConfig.Duels, now) ~= nil, now)
		check("and it is in place", Workspace.Arena:GetAttribute("MapId") == now and Layout.id() == now)
	end)
elseif part == "fair" then
	H.boot({ duel = 1 })
	local MapConfig = Engine.require(H.Shared.MapConfig)
	for _, id in MapConfig.Duels do
		group(id, {}, function()
			local Layout = serde.decode("json", fs.readFile(`src/shared/Layouts/{id}.json`))
			local function at(place)
				return V(table.unpack(place.position or place))
			end
			local function flat(v)
				return V(v.X, 0, v.Z)
			end
			-- every place has its counterpart on the other side: the half turn of the same kind of place
			for _, kind in { "outer", "elevated", "pads", "healthPads", "spawns", "hooks" } do
				for _, place in Layout[kind] do
					local p, found = at(place), false
					for _, other in Layout[kind] do
						found = found or (at(other) - V(-p.X, p.Y, -p.Z)).Magnitude < 0.05
					end
					check(`{kind} {place.name} has a counterpart`, found, p)
				end
			end
			for _, box in Layout.boxes or {} do
				local found = false
				for _, other in Layout.boxes do
					found = found
						or (V(box[1] + other[1], box[2] - other[2], box[3] + other[3])).Magnitude < 0.05
							and math.abs(math.abs(box[4]) + math.abs(box[6]) - math.abs(other[4]) - math.abs(other[6])) < 0.05
				end
				check(`the box at {box[1]}, {box[2]}, {box[3]} has a counterpart`, found)
			end
			-- two health pads, not in the middle, as far from one team as from the other
			check("two health pads", #(Layout.healthPads or {}) == 2)
			local sides = { {}, {} }
			for _, spawn in Layout.spawns do
				table.insert(sides[if spawn.position[1] > 0 then 1 else 2], at(spawn))
			end
			check("three places to begin on each side", #sides[1] == 3 and #sides[2] == 3)
			for _, pad in Layout.healthPads or {} do
				local p = at(pad)
				check(`{pad.name} is not in the middle`, flat(p).Magnitude > 30, flat(p).Magnitude)
				local near = { math.huge, math.huge }
				for side, list in sides do
					for _, spawn in list do
						near[side] = math.min(near[side], (spawn - p).Magnitude)
					end
				end
				check(`{pad.name} is as far from both`, math.abs(near[1] - near[2]) < 0.1, `{near[1]} {near[2]}`)
				check(`{pad.name} is not where anybody begins`, near[1] > 40, near[1])
			end
			for _, spawn in Layout.spawns do
				check(`{spawn.name} is on its own side`, (spawn.position[1] > 0) == (spawn.team == 1))
				check(`{spawn.name} is well inside`, flat(at(spawn)).Magnitude < Layout.bounds.radius - 30)
			end
		end)
	end
elseif part == "vote" then
	H.boot({ duel = 1, map = "Vote" })
	local Workspace = Engine.service("Workspace")
	local Layout = Engine.require(H.Shared.ArenaLayout)
	local Ids = Engine.require(H.Shared.MapConfig).Duels
	group("a vote before every duel", { "MatchService", "ArenaService" }, function()
		local ann, bob = H.join("Ann", { scripts = true }), H.join("Bob")
		local function vote(client)
			return H.S.Match.info(client.player).vote
		end
		local function wins()
			local winner
			Engine.untilTrue(8, function()
				winner = vote(ann) and vote(ann).winner
				return winner ~= nil
			end)
			return winner
		end
		local last
		for duel = 1, 3 do
			if duel == 1 then
				ann:send("JoinMatch")
				bob:send("JoinMatch")
			end
			check(`duel {duel}: the vote opens`, H.waitPhase("MapVote", 30), H.phase())
			Engine.run(0.3)
			check(`duel {duel}: nobody has voted yet`, next(vote(ann).counts) == nil)
			local winner
			if duel == 1 then -- both want the same
				local maps = ann.player.PlayerGui:FindFirstChild("Maps", true)
				for _, id in Ids do
					check(`{id} has a card`, maps and maps:FindFirstChild(id) ~= nil)
				end
				check("and nothing else has", maps and #maps:GetChildren() == #Ids)
				ann:send("VoteMap", "City")
				Engine.run(0.3)
				check("the big maps cannot be chosen", next(vote(ann).counts) == nil)
				ann:send("VoteMap", "DuelPark")
				bob:send("VoteMap", "DuelPark")
				Engine.run(0.3)
				check("both are counted", vote(bob).counts.DuelPark == 2 and vote(bob).mine == "DuelPark")
				winner = wins()
				check("it wins", winner == "DuelPark", winner)
			elseif duel == 2 then -- each something else: one of the two
				ann:send("VoteMap", "Duel")
				bob:send("VoteMap", "DuelCity")
				winner = wins()
				check("a tie: one of theirs", winner == "Duel" or winner == "DuelCity", winner)
			else
				winner = wins()
				check("no vote: somewhere else", winner ~= nil and winner ~= last, winner)
			end
			check(`duel {duel}: then the weapons`, H.waitPhase("WeaponSelect", 10), H.phase())
			for _, each in { ann, bob } do
				each:send("SelectWeapon", "Spear", true)
			end
			H.waitPhase("Active", 20)
			Engine.run(0.5)
			local now = Workspace:GetAttribute("Map")
			check(`duel {duel}: on that map`, now == winner and Layout.id() == now and Workspace.Arena:GetAttribute("MapId") == now, now)
			local a, b = H.fighter(ann), H.fighter(bob)
			check(
				`duel {duel}: each on the own side`,
				(a.root.Position.X > 0) == (a.team == 1) and a.root.Position.X * b.root.Position.X < 0
			)
			for _, f in { a, b } do
				local nearest = math.huge
				for _, spawn in Layout.spawns do
					nearest = math.min(nearest, (V(table.unpack(spawn.position)) - f.root.Position).Magnitude)
				end
				check(`duel {duel}: where this map has people begin`, nearest < 6, nearest)
			end
			last = now
			for _ = 1, 3 do
				H.waitPhase("Active", 10)
				check(`duel {duel}: the rounds stay there`, Workspace:GetAttribute("Map") == now)
				Engine.run(0.6)
				Engine.call(function()
					H.S.Damage.apply(H.fighter(bob), { from = H.fighter(ann), amount = 500, cause = "Health", hitstun = 0 })
				end)
				Engine.untilTrue(10, function() -- the round goes on for a moment
					return H.phase() ~= "Active"
				end)
			end
			check(`duel {duel} is decided`, H.waitPhase("Results", 10), H.phase())
			Engine.run(0.2)
			ann:send("Rematch")
			bob:send("Rematch")
		end
		H.clean("no errors")
	end)
else
	local map = if part == "bots-park" then "DuelPark" else "DuelCity"
	H.boot({
		fast = false,
		duel = 3,
		map = map,
		patch = { GameConfig = "GameConfig.Match.Intermission = 2 GameConfig.Match.WeaponSelect = 4 GameConfig.Bots.WaitBeforeFill = 2" },
	})
	group(`three against three in {map}`, { "ModeService", "BotService" }, function()
		local ann = H.join("Ann")
		ann:send("JoinMatch")
		H.waitPhase("WeaponSelect", 60)
		ann:send("SelectWeapon", "Spear", true)
		check("the duel starts", H.waitPhase("Active", 60), H.phase())
		local right = true
		for _, f in H.S.Fighter.all() do
			right = right and (f.root.Position.X > 0) == (f.team == 1)
		end
		check("each on the own side", right)
		local fallen, alone, heals, still, stuck = 0, 0, 0, {}, {}
		H.S.Damage.Eliminated:Connect(function(e)
			fallen += 1
			alone += if e.cause == "RingOut" and not e.killer and e.victim.id < 0 then 1 else 0
		end)
		local heal = H.S.Damage.heal
		H.S.Damage.heal = function(...)
			heals += 1
			return heal(...)
		end
		local time, info = 0, H.S.Mode.info
		while H.phase() ~= "Results" and info().round < 4 and time < 200 do
			Engine.run(0.5)
			time += 0.5
			for _, f in if H.phase() == "Active" then H.S.Fighter.all() else {} do
				local p, was = f.root.Position, still[f]
				if not was or (was.at - p).Magnitude > 6 then
					still[f] = { at = p, since = time }
				elseif f.id < 0 and f.alive and time - was.since > 9 and not was.told then
					was.told = true
					table.insert(stuck, string.format("%.0f %.0f %.0f", p.X, p.Y, p.Z))
				end
			end
		end
		print(`  {time} s, round {info().round}, {info().scores[1]}:{info().scores[2]}, {fallen} out, {alone} fell alone, {heals} healed`)
		print(`  stood in one place for long: {table.concat(stuck, " | ")}`)
		check("rounds are decided", info().round >= 4 or H.phase() == "Results", info().round)
		check("by fighting", fallen >= 4 and alone <= fallen * 0.5, `{alone} of {fallen}`)
		check("nobody is stuck for long", #stuck <= 3, #stuck)
	end)
end
H.done()
