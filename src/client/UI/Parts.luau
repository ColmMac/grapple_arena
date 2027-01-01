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
local WeaponPreview = require(script.Parent.WeaponPreview)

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
		Size = UDim2.fromOffset(0, math.floor(size * 1.5)),
		AutomaticSize = Enum.AutomaticSize.X,
	})
	Kit.list(box, "X", size * 0.45, { VerticalAlignment = Enum.VerticalAlignment.Center })
	Icons.make(box, "Shard", size * 1.05, Color.Info, { LayoutOrder = 1 })
	local label = Kit.heading(box, "–", size, {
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
	local top = math.max(canvas.barHeight + 2, 48)
	return top, 50, top + 70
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
	-- the arrow itself stands at the edge of the page, what can be pressed reaches out around it
	local icon = if compact then 14 else 20
	local drawn = if compact then 34 else 44
	local side = if canvas.touch then math.max(canvas.target, drawn) else drawn
	local out = math.min((side - icon) / 2, left)
	local back = Kit.button(head, {
		icon = "Back",
		iconSize = icon,
		style = "Quiet",
		inset = (side - drawn) / 2,
		sound = "UIBack",
		onActivate = Router.back,
		props = {
			Name = "BackButton",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, -out, 0.5, 0),
			Size = UDim2.fromOffset(side, side),
		},
	})
	local size = if compact then 21 else 40
	local words = if compact then nil else note
	local x = side - out + (if compact then 2 else 4)
	Kit.title(head, title, size, {
		Name = "Title",
		Position = UDim2.fromOffset(x, if words then -9 else 0),
		Size = UDim2.new(0, 0, if words then 0 else 1, if words then 44 else 0),
		AutomaticSize = Enum.AutomaticSize.X,
	})
	if words then
		Kit.text(head, words, 18, {
			Position = UDim2.fromOffset(x + 1, 34),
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

-- Four labelled rows of ten blocks. Width comes from the parent; height is 4 rows.
function Parts.stats(parent: Instance, def: Types.WeaponDef, size: number, rowHeight: number, props: { [string]: any }?): Frame
	local box = Kit.frame(parent, { Name = "Stats", Size = UDim2.new(1, 0, 0, rowHeight * 4) })
	local labelWidth = math.floor(size * 6)
	for i, stat in STATS do
		local y = (i - 1) * rowHeight
		Kit.text(box, stat[2], size, {
			Position = UDim2.fromOffset(0, y),
			Size = UDim2.fromOffset(labelWidth, rowHeight),
			TextColor3 = Color.Muted,
		})
		Kit.segments(box, 10, math.floor(((def.stats :: any)[stat[1]] or 0) * 10 + 0.5), {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromOffset(labelWidth, y + rowHeight / 2),
			Size = UDim2.new(1, -labelWidth, 0, if size < 14 then 6 else 8),
		})
	end
	return Kit.set(box, props)
end

-- What a weapon is for, in its colour, and how hard it is. Fills the width of its parent.
function Parts.role(parent: Instance, def: Types.WeaponDef, size: number, props: { [string]: any }?): Frame
	local row = Kit.frame(parent, { Name = "Role", Size = UDim2.new(1, 0, 0, math.ceil(size * 1.35)) })
	Kit.list(row, "X", size * 0.7, { VerticalAlignment = Enum.VerticalAlignment.Center })
	Kit.heading(row, def.role, size, {
		Size = UDim2.fromScale(0, 1),
		AutomaticSize = Enum.AutomaticSize.X,
		TextColor3 = def.color,
		LayoutOrder = 1,
	})
	Kit.text(row, Parts.SkillNames[def.difficulty] or "", size, {
		Size = UDim2.fromScale(0, 1),
		AutomaticSize = Enum.AutomaticSize.X,
		TextColor3 = Color.Muted,
		LayoutOrder = 2,
	})
	return Kit.set(row, props)
end

--[[
	One of the two abilities of a weapon under a hairline: the special, or what the same button does while hanging on the rope.
	lines: room for this many lines of text, whatever the text needs, so that those side by side are equally high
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
	local box = Kit.frame(parent, { Name = kind, Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y })
	Kit.line(box, { AnchorPoint = Vector2.zero, Position = UDim2.new() })
	local icon, above = math.floor(size * 1.5), math.floor(size * 0.8)
	local indent = icon + math.floor(size * 0.9)
	Icons.make(box, if rope then "Grapple" else "Special:" .. def.id, icon, def.color, { Position = UDim2.fromOffset(0, above) })
	local words = Kit.frame(box, {
		Name = "Words",
		Position = UDim2.fromOffset(indent, above),
		Size = UDim2.new(1, -indent, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
	})
	Kit.list(words, "Y", size * 0.15)
	local head = Kit.frame(words, { Name = "Head", Size = UDim2.new(1, 0, 0, icon), LayoutOrder = 1 })
	Kit.heading(head, what.name, if lines then size else math.floor(size * 1.12), { Size = UDim2.new(1, -size * 6.6, 1, 0) })
	Kit.text(head, `{if rope then "On the rope" else "Special"}, {what.cooldown} s`, size * 0.92, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0, size * 6.6, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Color.Muted,
	})
	Kit.text(words, what.description, size, {
		Size = UDim2.new(1, 0, 0, if lines then math.ceil(size * 1.16 * lines) else 0),
		AutomaticSize = if lines then Enum.AutomaticSize.None else Enum.AutomaticSize.Y,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = Color.Text:Lerp(Color.Muted, 0.35),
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
	local level, xp = Parts.masteryOf(weapon)
	local have, need = Mastery.progress(ProgressionConfig.Mastery, xp, level)
	local box = Kit.frame(parent, { Name = "Mastery", Size = UDim2.new(1, 0, 0, math.floor(size * 2.2)) })
	Kit.text(box, `Mastery {level}`, size, {
		FontFace = Font.Strong,
		Size = UDim2.new(0.5, 0, 0, math.ceil(size * 1.2)),
	})
	Kit.text(box, if need > 0 then `{Format.number(have)} / {Format.number(need)} XP` else "Highest level", size * 0.92, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0.6, 0, 0, math.ceil(size * 1.2)),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Color.Muted,
	})
	local bar = Kit.bar(box, Color.Gold, { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1) })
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
	local size = if compact then 13 else 18
	local list = Kit.scroll(parent, if compact then 5 else 11, props)
	list.Name = "Info"
	Kit.title(list, def.name, if compact then 20 else 35, { Name = "Head", LayoutOrder = 1 })
	Parts.role(list, def, size, { LayoutOrder = 2 })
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
	local function under(order: number, height: number): Frame
		local box = Kit.frame(list, { Size = UDim2.new(1, 0, 0, height), LayoutOrder = order })
		Kit.line(box, { AnchorPoint = Vector2.zero, Position = UDim2.new() })
		return box
	end
	local above, high = math.floor(size * 0.7), if compact then 17 else 24
	Parts.stats(under(6, above + 4 * high), def, size, high, { Position = UDim2.fromOffset(0, above) })
	if withMastery then
		Parts.mastery(under(7, above + math.floor(size * 2)), weapon, size, {
			Position = UDim2.fromOffset(0, above),
			Size = UDim2.new(1, 0, 1, -above),
		})
		local level = Parts.masteryOf(weapon)
		local rewards = Parts.masteryRewards(weapon)
		if #rewards > 0 then
			Kit.section(list, "Mastery rewards", if compact then 15 else 20, { LayoutOrder = 8 })
			for i, reward in rewards do
				local got = level >= reward.level
				local row = Kit.frame(list, { Name = "Reward", Size = UDim2.new(1, 0, 0, math.ceil(size * 1.5)), LayoutOrder = 8 + i })
				Icons.make(row, if got then "Check" else "Lock", size, if got then Color.Good else Color.Faint, {
					AnchorPoint = Vector2.new(0, 0.5),
					Position = UDim2.fromScale(0, 0.5),
				})
				Kit.text(row, reward.name, size, {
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

-- The skin of the player for a weapon
function Parts.skinOf(weapon: string): string?
	local profile = State.get("Profile")
	return if profile and profile.equipped then profile.equipped["Skin:" .. weapon] else nil
end

--[[
	The four weapons to choose from, as they really look: under each other, or side by side with `across`. `note` gives the small
	line below each name (nil: none). Returns the buttons by id and a way to mark one.
]]
function Parts.weaponStrip(
	parent: Instance,
	compact: boolean,
	selected: string,
	note: ((weapon: string) -> string)?,
	onSelect: (weapon: string) -> (),
	props: { [string]: any }?,
	across: boolean?
): ({ [string]: TextButton }, (string) -> ())
	local strip = Kit.frame(parent, { Name = "Strip", Size = UDim2.fromScale(1, 1) })
	Kit.set(strip, props)
	local gap = if across then 2 else 4
	local count = #WeaponConfig.Order
	local buttons: { [string]: TextButton }, marks = {}, {} :: { [string]: (boolean) -> () }
	local function mark(id: string)
		for other, show in marks do
			show(other == id)
		end
	end
	for i, id in WeaponConfig.Order do
		local def = WeaponConfig.Weapons[id]
		local last = i == count
		local card, choose = Kit.card(strip, {
			Name = id,
			Position = if across then UDim2.fromScale((i - 1) / count, 0) else UDim2.fromScale(0, (i - 1) / count),
			Size = if across
				then UDim2.new(1 / count, if last then 0 else -gap, 1, 0)
				else UDim2.new(1, 0, 1 / count, if last then 0 else -gap),
		}, {
			line = true,
			onActivate = function()
				mark(id)
				onSelect(id)
			end,
		})
		buttons[id] = card
		local small = if note then note(id) else nil
		local size = if across then 18 elseif compact then 14 else 20
		local picture, name
		if across then
			picture = { Position = UDim2.fromOffset(8, 6), Size = UDim2.new(1, -16, 1, -38) }
			name = Kit.heading(card, def.name, size, {
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.new(0, 0, 1, -9),
				Size = UDim2.new(1, 0, 0, 22),
				TextXAlignment = Enum.TextXAlignment.Center,
			})
		else
			local wide = if compact then 44 else 70
			picture = { Position = UDim2.fromOffset(2, 5), Size = UDim2.new(0, wide, 1, -12) }
			name = Kit.heading(card, def.name, Kit.fit(def.name, size, 92), {
				AnchorPoint = Vector2.new(0, if small then 1 else 0.5),
				Position = UDim2.new(0, wide + 7, 0.5, if small then 2 else 0),
				Size = UDim2.new(1, -wide - 9, 0, math.ceil(size * 1.25)),
			})
			if small then
				Kit.text(card, small, if compact then 12 else 17, {
					Position = UDim2.new(0, wide + 7, 0.5, 2),
					Size = UDim2.new(1, -wide - 9, 0, if compact then 14 else 19),
					TextColor3 = Color.Muted,
				})
			end
		end
		WeaponPreview.new(card, picture, { still = true, icon = if across then 50 else 28 }).set(id, Parts.skinOf(id))
		marks[id] = function(on: boolean)
			choose(on)
			name.TextColor3 = if on then Color.Text else Color.Muted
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
