# Task tracker

Last change: 1 January 2027. What was done that night, one by one: [DEVELOPMENT_LOG.md](../DEVELOPMENT_LOG.md). Start here to carry on.

## Done

Combat, balance, bots, movement, camera, input, grapple hook, slide, double jump, animation, weapons, arena, match, score, spawning, events, saving, progression, interface, effects, sounds, test engine, documentation. Details: [REPORT.md](REPORT.md).

## Needs testing by a person

| What | How |
|---|---|
| Final version in Studio: look, sound, feel of all four weapons | Play; `Dev` commands in [TESTING.md](TESTING.md) |
| Grapple hook: speed, steering, cooldown, look of the hook points | Hold E at a floating crystal and look past it; hook the side of a raised platform; jump off and hook the edge |
| Slide: does it keep enough speed, is C a good key, does the pose look right from behind | Run and hold C; hold C while you come off a rope; jump out of it and hold on for the next landing |
| Double jump: height, the flip, do people now save themselves from ring-outs too often | Jump twice, forwards and backwards; jump after being thrown off |
| The map for the hook: are there too many or too few hook points, do the arches get in the way, are the rocks outside worth going to | Swing round the outside once; fly in through an arch over a bridge; land on a rock; dive from the hook point high over the middle |
| Fighting from the rope: is the speed bonus felt, are the strike and the four rope moves easy to land, is being hooked fair | Hold Heavy on the rope and let go as you pass; Q on the rope with each weapon; hook a standing, a blocking and a flying fighter |
| Aim help on the rope: does the gold mark sit on who you meant, does it jump about, is it too strong, does the body look right striking straight down | Hold Heavy on the rope and fly past or over somebody while looking along the flight; Q with each weapon, also with two people close together |
| Bots on the hook: do they look like people, are they too good or too weak, is being hooked and struck by them fun | Play a match, then watch them from a high platform. Numbers: `GameConfig.Bots.Skills` |
| Team modes with bots: is it clear which team you are on, does the hill move too often, is the flag carrier too slow or too fast | `mode TDM`, `mode KOTH`, `mode CTF`, then `skip` until it starts; `mode random` undoes it |
| Tutorial: are the texts clear, are the steps in a good order, are the bots easy enough, is it too long | Press Play in Studio with a fresh save, or `tutorial` and then Play; `tutorial off` switches it off |
| Tutorial on its own server: the way there and back | Published place, a new account |
| Blackwater, the city: is it bright enough to see people, is there too much or too little rain, do the routes feel good | `lune run tools/map_place City`, open `build/GrappleCity.rbxl`; routes in [CITY_ROUTES.md](CITY_ROUTES.md) |
| Blackwater on a phone: frame rate, and how long the shapes take to appear | Private publish; `MeshSeconds` on workspace |
| Hollowmere, the park: is the fog right, are people easy to see, does the climb up the wheel feel good, does the coaster work as a slide, are there too many lamps in the air | `lune run tools/map_place Park`, open `build/GrapplePark.rbxl`; routes in [PARK_ROUTES.md](PARK_ROUTES.md) |
| Hollowmere on a phone, and how much longer a server takes to start with its 197 shapes | Private publish; `MeshSeconds` on workspace |
| Vote for the map: long enough, clear enough? Does the city behind the menu look the same after a match on the islands? | Play in `build/GrappleArena.rbxl`; `skip` to get there faster |
| All five arena events | `event CentralCollapse` and so on |
| Launch pads: do you land on the platform and stay there? | Step on each kind once |
| Inspect styles, overtime, end of a match, honours, looking on in duels, the arcs that point at an attacker, the page for keys: do they look and feel right | `phase Active`, then `skip`; a duel of 2 or 3 a side in `build/GrappleDuel.rbxl` |
| Two or more players | Test tab > Clients and Servers |
| Ranks: are five placement duels right, are 50 points for a division too slow or too fast, do the badges look good | `lune run tools/duel_place`, open `build/GrappleDuel.rbxl`; `ranked on` makes duels with bots count, `rank 1290 5` puts you just below Diamond |
| The small city and park for duels: right size for 1v1, is there too much or too little cover, are the health pads worth the way | `lune run tools/duel_place 1 City` (or `Park`, `Islands`), open `build/GrappleDuel.rbxl` |
| Phone, tablet, gamepad | Device emulation, then a private publish |
| Saving | Published place |
| Frame rate on a phone with ten fighters | MicroProfiler |
| Performance settings: how much faster are Low and Medium on a weak phone, does scenery pop in too visibly on Low | Settings > Performance, on Blackwater and Hollowmere |

## Not started

- Uploading the sounds (by hand, `tools/audio/upload.md`)
- Emotes, victory poses
- A sound of wind and old bulbs for the park
- A sound of rain for the city

## Known bugs

The steps drawn on the ramp up to the station of Blackwater (`p.prop("stair", ...)` in `city_plan.py`) were said to run the wrong way, yaw 0 instead of 180. The source has 180, so this may be settled. Not yet looked at in Studio. Suspected: a fighter thrown onto a launch pad while stunned may slide off the platform it lands on.
