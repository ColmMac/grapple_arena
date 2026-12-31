--!strict
--[[
	Fetches the player's own avatar from Roblox for the home screen (Controllers/MenuAvatar). init.client asks for it before
	anything else starts, because its shapes come over the network and would otherwise queue behind the whole city.

	Roblox hands over an avatar only when every piece of it is there. If that takes longer than a moment, the plain body in the
	right colours comes first and the real one replaces it. Needs nothing from the rest of the game, so it may run at any time.
]]
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local OwnAvatar = {}

local PATIENCE = 1.5 -- seconds before the plain body is shown
local TRIES = { 0, 1, 2, 4, 8, 15, 30 } -- seconds before each

local newest: Model? = nil
local handler: ((model: Model) -> ())? = nil
local started = false

local function deliver(model: Model)
	if handler then
		handler(model)
	else
		if newest then
			newest:Destroy()
		end
		newest = model
	end
end

-- handler is called with each better version, once now if there already is one. It owns the model from then on.
function OwnAvatar.on(new: (model: Model) -> ())
	handler = new
	local waiting = newest
	if waiting then
		newest = nil
		new(waiting)
	end
end

local function describe(): HumanoidDescription
	local player, api = Players.LocalPlayer, Players :: any
	-- somebody who only exists in a test in Studio has a number below zero and no avatar of their own
	local id = math.max(if player.CharacterAppearanceId > 0 then player.CharacterAppearanceId else player.UserId, 1)
	return if api.GetHumanoidDescriptionFromUserIdAsync
		then api:GetHumanoidDescriptionFromUserIdAsync(id)
		else api:GetHumanoidDescriptionFromUserId(id)
end

local function make(looks: HumanoidDescription): Model
	local api = Players :: any
	return if api.CreateHumanoidModelFromDescriptionAsync
		then api:CreateHumanoidModelFromDescriptionAsync(looks, Enum.HumanoidRigType.R15)
		else api:CreateHumanoidModelFromDescription(looks, Enum.HumanoidRigType.R15)
end

-- Nothing but the colours: this body is on every device
local function plain(looks: HumanoidDescription): HumanoidDescription
	local copy = Instance.new("HumanoidDescription")
	for _, name in { "HeadColor", "TorsoColor", "LeftArmColor", "RightArmColor", "LeftLegColor", "RightLegColor" } do
		local color = (looks :: any)[name]
		if color then
			(copy :: any)[name] = color
		end
	end
	return copy
end

function OwnAvatar.load()
	if started then
		return
	end
	started = true
	local began, done, shown = os.clock(), false, false
	for _, seconds in TRIES do
		task.wait(seconds)
		local ok, problem = pcall(function()
			local looks = describe()
			if not shown then
				task.delay(PATIENCE, function()
					if done or shown then
						return
					end
					local fine, body = pcall(function()
						return make(plain(looks))
					end)
					if fine and done then
						body:Destroy()
					elseif fine then
						shown = true
						deliver(body)
					end
				end)
			end
			local model = make(looks)
			done = true
			deliver(model)
		end)
		if ok then
			if RunService:IsStudio() then
				print(string.format("[OwnAvatar] complete after %.1f seconds", os.clock() - began))
			end
			return
		end
		warn(`[OwnAvatar] {problem}`)
	end
end

return OwnAvatar
