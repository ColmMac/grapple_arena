--!nocheck
--[[
	lune run tests/health <part>      parts: islands, city, park, duel-islands, duel-city, duel-park
	The health pads of each map: where they are, whom they heal, how they recharge, what a client shows, and bots that need one.
]]
local process = require("@lune/process")
local PARTS = { "islands", "city", "park", "duel-islands", "duel-city", "duel-park" }
local part = process.args[1]
if part == nil then
	local failed = false
	for _, each in PARTS do
		print(`== {each}`)
		local result = process.exec("lune", { "run", "tests/health", each }, { stdio = "inherit" })
		failed = failed or not result.ok
	end
	process.exit(if failed then 1 else 0)
end
assert(table.find(PARTS, part), `no such part: {part}. Parts: {table.concat(PARTS, ", ")}`)

local H = require("./harness")
local Engine, check, group = H.Engine, H.check, H.group
local V = Engine.Vector3.new
local DUEL = part:sub(1, 5) == "duel-"
local MAPS = {
	islands = "Islands",
	city = "City",
	park = "Park",
	["duel-islands"] = "Duel",
	["duel-city"] = "DuelCity",
	["duel-park"] = "DuelPark",
}
H.boot({ map = MAPS[part], duel = if DUEL then 1 else nil })
local Workspace = Engine.service("Workspace")
local Layout = Engine.require(H.Shared.ArenaLayout)
local RULES = H.Arena.HealthPad
local arena = Workspace.Arena
local ann = H.join("Ann", { scripts = true })
local UP = V(0, 3.2, 0)

local function at(place)
	return V(place.position[1], place.position[2], place.position[3])
end
local first = Layout.healthPads[1]
local model = arena.HealthPads[first.name]
local function heals()
	local list = {}
	for _, args in ann.inbox.ArenaFx or {} do
		if args[1].k == "Heal" then
			table.insert(list, args[1])
		end
	end
	return list
end

group("where they are", { "ArenaService" }, function()
	local solid = Engine.serverEnv.RaycastParams.new()
	solid.RespectCanCollide = true
	solid.FilterDescendantsInstances = { Workspace.Fighters }
	local count = #Layout.healthPads
	check("a few, not many", if DUEL then count == 2 else count >= 3 and count <= 6, count)
	for _, place in Layout.healthPads do
		local middle = at(place)
		for i = 0, 8 do
			local r = if i == 8 then 0 else place.radius + 0.3
			local spot = middle + V(math.cos(i * math.pi / 4) * r, 3, math.sin(i * math.pi / 4) * r)
			local under = Workspace:Raycast(spot, V(0, -6, 0), solid)
			check(
				`{place.name} lies on flat ground, side {i}`,
				under and math.abs(under.Position.Y - middle.Y) < 0.2,
				under and under.Position.Y
			)
		end
		local width = place.radius * 2
		local inside = Workspace:GetPartBoundsInBox(Engine.CFrame.new(middle + V(0, 4, 0)), V(width, 6, width))
		for i = #inside, 1, -1 do
			if not inside[i].CanCollide or inside[i]:FindFirstAncestor("Fighters") then
				table.remove(inside, i)
			end
		end
		check(`{place.name} has room above it`, #inside == 0, inside[1] and inside[1].Name)
		for _, list in { Layout.spawns, Layout.pads, Layout.vents } do
			for _, other in list do
				local away = (at(other) - middle).Magnitude
				check(`{place.name} keeps clear of {other.name}`, away > place.radius + (other.radius or 6) + 1, away)
			end
		end
	end
end)

group("whom they heal", { "ArenaService", "DamageService" }, function()
	local f = H.barePlayer(ann, 0, 45, "Spear")
	Engine.run(0.3)
	local on = at(first) + UP
	H.place(f, on)
	Engine.run(0.3)
	check("nothing happens to somebody unhurt", #heals() == 0 and model:GetAttribute("ReadyAt") == nil)

	f.humanoid.Health = 30
	Engine.run(0.2)
	check("somebody hurt is healed", H.near(f.humanoid.Health, 30 + RULES.Heal, 0.01), f.humanoid.Health)
	check("everybody is told once", #heals() == 1 and heals()[1].id == f.id and heals()[1].amount == RULES.Heal, #heals())
	f.humanoid.Health = 30
	Engine.run(RULES.Recharge - 1.5)
	check("not again while it recharges", f.humanoid.Health == 30, f.humanoid.Health)
	Engine.run(2)
	check("again afterwards", H.near(f.humanoid.Health, 30 + RULES.Heal, 0.01), f.humanoid.Health)

	-- the first one is recharging now: the others are not
	local second = Layout.healthPads[2]
	local other = arena.HealthPads[second.name]
	check("using one leaves the others ready", model:GetAttribute("ReadyAt") ~= nil and other:GetAttribute("ReadyAt") == nil)
	Engine.run(5)
	H.place(f, at(second) + UP)
	f.humanoid.Health = 30
	Engine.run(0.2)
	check("another pad heals the same person meanwhile", H.near(f.humanoid.Health, 30 + RULES.Heal, 0.01), f.humanoid.Health)
	local apart = (other:GetAttribute("ReadyAt") or 0) - model:GetAttribute("ReadyAt")
	check("each recharges in its own time", apart > 4, apart)
	H.place(f, on)

	H.S.Arena.reset()
	check("a new match begins with full pads", model:GetAttribute("ReadyAt") == nil)
	f.humanoid.Health = 90
	Engine.run(0.2)
	check("never more than full", f.humanoid.Health == 100 and heals()[#heals()].amount == 10, f.humanoid.Health)

	H.S.Arena.reset()
	local g = H.bare(-7, 0, 0, "Greatsword")
	H.place(g, on + V(1, 0, 0))
	f.humanoid.Health, g.humanoid.Health = 60, 20
	Engine.run(0.2)
	check("of two it takes the one who is worse off", g.humanoid.Health == 20 + RULES.Heal and f.humanoid.Health == 60)

	H.S.Arena.reset()
	H.place(g, on + V(30, 40, 0))
	H.place(f, on + V(0, RULES.Reach, 0))
	f.humanoid.Health = 50
	Engine.step()
	check("not from high above", f.humanoid.Health == 50)
	H.S.Damage.eliminate(f, "Health")
	check("the dead are not healed", H.S.Damage.heal(f, 50) == 0 and f.humanoid.Health <= 0)
	H.removeAll()
	H.S.Arena.reset()
end)

group("what one sees", { "HealthPadController" }, function()
	local camera = Workspace.CurrentCamera
	local function look()
		local lit, disc, cross = 0, nil, nil
		ann:with(function()
			for _, segment in model.Ring:GetChildren() do
				lit += if segment.Material == Engine.Enum.Material.Neon then 1 else 0
			end
			disc, cross = model.Disc.Material == Engine.Enum.Material.Neon, model.CrossUp.Transparency
		end)
		return lit, disc, cross
	end
	local f = H.barePlayer(ann, 0, 45, "Spear")
	H.place(f, at(first) + UP)
	Engine.run(1)
	local lit, disc, cross = look()
	check("ready: all lit", lit == 24 and disc and cross == 0, `{lit} {disc} {cross}`)
	f.humanoid.Health = 40
	Engine.run(0.3)
	lit, disc, cross = look()
	check("used: dark, with an empty bar", lit == 0 and not disc and cross == 1, `{lit} {disc} {cross}`)
	Engine.run(RULES.Recharge / 2)
	lit, disc = look()
	check("half way: half a bar", math.abs(lit - 12) <= 1 and not disc, lit)
	f.humanoid.Health = 100
	Engine.run(RULES.Recharge / 2 + 0.3)
	lit, disc, cross = look()
	check("ready again", lit == 24 and disc and cross == 0, `{lit} {disc} {cross}`)
	H.removeAll()
	H.S.Arena.reset()
end)

-- On the islands of duels they lie on the high rocks, and bots only look on their own level
group("bots", { "BotService", "CombatService" }, function()
	if part == "duel-islands" then
		return
	end
	H.S.Combat.setEnabled(true)
	local healed = 0
	for i = 1, 4 do
		local who = H.S.Bot.newParticipant()
		local body = Engine.call(H.S.Bot.createCharacter, who)
		-- on the far side of the same open ground
		body:PivotTo(Engine.CFrame.new(at(first) + UP + (if part == "city" then V(-14, 0, 16) else V(0, 0, 25))))
		body.Parent = Workspace.Fighters
		local f = H.S.Fighter.add(body, { id = who.id, name = who.name, player = nil, weapon = "Spear" })
		f.humanoid.Health = 25
		healed += if Engine.untilTrue(12, function()
				return f.humanoid.Health > 25
			end)
			then 1
			else 0
		H.removeAll()
		H.S.Arena.reset()
	end
	check("a badly hurt bot fetches health", healed >= 3, `{healed} of 4`)
end)
H.done()
