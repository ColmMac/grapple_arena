--!strict
--[[
	Voting for the map of the next match: one card for each slot of MapConfig, side by side. A click votes, another one moves the
	vote. Slots without a map say that one is coming. When the vote is over, the winner stays lit while the map is put in place.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Maid = require(Shared.Util.Maid)
local MapConfig = require(Shared.MapConfig)
local ModeConfig = require(Shared.ModeConfig)
local Net = require(Shared.Net)
local Place = require(Shared.Place)
local State = require(script.Parent.Parent.State)
local Format = require(script.Parent.Format)
local Icons = require(script.Parent.SoftIcons)
local Kit = require(script.Parent.SoftKit)
local Layout = require(script.Parent.Layout)
local MapArt = require(script.Parent.MapArt)
local Theme = require(script.Parent.SoftTheme)

local Color, Font = Theme.Color, Theme.Font

local MapVote = {}

type Card = { show: (votes: number, mine: boolean, winner: string?) -> () }

local function emptyCard(parent: Instance, x: number, width: number, height: number, art: number, compact: boolean)
	local card = Kit.panel(parent, {
		Name = "Empty",
		Position = UDim2.fromOffset(x, 0),
		Size = UDim2.fromOffset(width, height),
		BackgroundTransparency = 0.25,
	}, { radius = 12 })
	local size = if compact then 34 else 72
	Icons.make(card, "Lock", size, Color.Faint, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0, 7 + art / 2),
	})
	local text = if compact then 15 else 26
	Kit.heading(card, "Coming soon", Kit.fit("Coming soon", text, width - 28, true), {
		Position = UDim2.fromOffset(14, art + (if compact then 12 else 20)),
		Size = UDim2.new(1, -28, 0, text * 1.3),
		TextColor3 = Color.Muted,
	})
end

local function mapCard(
	parent: Instance,
	id: string,
	x: number,
	width: number,
	height: number,
	art: number,
	compact: boolean,
	maid: Maid.Maid
): (TextButton, Card)
	local map = MapConfig.Maps[id]
	local card, choose = Kit.card(parent, {
		Name = id,
		Position = UDim2.fromOffset(x, 0),
		Size = UDim2.fromOffset(width, height),
	}, {
		radius = 12,
		onActivate = function()
			Net.send("VoteMap", id)
		end,
	})
	local frame = Kit.frame(card, { Name = "Picture", Position = UDim2.fromOffset(7, 7), Size = UDim2.new(1, -14, 0, art) })
	Kit.round(frame, 7)
	Kit.stroke(frame)
	MapArt.show(frame, id, 7, maid)

	local left, size = if compact then 12 else 18, if compact then 17 else 30
	local name = map.name
	Kit.heading(card, name, Kit.fit(name, size, width - 2 * left, true), {
		Position = UDim2.fromOffset(left, art + (if compact then 10 else 18)),
		Size = UDim2.new(1, -2 * left, 0, size * 1.25),
	})
	if not compact then
		Kit.text(card, map.about, 16, {
			Position = UDim2.fromOffset(left, art + 60),
			Size = UDim2.new(1, -2 * left, 0, 42),
			TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextColor3 = Color.Muted,
		})
	end
	local row = if compact then 26 else 44
	local well = Kit.panel(card, {
		Name = "Votes",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 7, 1, -7),
		Size = UDim2.new(1, -14, 0, row),
	}, { radius = 7, well = true })
	Icons.make(well, "People", if compact then 15 else 24, Color.Gold, {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 10, 0.5, 0),
	})
	local votes = Kit.text(well, "", if compact then 12 else 19, {
		Name = "Count",
		FontFace = Font.Strong,
		Position = UDim2.fromOffset(if compact then 31 else 44, 0),
		Size = UDim2.new(1, if compact then -56 else -88, 1, 0),
	})
	local mark = Icons.make(well, "Check", if compact then 15 else 24, Color.Good, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
	})
	-- what lost goes dark
	local veil =
		Kit.frame(card, { Name = "Veil", BackgroundColor3 = Color.Edge, Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = 5 })
	veil.BackgroundTransparency = 0.4
	Kit.round(veil, 12)

	local before = -1
	return card,
		{
			show = function(count, mine, winner)
				votes.Text = if count == 1 then "1 vote" else `{count} votes`
				if count > before and before >= 0 then
					Kit.pop(votes)
				end
				before = count
				mark.Visible = mine
				veil.Visible = winner ~= nil and winner ~= id
				choose(if winner then winner == id else mine)
			end,
		}
end

function MapVote.build(frame: Frame, canvas: Layout.Canvas, maid: Maid.Maid): GuiObject?
	local compact = canvas.compact
	local margin, gap = if compact then 12 else 48, if compact then 10 else 24
	local slots, choices = MapConfig.Slots, Place.choices()
	local width = math.floor(math.min((canvas.width - 2 * margin - (slots - 1) * gap) / slots, 420))
	local across = width * slots + gap * (slots - 1)
	local left = if compact then math.max(margin, canvas.barLeft + 10) else (canvas.width - across) / 2
	local titleTop = if compact then 10 else math.max(canvas.barHeight + 2, 22)
	local title = Kit.heading(frame, "", if compact then 20 else 38, {
		Name = "Title",
		Position = UDim2.fromOffset(left, titleTop),
		Size = UDim2.new(1, -left - 150, 0, if compact then 34 else 50),
	})
	local clock = Kit.heading(frame, "", if compact then 28 else 46, {
		Name = "Clock",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, if compact then -margin else -left, 0, titleTop - (if compact then 2 else 3)),
		Size = UDim2.fromOffset(130, if compact then 38 else 56),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Color.Gold,
	})

	local top = if compact then math.max(canvas.barHeight + 2, 52) else math.max(titleTop + 50, 84)
	local room = canvas.height - top - (if compact then 10 else 90)
	local height = math.min(room, if compact then room else 520)
	local art = math.floor(height - (if compact then 74 else 170))
	local row = Kit.frame(frame, {
		Name = "Maps",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, top + (room - height) / 2),
		Size = UDim2.fromOffset(across, height),
	})
	local cards: { [string]: Card } = {}
	local first: GuiObject? = nil
	for i = 1, slots do
		local id, x = choices[i], (i - 1) * (width + gap)
		if id then
			local button
			button, cards[id] = mapCard(row, id, x, width, height, art, compact, maid)
			first = first or button
		else
			emptyCard(row, x, width, height, art, compact)
		end
	end
	local note = if compact
		then nil
		else Kit.heading(frame, "", 24, {
			Name = "Mode",
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, -30),
			Size = UDim2.new(1, -2 * margin, 0, 34),
			TextXAlignment = Enum.TextXAlignment.Center,
		})

	local endsAt: number? = nil
	local decided = false
	local lastWhole = -1
	local function tick()
		local remaining = if endsAt then math.max(0, endsAt - workspace:GetServerTimeNow()) else nil
		clock.Text = if remaining and not decided then Format.clock(remaining) else ""
		local whole = math.ceil(remaining or 0)
		if remaining and whole ~= lastWhole then
			local hurry = whole <= 5
			clock.TextColor3 = if hurry then Color.Bad else Color.Gold
			if hurry and whole > 0 and lastWhole ~= -1 and not decided then
				Kit.sound("CountdownTick")
			end
			lastWhole = whole
		end
	end
	maid:give(State.on("Match", function(match)
		local vote = match.vote
		if match.phase ~= "MapVote" or not vote then
			return
		end
		endsAt = match.endsAt
		local winner = vote.winner
		if winner and not decided then
			decided = true
			Kit.sound("UIConfirm")
		end
		title.Text = if winner then `Next map: {MapConfig.Maps[winner].name}` else "Vote for a map"
		for id, card in cards do
			card.show(vote.counts[id] or 0, vote.mine == id, winner)
		end
		local mode = if match.mode then ModeConfig.Modes[match.mode] else nil
		if note then
			note.Text = if mode then `Mode: {mode.name}` else ""
		end
		tick()
	end))
	maid:give(task.spawn(function()
		while true do
			task.wait(0.1)
			tick()
		end
	end))
	return first
end

return MapVote
