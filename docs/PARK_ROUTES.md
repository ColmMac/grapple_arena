# Hollowmere: the map and its routes

The third map of the main game: a fairground given up long ago, at three in the morning, with half of its bulbs still on. Built round the grapple hook. Everything is placed in [`tools/blender/park_plan.py`](../tools/blender/park_plan.py); the shapes are in `park_pieces.py`.

![Hollowmere](../assets/previews/park.jpg)

Paths are at height 100, the lake at 60; below 62 is a ring-out. North is -z, east is +x.

## Places

| Where | Place | Landmark | How it plays |
|---|---|---|---|
| Middle | Plaza | The Ferris wheel, 250 high, rusted fast | A round island in the lake with four bridges. Open ground between the legs, a lamp under the lowest point of the wheel |
| North | Station and underpass | The coaster's station, the Penny Arcade, dodgems | Fights under the track and between the columns of the dodgem hall |
| North-west | The Drop | The drop tower, 226 high | Its carriage still goes up and down and takes people along |
| East | The Works | A tower crane | The densest part for the hook: open decks, a walkway across the avenue, containers, pipes |
| South | Midway | The gate with the clown, the loop | Stalls to hop over, strings of bulbs, a pier behind the gate |
| South-east | Carousel, Big Top, helter-skelter | The striped tent | Fights round the carousel; two sides of the tent are torn open |
| South-west | Boating lake | The flying chairs on an island | Mostly water: hook from ride to ride |
| West | Haunted house | A crooked tower | Two floors to fight in, with doors, a stair and windows without glass; the ghost train and a churchyard beside it |

The rollercoaster runs round all of it. A piece has fallen out over the western shore: that is the jump.

## Heights

| Height | What is there |
|---|---|
| 72 | Wrecks, the stage of the boathouse, swan boats: a second chance after a fall |
| 100 | Plaza, bridges, paths |
| 111 to 135 | Roofs of the stalls, station (119 and 135), carousel, dodgems (128), low track |
| 134 to 160 | Platforms under old balloons, decks of the works, the tower of the house (157), helter-skelter (144), flying chairs (149) |
| 160 to 250 | High track (up to 192), drop tower (153, 208 and 226), crane (216), the wheel |

## Main routes

1. **The wheel.** From the plaza to a low gondola, then from roof to roof up the rim. Rims, spokes, legs, axle and gondolas are all solid. Lamps inside the wheel make a way straight through it.
2. **The coaster.** Up from the station past the stuck train and along the track. Going down, slide: slopes give speed.
3. **Roofs.** Arcade, dodgems, stalls, carousel, gate, tent.
4. **The Works.** Deck to deck, over the walkway, along the crane.
5. **Round the lake.** Lamps on balloons hang over the water on every side of the plaza.

Shortcuts: the chute round the helter-skelter can be slid down, the drop tower's carriage goes from the ground to 204, eight catapults throw people onto the four balloon platforms, and three swan boats and a carriage carry people for nothing.

## When you fall

As in Blackwater: look back at the shore and throw. The hook finds the edge by itself.

## Health pads

Five: the ring of the Big Top (142, 142), the middle of the dodgems (143, -157), the hall of the haunted house (-151, -57), the island of the flying chairs (-108, 110), and the top deck of the drop tower (-158, -154, at 208).

## Objectives

- King of the hill: the plaza, the works, the midway, the courtyard and the underpass.
- Capture the flag: one flag in the works (156, 0), one in the courtyard (-156, 0).
- Event Central Collapse does not happen here.

## What moves

Only what nobody can stand on turns or sways: the horses, the flying chairs, the balloons. The wheel stands still on purpose. It is the biggest thing to hook, and a rope tied to something that turns by itself would pull people about. `MapController` does it on each client, near the camera only, and not with Reduced effects.

## What the checks prove

`lune run tests/city park-model` (`park-plan`, `park-fly`, `park-bots`, `park-modes`) does for Hollowmere what [CITY_ROUTES.md](CITY_ROUTES.md#what-the-checks-prove) says about Blackwater, and also that the plain version built without the model has the same shape. `tests/modes park-koth` and `park-ctf` let bots play the objectives.
