--!strict
--[[
	Everyone who can fight, players and bots alike. One Types.Fighter per life: a respawn makes a new one, so nothing from the
	last life can leak into the next. Clients read the attributes written here.
]]
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Maid = require(ReplicatedStorage.Shared.Util.Maid)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)

type Fighter = Types.Fighter

local GROUP = "Fighters"
local SYNC = 0.1 -- seconds between writes of guard and aim: attributes are for looks, ten times a second is plenty

local FighterService = {}
FighterService.Added = Signal.new() -- (fighter)
FighterService.Removed = Signal.new() -- (fighter)

local byId: { [number]: Fighter } = {}
local byModel: { [Instance]: Fighter } = {}
local maids: { [Fighter]: Maid.Maid } = {}
-- Living fighters. Replaced, never changed, so that a loop over it stays valid while somebody is eliminated.
local living: { Fighter } = {}

local function relist()
	local list = {}
	for _, fighter in byId do
		if fighter.alive then
			table.insert(list, fighter)
		end
	end
	living = list
end

local function forget(fighter: Fighter)
	if byId[fighter.id] ~= fighter then
		return
	end
	byId[fighter.id] = nil
	byModel[fighter.model] = nil
	fighter.alive = false
	relist()
	local maid = maids[fighter]
	maids[fighter] = nil
	if maid then
		maid:clean()
	end
	FighterService.Removed:Fire(fighter)
end

local function group(part: Instance)
	if part:IsA("BasePart") then
		part.CollisionGroup = GROUP
	end
end

function FighterService.init()
	PhysicsService:RegisterCollisionGroup(GROUP)
	PhysicsService:CollisionGroupSetCollidable(GROUP, GROUP, false)
	if not workspace:FindFirstChild("Fighters") then
		local folder = Instance.new("Folder")
		folder.Name = "Fighters"
		folder.Parent = workspace
	end
	Players.PlayerRemoving:Connect(function(player)
		-- deferred, so that whoever hands out credit for leaving still finds the fighter
		task.defer(function()
			local fighter = byId[player.UserId]
			if fighter and fighter.player == player then
				forget(fighter)
			end
		end)
	end)
end

function FighterService.start()
	local waited = 0
	RunService.Heartbeat:Connect(function(dt)
		waited += dt
		if waited < SYNC then
			return
		end
		waited = 0
		local now = workspace:GetServerTimeNow()
		for _, fighter in living do
			local model = fighter.model
			local yaw = math.round(fighter.yaw * 50) / 50
			if model:GetAttribute("AimYaw") ~= yaw then
				model:SetAttribute("AimYaw", yaw)
			end
			FighterService.syncGuard(fighter)
			if now >= fighter.protectedUntil and model:GetAttribute("Protected") then
				model:SetAttribute("Protected", false)
			end
		end
	end)
end

-- Registers a character that can fight. Sets its attributes and health. The model must already be in Workspace.
function FighterService.add(
	model: Model,
	options: { id: number, name: string, player: Player?, weapon: Types.WeaponId, team: number? }
): Types.Fighter?
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local root = model:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") or not model:IsDescendantOf(workspace) then
		warn(`FighterService: {options.name} has no usable character`)
		return nil
	end
	if humanoid.RigType ~= Enum.HumanoidRigType.R15 then
		warn(`FighterService: {options.name} is not R15; animations will look wrong`)
	end
	local previous = byId[options.id]
	if previous then
		forget(previous)
	end

	local look = root.CFrame.LookVector
	local fighter: Fighter = {
		id = options.id,
		name = options.name,
		player = options.player,
		model = model,
		root = root,
		humanoid = humanoid,
		weapon = options.weapon,
		state = "Idle",
		yaw = math.atan2(-look.X, -look.Z),
		pitch = 0,
		guard = GameConfig.Guard.Max,
		protectedUntil = 0,
		invulnerableUntil = 0,
		alive = true,
		team = options.team,
	}
	local maid = Maid.new()
	maids[fighter] = maid

	humanoid.BreakJointsOnDeath = false
	humanoid.RequiresNeck = false
	humanoid.MaxHealth = GameConfig.Fighter.Health
	humanoid.Health = GameConfig.Fighter.Health
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None -- names and health bars are drawn by the interface
	-- A shove must never leave somebody lying on the floor. This holds where the character is simulated: here for bots;
	-- players' own devices do the same in CombatController.
	humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)

	-- accessories and the weapon arrive later, so watch for them too
	for _, part in model:GetDescendants() do
		group(part)
	end
	maid:give(model.DescendantAdded:Connect(group))
	maid:give(model.AncestryChanged:Connect(function()
		if not model:IsDescendantOf(workspace) then
			task.defer(forget, fighter)
		end
	end))

	model:SetAttribute("FighterId", fighter.id)
	model:SetAttribute("DisplayName", fighter.name)
	model:SetAttribute("Team", fighter.team)
	model:SetAttribute("Weapon", fighter.weapon)
	model:SetAttribute("State", fighter.state)
	model:SetAttribute("Guard", fighter.guard)
	model:SetAttribute("AimYaw", fighter.yaw)
	model:SetAttribute("Protected", false)

	byId[fighter.id] = fighter
	byModel[model] = fighter
	relist()
	FighterService.Added:Fire(fighter)
	return fighter
end

-- Forgets a fighter (left, respawning or match over)
function FighterService.remove(id: number)
	local fighter = byId[id]
	if fighter then
		forget(fighter)
	end
end

function FighterService.get(id: number): Types.Fighter?
	return byId[id]
end

function FighterService.ofPlayer(player: Player): Types.Fighter?
	local fighter = byId[player.UserId]
	return if fighter and fighter.player == player then fighter else nil
end

-- The fighter a body part belongs to
function FighterService.fromPart(part: Instance): Types.Fighter?
	local at: Instance? = part
	while at and at ~= workspace do
		if byModel[at] then
			return byModel[at]
		end
		at = at.Parent
	end
	return nil
end

-- On the same side, or one and the same
function FighterService.friends(a: Types.Fighter, b: Types.Fighter): boolean
	return a == b or (a.team ~= nil and a.team == b.team)
end

-- Living fighters
function FighterService.all(): { Types.Fighter }
	return living
end

-- Also writes the State attribute. "Dead" ends this life: nothing brings a fighter back from it.
function FighterService.setState(fighter: Types.Fighter, state: Types.FighterState)
	if fighter.state == state or fighter.state == "Dead" then
		return
	end
	fighter.state = state
	fighter.model:SetAttribute("State", state)
	if state == "Dead" then
		fighter.alive = false
		relist()
	end
end

-- Spawn protection. Ends when the fighter attacks. 0 seconds ends it now.
function FighterService.protect(fighter: Types.Fighter, seconds: number)
	local on = seconds > 0
	fighter.protectedUntil = if on then workspace:GetServerTimeNow() + seconds else 0
	if (fighter.model:GetAttribute("Protected") == true) ~= on then
		fighter.model:SetAttribute("Protected", on)
	end
end

-- Writes the Guard attribute if it changed. Regeneration waits for the next round; a blow shows at once.
function FighterService.syncGuard(fighter: Types.Fighter)
	local guard = math.round(fighter.guard)
	if fighter.model:GetAttribute("Guard") ~= guard then
		fighter.model:SetAttribute("Guard", guard)
	end
end

return FighterService
