# Development report

State of 30 December 2026. The game is complete enough to play from the menu to the results and into the next match. It has not been published, and nothing has been uploaded to Roblox.

## What was built

| Area | What there is |
|---|---|
| Combat | Four weapons with light, heavy, charged and special attacks in any direction. Block, parry, guard break, dash. The server decides every hit; your own swing shows at once |
| Movement | Keyboard, gamepad and touch, sprint, dash, own camera with shake and wall handling, checks against speed and teleport cheats |
| Grapple hook | For every player, on E, LB or a touch button. Up to 10 seconds a rope, 3 seconds of cooldown. Pulls in, builds speed, swings where you look, keeps the speed when you let go, carries you over edges and back from a fall. 12 floating hook points over the gaps and the middle. Checked by the server |
| Slide, double jump | Slide on C, R3 or a touch button: carries the speed of a rope over the ground and into the next jump. One more jump in the air, with a flip. Checked by the server |
| Animation | Worked out from the weapon numbers in code: wind-ups, swings, flight, hit reactions, tumbling bodies. No uploaded animations |
| Arena | Central platform with a core that can collapse, four islands, four high platforms, breakable bridges, moving platforms, launch pads, steam vents, five events |
| Match | Joining, weapon choice, countdown, 5 minutes, results, next match. Late joiners, leaving, bots for empty places |
| Score | Eliminations, ring-outs, assists, multi-kills, streaks, fair credit |
| Progression | Shards, weapon mastery, daily challenges, skins, trails, elimination effects, titles, badges. Saving with locks, retries and versions |
| Selling cosmetics | Prepared and switched off, no ids invented |
| Interface | Menu, weapon choice with 3D models, HUD, kill feed, scoreboard, results, cosmetics, statistics, settings, touch layout editor |
| Effects and sound | Trails, sparks, shock rings, dust, eliminations, weather for events. 62 original sounds, not uploaded yet |
| Models | Four weapons and the arena, made in Blender by scripts |

## Where things are

Folders, commands and controls: [README](../README.md). How the parts work together: [ARCHITECTURE.md](ARCHITECTURE.md). Changing weapon numbers, adding weapons, arenas or events: [ADDING_CONTENT.md](ADDING_CONTENT.md). Testing with several players and on phones: [TESTING.md](TESTING.md).

## What has been checked

**In Roblox Studio, by driving the real game with bots** (earlier builds of the same day):

- Start without errors, menu, weapon choice, countdown, fighting, scoring, kill feed, results.
- All 16 attacks hit with the right damage. Launches fly within 0.04 s of the calculated time.
- Walking, sprinting, jump (8.4 studs), dash (13.5 studs).
- Falling Platforms event, moving platforms, vents.
- 59 frames a second on this computer, 82,000 triangles in view.
- Weapons and arena from Blender load. The fighting poses were looked at from the side and from behind.

**By automated tests without Studio:** all 59 checks pass on this version. They cover the rules, whole matches, hostile clients, saving, leaks, and every screen at seven sizes. They run on an imitation of the engine, so they prove nothing about how it looks, sounds or feels.

## What has not been checked

- The final merged version in Studio. Its parts were seen in earlier builds, the last merge only by automated tests.
- Fighting from the rope in Studio: the speed bonus, the swing strike, the four rope moves and hooking other fighters have only been run in the test engine.
- The grapple hook in Studio: how it feels to fly and steer, how the rope, the pose and the floating hook points look, whether ring-outs still count with only 3 seconds of cooldown.
- Slide and double jump in Studio: how they feel, and how the pose, the flip, the dust and the rings look.
- Effects and sounds with your own eyes and ears.
- Four of the five events in Studio, among them the collapse of the middle.
- Whether a launch pad always lands a stunned fighter safely. In one simulated case it did not.
- Two or more real players, slow connections.
- Phones, tablets and gamepads: only simulated.
- Saving and purchases in a published game.
- Frame rate on a phone. The animation of ten close fighters is the first suspect.
- Strict types: no type checker was available, so Studio's script analysis may show warnings.

## Known limits

- **Original sounds are silent until uploaded.** Sounds that come with Roblox stand in. Both pieces of music, the charge hum and the victory and defeat fanfares have no stand-in.
- **Models are made when the server starts.** A published game needs "Allow Mesh / Image APIs", or it shows plain shapes.
- **Bots on the grapple hook have only been tried on the imitated engine.** They swing, strike, slide, double jump and save themselves there; how it looks and feels in Roblox has not been judged.
- **One arena.** ADDING_CONTENT.md describes the way to a second.
- **Emotes and victory poses** are planned in `MonetizationConfig` but do not exist and cannot be sold.
- **Cheats that aim for the player** cannot be recognised. Speed is limited, not perfectly: a cheater can still be somewhat faster than allowed.
- If Roblox's data store is down for more than about a minute while somebody leaves, they lose at most the last minute.

## To do by hand, in this order

1. Play it in Studio and note what feels wrong.
2. Publish it privately. In Experience Settings > Security turn on "Allow Mesh / Image APIs".
3. Upload the sounds and enter their ids: [tools/audio/upload.md](../tools/audio/upload.md).
4. Play with friends, at least one of them on a phone.
5. Only then make it public.

## Repository

https://github.com/ColmMac/grapple_arena. `main` holds everything. The branches `feature/combat`, `feature/movement`, `feature/assets`, `feature/ui`, `feature/game-systems`, `feature/qa`, `feature/grapple` and `feature/grapple-momentum` are merged and kept for their history.
