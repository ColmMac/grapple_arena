--!strict
--[[
	The table of everybody in a match. The results show it in the look of the menus, the scoreboard in that of the match display,
	so the caller says what to build it from.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ModeConfig = require(ReplicatedStorage:WaitForChild("Shared").ModeConfig)
local Board = require(script.Parent.Board)
local Format = require(script.Parent.Format)
local Parts = require(script.Parent.Parts)

local ScoreTable = {}

export type Look = {
	Kit: typeof(require(script.Parent.Kit)),
	Theme: { Color: { [string]: Color3 }, Font: { [string]: Font }, Paint: { [string]: any } },
	Icons: typeof(require(script.Parent.Icons)),
	flat: boolean?, -- rows without corners and borders, a hairline apart
}

local COLUMNS = {
	{ key = "score", text = "Score", short = "Score", w = 1.25 },
	{ key = "eliminations", text = "Elims", short = "Elim", w = 1 },
	{ key = "ringOuts", text = "Ring-outs", short = "Ring", w = 1.15 },
	{ key = "assists", text = "Assists", short = "Ast", w = 1 },
	{ key = "deaths", text = "Deaths", short = "Dth", w = 1 },
}

-- Returns a function that fills it. Rows are kept and reused: during a match this is refreshed several times a second.
function ScoreTable.new(look: Look, parent: Instance, compact: boolean, props: { [string]: any }?): (rows: { any }, me: number) -> ()
	local Kit, Icons, Color, Font, Paint = look.Kit, look.Icons, look.Theme.Color, look.Theme.Font, look.Theme.Paint
	local medals = { Color.Gold, Color3.fromRGB(214, 226, 240), Color3.fromRGB(240, 156, 92) }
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
	local list = Kit.scroll(box, if look.flat then 1 elseif compact then 3 else 6, {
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
		if not look.flat then
			Kit.round(line, if compact then 4 else 7)
			Kit.stroke(line, Color.Edge, if compact then 1.5 else 2.5)
		end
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
			Kit.fill(entry.line, if item.mine then Paint.Cyan else Paint.Dark)
			entry.place.Text = Format.place(item.place)
			entry.place.TextColor3 = medals[item.place] or (if item.mine then Color.Text else Color.Muted)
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

return ScoreTable
