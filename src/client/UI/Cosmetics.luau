--!strict
--[[
	Everything that can be worn. Filter by kind and weapon, look at it on the weapon, buy it with Shards or see which mastery
	level opens it, put it on or take it off. The server decides; the buttons only ask (Net.call).
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Maid = require(Shared.Util.Maid)
local Net = require(Shared.Net)
local ProgressionConfig = require(Shared.ProgressionConfig)
local WeaponConfig = require(Shared.WeaponConfig)
local State = require(script.Parent.Parent.State)
local Format = require(script.Parent.Format)
local Icons = require(script.Parent.Icons)
local Kit = require(script.Parent.Kit)
local Layout = require(script.Parent.Layout)
local Parts = require(script.Parent.Parts)
local Theme = require(script.Parent.Theme)
local WeaponPreview = require(script.Parent.WeaponPreview)

local Color, Font = Theme.Color, Theme.Font

local Cosmetics = {}

type Cosmetic = ProgressionConfig.Cosmetic

local KINDS = {
	{ id = "Skin", text = "Skins", one = "Weapon skin" },
	{ id = "Trail", text = "Trails", one = "Swing trail" },
	{ id = "ElimEffect", text = "Finishers", one = "Elimination effect" },
	{ id = "Title", text = "Titles", one = "Title" },
	{ id = "Inspect", text = "Inspects", one = "Inspect animation" },
	{ id = "Badge", text = "Badges", one = "Badge" },
}
local ORDER: { [string]: number }, ONE: { [string]: string } = {}, {}
for i, kind in KINDS do
	ORDER[kind.id], ONE[kind.id] = i, kind.one
end

-- kept while the page is closed
local kindFilter, weaponFilter, chosen = "All", nil :: string?, nil :: string?

local function weaponOf(item: Cosmetic): string?
	return item.weapon or (if item.mastery then item.mastery.weapon else nil)
end

local function brightness(color: Color3): number
	return 0.3 * color.R + 0.59 * color.G + 0.11 * color.B
end

local function colorsOf(item: Cosmetic): { Color3 }
	if item.colors and #item.colors > 0 then
		return item.colors
	end
	local out = {}
	for _, part in { "Blade", "Edge", "Gem", "Guard" } do
		local look = item.parts and item.parts[part]
		if look and look.color then
			table.insert(out, look.color)
		end
	end
	-- a dark blade cannot be seen on a dark card; such skins glow somewhere, and that is what they are bought for
	local first = 1
	while first < #out and brightness(out[first]) < 0.4 do
		first += 1
	end
	if first > 1 and brightness(out[first]) >= 0.4 then
		table.insert(out, 1, table.remove(out, first) :: Color3)
	end
	if #out == 0 then
		local def = Parts.weapon(weaponOf(item))
		table.insert(out, if def then def.color else Color.Gold)
	end
	return out
end

local function sequence(colors: { Color3 }): ColorSequence
	if #colors == 1 then
		return ColorSequence.new(colors[1])
	end
	local points = {}
	for i, color in colors do
		table.insert(points, ColorSequenceKeypoint.new((i - 1) / (#colors - 1), color))
	end
	return ColorSequence.new(points)
end

-- A small drawing of the item, for its card
local function sample(parent: Instance, item: Cosmetic, size: number)
	parent:SetAttribute("Turned", "Inside") -- see hideAtEdges in Kit
	local colors = colorsOf(item)
	local middle = { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5) }
	if item.kind == "Trail" then
		for i = 1, 3 do -- a swing fading away behind itself
			local streak = Kit.frame(parent, {
				BackgroundColor3 = Color.White,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0.5, 0, 0.5, (i - 2) * size * 0.26),
				Size = UDim2.fromOffset(size * (1.6 - math.abs(i - 2) * 0.45), size * 0.14),
				Rotation = -18,
			})
			Kit.round(streak, size * 0.07)
			Kit.new("UIGradient", { Color = sequence(colors), Transparency = NumberSequence.new(1, 0) }, streak)
		end
	elseif item.kind == "ElimEffect" then
		for i = 1, 8 do
			local angle = i / 8 * math.pi * 2
			local far = size * (if i % 2 == 0 then 0.48 else 0.34)
			Kit.diamond(parent, size * (if i % 2 == 0 then 0.13 else 0.2), colors[(i - 1) % #colors + 1], {
				Position = UDim2.new(0.5, math.cos(angle) * far, 0.5, math.sin(angle) * far),
			})
		end
		Kit.diamond(parent, size * 0.26, colors[1], { Position = UDim2.fromScale(0.5, 0.5) })
	elseif item.kind == "Title" then
		Kit.heading(parent, item.name, math.min(size * 0.4, 24), {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.new(1, -8, 0, size * 0.6),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = Color.Gold,
		})
	elseif item.kind == "Badge" then
		local badge = Kit.diamond(parent, size * 0.56, colors[1], { Position = UDim2.fromScale(0.5, 0.5) })
		Kit.stroke(badge, Color.Cream, 2)
		Icons.make(parent, item.style or weaponOf(item) or "Trophy", size * 0.42, Color.Ink, middle)
	else
		Icons.make(parent, weaponOf(item) or "Weapons", size, colors[1], middle)
	end
end

type Status = { state: "Equipped" | "Owned" | "Price" | "Level" | "None", text: string }

local function statusOf(item: Cosmetic): Status
	local profile = State.get("Profile")
	local owned = profile and profile.owned and profile.owned[item.id] == true
	if owned then
		local worn = profile.equipped and profile.equipped[ProgressionConfig.slotOf(item)] == item.id
		return { state = if worn then "Equipped" else "Owned", text = if worn then "Equipped" else "Owned" }
	elseif item.mastery then
		return { state = "Level", text = `Mastery {item.mastery.level}` }
	elseif item.price then
		return { state = "Price", text = Format.number(item.price) }
	end
	return { state = "None", text = "Special" }
end

local function listed(): { Cosmetic }
	local out: { Cosmetic } = {}
	for _, item in ProgressionConfig.Cosmetics do
		if (kindFilter == "All" or item.kind == kindFilter) and (weaponFilter == nil or weaponOf(item) == weaponFilter) then
			table.insert(out, item)
		end
	end
	table.sort(out, function(a, b)
		local ka, kb = ORDER[a.kind] or 99, ORDER[b.kind] or 99
		if ka ~= kb then
			return ka < kb
		end
		local wa, wb =
			table.find(WeaponConfig.Order, (a.weapon or "") :: any) or 0, table.find(WeaponConfig.Order, (b.weapon or "") :: any) or 0
		if wa ~= wb then
			return wa < wb
		end
		local pa = a.price or (if a.mastery then 1e6 + a.mastery.level else 1e9)
		local pb = b.price or (if b.mastery then 1e6 + b.mastery.level else 1e9)
		return if pa == pb then a.name < b.name else pa < pb
	end)
	return out
end

-- The large look at one item. Fills `area`; everything goes when the area is cleared.
local function stageItem(area: Frame, item: Cosmetic, compact: boolean)
	local weapon = weaponOf(item) or State.get("Weapon") or WeaponConfig.Order[1]
	local colors = colorsOf(item)
	if item.kind == "Title" then
		-- as others see it: over the head
		local size = if compact then 17 else 26
		Kit.heading(area, item.name, size * 0.8, {
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 0.5, -size * 0.7),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = Color.Gold,
		})
		Kit.heading(area, Players.LocalPlayer.DisplayName, size, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			TextXAlignment = Enum.TextXAlignment.Center,
		})
		local bar = Kit.bar(area, Color.Good, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0.5, size * 0.8),
			Size = UDim2.fromOffset(size * 6, size * 0.35),
		})
		bar.set(0.8, true)
		return
	elseif item.kind == "Badge" then
		sample(area, item, if compact then 90 else 170)
		return
	end
	if item.kind == "Trail" then
		for i = 1, 4 do
			local ribbon = Kit.frame(area, {
				BackgroundColor3 = Color.White,
				BackgroundTransparency = 0.15 * i,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5 - 0.03 * i, 0.38 + 0.07 * i),
				Size = UDim2.new(0.95 - 0.1 * i, 0, 0, if compact then 7 else 14),
				Rotation = -24,
			})
			Kit.round(ribbon, 7)
			Kit.new("UIGradient", { Color = sequence(colors), Transparency = NumberSequence.new(1, 0.1) }, ribbon)
		end
	end
	local preview = WeaponPreview.new(area, { ZIndex = 2 }, { drag = true, icon = if compact then 84 else 170 })
	preview.set(weapon, if item.kind == "Skin" then item.id else nil)
	if item.kind == "ElimEffect" and not Theme.calm() then
		-- a burst every so often, from the same few diamonds
		local bits = {}
		for i = 1, 12 do
			table.insert(
				bits,
				Kit.diamond(area, if compact then 9 else 16, colors[(i - 1) % #colors + 1], { ZIndex = 3, BackgroundTransparency = 1 })
			)
		end
		task.spawn(function()
			while area.Parent and bits[1].Parent do
				for i, bit in bits do
					local angle = i / #bits * math.pi * 2
					local far = if i % 2 == 0 then 0.42 else 0.3
					bit.Position = UDim2.fromScale(0.5, 0.5)
					bit.BackgroundTransparency = 0
					Kit.tween(
						bit,
						0.7,
						{ Position = UDim2.fromScale(0.5 + math.cos(angle) * far, 0.5 + math.sin(angle) * far), BackgroundTransparency = 1 }
					)
				end
				task.wait(1.7)
			end
		end)
	end
end

function Cosmetics.build(frame: Frame, canvas: Layout.Canvas, maid: Maid.Maid): GuiObject?
	local compact = canvas.compact
	local body, backButton, right = Parts.page(frame, canvas, "COSMETICS", "Looks only: nothing here changes how you fight")
	local small = if compact then 13 else 16

	-- weapon filter: press one to see only its things, again to see all
	local weaponButtons: { [string]: Kit.Button } = {}
	local side = if compact then canvas.target else math.max(canvas.target, 52)
	local rebuild: () -> ()
	if compact then
		-- no room for four buttons beside the title: one steps through them
		local button: Kit.Button
		local function show()
			button.setIcon(weaponFilter or "Weapons")
			button.setStyle(if weaponFilter then "Primary" else "Quiet")
		end
		button = Kit.button(right, {
			icon = "Weapons",
			style = "Quiet",
			textSize = 18,
			radius = 10,
			onActivate = function()
				local at = if weaponFilter then table.find(WeaponConfig.Order, weaponFilter :: any) or 0 else 0
				weaponFilter = WeaponConfig.Order[at + 1]
				show()
				rebuild()
			end,
			props = { Name = "FilterWeapon", Size = UDim2.fromOffset(side, side) },
		})
		show()
	end
	for i, id in if compact then {} else WeaponConfig.Order do
		local button = Kit.button(right, {
			icon = id,
			style = if weaponFilter == id then "Primary" else "Quiet",
			textSize = if compact then 18 else 26,
			radius = 10,
			onActivate = function()
				weaponFilter = if weaponFilter == id then nil else id
				for other, its in weaponButtons do
					its.setStyle(if weaponFilter == other then "Primary" else "Quiet")
				end
				rebuild()
			end,
			props = { Name = "Filter" .. id, Size = UDim2.fromOffset(side, side), LayoutOrder = i },
		})
		weaponButtons[id] = button
	end
	Parts.currency(right, if compact then 16 else 24, maid, { LayoutOrder = 9 })

	if next(ProgressionConfig.Cosmetics) == nil then
		Parts.empty(body, "NOTHING HERE YET", "Skins, trails and titles will appear here.", small + 2)
		return backButton.root
	end

	local tabs: { { id: string, text: string } } = { { id = "All", text = "All" } }
	local has: { [string]: boolean } = {}
	for _, item in ProgressionConfig.Cosmetics do
		has[item.kind] = true
	end
	for _, kind in KINDS do
		if has[kind.id] then
			table.insert(tabs, { id = kind.id, text = kind.text })
		end
	end
	local tabHeight = if compact then canvas.target else math.max(canvas.target, 48)
	local detailWidth = if compact then math.min(250, canvas.width * 0.36) else 400
	local gap = if compact then 8 else 24
	local gridWidth = canvas.width - 2 * (if compact then 14 else 48) - detailWidth - gap
	Kit.tabs(body, tabs, kindFilter, function(id)
		kindFilter = id
		rebuild()
	end, { height = tabHeight, textSize = if compact then 15 else 20, props = { Size = UDim2.fromOffset(gridWidth, tabHeight) } })

	local list = Kit.scroll(body, -1, {
		Name = "Grid",
		Position = UDim2.fromOffset(0, tabHeight + 8),
		Size = UDim2.new(0, gridWidth, 1, -tabHeight - 8),
	})
	local cellGap = if compact then 8 else 14
	local columns, cellWidth = Layout.columns(gridWidth - 15, if compact then 104 else 168, cellGap)
	local cellHeight = if compact then 100 else 172
	Kit.new("UIGridLayout", {
		CellSize = UDim2.fromOffset(cellWidth, cellHeight),
		CellPadding = UDim2.fromOffset(cellGap, cellGap),
		SortOrder = Enum.SortOrder.LayoutOrder,
		FillDirectionMaxCells = columns,
	}, list)

	-- details
	local panel = Kit.panel(body, {
		Name = "Details",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0, detailWidth, 1, 0),
	}, { radius = if compact then 14 else 22 })
	Kit.pad(panel, if compact then 10 else 22, if compact then 8 else 18)
	local buttonHeight = if compact then canvas.target else 60
	local textHeight = if compact then 72 else 122
	local stageArea = Kit.frame(panel, { Name = "Stage", Size = UDim2.new(1, 0, 1, -buttonHeight - textHeight - 10) })
	local facts = Kit.frame(panel, {
		Name = "Facts",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, -buttonHeight - 6),
		Size = UDim2.new(1, 0, 0, textHeight),
	})
	local name = Kit.heading(facts, "", if compact then 18 else 28)
	local kind = Kit.text(
		facts,
		"",
		small,
		{ Position = UDim2.fromOffset(0, if compact then 21 else 34), TextColor3 = Color.Gold, FontFace = Font.Strong }
	)
	local about = Kit.text(facts, "", small, {
		Position = UDim2.fromOffset(0, if compact then 38 else 58),
		Size = UDim2.new(1, 0, 1, if compact then -38 else -58),
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = Color.Muted,
	})

	local busy, sure = false, 0
	local act: Kit.Button
	local cards: { [string]: () -> () } = {}
	local function current(): Cosmetic?
		return if chosen then ProgressionConfig.Cosmetics[chosen] else nil
	end
	local function refreshButton()
		local item = current()
		act.root.Visible = item ~= nil
		if not item then
			return
		end
		local status = statusOf(item)
		local profile = State.get("Profile")
		if status.state == "Equipped" then
			act.setText("TAKE OFF")
			act.setStyle("Secondary")
			act.setEnabled(not busy)
		elseif status.state == "Owned" then
			act.setText("EQUIP")
			act.setStyle("Primary")
			act.setEnabled(not busy)
		elseif status.state == "Price" then
			local price = item.price :: number
			local enough = profile ~= nil and (profile.currency or 0) >= price
			local short = if profile then price - (profile.currency or 0) else price
			act.setStyle("Primary")
			act.setEnabled(enough and not busy)
			if not enough then
				act.setText(
					if compact
						then `{Format.short(short)} SHORT`
						else `{Format.number(short)} {ProgressionConfig.CurrencyName:upper()} SHORT`
				)
			elseif sure > os.clock() then
				act.setText(`PAY {Format.number(price)}?`)
			else
				act.setText(`BUY FOR {Format.number(price)}`)
			end
		else
			act.setText(if item.mastery then `REACH LEVEL {item.mastery.level}` else "NOT FOR SALE")
			act.setStyle("Secondary")
			act.setEnabled(false)
		end
	end
	act = Kit.button(panel, {
		text = "EQUIP",
		style = "Primary",
		textSize = if compact then 17 else 24,
		onActivate = function()
			local item = current()
			if not item or busy then
				return
			end
			local status = statusOf(item)
			local ok, message
			if status.state == "Price" then
				if sure <= os.clock() then -- the first press asks, the second pays
					sure = os.clock() + 3
					refreshButton()
					task.delay(3.05, function()
						if act.root.Parent then
							refreshButton()
						end
					end)
					return
				end
				sure = 0
				busy = true
				refreshButton()
				ok, message = Net.call("BuyCosmetic", item.id)
			else
				busy = true
				refreshButton()
				ok, message = Net.call("EquipCosmetic", item.id, status.state ~= "Equipped")
			end
			busy = false
			if ok then
				Kit.sound(if status.state == "Price" then "Reward" else "UIConfirm")
			else
				Kit.sound("UIError")
			end
			if not ok or (message and message ~= "") then
				State.Notify:Fire({ text = message or "That did not work. Try again.", style = if ok then "Good" else "Bad" })
			end
			if act.root.Parent then
				refreshButton()
			end
		end,
		props = {
			Name = "Act",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, 0, 0, buttonHeight),
		},
	})

	local function show(id: string?)
		chosen = id
		sure = 0
		stageArea:ClearAllChildren()
		local item = current()
		if item then
			stageItem(stageArea, item, compact)
			name.Text = item.name
			local def = Parts.weapon(weaponOf(item))
			kind.Text = (ONE[item.kind] or item.kind) .. (if def then ` for {def.name}` else "")
			about.Text = item.description
				.. (if item.mastery and statusOf(item).state == "Level" then ` Opens at mastery level {item.mastery.level}.` else "")
		else
			name.Text, kind.Text, about.Text = "", "", ""
		end
		for _, update in cards do
			update()
		end
		refreshButton()
	end

	local function makeCard(item: Cosmetic, order: number)
		local card, edge = Kit.card(list, { Name = item.id, LayoutOrder = order }, {
			radius = if compact then 10 else 14,
			onActivate = function()
				show(item.id)
			end,
		})
		local foot = if compact then 34 else 54
		local picture = Kit.frame(card, { Size = UDim2.new(1, 0, 1, -foot) })
		sample(picture, item, if compact then 46 else 84)
		Kit.heading(card, item.name, if compact then 13 else 18, {
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 8, 1, if compact then -17 else -28),
			Size = UDim2.new(1, -16, 0, if compact then 16 else 22),
			TextXAlignment = Enum.TextXAlignment.Center,
		})
		local low = Kit.frame(card, {
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 0, 1, if compact then -3 else -7),
			Size = UDim2.new(1, 0, 0, if compact then 15 else 20),
		})
		Kit.list(low, "X", 4, { HorizontalAlignment = Enum.HorizontalAlignment.Center, VerticalAlignment = Enum.VerticalAlignment.Center })
		local shown = ""
		cards[item.id] = function()
			local on = chosen == item.id
			edge.Color = if on then Color.Gold else Color.Line
			edge.Thickness = if on then 2.5 else 1.5
			edge.Transparency = if on then 0 else 0.35
			local status = statusOf(item)
			if shown == status.state .. status.text then
				return
			end
			shown = status.state .. status.text
			for _, child in low:GetChildren() do
				if child:IsA("GuiObject") then
					child:Destroy()
				end
			end
			local icons = { Equipped = "Check", Price = "Shard", Level = "Lock", None = "Lock" }
			local tints = { Equipped = Color.Good, Owned = Color.Muted, Price = Color.Gold, Level = Color.Faint, None = Color.Faint }
			local icon = icons[status.state]
			if icon then
				Icons.make(low, icon, small - 1, tints[status.state], { LayoutOrder = 1 })
			end
			Kit.text(low, status.text, small - 1, {
				FontFace = Font.Strong,
				Size = UDim2.fromScale(0, 1),
				AutomaticSize = Enum.AutomaticSize.X,
				TextColor3 = if status.state == "Level" or status.state == "None" then Color.Muted else tints[status.state],
				LayoutOrder = 2,
			})
		end
		return card
	end

	rebuild = function()
		for _, child in list:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		table.clear(cards)
		list.CanvasPosition = Vector2.zero
		local items = listed()
		local still = false
		for i, item in items do
			makeCard(item, i)
			still = still or item.id == chosen
		end
		show(if still then chosen elseif items[1] then items[1].id else nil)
	end
	rebuild()
	maid:give(State.on("Profile", function()
		for _, update in cards do
			update()
		end
		refreshButton()
	end))
	return backButton.root
end

return Cosmetics
