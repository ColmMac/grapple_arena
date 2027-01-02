# Architecture

The contract every part of the game is built against. If code and this file disagree, fix one of them in the same commit.

## Workflow

- **Rojo** project (`default.project.json`), Luau in `--!strict`. `rojo build -o build/GrappleArena.rbxl` makes a place that runs in Studio with nothing to import.
- `tools/check.sh` runs every automated check. Formatting: `stylua src`. Lint: `selene src` (0 errors, no new warnings).
- 3D assets: `tools/blender/*.py` build them in Blender, `tools/bake.luau` packs them into `assets/roblox/*.rbxm`. The server turns the packed geometry into MeshParts at startup, so nothing has to be uploaded to play in Studio.
- No invented asset ids anywhere. Something that needs an upload has an id of 0 and a working fallback.

## Layout

| Path | In the game | Contents |
|---|---|---|
| `src/shared` | `ReplicatedStorage.Shared` | Types, all configuration, `Net`, `WeaponModels` |
| `src/shared/Util` | `ReplicatedStorage.Shared.Util` | Pure modules: no services, no state. Tested on their own |
| `src/server/Services` | `ServerScriptService.Server.Services` | One module per system |
| `src/client/Controllers` | `StarterPlayerScripts.Client.Controllers` | One module per concern |
| `src/client/UI` | `StarterPlayerScripts.Client.UI` | Interface, built in code |
| `assets/blender`, `assets/roblox`, `assets/audio` | | Sources, packed models, sounds |

Exactly one Script and one LocalScript (`init.server.luau`, `init.client.luau`). They call `init()` on every module, then `start()`. **Neither may yield**: spawn a thread for loops and waiting. In `init`, connect signals and make instances; in `start`, begin work that needs the others.

Server modules may require each other when there is no cycle. Direction: Match -> Spawn, Score, Arena, Progression, Bot -> Combat -> Damage -> Knockback -> Movement -> Fighter. Going the other way, use signals (`DamageService.Eliminated`, `FighterService.Added`, `MatchService.PhaseChanged`). Client: UI and controllers talk through `State` and `Intents`; a controller may call another's public functions.

The typed stubs in `src` are the interfaces. Signatures are fixed; to change one, change it here and tell the lead.

## Who trusts whom

The server decides everything that matters: hits, damage, cooldowns, knockback strength, eliminations, score, currency. A client sends **requests** (`Net.Requests`): press attack at this angle, dash that way. No request carries damage, a target or the fighter's position. `Grapple` names a part and a point on it, and the server checks both. `Net` drops requests over their rate limit or failing their checks before any handler runs; services then check state and cooldown.

Characters are simulated by their own player's device, as usual in Roblox. Three things keep that honest: `MovementService` compares movement with what is allowed and puts cheaters back; `KnockbackService` checks that a launched player really flew, and moves them itself if not; hits use the positions the server saw.

## Fighters

`FighterService` holds one `Types.Fighter` per living player or bot. Attributes on the character model tell every client what it needs (server writes, clients read):

| Attribute | Type | Meaning |
|---|---|---|
| `FighterId` | number | UserId, or negative for a bot |
| `Weapon` | string | weapon id |
| `State` | string | `Types.FighterState` |
| `Guard` | number | 0 to 100 |
| `Protected` | boolean | spawn protection is on |
| `AimYaw` | number | where it aims, for others to turn it (written at most 10 times a second) |
| `Skin`, `Trail`, `ElimEffect`, `Title`, `Inspect`, `Badge` | string | cosmetics worn |
| `DisplayName` | string | name to show |

Health is `Humanoid.Health` (max 100, the default regeneration script is replaced by an empty one). Fighter models live in `workspace.Fighters`. Collision group `Fighters` does not collide with itself. Characters are R15.

Characters have `AnimationConstraint` joints (Roblox's Avatar Joint Upgrade), not `Motor6D`. From 18 February 2027 no game can opt out. Find joints by name on the child part (`RightElbow` in `RightLowerArm`), pose them by writing `Transform` in `RunService.PreSimulation`, and never touch the rig attachments. `child = parent * Attachment0.CFrame * Transform * Attachment1.CFrame:Inverse()`. Motor6D rigs are supported as a fallback. On elimination the joints are not broken; clients set `IsKinematic = false` and the body goes limp.

## An attack, from click to elimination

1. `InputController` fires `Intents.Light(angle)`. (Which key is which action is asked of `client/Keys.luau`, because players can change them.) The angle is where the swing travels on screen, any value: 0 right, pi/2 up, pi left, -pi/2 down.
2. `CombatController` checks its own copy of the cooldowns, plays the swing at once (`AnimationController.swing`, `EffectsController.swing`), and sends `Attack`.
3. `CombatService` checks fighter state, timing and cooldown, starts the wind-up (shortened by up to `Net.MaxWindupCredit` to make up for the trip), and broadcasts `CombatFx {k="Swing"}`. Clients skip the broadcast for their own fighter if they predicted it. Refused: `AttackResult(seq, false)`.
4. During the active phase, every Heartbeat, `Swing.sweep` runs between the last and the current progress against the positions of others, looked up in the past by the attacker's delay (at most `Net.MaxRewind`). A target is hit once per swing (or once per `rehit`). A wall between the two blocks the hit.
5. `DamageService.apply` handles protection, dodge, parry, block, damage, stun, knockback and credit, then broadcasts `Hit` or `Parry`.
6. `KnockbackService.launch` tells the victim's client to fly (`Knockback`). Falling below `ArenaLayout.bounds.floor` or outside `bounds.radius` is a ring-out (`ArenaService`).
7. `DamageService.Eliminated` reaches `ScoreService` (points, kill feed) and `MatchService` (respawn).

`Util/Swing.luau` is the only description of a blade's path. Hit detection, arm animation and trails all call it, with the same angle and timing. That is what makes any direction work, not four.

Heavy and charged: press sends `ChargeStart`, letting go sends `ChargeRelease`. Held shorter than `ChargeStart` seconds it is a heavy attack, longer a charged one. On a rope letting go sends `StrikeRelease` instead (see the grapple hook). The server measures the time.

Launch velocity = (direction pushed outwards from the attacker, mixed with the blade's direction) x knockback + up x lift, times missing-health scale, momentum and event scale. The blade's direction matters: an upward swing launches higher, a sideways one pushes sideways.
When a launch is made stronger (missing health, events), the upward part grows only half as much as the sideways part, so nobody leaves through the top of the screen.

Things that are easy to get wrong here:

- `CombatController` is the only writer of `State` keys `Fighting` (may the player attack right now) and `Weapon`.
- A player's own `Charge`, `Dash` and `Cancel` are not sent back to them. `CombatController` fires them on `State.CombatFx` itself, at once.
- `MovementController` obeys every `Knockback` message, also one with zero velocity: that is a stun without a push (a broken guard).
- Launch pads and vents call `KnockbackService.launch(fighter, velocity, 0)`. Without a stun the flight is not checked, because the player may dash out of it.
- Nothing on screen tells a bot from a person: names come from `src/server/Usernames.luau`, and the interface must not use `isBot` or a negative id to mark anyone.
- Showing off the weapon is only for the eyes: the own device plays it and sends `Inspect`, `CosmeticsService` passes it on to the others as `CombatFx {k="Inspect"}`, and everybody reads which style from the attribute `Inspect` on the character.
- `BotService.createCharacter` can wait up to 8 seconds for Roblox to make the first body. Never call it from `init` or `start`.

## The grapple hook

Numbers: `GameConfig.Grapple`. The rope's effect on a body: `Util/Rope.luau`, pure maths.

1. `Intents.Grapple(true)`. `GrappleController` looks for a hook: first a floating hook point near the middle of the screen, then whatever solid thing the middle points at, then a ball that forgives a near miss, last the edge of an island whose rock is aimed at (that rock is scenery, a ray goes through it). In a fall any island edge roughly in front will do, however close, up and down not counting, and a held key goes on looking for one for `CATCH_BUFFER` seconds (`catch`). The fighter itself must be able to reach it. Ten times a second the same search writes the `State` keys `Hook` and `HookFoe`, which the reticle shows: a gold frame round the dot for a thing, red square brackets round the body of a fighter.
2. `MovementController.rope` hangs the own character on it at once. The rope always pulls towards the hook, all of it while the player looks there and little when they look away, and the look and the keys push sideways: that is the whole difference between flying in and swinging. The rope shortens with the fighter but never below `SwingLength`, so they shoot past the hook; where it runs out it stretches and turns the flight instead of stopping it.
3. A hook in the side of something with a top is not the target itself. `rise` says how far above it there is room to stand, the rope draws there, and `Rope.arrive` carries the fighter over the edge at the speed they have. If there is no ground where that speed comes down and stops (`overSmall`), `MovementController` slows it as far as needed.
4. A hook that is not above the ground last stood on (`SwingAbove`) draws in a straight line (`Rope.zip`): across a gap, or back up after a fall.
5. `Net.Grapple(part, point)`. `GrappleService` checks fighter, cooldown, part, point and distance. A refusal comes back as `CombatFx {k="GrappleEnd", refused=true}` and costs nothing.
6. Letting go, a jump, a dash, a blow, arriving or `MaxTime` ends it: `MovementController.RopeEnded`, then `Net.LetGo`. The ground does not. The server also cuts it by itself: on a stun (`cut = true`, longer cooldown), after `MaxTime`, when the part stops being solid, or when the fighter is further away than the rope reaches.

The speed outlives the rope. In the air nothing brakes it, on the ground keys held along the way brake it only by `Glide` and bend it, letting go of them stops it, a jump keeps `Bounce` of it, and a dash that way goes on with it. A slide keeps far more of it.

### Slide and double jump

Numbers: `GameConfig.Movement.Slide` and `AirJump...`. Both happen on the player's own device, in `MovementController`.

- **Slide.** Held on the ground it replaces walking and gliding: little braking (`Brake`), faster downhill, bent by the keys. It needs `From` studs/s to start; a slow start gets a push, at most every `PushEvery` seconds. Held through a landing it starts at once. After it has run out it takes a new press, a landing or a dash. Somebody thrown by a blow has to stop first.
- **Double jump** (`airJump`). One, given back by the ground or a new rope. A press just before the ground waits and becomes an ordinary jump.
- **What others see.** `Net.Slide(on)` and `Net.AirJump()` go to `MovementService`, which passes them on as `CombatFx {k="Slide"}` and `{k="AirJump"}`; the own device fires the same messages itself. `Poses.slide`, `Poses.tuck` with `Body.flip`, the dust, the rings and the sounds follow from them.
- **What the server allows.** `MovementService` remembers how much of a rope's speed may be left (`carry`): it fades by `Slide.Fade` a second in a slide or in the air, by `Glide` on the feet. Saying "I am sliding" without a rope before it gives nothing. The height limit counts both jumps.

`MovementService.rope` raises the speed limit while there is a rope and for a moment after an honest end. A rope that snapped because its fighter was somewhere else gives nothing. `MovementService.flying` is the speed the server has measured itself; `CombatService` uses it to help the blades of fast attackers, so a device cannot claim a speed to reach further. A bot is moved by the server, so there it is simply its speed.

### Bots on the hook

Three modules, each asking the next:

- `BotService` is the bot on foot: target, blows, guard, where to walk. Before it walks it asks `BotPilot.consider`, and while `BotFlight.busy` it leaves the bot to `BotPilot.fly`.
- `BotPilot` decides about the hook. It flies the first 2.4 s of a swing on every point in reach in its head with `Rope.pull` and takes the one that ends nearest to the goal on ground that stays. On the rope it looks past the hook to the goal and lets go when the landing is good. It holds a heavy attack for a swing strike or uses the rope move, hooks fighters, swings away when it is weak, and catches an edge after a fall (`save`).
- `BotFlight` moves the body in `PreSimulation`, as `MovementController` does for players: rope, flight, glide, slide, second jump, rope moves. The arithmetic of both is in `Util/Rope`, the ropes of both belong to `GrappleService`, with the same cooldowns.

How good a bot is: `GameConfig.Bots.Skills`. `rope` is how readily it throws the hook, `save` the chance that it thinks of it in a fall; `aim` and `reaction` make its strikes early, late and wide.

### Fighting from it

Numbers: `GameConfig.Rush` and the `Fighter...` and `Pull...` values in `GameConfig.Grapple`. The maths is in `Util/CombatRules.luau` (`closing`, `rush`, `pull`, `dive`).

On the rope the camera steers, so a swing strike or rope move is aimed at somebody in reach: `Util/Assist` chooses them and the way, `TargetAssist` on the client feeds it, and `State.StrikeFoe` puts a gold mark on them when the blow should land. The result is sent as the aim of the blow; the server knows nothing of it and judges the blow like any other.

- **Speed in a blow.** At each hit `CombatService` takes how fast the attacker comes towards the target, never more than `MovementService.flying`, and only within `Rush.After` of a rope. A stun ends it. `Hit.rush` (0 to 1) tells the clients how much of the bonus it was. From `Rush.From` upwards `CombatService.FastHit` makes `GrappleService` give the hook back (`CombatFx {k="GrappleReady"}`), as does an elimination.
- **Swing strike** (`Strike`). A heavy attack held on the rope and let go sends `StrikeRelease`. If the server knows of no rope it becomes an ordinary charged attack. On a rope a blow can be held longer than `ChargeMax`.
- **Rope move** (`RopeMove`). The special button on the rope, `WeaponDef.rope`. Without a rope the server refuses it. `fall` (Skyfall), `burst` (Slipstream) and `drag` (Reel In) say what else it does. For a fall the `charge` of the attack is how high it began.
- **Hooking a fighter** (`HookFighter`). The server alone decides, so the client shows the rope and waits for `CombatFx {k="Hooked"}`: `Fly`, `Pull` (they were stunned, airborne or on a rope), `Blocked`, `Miss` or `Refused`. Only `Refused` is free. A pull is a hit with damage 0, so everything that shows hits has to cope with 0.

The floating hook points come from `ArenaLayout.hooks` and are made by `HookPoints.luau` into `workspace.Arena.Hooks/HookN`: `Hit` (a ball with the attribute `HookPoint`, collision group `Hooks`), `Crystal`, `Rock` (not for a `bare` one, which hangs in an arch). Fighters, blades and the camera go through them.

## Match

`Waiting -> MapVote -> WeaponSelect -> Countdown -> Active -> Ending -> Results -> MapVote ...` One match per server, up to 10 fighters. Players are in the menu until they press Play (`JoinMatch`). Bots fill up to `Bots.FillTo` when people are missing.

The main arena never waits for anybody (`nonstop` in `MatchService`, switched by `Bots.KeepPlaying`): matches follow each other with bots alone, people drop in with Play while at least `Match.JoinUntilLeft` seconds are left, and when they leave the match runs on and a bot takes their place, in a mode without teams a few seconds later. If only bots are in it and somebody waits for the next one, it ends within `Match.HurryUp` seconds. If nobody was in it at the end the results are left out. Duels, the tutorial and a game without bots do need people and end when the last one leaves. Whoever is in the menu meanwhile sees the city far away from the arena, so their device leaves the fight alone: nobody is animated beyond `OUT_OF_SIGHT`, and the sound and weather of events ask `SceneController.playing()` first. In Studio, where the tutorial is played on the spot, a running match gives way to somebody new who needs it. Tests: `tests/integration.luau nonstop`.

Every change sends `Match` to everyone; late joiners get it on arrival (`Snapshot` returns `{ match, scoreboard, arenaEvent }`).

`MatchService` calls `CombatService.setEnabled(true)` when Active begins and `setEnabled(false)` when it ends; outside it every attack is refused. A player who leaves is eliminated with cause `Left`, so whoever hit them last still gets the point. Somebody who joins a running match is told `WeaponSelect` with a clock of their own until they have chosen. During a match `MatchService.participants()` is only those taking part.

`SelectWeapon` with `confirmed` also works during a match (`changeWeapon`): at once during the countdown, otherwise at the next spawn, so nobody swaps in the middle of a fight; in a duel that is the next round. The attribute `Weapon` and the score row follow when it is really in the hands. The mastery of a match goes to the weapon held longest (`mainWeapon`). On the client `State.Weapon` stays the one carried; `Collection` remembers what was asked for. Tests: `tests/integration.luau change`.

Fighters are anchored during the countdown (`SpawnService.hold`) and for 0.15 s after each spawn. `DataService.Loaded` can fire twice for one player: first with a stand-in, then with the real save once it could be loaded. Purchases use `DataService.flush`, which says whether the save is really stored.

How a match ended is in `MatchInfo.outcome` from `Ending` to the end of the results, for each player as they see it: why it ended, who won, their own team and place. `Util/Verdict.luau` turns that into words; the banner, the results, the sounds and the celebration all follow it, so they cannot disagree.

Rewards: Shards for taking part and mastery grow with the time played, measured against a match of full length. Placing, winning, statistics and challenges ask something else: was the player there for at least `Rewards.PlacementShare` of *this* match, however early it was decided (`ProgressionRules.tookPart`)? A match shorter than `Rewards.LeastShare` of the full length counts for nobody.

Somebody who signed up takes part in every match that follows. `AwayController` on their own device notices when nothing has been pressed or moved for `GameConfig.Match.Away.Ask` seconds of a running match, asks, and then sends `LeaveMatch` for them. Not in duels, the tutorial or Studio.

## Modes

The server picks one of `ModeConfig.Order` at random for every match, never the same twice in a row. `ModeService` keeps the points of the teams, the hill and the flags (parts in `workspace.Objectives`) and tells clients with `Objective`; `MatchService` makes the teams, keeps them even with bots and ends the match when `ModeService.decided()`. Level when the clock runs out, a team mode goes on for up to `ModeConfig.Overtime` seconds, and a small lead (`Mode.overtime`) wins; nobody new gets in then. Duels have none, they go by rounds. A fighter's side is `Fighter.team`, `ScoreRow.team` and the attribute `Team`; ask `FighterService.friends(a, b)` before treating somebody as an enemy. The attribute `Carrying` marks who has a flag and slows their rope to `ModeConfig.Flag.CarrierSpeed`. Bots ask `ModeService.goal` and `ModeService.quarry` where they are needed. Tests: `tests/modes.luau`; the harness plays FFA unless a test asks for another mode.

## Tutorial

The first match of a new player (`profile.tutorial` is false; saves with matches in them count as done) has the mode `TUTORIAL`: alone against three tame bots, nine steps (one bot taken out is the last), no clock, no arena events. Words, order, goals and how tame the bots are: `TutorialConfig`. `client/UI/Tutorial` shows the card, sees when a step is done and sends `TutorialStep`; `TutorialService` turns that into a lesson for the bots (`BotService.setLesson`: `Away`, `Still`, `Easy`) and ends the match after the last one. Leaving the match counts as skipping. The player cannot be eliminated (`DamageService.spare`): blows leave them 20 health, which grows back, and whoever falls off is put back where they last stood.

In the live game Play sends a new player to a reserved server (`Kind` = `Tutorial`, the big arena), so that nobody waits for them, and back to a public one afterwards. If that fails they join the ordinary match. In Studio it is played on the spot by somebody who is alone. The workspace attribute `Tutorial` = `Off` switches it off; the test harness does that unless a test asks for it. Tests: `tests/tutorial.luau`.

## Duels

Duels run on reserved servers of the same place. `DuelQueue` (parties, tickets in a MemoryStore sorted map, matchmaking) works on the servers of the big arena, `DuelService` (sides, rating, rematch, the way home) on the server of a duel, `TravelService` teleports and tries again. `DuelServers.luau` holds what the new server must know before anything else loads; it travels through a MemoryStore, never through a client. Who meets whom and what a duel does to a rating is pure code in `Util/DuelRules.luau`. A rating only changes if every place was taken by a person; leaving early is a loss.

The ranks are in `Util/Ranks.luau`: Bronze, Silver, Gold, Platinum, Diamond and Master with I, II and III (III is the best), then Legend. Each size of duel has its own. A rank is read off the rating and never saved. Nobody has one before 5 decided duels (`Ranks.Placements`); in those the rating moves up to 120 points, plus or minus 20 for fighting better or worse than the others (`DuelRules.performance`: the own share of the score). Afterwards only the result counts, up to 32 points. A division is 50 points; an average player (1000) is Gold I. `UI/RankBadge.luau` draws the badges from frames, so nothing is uploaded; `lune run tests/ui_tools/preview ranks` draws them all.

On the server of a duel the menu has MAIN ARENA in place of DUELS; it asks for the way home again if the first journey failed. Studio can neither reserve servers nor teleport, so there it only says so. There `tools/duel_place` stands in for the duel server, and `tests/queue` plays the whole way with an imitated MemoryStore.

## Arena

`src/shared/Layouts/Main.json` says where everything is and is read by Python, server and clients (these two through `ArenaLayout.luau`). `assets/roblox/Arena.rbxm` becomes `workspace.Arena`. Servers for duels (`Place.isDuel()`) use a layout and a model of their own in the same way ([maps for duels](#maps-for-duels)); `MatchService` then plays rounds without respawn (`moreRounds`):

| Path under `workspace.Arena` | What |
|---|---|
| `Static` | anchored scenery, no collision |
| `Collision` | invisible anchored parts: the ground people stand on |
| `Core` | Model per wedge, `Core1` to `Core8`: the middle that can collapse |
| `Bridges/BridgeN/PlankM` | Model: collision part `Hit` (PrimaryPart) and visuals |
| `High/HighN` | Model per high platform, PrimaryPart `Hit`: can fall |
| `Pads/PadN` | Model, PrimaryPart `Hit`, attribute `Target` |
| `Movers/MoverN` | Model, PrimaryPart `Hit` |
| `Vents/VentN` | Model, PrimaryPart `Hit` |
| `HealthPads/HealthN` | Model, PrimaryPart `Hit`, attribute `ReadyAt` while it recharges |
| `Spawns/SpawnN` | invisible part facing the centre |

Made for the grapple hook, all in the layout (heights above the floor of the middle):

| What | Where | For |
|---|---|---|
| `hooks`, low | 4 over the middle at 24, 4 in the arches at 18 | passing people at the height of a sword |
| `hooks`, gaps | 8 at 32, between the middle and the raised platforms | crossing and climbing |
| `hooks`, outer lane | 8 at 26, 120 studs out | a way round the outside |
| `hooks`, high | 4 over the raised platforms at 50, one over the middle at 52 | sweeping people off the platforms, diving |
| `arches` | over the inner end of each bridge | to swing through, hook, stand on and hide behind |
| `perches` | 12 rocks round the outside, at +12, -3 and -14 | to land on; the low ones are a last chance after a fall |

### Health pads

`healthPads` in the layout, `ArenaConfig.HealthPad` for the numbers. `HealthPads.luau` builds them into `workspace.Arena.HealthPads/HealthN` when the server starts, so they need no `tools/build_assets.sh`. Whoever is hurt and steps on one gets `Heal` at once (`DamageService.heal`); of two people it takes the one who is worse off. Then the server writes the time it is ready again into the attribute `ReadyAt`, and `HealthPadController` draws the dark disc and the bar from that alone. `reset` fills them all before a match. Maps for duels have two each, equally far from both sides and never in the middle.

| Map | Where |
|---|---|
| Islands | On two opposite outer islands, beside the landing of the moving platform, and on the two high rocks north and south, which need the hook |
| Blackwater | Under the gantry crane, at the foot of a tower crane, in an alley of the Old Town, between the containers at the docks, and on the first gallery of the clock tower |
| Hollowmere | In the Big Top, in the middle of the dodgems, in the hall of the haunted house, on the island of the flying chairs, and on the top deck of the drop tower |
| Duel Islands | On the outer part of the two high platforms: (0, 118, 60) and (0, 118, -60) |
| Blackwater Square | At the north and south edge of the square, behind the houses: (0, 100, -37) and (0, 100, 37) |
| Hollowmere Wheel | Under the two bandstands: (0, 100.5, -60) and (0, 100.5, 60) |

Bots under `BotsBelow` health go to one on their own level when nobody is close. Tests: `tests/health.luau`.

### The flag islands

Capture the flag is played on a bigger map: `flagIslands` in `Main.json` adds an island for each flag, joined by a long bridge to each of the two outer islands in front of it, with arches, hook points, rocks, a launch pad and spawns of its own. `without` names what makes room for them. The model is `assets/roblox/FlagIslands.rbxm` in `ServerStorage`, with the same folders as the arena. `ModeService.begin` calls `ArenaService.extend`, which moves its contents into the folders of `workspace.Arena` or back out, and sets the attribute `FlagIslands` on `workspace`. Code that needs to know which islands, bridges, perches or pads are there asks `Util/ArenaPlaces`, not `ArenaLayout`.

![Capture the flag](../assets/previews/ctf_overview.jpg)

`arches` and `perches` are parts of `Static` (looks) and `Collision` (ground). Bots reach and leave a perch by hook, and jump off it if that does not work.

### Maps for duels

`MapConfig.Duels` lists them. All three are point symmetric, so both sides have the same, and the whole round fits into a radius of 150.

| Map | Layout | Model | Made by |
|---|---|---|---|
| Duel Islands | `Duel.json` | `DuelArena.rbxm` | `build_all.py` |
| Blackwater Square | `DuelCity.json` | `DuelCityArena.rbxm` | `city()` in `duel_plan.py` |
| Hollowmere Wheel | `DuelPark.json` | `DuelParkArena.rbxm` | `park()` in `duel_plan.py` |

Before every duel and every rematch both sides vote, as in the main game: the same phase, message and screen, with the cards of `Place.choices()`. It takes `ModeConfig.Duel.MapVote` seconds at most and two once everybody has voted. A tie is left to chance; if nobody votes it is any map but the last one. Rounds of one duel stay on its map. Without a vote (a place file that names its map) there is an intermission instead. The small city and the small park take their light, rain and what is left out from the big ones. `duel_plan.py` only borrows pieces of `city_plan.py` and `park_plan.py`; the big maps do not depend on it.

### Maps: the city and the park

The main game has three maps, listed in `src/shared/MapConfig.luau`. Before each match the people who signed up vote for one (phase `MapVote`, message `VoteMap`, `MatchInfo.vote`, screen `UI/MapVote`). The most votes win, a tie or no vote at all is left to chance, bots do not vote. `MapConfig.Slots` cards are shown; those without a map say "coming soon". Duels vote in the same way about [maps of their own](#maps-for-duels), and the tutorial is always on the islands.

The pictures on the cards are taken of the maps themselves: `assets/cards/<id>.jpg`, packed by `tools/cards.sh` into `assets/roblox/Cards.rbxm`. `CardStore` unpacks them when the server starts (`Util/Photo`) and leaves finished images in `ReplicatedStorage.Cards`, so nothing has to be uploaded. This needs the same "Allow Mesh / Image APIs" switch as the meshes.

- The map in use is `workspace.Arena`; the others wait in `ReplicatedStorage.Maps`, so clients have them already when the vote ends. The attribute `Map` of `workspace` names the one in use, `MapVote` says that there is a vote.
- `ArenaService.change` swaps them, only between matches: `MapSetup.swap` moves the models, then `ArenaLayout` reads the other file. So **never keep a copy of a layout's numbers**. Work them out inside `ArenaPlaces.watch`, and use `ArenaPlaces.arena` for parts of the model; both run again after every change.
- A place file with the name of a map in `Map` instead of `Vote` stays on that map and has an intermission instead of the vote (`tools/map_place`).
- Behind the menus there is always the city (`MapConfig.Menu`). `SceneController` decides what a screen looks at: the arena during a match, otherwise the city, and if that is not in place, a copy 20,000 studs away that exists on this client only. Light and sky are set there, on the client, because menu and match may be on different maps.

`Layouts/City.json` and `Layouts/Park.json` have the same form as `Main.json`, without what a city has no use for, and with these besides:

| Field | What it is | Who needs it |
|---|---|---|
| `boxes` | everything solid. In the park some lean (a ninth number) or are three-cornered (shape 4) | `ArenaFallback`, to play without the model |
| `ledges` | edges of the quays | `Util/Ledges`: the hook of somebody who falls finds them |
| `roofs` | flat places above the street | bots, to pull themselves up |
| `streets` | a map of the ground in squares | `Util/StreetMap`: how bots walk round houses |
| `flags` | where the flags stand | `ModeService` |

Walls and floors are plain parts with Roblox's materials, seen and solid at once. The meshes on them have no body. `MapController` makes rain, steam, mist, flicker, beacons and what turns or sways on each client, for every map with a `rain` (0 is a dry night). `DetailController` draws as much of all this as the Performance settings allow: shadows, glow, the nearest 8 to 40 lamps, and small scenery up to a distance. The presets are in `client/Quality.luau`. The model marks the places with the attribute `Life`. Districts and routes: [CITY_ROUTES.md](CITY_ROUTES.md), [PARK_ROUTES.md](PARK_ROUTES.md).

A visual that is a mesh is a Part with the attribute `Mesh = "Group/Name"`; `MeshStore` swaps in the real MeshPart. If a mesh cannot be made the Part stays: the game must be playable without any mesh.

Moving platforms are pure functions of server time (`Util/ArenaMotion`). Each client moves its own copy smoothly and sets `AssemblyLinearVelocity` so riders are carried; the server does the same more coarsely.

Collision parts need `CanCollide` and `CanQuery`: feet, sight checks and bots all look for the ground with rays.

On elimination each client leaves the character where it is, hidden, and lets a copy of its own named `Fallen` tumble. The server's character stays until the respawn.

What is happening to the arena can be read from attributes: `Cracked` and `Fallen` on planks, high platforms and core wedges, `Home` on movers, `Warning` on a vent about to erupt; and on `workspace`, `ArenaEvent` (id of the running event, from its warning to its end), `Wind` and `WindDirection`.

## Files and owners

Six areas, one branch each. Edit only your own files. Shared files (`Types`, `Net`, `GameConfig`, `State`, `Intents`, entry scripts, `default.project.json`, this document) belong to the lead: ask for changes in your report.

| Area, branch | Files |
|---|---|
| Combat, `feature/combat` | Services: Fighter, Combat, Hitbox, Damage, Knockback, Bot. `CombatController`. `Util/Swing`, `Util/CombatRules`, `Util/Credit`, `WeaponConfig` |
| Movement and input, `feature/movement` | `MovementService`. Controllers: Input, Touch, Camera, Movement, Animation (and files in `Controllers/Animation/`) |
| Blender and assets, `feature/assets` | `tools/blender`, `tools/bake.luau`, `assets/blender`, `assets/roblox`, `MeshStore`, `WeaponService`, `WeaponModels`, `ArenaLayout.json` |
| UI, `feature/ui` | `src/client/UI` |
| Game systems, `feature/game-systems` | Services: Match, Score, Spawn, Arena, Data, Progression, Cosmetics, Monetization. `ArenaController`, `ArenaConfig`, `ProgressionConfig`, `MonetizationConfig`, `Util/ArenaMotion`, `Util/ScoreRules`, `Util/ProgressionRules`, `Util/ProfileSchema` |
| QA and effects, `feature/qa` | `tests`, `tools/check.sh`, `tools/audio`, `assets/audio`, `DevService`, `EffectsController`, `AudioController`, `SoundConfig` |

## Rules of thumb

- Every connection, thread and instance made for a player or character is cleaned up when it goes (`Util/Maid`).
- Nothing allocates per frame in a hot loop without need; effects are pooled.
- Pure logic goes in `Util` and gets a test.
- Sizes on screen: work from 640x360 up to ultrawide, and leave Roblox's top bar and phone notches free.
- Comments say why, in plain words.
