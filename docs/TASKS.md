# Task tracker

Last change: 30 December 2026. Start here to carry on.

## Done

Combat, balance, bots, movement, camera, input, grapple hook, animation, weapons, arena, match, score, spawning, events, saving, progression, interface, effects, sounds, test engine, documentation. Details: [REPORT.md](REPORT.md).

## Needs testing by a person

| What | How |
|---|---|
| Final version in Studio: look, sound, feel of all four weapons | Play; `Dev` commands in [TESTING.md](TESTING.md) |
| Grapple hook: speed, steering, cooldown, look of the hook points | Hold E at a floating crystal and look past it; hook the side of a raised platform; jump off and hook the edge |
| All five arena events | `event CentralCollapse` and so on |
| Launch pads: do you land on the platform and stay there? | Step on each kind once |
| Two or more players | Test tab > Clients and Servers |
| Phone, tablet, gamepad | Device emulation, then a private publish |
| Saving | Published place |
| Frame rate on a phone with ten fighters | MicroProfiler |

## Not started

- Bots that use the grapple hook (wait until its feel is settled)
- Uploading the sounds (by hand, `tools/audio/upload.md`)
- Emotes, victory poses, a second arena

## Known bugs

None confirmed. Suspected: a fighter thrown onto a launch pad while stunned may slide off the platform it lands on.
