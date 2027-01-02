--!strict
--[[
	Entry point of the interface. Starts the parts and decides, from what the server says about the match, which screen is on
	top (Flow.luau has the rule). Everything else is in the modules beside this one; docs/UI.md is the map.
]]
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local TextChatService = game:GetService("TextChatService")
local UserInputService = game:GetService("UserInputService")

local Net = require(ReplicatedStorage:WaitForChild("Shared").Net)
local State = require(script.Parent.Parent.State)
local Collection = require(script.Parent.Collection)
local Cosmetics = require(script.Parent.Cosmetics)
local DamageNumbers = require(script.Parent.DamageNumbers)
local FirstQuality = require(script.Parent.FirstQuality)
local Flow = require(script.Parent.Flow)
local Hud = require(script.Parent.Hud)
local KillFeed = require(script.Parent.KillFeed)
local Kit = require(script.Parent.Kit)
local MainMenu = require(script.Parent.MainMenu)
local MapVote = require(script.Parent.MapVote)
local Nameplates = require(script.Parent.Nameplates)
local Notices = require(script.Parent.Notices)
local Own = require(script.Parent.Own)
local Duels = require(script.Parent.Duels)
local PauseMenu = require(script.Parent.PauseMenu)
local Results = require(script.Parent.Results)
local Reticle = require(script.Parent.Reticle)
local Root = require(script.Parent.Root)
local Router = require(script.Parent.Router)
local Scoreboard = require(script.Parent.Scoreboard)
local Settings = require(script.Parent.Settings)
local Stats = require(script.Parent.Stats)
local Tutorial = require(script.Parent.Tutorial)
local WeaponSelect = require(script.Parent.WeaponSelect)

local UIController = {}

local resultsReady = false
local settledFor: number? = nil

local function decide()
	local match = State.get("Match")
	Collection.settle(match)
	if match and match.inMatch then
		-- seen the selection, or fought: this match needs no second selection
		if match.phase == "WeaponSelect" or Own.alive then
			settledFor = match.matchId
		end
		if match.phase == "MapVote" or match.phase == "WeaponSelect" then
			resultsReady = false
		end
	end
	local root = Flow.root({
		phase = if match then match.phase else nil,
		inMatch = match ~= nil and match.inMatch == true,
		matchId = if match then match.matchId else -1,
		resultsReady = resultsReady,
		fighting = Own.alive,
		settledFor = settledFor,
	})
	Router.setRoot(if root == "Hud" then nil else root)
end

-- Turns the display of the match on or off to suit the screen on top
local function applyVisibility()
	local match = State.get("Match")
	local phase = if match and match.inMatch then match.phase else nil
	local inGame = phase == "Countdown" or phase == "Active" or phase == "Ending"
	local visible = inGame and Router.showsGame()
	Hud.setActive(visible)
	KillFeed.setActive(visible)
	Reticle.setActive(visible)
	Tutorial.setActive(visible)
	Nameplates.setActive(visible)
	DamageNumbers.setActive(visible)
	Scoreboard.setActive(visible and not Router.isOpen())
	-- Behind the home screen the camera stands still in front of the player's own fighter, who steps aside for the pages
	local top = Router.top()
	State.set(
		"Stage",
		if Router.root() ~= "Home" then nil elseif top == "Home" or top == "FirstQuality" or top == "Challenges" then "Avatar" else "Empty"
	)
	-- the chat window lies where the menus are
	pcall(function()
		local window = TextChatService:FindFirstChildOfClass("ChatWindowConfiguration")
		if window then
			window.Enabled = not Router.isOpen()
		end
	end)
end

local function togglePause()
	if Router.top() == nil then
		Kit.sound("UIClick")
		Router.push("Pause")
	elseif Router.top() == "Pause" then
		Kit.sound("UIBack")
		Router.closePages()
	end
end

local function hideRobloxUi()
	-- ours replace these; the call fails until Roblox's own scripts are ready
	for _, kind in { Enum.CoreGuiType.Health, Enum.CoreGuiType.Backpack, Enum.CoreGuiType.PlayerList, Enum.CoreGuiType.EmotesMenu } do
		task.spawn(function()
			for _ = 1, 20 do
				if pcall(StarterGui.SetCoreGuiEnabled, StarterGui, kind, false) then
					return
				end
				task.wait(0.5)
			end
		end)
	end
end

function UIController.init()
	Root.init()
	Own.init()
	Router.init()
	Settings.init()
	Reticle.init()
	Hud.init(togglePause)
	KillFeed.init()
	Scoreboard.init()
	Nameplates.init()
	DamageNumbers.init()
	Notices.init()
	Tutorial.init()

	Router.add("Home", { build = MainMenu.build, shade = "Home" })
	Router.add("Challenges", { build = MainMenu.buildChallenges, shade = "Light" })
	Router.add("MapVote", { build = MapVote.build, shade = "Side" })
	Router.add("WeaponSelect", { build = WeaponSelect.build, shade = "Full" })
	Router.add("Results", { build = Results.build, shade = "Full" })
	Router.add("Weapons", { build = Collection.build, shade = "Full" })
	Router.add("ChangeWeapon", { build = Collection.buildChange, shade = "Full" })
	Router.add("Cosmetics", { build = Cosmetics.build, shade = "Full" })
	Router.add("Duels", { build = Duels.build, shade = "Full" })
	Router.add("Statistics", { build = Stats.build, shade = "Full" })
	Router.add("Settings", { build = Settings.build, shade = "Full" })
	Router.add("FirstQuality", { build = FirstQuality.build, shade = "Light" })
	Router.add("Controls", { build = PauseMenu.buildControls, shade = "Full" })
	Router.add("Pause", { build = PauseMenu.build, shade = "Light", overGame = true })
	Router.Changed:Connect(applyVisibility)
end

function UIController.start()
	hideRobloxUi()
	GuiService.AutoSelectGuiEnabled = false -- the Select button opens our menu; Router chooses what is selected
	State.on("Match", function()
		decide()
		applyVisibility()
	end)
	State.on("Results", function(results)
		resultsReady = results.mine ~= nil or (State.get("Match") or {}).inMatch == true
		decide()
	end)
	Own.Changed:Connect(function(what)
		if what == "Alive" then
			decide()
		end
	end)
	WeaponSelect.Confirmed:Connect(function()
		local match = State.get("Match")
		if match then
			settledFor = match.matchId
			decide()
		end
	end)
	Results.Closed:Connect(function()
		resultsReady = false
		decide()
	end)
	UserInputService.InputBegan:Connect(function(input: InputObject, handled: boolean)
		local code = input.KeyCode
		if State.get("ChoosingKey") then
			return
		elseif code == Enum.KeyCode.ButtonB and Router.pageCount() > 0 then
			Kit.sound("UIBack")
			-- a moment later: B is also dash, and InputController must still see the menu open when it hears this press
			task.defer(Router.back)
		elseif handled or UserInputService:GetFocusedTextBox() then
			return
		elseif code == Enum.KeyCode.M or code == Enum.KeyCode.ButtonSelect then
			togglePause()
		end
	end)
	decide()
	FirstQuality.start()

	-- Match and results may have been sent before this script was listening
	if not State.get("Match") then
		task.spawn(function()
			for _ = 1, 5 do
				local snapshot = Net.call("Snapshot")
				if State.get("Match") then
					return
				end
				if snapshot and snapshot.match then
					State.set("Match", snapshot.match)
					if snapshot.scoreboard then
						State.set("Scoreboard", snapshot.scoreboard)
					end
					if snapshot.objective then
						State.set("Objective", snapshot.objective)
					end
					if snapshot.arenaEvent then
						State.set("ArenaEvent", snapshot.arenaEvent)
					end
					return
				end
				task.wait(2)
			end
		end)
	end
end

return UIController
