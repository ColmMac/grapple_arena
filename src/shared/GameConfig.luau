--!strict
-- Rules of the match and of fighting that are not tied to one weapon. Weapons: WeaponConfig. Arena: ArenaConfig.
local GameConfig = {}

GameConfig.Title = "GRAPPLE ARENA"
GameConfig.Version = "0.1.0"

GameConfig.Match = {
	MaxPlayers = 10,
	MinPlayers = 4,
	Duration = 300,
	Intermission = 12, -- only where there is no vote
	MapVote = 15,
	MapVoteShort = 2, -- left on the clock once everybody has voted
	MapShow = 3, -- the winner is shown while the map is put in place
	WeaponSelect = 20,
	WeaponSelectShort = 4, -- left on the clock once everybody has confirmed
	Countdown = 4, -- 3, 2, 1, fight
	Ending = 4,
	Results = 14,
	RespawnDelay = 2.5,
	SpawnProtection = 2, -- seconds; ends early if the player attacks
	Away = { Ask = 45, Leave = 15 }, -- seconds without touching anything before we ask, and after that before they are out of the match
	JoinUntilLeft = 45, -- a running match can be joined while at least this many seconds are left
	HurryUp = 10, -- and if only bots are in it while somebody waits for the next, it ends within this many seconds
}

-- Bots stand in while there are too few people, so a match can always start. They leave as people arrive.
GameConfig.Bots = {
	Enabled = true,
	KeepPlaying = true, -- one match after the other for as long as the server is up, also while nobody has pressed Play; not in duels
	FillTo = 6, -- fighters in a match, people included
	WaitBeforeFill = 12, -- seconds of waiting for people first
	WaitInStudio = 2,
	RewardScale = 0.5, -- currency for beating a bot
	-- easy to hard: seconds to react, chance to block, aim error in degrees, chance to use a good opening,
	-- rope: how readily they throw the hook; save: chance to catch themselves with it after a fall
	Skills = {
		{ reaction = 0.55, block = 0.12, aim = 22, aggression = 0.45, rope = 0.4, save = 0.45 },
		{ reaction = 0.4, block = 0.25, aim = 14, aggression = 0.6, rope = 0.65, save = 0.7 },
		{ reaction = 0.28, block = 0.42, aim = 8, aggression = 0.78, rope = 0.9, save = 0.9 },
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
	AirJumps = 1, -- before landing again or hanging on a rope
	AirJumpHeight = 6.5, -- from a standstill in the air
	AirJumpKeep = 0.5, -- share of the speed upwards that is added to it
	AirJumpTurn = 0.6, -- how far the keys bend a fast flight
	AirControl = 0.55, -- share of steering kept in the air
	LaunchedControl = 0.3, -- and while flying from a hit
	DashSpeed = 68,
	DashTime = 0.2,
	DashInvulnerable = 0.17, -- from the start of the dash; its end can be punished
	AirDashes = 1, -- before landing again
	HardLanding = 55, -- falling speed that makes a landing heavy
	HardLandingSlow = 0.18,
	-- Held on the ground: carries the speed of a rope on. Without any it is a short push.
	Slide = {
		From = 15, -- studs per second it takes to start one
		Push = 34, -- a slower start is brought up to this
		PushEvery = 2, -- seconds between two such pushes
		Brake = 13, -- compare Grapple.Glide
		Against = 60, -- the same with the keys held against it
		Turn = 2.4, -- how quickly the keys bend it
		Slope = 0.9, -- share of gravity that speeds it up downhill, and slows it uphill
		Ends = 14, -- slower than this it is over; nobody is to be slower than walking for long
		Hop = 0.93, -- share of the speed a jump out of it keeps
		Fade = 4, -- studs per second the server expects the speed of a rope to lose each second, at the very least
	},
	-- server checks
	SpeedTolerance = 1.35,
	StrikesBeforeCorrection = 4,
}

-- The hook every fighter carries: hold to fly in on its rope and swing, let go to keep the speed. Meant to be used all the time.
GameConfig.Grapple = {
	-- the hook
	Range = 75, -- studs from the fighter to the hook
	MinRange = 5,
	MaxTime = 10, -- seconds on one rope
	Cooldown = 3, -- from the end of the rope
	CutCooldown = 6, -- the same when a blow took the rope away: hitting somebody off their rope must be worth it

	-- speed, in studs per second (squared)
	StartHop = 28, -- upwards, for somebody who throws the hook while standing
	StartPush = 10, -- to where the player looks
	EarlyJump = 0.3, -- seconds in which a jump adds to the start instead of letting go
	EarlyJumpHop = 26,
	Pull = 105, -- how hard the rope pulls
	PullSpeed = 84, -- until this speed towards the hook
	PullAside = 0.15, -- share of it left when looking away from the hook
	LookAt = 0.94, -- cosine of the angle to the hook up to which the pull is whole
	LookAside = 0.35, -- and from which on only that share is left
	Steer = 200, -- round the hook, to where the player looks
	Push = 85, -- and to where the keys lean
	PushSpeed = 75, -- up to this speed
	Weight = 0.5, -- share of gravity left on the rope
	MaxSpeed = 100,
	Strength = 320, -- how hard the end of the rope can hold; less lets it stretch and turns the flight more gently

	-- the way in
	SwingLength = 20, -- the rope never gets shorter than this, so there is room to fly past the hook
	Rest = 7, -- studs from the hook where the pull ends
	EaseIn = 16, -- studs before that in which it fades

	-- a hook less than SwingAbove over the last ground draws in a straight line
	SwingAbove = 3,
	ZipSpeed = 78,
	ZipPower = 330,

	-- over the edge the hook is in
	Arrive = 5, -- studs from the target where the rope lets go
	OverFlat = 16, -- at least this fast onto it, and as fast as they came if there is ground enough to land and stop on
	OverLeast = 24, -- upwards
	OverMost = 40,

	-- letting go
	Hop = 14, -- upward speed gained
	JumpHop = 34, -- the same with the jump key
	JumpFlat = 0.12, -- and that share of the flat speed
	LeaveUp = 72, -- those two never make it more than this
	HopAfter = 0.35, -- seconds on the rope until letting go gives all of that

	-- on the ground again: the speed goes on
	Glide = 30, -- braking while the keys lean the way they fly; any other way or none stops them as quickly as a hit does
	GlideTurn = 3, -- how quickly the keys bend it
	Bounce = 0.85, -- share of the speed that a jump out of it keeps
	FlyOn = 3.5, -- seconds the server lets that speed last after the rope, at normal gravity

	-- hooking a fighter: somebody who stands is flown to, somebody who is stunned or in the air is pulled in
	FighterRange = 50,
	FighterTime = 2, -- seconds the flight to them may take
	FighterArrive = 6, -- studs from them where the rope lets go
	FighterLeave = 40, -- flat speed that is left then, at most
	PullPace = 75, -- studs per second somebody is pulled at
	PullQuickest = 0.25, -- seconds a pull takes, at least and at most
	PullSlowest = 0.6,
	PullShort = 5, -- studs in front of the puller where it ends
	PullStun = 0.3,
}

-- Fighting at the speed of a rope. Counts while on the rope and for a moment after it; running, dashing and lunging never do.
GameConfig.Rush = {
	From = 35, -- studs per second towards the target at which a blow starts to gain
	Full = 90, -- and at which it has gained everything
	Damage = 0.5, -- that is this much more damage
	Knockback = 0.6, -- and this much further
	After = 1.5, -- seconds after the rope in which speed still counts
	StrikeAfter = 0.7, -- and in which the swing strike and the rope moves can still be used
	StrikeLeast = 0.7, -- share of a swing strike that was hardly held; all of it when held as long as a full charge
	-- a parry turns the speed against its owner: this share of it is added to how they are thrown back
	ParriedPush = 0.7,
	ParriedLift = 0.15,
}

-- Who a swing strike or a rope move is aimed at, since the camera has to steer the rope: Util/Assist. In degrees.
GameConfig.Assist = {
	Angle = 100, -- at most this far from where the player looks
	FlightExtra = 20, -- or flies; looking at somebody counts this much more
	Keep = 8, -- somebody else has to be this much closer to take over the mark
	Reach = 0.95, -- share of a blade it counts on: the flight is never quite what was expected
	Near = 5, -- studs out of reach at which a blow is still aimed at somebody, though without a mark
	DragAngle = 50, -- Reel In, from where the player looks
	BurstAngle = 22, -- Slipstream, the same
	BurstTurn = 12, -- and how far it bends the flight
}

GameConfig.Net = {
	MaxRewind = 0.22, -- seconds a hit may look into the past to match what the attacker saw
	MaxWindupCredit = 0.1, -- wind-up already served on the attacker's screen
	HistorySeconds = 0.6,
	AimRate = 12, -- a second
	ScoreboardRate = 4,
}

return GameConfig
