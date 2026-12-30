--!strict
-- What the player has done so far. Shows every number the profile holds: known ones by name and in order, others as they come.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Maid = require(Shared.Util.Maid)
local WeaponConfig = require(Shared.WeaponConfig)
local State = require(script.Parent.Parent.State)
local Format = require(script.Parent.Format)
local Icons = require(script.Parent.Icons)
local Kit = require(script.Parent.Kit)
local Layout = require(script.Parent.Layout)
local Parts = require(script.Parent.Parts)
local Theme = require(script.Parent.Theme)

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
				table.insert(out, { text = "Eliminations per loss", value = string.format("%.1f", eliminations / math.max(deaths, 1)) })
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
	local body, back, right = Parts.page(frame, canvas, "STATISTICS")
	Parts.currency(right, if compact then 18 else 24, maid)
	local sideWidth = if compact then math.min(250, canvas.width * 0.38) else 420
	local gap = if compact then 12 else 28
	local width = canvas.width - 2 * (if compact then 14 else 48) - sideWidth - gap
	local list = Kit.scroll(body, -1, { Name = "Tiles", Size = UDim2.new(0, width, 1, 0) })
	local cellGap = if compact then 8 else 16
	local columns, cellWidth = Layout.columns(width - 15, if compact then 104 else 210, cellGap)
	Kit.new("UIGridLayout", {
		CellSize = UDim2.fromOffset(cellWidth, if compact then 58 else 112),
		CellPadding = UDim2.fromOffset(cellGap, cellGap),
		SortOrder = Enum.SortOrder.LayoutOrder,
		FillDirectionMaxCells = columns,
	}, list)

	local side = Kit.panel(body, {
		Name = "Mastery",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0, sideWidth, 1, 0),
	}, { radius = if compact then 14 else 22 })
	Kit.pad(side, if compact then 12 else 26, if compact then 10 else 22)
	Kit.section(side, "WEAPON MASTERY", if compact then 16 else 24)
	local rows = Kit.frame(
		side,
		{ Position = UDim2.fromOffset(0, if compact then 24 else 46), Size = UDim2.new(1, 0, 1, if compact then -24 else -46) }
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
			local box = Kit.frame(list, { Name = "Tile", BackgroundColor3 = Color.Surface, BackgroundTransparency = 0.12, LayoutOrder = i })
			Kit.blade(box, if compact then 10 else 14)
			Kit.stroke(box, Color.Line, 1.5, 0.5)
			Kit.pad(box, if compact then 9 else 18, if compact then 5 else 12)
			Kit.heading(box, tile.value, if compact then 25 else 46, { TextColor3 = if i <= 2 then Color.Gold else Color.Cream })
			Kit.text(box, tile.text, if compact then 13 else 17, {
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.fromScale(0, 1),
				TextColor3 = Color.Muted,
			})
		end
		if #shown == 0 then
			local holder = Kit.frame(body, { Size = UDim2.new(0, width, 1, 0) })
			Parts.empty(holder, "NO MATCHES YET", "Your numbers appear here after your first match.", if compact then 14 else 18)
			empty = holder
		end
		for i, id in WeaponConfig.Order do
			local row = Kit.frame(rows, { Position = UDim2.fromScale(0, (i - 1) / 4), Size = UDim2.fromScale(1, 0.25) })
			local icon = if compact then 28 else 48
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
