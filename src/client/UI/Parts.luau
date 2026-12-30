--!strict
-- Pieces that several screens share: page header, currency, weapon facts, mastery.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Maid = require(Shared.Util.Maid)
local ProgressionConfig = require(Shared.ProgressionConfig)
local Types = require(Shared.Types)
local WeaponConfig = require(Shared.WeaponConfig)
local State = require(script.Parent.Parent.State)
local Format = require(script.Parent.Format)
local Icons = require(script.Parent.Icons)
local Kit = require(script.Parent.Kit)
local Layout = require(script.Parent.Layout)
local Mastery = require(script.Parent.Mastery)
local Router = require(script.Parent.Router)
local Theme = require(script.Parent.Theme)

local Color, Font = Theme.Color, Theme.Font

local Parts = {}

Parts.SkillNames = { "Easy to pick up", "Takes practice", "Hard to master" }

function Parts.weapon(id: string?): Types.WeaponDef?
	return if id then (WeaponConfig.Weapons :: any)[id] else nil
end

-- Shards in hand, up to date while it is on screen
function Parts.currency(parent: Instance, size: number, maid: Maid.Maid, props: { [string]: any }?): Frame
	local box = Kit.frame(parent, {
		Name = "Currency",
		BackgroundColor3 = Color.Ink,
		BackgroundTransparency = 0.35,
		Size = UDim2.fromOffset(0, math.floor(size * 1.8)),
		AutomaticSize = Enum.AutomaticSize.X,
	})
	Kit.blade(box, size * 0.6)
	Kit.stroke(box, Color.Gold, 1.5, 0.45)
	Kit.pad(box, size * 0.6, 0)
	Kit.list(box, "X", size * 0.4, { VerticalAlignment = Enum.VerticalAlignment.Center })
	Icons.make(box, "Shard", size, Color.Gold, { LayoutOrder = 1 })
	local label = Kit.heading(box, "–", size, { Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = 2 })
	local before: number? = nil
	maid:give(State.on("Profile", function(profile)
		local now = profile.currency or 0
		if before and before ~= now then
			Kit.countUp(label, before, now, 0.5, Format.number)
		else
			label.Text = Format.number(now)
		end
		before = now
	end))
	return Kit.set(box, props)
end

-- The top of a page: back, title, and room on the right. Sits beside Roblox's own buttons. Returns the area below it.
function Parts.page(frame: Frame, canvas: Layout.Canvas, title: string, note: string?): (Frame, Kit.Button, Frame)
	local compact = canvas.compact
	local margin = if compact then 14 else 48
	local height = if compact then math.max(canvas.target, 44) else math.max(canvas.target, 56)
	-- on a phone beside Roblox's buttons, elsewhere below them and in line with the page
	local left = if compact then math.max(margin, canvas.barLeft + 10) else margin
	local headTop = if compact then 6 else math.max(canvas.barHeight + 2, 18)
	local head = Kit.frame(frame, {
		Name = "Header",
		Position = UDim2.fromOffset(left, headTop),
		Size = UDim2.new(1, -left - margin, 0, height),
	})
	local back = Kit.button(head, {
		icon = "Back",
		textSize = if compact then 18 else 22,
		style = "Secondary",
		sound = "UIBack",
		onActivate = Router.back,
		props = { Name = "BackButton", Size = UDim2.fromOffset(height, height) },
	})
	local size = if compact then 26 else 40
	Kit.heading(head, title, size, {
		Name = "Title",
		Position = UDim2.new(0, height + (if compact then 12 else 20), 0, 0),
		Size = UDim2.new(0.6, 0, 1, if note and not compact then -16 else 0),
	})
	if note and not compact then
		Kit.text(head, note, 16, {
			Position = UDim2.new(0, height + 20, 1, -18),
			Size = UDim2.new(0.6, 0, 0, 18),
			TextColor3 = Color.Muted,
		})
	end
	local right = Kit.frame(
		head,
		{ Name = "Right", AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0.5, 0, 1, 0) }
	)
	Kit.list(right, "X", 12, { HorizontalAlignment = Enum.HorizontalAlignment.Right, VerticalAlignment = Enum.VerticalAlignment.Center })
	local top = math.max(headTop + height + (if compact then 8 else 16), canvas.barHeight + 4)
	local body = Kit.frame(frame, {
		Name = "Body",
		Position = UDim2.fromOffset(margin, top),
		Size = UDim2.new(1, -2 * margin, 1, -top - (if compact then 8 else 32)),
	})
	return body, back, right
end

local STATS = { { "damage", "Damage" }, { "speed", "Speed" }, { "range", "Range" }, { "knockback", "Knockback" } }

-- Four labelled bars. Width comes from the parent; height is 4 rows.
function Parts.stats(parent: Instance, def: Types.WeaponDef, size: number, rowHeight: number, props: { [string]: any }?): Frame
	local box = Kit.frame(parent, { Name = "Stats", Size = UDim2.new(1, 0, 0, rowHeight * 4) })
	local labelWidth = math.floor(size * 5.2)
	for i, stat in STATS do
		local y = (i - 1) * rowHeight
		Kit.text(box, stat[2], size, {
			Position = UDim2.fromOffset(0, y),
			Size = UDim2.fromOffset(labelWidth, rowHeight),
			TextColor3 = Color.Muted,
		})
		local bar = Kit.bar(box, def.color, {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromOffset(labelWidth, y + rowHeight / 2),
			Size = UDim2.new(1, -labelWidth, 0, math.max(6, math.floor(size * 0.55))),
		})
		bar.set((def.stats :: any)[stat[1]] or 0, true)
	end
	return Kit.set(box, props)
end

function Parts.difficulty(parent: Instance, def: Types.WeaponDef, size: number, props: { [string]: any }?): Frame
	local row = Kit.frame(parent, { Name = "Difficulty", Size = UDim2.new(1, 0, 0, math.floor(size * 1.4)) })
	Kit.pips(row, 3, def.difficulty, size * 0.62, def.color, { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromScale(0, 0.5) })
	Kit.text(row, Parts.SkillNames[def.difficulty] or "", size, {
		Position = UDim2.fromOffset(size * 3.6, 0),
		Size = UDim2.new(1, -size * 3.6, 1, 0),
		TextColor3 = Color.Muted,
	})
	return Kit.set(row, props)
end

-- Special ability: icon, name, waiting time, and what it does.
-- lines: room for this many lines of text, whatever the text needs, so that boxes side by side are equally high
function Parts.special(parent: Instance, def: Types.WeaponDef, size: number, lines: number?, props: { [string]: any }?): Frame
	local box = Kit.frame(parent, {
		Name = "Special",
		BackgroundColor3 = Color.Ink,
		BackgroundTransparency = 0.45,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
	})
	Kit.blade(box, 10)
	Kit.pad(box, size * 0.7, size * 0.55)
	Kit.list(box, "Y", size * 0.25)
	local head = Kit.frame(box, { Size = UDim2.new(1, 0, 0, math.floor(size * 1.5)), LayoutOrder = 1 })
	Icons.make(
		head,
		"Special:" .. def.id,
		math.floor(size * 1.3),
		def.color,
		{ AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromScale(0, 0.5) }
	)
	Kit.heading(head, def.special.name, math.floor(size * 1.25), {
		Position = UDim2.fromOffset(size * 1.8, 0),
		Size = UDim2.new(1, -size * 4, 1, 0),
	})
	Kit.text(head, `{def.special.cooldown} s`, size, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0, size * 3, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Color.Muted,
	})
	Kit.text(box, def.special.description, size, {
		Size = UDim2.new(1, 0, 0, if lines then math.ceil(size * 1.12 * lines) else 0),
		AutomaticSize = if lines then Enum.AutomaticSize.None else Enum.AutomaticSize.Y,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = Color.Cream,
		LayoutOrder = 2,
	})
	return Kit.set(box, props)
end

function Parts.masteryOf(weapon: string): (number, number)
	local profile = State.get("Profile")
	local entry = profile and profile.mastery and profile.mastery[weapon]
	return if entry then entry.level or 1 else 1, if entry then entry.xp or 0 else 0
end

-- "Mastery 4" with a bar towards 5
function Parts.mastery(parent: Instance, weapon: string, size: number, props: { [string]: any }?): Frame
	local def = Parts.weapon(weapon)
	local level, xp = Parts.masteryOf(weapon)
	local have, need = Mastery.progress(ProgressionConfig.Mastery, xp, level)
	local box = Kit.frame(parent, { Name = "Mastery", Size = UDim2.new(1, 0, 0, math.floor(size * 2.1)) })
	Kit.text(box, `Mastery {level}`, size, {
		FontFace = Font.Strong,
		Size = UDim2.new(0.5, 0, 0, math.ceil(size * 1.2)),
	})
	Kit.text(box, if need > 0 then `{Format.number(have)} / {Format.number(need)} XP` else "Highest level", size * 0.88, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0.5, 0, 0, math.ceil(size * 1.2)),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Color.Muted,
	})
	local bar = Kit.bar(box, if def then def.color else Color.Gold, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, math.max(5, math.floor(size * 0.45))),
	})
	bar.set(if need > 0 then have / need else 1, true)
	return Kit.set(box, props)
end

-- What the next levels of a weapon give: cosmetics that name a mastery level, nearest first
function Parts.masteryRewards(weapon: string): { { level: number, name: string, kind: string } }
	local out = {}
	for _, cosmetic in ProgressionConfig.Cosmetics do
		local need = cosmetic.mastery
		if need and need.weapon == weapon then
			table.insert(out, { level = need.level, name = cosmetic.name, kind = cosmetic.kind })
		end
	end
	table.sort(out, function(a, b)
		return if a.level == b.level then a.name < b.name else a.level < b.level
	end)
	return out
end

-- Everything about a weapon under each other in a scrolling column: for the collection, and for choosing on a small screen
function Parts.weaponInfo(
	parent: Instance,
	weapon: string,
	compact: boolean,
	withMastery: boolean,
	props: { [string]: any }?
): ScrollingFrame?
	local def = Parts.weapon(weapon)
	if not def then
		return nil
	end
	local size = if compact then 13 else 17
	local list = Kit.scroll(parent, if compact then 7 else 14, props)
	list.Name = "Info"
	local head = Kit.frame(list, { Name = "Head", Size = UDim2.new(1, 0, 0, if compact then 28 else 48), LayoutOrder = 1 })
	Kit.heading(head, def.name:upper(), if compact then 24 else 42, { Size = UDim2.fromScale(1, 1) })
	local facts = Kit.frame(list, { Name = "Facts", Size = UDim2.new(1, 0, 0, math.ceil(size * 1.5)), LayoutOrder = 2 })
	Kit.list(facts, "X", size * 0.8, { VerticalAlignment = Enum.VerticalAlignment.Center })
	Kit.chip(facts, def.role, size, def.color, { LayoutOrder = 1 })
	Parts.difficulty(facts, def, size, { LayoutOrder = 2, Size = UDim2.new(0, size * 11, 1, 0) })
	Kit.text(list, def.description, size, {
		Name = "Description",
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextWrapped = true,
		TextColor3 = Color.Cream,
		LayoutOrder = 3,
	})
	if withMastery then
		Parts.mastery(list, weapon, size, { LayoutOrder = 4 })
	end
	Parts.stats(list, def, size, if compact then 17 else 26, { LayoutOrder = 5 })
	Parts.special(list, def, size, nil, { LayoutOrder = 6 })
	Kit.text(list, `On the rope, {def.rope.name}: {def.rope.description}`, size, {
		Name = "RopeMove",
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextWrapped = true,
		TextColor3 = Color.Cream,
		LayoutOrder = 6,
	})
	if withMastery then
		local level = Parts.masteryOf(weapon)
		local rewards = Parts.masteryRewards(weapon)
		if #rewards > 0 then
			Kit.section(list, "MASTERY REWARDS", if compact then 15 else 20, { LayoutOrder = 7 })
			for i, reward in rewards do
				local got = level >= reward.level
				local row = Kit.frame(list, { Name = "Reward", Size = UDim2.new(1, 0, 0, math.ceil(size * 1.5)), LayoutOrder = 7 + i })
				Icons.make(row, if got then "Check" else "Lock", size, if got then Color.Good else Color.Faint, {
					AnchorPoint = Vector2.new(0, 0.5),
					Position = UDim2.fromScale(0, 0.5),
				})
				Kit.text(row, reward.name, size, {
					Position = UDim2.fromOffset(size * 1.7, 0),
					Size = UDim2.new(1, -size * 7, 1, 0),
					TextColor3 = if got then Color.Cream else Color.Muted,
				})
				Kit.text(row, `Level {reward.level}`, size, {
					AnchorPoint = Vector2.new(1, 0),
					Position = UDim2.fromScale(1, 0),
					Size = UDim2.new(0, size * 5, 1, 0),
					TextXAlignment = Enum.TextXAlignment.Right,
					TextColor3 = Color.Muted,
				})
			end
		end
	end
	return list
end

-- The four weapons under each other. `note` gives the small line below each name (nil: none). Returns the buttons by id and a way to mark one.
function Parts.weaponStrip(
	parent: Instance,
	compact: boolean,
	selected: string,
	note: ((weapon: string) -> string)?,
	onSelect: (weapon: string) -> (),
	props: { [string]: any }?
): ({ [string]: TextButton }, (string) -> ())
	local strip = Kit.frame(parent, { Name = "Strip", Size = UDim2.fromScale(1, 1) })
	Kit.set(strip, props)
	local gap = if compact then 6 else 12
	local count = #WeaponConfig.Order
	local buttons: { [string]: TextButton }, marks = {}, {} :: { [string]: (boolean) -> () }
	local function mark(id: string)
		for other, show in marks do
			show(other == id)
		end
	end
	for i, id in WeaponConfig.Order do
		local def = WeaponConfig.Weapons[id]
		local card, edge = Kit.card(strip, {
			Name = id,
			Position = UDim2.new(0, 0, (i - 1) / count, if i > 1 then gap / 2 else 0),
			Size = UDim2.new(1, 0, 1 / count, if i == 1 or i == count then -gap / 2 else -gap),
		}, {
			radius = if compact then 10 else 14,
			color = def.color,
			onActivate = function()
				mark(id)
				onSelect(id)
			end,
		})
		local icon = if compact then 28 else 58
		Icons.make(
			card,
			id,
			icon,
			def.color,
			{ AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, if compact then 8 else 18, 0.5, 0) }
		)
		local left = icon + (if compact then 14 else 34)
		local size = if compact then 14 else 23
		local small = if note then note(id) else nil
		Kit.heading(card, def.name, size, {
			AnchorPoint = Vector2.new(0, if small then 1 else 0.5),
			Position = UDim2.new(0, left, 0.5, if small then 3 else 0),
			Size = UDim2.new(1, -left - 4, 0, math.ceil(size * 1.2)),
		})
		if small then
			Kit.text(card, small, if compact then 12 else 16, {
				Position = UDim2.new(0, left, 0.5, if compact then 2 else 4),
				Size = UDim2.new(1, -left - 4, 0, if compact then 14 else 19),
				TextColor3 = Color.Muted,
			})
		end
		buttons[id] = card
		marks[id] = function(on: boolean)
			edge.Color = if on then def.color else Color.Line
			edge.Thickness = if on then 2.5 else 1.5
			edge.Transparency = if on then 0 else 0.35
			card.BackgroundTransparency = if on then 0 else 0.35
		end
	end
	mark(selected)
	return buttons, mark
end

-- An unlabelled empty state: says why there is nothing and what to do about it
function Parts.empty(parent: Instance, title: string, text: string, size: number): Frame
	local box = Kit.frame(
		parent,
		{ Name = "Empty", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(0.8, 0, 0, size * 5) }
	)
	Kit.diamond(box, size * 1.2, Color.Line, { Position = UDim2.new(0.5, 0, 0, size) })
	Kit.heading(box, title, size * 1.4, {
		Position = UDim2.fromOffset(0, size * 2),
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	Kit.text(box, text, size, {
		Position = UDim2.fromOffset(0, size * 3.8),
		Size = UDim2.new(1, 0, 0, size * 3),
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = Color.Muted,
	})
	return box
end

return Parts
