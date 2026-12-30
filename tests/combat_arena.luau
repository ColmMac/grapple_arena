--!nocheck
-- lune run tests/combat_arena     what bots do when the arena falls apart under them. Uses the real ArenaService.

local H = require("./harness")
local Engine, check, group = H.Engine, H.check, H.group
local V = Engine.Vector3.new

H.boot({ patch = { ArenaConfig = "for _, e in ArenaConfig.Events.List do e.warning, e.duration = 5, 9 end" } })
H.join("Ear") -- somebody has to be in the server for H.bare
local F, C, Bot = H.S.Fighter, H.S.Combat, H.S.Bot
local workspace = Engine.service("Workspace")
local Layout = Engine.require(H.Shared.ArenaLayout)
local lost = {}
H.S.Damage.Eliminated:Connect(function(e)
	table.insert(lost, e.victim.id)
end)

-- Bots who cannot hurt each other, so that whoever falls has fallen through their own fault
local function bot(at, weapon)
	local who = Bot.newParticipant()
	local model = Engine.call(Bot.createCharacter, who)
	model:PivotTo(Engine.CFrame.new(at))
	model.Parent = workspace.Fighters
	local fighter = F.add(model, { id = who.id, name = who.name, player = nil, weapon = weapon or "Spear" })
	F.protect(fighter, 1e6)
	return fighter
end
local function flat(f)
	local p = f.root.Position
	return V(p.X, 0, p.Z)
end
local function over(id)
	return Engine.untilTrue(40, function()
		return workspace:GetAttribute("ArenaEvent") == nil
	end) or check(`{id} ends`, false)
end
local function clear()
	H.removeAll()
	table.clear(lost)
	Engine.run(0.2)
end

group("bots leave ground that is about to go", { "BotService", "ArenaService", "CombatService" }, function()
	C.setEnabled(true)
	local core = Layout.centre.core

	local bots = {}
	for i = 1, 8 do
		local a = i * math.pi / 4
		bots[i] = bot(V(math.cos(a) * (3 + i), H.STAND, math.sin(a) * (3 + i)))
	end
	Engine.run(0.3)
	check("a collapse starts", H.S.Arena.startEvent("CentralCollapse"))
	Engine.run(4.5)
	local inside = 0
	for _, f in bots do
		-- flying over it on a rope or in a jump is safe enough; whoever comes down in it is counted below
		local over = f.alive and flat(f).Magnitude < core
		local stands = f.humanoid.FloorMaterial ~= Engine.Enum.Material.Air
		inside += if over and stands then 1 else 0
	end
	check("nobody is left on the core when it falls", inside == 0, inside)
	local deepest = math.huge
	for _ = 1, 9 * 60 do
		Engine.step()
		for _, f in bots do
			deepest = if f.alive then math.min(deepest, flat(f).Magnitude) else deepest
		end
	end
	check("and nobody walks into the hole", #lost == 0, `{#lost} fell`)
	print(`  the nearest anybody came to the middle: {math.round(deepest * 10) / 10} studs, the hole reaches to {core}`)
	over("the collapse")
	clear()

	bots = {}
	for i, high in Layout.elevated do
		-- two on each, busy with each other: alone they would leave anyway
		bots[2 * i - 1] = bot(V(high.position[1] - 3, high.position[2] + 3.2, high.position[3]), "DualDaggers")
		bots[2 * i] = bot(V(high.position[1] + 3, high.position[2] + 3.2, high.position[3]), "DualDaggers")
	end
	Engine.run(0.3)
	check("the platforms begin to fall", H.S.Arena.startEvent("FallingPlatforms"))
	over("falling platforms")
	check("nobody goes down with a high platform", #lost == 0, `{#lost} of {#bots} fell`)
	clear()

	local back = 0
	for _, vent in Layout.vents do
		-- somebody to fight stands on the vent and stays there
		local bait = H.bare(-900, vent.position[1], vent.position[3], "DualDaggers")
		F.protect(bait, 1e6)
		local f = bot(V(vent.position[1] + 2, H.STAND, vent.position[3] + 2), "DualDaggers")
		Engine.run(1)
		local model = workspace.Arena.Vents[vent.name]
		model:SetAttribute("Warning", true)
		Engine.run(1.4)
		local away = (flat(f) - V(vent.position[1], 0, vent.position[3])).Magnitude
		check(`{vent.name}: gone before it erupts`, f.alive and away > vent.radius, away)
		Engine.run(1)
		away = (flat(f) - V(vent.position[1], 0, vent.position[3])).Magnitude
		check(`{vent.name}: and stays away`, f.alive and away > vent.radius, away)
		model:SetAttribute("Warning", nil)
		-- on foot or on a rope, which may take a detour
		back += if Engine.untilTrue(3, function()
				return (flat(f) - V(vent.position[1], 0, vent.position[3])).Magnitude < vent.radius + 2
			end)
			then 1
			else 0
		clear()
	end
	check("they come back to the fight afterwards", back >= 3, `{back} of {#Layout.vents}`)
end)

group("bots notice holes", { "BotService", "CombatService" }, function()
	-- three planks in the middle of a bridge stop holding, without a word from anybody
	local bridge = Layout.bridges[1]
	local angle = math.rad(bridge.angle)
	local way = V(math.cos(angle), 0, math.sin(angle))
	local gone = {}
	for i = 4, 6 do
		for _, part in workspace.Arena.Bridges[bridge.name][`Plank{i}`]:GetDescendants() do
			if part:IsA("BasePart") and part.CanCollide then
				part.CanCollide = false
				table.insert(gone, part)
			end
		end
	end
	check("the bridge has a hole", #gone >= 3, #gone)
	bot(way * (bridge.to + 8) + V(0, H.STAND, 0))
	bot(way * (bridge.from - 8) + V(0, H.STAND, 0))
	Engine.run(12)
	check("nobody walks into it", #lost == 0, #lost)
	for _, part in gone do
		part.CanCollide = true
	end
	clear()

	-- standing on something that goes at once
	local f = bot(way * (bridge.from + 12) + V(0, H.STAND, 0))
	Engine.run(0.5)
	check("a whole bridge is walked on", f.alive)
	clear()
end)

group("bots need none of this", { "BotService", "CombatService" }, function()
	-- an arena without vents, events or ArenaService.isSafe
	local vents, isSafe = workspace.Arena.Vents, H.S.Arena.isSafe
	vents.Parent = nil
	H.S.Arena.isSafe = nil
	bot(V(10, H.STAND, 10))
	bot(V(-10, H.STAND, 10))
	Engine.run(3)
	check("they still stand", #lost == 0, #lost)
	vents.Parent = workspace.Arena
	H.S.Arena.isSafe = isSafe
	clear()
end)
H.done()
