--!strict
--[[
	The lesson of the first match: a card where banners usually are says what to do and with which key, and notices when it has
	been done. The steps and their words are in shared/TutorialConfig. The server is told about every new step, because the bots
	behave to suit it.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local StarterGui = game:GetService("StarterGui")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Maid = require(Shared.Util.Maid)
local Net = require(Shared.Net)
local TutorialConfig = require(Shared.TutorialConfig)
local State = require(script.Parent.Parent.State)
local Kit = require(script.Parent.Kit)
local Layout = require(script.Parent.Layout)
local Own = require(script.Parent.Own)
local Root = require(script.Parent.Root)
local Theme = require(script.Parent.Theme)

local Color, Font = Theme.Color, Theme.Font
local STEPS = TutorialConfig.Steps
local TICK = 0.1
local FASTEST = 40 -- studs per second that still count as walking
local ON_ROPE = 0.35 -- seconds on the rope that count as having used it

local Tutorial = {}

local stage: Frame
local card: { frame: Frame, maid: Maid.Maid, show: () -> () }? = nil
local active = false
local lesson: number? = nil -- the match it belongs to
local step = 1
local done = 0 -- of the goal of this step
local praising = false
local ropedAt: number? = nil

-- Is the match on screen the tutorial?
function Tutorial.on(): boolean
	local match = State.get("Match")
	return match ~= nil and match.inMatch == true and match.mode == "TUTORIAL"
end

local function show()
	if card then
		card.show()
	end
end

-- Also called by the tests
function Tutorial.advance(amount: number)
	local current = STEPS[step]
	if not lesson or praising or not current then
		return
	end
	done += amount
	if done >= current.goal then
		done, praising = current.goal, true
		Kit.sound("Reward")
		local match = lesson
		task.delay(TutorialConfig.Praise, function()
			if lesson ~= match then
				return
			end
			step += 1
			done, praising, ropedAt = 0, false, nil
			Net.send("TutorialStep", step)
			show()
		end)
	end
	show()
end

-- What counts, by step. Walking is measured in `walk`.
local CHECKS: { [string]: (fx: any) -> boolean } = {
	Jump = function(fx)
		return fx.k == "AirJump" and fx.id == Own.id
	end,
	Dash = function(fx)
		return fx.k == "Dash" and fx.id == Own.id
	end,
	Hook = function(fx)
		if fx.id ~= Own.id then
			return false
		elseif fx.k == "Grapple" then
			ropedAt = os.clock()
		elseif fx.k == "GrappleEnd" then
			local since = ropedAt
			ropedAt = nil
			return since ~= nil and not fx.refused and os.clock() - since >= ON_ROPE
		end
		return false
	end,
	Slide = function(fx)
		return fx.k == "Slide" and fx.id == Own.id and fx.on
	end,
	Light = function(fx)
		return fx.k == "Hit" and fx.from == Own.id and fx.attack == "Light"
	end,
	Heavy = function(fx)
		return fx.k == "Hit" and fx.from == Own.id and (fx.attack == "Heavy" or fx.attack == "Charged" or fx.attack == "Strike")
	end,
	Special = function(fx)
		return fx.k == "Swing" and fx.id == Own.id and (fx.attack == "Special" or fx.attack == "RopeMove")
	end,
	Block = function(fx)
		return (fx.k == "Hit" and fx.to == Own.id and fx.blocked) or (fx.k == "Parry" and fx.by == Own.id)
	end,
	Win = function(fx)
		return fx.k == "Elim" and fx.killer == Own.id and fx.victim ~= Own.id
	end,
}

-- Runs as long as the first step does
local function walk(match: number)
	local before: Vector3? = nil
	while lesson == match and STEPS[step] and STEPS[step].id == "Move" do
		local root = if Own.alive and Own.character then Own.character:FindFirstChild("HumanoidRootPart") else nil
		if root and root:IsA("BasePart") then
			local at = root.Position
			if before then
				local way = Vector3.new(at.X - before.X, 0, at.Z - before.Z).Magnitude
				if way > 0.2 and way < FASTEST * TICK * 2 then -- farther is a spawn, not a walk
					Tutorial.advance(way)
				end
			end
			before = at
		else
			before = nil
		end
		task.wait(TICK)
	end
end

-- Nobody can go down in the tutorial, not by Roblox's own menu either
local function allowReset(on: boolean)
	pcall(StarterGui.SetCore, StarterGui, "ResetButtonCallback", on)
end

local function onMatch(match: any)
	if Tutorial.on() and match.phase == "Active" then
		if lesson ~= match.matchId then
			lesson, step, done, praising, ropedAt = match.matchId, 1, 0, false, nil
			allowReset(false)
			show()
			task.spawn(walk, match.matchId)
		end
	elseif lesson then
		lesson = nil
		allowReset(true)
		show()
	end
end

-- The card --------------------------------------------------------------------------------------------------------------
-- {E} becomes a key in gold
local function keys(text: string): string
	return (text:gsub("{(.-)}", '<font color="#FFCC29"><b>%1</b></font>'))
end

local function menuKey(): string
	local device = State.get("Device")
	return if device == "Touch" then "Menu to skip" elseif device == "Gamepad" then "View to skip" else "M to skip"
end

local function clear()
	if card then
		card.maid:clean()
		card.frame:Destroy()
		card = nil
	end
end

local function build()
	clear()
	local canvas = Root.canvas()
	local compact = canvas.compact
	local zone = Layout.hud(canvas, State.setting("TouchScale")).banner
	local maid = Maid.new()
	local frame = Kit.panel(stage, {
		Name = "Lesson",
		Position = UDim2.fromOffset(zone.x, zone.y),
		Size = UDim2.fromOffset(zone.w, zone.h),
		BackgroundTransparency = 0.1,
	}, { radius = if compact then 6 else 10 })
	local side = if compact then 7 else 20
	local size = if compact then 12 else 28
	local aside = if compact then 82 else 170
	local title = Kit.heading(frame, "", size, {
		Name = "Title",
		Position = UDim2.fromOffset(side, if compact then 1 else 8),
		Size = UDim2.new(1, -2 * side - aside, 0, math.ceil(size * 1.15)),
	})
	Kit.text(frame, menuKey(), if compact then 10 else 14, {
		Name = "Skip",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -side, 0, if compact then 2 else 14),
		Size = UDim2.fromOffset(aside, if compact then 12 else 18),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Color.Muted,
		FontFace = Font.Strong,
	})
	local words = Kit.text(frame, "", if compact then 10 else 18, {
		Name = "Words",
		RichText = true,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		FontFace = Font.Strong,
		Position = UDim2.fromOffset(side, if compact then 15 else 44),
		Size = UDim2.new(1, -2 * side, 0, if compact then 23 else 46),
	})
	local bar = Kit.bar(frame, Color.Good, {
		Name = "Progress",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, side, 1, if compact then -1 else -10),
		Size = UDim2.new(1, -2 * side, 0, if compact then 2 else 9),
	}, { radius = if compact then 1 else 4 })

	local shown = 0
	local function draw()
		local current = STEPS[step]
		frame.Visible = lesson ~= nil and current ~= nil
		if not current then
			return
		end
		local device = State.get("Device")
		local count = if current.goal > 1 and current.id ~= "Move" then ` {math.floor(done)}/{current.goal}` else ""
		title.Text = if praising then "NICE!" else `{step}. {current.title}{count}`
		title.TextColor3 = if praising then Color.Good else Color.Gold
		words.Text = keys((current.text :: any)[device] or current.text.Keyboard)
		bar.set(done / current.goal, shown ~= step)
		if shown ~= step then
			shown = step
			Kit.pop(frame, 1.06)
		end
	end
	draw()
	card = { frame = frame, maid = maid, show = draw }
end

function Tutorial.setActive(on: boolean)
	on = on and Tutorial.on()
	if on ~= active then
		active = on
		if on then
			build()
		else
			clear()
		end
	end
end

function Tutorial.init()
	stage = Root.layer("Tutorial", Theme.Order.Hud)
	State.on("Match", onMatch)
	State.CombatFx:Connect(function(fx)
		local current = STEPS[step]
		local check = if lesson and not praising and current then CHECKS[current.id] else nil
		if check and check(fx) then
			Tutorial.advance(1)
		end
	end)
	local function again()
		if active then
			build()
		end
	end
	Root.Changed:Connect(again)
	State.on("Device", again)
end

return Tutorial
