--!nocheck
--[[
	lune run tests/maps <part>      parts: vote, cards, change, scene, bots
	The vote for the map, and a server that changes its map between matches. vote: who may vote, and who wins. cards: every map has its picture, unpacked as in
	the game. change: everything
	that remembers places finds those of the new map. scene: a real client sees the city behind the menu, whichever map is played.
	bots: whole matches on one map after the other.
]]
local fs = require("@lune/fs")
local process = require("@lune/process")
local PARTS = { "vote", "cards", "change", "scene", "bots" }
local part = process.args[1]
if part == nil then
	local failed = false
	for _, each in PARTS do
		print(`== {each}`)
		local result = process.exec("lune", { "run", "tests/maps", each }, { stdio = "inherit" })
		failed = failed or not result.ok
	end
	process.exit(if failed then 1 else 0)
end
assert(table.find(PARTS, part), `no such part: {part}. Parts: {table.concat(PARTS, ", ")}`)

local H = require("./harness")
local Engine, check, group = H.Engine, H.check, H.group
local V = Engine.Vector3.new
H.boot({
	map = "Vote",
	mode = if part == "change" then "CTF" else "FFA",
	patch = if part == "bots"
		then {
			GameConfig = "GameConfig.Match.Duration = 25 GameConfig.Bots.Enabled = true GameConfig.Bots.WaitInStudio = 1 GameConfig.Bots.WaitBeforeFill = 1",
		}
		else nil,
})
local Workspace, Storage = Engine.service("Workspace"), Engine.service("ReplicatedStorage")
local Layout = Engine.require(H.Shared.ArenaLayout)
local MapConfig = Engine.require(H.Shared.MapConfig)
local Places = Engine.require(H.Shared.Util.ArenaPlaces)
local M = H.Game.Match

local function info(client)
	return client:last("Match")
end
local function arena()
	return Workspace.Arena:GetAttribute("MapId")
end
-- The map in Workspace, the attribute and the layout say the same, and all the others are put away
local function consistent(where, id)
	check(`{where}: {id} is in place`, arena() == id and Workspace:GetAttribute("Map") == id and Layout.id() == id, arena())
	local count = 0
	for _, child in Workspace:GetChildren() do
		count += if child:GetAttribute("MapId") then 1 else 0
	end
	check(`{where}: one map in the world`, count == 1, count)
	for _, other in MapConfig.Order do
		check(`{where}: {other} waits`, other == id or Storage.Maps:FindFirstChild(other) ~= nil)
	end
end
-- From whatever phase to the vote, and through it
local function vote(map, clients, name)
	check(`{name}: the vote opens`, H.waitPhase("MapVote", 60), H.phase())
	Engine.run(0.2)
	for _, client in clients do
		client:send("VoteMap", map)
	end
	check(`{name}: then weapons`, H.waitPhase("WeaponSelect", 10), H.phase())
end

if part == "cards" then
	local Photo = Engine.require(H.Shared.Util.Photo)
	group("unpacking", {}, function()
		-- 16 x 16, everything multiplied by 8: brightness 128 + 8 * 8 * 5 / 8, a little red
		local data = buffer.create(4 + 128 + 65 * 6)
		buffer.writeu16(data, 0, 16)
		buffer.writeu16(data, 2, 16)
		buffer.fill(data, 4, 8, 128)
		for block = 0, 3 do
			buffer.writei16(data, 132 + block * 2, 5)
		end
		buffer.writei16(data, 132 + 65 * 5, 10)
		local out, width, height = Photo.unpack(data)
		check("its size", width == 16 and height == 16 and buffer.len(out) == 16 * 16 * 4)
		local right = true
		for i = 0, 255 do
			right = right
				and buffer.readu8(out, i * 4) == 147 -- 133 + 1.402 * 10
				and buffer.readu8(out, i * 4 + 1) == 126 -- 133 - 0.714 * 10
				and buffer.readu8(out, i * 4 + 2) == 133
				and buffer.readu8(out, i * 4 + 3) == 255
		end
		check("its colours", right, buffer.readu8(out, 0))
	end)
	group("every map has a picture", {}, function()
		for _ = 1, 60 do
			if #Storage.Cards:GetChildren() < #MapConfig.Order then
				Engine.run(1)
			end
		end
		local made = #Storage.Cards:GetChildren() == #MapConfig.Order
		local said = {}
		for _, text in Engine.warnings do
			if text:find("CardStore", 1, true) then
				table.insert(said, text)
			end
		end
		check("they are made", made and #said == 0, table.concat(said, "; "))
		for _, id in MapConfig.Order do
			local label = Storage.Cards:FindFirstChild(id)
			local image = label and label.ImageContent.Object
			if check(`{id}: an image`, image ~= nil) then
				local size, pixels = image[1].image.size, image[1].image.pixels
				local low, high = 255, 0
				for i = 0, buffer.len(pixels) - 1, 404 do
					low, high = math.min(low, buffer.readu8(pixels, i)), math.max(high, buffer.readu8(pixels, i))
				end
				check(`{id}: large enough and not one flat colour`, size.X >= 512 and size.Y >= 480 and high - low > 100, high - low)
				-- to look at: build/cards/<id>.bmp
				local rows = {}
				for y = size.Y - 1, 0, -1 do
					local row = buffer.create(size.X * 4)
					for x = 0, size.X - 1 do
						local from = (y * size.X + x) * 4
						for c = 0, 2 do
							buffer.writeu8(row, x * 4 + c, buffer.readu8(pixels, from + 2 - c))
						end
					end
					table.insert(rows, buffer.tostring(row))
				end
				local body = table.concat(rows)
				fs.writeDir("build/cards")
				fs.writeFile(
					`build/cards/{id}.bmp`,
					"BM"
						.. string.pack(
							"<I4I4I4I4i4i4I2I2I4I4i4i4I4I4",
							54 + #body,
							0,
							54,
							40,
							size.X,
							size.Y,
							1,
							32,
							0,
							#body,
							2835,
							2835,
							0,
							0
						)
						.. body
				)
			end
		end
	end)
elseif part == "vote" then
	group("who wins", {}, function()
		check("the most votes", MapConfig.winner({ Islands = 1, City = 2 }, 0) == "City")
		check("whatever the dice say", MapConfig.winner({ Islands = 1, City = 2 }, 0.99) == "City")
		check("a tie: the first", MapConfig.winner({ Islands = 1, City = 1 }, 0) == "Islands")
		check("a tie: the second", MapConfig.winner({ Islands = 1, City = 1 }, 0.99) == "City")
		check(
			"nobody voted",
			MapConfig.winner({}, 0) == "Islands" and MapConfig.winner({}, 0.5) == "City" and MapConfig.winner({}, 1) == "Park"
		)
		check("the third can win", MapConfig.winner({ Islands = 1, City = 1, Park = 2 }, 0) == "Park")
		check("only what is there can win", MapConfig.winner({ Moon = 9, City = 1 }, 0) == "City")
		check("a card for each", MapConfig.Slots == 3 and #MapConfig.Order == 3)
		for _, id in MapConfig.Order do
			check(`{id} can be shown and played`, MapConfig.Maps[id] and Layout.of(id).lobbyCamera ~= nil)
		end
	end)
	group("voting", {}, function()
		check("the city, until the first vote", arena() == "City", arena())
		local ann, bob, cat, eve = H.join("Ann"), H.join("Bob"), H.join("Cat"), H.join("Eve")
		for _, client in { ann, bob, cat } do
			client:send("JoinMatch")
		end
		check("the vote opens", H.waitPhase("MapVote", 20), H.phase())
		Engine.run(0.2)
		check("nobody has voted", info(ann).vote and next(info(ann).vote.counts) == nil)
		ann:send("VoteMap", "City")
		bob:send("VoteMap", "Islands")
		eve:send("VoteMap", "City") -- has not signed up
		cat:send("VoteMap", "Moon")
		Engine.run(0.3)
		local seen = info(cat).vote
		check("counted once each", seen.counts.City == 1 and seen.counts.Islands == 1 and seen.counts.Moon == nil)
		check("each hears of their own", info(ann).vote.mine == "City" and info(bob).vote.mine == "Islands" and seen.mine == nil)
		check("the vote goes on while somebody thinks", info(ann).endsAt - Workspace:GetServerTimeNow() > 2)
		ann:send("VoteMap", "Islands")
		Engine.run(0.3)
		check("a vote can be moved", info(ann).vote.counts.Islands == 2 and info(ann).vote.counts.City == nil)
		cat:send("VoteMap", "City")
		Engine.run(0.3)
		check("all have voted: the clock is short", info(ann).endsAt - Workspace:GetServerTimeNow() <= M.MapVoteShort)
		check(
			"the winner is shown",
			Engine.untilTrue(3, function()
				return info(ann).vote and info(ann).vote.winner == "Islands"
			end)
		)
		cat:send("VoteMap", "City")
		Engine.run(0.3)
		check("too late now", info(ann).vote == nil or info(ann).vote.counts.Islands == 2)
		check("weapons come next", H.waitPhase("WeaponSelect", 5), H.phase())
		Engine.run(0.2)
		check("and the vote is gone", info(ann).vote == nil)
		consistent("after the vote", "Islands")
	end)
	group("somebody leaves during the vote", {}, function()
		H.S.Match.skip()
		Engine.untilTrue(60, function()
			if H.phase() ~= "MapVote" then
				H.S.Match.skip()
			end
			Engine.run(0.2)
			return H.phase() == "MapVote"
		end)
		local ann, cat = Engine.clients[1], Engine.clients[3]
		ann:send("VoteMap", "City")
		Engine.run(0.2)
		check("the vote is there", info(cat).vote.counts.City == 1, H.phase())
		ann:send("LeaveMatch")
		Engine.run(0.3)
		check("and leaves with them", info(cat).vote.counts.City == nil)
	end)
elseif part == "change" then
	group("one match after the other, another map each time", {}, function()
		local ann, bob = H.join("Ann"), H.join("Bob")
		ann:send("JoinMatch")
		bob:send("JoinMatch")
		local parts = {}
		for round, map in { "City", "Park", "Islands", "Park", "City", "Islands" } do
			local name = `match {round}`
			vote(map, { ann, bob }, name)
			consistent(name, map)
			local real = Layout.of(map)
			for i, client in { ann, bob } do
				client:send("SelectWeapon", H.Weapons.Order[i], true)
			end
			check(`{name}: the fight starts`, H.waitPhase("Active", 20), H.phase())
			Engine.run(1)
			check(`{name}: the islands of the flag are there only with the islands`, Places.extended() == (map == "Islands"))
			for _, client in { ann, bob } do
				local f = H.fighter(client)
				check(`{name}: {client.name} is in the arena`, f ~= nil and f.alive)
				local nearest = math.huge
				for _, list in { real.spawns, real.flagIslands and real.flagIslands.spawns or {} } do
					for _, spot in list do
						nearest = math.min(nearest, (V(spot.position[1], f.root.Position.Y, spot.position[3]) - f.root.Position).Magnitude)
					end
				end
				check(`{name}: {client.name} begins where one begins on this map`, nearest < 4, nearest)
				check(`{name}: on solid ground`, H.S.Hitbox.ground(f.root.Position, 6) ~= nil)
				check(`{name}: and inside its borders`, not H.S.Arena.isOut or not H.S.Arena.isOut(f.root.Position))
			end
			local flags = real.flags or real.flagIslands.flags
			local found = 0
			for _, thing in Workspace.Objectives:GetDescendants() do
				if thing:IsA("BasePart") then
					for _, at in flags do
						found += if (thing.Position - V(at[1], at[2], at[3])).Magnitude < 14 then 1 else 0
					end
				end
			end
			check(`{name}: the flags stand where they belong`, found >= 2, found)
			check(
				`{name}: hook points for bots`,
				#Engine.require(Engine.service("ServerScriptService").Server.BotFlight).points() >= #real.hooks
			)
			-- moving platforms run where their layout says
			for _, place in real.movers do
				local hit = Workspace.Arena.Movers[place.name].Hit
				local a, b = V(table.unpack(place.from)), V(table.unpack(place.to))
				local along = (b - a).Unit
				local offset = hit.Position - a
				local aside = (offset - along * offset:Dot(along)).Magnitude
				check(`{name}: {place.name} is on its way`, aside < 6, aside)
			end
			local count = #Workspace.Arena:GetDescendants()
			check(`{name}: as many parts as last time`, parts[map] == nil or parts[map] == count, `{parts[map]} -> {count}`)
			parts[map] = count
			H.clean(name)
			for _ = 1, 40 do
				if H.phase() == "MapVote" then
					break
				end
				H.S.Match.skip()
				Engine.run(0.3)
			end
		end
	end)
elseif part == "scene" then
	-- Roblox delivers in its own time, and armour lies anywhere until the model is in the world
	Engine.services.dress = function(rig)
		local armour = Engine.serverEnv.Instance.new("Part")
		armour.Name, armour.CFrame = "Armour", rig:GetPivot() * Engine.CFrame.new(0, 25, 0)
		armour.Parent = rig
		return rig
	end
	Engine.services.rigDelay = 2
	group("the city behind the menu", {}, function()
		local ann, bob = H.join("Ann", { scripts = true }), H.join("Bob")
		Engine.run(1)
		H.clean("the client starts")
		local Scene = ann:module("Controllers", "SceneController")
		local function current()
			return ann:with(function()
				return Scene.current()
			end)
		end
		local function eye()
			return ann.camera.CFrame.Position
		end
		local Lighting = Engine.service("Lighting")
		local first = current()
		check("the city itself, as long as it is in place", first and first.map.id == "City" and first.root == Workspace.Arena)
		local dark = ann:with(function()
			return Lighting.ClockTime
		end)
		check("at night", dark < 2, dark)

		ann:send("JoinMatch")
		bob:send("JoinMatch")
		vote("Islands", { ann, bob }, "islands")
		Engine.run(0.5)
		local scene = current()
		check("still the city while weapons are chosen", scene.map.id == "City" and scene.root ~= Workspace.Arena)
		check("a copy, far away", (eye() - scene.look).Magnitude < 1500 and eye().X > 15000, eye())
		check("still at night", ann:with(function()
			return Lighting.ClockTime
		end) < 2)
		local solid = 0
		for _, p in scene.root:GetDescendants() do
			if p:IsA("BasePart") and (p.CanCollide or p.CanQuery or p.CanTouch) then
				solid += 1
			end
		end
		check("nobody can touch it", solid == 0, solid)
		ann:send("SelectWeapon", "Spear", true)
		bob:send("SelectWeapon", "Spear", true)
		check("the fight starts", H.waitPhase("Active", 20), H.phase())
		Engine.run(1)
		scene = current()
		check("now the islands", scene.map.id == "Islands" and scene.root == Workspace.Arena)
		check("the camera is there", eye().Magnitude < 400, eye())
		check("in the light of the evening", ann:with(function()
			return Lighting.ClockTime
		end) > 12)
		check("the copy is put away", Workspace:FindFirstChild("MenuScene") == nil)
		check(
			"the hook knows the points of the islands",
			ann:with(function()
				return #Layout.hooks > 0
			end)
		)
		ann:send("LeaveMatch")
		Engine.run(1)
		scene = current()
		check("back in the menu: the city again", scene.map.id == "City" and eye().X > 15000, eye())
		H.clean("the menu")

		-- the own avatar on a roof in front of it
		local Router = ann:module("UI", "Router")
		Engine.run(4)
		local function onScreen() -- only Ann's device has it
			return ann:with(function()
				return Workspace:FindFirstChild("MenuAvatar")
			end)
		end
		local folder = onScreen()
		local avatar = folder and folder:FindFirstChild("MenuAvatar")
		if check("the avatar stands on the roof", avatar ~= nil) then
			local view = ann.camera.CFrame
			check("the picture is the one the menu is laid out for", math.abs(ann.camera.FieldOfView - 50) < 0.5, ann.camera.FieldOfView)
			local half = math.tan(math.rad(25))
			local function heightOf(part)
				local at = view:PointToObjectSpace(part.Position)
				return at.Y / -at.Z / half, at.X / -at.Z / half, -at.Z -- 1 is the upper edge of the picture
			end
			local head, side, far = heightOf(avatar.Head)
			check(
				"the head is in the picture",
				head > 0.4 and head < 0.95 and math.abs(side) < 0.15 and far > 6 and far < 12,
				`{head} {side} {far}`
			)
			local foot = heightOf(avatar.LeftFoot)
			check("the feet are above Play", foot < -0.35 and foot > -0.7, foot)
			check("it looks at the camera", avatar.HumanoidRootPart.CFrame.LookVector:Dot(view.LookVector) < -0.85)
			local soles = avatar.LeftFoot.Position.Y - avatar.LeftFoot.Size.Y / 2
			local roof = folder.Ledge.Top.Position.Y + folder.Ledge.Top.Size.Y / 2
			check("it stands on the stone, not in it", math.abs(soles - roof) < 0.35, soles - roof)
			local joint = avatar.RightHand:FindFirstChild("WeaponGrip")
			check(
				"with its weapon in hand",
				joint ~= nil and avatar:FindFirstChild("Weapon") ~= nil and joint.Part1 == avatar.Weapon.PrimaryPart
			)
			check("the weapon last chosen", avatar.Weapon:GetAttribute("Weapon") == "Spear", avatar.Weapon:GetAttribute("Weapon"))
			local bodies = 0
			for _, child in folder:GetChildren() do
				bodies += if child:FindFirstChildOfClass("Humanoid") then 1 else 0
			end
			check("only one of it, though the plain body came first", bodies == 1, bodies)
			local fighter = Engine.call(function()
				return Engine.service("Players"):CreateHumanoidModelFromDescription(
					Engine.serverEnv.Instance.new("HumanoidDescription"),
					Engine.Enum.HumanoidRigType.R15
				)
			end)
			check("as large as in a match", math.abs(avatar.UpperTorso.Size.Y - fighter.UpperTorso.Size.Y) < 0.01, avatar.UpperTorso.Size)
			fighter:Destroy()
			local rack = Engine.service("ReplicatedStorage").Assets.Weapons.Spear
			check("and so is the weapon", (avatar.Weapon.PrimaryPart.Size - rack.PrimaryPart.Size).Magnitude < 0.01)
			local before = avatar.RightHand.CFrame
			Engine.run(0.7)
			check("it breathes", (avatar.RightHand.Position - before.Position).Magnitude > 0.001)
			ann:with(function()
				Router.push("Weapons")
			end)
			Engine.run(0.3)
			check("it steps aside for a page", onScreen() == nil)
			local button = ann:with(function()
				return ann.player.PlayerGui.Screens:FindFirstChild("Strip", true):FindFirstChild("BattleAxe")
			end)
			check("the weapon in hand is the one marked on the page", button ~= nil)
			ann:press(button)
			ann:with(function()
				Router.back()
			end)
			Engine.run(0.3)
			check(
				"it holds the weapon clicked last",
				avatar.Weapon:GetAttribute("Weapon") == "BattleAxe",
				avatar.Weapon:GetAttribute("Weapon")
			)
			check("the server remembers it", H.S.Data.get(ann.player).lastWeapon == "BattleAxe", H.S.Data.get(ann.player).lastWeapon)
			check("and comes back", onScreen() == folder)
		end
		H.clean("the avatar")

		ann:send("JoinMatch")
		Engine.untilTrue(60, function()
			if H.phase() ~= "MapVote" then
				H.S.Match.skip()
			end
			Engine.run(0.3)
			return H.phase() == "MapVote"
		end)
		vote("City", { ann, bob }, "city")
		Engine.run(0.5)
		scene = current()
		check("the city is in place: no copy needed", scene.root == Workspace.Arena and eye().Magnitude < 1500)
		ann:send("SelectWeapon", "Spear", true)
		bob:send("SelectWeapon", "Spear", true)
		check("a fight in the city", H.waitPhase("Active", 20), H.phase())
		check("no avatar in the way of a fight", onScreen() == nil)
		Engine.run(1)
		check("seen from there", current().root == Workspace.Arena and eye().Magnitude < 400, eye())

		local State = ann:module("State")
		local Quality = ann:module("Quality")
		-- what is lit, hidden, raining and shaded on Ann's screen with a preset
		local function drawn(preset)
			ann:with(function()
				local settings = table.clone(State.get("Settings"))
				for name, value in Quality.Presets[preset] do
					settings[name] = value
				end
				State.set("Settings", settings)
			end)
			Engine.run(1)
			return ann:with(function()
				local lit, hidden, wrong = 0, 0, 0
				local at = ann.camera.CFrame.Position
				for _, thing in Workspace.Arena:GetDescendants() do
					if thing:IsA("PointLight") then
						lit += if thing.Enabled then 1 else 0
					elseif thing:IsA("BasePart") and thing.LocalTransparencyModifier > 0 then
						hidden += 1
						wrong += if thing.CanCollide
								or thing.Parent.Name == "Lanterns"
								or (thing.Position - at).Magnitude < 100
							then 1
							else 0
					end
				end
				return {
					lit = lit,
					hidden = hidden,
					wrong = wrong,
					rain = Workspace.MapEffects.Rain:FindFirstChildOfClass("ParticleEmitter").Rate,
					shadows = Lighting.GlobalShadows,
					bloom = Lighting.Bloom.Enabled,
				}
			end)
		end
		-- the imitated engine leaves the placeholders in place; do what MeshStore does to them
		for _, folder in Workspace.Arena.Static:GetChildren() do
			for _, old in folder:GetChildren() do
				if old:GetAttribute("MeshOnly") then
					local new = old:Clone()
					new:SetAttribute("MeshOnly", nil)
					new.Transparency = 0
					old:Destroy()
					new.Parent = folder
				end
			end
		end
		local high, low = drawn("High"), drawn("Low")
		check("high: everything", high.lit == 40 and high.hidden == 0 and high.rain > 0 and high.shadows and high.bloom, high.lit)
		check("low: few lamps", low.lit == 8, low.lit)
		check("low: far clutter is not drawn", low.hidden > 50, low.hidden)
		check("but nothing solid, near or for the hook", low.wrong == 0, low.wrong)
		check("low: no rain, shadows or glow", low.rain == 0 and not low.shadows and not low.bloom)
		check("others keep their own", Lighting.GlobalShadows == true)
		local again = drawn("High")
		check("and back", again.lit == 40 and again.hidden == 0 and again.rain > 0 and again.shadows and again.bloom, again.hidden)
		H.clean("the presets")
	end)
else
	group("bots play one map after the other", {}, function()
		local ann = H.join("Ann")
		ann:send("JoinMatch")
		for round, map in { "Islands", "Park", "City" } do
			vote(map, { ann }, `match {round}`)
			ann:send("SelectWeapon", "Spear", true)
			check(`match {round}: starts`, H.waitPhase("Active", 20), H.phase())
			consistent(`match {round}`, map)
			local hits = 0
			local link = H.S.Damage.Damaged and H.S.Damage.Damaged:Connect(function()
				hits += 1
			end)
			local moved, before = 0, {}
			for _ = 1, 20 do
				Engine.run(1)
				for _, f in H.S.Fighter.all() do
					if not f.player then
						moved += if before[f.id] and (f.root.Position - before[f.id]).Magnitude > 4 then 1 else 0
						before[f.id] = f.root.Position
					end
				end
			end
			if link then
				link:Disconnect()
			end
			local damage = 0
			for _, row in H.S.Score.rows() do
				damage += row.score
			end
			print(`      {map}: {hits} hits, {damage} points, {moved} times a bot had moved on after a second`)
			check(`match {round}: the bots get about`, moved > 25, moved)
			check(`match {round}: and find each other`, damage > 0 or hits > 0)
			H.clean(`match {round}`)
			check(`match {round}: ends`, H.waitPhase("MapVote", 40), H.phase())
		end
	end)
end
H.done()
