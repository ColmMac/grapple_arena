--!strict
--[[
	Somebody who signed up once takes part in every match from then on. So whoever walks away from the screen would stand in the
	arena for hours, in the place of a real player. This notices that nothing is pressed or moved any more, asks, and then
	presses "Leave" for them. Only in ordinary matches: a duel is over soon anyway and leaving it would cost rating, and the
	tutorial ends by itself. Not in Studio, where people watch the bots.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.GameConfig)
local ModeConfig = require(Shared.ModeConfig)
local Net = require(Shared.Net)
local State = require(script.Parent.Parent.State)
local MovementController = require(script.Parent.MovementController)

local AwayController = {}
AwayController.enabled = not RunService:IsStudio()

local RULES = GameConfig.Match.Away
local LOOK_EVERY = 1

local seenAt = os.clock()
local askedAt: number? = nil

local function here()
	seenAt = os.clock()
end

local function counts(): boolean
	local match = State.get("Match")
	local mode = match and ModeConfig.Modes[match.mode]
	return match ~= nil and match.inMatch and match.phase == "Active" and mode ~= nil and not mode.rounds and match.mode ~= "TUTORIAL"
end

local function look()
	local keys = MovementController.keys()
	if keys.X ~= 0 or keys.Y ~= 0 then -- a key that is held says nothing new, but somebody is holding it
		here()
	end
	local now = os.clock()
	if not AwayController.enabled or not counts() or now - seenAt < RULES.Ask then
		askedAt = nil
	elseif not askedAt then
		askedAt = now
		State.Notify:Fire({
			text = "ARE YOU THERE?",
			style = "Event",
			detail = "Move, or you go back to the menu",
			seconds = math.min(RULES.Leave, 8),
		})
	elseif now - askedAt >= RULES.Leave then
		askedAt = nil
		Net.send("LeaveMatch")
		State.Notify:Fire({ text = "You were away", style = "Info", detail = "Press Play to join again", seconds = 20 })
	end
end

function AwayController.start()
	UserInputService.InputBegan:Connect(here)
	UserInputService.InputChanged:Connect(here)
	UserInputService.InputEnded:Connect(here)
	task.spawn(function()
		while true do
			task.wait(LOOK_EVERY)
			look()
		end
	end)
end

return AwayController
