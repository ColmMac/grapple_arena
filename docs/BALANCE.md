# Balance

What the numbers in `src/shared/WeaponConfig.luau` lead to. The tables are printed by `lune run tests/combat balance`; paste them here again after a change. `lune run tests/combat` checks the limits.

## What each weapon is for

| Weapon | Strong | Weak |
|---|---|---|
| Greatsword | Furthest launches, widest arc | Slowest. A miss costs 0.6 s |
| Dual Daggers | Most damage a second, shortest dash cooldown, fastest feet | Rings out nobody by itself except right at the edge. It has to live on assists |
| Spear | Reach: hits at 12.5 to 17 studs | The shaft does not cut: a light attack misses anybody closer than about 2.3 studs |
| Battle Axe | Hardest single hits, breaks guards | Short reach for its speed, everybody sees it coming |

## Limits (checked by the tests)

- Light 12 to 18, heavy 25 to 32, special 20 to 35 in all. Health is 100.
- Light attacks alone need 3 to 6 seconds to eliminate somebody who does nothing.
- The stun of a light attack ends before the next one can land, so there is no endless combo. Stun also shrinks by 28% with each hit in a row, and one chain never holds longer than 1.6 s.
- A heavy hit from the middle of the main platform never rings out at full health, but does from half way to the edge late in a fight.
- From the rope at full speed no strike and no rope move takes more than 55 health, and none throws somebody unhurt out from the middle. Once they are hurt it can.
- Greatsword launches furthest and Dual Daggers least in light, heavy and charged. The Spear is the longest in all three.

### Speed and damage

| Weapon | Attack | Damage | Wind-up | Active | Recovery | Total s | Reach | Stun | Guard damage |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Greatsword | light | 17 | 0.26 | 0.20 | 0.40 | 0.86 | 9.5 | 0.32 | 26 |
| Greatsword | heavy | 30 | 0.48 | 0.22 | 0.55 | 1.25 | 10.0 | 0.45 | 48 |
| Greatsword | charged | 38 | 0.30 | 0.24 | 0.65 | 1.19 | 10.5 | 0.55 | 75 |
| Greatsword | Groundbreaker | 26, ring 20 | 0.55 | 0.16 | 0.60 | 1.31 | 9.5 | 0.50 | 60 |
| Dual Daggers | light | 12 | 0.11 | 0.12 | 0.18 | 0.41 | 6.6 | 0.20 | 11 |
| Dual Daggers | heavy | 25 | 0.26 | 0.16 | 0.30 | 0.72 | 7.4 | 0.34 | 24 |
| Dual Daggers | charged | 30 | 0.18 | 0.30 | 0.34 | 0.82 | 7.0 | 0.40 | 38 |
| Dual Daggers | Flashstep | 20 | 0.06 | 0.20 | 0.12 | 0.38 | 5.5 | 0.45 | 20 |
| Spear | light | 13 | 0.18 | 0.15 | 0.30 | 0.63 | 12.5 | 0.26 | 16 |
| Spear | heavy | 27 | 0.36 | 0.17 | 0.46 | 0.99 | 15.5 | 0.40 | 34 |
| Spear | charged | 34 | 0.24 | 0.20 | 0.50 | 0.94 | 17.0 | 0.50 | 55 |
| Spear | Cyclone | 10 x 3 | 0.22 | 0.90 | 0.35 | 1.47 | 11.5 | 0.30 | 16 |
| Battle Axe | light | 18 | 0.22 | 0.17 | 0.32 | 0.71 | 9.0 | 0.30 | 24 |
| Battle Axe | heavy | 32 | 0.46 | 0.18 | 0.50 | 1.14 | 9.5 | 0.50 | 55 |
| Battle Axe | charged | 40 | 0.30 | 0.20 | 0.62 | 1.12 | 10.0 | 0.60 | 80 |
| Battle Axe | Executioner | 35, ring 12 | 0.80 | 0.16 | 0.70 | 1.66 | 10.0 | 0.70 | 100 |

### Light attacks on a target that does nothing

| Weapon | Damage a second | Hits to eliminate | Seconds to eliminate | Blocks until the guard breaks |
| --- | --- | --- | --- | --- |
| Greatsword | 20.5 | 6 | 4.6 | 4 |
| Dual Daggers | 30.1 | 9 | 3.4 | 10 |
| Spear | 21.2 | 8 | 4.6 | 7 |
| Battle Axe | 26.3 | 6 | 3.8 | 5 |

### Launches

| Weapon | Attack | Flight at 100 / 60 / 20 health | Leaning against it | Out from 8 studs | From 24 | From the middle (48) |
| --- | --- | --- | --- | --- | --- | --- |
| Greatsword | light | 19 / 27 / 37 | 18 / 25 / 34 | always | under 67 health | never |
| Greatsword | heavy | 34 / 49 / 66 | 32 / 45 / 61 | always | always | under 53 health |
| Greatsword | charged | 47 / 66 / 89 | 43 / 62 / 83 | always | always | under 89 health |
| Greatsword | Groundbreaker | 29 / 42 / 56 | 26 / 38 / 51 | always | always | under 30 health |
| Greatsword | Groundbreaker, ring | 26 / 37 / 50 | 23 / 34 / 45 | always | under 98 health | under 13 health |
| Dual Daggers | light | 4 / 5 / 7 | 3 / 5 / 7 | never | never | never |
| Dual Daggers | heavy | 12 / 17 / 23 | 11 / 16 / 21 | always | under 3 health | never |
| Dual Daggers | charged | 16 / 22 / 30 | 14 / 20 / 28 | always | under 40 health | never |
| Dual Daggers | Flashstep | 4 / 5 / 7 | 3 / 5 / 6 | never | never | never |
| Spear | light | 12 / 17 / 23 | 11 / 16 / 21 | always | under 3 health | never |
| Spear | heavy | 22 / 31 / 42 | 20 / 29 / 40 | always | under 84 health | never |
| Spear | charged | 33 / 47 / 63 | 31 / 44 / 59 | always | always | under 49 health |
| Spear | Cyclone | 19 / 27 / 37 | 18 / 25 / 34 | always | under 67 health | never |
| Battle Axe | light | 17 / 25 / 33 | 16 / 23 / 31 | always | under 54 health | never |
| Battle Axe | heavy | 30 / 43 / 57 | 27 / 39 / 53 | always | always | under 35 health |
| Battle Axe | charged | 42 / 60 / 80 | 39 / 55 / 75 | always | always | under 77 health |
| Battle Axe | Executioner | 38 / 54 / 73 | 35 / 51 / 68 | always | always | under 67 health |
| Battle Axe | Executioner, ring | 16 / 23 / 31 | 14 / 20 / 28 | always | under 40 health | never |

## The grapple hook

It is meant to be a large part of the game: used all the time, for getting about, attacking and coming back. Everything is in `GameConfig.Grapple`.

| Number | Value | Change it if |
|---|---|---|
| `MaxTime` | 10 s | people hang about out of reach (lower it) |
| `Cooldown` | 3 s, from the end of the rope | people save themselves every time (raise it) or forget it exists (lower it) |
| `CutCooldown` | 6 s, when a blow took the rope away | hitting somebody off their rope is not worth it (raise it) |
| `Range` | 75 studs | strong launches no longer count (lower it) |
| `Pull`, `PullSpeed` | 105, 84 | it feels sluggish or hasty |
| `Steer`, `PullAside` | 200, 0.15 | looking aside does not bend the way enough (more `Steer`, less `PullAside`) or too much |
| `MaxSpeed` | 100 studs/s | people lose control or fly out of the arena (lower it) |
| `Hop`, `JumpHop`, `JumpFlat` | 14, 34, 12% | letting go or jumping off gives too little or too much |
| `Glide`, `Bounce` | 30 studs/s², 85% | the speed of a rope is gone too soon after landing (lower `Glide`, raise `Bounce`) or carries people off the islands (the other way) |
| `Movement.Slide.Brake`, `Hop` | 13 studs/s², 93% | the same, for somebody who slides |
| `Movement.Slide.Push` | 34 studs/s, every 2 s | sliding from a run gets people about too fast, or is not worth pressing. More than about 34 needs an allowance in `MovementService` |
| `Movement.AirJumpHeight` | 6.5 studs | people save themselves from ring-outs with it too often (lower it) |

What keeps ring-outs worth something: a stunned fighter cannot throw it, a stun cuts the rope, and then it takes 6 seconds to come back, longer than a fall. Measured in the tests with 80 ms of delay: 45 studs to a floating hook point in 0.8 s at up to 91 studs/s, onto a raised platform in 0.6 s, back from a fall close by in 0.3 s and from a deep one in 0.9 s.

## Fighting from the rope

Speed is what makes a blow from the rope strong. The low hook points (18 and 24 studs above the floor) are what brings it to people on the ground: looking level, somebody stays at the height of a sword for about 1.3 s from 24 studs, 0.3 to 0.4 s from 32 or more. Numbers: `GameConfig.Rush`, and `strike` and `rope` of each weapon. `lune run tests/ropefight` checks the limits.

| Number | Value | Change it if |
|---|---|---|
| `From`, `Full` | 35, 90 studs/s towards the target | the bonus comes too easily (raise them) or never (lower them) |
| `Damage`, `Knockback` | +50%, +60% at full speed | fly-bys decide everything (lower) or are not worth it (raise) |
| `After` | 1.5 s after the rope | speed should count longer after letting go |
| `StrikeAfter` | 0.7 s after the rope | letting go of the rope first costs people the strike |
| `ParriedPush` | 0.7 of the attacker's speed | parrying a fast attacker is worth too little or too much |
| `Grapple.FighterRange`, `FighterTime` | 50 studs, 2 s | fighters are hooked from too far away |
| `Grapple.PullStun` | 0.3 s | a pull is a sure hit (lower it) |
| `Assist.Angle`, `FlightExtra` | 100°, 20° | blows from the rope pick people the player did not mean (lower the first, raise the second) |
| `Assist.Reach`, `Near` | 95%, 5 studs | the mark promises blows that miss (lower `Reach`), or blows a little out of reach go to people too eagerly (lower `Near`) |
| `Assist.DragAngle`, `BurstAngle`, `BurstTurn` | 50°, 22°, 12° | Reel In takes the wrong one, or Slipstream is bent too much (lower them) |

The swing strike and the rope moves aim at somebody in reach by themselves, because the camera has to steer the rope. That changes only the aim: range, walls, guards and dodges count as ever. In simulated fly-bys at somebody in reach it lifts the share of blows that land from 12 to 56% (looking along the flight) to nearly all, so if the rope gets too strong, look here first.

Running, dashes and lunges never count: ground combat is what it was.

| Weapon | Swing strike | Rope move | Damage | Cooldown | What speed does |
|---|---|---|---|---|---|
| Greatsword | 28 | Skyfall | 30, ring 26 from 40 studs up | 11 s | nothing: height makes the ring bigger |
| Dual Daggers | 20 | Slipstream | 22 | 7 s | the ordinary bonus; the move itself brings 92 studs/s |
| Spear | 24 | Lance | 22 | 9 s | 1.8 times the ordinary bonus |
| Battle Axe | 30 | Reel In | 34 | 9 s | the ordinary bonus, though its owner mostly hangs still |

A strike that was hardly held has 70% of its strength. The rope move and the special share one clock.

The hook comes back at once after a hit at 35 studs/s or more that was not blocked, and after an elimination. A blocked or dodged hook costs the whole 3 seconds, and being hit off the rope still costs 6.

## How the launches are worked out

- Gravity 130. A sideways swing at somebody straight ahead; slams come down and lose 45% of their own lift; rings at full strength (60% at the rim). No momentum bonus (up to 18% more), no Double Impact event (x1.6).
- Push grows by up to 65% as health drops, lift by half of that. If both grew alike, distance would nearly triple instead of doubling.
- "Leaning against it" is somebody who steers straight back for the whole flight, at 24 studs/s² (30% of an assumed 80 for full control). `MovementController` decides what it really is.
- The main platform is 48 studs from the middle to a side. The outer ones are 22 and the high ones 13, so there a heavy hit of the Greatsword or the Battle Axe is a ring-out from anywhere.
- An air dash is worth about 13 studs. Somebody thrown out by less than that, whose stun ends in time, can still save themselves. Since the double jump they have about half a second more in the air to do it, or to throw the hook. The tables above do not count that.

## Bots against each other

Measured before bots used the grapple hook. How they fight now: `lune run tests/botrope fight-1`.

Six simulated matches of 300 s with eight bots, two of each weapon, on a simplified stand-in for the engine (flat platforms, no pillars, walls, pads or events). It says how the weapons compare for somebody of middling skill, not how a good player does with them.

| Weapon | Eliminations per loss | Damage dealt |
|---|---|---|
| Greatsword | 1.41 | 17452 |
| Dual Daggers | 0.61 | 17934 |
| Spear | 1.24 | 20533 |
| Battle Axe | 0.77 | 12775 |

957 eliminations: 62% ring-outs, 38% by health, 1% without anybody to credit. That is 32 a minute between eight, or a life of 12 to 13 s. Bots hardly run away, so people should live longer; if they do not, lower damage before knockback. Assists were not counted. Look at the Greatsword and the Dual Daggers first when real matches are played.
