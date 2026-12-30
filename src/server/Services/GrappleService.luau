--!strict
--[[
	Ropes of the grapple hook. A player's own device does the swinging (MovementController); this decides whether there is a rope
	at all: the hook must be in something solid within reach, the cooldown over, the fighter free to act. Then it watches the rope
	and cuts it when it has lasted too long, when its fighter is stunned or gone, when what it hangs on falls, or when the
	fighter turns up further away than the rope is long.

	MovementService is told about every rope, because a swing is faster than anybody can run.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local CombatService = require(script.Parent.CombatService)
local DamageService = require(script.Parent.DamageService)
local FighterService = require(script.Parent.FighterService)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local MovementService = require(script.Parent.MovementService)
local Net = require(ReplicatedStorage.Shared.Net)
local Rope = require(ReplicatedStorage.Shared.Util.Rope)
local Types = require(ReplicatedStorage.Shared.Types)

type Fighter = Types.Fighter
type Line = { part: BasePart, at: Vector3, length: number, ends: number }

local RULES = GameConfig.Grapple
local EARLY = 0.15 -- a request may be this early for its cooldown: the network does not deliver evenly
local REACH = 14 -- studs: the fighter has moved on since the server last heard where it is
local STRETCH = 30 -- a rope gives when a fast fall runs into it, and it may be tied to the air above an edge (see Rope)
local ON_PART = 1.5 -- studs the hook may be off the part's box
local LATE = 0.5 -- the player's own device ends a rope in time; this is for one that does not

local GrappleService = {}

local lines: { [Fighter]: Line } = {}
local readyAt: { [Fighter]: number } = {}

local function tell(fighter: Fighter, fx: Types.CombatFx, everybody: boolean)
	for _, player in Players:GetPlayers() do
		if everybody or player ~= fighter.player then
			Net.fire(player, "CombatFx", fx)
		end
	end
end

local function solid(part: BasePart): boolean
	return part.CanCollide and part:IsDescendantOf(Workspace)
end

-- by: "player" let go, so their own device knows already; "blow"; "reach": the fighter is where the rope does not reach; "end"
local function cut(fighter: Fighter, by: "player" | "blow" | "reach" | "end")
	if not lines[fighter] then
		return
	end
	lines[fighter] = nil
	readyAt[fighter] = Workspace:GetServerTimeNow() + (if by == "blow" then RULES.CutCooldown else RULES.Cooldown)
	MovementService.rope(fighter, false, by ~= "reach")
	tell(fighter, { k = "GrappleEnd", id = fighter.id, cut = if by == "blow" then true else nil }, by ~= "player")
end

-- at: where on the part, in the part's own space. False if there can be no such rope right now.
function GrappleService.throw(fighter: Types.Fighter, part: BasePart, at: Vector3): boolean
	local now = Workspace:GetServerTimeNow()
	if
		not CombatService.isEnabled()
		or not fighter.alive
		or fighter.state == "Stunned"
		or lines[fighter]
		or now + EARLY < (readyAt[fighter] or 0)
		or not solid(part)
		or not Rope.touches(part.Size, at, ON_PART)
	then
		return false
	end
	local fighters = Workspace:FindFirstChild("Fighters")
	if fighters and part:IsDescendantOf(fighters) then
		return false
	end
	local length = (part.CFrame * at - fighter.root.Position).Magnitude
	if not (length <= RULES.Range + REACH) then -- this way round, a position that is not a number is refused too
		return false
	end
	lines[fighter] = { part = part, at = at, length = math.max(length, RULES.SwingLength), ends = now + RULES.MaxTime + LATE }
	MovementService.rope(fighter, true)
	tell(fighter, { k = "Grapple", id = fighter.id, part = part, at = at, t0 = now }, false)
	return true
end

function GrappleService.letGo(fighter: Types.Fighter)
	cut(fighter, "player")
end

function GrappleService.isRoped(fighter: Types.Fighter): boolean
	return lines[fighter] ~= nil
end

local function step()
	local now = Workspace:GetServerTimeNow()
	local on = CombatService.isEnabled()
	for fighter, line in lines do
		local distance = (line.part.CFrame * line.at - fighter.root.Position).Magnitude
		if not (distance <= line.length + STRETCH) then
			cut(fighter, "reach")
		elseif not on or not fighter.alive or now >= line.ends or not solid(line.part) then
			cut(fighter, "end")
		end
	end
end

function GrappleService.init()
	FighterService.Removed:Connect(function(fighter: Fighter)
		cut(fighter, "end")
		readyAt[fighter] = nil
	end)
	DamageService.Stunned:Connect(function(fighter: Fighter)
		cut(fighter, "blow")
	end)
	Net.on("Grapple", function(player: Player, part: BasePart, at: Vector3)
		local fighter = FighterService.ofPlayer(player)
		if not fighter or not GrappleService.throw(fighter, part, at) then
			if fighter then
				cut(fighter, "player") -- asked twice: neither side may be left with half a rope
			end
			Net.fire(player, "CombatFx", { k = "GrappleEnd", id = player.UserId, refused = true })
		end
	end)
	Net.on("LetGo", function(player: Player)
		local fighter = FighterService.ofPlayer(player)
		if fighter then
			cut(fighter, "player")
		end
	end)
end

function GrappleService.start()
	RunService.Heartbeat:Connect(step)
end

return GrappleService
