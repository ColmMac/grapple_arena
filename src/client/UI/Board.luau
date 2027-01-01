--!strict
-- Who stands where in the score table. No services: tests/ui.luau runs it alone.
local Board = {}

export type Row = {
	id: number,
	name: string,
	isBot: boolean,
	weapon: string?,
	score: number,
	eliminations: number,
	ringOuts: number,
	assists: number,
	deaths: number,
	streak: number,
}
export type Placed = { place: number, row: Row, mine: boolean } -- place 0: nobody has scored yet

-- Everybody with a place, best first. The server has put them in order already (ScoreRules.order), and its places are the ones
-- that are paid for. So equal scores stay as they came: a rule of our own here would show a place nobody gets.
function Board.places(rows: { Row }, me: number?): { Placed }
	local sorted = table.clone(rows)
	local came: { [Row]: number } = {}
	for i, row in rows do
		came[row] = i
	end
	table.sort(sorted, function(a, b)
		if a.score ~= b.score then
			return a.score > b.score
		end
		return came[a] < came[b]
	end)
	local out: { Placed } = {}
	local begun = sorted[1] ~= nil and sorted[1].score > 0
	for i, row in sorted do
		table.insert(out, { place = if begun then i else 0, row = row, mine = row.id == me })
	end
	return out
end

-- The short table: the best `top`, and me underneath if I am not among them. Never more than top + 1 rows.
function Board.top(rows: { Row }, me: number?, top: number): { Placed }
	local all = Board.places(rows, me)
	local out: { Placed } = {}
	local seen = false
	for i, placed in all do
		if i <= top then
			table.insert(out, placed)
			seen = seen or placed.mine
		elseif placed.mine and not seen then
			table.insert(out, placed)
			break
		end
	end
	return out
end

function Board.find(rows: { Row }, me: number?): Placed?
	for _, placed in Board.places(rows, me) do
		if placed.mine then
			return placed
		end
	end
	return nil
end

return Board
