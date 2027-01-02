--!strict
--[[
	Puts fighters into the arena and takes them out again. Characters never appear by themselves (Players.CharacterAutoLoads is
	off), so this is the only place where one is made.

	Making a character waits for Roblox, and the player can leave, or the match can end, in the meantime. Every spawn and
	despawn therefore takes a new ticket for the fighter; whoever comes back with an old one throws its result away.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterPlayer = game:GetService("StarterPlayer")
local Shared = ReplicatedStorage.Shared
local ArenaConfig = require(Shared.ArenaConfig)
local ArenaMotion = require(Shared.Util.ArenaMotion)
local ArenaPlaces = require(Shared.Util.ArenaPlaces)
local GameConfig = require(Shared.GameConfig)
local Net = require(Shared.Net)
local Types = require(Shared.Types)

local ArenaService = require(script.Parent.ArenaService)
local BotService = require(script.Parent.BotService)
local CosmeticsService = require(script.Parent.CosmeticsService)
local FighterService = require(script.Parent.FighterService)
local ModeService = require(script.Parent.ModeService)
local MovementService = require(script.Parent.MovementService)
local WeaponService = require(script.Parent.WeaponService)

local SpawnService = {}

local FAR = 130 -- beyond this an enemy does not matter any more
local JITTER = 35 -- studs of luck, so nobody can predict the spot
local RESERVED = 2 -- seconds a chosen spot counts as taken, while its fighter is still loading
local SETTLE = 0.15 -- held this long after being placed, so the new position reaches the player before they take control

type Spot = { name: string, frame: CFrame, takenAt: number, onIsland: boolean } -- onIsland: only there in capture the flag

local random = Random.new()
local spots: { Spot } = {}
local folder: Instance
local tickets: { [number]: number } = {}
local models: { [number]: Model } = {}
local holding = false
-- Bots' bodies made ahead of time, and the marks of those still being made
local prepared: { [number]: Model } = {}
local preparing: { [number]: {} } = {}

-- Holding ---------------------------------------------------------------------------------------------------
local function anchor(fighter: Types.Fighter, on: boolean)
	local root = fighter.root
	if not root:IsDescendantOf(workspace) or root.Anchored == on then
		return
	end
	root.Anchored = on
	if not on then
		root.AssemblyLinearVelocity = Vector3.zero
		-- anchoring took the body away from whoever simulated it
		pcall(function()
			root:SetNetworkOwner(fighter.player)
		end)
		MovementService.placed(fighter)
	end
end

-- During the countdown everybody stays where they are, including anybody who spawns while it runs
function SpawnService.hold(on: boolean)
	holding = on
	for _, fighter in FighterService.all() do
		anchor(fighter, on)
	end
end

-- Choosing a spot ---------------------------------------------------------------------------------------------
-- The one farthest from its nearest enemy, with some luck mixed in, on ground that is going to stay
local function choose(id: number, team: number?): CFrame
	local time = os.clock()
	local others: { Vector3 } = {}
	for _, fighter in FighterService.all() do
		if fighter.id ~= id and not (team and fighter.team == team) then
			table.insert(others, fighter.root.Position)
		end
	end
	for _, spot in spots do
		if time - spot.takenAt < RESERVED then
			table.insert(others, spot.frame.Position)
		end
	end
	local best, bestScore = spots[1], -math.huge
	local islands = ArenaPlaces.extended()
	for _, spot in spots do
		if spot.onIsland and not islands then
			continue
		end
		local nearest = FAR
		for _, other in others do
			nearest = math.min(nearest, (other - spot.frame.Position).Magnitude)
		end
		local score = nearest
			+ random:NextNumber() * JITTER
			- (if ArenaService.isSafe(spot.frame.Position) then 0 else 1e4)
			- (if time - spot.takenAt < RESERVED then 200 else 0) -- two of a team side by side, not in one place
			- (if ModeService.spawnable(team, spot.frame.Position) then 0 else 1e3)
		if score > bestScore then
			best, bestScore = spot, score
		end
	end
	best.takenAt = time
	return best.frame
end

-- A good place to appear for somebody who is already in the arena
function SpawnService.spot(fighter: Types.Fighter): CFrame
	return choose(fighter.id, fighter.team)
end

-- Characters ----------------------------------------------------------------------------------------------------
local function isR15(model: Model?): boolean
	local humanoid = model and model:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.RigType == Enum.HumanoidRigType.R15
end

-- Same looks on an R15 body, for games whose avatar setting still allows R6
local function rebuildAsR15(player: Player): Model?
	local api = Players :: any
	local ok, model = pcall(function()
		local looks = if api.GetHumanoidDescriptionFromUserIdAsync
			then api:GetHumanoidDescriptionFromUserIdAsync(math.max(player.CharacterAppearanceId, 1))
			else api:GetHumanoidDescriptionFromUserId(math.max(player.CharacterAppearanceId, 1))
		return api:CreateHumanoidModelFromDescriptionAsync(looks, Enum.HumanoidRigType.R15)
	end)
	if not ok or not model then
		return nil
	end
	model.Name = player.Name
	for _, extra in StarterPlayer.StarterCharacterScripts:GetChildren() do
		extra:Clone().Parent = model
	end
	return model
end

local function load(player: Player): Model?
	local ok, problem = pcall(function()
		(player :: any):LoadCharacterAsync()
	end)
	if not ok and player.Parent then
		-- the old name, for engines that do not know the new one
		ok, problem = pcall(function()
			(player :: any):LoadCharacter()
		end)
	end
	if not ok then
		if player.Parent then
			warn(`[Spawn] no character for {player.Name}: {problem}`)
		end
		return nil
	end
	local character = player.Character
	if character and not isR15(character) then
		local better = rebuildAsR15(player)
		if better and player.Parent then
			player.Character = better
			character:Destroy()
			return better
		elseif better then
			better:Destroy()
		end
	end
	return character
end

-- Where a thing is worn, for the ones that do not say it themselves
local WORN_AT: { [string]: string } = {
	BodyBackAttachment = "Back",
	WaistBackAttachment = "Waist",
	WaistCenterAttachment = "Waist",
	WaistFrontAttachment = "Waist",
	LeftCollarAttachment = "Shoulder",
	LeftShoulderAttachment = "Shoulder",
	RightCollarAttachment = "Shoulder",
	RightShoulderAttachment = "Shoulder",
}

local function wornAt(accessory: Accessory): string
	if accessory.AccessoryType ~= Enum.AccessoryType.Unknown then
		return accessory.AccessoryType.Name
	end
	for _, part in accessory:GetDescendants() do
		if part:IsA("Attachment") and WORN_AT[part.Name] then
			return WORN_AT[part.Name]
		end
	end
	return "Unknown"
end

-- Takes off whatever could be mistaken for a weapon or hide it. Hats, hair, faces and clothes stay.
local function undress(model: Model)
	local function check(child: Instance)
		if child:IsA("Accessory") and table.find(ArenaConfig.HiddenAccessories, wornAt(child)) then
			child:Destroy()
		end
	end
	for _, child in model:GetChildren() do
		check(child)
	end
	-- parts of an avatar can arrive late; deferred, because it cannot be removed while it is still being put in
	model.ChildAdded:Connect(function(child)
		task.defer(check, child)
	end)
end

-- Roblox may still be busy putting a new character into Workspace; moving it at that moment is refused with a warning
local function adopt(model: Model): boolean
	for _ = 1, 5 do
		model.Parent = folder
		if model.Parent == folder then
			return true
		end
		task.wait()
	end
	return false
end

local function place(model: Model, root: BasePart, spot: CFrame)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local height = (if humanoid then humanoid.HipHeight else 2) + root.Size.Y / 2 + 0.1
	local target = spot + Vector3.new(0, height, 0)
	model:PivotTo(target * root.CFrame:ToObjectSpace(model:GetPivot()))
	root.AssemblyLinearVelocity = Vector3.zero
end

local function discard(id: number, model: Model?)
	if model then
		local player = Players:GetPlayerFromCharacter(model)
		if player then
			player.Character = nil
		end
		model:Destroy()
		if models[id] == model then
			models[id] = nil
		end
	end
end

local function takePrepared(id: number): Model?
	local model = prepared[id]
	prepared[id], preparing[id] = nil, nil
	return model
end

-- Makes a bot's body before it is needed. The first one may have to wait for Roblox, and that must not eat into the countdown.
-- Returns at once. If the body is not there in time, `spawn` makes another.
function SpawnService.prepare(participant: Types.Participant)
	local id = participant.id
	if participant.player or prepared[id] or preparing[id] then
		return
	end
	local mark = {}
	preparing[id] = mark
	task.spawn(function()
		local ok, model = pcall(BotService.createCharacter, participant)
		if preparing[id] ~= mark then
			if ok and model then
				model:Destroy() -- spawned or dropped in the meantime
			end
			return
		end
		preparing[id] = nil
		if ok then
			prepared[id] = model
		end
	end)
end

function SpawnService.despawn(id: number)
	local unused = takePrepared(id)
	if unused then
		unused:Destroy()
	end
	tickets[id] = (tickets[id] or 0) + 1
	FighterService.remove(id)
	discard(id, models[id])
	models[id] = nil
end

-- Makes the character, places it on the safest spawn, registers the fighter, equips weapon and cosmetics, protects it.
-- Waits for the character to load. Returns nil if that failed or was overtaken by something else.
function SpawnService.spawn(participant: Types.Participant): Types.Fighter?
	local id, player = participant.id, participant.player
	local weapon = participant.weapon or "Greatsword"
	local ready = takePrepared(id)
	SpawnService.despawn(id)
	local ticket = tickets[id]

	local model = if player then load(player) else ready or BotService.createCharacter(participant)
	if not model then
		return nil
	end
	local function stale(): boolean
		return tickets[id] ~= ticket or (player ~= nil and player.Parent == nil)
	end
	local root = if stale() then nil else model:WaitForChild("HumanoidRootPart", 5) :: BasePart?
	if not root or stale() then
		discard(id, model)
		return nil
	end

	models[id] = model
	undress(model)
	-- Bots stay loose until they are registered: whoever takes charge of them then cannot do it with an anchored body
	root.Anchored = player ~= nil
	place(model, root, choose(id, participant.team))
	if not adopt(model) or stale() then
		discard(id, model)
		return nil
	end
	local fighter =
		FighterService.add(model, { id = id, name = participant.name, player = player, weapon = weapon, team = participant.team })
	if not fighter then
		discard(id, model)
		return nil
	end
	CosmeticsService.dress(fighter)
	WeaponService.equip(fighter, model:GetAttribute("Skin") :: string?)
	FighterService.protect(fighter, GameConfig.Match.SpawnProtection)
	MovementService.placed(fighter)
	Net.fireAll("CombatFx", { k = "Spawn", id = id, pos = root.Position })

	if holding then
		anchor(fighter, true)
	elseif player then
		task.delay(SETTLE, function()
			if not holding and fighter.alive and tickets[id] == ticket then
				anchor(fighter, false)
			end
		end)
	end
	return fighter
end

-- Another weapon for somebody who stands in the arena. Only while they can do nothing with it, see MatchService.
function SpawnService.rearm(fighter: Types.Fighter, weapon: Types.WeaponId)
	fighter.weapon = weapon
	CosmeticsService.dress(fighter) -- its own skin
	fighter.model:SetAttribute("Weapon", weapon)
	WeaponService.equip(fighter, fighter.model:GetAttribute("Skin") :: string?)
end

-- Forget everything about a player who left
function SpawnService.forget(id: number)
	SpawnService.despawn(id)
	tickets[id] = nil
end

-- Where somebody who appears here should look. On the outer islands that is their bridge: the middle of the arena lies across
-- the drop from there, and whoever simply ran forwards would run over the edge.
function SpawnService.ahead(at: Vector3): Vector3
	local best, bestDistance = Vector3.new(0, at.Y, 0), math.huge
	local out = Vector3.new(at.X, 0, at.Z).Magnitude
	for _, bridge in ArenaPlaces.all("bridges") do
		local way = math.rad(bridge.angle)
		local mouth = ArenaPlaces.origin(bridge) + Vector3.new(math.cos(way), 0, math.sin(way)) * bridge.to
		if out > mouth.Magnitude then
			local start = mouth + Vector3.new(0, at.Y, 0)
			local distance = (start - at).Magnitude
			if distance < bestDistance then
				best, bestDistance = start, distance
			end
		end
	end
	return best
end

-- The places of the map that is there now
local function findSpots()
	table.clear(spots)
	local parts = (workspace :: any).Arena.Spawns
	local always = #ArenaPlaces.list("spawns")
	for i, entry in ArenaPlaces.all("spawns") do
		local at = ArenaMotion.vector(entry.position)
		local part = parts:FindFirstChild(entry.name)
		-- the model says where, on the walking surface the layout gives
		local ground = if part then Vector3.new(part.Position.X, at.Y, part.Position.Z) else at
		table.insert(spots, {
			name = entry.name,
			frame = CFrame.lookAt(ground, SpawnService.ahead(ground)),
			takenAt = -math.huge,
			onIsland = i > always,
		})
	end
end

function SpawnService.init()
	local found = workspace:FindFirstChild("Fighters")
	if not found then
		found = Instance.new("Folder")
		found.Name = "Fighters"
		found.Parent = workspace
	end
	folder = found :: Instance
	ArenaPlaces.watch(findSpots)
end

function SpawnService.start() end

return SpawnService
