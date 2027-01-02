# Adding content

## Change how a weapon feels

Every number is in [`src/shared/WeaponConfig.luau`](../src/shared/WeaponConfig.luau): damage, wind-up, active and recovery time, reach, arc, knockback, lift, stun, guard damage, lunge, walking speed, special. Hits, animation, trails, bots and the numbers on the selection screen all follow from it. Rules shared by all weapons (health, combo, charge, guard, parry, dash) are in [`GameConfig.luau`](../src/shared/GameConfig.luau).

```bash
lune run tests/combat            # fails if a weapon leaves the agreed limits (light 12 to 18 damage, heavy 25 to 32, ...)
lune run tests/combat balance    # prints time to eliminate, launch distances and ring-out points, as in docs/BALANCE.md
```

## Add a weapon

1. `src/shared/Types.luau`: add its id to `WeaponId`.
2. `src/shared/WeaponConfig.luau`: copy the nearest existing weapon, give it numbers, and add the id to `Order`. `motion` is `Arc`, `Thrust` or `Spin`; `grip` is `TwoHanded` or `Dual`. `strike` and `rope` are its two attacks from the grapple rope; `fall`, `burst` and `drag` are the understood kinds of rope move.
3. `tools/blender/weapons.py`: write a function that returns its parts (Blade, Edge, Guard, Grip, Gem), hand at the origin and blade up, and add it to `WEAPONS`. Run `tools/build_assets.sh`. Make the model as long as `range` says, or hits will look wrong.
4. `src/shared/WeaponModels.luau`: its angle in the hand in `GripTilt`.
5. `src/client/Controllers/Animation/Poses.luau`: how it is held. Swings need nothing: they are worked out from `WeaponConfig` through `Util/Swing`.
6. `src/client/UI/Icons.luau`: an icon for the weapon and one for its special.
7. `src/shared/SoundConfig.luau`: `<Id>_Light`, `_Heavy`, `_Special`, `_Hit`, `_HitHeavy`.
8. `src/server/Services/BotService.luau`: when bots should use its special (search for `BattleAxe`).
9. A new kind of special also needs a branch in `CombatService` and in the effects. `shock`, `dash`, `invulnerable`, `armour` and `rehit` are already understood, and cover all four current ones.

Skins, titles and trails for it go in `ProgressionConfig.luau`. Mastery is created for every weapon in `Order`, also in old saves.

## Change or add an arena

[`src/shared/Layouts/Main.json`](../src/shared/Layouts/Main.json) and [`Duel.json`](../src/shared/Layouts/Duel.json) (the small one for duels) say where everything is: platforms, bridges, moving platforms, pads, vents, pillars, arches, perches, hook points, spawns and the borders. Blender, the server, the clients and the bots all read it. After a change run `tools/build_assets.sh`, or the models will no longer match the ground.

Hook points: every place people stand on needs at least two within 75 studs, and every hook point two others within 70 (`tests/systems` checks both). About 24 studs above a floor gives long passes at the height of a sword; from 32 on people mostly fly over heads. Hook points and health pads alone need no `tools/build_assets.sh`.

The islands that only capture the flag has are in the same file under `flagIslands`; see [ARCHITECTURE.md](ARCHITECTURE.md#the-flag-islands).

Without `assets/roblox/Arena.rbxm` the server builds the same layout from plain parts (`src/server/ArenaFallback.luau`), so a new layout can be played before anything is modelled.

What a server is for never changes: `src/shared/Place.luau` reads the workspace attribute `Kind` (`Main` or `Duel`) and `ArenaLayout.luau` returns the layout that belongs to it. The maps of the main game are apart from that, see below. `lune run tools/duel_place 2` turns the build into `build/GrappleDuel.rbxl`, whose server plays 2v2. People vote for the map before every duel; `lune run tools/duel_place 1 City` (or `Park`, `Islands`) stays on one.

The small city and the small park for duels are planned in [`tools/blender/duel_plan.py`](../tools/blender/duel_plan.py), where `both` draws a thing once for each side. `python tools/blender/duel_plan.py` writes their layouts, `tools/build_assets.sh --only city` (or `park`) their models. Check them with `lune run tests/city duel-city-plan` (or `-model`, `-fly`, and `duel-park-...`), `lune run tests/duelmaps` and `lune run tests/health`. Another one needs a function in `PLANS`, a line in `LAYOUTS` in `ArenaLayout.luau`, its model in `default.project.json` and `build_all.py`, an entry in `MapConfig.Maps` and `MapConfig.Duels`, and a picture for its card as below.

## Change the city or the park, or add another map

The city is planned in [`tools/blender/city_plan.py`](../tools/blender/city_plan.py), in studs and in the game's own axes. `Layouts/City.json` is written from it: change the plan, not the JSON.

1. `python tools/blender/city_plan.py` writes the layout. Take `assets/roblox/CityArena.rbxm` away for a moment and the server builds the city from grey boxes, so a change can be played at once.
2. `lune run tests/city plan` says what cannot be reached.
3. `tools/build_assets.sh` makes the model. The pieces are in `city_pieces.py`.

The park works in the same way, with `park_plan.py`, `park_pieces.py`, `Layouts/Park.json`, `ParkArena.rbxm` and `lune run tests/city park-plan`. `tools/build_assets.sh --only park` builds only that model. In its plan `bar` makes beams that lean, `corner` three-cornered ground, and `cloth` the body of a pointed roof. `city.py` puts both maps together; what differs is in its table `LOOKS`.

`lune run tools/map_place City` turns the build into `build/GrappleCity.rbxl`, whose server always has the city; `Park` and `Islands` do the same for the others.

Another map (for a fourth, raise `MapConfig.Slots` and look at the cards on a phone):

1. A layout in `src/shared/Layouts`, and a line for it in `LAYOUTS` in `ArenaLayout.luau`. It needs a `lobbyCamera`.
2. Its model under `ServerStorage` in `default.project.json`, and a build step in `build_all.py` and `bake.luau`. Without a model the server builds it from plain parts.
3. An entry in `MapConfig.Maps` with name, a line about it and its light, and its id at the end of `MapConfig.Order`. It takes the next free slot.
4. A picture for its card: save one as `assets/cards/<id>.jpg` (or `.png`), at least 576 x 544, and run `tools/cards.sh`. A screenshot from Studio is fine. It is cropped to the middle. To have Blender take it, add a camera to `CARD_VIEWS` in `previews.py` and the map to `render` in `cards.py`, then `tools/cards.sh --render <id>`. Without a picture the card stays plain.
5. `lune run tests/maps`, which plays a match on one map after the other.

## Add an arena event

1. `src/shared/ArenaConfig.luau`: an entry in `Events.List` with a warning time, a duration and its numbers.
2. `src/server/Services/ArenaService.luau`: an entry in the table of handlers with what starts, runs and ends it. The end must undo everything, also when the match stops in the middle.
3. Optional: a look in `src/client/Controllers/Effects/Weather.luau`.

## Add a cosmetic

One entry in `src/shared/ProgressionConfig.luau`, with a price in Shards or a mastery level. A skin names parts of the weapon and gives each a colour, material or reflectance. Nothing in there may change how anybody fights. Selling for Robux: [MONETIZATION.md](MONETIZATION.md).

## Add a setting

It has to be in two places: `State.DefaultSettings` in `src/client/State.luau` and `Settings` in `src/shared/Util/ProfileSchema.luau`, which lists what the server is willing to save. Then add its control in `src/client/UI/Settings.luau`. A new action on the keyboard goes into `src/client/Keys.luau` and gets its binding in `ACTIONS` of `InputController`; the page for changing keys finds it there.

## Change what is saved

Raise `VERSION` in `ProfileSchema.luau` and add a step to `Migrations` that turns the old form into the new. Never change a step that has been released, and test it with an old save in `tests/systems.luau`.

## Use your own sounds

Roblox only plays audio that has been uploaded. The original sounds made for this game are in `assets/audio`; upload them to your own account and put the ids in `src/shared/SoundConfig.luau`. Until then the game uses sounds that come with Roblox.
