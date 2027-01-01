--!nocheck
--[[
	lune run tests/city <part>      parts: model, plan, fly, bots, modes
	The same with park- in front of them, for Hollowmere, the amusement park. duel-city- and duel-park-: the small maps of duels,
	whose bots and whose fairness are in tests/duelmaps.
	Blackwater, the city map. model: what Blender made has everything the layout says. plan: can one get everywhere, by the numbers of the hook and with rays through the real walls. fly: the real
	client on its main routes, with a delay to the server. bots: eight of them fighting there. modes: every mode finds its places.
]]
local process = require("@lune/process")
-- stylua: ignore
local PARTS = {
	"model", "plan", "fly", "bots", "modes",
	"park-model", "park-plan", "park-fly", "park-bots", "park-modes",
	"duel-city-model", "duel-city-plan", "duel-city-fly",
	"duel-park-model", "duel-park-plan", "duel-park-fly",
}
local part = process.args[1]
if part == nil then
	local failed = false
	for _, each in PARTS do
		print(`== {each}`)
		local result = process.exec("lune", { "run", "tests/city", each }, { stdio = "inherit" })
		failed = failed or not result.ok
	end
	process.exit(if failed then 1 else 0)
end
assert(table.find(PARTS, part), `no such part: {part}. Parts: {table.concat(PARTS, ", ")}`)
local DUEL = part:sub(1, 5) == "duel-"
part = part:gsub("^duel%-", "")
local PIECES = if part:sub(1, 5) == "park-" then "Park" else "City" -- whose shapes it is made of
local MAP = (if DUEL then "Duel" else "") .. PIECES
part = part:gsub("^park%-", ""):gsub("^city%-", "")

local H = require("./harness")
local Engine, check, group = H.Engine, H.check, H.group
local V = Engine.Vector3.new
H.boot({ map = MAP, duel = if DUEL then 1 else nil, patch = { GameConfig = "GameConfig.Match.Duration = 600" } })
local F, C, D, G = H.S.Fighter, H.S.Combat, H.S.Damage, H.S.Grapple
local RULES = H.Game.Grapple
local Workspace = Engine.service("Workspace")
local Layout = Engine.require(H.Shared.ArenaLayout)
local StreetMap = Engine.require(H.Shared.Util.StreetMap)
assert(Layout.kind == MAP, `{MAP} is not there`)

local solid = Engine.serverEnv.RaycastParams.new()
solid.RespectCanCollide = true
solid.FilterDescendantsInstances = { Workspace.Fighters }
local function vector(list, up)
	return V(list[1], list[2] + (up or 0), list[3])
end
local function clear(from, to)
	return Workspace:Raycast(from, to - from, solid) == nil
end
local streets = StreetMap.new(Layout.streets)
local function everyStreet(f)
	for j, row in Layout.streets.rows do
		for i = 1, #row do
			if row:sub(i, i) == "." then
				f(V(Layout.streets.x + (i - 0.5) * Layout.streets.cell, Layout.top + 3, Layout.streets.z + (j - 0.5) * Layout.streets.cell))
			end
		end
	end
end

if part == "model" then
	group("the model", {}, function()
		local arena = Workspace.Arena
		check("nothing had to be made of plain boxes", not table.concat(Engine.warnings, "\n"):find("no model for these"))
		for _, name in { "Static", "Collision", "High", "Core", "Bridges", "Pads", "Vents", "Movers", "Spawns", "Hooks" } do
			check(`{name} is there`, arena:FindFirstChild(name) ~= nil)
		end
		-- every solid box of the layout is a part one can stand on, hook and see
		local bodies = {}
		local seen, looks = 0, 0
		local all = arena.Static:GetDescendants()
		for _, p in arena.Collision:GetDescendants() do
			table.insert(all, p)
		end
		for _, p in all do
			if p:IsA("BasePart") then
				looks += 1
				if p.CanCollide then
					table.insert(bodies, { at = p.Position, sum = p.Size.X + p.Size.Y + p.Size.Z })
					seen += if p.Transparency < 1 then 1 else 0
					check(`{p.Name} is anchored and can be hooked`, p.Anchored and p.CanQuery)
				end
			end
		end
		local missing = 0
		for _, box in Layout.boxes do
			local at, sum, found = V(box[1], box[2], box[3]), math.abs(box[4]) + box[5] + math.abs(box[6]), false
			for _, body in bodies do
				if math.abs(body.sum - sum) < 0.1 and (body.at - at).Magnitude < 0.1 then
					found = true
					break
				end
			end
			missing += if found then 0 else 1
		end
		check("every box of the layout has its part: run tools/build_assets.sh if not", missing == 0, missing)
		local lights, shadows, meshes = 0, 0, {}
		local store = Engine.service("ServerStorage").Meshes
		for _, thing in arena:GetDescendants() do
			if thing:IsA("PointLight") then
				lights += 1
				shadows += if thing.Shadows then 1 else 0
			elseif thing:IsA("BasePart") then
				local mesh = thing:GetAttribute("Mesh")
				if mesh and not meshes[mesh] then
					meshes[mesh] = true
					local place, name = mesh:match("^(.-)/(.+)$")
					check(`the shape {mesh} is packed`, store[place]:FindFirstChild(name) ~= nil)
				end
				local stand = thing:GetAttribute("StandIn")
				check(
					`{thing.Name} has a stand-in that exists`,
					not stand or store[PIECES]:FindFirstChild((stand:gsub(`^{PIECES}/`, ""))) ~= nil
				)
			end
		end
		local kinds = 0
		for _ in meshes do
			kinds += 1
		end
		print(`      {looks} parts, {seen} of them solid and seen, {kinds} shapes, {lights} lights`)
		if PIECES == "Park" then
			-- without its model the server builds it from the layout: the ground has to be the same, three-cornered pieces too
			local Fallback = Engine.require(Engine.service("ServerScriptService").Server.ArenaFallback)
			local plain = Engine.serverEnv.Instance.new("Folder")
			plain.Name = "Plain"
			plain.Parent = Workspace
			Engine.call(Fallback.ensure, plain, Engine.require(H.Shared.Layouts[MAP]))
			local rays = Engine.serverEnv.RaycastParams.new()
			rays.RespectCanCollide = true
			local function height(root, x, z)
				rays.FilterType = Engine.serverEnv.Enum.RaycastFilterType.Include
				rays.FilterDescendantsInstances = { root }
				local hit = Workspace:Raycast(V(x, 260, z), V(0, -220, 0), rays)
				return if hit then hit.Position.Y else 0
			end
			local wrong, first = 0, nil
			for x = -192, 192, 12 do
				for z = -192, 192, 12 do
					local a, b = height(arena.Collision, x + 0.7, z + 0.45), height(plain.Collision, x + 0.7, z + 0.45)
					if math.abs(a - b) > 0.3 then
						wrong, first = wrong + 1, `{first or ""} {x}, {z}: {a} and {b};`
					end
				end
			end
			check("the plain version has the same shape", wrong == 0, `{wrong} places; {first}`)
		end
		check("few enough parts", looks < 2300, looks)
		check("few enough shapes", kinds < 280, kinds)
		check("few enough lights, none with shadows", lights < 145 and shadows == 0, `{lights}, {shadows}`)
		for _, place in Layout.pads do
			check(
				`{place.name} knows its platform`,
				arena.Pads[place.name]:GetAttribute("Target") == place.target and arena.Pads[place.name].PrimaryPart ~= nil
			)
		end
	end)
elseif part == "plan" then
	local hooks = {}
	for _, place in Layout.hooks do
		table.insert(hooks, vector(place.position))
	end
	group("standing places", {}, function()
		for _, list in { Layout.spawns, Layout.outer, Layout.pads, Layout.vents } do
			for _, place in list do
				local at = vector(place.position, 3)
				local under = Workspace:Raycast(at, V(0, -6, 0), solid)
				check(`{place.name} has ground`, under and math.abs(under.Position.Y - place.position[2]) < 0.4, under and under.Position.Y)
				check(`{place.name} has room`, #Workspace:GetPartBoundsInBox(Engine.CFrame.new(at + V(0, 0.5, 0)), V(4, 5, 4)) == 0)
				check(`{place.name} is on the way`, StreetMap.distance(streets, at, V(0, 103, 0)) < 900)
			end
		end
		for i, flag in Layout.flags or {} do
			check(`flag {i} is on the way`, StreetMap.distance(streets, vector(flag, 3), V(0, 103, 0)) < 900)
			check(`flag {i} has room`, #Workspace:GetPartBoundsInBox(Engine.CFrame.new(vector(flag, 5)), V(5, 8, 5)) == 0)
		end
		for _, pad in Layout.pads do
			for _, high in Layout.elevated do
				if high.name == pad.target then
					local from, to = vector(pad.position, 3), vector(high.position, 3)
					local time = 1.6
					local velocity = (to - from) / time + V(0, 65 * time, 0)
					local last, free = from, nil
					for i = 1, 30 do
						local t = i / 30 * time
						local at = from + velocity * t - V(0, 65 * t * t, 0)
						local hit = Workspace:Raycast(last, at - last, solid)
						free = free or (hit and i < 30 and hit.Instance)
						last = at
					end
					check(`{pad.name} throws clear of everything`, not free, free and `{free.Name} at {free.Position}`)
				end
			end
		end
	end)
	group("hook points", {}, function()
		for i, hook in hooks do
			local inside = Workspace:GetPartBoundsInRadius(hook, 1.5)
			for k = #inside, 1, -1 do
				if inside[k]:FindFirstAncestor("Hooks") or not inside[k].CanCollide then
					table.remove(inside, k)
				end
			end
			check(`Hook{i} hangs free`, #inside == 0, `{hook} in {inside[1] and inside[1].Name}`)
			local count = 0
			for _, other in hooks do
				count += if other ~= hook and (other - hook).Magnitude <= RULES.Range - 5 then 1 else 0
			end
			check(`Hook{i} leads on to two others`, count >= 2, count)
		end
		local cells, lit = 0, 0
		local dark = {}
		everyStreet(function(at)
			cells += 1
			local seen = false
			for _, hook in hooks do
				local way = hook - at
				if way.Magnitude <= RULES.Range and clear(at, at + way * (1 - 3.5 / way.Magnitude)) then
					seen = true
					break
				end
			end
			lit += if seen then 1 else 0
			if not seen then
				table.insert(dark, `{at.X},{at.Z}`)
			end
		end)
		print(
			`      a hook point in sight from {lit} of {cells} street squares; not from {table.concat(dark, "  ", 1, math.min(#dark, 24))}`
		)
		check("a hook point is in sight nearly everywhere in the streets", lit / cells > 0.93, lit / cells)
	end)
	group("every roof can be reached", {}, function()
		-- the edge of a roof is in sight from the street or from a roof one can already be on: the hook carries over it
		local roofs = Layout.roofs
		local reached, from = {}, {}
		everyStreet(function(at)
			if (math.floor(at.X / 6) + math.floor(at.Z / 6)) % 2 == 0 then
				table.insert(from, at)
			end
		end)
		local rounds = 0
		while #from > 0 and rounds < 12 do
			rounds += 1
			local nextFrom = {}
			for i, r in roofs do
				if not reached[i] then
					for _, at in from do
						local x, z = math.clamp(at.X, r[1], r[3]), math.clamp(at.Z, r[2], r[4])
						local edge = V(x, r[5] - 1, z)
						local way = edge - at
						if
							way.Magnitude < RULES.Range - 2
							and V(way.X, 0, way.Z).Magnitude > 2
							and way.Y > -40
							and clear(at, at + way * (1 - 1.2 / way.Magnitude))
						then
							reached[i] = rounds
							for a = 0, 2 do
								for b = 0, 2 do
									table.insert(
										nextFrom,
										V(r[1] + 1 + (r[3] - r[1] - 2) * a / 2, r[5] + 3, r[2] + 1 + (r[4] - r[2] - 2) * b / 2)
									)
								end
							end
							break
						end
					end
				end
			end
			from = nextFrom
		end
		local levels = {}
		for i, r in roofs do
			check(`roof {i} at {(r[1] + r[3]) / 2}, {r[5]}, {(r[2] + r[4]) / 2}`, reached[i] ~= nil)
			local level = if r[5] < 125 then "under 125" elseif r[5] < 150 then "125-150" elseif r[5] < 175 then "150-175" else "over 175"
			levels[level] = (levels[level] or 0) + 1
		end
		local list = {}
		for name, n in levels do
			table.insert(list, `{name}: {n}`)
		end
		table.sort(list)
		print(`      {#roofs} roofs in {rounds} throws or less. Heights {table.concat(list, ", ")}`)
	end)
elseif part == "fly" then
	-- Hollowmere: from the ground up the wheel, on to the coaster, over the roofs, and out of the water again
	local function parkRoutes(go, onto)
		for _, case in
			{
				{ V(66, 88, 30), V(52, 92, 24) },
				{ V(-72, 90, -66), V(-86, 94, -74) },
				{ V(-60, 88, 76), V(-60, 94, 60) },
				{ V(200, 88, 40), V(180, 94, 40) },
			}
		do
			local out = go(`fallen at {case[1]}`, case[1], case[2], 2.5)
			check("the shore catches somebody who fell", out.at.Y > 101, out.at)
		end
		local up = go("plaza to the lowest gondola", V(2, 103.2, 14), V(15.5, 128.2, 4), 3)
		check("the wheel can be climbed from the plaza", up.off.Y > 122, up.off)
		up = go("gondola to gondola, up the wheel", V(42.4, 148.2, 0), V(58, 171.4, 3), 3)
		check("and on from there", up.off.Y > 168, up.off)
		onto("street to the station", V(-55, 103.2, -96), V(-55, 118.4, -118), 119)
		up = go("station roof to the tower's ring", V(-85, 138.2, -120), V(-136.2, 152.6, -152), 3)
		check("the drop tower is in reach from the station", up.off.Y > 145, up.off)
		onto("yard to the first deck", V(126, 103.2, -56), V(120, 114.6, -66), 115)
		onto("yard to a high deck", V(113, 103.2, -34), V(113, 144.6, -58.2), 145)
		onto("churchyard to the roof of the tower", V(-131, 103.2, -2), V(-131, 157, -40.1), 157)
		onto("midway to the carousel", V(22, 103.2, 150), V(40, 119.4, 150), 119)
		onto("up the helter-skelter", V(98, 103.2, 150), V(98, 143.8, 169.6), 144)
		local out = go("across the plaza under the wheel", V(0, 103.2, 34), V(0, 121, 0), 1, true)
		check("the lamp under the wheel gives speed", out.fastest > 55, out.fastest)
		out = go("over the north bridge", V(0, 103.2, -52), V(0, 127, -74), 1, true)
		check("so does the one over the bridge", out.fastest > 55, out.fastest)
		out = go("under the coaster", V(-20, 103.2, 90), V(-30, 141, 105), 1, true)
		check("and one near the track", out.fastest > 50, out.fastest)
	end
	-- The small maps: out of the water, over a bridge, through the middle, and up to where the high ground is
	local function duelRoutes(go, onto)
		if MAP == "DuelCity" then
			for _, case in { { V(44, 88, -20), V(30, 92, -20) }, { V(49, 88, 20), V(62, 92, 20) }, { V(4, 88, 52), V(4, 92, 34) } } do
				local out = go(`fallen at {case[1]}`, case[1], case[2], 2.5)
				check("a quay catches somebody who fell", out.at.Y > 101, out.at)
			end
			local out = go("over the bridge to the square", V(66, 103.2, 0), V(45, 123.8, 0), 1, true)
			check("the lantern over the bridge gives speed", out.fastest > 55, out.fastest)
			out = go("under the clock", V(26, 103.2, 0), V(0, 118, 0), 1, true)
			check("so does the one under the vault", out.fastest > 50, out.fastest)
			onto("square to the low roof", V(25, 103.2, -12), V(20, 122.8, -30), 124)
			onto("square to the high roof", V(20, 103.2, 14), V(20, 134.8, 34), 136)
			onto("low roof to the belfry", V(-30, 127.2, 32), V(-14.4, 143.4, 10), 144)
			onto("quay to the roof of the store", V(74, 103.2, 6), V(74, 122.8, 24), 124)
		else
			for _, case in { { V(46, 88, -20), V(62, 92, -20) }, { V(40, 88, 20), V(26, 92, 14) }, { V(18, 88, -66), V(8, 92, -62) } } do
				local out = go(`fallen at {case[1]}`, case[1], case[2], 2.5)
				check("the shore catches somebody who fell", out.at.Y > 99.5, out.at)
			end
			local out = go("over the bridge to the island", V(68, 103.2, 0), V(46, 122.9, 0), 1, true)
			check("the lamp over the bridge gives speed", out.fastest > 55, out.fastest)
			onto("island to the roof of the stall", V(20, 103.2, 6), V(20, 110.8, -13.8), 111)
			onto("shore up the helter-skelter", V(79, 103.2, -1), V(79, 143.8, -20.6), 144)
			local up = go("island to a gondola", V(8.4, 103.2, 1.2), V(2.4, 116.9, 9.3), 3)
			check("the wheel can be climbed from the island", up.off.Y > 112, up.off)
		end
	end
	group("routes, with a delay of 80 ms", {}, function()
		C.setEnabled(true)
		local me = H.join("Me", { scripts = true, ping = 0.08, jitter = 0.02 })
		H.clean("the client starts")
		local State, Intents = me:module("State"), me:module("Intents")
		local Move, Camera = me:module("Controllers", "MovementController"), me:module("Controllers", "CameraController")
		local f = H.barePlayer(me, 0, 45, "Greatsword")
		me:with(function()
			State.set("Match", { phase = "Active", joined = 2, needed = 2, inMatch = true, matchId = 1 })
		end)
		Engine.run(0.6)
		local caught = "nothing"
		local throw = G.throw
		G.throw = function(who, p, at)
			caught = `{p.Name} at {p.CFrame * at}`
			return throw(who, p, at)
		end
		local keys = Engine.Vector3.zero
		me.controls.GetMoveVector = function()
			return keys
		end
		local function press(down)
			me:with(function()
				Intents.Grapple:Fire(down)
			end)
		end
		local function look(target, held)
			for _ = 1, 40 do
				H.place(f, held, 0)
				me:with(function()
					local eye = Engine.clientCamera and Engine.clientCamera(me) or Workspace.CurrentCamera
					local way = target - eye.CFrame.Position
					local yaw, pitch = Camera.aim()
					local wantYaw = math.atan2(-way.X, -way.Z)
					local wantPitch = math.atan2(way.Y, math.sqrt(way.X ^ 2 + way.Z ^ 2))
					Camera.turn((yaw - wantYaw + math.pi) % (2 * math.pi) - math.pi, wantPitch - pitch)
				end)
				Engine.step()
			end
		end
		-- throws at a place, holds on until the rope ends by itself or for so long, and says where that led
		local function go(name, from, target, seconds, forward)
			press(false)
			keys = Engine.Vector3.zero
			H.place(f, V(0, 103.2, 45), 0) -- waits on safe ground
			f.humanoid.Health = 100
			Engine.run(RULES.CutCooldown + 0.2)
			look(target, from)
			me:forget()
			keys = if forward then V(0, 0, -1) else keys
			press(true)
			local out = { roped = false, fastest = 0 }
			for i = 1, math.floor(seconds * 60) do
				Engine.step()
				out.roped = out.roped or (Move.roped() and G.isRoped(f))
				out.fastest = math.max(out.fastest, f.root.AssemblyLinearVelocity.Magnitude)
				if i > 15 and not Move.roped() then
					break
				end
			end
			press(false)
			out.off = f.root.Position
			if not forward then -- over the edge: slows down, as anybody would who wants to stay there
				for _ = 1, 30 do
					local v = f.root.AssemblyLinearVelocity
					keys = if v.X ^ 2 + v.Z ^ 2 > 14 ^ 2 and (v.X * (target - from).X + v.Z * (target - from).Z) > 0
						then V(0, 0, 1)
						else Engine.Vector3.zero
					Engine.step()
				end
				keys = Engine.Vector3.zero
			end
			Engine.run(0.6)
			out.at = f.root.Position
			print(
				string.format("      %-38s up to %.0f studs/s, off at %s, then %s", name, out.fastest, tostring(out.off), tostring(out.at))
			)
			check(`{name}: a rope on both sides`, out.roped)
			check(`{name}: the server has nothing against it`, me.inbox.Correct == nil)
			return out
		end
		local function onto(name, from, target, height)
			local out = go(name, from, target, 3)
			check(`{name}: gets up there`, out.at.Y > height + 2.5, `{out.at}, the hook was in {caught}`)
		end
		if DUEL then
			duelRoutes(go, onto)
			H.clean("no errors")
			return
		elseif MAP == "Park" then
			parkRoutes(go, onto)
			H.clean("no errors")
			return
		end
		-- off a quay and falling: the edge finds the hook, looking level
		for _, case in
			{
				{ V(70, 88, -38), V(40, 92, -38) },
				{ V(-40, 90, 72), V(-40, 94, 40) },
				{ V(60, 90, 199), V(60, 94, 170) },
				{ V(200, 88, 40), V(170, 92, 40) },
			}
		do
			out = go(`fallen at {case[1]}`, case[1], case[2], 2.5)
			check("a quay catches somebody who fell", out.at.Y > 101, out.at)
		end
		onto("square to the first gallery", V(0, 103.2, 52), V(0, 140.8, 25), 142)
		onto("roof to the second gallery", V(-45, 184.2, 37), V(-24, 196.8, 16), 198)
		onto("roof to the belfry", V(-45, 184.2, 37), V(-24, 228.8, 20), 230)
		onto("alley to a roof in the old town", V(12, 103.2, -121), V(26, 134.6, -121), 136)
		onto("street to the railway", V(60, 103.2, -36), V(71, 133.2, -36), 134)
		onto("roof to the gantry crane", V(168, 151.2, 40), V(150, 153, 5), 154)
		onto("floor to floor on the building site", V(-90, 103.2, -63), V(-104, 131.4, -63), 132)
		onto("containers to the quay crane", V(-46, 129.2, 145), V(-52, 162.4, 173), 163)
		onto("ship back to the quay", V(60, 91.2, 214), V(60, 99, 194), 100)
		local out = go("along the south avenue", V(0, 103.2, 60), V(0, 127, 77), 0.9, true)
		check("a lantern over a bridge gives speed", out.fastest > 60, out.fastest)
		out = go("under the clock tower", V(0, 103.2, 38), V(0, 131, 0), 1, true)
		check("so does the one under the vault", out.fastest > 60, out.fastest)
		out = go("canal, over the railway arches", V(-10, 103.2, -58), V(40, 124, -77), 1, true)
		check("and the ones under the railway", out.fastest > 60, out.fastest)

		H.clean("no errors")
	end)
elseif part == "modes" then
	group("every mode finds its places", {}, function()
		local Motion = Engine.require(H.Shared.Util.ArenaMotion)
		check("it is the map", Engine.require(H.Shared.Place).map().id == MAP)
		check("nothing of the islands is left", not Engine.service("ServerStorage"):FindFirstChild("FlagIslands"))
		-- the hill: the square and the four plazas, with room for a fight on each
		for _, place in { { position = { 0, 100, 0 } }, table.unpack(Layout.outer) } do
			local at = vector(place.position, 3)
			local open = 0
			for i = 0, 35 do
				local a = math.rad(i * 10)
				open += if clear(at, at + V(math.cos(a) * 14, 0, math.sin(a) * 14)) then 1 else 0
			end
			check(`{place.name or "the square"} is open`, open >= 32, open)
		end
		-- each team needs places to begin near its own flag
		for side, flag in Layout.flags do
			local near = 0
			for _, spawn in Layout.spawns do
				near += if vector(spawn.position).X * math.sign(flag[1]) > 60 then 1 else 0
			end
			check(`team {side} has places to begin`, near >= 4, near)
			check(`flag {side} is inside`, not Motion.outside(Layout.bounds, vector(flag)))
		end
		check("no collapse where nothing can fall", not Engine.call(H.S.Arena.startEvent, "CentralCollapse"))
	end)
elseif part == "bots" then
	group("eight bots for ninety seconds", {}, function()
		C.setEnabled(true)
		local Bot = H.S.Bot
		local random = Engine.core.newRandom()
		local count = { swings = 0, hits = 0, out = 0, falls = 0, alone = 0 }
		local people, gone, still = {}, {}, {}
		local throw = G.throw
		G.throw = function(...)
			local ok = throw(...)
			count.swings += if ok then 1 else 0
			return ok
		end
		D.Damaged:Connect(function(_, from, dealt)
			count.hits += if from and dealt > 0 then 1 else 0
		end)
		D.Eliminated:Connect(function(e)
			count.out += 1
			count.falls += if e.cause == "RingOut" then 1 else 0
			count.alone += if e.killer then 0 else 1
			table.insert(gone, { at = Engine.now() + 2.5, victim = e.victim })
		end)
		local function spawn(p)
			local model = Engine.call(Bot.createCharacter, p)
			model:PivotTo(Engine.CFrame.new(vector(Layout.spawns[random:NextInteger(1, #Layout.spawns)].position, 3.2)))
			model.Parent = Workspace.Fighters
			F.protect(F.add(model, { id = p.id, name = p.name, player = nil, weapon = p.weapon }), 2)
		end
		for i = 1, 8 do
			local p = Bot.newParticipant()
			p.weapon = H.Weapons.Order[(i - 1) % 4 + 1]
			people[p.id] = p
			spawn(p)
		end
		local frames, high, stuck = 0, 0, {}
		local real = os.clock()
		for step = 1, 90 * 60 do
			Engine.step()
			if step % 15 == 0 then
				for _, f in F.all() do
					if f.alive then
						local p = f.root.Position
						frames += 1
						high += if p.Y > Layout.top + 10 then 1 else 0
						local was = still[f]
						if not was or (was.at - p).Magnitude > 6 then
							still[f] = { at = p, since = Engine.now() }
						elseif Engine.now() - was.since > 9 and not was.told then
							was.told = true
							table.insert(stuck, string.format("%.0f %.0f %.0f", p.X, p.Y, p.Z))
						end
					end
				end
			end
			for i = #gone, 1, -1 do
				if Engine.now() >= gone[i].at then
					local victim = table.remove(gone, i).victim
					F.remove(victim.id)
					victim.model:Destroy()
					spawn(people[victim.id])
				end
			end
		end
		print(`      {count.swings} ropes, {count.hits} hits, {count.out} out: {count.falls} fell, {count.alone} by themselves`)
		print(string.format("      %.0f%% of the time above the street; took %.0f s", high / frames * 100, os.clock() - real))
		print(`      stood in one place for long: {#stuck}: {table.concat(stuck, " | ")}`)
		check("they find each other and fight", count.hits >= 30, count.hits)
		check("they use the hook", count.swings >= 15, count.swings)
		check("few fall by their own fault", count.alone <= math.max(4, count.out * 0.3), `{count.alone} of {count.out}`)
		check("nobody is stuck for long", #stuck <= 3, #stuck)
	end)
end
H.done()
