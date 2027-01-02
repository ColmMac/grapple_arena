# Grapple Arena

A fast third-person free-for-all arena fighter for Roblox, on PC, mobile and gamepad. Pick one of four weapons, swing it in any direction, launch people off a floating island, and try not to follow them down.

- **Four weapons**, to change even in the middle of a match: Greatsword (Groundbreaker), Dual Daggers (Flashstep), Spear (Cyclone), Battle Axe (Executioner). Each has light, heavy, charged and special attacks.
- **A grapple hook for everyone:** it pulls you in, builds up speed and swings you round wherever you look. Let go and you keep all of it. Hook the floating crystals over the gaps, go over the edges of platforms, or save yourself after being knocked off.
- **Slide and double jump:** hold Slide as you land and the speed of the rope goes on over the ground; jump out of it, and once more in the air.
- **Fighting from the rope:** speed makes a blow stronger. Hold a heavy attack while you swing and let go as you pass, hook a fighter to fly to them or pull them in, and use the weapon's own rope move: Skyfall, Slipstream, Lance or Reel In.
- **Two ways out:** health runs out, or you leave the arena. Ring-outs score the same as eliminations.
- **Health pads:** a few green circles heal a quarter of your health, then go dark and recharge, each on its own.
- **An arena that moves:** breakable bridges, launch pads, moving platforms, steam vents and five events, from low gravity to the collapse of the middle.
- **5 minutes, 4 to 10 fighters.** Bots fill the places nobody has taken. One match follows the other for as long as the server is up: press Play and you drop into the one that is running.
- **A first match that teaches:** new players begin alone against easy bots and learn one control after the other.
- **Shards, mastery and daily challenges** unlock looks, never strength.

## Play it

You need [Roblox Studio](https://create.roblox.com) and [Rojo](https://rojo.space) 7.

```bash
rojo build -o build/GrappleArena.rbxl
```

Open `build/GrappleArena.rbxl` in Studio and press Play. Before every match people vote for the map; `lune run tools/map_place City` makes a `build/GrappleCity.rbxl` that always has the city, `Park` one that always has the amusement park. Weapons and arena are packed in the project; nothing has to be imported or uploaded.

| | Keyboard and mouse | Gamepad | Touch |
|---|---|---|---|
| Light attack | Left mouse | RT | Tap, or swipe a direction |
| Heavy, hold to charge | R | RB | Hold, swipe, let go |
| Block, tap to parry | Right mouse | LT | Shield button |
| Dash | Shift | B | Dash button |
| Special (on the rope: the weapon's rope move) | Q | Y | Special button |
| Grapple: hold, look where you want to swing, let go to fly (jump off for more) | E | LB | Hold the hook button; drag on it to look around |
| Jump (again in the air), sprint | Space, Ctrl | A, L3 | Jump button; sprinting starts by itself |
| Slide: hold while running, or as you land | C | R3 | Hold the slide button; drag on it to look around |
| Look at your weapon | F | D-pad up | Tap your health |
| Scoreboard, menu | Tab, M | D-pad down, View | Tap the standings |

A swing goes the way you move the mouse, stick or finger as you attack. Settings can tie it to your walking keys instead, and change the keys.

## Before you publish it

1. **Experience Settings > Security:** turn on "Allow Mesh / Image APIs", or the game shows plain shapes instead of the modelled ones.
2. **Experience Settings > Security:** turn on "Enable Studio Access to API Services" only if you want to test saving in Studio. Published servers save without it.
3. **Avatar:** R15. Players with an R6 avatar are rebuilt as R15 when they enter the arena.
4. **Sound:** the original sounds in `assets/audio` have not been uploaded. Until you upload them and put their ids in `src/shared/SoundConfig.luau`, sounds that come with Roblox are used.
5. **Selling cosmetics** is prepared and switched off: [docs/MONETIZATION.md](docs/MONETIZATION.md).

## Work on it

`rojo serve` with the Rojo plugin keeps an open Studio in step with the files.

```bash
bash tools/check.sh          # build, format, lint and every test
bash tools/check.sh duels    # only tests with "duels" in their name
bash tools/build_assets.sh   # rebuild weapons and arena (needs Blender 5.3)
bash tools/cards.sh          # repack the pictures of the map vote (needs Blender 5.3)
```

The checks need `rojo`, `lune` 0.11.1 or newer (0.11.0 cannot read fractions of a pixel and fails nearly every test of the interface), `stylua` and `selene`. In Studio, set the attribute `Dev` of `Workspace` to a command such as `fight Spear; dummy` or `help`. These commands do nothing in a published game.

| Folder | What is in it |
|---|---|
| `src/shared` | Rules and numbers both sides use: weapons, match, arena, progression |
| `src/server` | Everything that decides: combat, damage, score, spawning, arena, saving |
| `src/client` | Input, camera, animation, effects, sound, interface |
| `assets` | Blender files, sounds, and the packed models Rojo puts in the place |
| `tools` | Blender and sound scripts, the asset packer, the checks, a driver for Studio |
| `tests` | Tests that run without Studio, on an imitation of the engine |

| Document | For |
|---|---|
| [ARCHITECTURE.md](docs/ARCHITECTURE.md) | How the parts fit together |
| [ADDING_CONTENT.md](docs/ADDING_CONTENT.md) | New weapons, arenas, events, cosmetics, settings |
| [BALANCE.md](docs/BALANCE.md) | What the weapon numbers lead to |
| [UI.md](docs/UI.md) | How the interface is built |
| [MONETIZATION.md](docs/MONETIZATION.md) | Selling cosmetics, safely |
| [REFERENCES.md](docs/REFERENCES.md) | Where the look comes from |
| [TESTING.md](docs/TESTING.md) | Running the tests, trying several players and phones |
| [REPORT.md](docs/REPORT.md) | What was built, what has been checked, what has not |
| [TASKS.md](docs/TASKS.md) | What is done and what is not |
