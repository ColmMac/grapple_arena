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
	}, { well = true })
	local size = if compact then 30 else 56
	Icons.make(card, "Lock", size, Color.Faint, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0, 7 + art / 2),
	})
	local text = if compact then 16 else 27
	Kit.title(card, "Coming soon", Kit.fitTitle("Coming soon", text, width - 28), {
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
		onActivate = function()
			Net.send("VoteMap", id)
		end,
	})
	local frame = Kit.frame(card, { Name = "Picture", Size = UDim2.new(1, 0, 0, art), ZIndex = 0 })
	MapArt.show(frame, id, 4, maid)

	local left, size = if compact then 12 else 20, if compact then 18 else 30
	local name = map.name
	Kit.title(card, name, Kit.fitTitle(name, size, width - 2 * left), {
		Position = UDim2.fromOffset(left, art + (if compact then 8 else 16)),
		Size = UDim2.new(1, -2 * left, 0, size * 1.25),
	})
	if not compact then
		Kit.text(card, map.about, 18, {
			Position = UDim2.fromOffset(left, art + 56),
			Size = UDim2.new(1, -2 * left, 0, 44),
			TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextColor3 = Color.Muted,
		})
	end
	local row = if compact then 28 else 48
	local well = Kit.frame(card, {
		Name = "Votes",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, left, 1, if compact then -4 else -6),
		Size = UDim2.new(1, -2 * left, 0, row),
	})
	if not compact then
		Kit.line(well, { AnchorPoint = Vector2.zero, Position = UDim2.new() })
	end
	local picture = if compact then 15 else 22
	Icons.make(well, "People", picture, Color.Muted, { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromScale(0, 0.5) })
	local votes = Kit.text(well, "", if compact then 14 else 20, {
		Name = "Count",
		FontFace = Font.Strong,
		Position = UDim2.fromOffset(picture * 1.5, 0),
		Size = UDim2.new(1, -picture * 3, 1, 0),
	})
	local mark = Icons.make(well, "Check", picture, Color.Gold, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
	})
	-- what lost goes dark
	local veil =
		Kit.frame(card, { Name = "Veil", BackgroundColor3 = Color.Edge, Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = 5 })
	veil.BackgroundTransparency = 0.4
	Kit.round(veil, 4)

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
	local margin, gap = if compact then 12 else 48, if compact then 8 else 16
	local slots, choices = MapConfig.Slots, Place.choices()
	local width = math.floor(math.min((canvas.width - 2 * margin - (slots - 1) * gap) / slots, 420))
	local across = width * slots + gap * (slots - 1)
	local left = if compact then math.max(margin, canvas.barLeft + 10) else (canvas.width - across) / 2
	local titleTop = if compact then 10 else math.max(canvas.barHeight + 2, 22)
	local titleSize = if compact then 20 else 40
	local titleRoom = canvas.width - left - margin - (if compact then 100 else 150) -- the clock keeps the rest
	local title = Kit.title(frame, "", titleSize, {
		Name = "Title",
		Position = UDim2.fromOffset(left, titleTop),
		Size = UDim2.new(1, -left - 150, 0, if compact then 34 else 50),
	})
	local clock = Kit.title(frame, "", if compact then 24 else 42, {
		Name = "Clock",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, if compact then -margin else -left, 0, titleTop - (if compact then 2 else 3)),
		Size = UDim2.fromOffset(130, if compact then 38 else 56),
		TextXAlignment = Enum.TextXAlignment.Right,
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
		else Kit.text(frame, "", 21, {
			Name = "Mode",
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, -30),
			Size = UDim2.new(1, -2 * margin, 0, 34),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = Color.Muted,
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
			clock.TextColor3 = if hurry then Color.Bad else Color.Text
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
		local words = if winner then `Next map: {MapConfig.Maps[winner].name}` else "Vote for a map"
		title.Text = words:upper()
		title.TextSize = Kit.fitTitle(words, titleSize, titleRoom)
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
