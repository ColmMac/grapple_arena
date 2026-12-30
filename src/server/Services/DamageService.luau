--!strict
-- STUB. Owner: Combat. The functions below are the agreed interface (docs/ARCHITECTURE.md); replace the bodies, keep the signatures.
local Types = require(game:GetService("ReplicatedStorage").Shared.Types)
local Signal = require(game:GetService("ReplicatedStorage").Shared.Util.Signal)

export type Hit = {
	from: Types.Fighter?, -- nil for the arena
	amount: number,
	cause: Types.EliminationCause,
	attack: Types.AttackKind?,
	weapon: Types.WeaponId?,
	knockback: Vector3?, -- launch velocity before scaling
	hitstun: number?,
	guardDamage: number?, -- nil: cannot be blocked
	point: Vector3?,
}
export type Outcome = { dealt: number, blocked: boolean, parried: boolean, eliminated: boolean }
-- What ScoreService needs. ringOut is true when the victim fell or left the bounds.
export type Elimination = {
	victim: Types.Fighter,
	killer: Types.Fighter?,
	assists: { Types.Fighter },
	cause: Types.EliminationCause,
	weapon: Types.WeaponId?,
	position: Vector3,
}

local DamageService = {}
DamageService.Damaged = Signal.new() -- (victim, from: Fighter?, dealt: number, attack: AttackKind?)
DamageService.Eliminated = Signal.new() -- (Elimination)

function DamageService.init() end

function DamageService.start() end

-- The only way health goes down. Handles protection, guard, parry, stun, knockback, credit and elimination.
function DamageService.apply(victim: Types.Fighter, hit: Hit): Outcome
	return { dealt = 0, blocked = false, parried = false, eliminated = false }
end

-- Straight to eliminated: ring-outs, leaving. Credit goes to whoever hit or launched the victim recently.
function DamageService.eliminate(victim: Types.Fighter, cause: Types.EliminationCause) end

-- 1 is normal. Used by the Double Impact event.
function DamageService.setKnockbackScale(scale: number) end

return DamageService
