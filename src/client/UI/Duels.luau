--!strict
--[[
	The page for duels: one card for each size with the own rank, all the ranks below them where there is room, the button that
	searches, and the party beside it all.
	The server decides everything; the buttons only ask.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DuelRules = require(Shared.Util.DuelRules)
local Ranks = require(Shared.Util.Ranks)
local Maid = require(Shared.Util.Maid)
local Net = require(Shared.Net)
local State = require(script.Parent.Parent.State)
local Format = require(script.Parent.Format)
local Kit = require(script.Parent.Kit)
local Layout = require(script.Parent.Layout)
local Parts = require(script.Parent.Parts)
local RankBadge = require(script.Parent.RankBadge)
local Theme = require(script.Parent.Theme)

local Color, Font = Theme.Color, Theme.Font

local Duels = {}
local MOST = 3 -- in a party
local chosen = 1 -- kept while the page is closed
local friends: { [number]: boolean } = {} -- asked once for everybody

local function waited(info: any): string
	local now = workspace:GetServerTimeNow() -- the clock of a player's computer may be wrong
	return Format.clock(math.max(0, now - (info.since or now)))
end

-- What the button in the menu says while a search runs
function Duels.status(): string?
	local info = State.get("Queue")
	if not info or info.state == "Idle" then
		return nil
	end
	return if info.state == "Sending" then "GO!" else waited(info)
end

function Duels.build(frame: Frame, canvas: Layout.Canvas, maid: Maid.Maid): GuiObject?
	local compact = canvas.compact
	local body, backButton = Parts.page(
		frame,
		canvas,
		"DUELS",
		"Crown",
		Color.Gold,
		if compact then nil else "First to 3 rounds, no respawns. Only duels without bots count for your rank"
	)
	local small = if compact then 11 else 15
	local gap = if compact then 8 else 20
	local sideWidth = if compact then math.min(250, canvas.width * 0.4) else 360
	local left = Parts.pageWidth(canvas) - sideWidth - gap
	local findHeight = if compact then canvas.target else 78

	-- sizes
	local cardWidth = (left - 2 * gap) / 3
	local marks: { (boolean) -> () } = {}
	local ladderHeight = if compact or Parts.pageHeight(canvas) < 400 then 0 else 104
	local cardHeight = Parts.pageHeight(canvas) - findHeight - gap - (if ladderHeight > 0 then ladderHeight + gap else 0)
	local badgeSize = math.floor(math.min(cardWidth * 0.62, cardHeight * 0.38))
	type Labels = { badge: Frame?, shown: number?, holder: Frame, tier: TextLabel, bar: Kit.Bar, detail: TextLabel, record: TextLabel }
	local labels: { Labels } = {}
	local show: () -> ()
	for size = 1, 3 do
		local card, mark = Kit.card(body, {
			Name = "Size" .. size,
			Position = UDim2.fromOffset((size - 1) * (cardWidth + gap), 0),
			Size = UDim2.new(0, cardWidth, 1, cardHeight - Parts.pageHeight(canvas)),
		}, {
			color = ({ Color3.fromRGB(48, 132, 255), Color3.fromRGB(172, 66, 255), Color3.fromRGB(255, 130, 24) })[size],
			onActivate = function()
				chosen = size
				show()
			end,
		})
		marks[size] = mark
		local function line(text: string, textSize: number, y: number, color: Color3): TextLabel
			return Kit.heading(card, text, textSize, {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.fromScale(0, y),
				Size = UDim2.new(1, 0, 0, math.ceil(textSize * 1.25)),
				TextXAlignment = Enum.TextXAlignment.Center,
				TextColor3 = color,
			})
		end
		line(`{size}V{size}`, if compact then 20 else 36, 0.1, Color.Text)
		labels[size] = {
			holder = Kit.frame(card, {
				Name = "Rank",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.41),
				Size = UDim2.fromOffset(badgeSize, badgeSize),
			}),
			tier = line("", if compact then 14 else 24, 0.67, Color.Text),
			bar = Kit.bar(card, Color.Gold, {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.765),
				Size = UDim2.new(0.8, 0, 0, if compact then 7 else 12),
			}),
			detail = line("", if compact then 10 else 14, 0.845, Color.Text),
			record = line("", if compact then 10 else 14, 0.93, Color.Muted),
		}
	end
	-- every rank there is, the lowest first
	local steps: { { tier: string, name: TextLabel, back: Frame } } = {}
	if ladderHeight > 0 then
		local ladder = Kit.panel(body, {
			Name = "Ladder",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 0, 1, -findHeight - gap),
			Size = UDim2.fromOffset(left, ladderHeight),
		}, { well = true })
		for i, tier in Ranks.Tiers do
			local share = 1 / #Ranks.Tiers
			local back = Kit.frame(ladder, {
				Name = tier.name,
				BackgroundColor3 = tier.color,
				BackgroundTransparency = 1,
				Position = UDim2.new((i - 1) * share, 4, 0, 5),
				Size = UDim2.new(share, -8, 1, -10),
			})
			Kit.round(back, 7)
			local best = Ranks.List[1]
			for _, rank in Ranks.List do
				best = if rank.tier == tier.name then rank else best
			end
			RankBadge.make(back, best, 54, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 6) })
			local name = Kit.text(back, tier.name, Kit.fit(tier.name, 14, left * share - 12), {
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.new(0, 0, 1, -5),
				Size = UDim2.new(1, 0, 0, 18),
				FontFace = Font.Strong,
				TextXAlignment = Enum.TextXAlignment.Center,
			})
			steps[i] = { tier = tier.name, name = name, back = back }
		end
	end
	local find = Kit.button(body, {
		text = "FIND A DUEL",
		icon = "Play",
		style = "Primary",
		textSize = if compact then 17 else 30,
		sound = "UIConfirm",
		onActivate = function()
			local info = State.get("Queue")
			if info and info.state == "Queued" then
				Net.send("LeaveQueue")
			else
				Net.send("JoinQueue", chosen)
			end
		end,
		props = {
			Name = "Find",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.fromOffset(left, findHeight),
		},
	})

	-- party
	local panel = Kit.panel(body, {
		Name = "Party",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0, sideWidth, 1, 0),
	}, { well = true })
	Kit.pad(panel, if compact then 8 else 16, if compact then 6 else 14)
	local list = Kit.scroll(panel, if compact then 5 else 8, { Name = "People" })
	local rowHeight = if compact then canvas.target + 2 else math.max(canvas.target + 2, 46)
	local rowWidth = sideWidth - (if compact then 16 else 32) - 15 -- what the scroll bar leaves

	local function title(order: number, text: string)
		Kit.heading(list, text, small + 2, { Size = UDim2.new(1, 0, 0, small * 1.7), LayoutOrder = order, TextColor3 = Color.Gold })
	end
	-- taken: how much of the row its buttons need
	local function person(order: number, name: string, note: string?, taken: number?): Frame
		local edge = if compact then 7 else 12
		local room = rowWidth - 2 * edge - (taken or (if note then small * 4 else 0))
		local row = Kit.frame(list, {
			Name = "Person",
			BackgroundColor3 = Color.Ink,
			Size = UDim2.new(1, 0, 0, rowHeight),
			LayoutOrder = order,
		})
		Kit.round(row, 7)
		Kit.stroke(row, Color.Edge, 2)
		Kit.text(row, name, Kit.fit(name, small, room), {
			Position = UDim2.fromOffset(edge, 0),
			Size = UDim2.new(0, room, 1, 0),
			FontFace = Font.Strong,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		if note then
			Kit.text(row, note, small - 1, {
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.new(1, if compact then -7 else -12, 0, 0),
				Size = UDim2.new(0, 80, 1, 0),
				TextXAlignment = Enum.TextXAlignment.Right,
				TextColor3 = Color.Muted,
			})
		end
		return row
	end
	local function button(row: Frame, name: string, text: string, style: Kit.ButtonStyle, right: number, width: number, f: () -> ())
		Kit.button(row, {
			text = text,
			style = style,
			textSize = small,
			onActivate = f,
			props = {
				Name = name,
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -1 - right, 0.5, 0),
				Size = UDim2.new(0, width, 1, -2),
			},
		})
	end
	local function people()
		for _, child in list:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		local info = State.get("Queue") or { party = {}, invites = {} }
		local inParty: { [number]: boolean } = {}
		if #info.invites > 0 then
			title(0, "INVITATIONS")
		end
		local wide = math.max(canvas.target, if compact then 38 else 58)
		for i, from in info.invites do
			local row = person(i, from.name, nil, 2 * wide)
			button(row, "Accept", "YES", "Primary", wide + 2, wide, function()
				Net.send("AnswerParty", from.id, true)
			end)
			button(row, "Decline", "NO", "Danger", 0, wide, function()
				Net.send("AnswerParty", from.id, false)
			end)
		end
		title(10, `YOUR PARTY  {math.max(#info.party, 1)}/{MOST}`)
		for i, member in info.party do
			inParty[member.id] = true
			person(10 + i, member.name, if i == 1 and #info.party > 1 then "Leader" else nil)
		end
		if #info.party > 1 then
			Kit.button(list, {
				text = "LEAVE PARTY",
				style = "Danger",
				textSize = small,
				onActivate = function()
					Net.send("LeaveParty")
				end,
				props = { Name = "LeaveParty", Size = UDim2.new(1, 0, 0, rowHeight), LayoutOrder = 19 },
			})
		end
		if #info.party >= MOST then
			return
		end
		title(20, "INVITE")
		local others = {}
		for _, player in Players:GetPlayers() do
			if player ~= Players.LocalPlayer and not inParty[player.UserId] then
				table.insert(others, player)
			end
		end
		table.sort(others, function(a, b)
			local fa, fb = friends[a.UserId] == true, friends[b.UserId] == true
			return if fa ~= fb then fa else a.DisplayName:lower() < b.DisplayName:lower()
		end)
		for i, player in others do
			local askWidth = if compact then 66 else 100
			local label = player.DisplayName .. (if friends[player.UserId] then "  (friend)" else "")
			button(person(20 + i, label, nil, askWidth), "Invite", "INVITE", "Cyan", 0, askWidth, function()
				Net.send("InviteParty", player.UserId)
			end)
		end
		if #others == 0 then
			Kit.text(list, "Nobody else is on this server. Friends can join you from your Roblox profile.", small, {
				Size = UDim2.fromScale(1, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				TextWrapped = true,
				TextColor3 = Color.Muted,
				LayoutOrder = 21,
			})
		end
	end

	show = function()
		local info = State.get("Queue")
		local profile = State.get("Profile")
		local size = if info and info.size then info.size else chosen
		for i, mark in marks do
			mark(i == size)
			local own = profile and profile.duels and profile.duels[tostring(i)]
			local rating = if own then own.rating else DuelRules.Start
			local games = if own then own.wins + own.losses else 0
			local rank = Ranks.shown(rating, games)
			local label = labels[i]
			if label.shown ~= rank.index then -- this runs twice a second, and a badge is many frames
				label.shown = rank.index
				if label.badge then
					label.badge:Destroy()
				end
				label.badge = RankBadge.make(label.holder, rank, badgeSize)
				label.tier.Text = rank.name:upper()
				label.tier.TextColor3 = rank.color
				label.bar.setColor(rank.color)
			end
			if rank.index == 0 then
				label.bar.set(games / Ranks.Placements)
				label.detail.Text = `{if compact then "Placed" else "Placement duels"} {games}/{Ranks.Placements}`
			else
				local share, above, missing = Ranks.progress(rating)
				label.bar.set(share)
				label.detail.Text = if not above
					then `{Format.number(rating)} points`
					elseif compact then `{missing} to go`
					else `{missing} points to {above.name}`
			end
			label.record.Text = if own then `{own.wins} won, {own.losses} lost` else ""
			if i == size then
				for _, step in steps do
					local mine = step.tier == rank.tier
					step.back.BackgroundTransparency = if mine then 0.7 else 1
					step.name.TextColor3 = if mine then Color.Text else Color.Muted
				end
			end
		end
		if not info or not info.available then
			find.setText(if compact then "LIVE GAME ONLY" else "ONLY IN THE LIVE GAME")
			find.setIcon("Lock")
			find.setStyle("Secondary")
			find.setEnabled(false)
		elseif info.state == "Sending" then
			find.setText("DUEL FOUND")
			find.setIcon("Check")
			find.setStyle("Gold")
			find.setEnabled(false)
		elseif info.state == "Queued" then
			find.setText(`STOP SEARCHING  {waited(info)}`)
			find.setIcon("Close")
			find.setStyle("Danger")
			find.setEnabled(true)
		else
			find.setText(`FIND A {chosen}V{chosen}`)
			find.setIcon("Play")
			find.setStyle("Primary")
			find.setEnabled(true)
		end
	end

	maid:give(State.on("Queue", function()
		people()
		show()
	end))
	maid:give(State.on("Profile", function()
		show()
	end))
	maid:give(Players.PlayerAdded:Connect(people))
	maid:give(Players.PlayerRemoving:Connect(function()
		task.defer(function()
			if list.Parent then
				people()
			end
		end)
	end))
	maid:give(task.spawn(function()
		while true do
			task.wait(0.5)
			show()
		end
	end))
	task.spawn(function() -- asking Roblox takes a moment for each
		local news = false
		for _, player in Players:GetPlayers() do
			if player ~= Players.LocalPlayer and friends[player.UserId] == nil then
				local ok, yes = pcall(function()
					return (Players.LocalPlayer :: Player):IsFriendsWith(player.UserId)
				end)
				friends[player.UserId] = ok and yes
				news = news or (ok and yes)
			end
		end
		if news and list.Parent then
			people()
		end
	end)
	people()
	show()
	return backButton.root
end

return Duels
