--!strict
-- Pure: who meets whom in the duel queue, and what a duel does to a rating. No services, so the tests can run it alone.
local DuelRules = {}

DuelRules.Start = 1000 -- rating before the first duel
DuelRules.Least = 100

local BOTS_AFTER = 20 -- seconds of waiting; then bots take the places nobody took
local WINDOW, WIDER = 100, 25 -- how far ratings may be apart: at first, and how much more with every second
local STEP, NEW_STEP, NEW_FOR = 32, 48, 10 -- the most a duel can change; more in somebody's first few

export type Ticket = { key: string, ids: { number }, rating: number, since: number }
export type Pairing = { teams: { { Ticket } }, people: number }

local TIERS = {
	{ from = 1600, name = "Legend", color = Color3.fromRGB(255, 96, 96) },
	{ from = 1400, name = "Diamond", color = Color3.fromRGB(120, 214, 255) },
	{ from = 1250, name = "Platinum", color = Color3.fromRGB(120, 240, 200) },
	{ from = 1100, name = "Gold", color = Color3.fromRGB(255, 206, 74) },
	{ from = 950, name = "Silver", color = Color3.fromRGB(206, 218, 234) },
	{ from = 0, name = "Bronze", color = Color3.fromRGB(226, 150, 92) },
}
function DuelRules.tier(rating: number): { name: string, color: Color3 }
	for _, tier in TIERS do
		if rating >= tier.from then
			return tier
		end
	end
	return TIERS[#TIERS]
end

-- score: 1 won, 0.5 drawn, 0 lost. games: how many rated duels came before.
function DuelRules.change(own: number, other: number, score: number, games: number): number
	local expected = 1 / (1 + 10 ^ ((other - own) / 400))
	local change = math.round((if games < NEW_FOR then NEW_STEP else STEP) * (score - expected))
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
