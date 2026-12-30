--!strict
--[[
	Pure: who gets an elimination and who assisted. No services, no state kept here, so the tests can run it alone.

	A ledger lasts one life. Every blow is written down with its damage and how hard it launched; old ones stop counting. The
	killer is whoever did the last blow that mattered, so finishing somebody off beats a long fight, and a tap on a falling
	victim does not steal a ring-out. Everybody else who did enough recent damage assisted.
]]
local GameConfig = require(script.Parent.Parent.GameConfig)
local Types = require(script.Parent.Parent.Types)

local SCORE = GameConfig.Score

local Credit = {}

Credit.MinDamage = 5 -- a blow with less than this (a blocked cut) does not make a killer
Credit.MinLaunch = 24 -- unless it pushed at least this hard, in studs per second

export type Blow = { by: number, at: number, damage: number, launch: number, weapon: Types.WeaponId? }
export type Ledger = { Blow }
export type Verdict = { killer: number?, weapon: Types.WeaponId?, assists: { number } }

function Credit.new(): Ledger
	return {}
end

function Credit.record(ledger: Ledger, by: number, at: number, damage: number, launch: number, weapon: Types.WeaponId?)
	-- forget what can no longer count, so a long life does not grow the list
	local longest = math.max(SCORE.CreditWindow, SCORE.RingOutCreditWindow)
	while ledger[1] and at - ledger[1].at > longest do
		table.remove(ledger, 1)
	end
	table.insert(ledger, { by = by, at = at, damage = damage, launch = launch, weapon = weapon })
end

function Credit.resolve(ledger: Ledger, now: number, cause: Types.EliminationCause): Verdict
	local window = if cause == "RingOut" then SCORE.RingOutCreditWindow else SCORE.CreditWindow
	local killer: number?, weapon: Types.WeaponId? = nil, nil
	for i = #ledger, 1, -1 do
		local blow = ledger[i]
		-- the blow that took the last bit of health always counts, however small it was
		local final = cause == "Health" and blow.damage > 0 and now - blow.at < 0.05
		if now - blow.at <= window and (final or blow.damage >= Credit.MinDamage or blow.launch >= Credit.MinLaunch) then
			killer, weapon = blow.by, blow.weapon
			break
		end
	end
	local damage: { [number]: number } = {}
	local order: { number } = {}
	for _, blow in ledger do
		if now - blow.at <= SCORE.CreditWindow and blow.by ~= killer then
			if not damage[blow.by] then
				table.insert(order, blow.by)
			end
			damage[blow.by] = (damage[blow.by] or 0) + blow.damage
		end
	end
	local assists: { number } = {}
	for _, by in order do
		if damage[by] >= SCORE.AssistMinDamage then
			table.insert(assists, by)
		end
	end
	return { killer = killer, weapon = weapon, assists = assists }
end

return Credit
