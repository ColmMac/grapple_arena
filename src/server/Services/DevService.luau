--!strict
--[[
	Commands for testing in Studio. In the live game this module does nothing at all.

	Two ways in:
	  a client:      Net.send("Dev", "dummy Spear 8")
	  server code:   workspace:SetAttribute("Dev", "dummy Spear 8")     for scripts that drive Studio; acts for the first player
	Several commands at once: "fight Spear; dummy; print". Fighting without a match: fight. A match: "phase Active". The answer is printed, sent to the player as a notice, and left in
	the workspace attribute DevAnswer. All commands: the table at the end, or "help".
]]
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ArenaService = require(script.Parent.ArenaService)
local BotService = require(script.Parent.BotService)
local CombatService = require(script.Parent.CombatService)
local DamageService = require(script.Parent.DamageService)
local DataService = require(script.Parent.DataService)
local DuelRules = require(ReplicatedStorage.Shared.Util.DuelRules)
local DuelService = require(script.Parent.DuelService)
local FighterService = require(script.Parent.FighterService)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local GrappleService = require(script.Parent.GrappleService)
local MatchService = require(script.Parent.MatchService)
local ModeConfig = require(ReplicatedStorage.Shared.ModeConfig)
local ModeService = require(script.Parent.ModeService)
local Place = require(ReplicatedStorage.Shared.Place)
local MovementService = require(script.Parent.MovementService)
local Net = require(ReplicatedStorage.Shared.Net)
local Ranks = require(ReplicatedStorage.Shared.Util.Ranks)
local ProgressionConfig = require(ReplicatedStorage.Shared.ProgressionConfig)
local ProgressionRules = require(ReplicatedStorage.Shared.Util.ProgressionRules)
local SpawnService = require(script.Parent.SpawnService)
local Swing = require(ReplicatedStorage.Shared.Util.Swing)
local Types = require(ReplicatedStorage.Shared.Types)
local TutorialService = require(script.Parent.TutorialService)
local WeaponConfig = require(ReplicatedStorage.Shared.WeaponConfig)
local WeaponService = require(script.Parent.WeaponService)

type Fighter = Types.Fighter
type Dummy = { fighter: Fighter, place: CFrame, weapon: Types.WeaponId, hurtAt: number, again: boolean }

local DevService = {}

local HEAL_AFTER = 3 -- seconds without a hit until a dummy is as new
local dummies: { [number]: Dummy } = {}
local frozen = false
local gods: { [Player]: boolean } = {}

-- What the services do when a client asks for something, kept so that a command can ask in a player's name. All modules are
-- loaded before the first init, so being here early is enough to hear every Net.on.
local requests: { [string]: (Player, ...any) -> () } = {}
if RunService:IsStudio() then
	local net = Net :: any
	local on = net.on
	net.on = function(name: string, f: any, ...)
		requests[name] = f
		return on(name, f, ...)
	end
end

local function ask(player: Player, name: string, ...: any): boolean
	local request = requests[name]
	if request then
		request(player, ...)
	end
	return request ~= nil
end

local function signedUp(player: Player): boolean
	for _, who in MatchService.participants() do
		if who.player == player then
			return true
		end
	end
	return false
end

local function weaponNamed(text: string?): Types.WeaponId?
	for _, id in WeaponConfig.Order do
		if text and id:lower():sub(1, #text) == text:lower() then
			return id
		end
	end
	return nil
end

local function onOff(text: string?, before: boolean): boolean
	return if text == "on" then true elseif text == "off" then false else not before
end

local function whose(player: Player?): Fighter?
	return if player then FighterService.ofPlayer(player) else nil
end

local function isBot(fighter: Fighter): boolean
	return fighter.player == nil and dummies[fighter.id] == nil
end

-- dummies ----------------------------------------------------------------------------------------------------------
-- May wait for Roblox to make the body
local function putDummy(place: CFrame, weapon: Types.WeaponId, owner: Player): Fighter?
	local who = BotService.newParticipant()
	who.name = "Dummy"
	local model = BotService.createCharacter(who)
	if not model then
		return nil
	end
	model.Name = "Dummy"
	model:PivotTo(place)
	model.Parent = workspace:WaitForChild("Fighters")
	-- BotService gives a mind to everybody who arrives without a player. This one is to stand still, so it arrives with one.
	local fighter = FighterService.add(model, { id = who.id, name = "Dummy", player = owner, weapon = weapon })
	if not fighter then
		model:Destroy()
		return nil
	end
	fighter.player = nil
	fighter.root:SetNetworkOwner(nil)
	WeaponService.equip(fighter)
	dummies[fighter.id] = { fighter = fighter, place = place, weapon = weapon, hurtAt = 0, again = true }
	return fighter
end

local function removeDummy(id: number)
	local dummy = dummies[id]
	if dummy then
		dummies[id] = nil
		FighterService.remove(id)
		dummy.fighter.model:Destroy()
	end
end

-- commands ----------------------------------------------------------------------------------------------------------------
type Command = { usage: string, run: (player: Player?, words: { string }) -> string }
local Commands: { [string]: Command } = {}

Commands.help = {
	usage = "help",
	run = function()
		local lines = {}
		for _, command in Commands do
			table.insert(lines, command.usage)
		end
		table.sort(lines)
		return table.concat(lines, "\n")
	end,
}

Commands.skip = {
	usage = "skip   ends the current phase of the match",
	run = function()
		local before = MatchService.phase()
		MatchService.skip()
		task.wait(0.2)
		return `{before} -> {MatchService.phase()}`
	end,
}

Commands.mode = {
	usage = "mode <FFA|TDM|KOTH|CTF|random>   the next matches are this one; then `skip` to get there",
	run = function(_, words)
		local wanted = string.upper(words[2] or "")
		if ModeConfig.Modes[wanted] then
			ModeService.force(wanted :: ModeConfig.ModeId)
		elseif wanted == "RANDOM" then
			ModeService.force(nil)
		end
		return `now {ModeService.current().id}, next {if wanted == "" then "unchanged" else wanted}`
	end,
}

Commands.map = {
	usage = "map <Islands|City|Park>   votes for you; only during the vote. In duels: Duel, DuelCity, DuelPark",
	run = function(player, words)
		if not player or MatchService.phase() ~= "MapVote" then
			return `the map is {Place.map().name}; one can vote only while the phase is MapVote`
		end
		ask(player, "VoteMap", words[2] or "")
		return `voted for {words[2]}`
	end,
}

Commands.duel = {
	usage = "duel <1|2|3>   how many fight on each side from the next duel on; only in the place made by tools/duel_place",
	run = function(_, words)
		if not Place.isDuel() then
			return "this is not a server for duels: open build/GrappleDuel.rbxl"
		end
		workspace:SetAttribute("TeamSize", tonumber(words[2]) or 1)
		Place.apply()
		return `{Place.teamSize()} against {Place.teamSize()} from the next duel on`
	end,
}

Commands.phase = {
	usage = "phase <Intermission|MapVote|WeaponSelect|Countdown|Active|Ending|Results>   presses Play for you if need be and skips until there",
	run = function(player, words)
		local wanted = words[2]
		if not wanted then
			return `phase is {MatchService.phase()}`
		end
		if player and not signedUp(player) then
			ask(player, "JoinMatch")
		end
		for _ = 1, 10 do
			local now = MatchService.phase()
			if now == wanted then
				break
			end
			MatchService.skip()
			local deadline = os.clock() + 3
			while MatchService.phase() == now and os.clock() < deadline do
				task.wait()
			end
		end
		return `phase is {MatchService.phase()}`
	end,
}

Commands.join = {
	usage = "join   presses Play for you",
	run = function(player)
		return if player and ask(player, "JoinMatch") then "joined" else "nobody is here"
	end,
}

Commands.leave = {
	usage = "leave   takes you back to the menu",
	run = function(player)
		return if player and ask(player, "LeaveMatch") then "left" else "nobody is here"
	end,
}

Commands.weapon = {
	usage = "weapon <Greatsword|DualDaggers|Spear|BattleAxe>   in your hands now, and in the next matches",
	run = function(player, words)
		local weapon = weaponNamed(words[2])
		if not player or not weapon then
			return `weapon needs one of {table.concat(WeaponConfig.Order, ", ")}`
		end
		ask(player, "SelectWeapon", weapon, true)
		for _, who in MatchService.participants() do
			if who.player == player then
				who.weapon = weapon -- for the next time they are put back into the arena
			end
		end
		local fighter = whose(player)
		if fighter and fighter.alive then
			local deadline = os.clock() + 3
			while fighter.state ~= "Idle" and fighter.alive and os.clock() < deadline do
				task.wait() -- never in the middle of an attack
			end
			fighter.weapon = weapon
			fighter.model:SetAttribute("Weapon", weapon)
			WeaponService.equip(fighter)
		end
		return `you have the {weapon}`
	end,
}

Commands.fight = {
	usage = "fight [weapon]   puts you into the arena without a match, able to attack",
	run = function(player, words)
		if not player then
			return "nobody is here"
		end
		local weapon = weaponNamed(words[2]) or "Greatsword" :: Types.WeaponId
		SpawnService.despawn(player.UserId)
		local fighter = SpawnService.spawn({
			id = player.UserId,
			name = player.DisplayName,
			player = player,
			isBot = false,
			weapon = weapon,
			confirmed = true,
		})
		CombatService.setEnabled(true)
		return if fighter then `fighting with {weapon}` else "SpawnService did not make a character"
	end,
}

Commands.dummy = {
	usage = "dummy [weapon] [studs]   a still target in front of you; it heals and comes back. dummy off   removes them all",
	run = function(player, words)
		if words[2] == "off" then
			for id in table.clone(dummies) do
				removeDummy(id)
			end
			return "no more dummies"
		end
		local fighter = whose(player)
		if not player or not fighter then
			return "you have no character: join a match or use fight"
		end
		local weapon = weaponNamed(words[2]) or "Spear" :: Types.WeaponId
		local distance = math.clamp(tonumber(words[3]) or tonumber(words[2]) or 6, 2, 60)
		local look = Swing.frame(fighter.root.Position, fighter.yaw, 0).LookVector
		local at = fighter.root.Position + look * distance
		local dummy = putDummy(CFrame.lookAlong(at, -look), weapon, player)
		return if dummy then `dummy {dummy.id} with {weapon}, {distance} studs ahead` else "no body for a dummy"
	end,
}

Commands.strike = {
	usage = "strike <Light|Heavy|Charged|Special|Block> [degrees]   every dummy does this, facing you. 0 = to its right, 90 = up",
	run = function(player, words)
		local kind = words[2] or "Light"
		local angle = math.rad(tonumber(words[3]) or 0)
		local target = whose(player)
		local done = 0
		for _, dummy in dummies do
			local fighter = dummy.fighter
			local yaw = fighter.yaw
			if target then
				yaw = Swing.yawOf(target.root.Position - fighter.root.Position)
				fighter.yaw = yaw
				fighter.root.CFrame = CFrame.new(fighter.root.Position) * CFrame.Angles(0, yaw, 0)
			end
			local ok = false
			if kind == "Light" then
				ok = CombatService.attack(fighter, "Light", angle, yaw, 0)
			elseif kind == "Special" then
				ok = CombatService.special(fighter, angle, yaw, 0)
			elseif kind == "Block" then
				CombatService.block(fighter, fighter.state ~= "Blocking")
				ok = true
			elseif kind == "Heavy" or kind == "Charged" then
				ok = CombatService.attack(fighter, "ChargeStart", angle, yaw, 0)
				task.delay(if kind == "Heavy" then 0.05 else GameConfig.Fighter.ChargeFull + 0.05, function()
					CombatService.attack(fighter, "ChargeRelease", angle, yaw, 0)
				end)
			end
			done += if ok then 1 else 0
		end
		return `{done} dummies: {kind}`
	end,
}

Commands.freeze = {
	usage = "freeze [on|off]   bots stand still and do nothing",
	run = function(_, words)
		frozen = onOff(words[2], frozen)
		if not frozen then
			for _, fighter in FighterService.all() do
				if isBot(fighter) then
					fighter.humanoid.JumpHeight = GameConfig.Movement.JumpHeight
				end
			end
		end
		return `bots are {if frozen then "frozen" else "free"}`
	end,
}

Commands.bots = {
	usage = "bots <on|off|number>   whether bots fill up the next match, and to how many fighters. Without bots a match needs two players; alone, use fight or freeze",
	run = function(_, words)
		local count = tonumber(words[2])
		if count then
			GameConfig.Bots.FillTo = math.clamp(math.floor(count), 0, GameConfig.Match.MaxPlayers)
		end
		GameConfig.Bots.Enabled = if count then count > 0 else onOff(words[2], GameConfig.Bots.Enabled)
		return `bots {if GameConfig.Bots.Enabled then `fill up to {GameConfig.Bots.FillTo}` else "off"}`
	end,
}

Commands.health = {
	usage = "health <0..100> [me|bots|dummies|all]",
	run = function(player, words)
		local value = math.clamp(tonumber(words[2]) or 100, 0, GameConfig.Fighter.Health)
		local who = words[3] or "me"
		local own = whose(player)
		local n = 0
		for _, fighter in table.clone(FighterService.all()) do
			local dummy = dummies[fighter.id]
			if who == "all" or (who == "me" and fighter == own) or (who == "bots" and isBot(fighter)) or (who == "dummies" and dummy) then
				n += 1
				if value <= 0 then
					DamageService.eliminate(fighter, "Health")
				else
					fighter.humanoid.Health = value
					if dummy then
						dummy.hurtAt = os.clock() + 60 -- keep it like this for a while
					end
				end
			end
		end
		return `{n} fighters have {value} health`
	end,
}

Commands.guard = {
	usage = "guard <0..100>   your guard",
	run = function(player, words)
		local fighter = whose(player)
		if not fighter then
			return "you have no character"
		end
		fighter.guard = math.clamp(tonumber(words[2]) or 100, 0, GameConfig.Guard.Max)
		return `guard {fighter.guard}`
	end,
}

Commands.god = {
	usage = "god [on|off]   hits do nothing to you; falling still does",
	run = function(player, words)
		if not player then
			return "nobody is here"
		end
		gods[player] = onOff(words[2], gods[player] == true) or nil
		local fighter = whose(player)
		if fighter and not gods[player] then
			fighter.invulnerableUntil = 0
		end
		return `god mode {if gods[player] then "on" else "off"}`
	end,
}

Commands.place = {
	usage = "place <x> <y> <z> [degrees]   moves you",
	run = function(player, words)
		local fighter = whose(player)
		local x, y, z = tonumber(words[2]), tonumber(words[3]), tonumber(words[4])
		if not fighter or not x or not y or not z then
			return "place needs a character and three numbers"
		end
		fighter.root.CFrame = CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(tonumber(words[5]) or 0), 0)
		fighter.root.AssemblyLinearVelocity = Vector3.zero
		MovementService.placed(fighter)
		return `at {x}, {y}, {z}`
	end,
}

Commands.currency = {
	usage = "currency <amount>   sets your Shards",
	run = function(player, words)
		local amount = tonumber(words[2])
		if not player or not amount then
			return "currency needs an amount"
		end
		local ok = DataService.update(player, function(profile)
			profile.currency = math.max(0, math.floor(amount))
		end)
		return if ok then `{math.floor(amount)} {ProgressionConfig.CurrencyName}` else "your data is not loaded"
	end,
}

Commands.mastery = {
	usage = "mastery <weapon> <level>",
	run = function(player, words)
		local weapon, level = weaponNamed(words[2]), tonumber(words[3])
		if not player or not weapon or not level then
			return "mastery needs a weapon and a level"
		end
		level = math.clamp(math.floor(level), 1, ProgressionConfig.Mastery.MaxLevel)
		local ok = DataService.update(player, function(profile)
			profile.mastery[weapon] = { xp = ProgressionRules.xpAt(level) }
		end)
		return if ok then `{weapon} at level {level}` else "your data is not loaded"
	end,
}

Commands.rank = {
	usage = "rank <rating> [duels] [1|2|3]   your rating and how many duels you have won, in 1v1 unless you say so. rank 1000 0   unranked again",
	run = function(player, words)
		local rating = tonumber(words[2])
		if not player or not rating then
			return "rank needs a rating"
		end
		rating = math.clamp(math.floor(rating), DuelRules.Least, 1e5)
		local games = math.clamp(math.floor(tonumber(words[3]) or Ranks.Placements), 0, 1e6)
		local size = tostring(math.clamp(math.floor(tonumber(words[4]) or 1), 1, 3))
		local ok = DataService.update(player, function(profile)
			profile.duels[size] = { rating = rating, wins = games, losses = 0 }
		end)
		return if ok then `{size}v{size}: {Ranks.shown(rating, games).name}, {rating}` else "your data is not loaded"
	end,
}

Commands.ranked = {
	usage = "ranked [on|off]   duels with bots count for your rank too, from the next duel on",
	run = function(_, words)
		DuelService.botsCount = onOff(words[2], DuelService.botsCount)
		return `duels with bots {if DuelService.botsCount then "count" else "do not count"}`
	end,
}

Commands.tutorial = {
	usage = "tutorial [off]   your next match is the tutorial again; off: no tutorials on this server",
	run = function(player, words)
		local off = words[2] == "off"
		workspace:SetAttribute("Tutorial", if off then "Off" else nil)
		if off or not player then
			return "no more tutorials"
		end
		TutorialService.again(player)
		return "your next match is the tutorial; leave this one and press Play"
	end,
}

Commands.event = {
	usage = "event <LowGravity|FallingPlatforms|WindSurge|DoubleImpact|CentralCollapse>",
	run = function(_, words)
		return if ArenaService.startEvent(words[2] or "")
			then `{words[2]} starts`
			else `{words[2]} was refused: unknown, or another one is running`
	end,
}

Commands.print = {
	usage = "print   everything about the match and its fighters, as JSON",
	run = function()
		local fighters = {}
		for _, fighter in FighterService.all() do
			local p = fighter.root.Position
			table.insert(fighters, {
				id = fighter.id,
				name = fighter.name,
				weapon = fighter.weapon,
				state = fighter.state,
				health = math.round(fighter.humanoid.Health),
				guard = math.round(fighter.guard),
				at = { math.round(p.X * 10) / 10, math.round(p.Y * 10) / 10, math.round(p.Z * 10) / 10 },
				dummy = dummies[fighter.id] ~= nil,
			})
		end
		return HttpService:JSONEncode({
			phase = MatchService.phase(),
			participants = #MatchService.participants(),
			fighters = fighters,
			frozen = frozen,
		})
	end,
}

-- Runs a line of commands and says what came of it. Exported so that tests can call it.
function DevService.run(player: Player?, line: string): string
	local answers = {}
	for _, each in line:split(";") do
		local words = {}
		for word in each:gmatch("%S+") do
			table.insert(words, word)
		end
		local name = words[1]
		if name then
			local command = Commands[name:lower()]
			if command then
				local ok, answer = pcall(command.run, player, words)
				table.insert(answers, if ok then answer else `{name} failed: {answer}`)
			else
				table.insert(answers, `no command "{name}"; try help`)
			end
		end
	end
	return table.concat(answers, "\n")
end

local function answer(player: Player?, line: string)
	local text = DevService.run(player, line)
	print(`[Dev] {line}\n{text}`)
	workspace:SetAttribute("DevAnswer", text)
	if player and player.Parent then
		Net.fire(player, "Notify", { text = (text:gsub("\n", ", ")):sub(1, 60), style = "Info", seconds = 3 } :: Types.Notice)
	end
end

function DevService.init()
	if not RunService:IsStudio() then
		-- somebody may still send the request; an empty listener keeps those from piling up in the remote's queue
		Net.on("Dev", function() end)
		return
	end
	Net.on("Dev", answer)

	-- A frozen bot still thinks; whatever it asks for is refused. BotService calls these by name, so this reaches it.
	local combat = CombatService :: any
	for _, name in { "attack", "special", "dash", "block" } do
		local real = combat[name]
		combat[name] = function(fighter: Fighter, ...)
			if frozen and isBot(fighter) then
				return false
			end
			return real(fighter, ...)
		end
	end
	local grapple = GrappleService :: any
	for name, refused in { throw = false, hook = "Refused" } :: { [string]: any } do
		local real = grapple[name]
		grapple[name] = function(fighter: Fighter, ...)
			if frozen and isBot(fighter) then
				return refused
			end
			return real(fighter, ...)
		end
	end
	DamageService.Damaged:Connect(function(victim: Fighter)
		local dummy = dummies[victim.id]
		if dummy then
			dummy.hurtAt = os.clock()
		end
	end)
	DamageService.Eliminated:Connect(function(event: any)
		local dummy = dummies[event.victim.id]
		if not dummy then
			return
		end
		task.wait(GameConfig.Match.RespawnDelay)
		if dummies[event.victim.id] == dummy then
			removeDummy(event.victim.id)
			local owner = Players:GetPlayers()[1]
			if owner then
				putDummy(dummy.place, dummy.weapon, owner)
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		gods[player] = nil
	end)
end

function DevService.start()
	if not RunService:IsStudio() then
		return
	end
	workspace:GetAttributeChangedSignal("Dev"):Connect(function()
		local line = workspace:GetAttribute("Dev")
		if typeof(line) == "string" and line ~= "" then
			workspace:SetAttribute("Dev", nil) -- so that the same command can be given again
			answer(Players:GetPlayers()[1], line)
		end
	end)
	RunService.PreSimulation:Connect(function()
		if frozen then
			-- after the bots have decided where to go and before anybody moves
			for _, fighter in FighterService.all() do
				if isBot(fighter) then
					fighter.humanoid:Move(Vector3.zero)
					-- a bot that does not get anywhere takes itself for stuck and hops
					if fighter.humanoid.JumpHeight > 0 then
						fighter.humanoid.JumpHeight = 0
					end
				end
			end
		end
		for player in gods do
			local fighter = FighterService.ofPlayer(player)
			if fighter then
				fighter.invulnerableUntil = workspace:GetServerTimeNow() + 3600
			end
		end
		for _, dummy in dummies do
			local fighter = dummy.fighter
			if fighter.alive and fighter.humanoid.Health < GameConfig.Fighter.Health and os.clock() - dummy.hurtAt > HEAL_AFTER then
				fighter.humanoid.Health = GameConfig.Fighter.Health
				fighter.root.CFrame = dummy.place
				MovementService.placed(fighter)
			end
		end
	end)
end

return DevService
