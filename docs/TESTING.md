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
| `combat`, `duels` | Weapon numbers and limits, every state of a fighter, specials, prediction against the server at four delays, bots |
| `movement` | Swing geometry, animation sums, input rules |
| `integration` | Whole matches: joining, choosing, scoring, ring-outs, credit, events, leaving, rewards, saving |
| `security` | Hostile clients: nonsense in every request, floods, wrong phase, speed, teleports, buying without money |
| `perf` | Time per frame with a full arena, leaks over several matches |
| `systems` | Saves, migrations, score and reward rules, arena motion |
| `assets` | The packed models against the arena layout, triangle budgets |
| `effects`, `ui`, `dev` | Effects and sounds for every message, every screen at seven sizes, the Studio commands |

## In Studio

Press Play. The game starts a match with bots on its own as soon as you press Play in its menu.

Commands save time. Select `Workspace`, add a string attribute `Dev`, and give it one of these (or `help` for all). The answer appears in the output window.

| Command | Does |
|---|---|
| `fight Spear; dummy Greatsword 8` | Puts you in the arena with a spear and a still target 8 studs away |
| `phase Results` | Skips ahead to a phase of the match |
| `freeze`, `bots off`, `god` | Quiet surroundings |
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
