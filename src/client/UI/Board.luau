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

-- Best first. Equal scores: more eliminations, then fewer deaths, then the lower id so that the order never flickers.
local function better(a: Row, b: Row): boolean
	if a.score ~= b.score then
		return a.score > b.score
	elseif a.eliminations ~= b.eliminations then
		return a.eliminations > b.eliminations
	elseif a.deaths ~= b.deaths then
		return a.deaths < b.deaths
	end
	return a.id < b.id
end

-- Everybody with a place. People who cannot be told apart by score, eliminations and deaths share it: 1, 2, 2, 4.
function Board.places(rows: { Row }, me: number?): { Placed }
	local sorted = table.clone(rows)
	table.sort(sorted, better)
	local out: { Placed } = {}
	local begun = sorted[1] ~= nil and sorted[1].score > 0
	for i, row in sorted do
		local before = sorted[i - 1]
		local tied = before ~= nil and before.score == row.score and before.eliminations == row.eliminations and before.deaths == row.deaths
		table.insert(out, { place = if not begun then 0 elseif tied then out[i - 1].place else i, row = row, mine = row.id == me })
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
