--!strict
-- Finds somebody for the blows from the rope: gathers who is there, as this screen shows them, and asks Util/Assist.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Assist = require(Shared.Util.Assist)
local Types = require(Shared.Types)

local BEND_MOST = 400 -- studs per second squared; more than that is a hop or a correction, not the curve of a swing
local BEND_EASE = 18 -- a second

local player = Players.LocalPlayer
local rays = RaycastParams.new()
rays.FilterType = Enum.RaycastFilterType.Exclude
rays.RespectCanCollide = true

local TargetAssist = {}

local kept: Model? = nil
local lastVelocity: Vector3? = nil
local bend = Vector3.zero

-- used again every time
local models: { Model } = {}
local foes: { Assist.Foe } = {}

-- Every frame: how the flight curves. The pull of a rope is far too strong to be left out.
function TargetAssist.track(dt: number)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") or dt <= 0 then
		lastVelocity, bend = nil, Vector3.zero
		return
	end
	local velocity = root.AssemblyLinearVelocity
	local change = if lastVelocity then (velocity - lastVelocity) / dt else Vector3.zero
	lastVelocity = velocity
	if change.Magnitude <= BEND_MOST then
		bend = bend:Lerp(change, 1 - math.exp(-BEND_EASE * dt))
	end
end

-- Who this blow would go to if it began now, which way, and whether it should land
function TargetAssist.find(def: Types.AttackDef, yaw: number, pitch: number): (Model?, Vector3?, boolean)
	local character, folder = player.Character, workspace:FindFirstChild("Fighters")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not character or not folder or not root or not root:IsA("BasePart") then
		kept = nil
		return nil, nil, false
	end
	table.clear(models)
	table.clear(foes)
	local before: number? = nil
	local own = character:GetAttribute("Team")
	for _, model in folder:GetChildren() do
		local body = model:FindFirstChild("HumanoidRootPart")
		local id = model:GetAttribute("FighterId")
		if
			model:IsA("Model")
			and body
			and body:IsA("BasePart")
			and typeof(id) == "number"
			and id ~= player.UserId
			and not (own and model:GetAttribute("Team") == own)
			and model:GetAttribute("State") ~= "Dead"
			and not model:GetAttribute("Protected")
		then
			table.insert(models, model)
			table.insert(foes, { position = body.Position, velocity = body.AssemblyLinearVelocity })
			if model == kept then
				before = #models
			end
		end
	end
	local position = root.Position
	rays.FilterDescendantsInstances = { folder }
	local index, way, lands = Assist.pick(
		def,
		{
			position = position,
			velocity = root.AssemblyLinearVelocity,
			bend = bend,
			look = CFrame.fromOrientation(pitch, yaw, 0).LookVector,
		},
		foes,
		before,
		function(i: number): boolean
			return workspace:Raycast(position, foes[i].position - position, rays) == nil
		end
	)
	kept = if index then models[index] else nil
	return kept, way, lands
end

function TargetAssist.forget()
	kept = nil
end

return TargetAssist
