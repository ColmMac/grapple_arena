--!strict
--[[
	The grapple hook of the own fighter: finds what the player aims at, throws, and asks the server. The rope is there at once;
	if the server refuses it, it comes off again. MovementController does the swinging, GrappleService has the last word.

	Writes the State key "Hook": true while there is something to hook onto in the middle of the screen and the hook is ready.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.GameConfig)
local Net = require(Shared.Net)
local State = require(script.Parent.Parent.State)
local Intents = require(script.Parent.Parent.Intents)
local AudioController = require(script.Parent.AudioController)
local MovementController = require(script.Parent.MovementController)

local GrappleController = {}

local RULES = GameConfig.Grapple
local player = Players.LocalPlayer
local BEHIND = 18 -- studs the camera may be behind the fighter
local HELP, HELP_TOUCH = 2.5, 4.5 -- radius of the ball that finds what the aim just misses
local LOOK_EVERY = 0.1
local BUFFER = 0.25 -- a press this long before the hook is ready still counts, as long as the key is held

local readyAt = 0
local wantedUntil = -1e9
local quiet = false -- the rope that ends now was ended by the server, which need not be told
local sinceLook = 0

local rays = RaycastParams.new()
rays.FilterType = Enum.RaycastFilterType.Exclude
rays.RespectCanCollide = true

local function rootOf(): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function mayAct(): boolean
	local match = State.get("Match")
	local on = match == nil or match.phase == "Active" or match.phase == "Waiting" -- as in CombatController
	return on and State.get("Fighting") == true and not State.get("MenuOpen")
end

local function cooldown(length: number)
	local now = os.clock()
	readyAt = now + length
	local all = table.clone(State.get("Cooldowns") or {})
	all.Grapple = { now, length, start = now, length = length }
	State.set("Cooldowns", all)
end

-- Can the hook go there from where the fighter is? What stands in between is hooked instead.
local function reach(root: BasePart, point: Vector3): (BasePart?, Vector3)
	local from = root.Position
	local way = point - from
	local hit = workspace:Raycast(from, way * 1.03, rays)
	if not hit then
		return nil, point
	end
	local distance = (hit.Position - from).Magnitude
	if distance < RULES.MinRange or distance > RULES.Range then
		return nil, point
	end
	-- the ground a fighter stands on is nothing to swing from
	if hit.Normal.Y > 0.7 and hit.Position.Y < from.Y and MovementController.state().grounded then
		return nil, point
	end
	return hit.Instance :: BasePart, hit.Position
end

-- What the middle of the screen points at, or what is close to it
local function find(root: BasePart): (BasePart?, Vector3)
	local camera = workspace.CurrentCamera
	if not camera then
		return nil, Vector3.zero
	end
	local from, way = camera.CFrame.Position, camera.CFrame.LookVector * (RULES.Range + BEHIND)
	local hit = workspace:Raycast(from, way, rays)
	if hit then
		local part, point = reach(root, hit.Position)
		if part then
			return part, point
		end
	end
	local ball = workspace:Spherecast(from, if State.get("Device") == "Touch" then HELP_TOUCH else HELP, way, rays)
	if ball then
		return reach(root, ball.Position)
	end
	return nil, Vector3.zero
end

local function throw()
	local root = rootOf()
	if not root or not mayAct() or MovementController.roped() or MovementController.stunned() then
		return
	end
	local part, point = find(root)
	if not part then
		wantedUntil = -1e9
		AudioController.play("UIError")
		return
	end
	local at = part.CFrame:PointToObjectSpace(point)
	if not MovementController.rope(part, at) then
		return
	end
	wantedUntil = -1e9
	cooldown(RULES.MaxTime + RULES.Cooldown) -- the most it can be; shorter as soon as the rope comes off
	State.CombatFx:Fire({ k = "Grapple", id = player.UserId, part = part, at = at, t0 = workspace:GetServerTimeNow() })
	Net.send("Grapple", part, at)
end

local function onGrapple(down: boolean)
	if down then
		wantedUntil = os.clock() + BUFFER
		if os.clock() >= readyAt then
			throw()
		end
	else
		wantedUntil = -1e9
		MovementController.letGo(true)
	end
end

local function update(dt: number)
	local now = os.clock()
	if now < wantedUntil and now >= readyAt then
		throw()
	end
	sinceLook += dt
	if sinceLook < LOOK_EVERY then
		return
	end
	sinceLook = 0
	local root = rootOf()
	local seen = false
	if root and now >= readyAt and mayAct() and not MovementController.roped() then
		seen = find(root) ~= nil
	end
	if State.get("Hook") ~= seen then
		State.set("Hook", seen)
	end
end

function GrappleController.init()
	Intents.Grapple:Connect(onGrapple)
	MovementController.RopeEnded:Connect(function()
		cooldown(RULES.Cooldown)
		if not quiet then
			State.CombatFx:Fire({ k = "GrappleEnd", id = player.UserId })
			Net.send("LetGo")
		end
	end)
	State.CombatFx:Connect(function(fx: any)
		if fx.k ~= "GrappleEnd" or fx.id ~= player.UserId then
			return
		end
		quiet = true
		MovementController.letGo(false)
		quiet = false
		if fx.refused then
			cooldown(0) -- there was no rope, so nothing has been used up
		end
	end)
	-- a new life begins with the hook ready, as on the server
	State.on("Fighting", function(on)
		if on then
			cooldown(0)
		end
	end)
end

function GrappleController.start()
	task.spawn(function()
		rays.FilterDescendantsInstances = { workspace:WaitForChild("Fighters") }
	end)
	RunService.Heartbeat:Connect(update)
end

return GrappleController
