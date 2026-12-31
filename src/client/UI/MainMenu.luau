--!strict
--[[
	The home screen: the player's own fighter stands in front of the city (Controllers/MenuAvatar) and everything else keeps to the
	edges. Play is in the middle at the bottom and says what the match is doing; the pages are a quiet row below it; today's
	challenges are plain lines at the left, on a phone a button that opens them. While signed up, Play leaves again.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.GameConfig)
local Maid = require(Shared.Util.Maid)
local Net = require(Shared.Net)
local Place = require(Shared.Place)
local ProgressionConfig = require(Shared.ProgressionConfig)
local Ranks = require(Shared.Util.Ranks)
local State = require(script.Parent.Parent.State)
local Duels = require(script.Parent.Duels)
local Format = require(script.Parent.Format)
local Icons = require(script.Parent.SoftIcons)
local Kit = require(script.Parent.SoftKit)
local Layout = require(script.Parent.Layout)
local Parts = require(script.Parent.Parts)
local RankBadge = require(script.Parent.RankBadge)
local Router = require(script.Parent.Router)
local Theme = require(script.Parent.SoftTheme)

local Color = Theme.Color

local MainMenu = {}

local asked: number? = nil -- when Play or Leave was pressed, until the server answers
local ANSWER_TIME = 3
local travelAsked: number? = nil -- when Main Arena was pressed
local TRAVEL_TIME = 6 -- then it can be pressed again

local PHASES: { [string]: string } = {
	Waiting = "Waiting for fighters",
	Intermission = "Next match",
	MapVote = "Voting for a map",
	WeaponSelect = "Choosing weapons",
	Countdown = "About to start",
	Active = "Match running",
	Ending = "Match ending",
	Results = "Match just finished",
}

-- What the match is doing, in one line for someone in the menu, and the clock if there is one
local function describe(match: any): (string, number?)
	if not match then
		return "Connecting", nil
	end
	if match.phase == "Waiting" and GameConfig.Bots.Enabled then
		return if match.inMatch then "Finding fighters" else "Ready when you are", nil
	elseif match.phase == "Waiting" then
		local missing = math.max(0, (match.needed or 0) - (match.joined or 0))
		return if missing > 0 then `{missing} more to start` else "Starting soon", nil
	end
	return PHASES[match.phase] or "Next match", match.endsAt
end

-- Today's challenges as plain lines: what to do, a thin bar, the reward. Fills the parent from the top.
local function challenges(parent: Instance, compact: boolean, wide: number, maid: Maid.Maid)
	local size = if compact then 13 else 16
	local reward = if compact then 46 else 56
	local list = Kit.list(parent, "Y", if compact then 10 else 14)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	maid:give(State.on("Profile", function(profile)
		for _, child in parent:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		local entries = profile.challenges or {}
		for i, entry in entries do
			local line = math.ceil(size * 1.35)
			local row = Kit.frame(parent, { Name = "Challenge", Size = UDim2.new(1, 0, 0, line + 9), LayoutOrder = i })
			Kit.text(row, entry.text, Kit.fit(entry.text, size, wide - reward - 6), {
				Size = UDim2.new(1, -reward, 0, line),
				TextColor3 = if entry.done then Color.Muted else Color.Text,
			})
			local right = Kit.frame(row, {
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.fromScale(1, 0),
				Size = UDim2.fromOffset(reward, line),
			})
			Kit.list(right, "X", 4, {
				HorizontalAlignment = Enum.HorizontalAlignment.Right,
				VerticalAlignment = Enum.VerticalAlignment.Center,
			})
			if entry.done then
				Icons.make(right, "Check", size, Color.Good)
			else
				Icons.make(right, "Shard", size, Color.Info, { LayoutOrder = 1 })
				Kit.heading(right, Format.short(entry.reward), size * 0.95, {
					Size = UDim2.fromScale(0, 1),
					AutomaticSize = Enum.AutomaticSize.X,
					LayoutOrder = 2,
				})
			end
			local bar = Kit.bar(row, if entry.done then Color.Good else Color.Gold, {
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.fromScale(0, 1),
				Size = UDim2.new(1, -reward, 0, 5),
			})
			bar.set(math.min(1, entry.progress / math.max(entry.goal, 1)), true)
		end
		if #entries == 0 then
			Kit.text(parent, `Play a match to get challenges and earn {ProgressionConfig.CurrencyName}.`, size, {
				Size = UDim2.fromScale(1, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				TextWrapped = true,
				TextColor3 = Color.Muted,
			})
		end
	end))
end

-- The same in a small window, for phones
function MainMenu.buildChallenges(frame: Frame, canvas: Layout.Canvas, maid: Maid.Maid): GuiObject?
	local wide = 330
	local window = Kit.window(frame, {
		Name = "ChallengesWindow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
	}, { title = "Challenges", icon = "Challenges", pad = if canvas.compact then 14 else 22, onClose = Router.closePages })
	window.root.Size = UDim2.fromOffset(wide + 28, window.extra + 130)
	challenges(window.body, true, wide, maid)
	return if window.close then window.close.root else nil
end

-- A second, smaller line inside a button, below its words or its icon
local function lineBelow(button: Kit.Button, share: number, size: number): TextLabel
	local content = button.face:FindFirstChild("Content") :: Frame
	content.Size = UDim2.fromScale(1, share)
	return Kit.text(button.face, "", size, {
		Name = "Note",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, share),
		Size = UDim2.new(1, -8, 0, math.ceil(size * 1.3)),
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 3,
	})
end

-- The best rank among the three kinds of duel
local function bestRank(profile: any): Ranks.Rank
	local best = Ranks.Unranked
	for _, own in if profile and profile.duels then profile.duels else {} do
		local rank = Ranks.shown(own.rating or 0, (own.wins or 0) + (own.losses or 0))
		if rank.index > best.index then
			best = rank
		end
	end
	return best
end

function MainMenu.build(frame: Frame, canvas: Layout.Canvas, maid: Maid.Maid): GuiObject?
	local compact = canvas.compact
	local margin = if compact then 16 else 40
	local middle, high = canvas.width / 2, canvas.height

	-- the stone at the feet gets darker towards the row of pages
	local foot = Kit.frame(frame, {
		Name = "Foot",
		BackgroundColor3 = Color.Ink,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, if compact then 120 else 230),
		ZIndex = 0,
	})
	Kit.new("UIGradient", { Transparency = NumberSequence.new(1, 0.2), Rotation = 90 }, foot)

	-- top: the name of the game and the currency
	local top = if compact then math.max(canvas.barHeight, 40) + 4 else math.max(canvas.barHeight + 8, 40)
	local name = GameConfig.Title:lower():gsub("%f[%a]%a", string.upper) -- the menus do not shout
	Kit.heading(frame, name, if compact then 21 else 38, {
		Name = "Title",
		Position = UDim2.fromOffset(margin, top),
		Size = UDim2.fromOffset(0, if compact then 28 else 50),
		AutomaticSize = Enum.AutomaticSize.X,
	})
	Parts.currency(frame, if compact then 16 else 22, maid, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -margin, 0, if compact then 10 else 36),
	})

	-- bottom: Play, beside it the duels, below them the pages
	local dockHeight = if compact then math.max(canvas.target, 46) else math.max(canvas.target, 68)
	local dockTop = high - dockHeight - (if compact then 3 else 14)
	local playHeight = if compact then math.max(canvas.target, 48) else 76
	local playWidth = if compact then 170 else 264
	local playTop = dockTop - playHeight - (if compact then 7 else 14)
	local play = Kit.button(frame, {
		text = "Play",
		style = "Primary",
		textSize = if compact then 21 else 34,
		sound = "UIConfirm",
		onActivate = function()
			local match = State.get("Match")
			asked = os.clock()
			Net.send(if match and match.inMatch then "LeaveMatch" else "JoinMatch")
		end,
		props = {
			Name = "Play",
			Position = UDim2.fromOffset(middle - playWidth / 2, playTop),
			Size = UDim2.fromOffset(playWidth, playHeight),
		},
	})
	local noteSize = if compact then 11 else 15
	local note = lineBelow(play, if compact then 0.62 else 0.64, noteSize)
	local content = play.face:FindFirstChild("Content") :: Frame
	content.Position = UDim2.fromScale(0, 0.05)
	local function tick()
		local words, endsAt = describe(State.get("Match"))
		local left = if endsAt then endsAt - workspace:GetServerTimeNow() else 0
		if left > 0 then
			words ..= if words == PHASES.Intermission then ` in {Format.clock(left)}` else `, {Format.clock(left)}`
		end
		note.Text = words
		note.TextSize = Kit.fit(words, noteSize, playWidth - 28)
	end
	local function showPlay()
		local match = State.get("Match")
		local waiting = asked ~= nil and os.clock() - asked < ANSWER_TIME
		play.setEnabled(match ~= nil and not waiting)
		if match and match.inMatch then
			play.setStyle("Danger")
			play.setText(if waiting then "Leaving" else "Leave")
		else
			play.setStyle("Primary")
			play.setText(if waiting then "Joining" else "Play")
		end
		note.TextColor3 = play.label.TextColor3
		tick()
	end
	local wasIn: boolean? = nil
	maid:give(State.on("Match", function(match)
		if wasIn ~= nil and wasIn ~= match.inMatch then
			asked = nil
		end
		wasIn = match.inMatch
		showPlay()
	end))
	showPlay()
	maid:give(play.root.Activated:Connect(function()
		showPlay()
		task.delay(ANSWER_TIME + 0.05, function()
			if play.root.Parent then
				showPlay()
			end
		end)
	end))
	maid:give(task.spawn(function()
		while true do
			task.wait(0.25)
			tick()
		end
	end))

	local sideHeight = if compact then math.max(canvas.target, 44) else 60
	local beside = UDim2.fromOffset(middle + playWidth / 2 + (if compact then 10 else 16), playTop + (playHeight - sideHeight) / 2)
	local sideSize = UDim2.fromOffset(if compact then 124 else 176, sideHeight)
	if Place.isDuel() then -- on a server for duels: the way back to all the other modes
		local home: Kit.Button
		local function showHome()
			local going = not RunService:IsStudio() and travelAsked ~= nil and os.clock() - travelAsked < TRAVEL_TIME
			home.setText(if going then "Travelling" else "Main arena")
			home.setEnabled(not going)
		end
		home = Kit.button(frame, {
			text = "Main arena",
			textSize = if compact then 15 else 21,
			sound = "UIConfirm",
			onActivate = function()
				travelAsked = os.clock()
				Net.send("LeaveMatch") -- on a server for duels that is also the way home
				showHome()
			end,
			props = { Name = "MainArena", Position = beside, Size = sideSize },
		})
		maid:give(task.spawn(function()
			while true do
				task.wait(0.5)
				showHome()
			end
		end))
		showHome()
	else
		local duels = Kit.button(frame, {
			text = "Duels",
			textSize = if compact then 15 else 21,
			align = "Left",
			onActivate = function()
				Router.push("Duels")
			end,
			props = { Name = "Duels", Position = beside, Size = sideSize },
		})
		local badgeSize = if compact then 30 else 42
		local start = badgeSize + (if compact then 7 else 11)
		local words = duels.face:FindFirstChild("Content") :: Frame
		words.Position = UDim2.new(0, start, 0, if compact then 4 else 6)
		words.Size = UDim2.new(1, -start, 0.5, 0)
		local rankSize = if compact then 11 else 14
		local rankName = Kit.text(duels.face, "", rankSize, {
			Name = "Rank",
			Position = UDim2.new(0, start + math.floor((if compact then 15 else 21) * 0.6), 0.5, if compact then 1 else 2),
			Size = UDim2.new(1, -start - 16, 0, math.ceil(rankSize * 1.3)),
			ZIndex = 3,
		})
		local badge: Frame? = nil
		local function showDuels()
			local status = Duels.status()
			local info = State.get("Queue")
			local invited = info ~= nil and #info.invites > 0
			duels.setText(status or (if invited then "Invited" else "Duels"))
			duels.setStyle(if status or invited then "Gold" else "Secondary")
			rankName.TextColor3 = if status or invited then duels.label.TextColor3 else Color.Muted
		end
		maid:give(State.on("Profile", function(profile)
			local rank = bestRank(profile)
			rankName.Text = rank.name
			if badge then
				badge:Destroy()
			end
			badge = RankBadge.make(duels.face, rank, badgeSize, {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.new(0, if compact then 8 else 12, 0.5, 0),
				ZIndex = 3,
			})
		end))
		maid:give(State.on("Queue", showDuels))
		maid:give(task.spawn(function()
			while true do
				task.wait(0.5)
				showDuels()
			end
		end))
		showDuels()
	end

	local dockWidth = if compact then 78 else 104
	for i, page in { { "Weapons", "Weapons" }, { "Cosmetics", "Cosmetics" }, { "Statistics", "Stats" }, { "Settings", "Settings" } } do
		local button = Kit.button(frame, {
			icon = page[2],
			iconSize = if compact then 19 else 30,
			style = "Quiet",
			radius = if compact then 12 else 18,
			onActivate = function()
				Router.push(page[1])
			end,
			props = {
				Name = page[1],
				Position = UDim2.fromOffset(middle + (i - 3) * dockWidth, dockTop),
				Size = UDim2.fromOffset(dockWidth, dockHeight),
			},
		})
		lineBelow(button, 0.62, if compact then 11 else 15).Text = page[1]
	end

	-- left: today's challenges
	if compact then
		local open = Kit.button(frame, {
			text = "Challenges",
			textSize = 14,
			onActivate = function()
				Router.push("Challenges")
			end,
			props = {
				Name = "OpenChallenges",
				Position = UDim2.fromOffset(margin, playTop + (playHeight - sideHeight) / 2),
				Size = UDim2.fromOffset(124, sideHeight),
			},
		})
		local done = lineBelow(open, 0.54, 11)
		local label = open.face:FindFirstChild("Content") :: Frame
		label.Position = UDim2.fromOffset(0, 3)
		done.TextColor3 = Color.Muted
		maid:give(State.on("Profile", function(profile)
			local entries, finished = profile.challenges or {}, 0
			for _, entry in entries do
				finished += if entry.done then 1 else 0
			end
			done.Text = if #entries > 0 then `{finished} of {#entries} done` else "None yet"
		end))
	else
		local wide = 280
		local box = Kit.frame(frame, {
			Name = "ChallengesBox",
			Position = UDim2.fromOffset(margin, math.max(top + 110, high * 0.36)),
			Size = UDim2.fromOffset(wide, 190),
		})
		Kit.heading(box, "Challenges", 21, { Size = UDim2.new(1, 0, 0, 28) })
		local lines = Kit.frame(box, {
			Name = "Challenges",
			Position = UDim2.fromOffset(0, 42),
			Size = UDim2.new(1, 0, 1, -42),
		})
		challenges(lines, false, wide, maid)
	end

	-- Said once, plainly: nothing earned now will be there next time. In Studio that is normal, elsewhere something went wrong.
	local unsaved = Kit.panel(frame, {
		Name = "NotSaved",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -margin, 0, if compact then 50 else 92),
		Size = UDim2.fromOffset(0, if compact then 26 else 36),
		AutomaticSize = Enum.AutomaticSize.X,
		Visible = false,
	}, { radius = 18 })
	Kit.pad(unsaved, if compact then 10 else 14, 0)
	Kit.list(unsaved, "X", if compact then 6 else 9, { VerticalAlignment = Enum.VerticalAlignment.Center })
	Icons.make(unsaved, "Hazard", if compact then 13 else 18, Color.Gold, { LayoutOrder = 1 })
	Kit.text(
		unsaved,
		if RunService:IsStudio()
			then "Progress is not saved in this session."
			else "Your progress could not be loaded. Nothing is saved in this session.",
		if compact then 11 else 15,
		{ Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = 2 }
	)
	maid:give(State.on("Profile", function(profile)
		unsaved.Visible = profile.saving == false
	end))
	return play.root
end

return MainMenu
