# Blackwater: the map and its routes

The second map of the main game: a rain-soaked industrial city at night, built for the grapple hook. Everything is placed by hand in [`tools/blender/city_plan.py`](../tools/blender/city_plan.py).

![Blackwater](../assets/previews/city.jpg)

Streets are at height 100, the water at 60; below 62 is a ring-out. North is -z, east is +x.

## Districts

| Where | District | Landmark | How it plays |
|---|---|---|---|
| Middle | Central City | Clock tower, 296 high at the tip, with a lit clock on every side | An open square under the vault of the tower; two galleries and a belfry above it |
| North and north-west | Old Town | Saint Merrow, the church with the steeple | The densest part: alleys 10 wide, fire escapes, roof bridges, lanterns on wires |
| East and north-east | Industrial Quarter | Five smokestacks and the gas holder | Tanks, big pipes to run along, a gantry crane over the plaza |
| West and south-west | Construction Site | Two tower cranes | Open floors stacked 16 apart, a lift, a flooded pit with beams across |
| South and south-east | Docks | Quay cranes and the lighthouse | The most open part: containers as steps and cover, ships as the last ground before the water |

A canal runs round the middle, with four bridges. The elevated railway follows it on the north and east side and has a station over the east bridge.

## Heights

| Height | What is there |
|---|---|
| 72 to 91 | Barges, ledges on the quay walls, the freighter: a second chance after a fall |
| 100 | Streets, square, four plazas |
| 124 to 148 | Most roofs, the railway (134), the first gallery of the tower (142), pipes, gates |
| 150 to 184 | Tall roofs, quay cranes (163), the platforms on ropes, the unfinished tower (up to 196) |
| 198 to 242 | Second gallery (198), belfry (230), the jibs of the tower cranes (212 and 242) |

A hook reaches 75 studs. One thrown into the top 13 studs of a wall carries the player over its edge. No roof is more than three throws from the street.

## Main routes

1. **Avenue run.** From any plaza to the square: the lantern over the bridge, the one across the avenue, the one under the vault, and out on the other side. Fast and low, at the height of a sword.
2. **Railway.** From the promenade up to the tracks, along the north canal, round the corner and through the station. The stairs at the station lead up without a hook. Both ends are broken off.
3. **Old Town roofs.** The bridges at 136 and 148 join nearly every roof from the avenue to the church. One bridge at 160 goes over to the power station.
4. **Canal.** Lanterns hang under the railway and the gates. It is the quickest way round the middle, with only water below.

## Up the tower

Square, first gallery (142), a roof beside it (the hotel at 148 or the Ledger at 172), second gallery (198), belfry (230). The lanterns on arms at 176 and 216 lead round the outside.

## Shortcuts

- The big pipe at z = 49 leads from the south-east roof of the middle straight over the tanks to the control building.
- The lift on the building site goes from the street to 184.
- Six steam plates throw people onto the three platforms on ropes: two plates for each, at the inner corners of the promenade and of the middle.
- The barges in the west and south canal carry people across for nothing.

## High risk

- The jibs of the tower cranes: 4.4 wide, over the canal, with a view of everything and no cover.
- The booms of the quay cranes, which end over the open water.
- The flooded pit: three beams, nothing else.
- The platforms on ropes: they fall in the event Falling Platforms.

## When you fall

Into a street: a lantern is in sight from over nine in ten places on the ground, so you are up again in seconds. Towards the water: look back at the quay and throw. The hook finds the edge by itself, as it does with the rims of the islands. Ledges, ladders and barges are below that.

## Health pads

Five: Industrial Quarter under the gantry crane (153, -45), Construction Site at the foot of a crane (-123, -33), Old Town alley (-93, -147), Docks between the containers (99, 153), and the south side of the first gallery of the clock tower (0, 21, at 142), which only the hook reaches.

## Objectives

- King of the hill: the square and the four plazas.
- Capture the flag: one flag in the Industrial Quarter (156, 0), one on the Construction Site (-156, 0).
- Event Central Collapse does not happen here: the square has nowhere to fall to.

## What the checks prove

`lune run tests/city` runs them on the real grapple code, on the finished model:

- `model`: every solid thing in the layout is in the model, within the budget for parts, shapes and lights.
- `plan`: places to begin have ground and room; hook points hang free and lead on to others; every roof can be reached.
- `fly`: the real client flies nine climbs, three swings and four rescues with a delay of 80 ms, and the server has nothing against any of it.
- `bots`: eight bots fight for 90 seconds without getting stuck.
- `modes`: the hills, the flags and the places to begin suit each mode. `tests/modes city-koth` and `city-ctf` let bots play them.
