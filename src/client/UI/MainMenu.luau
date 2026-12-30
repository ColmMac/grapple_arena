--!strict
--[[
	The home screen, over the city (SceneController): the logo, the one big button, a tile for every page, today's challenges.
	While signed up for a match the button leaves again and the card above it counts down.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.GameConfig)
local ModeConfig = require(Shared.ModeConfig)
local Maid = require(Shared.Util.Maid)
local Net = require(Shared.Net)
local Place = require(Shared.Place)
local ProgressionConfig = require(Shared.ProgressionConfig)
local State = require(script.Parent.Parent.State)
local Duels = require(script.Parent.Duels)
local Format = require(script.Parent.Format)
local Icons = require(script.Parent.Icons)
local Kit = require(script.Parent.Kit)
local Layout = require(script.Parent.Layout)
local Parts = require(script.Parent.Parts)
local Router = require(script.Parent.Router)
local Theme = require(script.Parent.Theme)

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

-- What the match is doing, for someone in the menu: a headline, a detail, and the clock if there is one
local function describe(match: any): (string, string, number?)
	if not match then
		return "Connecting", "Finding the arena", nil
	end
	local headline = PHASES[match.phase] or "Next match"
	local detail
	if match.phase == "Waiting" and GameConfig.Bots.Enabled then
		detail = if match.inMatch then "Finding fighters" else "Press Play to start"
	elseif match.phase == "Waiting" then
		local missing = math.max(0, (match.needed or 0) - (match.joined or 0))
		detail = if missing > 0 then `{missing} more to start` else "Starting soon"
	else
		detail = `{match.joined or 0} of {GameConfig.Match.MaxPlayers} fighters`
		local mode = if match.mode then ModeConfig.Modes[match.mode] else nil
		if mode then
			headline = mode.name
			detail = `{PHASES[match.phase] or "Next match"}, {detail}`
		end
	end
	return headline, detail, match.endsAt
end

local function matchCard(parent: Instance, compact: boolean, maid: Maid.Maid, props: { [string]: any }): Frame
	local card = Kit.panel(parent, props, { radius = if compact then 8 else 10 })
	card.Name = "MatchCard"
	local clockWidth = if compact then 78 else 122
	-- the clock stands in a well of its own
	local inset = if compact then 5 else 8
	local well = Kit.panel(card, {
		Name = "Well",
		Position = UDim2.fromOffset(inset, inset),
		Size = UDim2.new(0, clockWidth - 2 * inset, 1, -2 * inset),
	}, { radius = 6, well = true })
	local clock = Kit.heading(well, "", if compact then 19 else 29, {
		Name = "Clock",
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = Color.Gold,
	})
	local waiting = Icons.make(well, "People", if compact then 20 else 32, Color.Gold, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
	})
	local size = if compact then 14 else 19
	local headline = Kit.heading(card, "", size, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, clockWidth + 2, 0.5, if compact then 2 else 1),
		Size = UDim2.new(1, -clockWidth - 10, 0, math.ceil(size * 1.2)),
	})
	local detail = Kit.text(card, "", if compact then 12 else 15, {
		Position = UDim2.new(0, clockWidth + 2, 0.5, if compact then 2 else 3),
		Size = UDim2.new(1, -clockWidth - 10, 0, if compact then 15 else 19),
		FontFace = Font.Strong,
		TextColor3 = Color.Muted,
	})
	local endsAt: number? = nil
	local function tick()
		local left = if endsAt then endsAt - workspace:GetServerTimeNow() else nil
		clock.Text = if left and left > 0 then Format.clock(left) else ""
		waiting.Visible = clock.Text == ""
	end
	maid:give(State.on("Match", function(match)
		headline.Text, detail.Text, endsAt = describe(match)
		tick()
	end))
	if not State.get("Match") then
		headline.Text, detail.Text = describe(nil)
		tick()
	end
	maid:give(task.spawn(function()
		while true do
			task.wait(0.25)
			tick()
		end
	end))
	return card
end

-- Fits the panel to what is in it, up to `most` high
local function challenges(window: Kit.Window, compact: boolean, most: number, maid: Maid.Maid)
	local parent = window.root
	local size = if compact then 12 else 15
	local gap, rowHeight = if compact then 7 else 11, if compact then 46 else 64
	local wide = parent.Size.X.Offset - (if compact then 18 + 18 + 12 + 48 else 32 + 28 + 12 + 64) -- room for the words of a row
	local list = Kit.scroll(window.body, gap, {
		Position = UDim2.fromOffset(-3, 0),
		Size = UDim2.new(1, 12, 1, 0), -- the room a list keeps for its scroll bar lies in the edge of the window
	})
	maid:give(State.on("Profile", function(profile)
		for _, child in list:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		local entries = profile.challenges or {}
		local content = if #entries > 0 then #entries * (rowHeight + gap) - gap else size * 4
		parent.Size = UDim2.new(parent.Size.X, UDim.new(0, math.min(most, window.extra + content + 9))) -- 9: above and below in the list
		for i, entry in entries do
			local row = Kit.frame(list, {
				Name = "Challenge",
				BackgroundColor3 = Color.Ink,
				Size = UDim2.new(1, 0, 0, rowHeight),
				LayoutOrder = i,
			})
			Kit.round(row, 7)
			Kit.stroke(row, Color.Edge, 2)
			Kit.pad(row, if compact then 9 else 14, if compact then 7 else 10)
			Kit.text(row, entry.text, Kit.fit(entry.text, size, wide), {
				FontFace = Font.Strong,
				Size = UDim2.new(1, if compact then -48 else -64, 0, size + 4),
				TextColor3 = if entry.done then Color.Muted else Color.Text,
			})
			local reward =
				Kit.frame(row, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.fromOffset(60, size + 4) })
			Kit.list(
				reward,
				"X",
				4,
				{ HorizontalAlignment = Enum.HorizontalAlignment.Right, VerticalAlignment = Enum.VerticalAlignment.Center }
			)
			if entry.done then
				Icons.make(reward, "Check", size + 2, Color.Good)
			else
				Icons.make(reward, "Shard", size + 3, Color.Info, { LayoutOrder = 1 })
				Kit.heading(reward, Format.short(entry.reward), size, {
					Size = UDim2.fromScale(0, 1),
					AutomaticSize = Enum.AutomaticSize.X,
					TextColor3 = Color.Gold,
					LayoutOrder = 2,
				})
			end
			local bar = Kit.bar(row, if entry.done then Color.Good else Color.GoldDeep, {
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.new(0, 0, 1, -2),
				Size = UDim2.new(1, if compact then -58 else -76, 0, if compact then 8 else 12),
			}, { radius = 4 })
			bar.set(math.min(1, entry.progress / math.max(entry.goal, 1)), true)
			Kit.text(row, `{Format.short(math.min(entry.progress, entry.goal))} / {Format.short(entry.goal)}`, size * 0.86, {
				AnchorPoint = Vector2.new(1, 1),
				Position = UDim2.new(1, 0, 1, if compact then 2 else 3),
				Size = UDim2.fromOffset(if compact then 54 else 70, size + 4),
				FontFace = Font.Strong,
				TextXAlignment = Enum.TextXAlignment.Right,
				TextColor3 = Color.Muted,
			})
		end
		if #entries == 0 then
			Kit.text(list, `Play a match to get challenges and earn {ProgressionConfig.CurrencyName}.`, size, {
				Size = UDim2.fromScale(1, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				TextWrapped = true,
				TextColor3 = Color.Muted,
			})
		end
	end))
end

-- The name of the game like a sticker: a little askew, white over gold, with the hook hanging on to it. Returns its height.
local function logo(frame: Frame, compact: boolean, x: number, y: number): number
	local words = GameConfig.Title:split(" ")
	local size = if compact then 33 else 92
	local step = if compact then 0 else size * 0.86
	local box = Kit.frame(frame, {
		Name = "Logo",
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(if compact then 330 else 520, if compact then size * 1.2 else step * #words + size * 0.3),
		Rotation = if compact then 0 else -4,
	})
	local row = if compact then Kit.list(box, "X", size * 0.3, { VerticalAlignment = Enum.VerticalAlignment.Center }) else nil
	for i, word in words do
		local first = i == 1
		local line = Kit.heading(box, word, size, {
			Name = "Title",
			Position = UDim2.fromOffset(if first then 0 else size * 0.5, (i - 1) * step),
			Size = UDim2.fromOffset(0, size * 1.2),
			AutomaticSize = Enum.AutomaticSize.X,
			LayoutOrder = i,
		})
		Kit.outline(line, if compact then 3 else 8)
		Kit.gradient(
			line,
			if first then Color.White else Color3.fromRGB(255, 236, 92),
			if first then Color3.fromRGB(150, 222, 255) else Color.GoldDeep
		)
	end
	Icons.make(box, "Grapple", size * (if compact then 0.9 else 1.05), Color.White, {
		LayoutOrder = 9,
		Position = UDim2.fromOffset(size * 4.02, step + size * 0.1),
		Rotation = if row then 0 else 8,
	})
	return box.Size.Y.Offset
end

function MainMenu.build(frame: Frame, canvas: Layout.Canvas, maid: Maid.Maid): GuiObject?
	local compact = canvas.compact
	local margin = if compact then 16 else 56
	local width = if compact then 286 else 420

	local y = if compact then math.max(canvas.barHeight, 52) + 2 else math.max(70, canvas.height * 0.11)
	y += logo(frame, compact, margin, y) + (if compact then 4 else 18)

	matchCard(frame, compact, maid, { Position = UDim2.fromOffset(margin, y), Size = UDim2.fromOffset(width, if compact then 44 else 74) })
	y += if compact then 52 else 90

	-- beside Play: the duels, or on a server for duels the way back to all the other modes
	local away = Place.isDuel()
	local duelWidth = if away then (if compact then 132 else 200) elseif compact then 100 else 146
	local playWidth = width - duelWidth - (if compact then 8 else 14)
	local play = Kit.button(frame, {
		text = "PLAY",
		icon = "Play",
		style = "Primary",
		textSize = if away then (if compact then 18 else 29) elseif compact then 23 else 38,
		radius = if compact then 10 else 14,
		sound = "UIConfirm",
		onActivate = function()
			local match = State.get("Match")
			asked = os.clock()
			Net.send(if match and match.inMatch then "LeaveMatch" else "JoinMatch")
		end,
		props = { Name = "Play", Position = UDim2.fromOffset(margin, y), Size = UDim2.fromOffset(playWidth, if compact then 60 else 100) },
	})
	if away then
		local home: Kit.Button
		local function showHome()
			local going = not RunService:IsStudio() and travelAsked ~= nil and os.clock() - travelAsked < TRAVEL_TIME
			home.setText(if going then "TRAVELLING" else "MAIN ARENA")
			home.setEnabled(not going)
		end
		home = Kit.button(frame, {
			text = "MAIN ARENA",
			style = "Purple",
			textSize = if compact then 15 else 24,
			radius = if compact then 10 else 14,
			sound = "UIConfirm",
			onActivate = function()
				travelAsked = os.clock()
				Net.send("LeaveMatch") -- on a server for duels that is also the way home
				showHome()
			end,
			props = {
				Name = "MainArena",
				Position = UDim2.fromOffset(margin + width - duelWidth, y),
				Size = UDim2.fromOffset(duelWidth, if compact then 60 else 100),
			},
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
			text = "DUELS",
			style = "Purple",
			textSize = if compact then 19 else 30,
			radius = if compact then 10 else 14,
			onActivate = function()
				Router.push("Duels")
			end,
			props = {
				Name = "Duels",
				Position = UDim2.fromOffset(margin + width - duelWidth, y),
				Size = UDim2.fromOffset(duelWidth, if compact then 60 else 100),
			},
		})
		local function showDuels()
			local status = Duels.status()
			local info = State.get("Queue")
			local asked_ = info ~= nil and #info.invites > 0
			duels.setText(status or "DUELS")
			duels.setStyle(if status or asked_ then "Gold" else "Purple")
		end
		maid:give(State.on("Queue", showDuels))
		maid:give(task.spawn(function()
			while true do
				task.wait(0.5)
				showDuels()
			end
		end))
		showDuels()
	end
	Kit.dots(play.top, playWidth, if compact then 40 else 66, Color.White, { ZIndex = 1, BackgroundTransparency = 1 })
	y += if compact then 70 else 118
	local function showPlay()
		local match = State.get("Match")
		local waiting = asked ~= nil and os.clock() - asked < ANSWER_TIME
		play.setEnabled(match ~= nil and not waiting)
		if match and match.inMatch then
			play.setStyle("Danger")
			play.setIcon("Back")
			play.setText(if waiting then "LEAVING" else "LEAVE")
		else
			play.setStyle("Primary")
			play.setIcon("Play")
			play.setText(if waiting then "JOINING" else "PLAY")
		end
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

	-- the pages: a tile each, in its own colour
	local gap = if compact then 9 else 14
	local side = (width - 3 * gap) / 4
	for i, page in
		{
			{ "Weapons", "Weapons", "Orange" },
			{ "Cosmetics", "Cosmetics", "Purple" },
			{ "Statistics", "Stats", "Cyan" },
			{ "Settings", "Settings", "Slate" },
		}
	do
		Kit.tile(frame, {
			text = page[1],
			icon = page[2],
			style = page[3] :: any,
			side = side,
			onActivate = function()
				Router.push(page[1])
			end,
			props = { Position = UDim2.fromOffset(margin + (i - 1) * (side + gap), y) },
		})
	end

	-- right: currency and challenges
	local right = if compact then canvas.width - margin - width - 26 - margin else 380
	local top = if compact then math.max(canvas.barHeight, 52) + 6 else 112
	Parts.currency(frame, if compact then 18 else 26, maid, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -margin, 0, if compact then 12 else 36),
	})
	local window = Kit.window(frame, {
		Name = "Challenges",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -margin, 0, top),
		Size = UDim2.fromOffset(right, if compact then 200 else 300),
	}, { title = "CHALLENGES", icon = "Challenges", iconColor = Color.GoldDeep, pad = if compact then 9 else 16 })
	local noteHeight = if compact then 26 else 40
	challenges(window, compact, canvas.height - top - noteHeight - (if compact then 18 else 60), maid)

	-- Said once, plainly: nothing earned now will be there next time. In Studio that is normal, elsewhere something went wrong.
	local note = Kit.panel(frame, {
		Name = "NotSaved",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -margin, 1, if compact then -10 else -28),
		Size = UDim2.fromOffset(0, noteHeight),
		AutomaticSize = Enum.AutomaticSize.X,
		Visible = false,
	}, { radius = 8 })
	Kit.pad(note, if compact then 9 else 14, 0)
	Kit.list(note, "X", if compact then 6 else 10, { VerticalAlignment = Enum.VerticalAlignment.Center })
	Icons.make(note, "Hazard", if compact then 14 else 20, Color.Gold, { LayoutOrder = 1 })
	Kit.text(
		note,
		if RunService:IsStudio()
			then "Progress is not saved in this session."
			else "Your progress could not be loaded. Nothing is saved in this session.",
		if compact then 11 else 15,
		{ FontFace = Font.Strong, Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = 2 }
	)
	maid:give(State.on("Profile", function(profile)
		note.Visible = profile.saving == false
	end))
	return play.root
end

return MainMenu
