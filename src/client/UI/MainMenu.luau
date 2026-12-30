--!strict
--[[
	The home screen, over the live arena: title, the one big button, the way to every page, today's challenges.
	While signed up for a match the button leaves again and the card above it counts down.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.GameConfig)
local Maid = require(Shared.Util.Maid)
local Net = require(Shared.Net)
local ProgressionConfig = require(Shared.ProgressionConfig)
local State = require(script.Parent.Parent.State)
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

local PHASES: { [string]: string } = {
	Waiting = "Waiting for fighters",
	Intermission = "Next match",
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
		detail = if match.inMatch then "Bots take the empty places" else "Press Play to start"
	elseif match.phase == "Waiting" then
		local missing = math.max(0, (match.needed or 0) - (match.joined or 0))
		detail = if missing > 0 then `{missing} more to start` else "Starting soon"
	else
		detail = `{match.joined or 0} of {GameConfig.Match.MaxPlayers} fighters`
	end
	return headline, detail, match.endsAt
end

local function matchCard(parent: Instance, compact: boolean, maid: Maid.Maid, props: { [string]: any }): Frame
	local card = Kit.panel(parent, props, { radius = if compact then 10 else 14, plain = true })
	card.Name = "MatchCard"
	local clockWidth = if compact then 68 else 108
	local clock = Kit.heading(card, "", if compact then 24 else 38, {
		Name = "Clock",
		Size = UDim2.new(0, clockWidth, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = Color.Gold,
	})
	local waiting = Icons.make(card, "People", if compact then 20 else 32, Color.Gold, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, clockWidth / 2, 0.5, 0),
	})
	local size = if compact then 15 else 20
	local headline = Kit.heading(card, "", size, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, clockWidth, 0.5, if compact then 2 else 0),
		Size = UDim2.new(1, -clockWidth - 10, 0, math.ceil(size * 1.2)),
	})
	local detail = Kit.text(card, "", if compact then 13 else 16, {
		Position = UDim2.new(0, clockWidth, 0.5, if compact then 1 else 2),
		Size = UDim2.new(1, -clockWidth - 10, 0, if compact then 15 else 19),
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
local function challenges(parent: GuiObject, compact: boolean, most: number, maid: Maid.Maid)
	local edge = if compact then 10 else 18
	Kit.pad(parent, if compact then 12 else 20, edge)
	local head = Kit.section(parent, "CHALLENGES", if compact then 18 else 24)
	local top = head.Size.Y.Offset + (if compact then 4 else 10)
	local size = if compact then 14 else 17
	local gap, rowHeight = if compact then 6 else 10, if compact then 48 else 64
	local list = Kit.scroll(parent, gap, {
		Position = UDim2.fromOffset(-3, top),
		Size = UDim2.new(1, 12, 1, -top), -- the room a list keeps for its scroll bar lies in the edge of the panel
	})
	maid:give(State.on("Profile", function(profile)
		for _, child in list:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		local entries = profile.challenges or {}
		local content = if #entries > 0 then #entries * (rowHeight + gap) - gap else size * 4
		parent.Size = UDim2.new(parent.Size.X, UDim.new(0, math.min(most, 2 * edge + top + content + 9))) -- 9: above and below in the list
		for i, entry in entries do
			local row = Kit.frame(list, {
				Name = "Challenge",
				BackgroundColor3 = Color.Ink,
				BackgroundTransparency = 0.45,
				Size = UDim2.new(1, 0, 0, rowHeight),
				LayoutOrder = i,
			})
			Kit.blade(row, 10)
			Kit.pad(row, if compact then 9 else 14, if compact then 7 else 10)
			Kit.text(row, entry.text, size, {
				Size = UDim2.new(1, if compact then -52 else -70, 0, size + 3),
				TextColor3 = if entry.done then Color.Muted else Color.Cream,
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
				Icons.make(reward, "Check", size, Color.Good)
			else
				Icons.make(reward, "Shard", size, Color.Gold, { LayoutOrder = 1 })
				Kit.heading(reward, Format.short(entry.reward), size, {
					Size = UDim2.fromScale(0, 1),
					AutomaticSize = Enum.AutomaticSize.X,
					TextColor3 = Color.Gold,
					LayoutOrder = 2,
				})
			end
			local bar = Kit.bar(row, if entry.done then Color.Good else Color.Gold, {
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.new(0, 0, 1, -2),
				Size = UDim2.new(1, if compact then -58 else -76, 0, if compact then 6 else 8),
			})
			bar.set(math.min(1, entry.progress / math.max(entry.goal, 1)), true)
			Kit.text(row, `{Format.short(math.min(entry.progress, entry.goal))} / {Format.short(entry.goal)}`, size * 0.86, {
				AnchorPoint = Vector2.new(1, 1),
				Position = UDim2.new(1, 0, 1, if compact then 2 else 3),
				Size = UDim2.fromOffset(if compact then 54 else 70, size),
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

function MainMenu.build(frame: Frame, canvas: Layout.Canvas, maid: Maid.Maid): GuiObject?
	local compact = canvas.compact
	local margin = if compact then 16 else 72
	local width = if compact then 286 else 400
	local words = GameConfig.Title:split(" ")

	-- title: on a big screen one word a line, on a phone all in one
	local y: number
	if compact then
		y = math.max(canvas.barHeight, 58) + 2
		local title = Kit.heading(
			frame,
			GameConfig.Title,
			50,
			{ Name = "Title", Position = UDim2.fromOffset(margin, y), Size = UDim2.fromOffset(width + 20, 54) }
		)
		Kit.gradient(title, Color.Cream, Color.Gold, 90)
		y += 60
	else
		y = math.max(76, canvas.height * 0.12)
		Kit.text(frame, "FREE FOR ALL ON A FLOATING ISLAND", 17, {
			FontFace = Font.Strong,
			Position = UDim2.fromOffset(margin + 4, y),
			TextColor3 = Color.Gold,
			Size = UDim2.fromOffset(width + 100, 20),
		})
		y += 18
		for i, word in words do
			local size = 118
			local line = Kit.heading(frame, word, size, {
				Name = "Title",
				Position = UDim2.fromOffset(margin, y),
				Size = UDim2.fromOffset(width + 160, size),
			})
			Kit.gradient(line, if i == 1 then Color.White else Color.Gold, if i == 1 then Color.Cream else Color.GoldDeep, 90)
			y += size * 0.8
		end
		y += 50
	end

	matchCard(frame, compact, maid, { Position = UDim2.fromOffset(margin, y), Size = UDim2.fromOffset(width, if compact then 44 else 74) })
	y += if compact then 52 else 90

	local play = Kit.button(frame, {
		text = "PLAY",
		icon = "Play",
		style = "Primary",
		textSize = if compact then 30 else 44,
		radius = if compact then 16 else 22,
		sound = "UIConfirm",
		onActivate = function()
			local match = State.get("Match")
			asked = os.clock()
			Net.send(if match and match.inMatch then "LeaveMatch" else "JoinMatch")
		end,
		props = { Name = "Play", Position = UDim2.fromOffset(margin, y), Size = UDim2.fromOffset(width, if compact then 60 else 88) },
	})
	y += if compact then 68 else 104
	local function showPlay()
		local match = State.get("Match")
		local waiting = asked ~= nil and os.clock() - asked < ANSWER_TIME
		play.setEnabled(match ~= nil and not waiting)
		if match and match.inMatch then
			play.setStyle("Secondary")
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

	-- the pages, two by two
	local gap = if compact then 8 else 12
	local cell = (width - gap) / 2
	local height = if compact then math.max(canvas.target, 46) else math.max(canvas.target, 60)
	for i, page in { { "Weapons", "Weapons" }, { "Cosmetics", "Cosmetics" }, { "Statistics", "Stats" }, { "Settings", "Settings" } } do
		Kit.button(frame, {
			text = page[1],
			icon = page[2],
			style = "Secondary",
			textSize = if compact then 17 else 22,
			align = "Left",
			onActivate = function()
				Router.push(page[1])
			end,
			props = {
				Name = page[1],
				Position = UDim2.fromOffset(margin + ((i - 1) % 2) * (cell + gap), y + ((i - 1) // 2) * (height + gap)),
				Size = UDim2.fromOffset(cell, height),
			},
		})
	end

	-- right: currency and challenges
	local right = if compact then canvas.width - margin - width - 26 - margin else 380
	local top = if compact then math.max(canvas.barHeight, 58) + 4 else 108
	Parts.currency(frame, if compact then 18 else 26, maid, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -margin, 0, if compact then 12 else 40),
	})
	local panel = Kit.panel(frame, {
		Name = "Challenges",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -margin, 0, top),
		Size = UDim2.fromOffset(right, if compact then 200 else 300),
	})
	local noteHeight = if compact then 26 else 40
	challenges(panel, compact, canvas.height - top - noteHeight - (if compact then 18 else 60), maid)

	-- Said once, plainly: nothing earned now will be there next time. In Studio that is normal, elsewhere something went wrong.
	local note = Kit.panel(frame, {
		Name = "NotSaved",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -margin, 1, if compact then -10 else -28),
		Size = UDim2.fromOffset(0, noteHeight),
		AutomaticSize = Enum.AutomaticSize.X,
		Visible = false,
	}, { radius = if compact then 8 else 12, plain = true })
	Kit.pad(note, if compact then 9 else 14, 0)
	Kit.list(note, "X", if compact then 6 else 10, { VerticalAlignment = Enum.VerticalAlignment.Center })
	Icons.make(note, "Hazard", if compact then 14 else 20, Color.Gold, { LayoutOrder = 1 })
	Kit.text(
		note,
		if RunService:IsStudio()
			then "Progress is not saved in this session."
			else "Your progress could not be loaded. Nothing is saved in this session.",
		if compact then 12 else 16,
		{ Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = 2 }
	)
	maid:give(State.on("Profile", function(profile)
		note.Visible = profile.saving == false
	end))
	return play.root
end

return MainMenu
