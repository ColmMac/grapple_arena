--!strict
-- What the player has done so far: large numbers under hairlines, and beside them how far every weapon has come. Shows every number the profile holds: known ones by name and in order, others as they come.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Maid = require(Shared.Util.Maid)
local WeaponConfig = require(Shared.WeaponConfig)
local State = require(script.Parent.Parent.State)
local Format = require(script.Parent.Format)
local Icons = require(script.Parent.SoftIcons)
local Kit = require(script.Parent.SoftKit)
local Layout = require(script.Parent.Layout)
local Parts = require(script.Parent.Parts)
local Theme = require(script.Parent.SoftTheme)

local Color = Theme.Color

local Stats = {}

-- lower case key in the profile -> name; the order here is the order on screen
local KNOWN: { { key: string, text: string, time: boolean? } } = {
	{ key = "matches", text = "Matches" },
	{ key = "wins", text = "Wins" },
	{ key = "eliminations", text = "Eliminations" },
	{ key = "ringouts", text = "Ring-outs" },
	{ key = "assists", text = "Assists" },
	{ key = "deaths", text = "Times beaten" },
	{ key = "beststreak", text = "Best streak" },
	{ key = "damage", text = "Damage dealt" },
	{ key = "damagedealt", text = "Damage dealt" },
	{ key = "parries", text = "Parries" },
	{ key = "playtime", text = "Time played", time = true },
	{ key = "timeplayed", text = "Time played", time = true },
	{ key = "seconds", text = "Time played", time = true },
}

local function tiles(stats: { [string]: number }): { { text: string, value: string } }
	local left: { [string]: number } = {}
	local names: { [string]: string } = {}
	for key, value in stats do
		left[key:lower()] = value
		names[key:lower()] = key
	end
	local out = {}
	local matches, wins, eliminations, deaths = left.matches, left.wins, left.eliminations, left.deaths
	for _, known in KNOWN do
		local value = left[known.key]
		if value then
			table.insert(out, { text = known.text, value = if known.time then Format.duration(value) else Format.short(value) })
			left[known.key] = nil
			if known.key == "wins" and matches and matches > 0 then
				table.insert(out, { text = "Win rate", value = Format.percent(wins / matches) })
			elseif known.key == "deaths" and eliminations then
				table.insert(out, { text = "Elims per loss", value = string.format("%.1f", eliminations / math.max(deaths, 1)) })
			end
		end
	end
	local rest = {}
	for key in left do
		table.insert(rest, key)
	end
	table.sort(rest)
	for _, key in rest do
		table.insert(out, { text = Format.words(names[key]), value = Format.short(left[key]) })
	end
	return out
end

function Stats.build(frame: Frame, canvas: Layout.Canvas, maid: Maid.Maid): GuiObject?
	local compact = canvas.compact
	local body, back, right = Parts.page(frame, canvas, "Statistics")
	Parts.currency(right, if compact then 17 else 24, maid)
	local sideWidth = if compact then math.min(250, canvas.width * 0.38) else 360
	local gap = if compact then 16 else 50
	local width = Parts.pageWidth(canvas) - sideWidth - gap
	-- what the list keeps free at its sides lies outside the page
	local list = Kit.scroll(body, -1, { Name = "Tiles", Position = UDim2.fromOffset(-3, -3), Size = UDim2.new(0, width + 15, 1, 3) })
	local cellGap = if compact then 12 else 28
	local columns, cellWidth = Layout.columns(width, if compact then 96 else 190, cellGap)
	Kit.new("UIGridLayout", {
		CellSize = UDim2.fromOffset(cellWidth, if compact then 62 else 106),
		CellPadding = UDim2.fromOffset(cellGap, 0),
		SortOrder = Enum.SortOrder.LayoutOrder,
		FillDirectionMaxCells = columns,
	}, list)

	local side = Kit.frame(body, {
		Name = "Mastery",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0, sideWidth, 1, 0),
	})
	Kit.heading(side, "Weapon mastery", if compact then 16 else 23)
	local rows = Kit.frame(
		side,
		{ Position = UDim2.fromOffset(0, if compact then 26 else 40), Size = UDim2.new(1, 0, 0, 4 * (if compact then 58 else 96)) }
	)
	local empty: Frame? = nil

	maid:give(State.on("Profile", function(profile)
		for _, holder in { list, rows } :: { Instance } do
			for _, child in holder:GetChildren() do
				if child:IsA("GuiObject") then
					child:Destroy()
				end
			end
		end
		if empty then
			empty:Destroy()
			empty = nil
		end
		local shown = tiles(profile.stats or {})
		for i, tile in shown do
			local box = Kit.frame(list, { Name = "Tile", LayoutOrder = i })
			Kit.line(box)
			local valueSize = if compact then 23 else 41
			Kit.title(box, tile.value, Kit.fitTitle(tile.value, valueSize, cellWidth), {
				Position = UDim2.fromOffset(0, if compact then 9 else 15),
				Size = UDim2.new(1, 0, 0, math.ceil(valueSize * 1.15)),
			})
			Kit.text(box, tile.text, if compact then 13 else 18, {
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.new(0, 0, 1, if compact then -7 else -13),
				TextColor3 = Color.Muted,
			})
		end
		if #shown == 0 then
			local holder = Kit.frame(body, { Size = UDim2.new(0, width, 1, 0) })
			Parts.empty(holder, "No matches yet", "Your numbers appear here after your first match.", if compact then 15 else 20)
			empty = holder
		end
		for i, id in WeaponConfig.Order do
			local row = Kit.frame(rows, { Position = UDim2.fromScale(0, (i - 1) / 4), Size = UDim2.fromScale(1, 0.25) })
			Kit.line(row)
			local icon = if compact then 26 else 42
			Icons.make(
				row,
				id,
				icon,
				WeaponConfig.Weapons[id].color,
				{ AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromScale(0, 0.5) }
			)
			Parts.mastery(row, id, if compact then 13 else 18, {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.new(0, icon + 12, 0.5, 0),
				Size = UDim2.new(1, -icon - 12, 0, if compact then 26 else 38),
			})
		end
	end))
	return back.root
end

return Stats
