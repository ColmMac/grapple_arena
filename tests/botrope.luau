--!nocheck
--[[
	lune run tests/botrope <part>      parts: fight-1, fight-2, fight-3, rescue, travel
	Bots on the grapple hook. fight: eight of them against each other, how much they use it and what comes of it. rescue: thrown over
	the edge. travel: places that cannot be walked to.
]]
local process = require("@lune/process")
local PARTS = { "fight-1", "fight-2", "fight-3", "rescue", "travel" }
local part = process.args[1]
if part == nil then
	local failed = false
	for _, each in PARTS do
		print(`== {each}`)
		local result = process.exec("lune", { "run", "tests/botrope", each }, { stdio = "inherit" })
		failed = failed or not result.ok
	end
	process.exit(if failed then 1 else 0)
end
assert(table.find(PARTS, part), `no such part: {part}. Parts: {table.concat(PARTS, ", ")}`)

local H = require("./harness")
local Engine, check, group = H.Engine, H.check, H.group
local V = Engine.Vector3.new
local NEEDS = { "BotService", "FighterService", "CombatService", "GrappleService", "KnockbackService" }
H.boot()
local F, C, D, G, Bot, K = H.S.Fighter, H.S.Combat, H.S.Damage, H.S.Grapple, H.S.Bot, H.S.Knockback
local Workspace = Engine.service("Workspace")
local Layout = Engine.require(H.Shared.ArenaLayout)
local ear = H.join("Ear")

local function spawn(p, at)
	local model = Engine.call(Bot.createCharacter, p)
	model:PivotTo(Engine.CFrame.new(at))
	model.Parent = Workspace.Fighters
	return F.add(model, { id = p.id, name = p.name, player = nil, weapon = p.weapon })
end
local function remove(f)
	F.remove(f.id)
	f.model:Destroy()
end
local levels = table.clone(H.Game.Bots.Skills)
local function skilled(level)
	-- every bot from now on is this good
	local all = H.Game.Bots.Skills
	for i = 1, #all do
		all[i] = levels[level]
	end
end

if part:sub(1, 5) == "fight" then
	group("eight bots with hooks for eighty seconds", NEEDS, function()
		C.setEnabled(true)
		local random = Engine.core.newRandom()
		local spawns = Workspace.Arena.Spawns:GetChildren()
		local count = { Swing = 0, Fly = 0, Pull = 0, Blocked = 0, Miss = 0, hits = 0, falls = 0, alone = 0, out = 0, fast = 0 }
		local kinds, people, gone = {}, {}, {}
		local throw, hook = G.throw, G.hook
		G.throw = function(...)
			local ok = throw(...)
			count.Swing += if ok then 1 else 0
			return ok
		end
		G.hook = function(...)
			local how = hook(...)
			count[how] = (count[how] or 0) + 1
			return how
		end
		D.Damaged:Connect(function(_, from, dealt, attack)
			if from and dealt > 0 then
				count.hits += 1
				kinds[attack or "?"] = (kinds[attack or "?"] or 0) + 1
			end
		end)
		C.FastHit:Connect(function()
			count.fast += 1
		end)
		D.Eliminated:Connect(function(e)
			count.out += 1
			count.falls += if e.cause == "RingOut" then 1 else 0
			count.alone += if e.killer then 0 else 1
			table.insert(gone, { at = Engine.now() + 2.5, victim = e.victim })
		end)
		local function place()
			return spawns[random:NextInteger(1, #spawns)].CFrame.Position + V(0, 3, 0)
		end
		for i = 1, 8 do
			local p = Bot.newParticipant()
			p.weapon = H.Weapons.Order[(i - 1) % 4 + 1]
			people[p.id] = p
			F.protect(spawn(p, place()), 2)
		end
		local air, roped, frames, longest = 0, 0, 0, 0
		local since = {}
		local real = os.clock()
		for _ = 1, 80 * 60 do
			Engine.step()
			for _, f in F.all() do
				if f.alive then
					local p = f.root.Position
					assert(p == p, "a bot is nowhere")
					frames += 1
					air += if f.humanoid.FloorMaterial == Engine.Enum.Material.Air then 1 else 0
					if G.isRoped(f) then
						roped += 1
						since[f] = (since[f] or 0) + 1 / 60
						longest = math.max(longest, since[f])
					else
						since[f] = nil
					end
				end
			end
			for i = #gone, 1, -1 do
				if Engine.now() >= gone[i].at then
					local victim = table.remove(gone, i).victim
					remove(victim)
					F.protect(spawn(people[victim.id], place()), 2)
				end
			end
		end
		local text = {}
		for _, list in { count, kinds } do
			for name, n in list do
				table.insert(text, `{name} {n}`)
			end
		end
		table.sort(text)
		print("  " .. table.concat(text, ", "))
		print(
			string.format(
				"  %.0f%% of the time on a rope, %.0f%% in the air, longest rope %.1f s; took %.1f s",
				roped / frames * 100,
				air / frames * 100,
				longest,
				os.clock() - real
			)
		)
		local used = count.Swing + count.Fly + count.Pull
		check("they use the hook a lot", used >= 40, used)
		check("on points and on each other", count.Swing >= 10 and count.Fly + count.Pull >= 5, `{count.Swing} {count.Fly} {count.Pull}`)
		check("they strike from the rope", (kinds.Strike or 0) + (kinds.RopeMove or 0) >= 3, `{kinds.Strike} {kinds.RopeMove}`)
		check("some of it at speed", count.fast >= 1, count.fast)
		check("they still fight on foot", (kinds.Light or 0) + (kinds.Heavy or 0) + (kinds.Charged or 0) >= 15, kinds.Light)
		check("few fall by their own fault", count.alone <= math.max(3, count.out * 0.25), `{count.alone} of {count.out}`)
		check("others see slides and second jumps", #H.fx(ear, "Slide") > 0 and #H.fx(ear, "AirJump") > 0)
	end)
elseif part == "rescue" then
	group("thrown over the edge", NEEDS, function()
		C.setEnabled(true)
		local rates = {}
		for _, level in { 3, 1 } do
			skilled(level)
			local saved, tried = 0, 24
			for i = 1, tried, 6 do
				local list = {}
				for j = 0, 5 do
					local p = Bot.newParticipant()
					p.weapon = "Spear"
					local a = math.rad((i + j) * 360 / tried)
					local way = V(math.cos(a), 0, math.sin(a))
					local f = spawn(p, way * 45 + V(0, H.STAND, 0))
					F.protect(f, 1e6)
					list[f] = way
				end
				Engine.run(0.1)
				for f, way in list do
					K.launch(f, way * 85 + V(0, 32, 0), 0)
				end
				Engine.run(4.5)
				for f in list do
					saved += if f.alive and f.root.Position.Y > 84 then 1 else 0
					remove(f)
				end
			end
			rates[level] = saved / tried
			print(`  skill {level}: {saved} of {tried} came back`)
		end
		check("a good bot nearly always saves itself", rates[3] >= 0.7, rates[3])
		check("a bad one not better", rates[1] >= 0.3 and rates[1] <= rates[3] + 0.15, rates[1])
	end)
elseif part == "travel" then
	group("places without a road", NEEDS, function()
		C.setEnabled(true)
		skilled(3)
		local target = H.join("Target")
		local function try(name, from, to, seconds)
			local d = H.barePlayer(target, to.X, to.Z, "Spear")
			H.place(d, to, 0)
			local p = Bot.newParticipant()
			p.weapon = "Greatsword"
			local b = spawn(p, from)
			local best, start = math.huge, Engine.now()
			while Engine.now() - start < seconds and best >= 13 and b.alive do
				H.place(d, to, 0)
				d.humanoid.Health = 100
				Engine.step()
				best = math.min(best, (b.root.Position - to).Magnitude)
			end
			check(
				`{name}: gets there`,
				best < 13,
				`nearest {math.round(best)} studs, {if b.alive then "ended at " .. tostring(b.root.Position) else "fell"}`
			)
			print(`  {name}: {string.format("%.1f", Engine.now() - start)} s`)
			remove(b)
			F.remove(target.id)
		end
		local function on(island)
			return V(island.position[1], island.position[2] + 3.2, island.position[3])
		end
		try("across the arena", V(76, H.STAND, 76), V(-76, H.STAND, -76), 14)
		try("up onto a high platform", V(0, H.STAND, 30), on(Layout.elevated[2]), 20)
		try("off a rock", on(Layout.perches[1]), V(20, H.STAND, 0), 25)
		try("off a low rock", on(Layout.perches[9]), V(20, H.STAND, 0), 25)
		try("out to a rock", V(85, H.STAND, 85), on(Layout.perches[5]), 25)
	end)
end
H.done()
