--!strict
-- Shapes of everything that crosses a module or network boundary. See docs/ARCHITECTURE.md.
local Types = {}

export type WeaponId = "Greatsword" | "DualDaggers" | "Spear" | "BattleAxe"
-- Strike: a heavy attack held on the rope and let go. RopeMove: the special, used on the rope.
export type AttackKind = "Light" | "Heavy" | "Charged" | "Special" | "Strike" | "RopeMove"
export type Motion = "Arc" | "Thrust" | "Spin"
export type EliminationCause = "Health" | "RingOut" | "Hazard" | "Left"

-- One attack, as written in WeaponConfig. Times in seconds, distances in studs, speeds in studs per second.
export type AttackDef = {
	motion: Motion,
	damage: number,
	windup: number,
	active: number,
	recovery: number,
	range: number, -- from the chest to the tip
	inner: number, -- where the blade starts; closer than this it does not cut
	radius: number, -- thickness of the blade for hits
	arc: number, -- degrees swept (Arc), or whole turn count x 360 (Spin)
	knockback: number, -- sideways launch speed
	lift: number, -- upward launch speed
	hitstun: number,
	guardDamage: number,
	lunge: number, -- forward push on the attacker as the swing starts
	moveScale: number, -- walking speed while attacking
	shake: number, -- camera feedback, 0 to 1
	rehit: number?, -- seconds before the same target can be hit again (nil: once per swing)
	fast: boolean?, -- made for the speed of a rope: checked more closely, and helped in height as well
	rush: number?, -- how much more than others it gains from speed (nil: 1), see GameConfig.Rush
}

export type SpecialDef = AttackDef & {
	name: string,
	description: string,
	cooldown: number,
	shock: { radius: number, damage: number, knockback: number, lift: number, delay: number }?, -- ring around the impact point
	dash: { speed: number, duration: number }?,
	invulnerable: number?, -- seconds without taking hits from the start
	armour: number?, -- 0 to 1: share of hitstun and knockback ignored during the wind-up
	-- rope moves only
	fall: Fall?,
	burst: { speed: number }?, -- shoots off to where the player looks, at least this fast
	drag: { range: number, keep: number, stun: number }?, -- pulls somebody into the blow; keep: share of the own speed that is left
}
-- A dive to the ground. The blow comes with the landing, so its wind-up lasts as long as the fall.
export type Fall = {
	speed: number, -- downwards
	drift: number, -- forwards
	least: number, -- studs of height it needs
	height: number, -- and the most it can come down from
	full: number, -- height from which the shock ring has its whole strength
	weakest: number, -- share of that strength from the least height
}

export type WeaponDef = {
	id: WeaponId,
	name: string,
	role: string,
	description: string,
	difficulty: number, -- 1 to 3
	stats: { damage: number, speed: number, range: number, knockback: number }, -- 0 to 1, for the bars on the selection screen
	color: Color3, -- accent used by the interface, trails and effects
	grip: "TwoHanded" | "OneHanded" | "Dual",
	walkScale: number,
	dashCooldown: number,
	comboWindow: number, -- seconds after recovery in which the next light continues the combo
	light: AttackDef,
	heavy: AttackDef,
	charged: AttackDef, -- at full charge; weaker charges fall between heavy and this
	special: SpecialDef,
	strike: AttackDef,
	rope: SpecialDef, -- takes the place of the special on the rope and shares its cooldown
}

-- Anyone who can fight: a player or a bot. Owned by FighterService; other systems read it and change it through services.
export type FighterState = "Idle" | "Windup" | "Active" | "Recovery" | "Blocking" | "Stunned" | "Dashing" | "Dead"
export type Fighter = {
	id: number, -- UserId, or a negative number for a bot
	name: string,
	player: Player?, -- nil for bots
	model: Model,
	root: BasePart,
	humanoid: Humanoid,
	weapon: WeaponId,
	state: FighterState,
	yaw: number, -- where the fighter aims, from its last request
	pitch: number,
	guard: number,
	protectedUntil: number, -- workspace:GetServerTimeNow() times
	invulnerableUntil: number,
	alive: boolean,
	team: number?, -- 1 or 2 in a team mode
}

export type Participant = {
	id: number,
	name: string,
	player: Player?,
	isBot: boolean,
	weapon: WeaponId?,
	confirmed: boolean,
	team: number?,
}

-- Network payloads --------------------------------------------------------------------------------
export type MatchPhase = "Waiting" | "Intermission" | "MapVote" | "WeaponSelect" | "Countdown" | "Active" | "Ending" | "Results"
export type MatchInfo = {
	phase: MatchPhase,
	endsAt: number?, -- server time the phase ends, nil if it waits for something
	joined: number, -- people signed up, bots included
	needed: number,
	inMatch: boolean, -- is the receiving player taking part?
	matchId: number,
	mode: string?, -- ModeConfig.ModeId of this match, or of the next one while none runs; nil if not known yet
	vote: { counts: { [string]: number }, mine: string?, winner: string? }?, -- by map (MapConfig), only during the vote
	outcome: Outcome?, -- once it is over
}
-- How a match ended, as one player sees it. The whole table follows with the results.
export type Outcome = {
	why: "Time" | "Limit" | "Overtime" | "Left", -- Limit: a team has all the points it needs. Overtime: it got them there. Left: the other side has gone
	winnerId: number?, -- the best one, in a team mode of the team that won
	winner: string?, -- their name
	winnerTeam: number?, -- nil for a draw
	scores: { number }?, -- of the teams
	team: number?, -- of the receiving player
	place: number?, -- and where they came
}
-- How the running mode stands. By team: 1 and 2
export type ObjectiveInfo = {
	mode: string,
	scores: { number },
	limit: number,
	round: number?, -- of a duel
	overtime: boolean?, -- the clock had run out and nobody was ahead
	hill: { owner: number?, contested: boolean, movesAt: number }?,
	flags: { { state: string, carrier: string? } }?, -- "Home", "Carried" or "Dropped"
}

export type ScoreRow = {
	id: number,
	name: string,
	isBot: boolean,
	weapon: WeaponId?,
	score: number,
	eliminations: number,
	ringOuts: number,
	assists: number,
	deaths: number,
	streak: number,
	team: number?,
}

export type Notice = { text: string, style: "Info" | "Good" | "Bad" | "Big" | "Event", detail: string?, seconds: number? }
export type KillEntry = {
	killerId: number?,
	killer: string?,
	victimId: number,
	victim: string,
	weapon: WeaponId?,
	cause: EliminationCause,
	assists: { string },
	streak: number, -- the killer's streak after this one
	ended: number, -- the streak of the victim that this ended
	health: number?, -- what the killer had left; nil without one, and 0 if they are out as well
	killerTeam: number?,
	victimTeam: number?,
}

-- games: decided duels so far, this one included. placed: it was the last placement, so this is the first rank.
export type DuelResult = { rating: number, change: number, games: number, placed: boolean }

-- Somebody who did more of one thing than anybody else
export type Honour = { kind: "Damage" | "RingOuts" | "Streak" | "Assists", id: number, name: string, value: number }

export type Results = {
	matchId: number,
	rows: { ScoreRow }, -- best first
	winnerId: number?,
	mode: string?,
	scores: { number }?, -- of the teams, in a team mode
	winnerTeam: number?, -- nil for a draw
	honours: { Honour }?,
	duel: DuelResult?, -- what a rated duel did to the receiving player
	mine: {
		placement: number,
		currency: number,
		breakdown: { { label: string, amount: number } },
		masteryXp: number,
		unlocked: { string },
	}?,
}

-- The queue for duels and the party, as one player sees them
export type QueueInfo = {
	available: boolean, -- false in Studio
	state: "Idle" | "Queued" | "Sending",
	size: number?, -- how many on each side
	since: number?, -- os.time
	party: { { id: number, name: string } }, -- the leader first; only the player without a party
	invites: { { id: number, name: string } },
}
export type RematchInfo = { open: boolean, yes: number, all: number, mine: boolean }

-- What the owner sees of their own save
export type ProfileView = {
	currency: number,
	owned: { [string]: boolean },
	equipped: { [string]: string }, -- slot -> cosmetic id; see ProgressionConfig.Slots
	mastery: { [string]: { xp: number, level: number } },
	weapon: WeaponId?, -- the one they chose or used last
	stats: { [string]: number },
	settings: { [string]: any },
	challenges: { { id: string, text: string, progress: number, goal: number, reward: number, done: boolean } },
	duels: { [string]: { rating: number, wins: number, losses: number } }, -- "1", "2", "3": how many on a side
	saving: boolean, -- false when data could not be loaded, so nothing will be saved
}

-- Fly: the thrower flies to them. Pull: they are pulled in. Blocked: knocked away by a guard. Miss: dodged. Refused: never thrown.
export type HookResult = "Fly" | "Pull" | "Blocked" | "Miss" | "Refused"

-- Something every client shows. `id` is a fighter id. t0 is a server time (workspace:GetServerTimeNow()).
export type CombatFx =
	{
		k: "Swing",
		id: number,
		weapon: WeaponId,
		attack: AttackKind,
		angle: number,
		yaw: number,
		pitch: number,
		t0: number,
		charge: number,
		combo: number,
	}
	| { k: "Charge", id: number, t0: number }
	| { k: "Cancel", id: number }
	| {
		k: "Hit",
		from: number?,
		to: number,
		damage: number,
		pos: Vector3,
		dir: Vector3,
		attack: AttackKind?,
		weapon: WeaponId?,
		blocked: boolean,
		stun: number,
		rush: number?, -- 0 to 1: how much speed was in it
	}
	| { k: "Parry", by: number, against: number, pos: Vector3 }
	| { k: "GuardBreak", id: number, pos: Vector3 }
	| { k: "Dash", id: number, dir: Vector3, t0: number }
	| { k: "Slide", id: number, on: boolean }
	| { k: "AirJump", id: number }
	| { k: "Inspect", id: number } -- shows off the weapon, in the way they wear
	| { k: "Grapple", id: number, part: BasePart, at: Vector3, t0: number, seconds: number? } -- at: in the part's own space. seconds: gone by itself after that
	| { k: "GrappleEnd", id: number, refused: boolean?, cut: boolean? } -- refused: there never was a rope as far as the server is concerned. cut: by a blow
	| { k: "GrappleReady", id: number, roped: boolean } -- a fast hit or an elimination: no cooldown. roped: for the rope still in use
	| { k: "Hooked", id: number, victim: number, how: HookResult, pos: Vector3 } -- the hook met a fighter
	| { k: "Shock", id: number, weapon: WeaponId, pos: Vector3, radius: number }
	| { k: "Elim", victim: number, killer: number?, cause: EliminationCause, pos: Vector3, effect: string? }
	| { k: "Spawn", id: number, pos: Vector3 }

export type ArenaEventInfo = {
	id: string,
	name: string,
	phase: "Warning" | "Active" | "Over",
	endsAt: number,
	detail: string?,
}
export type ArenaFx =
	{ k: "Pad", pad: string, id: number }
	| { k: "Heal", pad: string, id: number, amount: number }
	| { k: "Plank", bridge: string, plank: string, state: "Crack" | "Break" | "Restore" }
	| { k: "Vent", vent: string, state: "Warn" | "Erupt", at: number }
	| { k: "Platform", name: string, state: "Shake" | "Fall" | "Restore", at: number }

return Types
