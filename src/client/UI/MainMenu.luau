--!strict
--[[
	The home screen: the player's own fighter stands in front of the city (Controllers/MenuAvatar) and everything else keeps to the
	edges. Play is the one solid thing on it, in the middle at the bottom, and says what the match is doing; beside it the duels, below it
	the pages, both only a picture and words. Today's challenges are plain lines at the left, on a phone beside Play, where they open in a
	window. While signed up, Play leaves again.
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

local Color, Font = Theme.Color, Theme.Font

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
		return if match.inMatch then "Finding fighters" else "", nil -- nothing to wait for: the button only says Play
	elseif match.phase == "Waiting" then
		local missing = math.max(0, (match.needed or 0) - (match.joined or 0))
		return if missing > 0 then `{missing} more to start` else "Starting soon", nil
	end
	return PHASES[match.phase] or "Next match", match.endsAt
end

-- How high a challenge is, and how many of them are done, in words
local function challengeHeight(compact: boolean): number
	return if compact then 44 else 62
end
local function challengesDone(profile: any): string
	local entries, finished = profile.challenges or {}, 0
	for _, entry in entries do
		finished += if entry.done then 1 else 0
	end
	return if #entries > 0 then `{finished} of {#entries} done` else "None yet"
end

-- Today's challenges as plain lines: what to do, how far it is, the reward. The line under each fills as it goes on.
local function challenges(parent: Instance, compact: boolean, wide: number, maid: Maid.Maid)
	local size = if compact then 16 else 19
	local small = if compact then 13 else 17
	local reward = if compact then 54 else 62
	local height = challengeHeight(compact)
	Kit.list(parent, "Y", 0)
	maid:give(State.on("Profile", function(profile)
		for _, child in parent:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		local entries = profile.challenges or {}
		for i, entry in entries do
			local row = Kit.frame(parent, { Name = "Challenge", Size = UDim2.new(1, 0, 0, height), LayoutOrder = i })
			local line = math.ceil(size * 1.25)
			local top = math.floor((height - line - small * 1.25) / 2)
			Kit.text(row, entry.text, Kit.fit(entry.text, size, wide - reward - 6), {
				Position = UDim2.fromOffset(0, top),
				Size = UDim2.new(1, -reward, 0, line),
				TextColor3 = if entry.done then Color.Muted else Color.Text,
			})
			Kit.text(row, `{math.min(entry.progress, entry.goal)} / {entry.goal}`, small, {
				Position = UDim2.fromOffset(0, top + line),
				Size = UDim2.new(1, -reward, 0, math.ceil(small * 1.25)),
				TextColor3 = if entry.done then Color.Faint else Color.Muted,
			})
			local right = Kit.frame(row, {
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.new(1, 0, 0, top),
				Size = UDim2.fromOffset(reward, line),
			})
			Kit.list(right, "X", 5, {
				HorizontalAlignment = Enum.HorizontalAlignment.Right,
				VerticalAlignment = Enum.VerticalAlignment.Center,
			})
			if entry.done then
				Kit.text(right, "Done", size, {
					Size = UDim2.fromScale(0, 1),
					AutomaticSize = Enum.AutomaticSize.X,
					TextColor3 = Color.Muted,
				})
			else
				Icons.make(right, "Shard", size * 0.85, Color.Info, { LayoutOrder = 1 })
				Kit.heading(right, Format.short(entry.reward), size, {
					Size = UDim2.fromScale(0, 1),
					AutomaticSize = Enum.AutomaticSize.X,
					LayoutOrder = 2,
				})
			end
			Kit.line(row)
			if not entry.done and entry.progress > 0 then
				Kit.frame(row, {
					Name = "Progress",
					BackgroundColor3 = Color.Gold,
					AnchorPoint = Vector2.new(0, 1),
					Position = UDim2.fromScale(0, 1),
					Size = UDim2.new(math.min(1, entry.progress / math.max(entry.goal, 1)), 0, 0, 3),
					ZIndex = 2,
				})
			end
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
function MainMenu.buildChallenges(frame: Frame, _canvas: Layout.Canvas, maid: Maid.Maid): GuiObject?
	local wide = 330
	local window = Kit.window(frame, {
		Name = "ChallengesWindow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
	}, { title = "Challenges", pad = 18, onClose = Router.closePages })
	window.root.Size = UDim2.fromOffset(wide + 36, window.extra + 3 * challengeHeight(true))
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
	local margin = if compact then 16 else 48
	local middle, high = canvas.width / 2, canvas.height

	-- top: the name of the game and the currency
	local top = if compact then math.max(canvas.barHeight, 40) + 4 else math.max(canvas.barHeight + 10, 72)
	Kit.title(frame, (GameConfig.Title:gsub(" ", "\n")), if compact then 22 else 41, {
		Name = "Title",
		Position = UDim2.fromOffset(margin, top),
		Size = UDim2.new(),
		AutomaticSize = Enum.AutomaticSize.XY,
	})
	Parts.currency(frame, if compact then 17 else 24, maid, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -margin, 0, if compact then 12 else 38),
	})

	-- bottom: Play, beside it the duels, below them the pages
	local dockHeight = if compact then math.max(canvas.target, 48) else math.max(canvas.target, 76)
	local dockTop = high - dockHeight - (if compact then 3 else 16)
	local playHeight = if compact then math.max(canvas.target, 46) else math.max(canvas.target, 62)
	local playWidth = if compact then 190 else 320
	local playTop = dockTop - playHeight - (if compact then 5 else 14)
	local share = 0.58 -- of Play: the word; the rest says what the match is doing
	local play = Kit.button(frame, {
		text = "Play",
		style = "Primary",
		title = true,
		textSize = if compact then 22 else 36,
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
	local content = play.face:FindFirstChild("Content") :: Frame
	local divider = Kit.frame(play.face, {
		Name = "Divider",
		BackgroundTransparency = 0.6,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(share, 0.5),
		Size = UDim2.new(0, math.max(1, 1 / canvas.scale), 0.56, 0),
		ZIndex = 3,
	})
	local noteSize, clockSize = if compact then 13 else 18, if compact then 15 else 21
	local noteLeft = if compact then 9 else 16
	local noteRoom = playWidth * (1 - share) - noteLeft - 6
	local note = Kit.text(play.face, "", noteSize, {
		Name = "Note",
		Position = UDim2.new(share, noteLeft, 0, 0),
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Center,
		ZIndex = 3,
	})
	local clock = Kit.heading(play.face, "", clockSize, {
		Name = "Clock",
		Position = UDim2.new(share, noteLeft, 0.5, 0),
		Size = UDim2.fromOffset(noteRoom, math.ceil(clockSize * 1.25)),
		ZIndex = 3,
	})
	local function tick()
		local words, endsAt = describe(State.get("Match"))
		local left = if endsAt then endsAt - workspace:GetServerTimeNow() else 0
		clock.Text = if left > 0 then Format.clock(left) else ""
		note.Text = words
		content.Size = UDim2.fromScale(if words == "" then 1 else share, 1) -- with nothing to say the word stands in the middle
		divider.Visible = words ~= ""
		-- above the clock, or alone on two lines
		local line = math.ceil(noteSize * 1.25)
		note.TextSize = if left > 0 then Kit.fit(words, noteSize, noteRoom) else noteSize
		note.Position = UDim2.new(share, noteLeft, if left > 0 then 0.5 else 0, if left > 0 then -line else 0)
		note.Size = UDim2.new(0, noteRoom, if left > 0 then 0 else 1, if left > 0 then line else 0)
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
		note.TextColor3, clock.TextColor3 = play.label.TextColor3, play.label.TextColor3
		divider.BackgroundColor3 = play.label.TextColor3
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

	-- What stands beside Play: a picture and two lines, nothing round them. Returns the picture's place and the lines.
	local sideWidth, sideHeight = if compact then 124 else 190, if compact then math.max(canvas.target, 44) else 60
	local pictureSize = if compact then 25 else 40
	local function beside(name: string, words: string, left: boolean, press: () -> ()): (Kit.Button, Frame, TextLabel, TextLabel)
		local gap = if compact then 10 else 20
		local button = Kit.button(frame, {
			style = "Quiet",
			onActivate = press,
			props = {
				Name = name,
				Position = UDim2.fromOffset(
					if left then middle - playWidth / 2 - gap - sideWidth else middle + playWidth / 2 + gap,
					playTop + (playHeight - sideHeight) / 2
				),
				Size = UDim2.fromOffset(sideWidth, sideHeight),
			},
		})
		local edge = if compact then 6 else 10
		local picture = Kit.frame(button.face, {
			Name = "Picture",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, edge, 0.5, 0),
			Size = UDim2.fromOffset(pictureSize, pictureSize),
			ZIndex = 3,
		})
		local x = edge + pictureSize + (if compact then 8 else 14)
		local big, small = if compact then 16 else 23, if compact then 13 else 17
		local title = Kit.heading(button.face, words, big, {
			Name = "Title",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, x, 0.5, if compact then 2 else 3),
			Size = UDim2.new(1, -x, 0, math.ceil(big * 1.25)),
			ZIndex = 3,
		})
		local second = Kit.text(button.face, "", small, {
			Name = "Note",
			Position = UDim2.new(0, x, 0.5, if compact then 2 else 3),
			Size = UDim2.new(1, -x, 0, math.ceil(small * 1.25)),
			TextColor3 = Color.Muted,
			ZIndex = 3,
		})
		return button, picture, title, second
	end

	if Place.isDuel() then -- on a server for duels: the way back to all the other modes
		local home: Kit.Button, picture: Frame, title: TextLabel, second: TextLabel
		local function showHome()
			local going = not RunService:IsStudio() and travelAsked ~= nil and os.clock() - travelAsked < TRAVEL_TIME
			title.Text = if going then "Travelling" else "Main arena"
			title.TextColor3 = if going then Color.Muted else Color.Text
			home.setEnabled(not going)
			home.face.BackgroundTransparency = 1
		end
		home, picture, title, second = beside("MainArena", "Main arena", false, function()
			travelAsked = os.clock()
			Net.send("LeaveMatch") -- on a server for duels that is also the way home
			showHome()
		end)
		second.Text = "All other modes"
		Icons.make(picture, "Left", pictureSize * 0.8, Color.Text, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
		})
		maid:give(task.spawn(function()
			while true do
				task.wait(0.5)
				showHome()
			end
		end))
		showHome()
	else
		local _, picture, title, second = beside("Duels", "Duels", false, function()
			Router.push("Duels")
		end)
		local rankName = Ranks.Unranked.name
		local function showDuels()
			local status = Duels.status()
			second.Text = status or rankName
			second.TextColor3 = if status then Color.Gold else Color.Muted
			title.TextColor3 = if status then Color.Gold else Color.Text
		end
		maid:give(State.on("Profile", function(profile)
			local rank = bestRank(profile)
			rankName = rank.name
			picture:ClearAllChildren()
			RankBadge.make(picture, rank, pictureSize, {})
			showDuels()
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

	local dockWidth = if compact then 78 else 108
	for i, page in { { "Weapons", "Weapons" }, { "Cosmetics", "Cosmetics" }, { "Statistics", "Stats" }, { "Settings", "Settings" } } do
		local button = Kit.button(frame, {
			icon = page[2],
			iconSize = if compact then 18 else 30,
			style = "Quiet",
			onActivate = function()
				Router.push(page[1])
			end,
			props = {
				Name = page[1],
				Position = UDim2.fromOffset(middle + (i - 3) * dockWidth, dockTop),
				Size = UDim2.fromOffset(dockWidth, dockHeight),
			},
		})
		local words = lineBelow(button, 0.62, if compact then 13 else 18)
		words.Text = page[1]
		words.FontFace = Font.Strong
	end

	-- left: today's challenges
	if compact then
		local _, picture, _, done = beside("OpenChallenges", "Challenges", true, function()
			Router.push("Challenges")
		end)
		Icons.make(picture, "List", pictureSize, Color.Text)
		maid:give(State.on("Profile", function(profile)
			done.Text = challengesDone(profile)
		end))
	else
		local wide, head = 290, 36
		local box = Kit.frame(frame, {
			Name = "ChallengesBox",
			Position = UDim2.fromOffset(margin, math.max(top + 120, high * 0.36)),
			Size = UDim2.fromOffset(wide, head + 3 * challengeHeight(false)),
		})
		Kit.heading(box, "Daily challenges", 22, { Size = UDim2.new(1, -90, 0, 26) })
		local done = Kit.text(box, "", 17, {
			Name = "Done",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, 0, 0, 2),
			Size = UDim2.fromOffset(90, 24),
			TextXAlignment = Enum.TextXAlignment.Right,
			TextColor3 = Color.Muted,
		})
		maid:give(State.on("Profile", function(profile)
			done.Text = if #(profile.challenges or {}) > 0 then challengesDone(profile) else ""
		end))
		local lines = Kit.frame(box, {
			Name = "Challenges",
			Position = UDim2.fromOffset(0, head),
			Size = UDim2.new(1, 0, 1, -head),
		})
		challenges(lines, false, wide, maid)
	end

	-- Said once, plainly: nothing earned now will be there next time. In Studio that is normal, elsewhere something went wrong.
	local unsaved = Kit.panel(frame, {
		Name = "NotSaved",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -margin, 0, if compact then 48 else 84),
		Size = UDim2.fromOffset(0, if compact then 26 else 36),
		AutomaticSize = Enum.AutomaticSize.X,
		Visible = false,
	}, { well = true })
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
