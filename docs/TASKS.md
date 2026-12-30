# Task tracker

Kept by the lead. Status: done, in progress, needs integration, needs testing, blocked. Last change: 30 December 2026.

| Task | Area | Status |
|---|---|---|
| Repository, project config, shared contract, visual references | Lead | done |
| Server combat, prediction | Combat | done, tested in Studio |
| Balance round two, bots that fight fairly | Combat | in progress |
| Input, camera, movement, touch | Movement | done, needs testing on a real phone and gamepad |
| Animation polish in Studio | Movement | in progress |
| Weapons and arena from Blender, mesh pipeline | Assets | done, tested in Studio |
| Larger weapons, calmer colours, far islands | Assets | in progress |
| Menus, weapon selection, HUD, results, cosmetics, settings | UI | done, partly tested in Studio |
| Touch buttons in the style of the interface | UI | in progress |
| Match, score, spawning, arena events, saving, progression | Game systems | done, saving needs testing in a published place |
| Test engine, whole-game tests, Studio test commands | QA | done |
| Effects and sound | QA | needs testing in Studio |
| Tests adapted to the real arena | QA | done, except the two with a real client (`integration clients`, `perf client`) |
| Movement checks against cheating | Lead | done |
| Full play test: every weapon, event, screen and layout | Lead | waiting for the round above |

## Known bugs

- `integration clients` and `perf client` fail or do not finish: the imitation engine does not move a real client that holds W. In Studio walking works (measured).

## Not possible from here

- Nothing is uploaded to Roblox, so the original sounds need asset ids before they can be heard; until then built-in sounds play.
- Several real players on different connections have not been tried.
