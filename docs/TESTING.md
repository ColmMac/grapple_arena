# Testing

## Without Studio

```bash
bash tools/check.sh             # everything, about two minutes
bash tools/check.sh duels       # only tests with "duels" in their name
JOBS=2 bash tools/check.sh      # fewer at once, for a busy computer
```

The tests start the real server and client scripts on an imitation of the Roblox engine (`tests/engine`): instances, remotes with delay, simple physics, data stores. It is good at rules, timing, messages and leaks. It knows nothing about real physics, rendering, sound or touch. Those need Studio.

| Test | What it covers |
|---|---|
| `smoke` | Every script compiles |
| `tutorial` | The first match: its steps, its bots, skipping, the way to its own server and back |
| `combat`, `duels` | Weapon numbers and limits, every state of a fighter, specials, prediction against the server at four delays, bots |
| `botrope` | Bots on the grapple hook: how much they use it, strikes from it, saving themselves, places without a road |
| `grapple` | What the server allows, cheating with a rope; real flights, swings, ten seconds on one rope, edges, gaps and rescues with a delay; the arches, rocks and outer lane made for the hook; what a slide keeps of the speed, the double jump |
| `ropefight` | Speed in a blow, the swing strike, hooking a fighter, the rope moves, parrying a fast attacker; the same through a real client with a delay |
| `movement` | Swing geometry, animation sums, input rules |
| `integration` | Whole matches: joining, choosing, scoring, ring-outs, credit, events, leaving, rewards, saving |
| `security` | Hostile clients: nonsense in every request, floods, wrong phase, speed, teleports, buying without money |
| `perf` | Time per frame with a full arena, leaks over several matches |
| `systems` | Saves, migrations, score and reward rules, arena motion |
| `assets` | The packed models against the arena layout, triangle budgets |
| `effects`, `ui`, `dev` | Effects and sounds for every message, every screen at seven sizes, the Studio commands |

Each line of the summary is one part of a test; its output is in `build/logs`. One part alone: `lune run tests/integration rules` (after `rojo build -o build/GrappleArena.rbxl`). Run `duels` and `integration` by part, whole they take minutes.

What a green run does not prove:

- How anything looks, sounds or feels. `effects` checks that the right effect starts at the right moment, not that it is pretty.
- Speed. Vectors and CFrames are slow Luau tables in the imitation, so its milliseconds only compare one version with another. To save time, real clients pose the bodies every fifth frame there (`poses` in `tests/harness.luau`).
- Exact flights. Gravity, launches and walls are there, but how fast a character speeds up is an estimate, and other players' movement arrives without delay.

A failure can be the game, the test or the imitation. Find out which before changing anything; a check that is loosened to pass is worth nothing.

## In Studio

Press Play. Matches with bots run on their own from the start; Play in the menu puts you into the one that is running. With a fresh save it begins the tutorial instead.

Commands save time. Select `Workspace`, add a string attribute `Dev`, and give it one of these (or `help` for all). The answer appears in the output window.

| Command | Does |
|---|---|
| `fight Spear; dummy Greatsword 8` | Puts you in the arena with a spear and a still target 8 studs away |
| `phase Active` | Presses Play for you if need be and skips to that phase of the match |
| `weapon BattleAxe` | Another weapon in your hands, now and in the next matches |
| `strike Heavy 90` | Every dummy attacks you: `Light`, `Heavy`, `Charged`, `Special` or `Block`; 0 is to its right, 90 is upwards |
| `health 40`, `place 0 103.2 0` | Your health, your position |
| `print` | The match and all its fighters as JSON |
| `freeze on`, `bots 2`, `god on` | Quiet surroundings. Without bots (`bots off`) a match needs two players |
| `event CentralCollapse` | Starts an arena event |
| `currency 5000` | Shards, to try the shop |

They do nothing outside Studio.

### Several players

Test tab > Clients and Servers > choose "Server & Clients" and 2 to 4 players > Start. Each window is one player. Look at:

1. Both people press Play, choose different weapons, and see each other with the right one.
2. A hit shows once on both screens, and health agrees.
3. One of them leaves in the middle of a fight: whoever hit last gets the elimination.
4. A player who joins during a match gets a weapon choice of their own and then enters.

For a slow connection: File > Studio Settings > Network > Incoming Replication Lag, 0.1 to 0.2. Your own swing must still start at once.

### Phones, tablets, gamepads

Test tab > Device, choose a phone, turn it sideways, then Play. Attack buttons, stick and layout editing work with the mouse. Try a small phone and a tablet, and Settings > Touch layout.

Real fingers are different: publish privately and open the game in the Roblox app on a phone. Only there can you judge two thumbs at once, frame rate and heat.

For a gamepad, plug one in before pressing Play.

### Saving

Works in Studio only in a published place with Experience Settings > Security > "Enable Studio Access to API Services". Without it the game says that progress is not saved.

### Speed

1. `phase Active` with a full arena, then Ctrl+F6 for the MicroProfiler. Look at a frame in the middle of a fight, first on the computer, then on a real phone.
2. The first suspect is `AnimationController`: it calculates about 620 CFrames for each fighter in each frame. Ten fighters close to the camera are the worst case.
3. Shift+F5 shows frames per second, F9 > Memory shows whether it grows. Play three matches; after the second one it should stay level.
4. The same with Settings > Performance > Low, and with single switches of that page to see which one matters.

### Driven by a script

`tools/studio/studio.mjs` plays the game in an open Studio, with the commands from above. In Git Bash:

```bash
dev() { echo "server:workspace:SetAttribute('DevAnswer', nil) workspace:SetAttribute('Dev', '$1') repeat task.wait() until workspace:GetAttribute('DevAnswer') return workspace:GetAttribute('DevAnswer')"; }
studio() { node tools/studio/studio.mjs do "$@"; }

# a match, nobody else moves, a target in front
studio play wait:8 "$(dev 'bots 2; phase Active; freeze on; god on')" wait:4 "$(dev 'place 0 103.2 0; dummy Spear 6')" shot:start

# every weapon: a cut, a held attack, the special
for w in Greatsword DualDaggers Spear BattleAxe; do
  studio "$(dev "weapon $w; place 0 103.2 0")" wait:1 mouse:600,350 shot:$w-light wait:1 mouse:600,350,left,900 shot:$w-charged wait:2 key:Q shot:$w-special wait:3
done

# being attacked, then the arena and the end of a match
studio "$(dev 'strike Heavy 0')" wait:0.5 shot:struck
studio "$(dev 'event WindSurge')" wait:9 shot:wind
studio "$(dev 'phase Results')" wait:1 shot:results console stop
```

| Picture | Right if |
|---|---|
| `start` | Weapon in the hand, target ahead, health and guard on the screen |
| `*-light`, `*-charged` | A ribbon of light along the path of the blade, sparks at the target |
| `*-special` | Greatsword and Battle Axe: a ring on the ground. Spear: wind all round. Daggers: afterimages |
| `struck` | You flash, nothing hides the fight |
| `wind` | Streaks, all in one direction |
| `results` | Your row, the reward, nothing cut off |
| console | No red lines |

A picture takes a moment, so a short effect can be over before it is taken. Look at that one yourself.
