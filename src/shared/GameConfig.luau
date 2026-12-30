--!strict
-- Rules of the match and of fighting that are not tied to one weapon. Weapons: WeaponConfig. Arena: ArenaConfig.
local GameConfig = {}

GameConfig.Title = "GRAPPLE ARENA"
GameConfig.Version = "0.1.0"

GameConfig.Match = {
	MaxPlayers = 10,
	MinPlayers = 4,
	Duration = 300,
	Intermission = 12,
	WeaponSelect = 20,
	WeaponSelectShort = 4, -- left on the clock once everybody has confirmed
	Countdown = 4, -- 3, 2, 1, fight
	Ending = 4,
	Results = 14,
	RespawnDelay = 2.5,
	SpawnProtection = 2, -- seconds; ends early if the player attacks
	JoinUntilLeft = 45, -- a running match can be joined while at least this many seconds are left
}

-- Bots stand in while there are too few people, so a match can always start. They leave as people arrive.
GameConfig.Bots = {
	Enabled = true,
	FillTo = 6, -- fighters in a match, people included
	WaitBeforeFill = 12, -- seconds of waiting for people first
	WaitInStudio = 2,
	RewardScale = 0.5, -- currency for beating a bot
	-- easy to hard: seconds to react, chance to block, aim error in degrees, chance to use a good opening
	Skills = {
		{ reaction = 0.55, block = 0.12, aim = 22, aggression = 0.45 },
		{ reaction = 0.4, block = 0.25, aim = 14, aggression = 0.6 },
		{ reaction = 0.28, block = 0.42, aim = 8, aggression = 0.78 },
	},
}

GameConfig.Score = {
	Elimination = 100,
	RingOut = 100,
	Assist = 40,
	MultiKill = 25, -- for each elimination after the first within the window
	MultiKillWindow = 4,
	Streak = 50, -- every StreakLength eliminations without being eliminated
	StreakLength = 3,
	CreditWindow = 9, -- seconds a hit counts towards an elimination
	RingOutCreditWindow = 7, -- seconds a launch counts towards a ring-out
	AssistMinDamage = 15,
}

GameConfig.Fighter = {
	Health = 100,
	-- launches grow as health drops: x1 when unhurt, x(1 + this) when nearly out
	KnockbackByMissingHealth = 0.65,
	-- running into a hit adds a little, never more than this share
	MomentumBonus = 0.18,
	-- hitstun shrinks with every hit taken in a row: this factor each time, back to full after the reset time
	StunDecay = 0.72,
	StunReset = 2.2,
	MaxStunChain = 1.6, -- seconds of stun inside one chain before the victim cannot be stunned any more
	ComboDamage = { 1, 1, 1.1 }, -- light attacks 1, 2, 3 of a combo
	ChargeStart = 0.22, -- holding heavy longer than this makes it a charged attack
	ChargeFull = 1.1,
	ChargeMax = 2.5, -- it lets go by itself
	FlashstepBonus = 1.35, -- damage of the first light attack after Flashstep
	FlashstepWindow = 1.2,
}

GameConfig.Guard = {
	Max = 100,
	Damage = 0.25, -- share of damage that gets through
	Knockback = 0.35,
	Arc = 150, -- degrees in front that are covered
	Drain = 6, -- a second while holding
	Regen = 22,
	RegenDelay = 1.2,
	BreakStun = 1.1,
	BreakRestore = 40, -- guard after recovering from a break
	MoveScale = 0.5,
	ParryWindow = 0.2, -- from the moment block is pressed
	ParryRetry = 0.9, -- pressing again sooner blocks, but cannot parry
	ParryStun = 0.75,
	ParryGuardGain = 25,
}

GameConfig.Movement = {
	Walk = 18,
	Sprint = 25,
	SprintAfter = 0.7, -- seconds of steady running before sprinting starts by itself
	JumpHeight = 8.5,
	AirControl = 0.55, -- share of steering kept in the air
	LaunchedControl = 0.3, -- and while flying from a hit
	DashSpeed = 68,
	DashTime = 0.2,
	DashInvulnerable = 0.17, -- from the start of the dash; its end can be punished
	AirDashes = 1, -- before landing again
	HardLanding = 55, -- falling speed that makes a landing heavy
	HardLandingSlow = 0.18,
	-- server checks
	SpeedTolerance = 1.35,
	StrikesBeforeCorrection = 4,
}

-- The hook every fighter carries: hold to swing on its rope, let go to fly
GameConfig.Grapple = {
	Range = 55, -- studs from the fighter to the hook
	MinRange = 5,
	MaxTime = 3, -- seconds on one rope
	Cooldown = 6, -- from the end of the rope. Short enough to be used, too long to be saved by it every time.
	MinLength = 3.5,
	Reel = 28, -- studs per second the rope is drawn in for somebody who only dangles
	ReelSwinging = 8, -- and for somebody who swings
	ReelSlowFrom = 14, -- speeds between which the one becomes the other
	ReelSlowTo = 38,
	SwingAbove = 3, -- the hook must be this far above the last ground to swing on it; lower down the rope draws the fighter up
	ClimbSpeed = 46,
	ClimbOver = 14, -- flat speed onto the ledge at the end of that
	Push = 60, -- studs per second squared the keys add along the swing
	PushSpeed = 55, -- up to this speed
	MaxSpeed = 78,
	Strength = 450, -- studs per second squared the rope can hold
	StartHop = 34, -- upward speed of somebody who throws the hook while standing
	Hop = 24, -- upward speed gained by letting go
	LeastHop = 58, -- and at least this much altogether, enough to get onto the ledge the hook is in
	HopAfter = 0.5, -- seconds on the rope until letting go gives all of that
}

GameConfig.Net = {
	MaxRewind = 0.22, -- seconds a hit may look into the past to match what the attacker saw
	MaxWindupCredit = 0.1, -- wind-up already served on the attacker's screen
	HistorySeconds = 0.6,
	AimRate = 12, -- a second
	ScoreboardRate = 4,
}

return GameConfig
