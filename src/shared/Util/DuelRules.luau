--!strict
-- Pure: who meets whom in the duel queue, and what a duel does to a rating. No services, so the tests can run it alone.
local Ranks = require(script.Parent.Ranks)

local DuelRules = {}

DuelRules.Start = 1000 -- rating before the first duel
DuelRules.Least = 100

local BOTS_AFTER = 20 -- seconds of waiting; then bots take the places nobody took
local WINDOW, WIDER = 100, 25 -- how far ratings may be apart: at first, and how much more with every second
local STEP = 32 -- the most a duel can change
local PLACING_STEP, PLACING_SKILL = 120, 20 -- during the placements: the same, and what fighting well or badly adds

export type Ticket = { key: string, ids: { number }, rating: number, since: number }
export type Pairing = { teams: { { Ticket } }, people: number }

-- How well somebody fought compared with everybody else in the duel: -1 did nothing, 0 their fair share, 1 twice that or more.
-- 0 as well if somebody has left, because then there is nothing fair to compare with.
function DuelRules.performance(scores: { [number]: number }, everybody: { number }, id: number): number
	local sum = 0
	for _, each in everybody do
		local score = scores[each]
		if not score then
			return 0
		end
		sum += score
	end
	return if sum > 0 then math.clamp(scores[id] * #everybody / sum - 1, -1, 1) else 0
end

-- score: 1 won, 0.5 drawn, 0 lost. games: how many decided duels came before. performance only counts during the placements.
-- A win never costs anything and a loss never pays.
function DuelRules.change(own: number, other: number, score: number, games: number, performance: number?): number
	local expected = 1 / (1 + 10 ^ ((other - own) / 400))
	local change
	if games < Ranks.Placements then
		change = math.round(PLACING_STEP * (score - expected) + PLACING_SKILL * (performance or 0))
	else
		change = math.round(STEP * (score - expected))
	end
	if score == 1 then
		change = math.max(change, 1)
	elseif score == 0 then
		change = math.min(change, -1)
	end
	return math.max(change, DuelRules.Least - own)
end

--[[
	Makes as many duels as possible out of the waiting tickets, the longest waiting first. A ticket is one person or a party,
	and a party always stays on one side. Whoever has waited long enough also gets a duel with empty places, for bots.
]]
function DuelRules.pair(tickets: { Ticket }, size: number, now: number): { Pairing }
	local waiting = table.clone(tickets)
	table.sort(waiting, function(a, b)
		return if a.since == b.since then a.key < b.key else a.since < b.since
	end)
	local used: { [string]: boolean } = {}
	local out: { Pairing } = {}
	for i, seed in waiting do
		if used[seed.key] or #seed.ids > size then
			continue
		end
		local patience = now - seed.since
		local teams, count = { { seed }, {} }, { #seed.ids, 0 }
		for k = i + 1, #waiting do
			local other = waiting[k]
			if used[other.key] or math.abs(other.rating - seed.rating) > WINDOW + WIDER * math.max(patience, now - other.since) then
				continue
			end
			local n = #other.ids
			local side = if count[1] < count[2] then 1 else 2
			if count[side] + n > size then
				side = 3 - side
			end
			if count[side] + n <= size then
				count[side] += n
				table.insert(teams[side], other)
			end
			if count[1] == size and count[2] == size then
				break
			end
		end
		if (count[1] == size and count[2] == size) or patience >= BOTS_AFTER then
			for _, team in teams do
				for _, ticket in team do
					used[ticket.key] = true
				end
			end
			table.insert(out, { teams = teams, people = count[1] + count[2] })
		end
	end
	return out
end

return DuelRules
