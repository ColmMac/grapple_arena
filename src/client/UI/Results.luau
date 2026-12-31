--!strict
--[[
	After the match: who won, the whole table, and what it was worth. Numbers count up once. Continue closes the screen; the next
	match follows by itself for everyone who stays signed up.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Maid = require(Shared.Util.Maid)
local ModeConfig = require(Shared.ModeConfig)
local Net = require(Shared.Net)
local ProgressionConfig = require(Shared.ProgressionConfig)
local Ranks = require(Shared.Util.Ranks)
local Signal = require(Shared.Util.Signal)
local State = require(script.Parent.Parent.State)
local Board = require(script.Parent.Board)
local Format = require(script.Parent.Format)
local Icons = require(script.Parent.Icons)
local Kit = require(script.Parent.Kit)
local Layout = require(script.Parent.Layout)
local Own = require(script.Parent.Own)
local Parts = require(script.Parent.Parts)
local RankBadge = require(script.Parent.RankBadge)
local Theme = require(script.Parent.Theme)
local WeaponPreview = require(script.Parent.WeaponPreview)

local Color, Font = Theme.Color, Theme.Font

local Results = {}
Results.Closed = Signal.new() -- ()

local counted = -1 -- the match whose rewards have already been counted up

local MEDALS = { Color.Gold, Color3.fromRGB(214, 226, 240), Color3.fromRGB(240, 156, 92) }

local COLUMNS = {
	{ key = "score", text = "Score", short = "Score", w = 1.25 },
	{ key = "eliminations", text = "Elims", short = "Elim", w = 1 },
	{ key = "ringOuts", text = "Ring-outs", short = "Ring", w = 1.15 },
	{ key = "assists", text = "Assists", short = "Ast", w = 1 },
	{ key = "deaths", text = "Deaths", short = "Dth", w = 1 },
}

--[[
	The table of everybody, also used by the scoreboard during the match. Returns a function that fills it.
	Rows are kept and reused: during a match this is refreshed several times a second.
]]
function Results.table(parent: Instance, compact: boolean, props: { [string]: any }?): (rows: { any }, me: number) -> ()
	local size = if compact then 11 else 16
	local rowHeight = if compact then 24 else 39
	local box = Kit.frame(parent, { Name = "Table", Size = UDim2.fromScale(1, 1) })
	Kit.set(box, props)
	local nameLeft = if compact then 28 else 48
	local numbers = 0.56 -- share of the width for the number columns
	local total = 0
	for _, column in COLUMNS do
		total += column.w
	end
	local function columnAt(i: number): (number, number)
		local before = 0
		for k = 1, i - 1 do
			before += COLUMNS[k].w
		end
		return 1 - numbers + before / total * numbers, COLUMNS[i].w / total * numbers
	end
	local head = Kit.frame(box, { Name = "Head", Size = UDim2.new(1, -15, 0, size + 6), Position = UDim2.fromOffset(3, 0) })
	Kit.text(
		head,
		"Fighter",
		size * 0.88,
		{ Position = UDim2.fromOffset(nameLeft, 0), Size = UDim2.new(0.3, 0, 1, 0), TextColor3 = Color.Muted, FontFace = Font.Strong }
	)
	for i, column in COLUMNS do
		local x, w = columnAt(i)
		Kit.text(head, if compact then column.short else column.text, size * 0.88, {
			Position = UDim2.fromScale(x, 0),
			Size = UDim2.fromScale(w, 1),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = Color.Muted,
			FontFace = Font.Strong,
		})
	end
	local list = Kit.scroll(box, if compact then 3 else 6, {
		Position = UDim2.fromOffset(0, size + 8),
		Size = UDim2.new(1, 0, 1, -size - 8),
	})
	local made: { any } = {}
	local function row(i: number): any
		if made[i] then
			return made[i]
		end
		local line =
			Kit.frame(list, { Name = "Row", Size = UDim2.new(1, 0, 0, rowHeight), LayoutOrder = i, BackgroundColor3 = Color.White })
		Kit.round(line, if compact then 4 else 7)
		Kit.stroke(line, Color.Edge, if compact then 1.5 else 2.5)
		local entry: any = { line = line, numbers = {}, weapon = "" }
		entry.place =
			Kit.heading(line, "", size * 1.05, { Size = UDim2.new(0, nameLeft - 4, 1, 0), TextXAlignment = Enum.TextXAlignment.Center })
		entry.icon = Kit.frame(line, {
			Position = UDim2.new(0, nameLeft, 0.5, 0),
			AnchorPoint = Vector2.new(0, 0.5),
			Size = UDim2.fromOffset(size * 1.2, size * 1.2),
		})
		entry.name = Kit.text(line, "", size, {
			FontFace = Font.Strong,
			Position = UDim2.fromOffset(nameLeft + size * 1.6, 0),
			Size = UDim2.new(1 - numbers, -nameLeft - size * 1.6, 1, 0),
		})
		for c in COLUMNS do
			local x, w = columnAt(c)
			entry.numbers[c] = Kit.heading(line, "", size, {
				Position = UDim2.fromScale(x, 0),
				Size = UDim2.fromScale(w, 1),
				TextXAlignment = Enum.TextXAlignment.Center,
				TextColor3 = if c == 1 then Color.Gold else Color.Text,
			})
		end
		made[i] = entry
		return entry
	end
	return function(rows: { any }, me: number)
		local placed = Board.places(rows, me)
		for i, item in placed do
			local entry = row(i)
			entry.line.Visible = true
			Kit.fill(entry.line, if item.mine then Theme.Paint.Cyan else Theme.Paint.Dark)
			entry.place.Text = Format.place(item.place)
			entry.place.TextColor3 = MEDALS[item.place] or (if item.mine then Color.Text else Color.Muted)
			entry.name.Text = item.row.name
			local team = ModeConfig.Teams[item.row.team or 0]
			entry.name.TextColor3 = if team and not item.mine then team.color else Color.Text
			local weapon = item.row.weapon or ""
			if entry.weapon ~= weapon then
				entry.weapon = weapon
				entry.icon:ClearAllChildren()
				local def = Parts.weapon(weapon)
				if def then
					Icons.make(entry.icon, weapon, size * 1.2, def.color)
				end
			end
			for c, column in COLUMNS do
				entry.numbers[c].Text = Format.number(item.row[column.key] or 0)
			end
		end
		for i = #placed + 1, #made do
			made[i].line.Visible = false
		end
	end
end

local function rewards(parent: Frame, results: any, compact: boolean, animate: boolean, maid: Maid.Maid)
	local mine = results.mine
	local size = if compact then 11 else 15
	local list = Kit.scroll(parent, if compact then 4 else 6, { Name = "Rewards" })
	if not mine then
		Kit.text(list, "Join the next match to earn rewards.", size, { TextColor3 = Color.Muted })
		return
	end
	local function line(order: number, text: string, amount: number, icon: string, color: Color3, delay: number)
		local row = Kit.frame(list, { Size = UDim2.new(1, 0, 0, size * 1.5), LayoutOrder = order })
		Kit.text(row, text, size, { Size = UDim2.new(1, -size * 5, 1, 0), FontFace = Font.Strong })
		Icons.make(row, icon, size, color, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5) })
		local value = Kit.heading(row, "+" .. Format.number(if animate then 0 else amount), size, {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -size * 1.4, 0, 0),
			Size = UDim2.new(0, 80, 1, 0),
			TextXAlignment = Enum.TextXAlignment.Right,
			TextColor3 = color,
		})
		if animate then
			maid:give(task.delay(delay, function()
				Kit.countUp(value, 0, amount, 0.45, function(n)
					return "+" .. Format.number(n)
				end)
			end))
		end
	end
	for i, part in mine.breakdown or {} do
		line(i, part.label, part.amount, "Shard", Color.Gold, 0.25 + i * 0.12)
	end
	local after = 0.4 + #(mine.breakdown or {}) * 0.12
	if #(mine.breakdown or {}) > 0 then
		Kit.frame(list, { BackgroundColor3 = Color.Line, Size = UDim2.new(1, 0, 0, 2), LayoutOrder = 50 })
	else
		Kit.text(list, `Land a hit to earn {ProgressionConfig.CurrencyName}.`, size, { TextColor3 = Color.Muted, LayoutOrder = 1 })
	end
	local sum = Kit.frame(list, { Size = UDim2.new(1, 0, 0, size * 1.9), LayoutOrder = 51 })
	Kit.heading(sum, ProgressionConfig.CurrencyName:upper(), size * 1.2, { Size = UDim2.new(1, -110, 1, 0) })
	Icons.make(sum, "Shard", size * 1.4, Color.Gold, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5) })
	local totalLabel = Kit.heading(sum, Format.number(mine.currency), size * 1.7, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -size * 1.8, 0, 0),
		Size = UDim2.new(0, 120, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Color.Gold,
	})
	if animate then
		totalLabel.Text = "0"
		maid:give(task.delay(after, function()
			Kit.countUp(totalLabel, 0, mine.currency, 0.8, Format.number)
			Kit.sound("Reward")
		end))
	end
	line(60, "Mastery XP", mine.masteryXp or 0, "Weapons", Color.Info, after + 0.3)
	local weapon = nil
	for _, row in results.rows do
		if row.id == Own.id then
			weapon = row.weapon
		end
	end
	if weapon then
		Parts.mastery(list, weapon, size, { LayoutOrder = 61 })
	end
	for i, unlocked in mine.unlocked or {} do
		local item = ProgressionConfig.Cosmetics[unlocked]
		local row = Kit.frame(list, { BackgroundColor3 = Color.White, Size = UDim2.new(1, 0, 0, size * 2.2), LayoutOrder = 70 + i })
		Kit.fill(row, Theme.Paint.Purple)
		Kit.round(row, 6)
		Kit.stroke(row, Color.Edge, 2)
		local words = `Unlocked: {if item then item.name else unlocked}`
		Icons.make(row, "Cosmetics", size * 1.2, Color.Gold, { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 8, 0.5, 0) })
		Kit.text(row, words, size, {
			FontFace = Font.Strong,
			Position = UDim2.fromOffset(size * 2.3, 0),
			Size = UDim2.new(1, -size * 2.3 - 6, 1, 0),
		})
	end
end

function Results.build(frame: Frame, canvas: Layout.Canvas, maid: Maid.Maid): GuiObject?
	local compact = canvas.compact
	local results = State.get("Results")
	if not results then
		return nil
	end
	local fresh = counted ~= results.matchId
	local animate = fresh and not Theme.calm()
	counted = results.matchId
	local margin = if compact then 12 else 48
	local winner = nil
	for _, row in results.rows do
		if row.id == results.winnerId then
			winner = row
		end
	end
	local mineWon = results.winnerId ~= nil and results.winnerId == Own.id
	local verdict = if mineWon then "VICTORY" else "MATCH OVER"
	local teamScores = results.scores
	if teamScores then
		local own = nil
		for _, row in results.rows do
			if row.id == Own.id then
				own = row.team
			end
		end
		mineWon = own ~= nil and results.winnerTeam == own
		verdict = if not results.winnerTeam then "DRAW" elseif mineWon then "VICTORY" else "DEFEAT"
		verdict ..= if own == 2 then ` {teamScores[2]}-{teamScores[1]}` else ` {teamScores[1]}-{teamScores[2]}`
	end
	if results.mode == "TUTORIAL" then
		mineWon, verdict = true, "WELL DONE"
	end
	local duel = results.duel
	local place = if results.mine and results.mode ~= "DUEL" and results.mode ~= "TUTORIAL" then results.mine.placement else nil

	-- header: my place, or the result in one word
	local left = math.max(margin, canvas.barLeft + 10)
	local title = Kit.heading(frame, verdict, if compact then 24 else 50, {
		Name = "Title",
		Position = UDim2.fromOffset(left, if compact then 8 else 18),
		Size = UDim2.fromOffset(if compact then 210 else 480, if compact then 38 else 62),
	})
	Kit.outline(title, if compact then 2.5 else 5)
	Kit.gradient(
		title,
		if mineWon then Color3.fromRGB(255, 240, 110) else Color.White,
		if mineWon then Color.GoldDeep else Color3.fromRGB(170, 222, 255)
	)
	if place then
		local badge = Kit.heading(frame, `You came {Format.ordinal(place)}`, if compact then 17 else 32, {
			Name = "Placement",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -margin, 0, if compact then 12 else 28),
			Size = UDim2.fromOffset(if compact then 190 else 400, if compact then 30 else 46),
			TextXAlignment = Enum.TextXAlignment.Right,
			TextColor3 = if place <= 3 then Color.Gold else Color.Text,
		})
		if animate then
			Kit.pop(badge, 1.3, 0.4)
		end
	end

	if duel then
		local rank = Ranks.shown(duel.rating, duel.games)
		local before = Ranks.of(duel.rating - duel.change)
		local size = if compact then 42 else 84
		local gain = `{if duel.change >= 0 then "+" else ""}{duel.change}`
		local textSize = if compact then 15 else 28
		local badge = RankBadge.make(frame, rank, size, {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -margin, 0, if compact then 5 else 6),
		})
		local label = Kit.heading(frame, if rank.index == 0 then "UNRANKED" else `{rank.name:upper()}  {gain}`, textSize, {
			Name = "Rating",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -margin - size - (if compact then 8 else 16), 0, if compact then 5 else 10),
			Size = UDim2.fromOffset(if compact then 230 else 460, math.ceil(textSize * 1.25)),
			TextXAlignment = Enum.TextXAlignment.Right,
			TextColor3 = rank.color,
		})
		local share, above, missing = Ranks.progress(duel.rating)
		local detail = if above then `{missing} points to {above.name}` else `{Format.number(duel.rating)} points`
		if rank.index == 0 then
			share, detail = duel.games / Ranks.Placements, `Placement duels {duel.games}/{Ranks.Placements}`
		end
		local barWidth = if compact then 150 else 280
		local right = UDim2.new(1, -margin - size - (if compact then 8 else 16), 0, if compact then 26 else 50)
		local bar = Kit.bar(frame, rank.color, {
			AnchorPoint = Vector2.new(1, 0),
			Position = right,
			Size = UDim2.fromOffset(barWidth, if compact then 6 else 12),
		})
		Kit.text(frame, detail, if compact then 10 else 15, {
			Name = "RankDetail",
			AnchorPoint = Vector2.new(1, 0),
			Position = right + UDim2.fromOffset(0, if compact then 9 else 18),
			Size = UDim2.fromOffset(if compact then 200 else 400, if compact then 13 else 20),
			FontFace = Font.Strong,
			TextXAlignment = Enum.TextXAlignment.Right,
		})
		local rose = rank.index > 0 and not duel.placed and rank.index > before.index
		if animate then
			-- from where it stood; after a new rank it fills from nothing, after a lost one it falls from full
			local from = if rank.index == 0
				then math.max(0, share - 1 / Ranks.Placements)
				elseif duel.placed or rose then 0
				elseif rank.index < before.index then 1
				else (Ranks.progress(duel.rating - duel.change))
			bar.set(from, true)
			maid:give(task.delay(0.6, bar.set, share))
			Kit.pop(label, 1.3, 0.4)
			Kit.pop(badge, 1.3, 0.4)
		else
			bar.set(share, true)
		end
		if fresh and (duel.placed or rose) then
			local words = if duel.placed then "YOUR FIRST RANK" elseif rank.tier ~= before.tier then "NEW RANK" else "RANK UP"
			RankBadge.reveal(frame, canvas, words, rank, not animate, maid)
		end
	end

	local top = math.max(canvas.barHeight + 2, if compact then 52 else 96)
	local buttonHeight = if compact then canvas.target else 66
	local height = canvas.height - top - buttonHeight - (if compact then 16 else 44)
	local gap = if compact then 10 else 22
	local usable = canvas.width - 2 * margin
	local across = if compact then usable else math.min(usable, 1500)
	local start = (canvas.width - across) / 2
	local sideWidth = if compact then across * 0.36 else math.min(400, across * 0.33)
	local winnerHeight = if compact then 0 else height * 0.36

	-- winner spotlight; on a phone it is a strip above the table
	local function spotlight(box: Frame, small: boolean)
		local def = Parts.weapon(if winner then winner.weapon else nil)
		if small then
			Icons.make(box, "Trophy", 24, Color.Gold, { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 12, 0.5, 0) })
			Kit.text(
				box,
				"Winner",
				11,
				{ Position = UDim2.fromOffset(46, 5), Size = UDim2.new(1, -54, 0, 14), TextColor3 = Color.Gold, FontFace = Font.Strong }
			)
			Kit.heading(
				box,
				if winner then winner.name else "Nobody",
				16,
				{ Position = UDim2.fromOffset(46, 18), Size = UDim2.new(1, -54, 0, 23) }
			)
			return
		end
		if def then
			local preview = WeaponPreview.new(
				box,
				{ Position = UDim2.fromOffset(0, 8), Size = UDim2.new(1, 0, 1, -80) },
				{ drag = true, icon = 90 }
			)
			preview.set(def.id, nil)
		end
		Kit.heading(box, "WINNER", 15, {
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 0, 1, -52),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = Color.Gold,
		})
		local name = if winner then winner.name else "Nobody"
		local label = Kit.heading(box, name, Kit.fit(name, 32, sideWidth - 40, true), {
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 14, 1, -8),
			Size = UDim2.new(1, -28, 0, 44),
			TextXAlignment = Enum.TextXAlignment.Center,
		})
		if animate then
			Kit.pop(label, 1.25, 0.45)
		end
	end

	local tableWidth = across - sideWidth - gap
	local stripHeight = if compact then 44 else 0
	local winnerBox = Kit.panel(frame, {
		Name = "Winner",
		Position = UDim2.fromOffset(start, top),
		Size = if compact then UDim2.fromOffset(tableWidth, stripHeight) else UDim2.fromOffset(sideWidth, winnerHeight),
	}, { radius = if compact then 8 else 12 })
	local champion = Parts.weapon(if winner then winner.weapon else nil)
	local paint = if champion then Theme.paint(champion.color) else Theme.Paint.Gold
	winnerBox.BackgroundColor3 = Color.White
	local wash = winnerBox:FindFirstChildOfClass("UIGradient") :: UIGradient
	wash.Color = ColorSequence.new(paint.bottom, paint.lip)
	Kit.rim(winnerBox, if compact then 8 else 12, paint.line, 2, 0.1)
	spotlight(winnerBox, compact)

	local rewardsBox = Kit.panel(frame, {
		Name = "RewardsBox",
		Position = if compact then UDim2.fromOffset(start + tableWidth + gap, top) else UDim2.fromOffset(start, top + winnerHeight + gap),
		Size = if compact then UDim2.fromOffset(sideWidth, height) else UDim2.fromOffset(sideWidth, height - winnerHeight - gap),
	}, { radius = if compact then 8 else 12 })
	Kit.pad(rewardsBox, if compact then 10 else 20, if compact then 8 else 16, if compact then 4 else 10)
	rewards(rewardsBox, results, compact, animate, maid)

	local tableBox = Kit.panel(frame, {
		Name = "TableBox",
		Position = if compact then UDim2.fromOffset(start, top + stripHeight + 8) else UDim2.fromOffset(start + sideWidth + gap, top),
		Size = if compact then UDim2.fromOffset(tableWidth, height - stripHeight - 8) else UDim2.fromOffset(tableWidth, height),
	}, { radius = if compact then 8 else 12 })
	Kit.pad(tableBox, if compact then 8 else 24, if compact then 6 else 18, if compact then 4 else 14)
	Results.table(tableBox, compact)(results.rows, Own.id)

	local function close()
		Results.Closed:Fire()
	end
	local buttonWidth = if compact then 210 else 340
	local textSize = if compact then 15 else 25
	local continue_ = Kit.button(frame, {
		text = if results.mode == "DUEL" then "REMATCH" else "CONTINUE",
		style = "Primary",
		textSize = textSize,
		sound = "UIConfirm",
		onActivate = function()
			if results.mode == "DUEL" then
				Net.send("Rematch") -- the screen stays until everybody has answered
			else
				close()
			end
		end,
		props = {
			Name = "Continue",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0.5, gap / 2, 1, if compact then -6 else -24),
			Size = UDim2.fromOffset(buttonWidth, buttonHeight),
		},
	})
	Kit.button(frame, {
		text = "LEAVE TO MENU",
		style = "Danger",
		textSize = textSize,
		sound = "UIBack",
		onActivate = function()
			Net.send("LeaveMatch")
			close()
		end,
		props = {
			Name = "Leave",
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.new(0.5, -gap / 2, 1, if compact then -6 else -24),
			Size = UDim2.fromOffset(buttonWidth, buttonHeight),
		},
	})
	if results.mode == "DUEL" then
		maid:give(State.on("RematchVotes", function(votes)
			if not votes.open then
				continue_.setText(if votes.all > 0 and votes.yes == votes.all then "HERE WE GO" else "NO REMATCH")
				continue_.setEnabled(false)
			elseif votes.mine then
				continue_.setText(`WAITING {votes.yes}/{votes.all}`)
				continue_.setEnabled(false)
			else
				continue_.setText(if votes.yes > 0 then `REMATCH {votes.yes}/{votes.all}` else "REMATCH")
				continue_.setEnabled(true)
			end
		end))
	end
	return continue_.root
end

return Results
