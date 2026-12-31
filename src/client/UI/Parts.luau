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
local Icons = require(script.Parent.SoftIcons)
local Kit = require(script.Parent.SoftKit)
local Layout = require(script.Parent.Layout)
local Mastery = require(script.Parent.Mastery)
local Router = require(script.Parent.Router)
local Theme = require(script.Parent.SoftTheme)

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
		Size = UDim2.fromOffset(0, math.floor(size * 1.9)),
		AutomaticSize = Enum.AutomaticSize.X,
	})
	Kit.round(box)
	Kit.pad(box, size * 0.6, 0, size * 0.8)
	Kit.list(box, "X", size * 0.4, { VerticalAlignment = Enum.VerticalAlignment.Center })
	Icons.make(box, "Shard", size * 1.05, Color.Info, { LayoutOrder = 1 })
	local label = Kit.heading(box, "–", size * 0.85, {
		Size = UDim2.fromScale(0, 1),
		AutomaticSize = Enum.AutomaticSize.X,
		LayoutOrder = 2,
	})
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

--[[
	A page lies straight on the darkened city: an arrow back and the title at the top left, small extras at the top right.
	On a phone the title stands beside Roblox's own buttons, elsewhere below them.
]]
local WIDEST = 1500
local function pageMargin(canvas: Layout.Canvas): number
	return if canvas.compact then 12 else math.max(48, (canvas.width - WIDEST) / 2)
end
local function pageHead(canvas: Layout.Canvas): (number, number, number) -- its top, its height, and where the page begins
	if canvas.compact then
		local high = math.max(canvas.target, 40)
		return 4, high, high + 10
	end
	local top = math.max(canvas.barHeight + 4, 28)
	return top, 56, top + 76
end
local function pageFoot(canvas: Layout.Canvas): number
	return if canvas.compact then 8 else 32
end
-- Width of what Parts.page returns, in units
function Parts.pageWidth(canvas: Layout.Canvas): number
	return canvas.width - 2 * pageMargin(canvas)
end
-- and its height
function Parts.pageHeight(canvas: Layout.Canvas): number
	local _, _, begin = pageHead(canvas)
	return canvas.height - begin - pageFoot(canvas)
end
function Parts.page(frame: Frame, canvas: Layout.Canvas, title: string, note: string?): (Frame, Kit.Button, Frame)
	local compact = canvas.compact
	local margin = pageMargin(canvas)
	local top, high, begin = pageHead(canvas)
	local left = if compact then math.max(margin, canvas.barLeft + 6) else margin
	local head = Kit.frame(frame, {
		Name = "Header",
		Position = UDim2.fromOffset(left, top),
		Size = UDim2.new(1, -left - margin, 0, high),
	})
	-- as large as a finger needs, drawn smaller where that would be clumsy
	local drawn = if compact then 34 else 48
	local side = if canvas.touch then math.max(canvas.target, drawn) else drawn
	local spare = (side - drawn) / 2
	local back = Kit.button(head, {
		icon = "Back",
		iconSize = if compact then 15 else 20,
		inset = spare,
		sound = "UIBack",
		onActivate = Router.back,
		props = {
			Name = "BackButton",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 0, 0.5, 0),
			Size = UDim2.fromOffset(side, side),
		},
	})
	local size = if compact then 20 else 34
	local words = if compact then nil else note
	local x = side + (if compact then 6 else 16)
	Kit.heading(head, title, size, {
		Name = "Title",
		Position = UDim2.fromOffset(x, if words then -3 else 0),
		Size = UDim2.new(0, 0, if words then 0 else 1, if words then 42 else 0),
		AutomaticSize = Enum.AutomaticSize.X,
	})
	if words then
		Kit.text(head, words, 15, {
			Position = UDim2.fromOffset(x + 1, 37),
			Size = UDim2.new(0.6, 0, 0, 20),
			TextColor3 = Color.Muted,
		})
	end
	local right = Kit.frame(head, {
		Name = "Right",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0.6, 0, 1, 0),
	})
	Kit.list(right, "X", if compact then 6 else 12, {
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	})
	local body = Kit.frame(frame, {
		Name = "Body",
		Position = UDim2.fromOffset(margin, begin),
		Size = UDim2.fromOffset(Parts.pageWidth(canvas), Parts.pageHeight(canvas)),
	})
	return body, back, right
end

local STATS = { { "damage", "Damage" }, { "speed", "Speed" }, { "range", "Range" }, { "knockback", "Knockback" } }

-- Four labelled bars. Width comes from the parent; height is 4 rows.
function Parts.stats(parent: Instance, def: Types.WeaponDef, size: number, rowHeight: number, props: { [string]: any }?): Frame
	local box = Kit.frame(parent, { Name = "Stats", Size = UDim2.new(1, 0, 0, rowHeight * 4) })
	local labelWidth = math.floor(size * 5.9)
	for i, stat in STATS do
		local y = (i - 1) * rowHeight
		Kit.text(box, stat[2], size, {
			Position = UDim2.fromOffset(0, y),
			Size = UDim2.fromOffset(labelWidth, rowHeight),
			FontFace = Font.Strong,
			TextColor3 = Color.Muted,
		})
		local bar = Kit.bar(box, def.color, {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromOffset(labelWidth, y + rowHeight / 2),
			Size = UDim2.new(1, -labelWidth, 0, math.max(7, math.floor(size * 0.72))),
		})
		bar.set((def.stats :: any)[stat[1]] or 0, true)
	end
	return Kit.set(box, props)
end

function Parts.difficulty(parent: Instance, def: Types.WeaponDef, size: number, props: { [string]: any }?): Frame
	local row = Kit.frame(parent, { Name = "Difficulty", Size = UDim2.new(1, 0, 0, math.floor(size * 1.4)) })
	Kit.pips(row, 3, def.difficulty, size * 0.66, def.color, { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromScale(0, 0.5) })
	Kit.text(row, Parts.SkillNames[def.difficulty] or "", size, {
		FontFace = Font.Strong,
		Position = UDim2.fromOffset(size * 4.2, 0),
		Size = UDim2.new(1, -size * 4.2, 1, 0),
		TextColor3 = Color.Muted,
	})
	return Kit.set(row, props)
end

--[[
	One of the two abilities of a weapon: the special, or what the same button does while hanging on the rope.
	lines: room for this many lines of text, whatever the text needs, so that boxes side by side are equally high
]]
function Parts.ability(
	parent: Instance,
	def: Types.WeaponDef,
	kind: "Special" | "Rope",
	size: number,
	lines: number?,
	props: { [string]: any }?
): Frame
	local rope = kind == "Rope"
	local what: { name: string, description: string, cooldown: number } = if rope then def.rope :: any else def.special :: any
	local box = Kit.frame(parent, {
		Name = kind,
		BackgroundColor3 = Color.Bright,
		BackgroundTransparency = 0.6,
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
	})
	Kit.round(box, size)
	Kit.pad(box, size * 0.85, size * 0.6)
	Kit.list(box, "Y", size * 0.2)
	local high = math.floor(size * 1.6)
	local head = Kit.frame(box, { Name = "Head", Size = UDim2.new(1, 0, 0, high), LayoutOrder = 1 })
	Icons.make(head, if rope then "Grapple" else "Special:" .. def.id, math.floor(size * 1.35), def.color, {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
	})
	Kit.heading(head, what.name, math.floor(size * 1.15), {
		Position = UDim2.fromOffset(size * 1.8, 0),
		Size = UDim2.new(1, -size * 9.6, 1, 0),
	})
	Kit.text(head, `{if rope then "On the rope" else "Special"}, {what.cooldown} s`, size * 0.92, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0, size * 7.8, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Color.Muted,
	})
	Kit.text(box, what.description, size, {
		Size = UDim2.new(1, 0, 0, if lines then math.ceil(size * 1.16 * lines) else 0),
		AutomaticSize = if lines then Enum.AutomaticSize.None else Enum.AutomaticSize.Y,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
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
	local box = Kit.frame(parent, { Name = "Mastery", Size = UDim2.new(1, 0, 0, math.floor(size * 2.2)) })
	Kit.text(box, `Mastery {level}`, size, {
		FontFace = Font.Strong,
		Size = UDim2.new(0.5, 0, 0, math.ceil(size * 1.2)),
	})
	Kit.text(box, if need > 0 then `{Format.number(have)} / {Format.number(need)} XP` else "Highest level", size * 0.88, {
		FontFace = Font.Strong,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0.6, 0, 0, math.ceil(size * 1.2)),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Color.Muted,
	})
	local bar = Kit.bar(box, if def then def.color else Color.Gold, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, math.max(7, math.floor(size * 0.62))),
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
	local size = if compact then 12 else 15
	local list = Kit.scroll(parent, if compact then 7 else 12, props)
	list.Name = "Info"
	local head = Kit.frame(list, { Name = "Head", Size = UDim2.new(1, 0, 0, if compact then 26 else 42), LayoutOrder = 1 })
	Kit.heading(head, def.name, if compact then 20 else 34, { Size = UDim2.fromScale(1, 1) })
	local facts = Kit.frame(list, { Name = "Facts", Size = UDim2.new(1, 0, 0, math.ceil(size * 1.7)), LayoutOrder = 2 })
	Kit.list(facts, "X", size * 0.8, { VerticalAlignment = Enum.VerticalAlignment.Center })
	Kit.chip(facts, def.role, size, def.color, { LayoutOrder = 1 })
	Parts.difficulty(facts, def, size, { LayoutOrder = 2, Size = UDim2.new(0, size * 11, 1, 0) })
	Kit.text(list, def.description, size, {
		Name = "Description",
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextWrapped = true,
		TextColor3 = Color.Text,
		LayoutOrder = 3,
	})
	Parts.ability(list, def, "Special", size, nil, { LayoutOrder = 4 })
	Parts.ability(list, def, "Rope", size, nil, { LayoutOrder = 5 })
	Parts.stats(list, def, size, if compact then 17 else 24, { LayoutOrder = 6 })
	if withMastery then
		Parts.mastery(list, weapon, size, { LayoutOrder = 7 })
	end
	if withMastery then
		local level = Parts.masteryOf(weapon)
		local rewards = Parts.masteryRewards(weapon)
		if #rewards > 0 then
			Kit.section(list, "Mastery rewards", if compact then 14 else 19, { LayoutOrder = 8 })
			for i, reward in rewards do
				local got = level >= reward.level
				local row = Kit.frame(list, { Name = "Reward", Size = UDim2.new(1, 0, 0, math.ceil(size * 1.5)), LayoutOrder = 8 + i })
				Icons.make(row, if got then "Check" else "Lock", size, if got then Color.Good else Color.Faint, {
					AnchorPoint = Vector2.new(0, 0.5),
					Position = UDim2.fromScale(0, 0.5),
				})
				Kit.text(row, reward.name, size, {
					FontFace = Font.Strong,
					Position = UDim2.fromOffset(size * 1.7, 0),
					Size = UDim2.new(1, -size * 7, 1, 0),
					TextColor3 = if got then Color.Text else Color.Muted,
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
	props: { [string]: any }?,
	across: boolean? -- side by side instead of one below the other, the name under the picture
): ({ [string]: TextButton }, (string) -> ())
	local strip = Kit.frame(parent, { Name = "Strip", Size = UDim2.fromScale(1, 1) })
	Kit.set(strip, props)
	local gap = if compact then 7 else 14
	local count = #WeaponConfig.Order
	local buttons: { [string]: TextButton }, marks = {}, {} :: { [string]: (boolean) -> () }
	local function mark(id: string)
		for other, show in marks do
			show(other == id)
		end
	end
	for i, id in WeaponConfig.Order do
		local def = WeaponConfig.Weapons[id]
		local card, choose = Kit.card(strip, {
			Name = id,
			Position = if across then UDim2.fromScale((i - 1) / count, 0) else UDim2.fromScale(0, (i - 1) / count),
			Size = if across then UDim2.new(1 / count, -gap, 1, 0) else UDim2.new(1, 0, 1 / count, if i == count then 0 else -gap),
		}, {
			color = def.color,
			onActivate = function()
				mark(id)
				onSelect(id)
			end,
		})
		buttons[id] = card
		marks[id] = choose
		if across then
			Icons.make(card, id, 50, def.color, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 12) })
			Kit.heading(card, def.name, 16, {
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.new(0, 0, 1, -10),
				Size = UDim2.new(1, 0, 0, 22),
				TextXAlignment = Enum.TextXAlignment.Center,
			})
			continue
		end
		local icon = if compact then 28 else 64
		local middle = (if compact then 6 else 16) + icon / 2
		Icons.make(card, id, icon, def.color, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, middle, 0.5, 0) })
		local left = middle + icon / 2 + (if compact then 7 else 16)
		local size = if compact then 11 else 20
		local small = if note then note(id) else nil
		Kit.heading(card, def.name, size, {
			AnchorPoint = Vector2.new(0, if small then 1 else 0.5),
			Position = UDim2.new(0, left, 0.5, if small then 3 else 0),
			Size = UDim2.new(1, -left - 4, 0, math.ceil(size * 1.25)),
		})
		if small then
			Kit.text(card, small, if compact then 11 else 15, {
				FontFace = Font.Strong,
				Position = UDim2.new(0, left, 0.5, if compact then 3 else 5),
				Size = UDim2.new(1, -left - 4, 0, if compact then 14 else 19),
			})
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
	Icons.make(box, "Trophy", size * 2.4, Color.Line, { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 0, size * 1.6) })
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
