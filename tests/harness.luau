--[[
	Shared by the tests that run the whole game: boots the built place in the imitated engine, and helpers to get people
	into a match and into positions. A group of checks that depends on a part of the game that is still a stub is
	reported as waiting, not as failed.
]]
local fs = require("@lune/fs")
local process = require("@lune/process")
local Engine = require("./engine") :: any
local buildArena = require("./engine/arena") :: any

local H = { Engine = Engine, passed = 0, failed = 0, waiting = 0, failures = {} :: { string } }
local V, CF = Engine.Vector3.new, Engine.CFrame
local BUILD = process.env.PLACE or "build/GrappleArena.rbxl"

function H.check(name: string, ok: any, info: any?): boolean
	if ok then
		H.passed += 1
		if process.env.VERBOSE then
			print("  ok   " .. name)
		end
	else
		H.failed += 1
		local text = `  FAIL {name}{if info == nil then "" else "  -> " .. tostring(info)}`
		table.insert(H.failures, text)
		print(text)
	end
	return ok and true or false
end
function H.section(name: string)
	print(name)
end

-- options.patch: { GameConfig = "lua that runs before the module returns", ... }
-- options.duel: how many on each side; the server is then one for duels, with the small islands unless `map` names another
-- options.map: the only map, see MapConfig; the islands unless a test asks for another. "Vote": as in the game
-- options.tutorial: new players begin with the tutorial, as in the game
-- options.nonstop: matches with bots run without anybody, as in the game. Off unless asked for: most tests put their own
-- fighters into an empty arena, where a match that begins by itself would be in the way.
-- options.fast (default true): short waits between matches and no arena events, so that a test is about one thing
-- options.poses (default 5): real clients pose the bodies only every so many frames. All of the code still runs, but its
-- CFrames, native in Roblox and slow here, no longer take most of a test's time. 1 = every frame, as in the game.
function H.boot(options: any?)
	local o = options or {}
	Engine.loadPlace(BUILD)
	if o.duel then
		Engine.service("Workspace"):SetAttribute("Kind", "Duel")
		Engine.service("Workspace"):SetAttribute("TeamSize", o.duel)
	end
	Engine.service("Workspace"):SetAttribute("Map", o.map or "Islands")
	for _, name in if o.map and not o.duel then {} else { "CityArena", "ParkArena" } do
		local other = Engine.service("ServerStorage"):FindFirstChild(name)
		if other then
			other:Destroy() -- only the menu would show it, and its two thousand parts take time; tests/maps looks at that
		end
	end
	if not o.tutorial then -- everybody in these tests is new
		Engine.service("Workspace"):SetAttribute("Tutorial", "Off")
	end
	local every = o.poses or 5
	if every > 1 then
		Engine.patches.AnimationController = function(source)
			local from, to = source:find("RunService.PreSimulation:Connect(update)", 1, true)
			assert(from, "cannot slow down the poses: AnimationController.start has changed")
			return source:sub(1, from - 1)
				.. "local frames, passed = 0, 0 RunService.PreSimulation:Connect(function(dt) frames += 1 passed += dt "
				.. `if frames % {every} == 0 then update(passed) passed = 0 end end)`
				.. source:sub(to + 1)
		end
	end
	local workspace = Engine.service("Workspace")
	if not workspace:FindFirstChild("Arena") then
		buildArena()
		H.standIn = true
	end
	local patches = table.clone(o.patch or {})
	if o.fast ~= false then
		patches.GameConfig = [[
			local m = GameConfig.Match
			m.MapVote, m.MapVoteShort, m.MapShow = 5, 1, 1
			m.Intermission, m.WeaponSelect, m.WeaponSelectShort, m.Countdown, m.Ending, m.Results = 2, 6, 1, 2, 1, 2
			m.MinPlayers, m.SpawnProtection, m.RespawnDelay = 2, 0.5, 1
			GameConfig.Bots.Enabled = false
		]] .. (patches.GameConfig or "")
		patches.ArenaConfig = "ArenaConfig.Events.Enabled = false ArenaConfig.Vent.Every = 1e6 " .. (patches.ArenaConfig or "")
	end
	if not o.nonstop then
		patches.GameConfig = "GameConfig.Bots.KeepPlaying = false " .. (patches.GameConfig or "")
	end
	-- always the same kind of match, unless a test asks for another
	patches.ModeConfig = `ModeConfig.Order = \{ "{o.mode or "FFA"}" \} ` .. (patches.ModeConfig or "")
	for name, code in patches do
		Engine.patches[name] = function(source)
			local at = source:match(".*()\nreturn [%w_]+%s*$")
			assert(at, `cannot patch {name}: it does not end with "return {name}"`)
			return source:sub(1, at) .. "do " .. code:gsub("\n", " ") .. " end" .. source:sub(at)
		end
	end
	local Shared = Engine.service("ReplicatedStorage").Shared
	H.Shared = Shared
	H.Game = Engine.require(Shared.GameConfig)
	H.Weapons = Engine.require(Shared.WeaponConfig)
	H.Arena = Engine.require(Shared.ArenaConfig)
	H.Progression = Engine.require(Shared.ProgressionConfig)
	H.Swing = Engine.require(Shared.Util.Swing)
	Engine.startServer()
	Engine.run(1)
	H.clean("the server starts")
end

-- Services by short name: H.S.Combat is CombatService
H.S = setmetatable({}, {
	__index = function(self, name)
		local module = Engine.service("ServerScriptService").Server.Services:FindFirstChild(name .. "Service")
			or Engine.service("ServerScriptService").Server.Services:FindFirstChild(name)
		assert(module, `no service {name}`)
		local value = Engine.require(module)
		rawset(self, name, value)
		return value
	end,
}) :: any

local function isStub(name: string): boolean
	local function look(root: any): any
		for _, d in root:GetDescendants() do
			if d.ClassName == "ModuleScript" and d.Name == name then
				return d
			end
		end
		return nil
	end
	local module = look(Engine.service("ServerScriptService"))
		or look(Engine.service("StarterPlayer"))
		or look(Engine.service("ReplicatedStorage"))
	return module == nil or module.Source:sub(1, 200):find("%-%- STUB") ~= nil
end
H.isStub = isStub
-- Runs a group of checks if the parts it needs are there
function H.group(name: string, needs: { string }, f: () -> ())
	local missing = {}
	for _, part in needs do
		if isStub(part) then
			table.insert(missing, part)
		end
	end
	print(name)
	if #missing > 0 then
		H.waiting += 1
		print(`  WAITS for {table.concat(missing, ", ")}`)
		return
	end
	local ok, problem = xpcall(f, function(text)
		return `{text}\n{debug.traceback()}`
	end)
	Engine.core.enter(Engine.core.SERVER) -- an error may have left us in the shoes of a client
	if not ok then
		H.check(`{name}: the test ran to its end`, false, problem)
	end
	H.clean(name)
end
-- No script may have failed since the last time this was asked
function H.clean(name: string)
	local errors = Engine.errors
	H.check(`{name}: no script errors`, #errors == 0, if #errors > 0 then `{#errors} error(s): {errors[1]}` else nil)
	table.clear(errors)
	for i = #Engine.warnings, 1, -1 do
		local text = Engine.warnings[i]
		if text:find("did not load") or text:find(" failed:") or text:find("is missing") then
			H.check(text, false)
			table.remove(Engine.warnings, i)
		end
	end
end
function H.done()
	print(`{H.passed} passed, {H.failed} failed, {H.waiting} groups waiting for a part of the game`)
	if H.failed > 0 then
		process.exit(1)
	end
end

-- people --------------------------------------------------------------------------------------------------------
local nextId = 100
function H.join(name: string, options: any?)
	nextId += 1
	local client = Engine.join(name, nextId, options)
	client.id = nextId
	client.seq = 0
	Engine.run(0.5)
	return client
end
function H.phase(): string
	return H.S.Match.phase()
end
function H.waitPhase(name: string, limit: number?): boolean
	return Engine.untilTrue(limit or 60, function()
		return H.phase() == name
	end)
end
-- Everybody signs up, picks a weapon and waits for the start. weapons: client -> weapon id
function H.start(clients: { any }, weapons: { [any]: string }?)
	for _, client in clients do
		client:send("JoinMatch")
	end
	if not H.check("weapon selection opens", H.waitPhase("WeaponSelect", 60), H.phase()) then
		return false
	end
	Engine.run(0.2)
	for i, client in clients do
		client:send("SelectWeapon", weapons and weapons[client] or H.Weapons.Order[(i - 1) % 4 + 1], true)
	end
	if not H.check("the fight starts", H.waitPhase("Active", 40), H.phase()) then
		return false
	end
	for _, client in clients do
		Engine.untilTrue(5, function()
			return H.S.Fighter.ofPlayer(client.player) ~= nil
		end)
	end
	Engine.run(H.Game.Match.SpawnProtection + 0.1)
	return true
end
function H.fighter(client: any): any
	return H.S.Fighter.ofPlayer(client.player)
end

-- Fighters without a match, for tests of fighting alone. A player's character is loaded and registered as SpawnService would.
function H.bare(id: number, x: number, z: number, weapon: string?, yaw: number?): any
	local model = Engine.call(function()
		local Players = Engine.service("Players")
		return Players:CreateHumanoidModelFromDescription(
			Engine.serverEnv.Instance.new("HumanoidDescription"),
			Engine.Enum.HumanoidRigType.R15
		)
	end)
	model.Name = `Bare{id}`
	model:PivotTo(CF.new(x, H.STAND, z) * CF.Angles(0, yaw or 0, 0))
	model.Parent = Engine.service("Workspace").Fighters
	-- BotService gives a mind to every fighter that arrives without a player; this one is to stand still
	local fighter =
		H.S.Fighter.add(model, { id = id, name = model.Name, player = Engine.clients[1].player, weapon = weapon or "Greatsword" })
	fighter.player = nil
	return fighter
end
function H.barePlayer(client: any, x: number, z: number, weapon: string): any
	Engine.call(function()
		client.player:LoadCharacter()
	end)
	local model = client:character()
	model:PivotTo(CF.new(x, H.STAND, z))
	model.Parent = Engine.service("Workspace").Fighters
	return H.S.Fighter.add(model, { id = client.id, name = client.name, player = client.player, weapon = weapon })
end
function H.removeAll()
	for _, f in table.clone(H.S.Fighter.all()) do
		H.S.Fighter.remove(f.id)
		f.model:Destroy()
	end
	for _, model in Engine.service("Workspace").Fighters:GetChildren() do
		model:Destroy()
	end
end

-- positions -------------------------------------------------------------------------------------------------------
H.STAND = 103.2 -- height of a root part standing on the arena
function H.yawTo(from: any, to: any): number
	return H.Swing.yawOf(to - from)
end
-- Puts a fighter somewhere, at rest, unhurt and ready
function H.place(fighter: any, position: any, yaw: number?)
	local cf = CF.new(position) * CF.Angles(0, yaw or fighter.yaw, 0)
	fighter.root.CFrame = cf
	fighter.root.AssemblyLinearVelocity = V(0, 0, 0)
	fighter.yaw = yaw or fighter.yaw
	H.S.Movement.placed(fighter)
end
-- Waits until a fighter may act again, then makes it as new
function H.fresh(...: any)
	local list = { ... }
	Engine.untilTrue(4, function()
		for _, f in list do
			if f.alive and f.state ~= "Idle" then
				return false
			end
		end
		return true
	end)
	for _, f in list do
		f.humanoid.Health = H.Game.Fighter.Health
		f.guard = H.Game.Guard.Max
		f.protectedUntil, f.invulnerableUntil = 0, 0
	end
end

-- requests, the way CombatController sends them -----------------------------------------------------------------------
function H.light(client: any, angle: number, yaw: number, pitch: number?)
	client.seq += 1
	client:send("Attack", "Light", angle, yaw, pitch or 0, client.seq)
	return client.seq
end
function H.press(client: any, kind: string, angle: number, yaw: number)
	client.seq += 1
	client:send("Attack", kind, angle, yaw, 0, client.seq)
	return client.seq
end
function H.special(client: any, angle: number, yaw: number)
	client.seq += 1
	client:send("Special", angle, yaw, 0, client.seq)
	return client.seq
end
function H.dash(client: any, direction: any)
	client.seq += 1
	client:send("Dash", direction, client.seq)
	return client.seq
end
function H.block(client: any, down: boolean, yaw: number)
	client:send("Block", down, yaw)
end

-- what a client was told: H.fx(client, "Hit", function(fx) return fx.to == id end) ---------------------------------------
function H.fx(client: any, kind: string, filter: ((any) -> boolean)?): { any }
	local out = {}
	for _, args in client.inbox.CombatFx or {} do
		local fx = args[1]
		if fx.k == kind and (filter == nil or filter(fx)) then
			table.insert(out, fx)
		end
	end
	return out
end
function H.hitsOn(client: any, id: number): { any }
	return H.fx(client, "Hit", function(fx)
		return fx.to == id
	end)
end
function H.row(id: number): any
	for _, row in H.S.Score.rows() do
		if row.id == id then
			return row
		end
	end
	return nil
end
function H.near(a: number, b: number, e: number): boolean
	return math.abs(a - b) <= e
end
H.read = fs.readFile
return H
