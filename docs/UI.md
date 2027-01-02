# Interface

Built in code under `src/client/UI`. No uploaded images: icons are drawn from frames (`Icons.luau`), weapons are shown with
`WeaponModels.create` in a ViewportFrame, or as a drawn icon while there is no model.

## Rules

- **Units, not pixels.** Screens are laid out on a canvas: at least 1280 x 720 units on roomy screens, about 640 x 360 on phones
  (`canvas.compact`). One `UIScale` per layer turns units into pixels (`Root.luau`, `Layout.canvas`). When the size or device
  changes, `Root.Changed` fires and screens are rebuilt.
- **Anything that is tapped is at least `canvas.target` units high and wide** (44 pixels).
- **Two canvases.** `Root.canvas()` is for the display of the match, `Root.menus()` for the menus. They differ only in a small window of a
  computer: there the menus keep the roomy arrangement (down to a scale of 0.55), because a mouse needs no large targets. A layer says
  with its last argument (`Root.layer(name, order, full, menu)`) which one it uses.
- **Two looks, on purpose.** The display of the match (Hud, Reticle, KillFeed, Nameplates, DamageNumbers, Notices, Scoreboard, Tutorial, touch
  buttons) is chunky and bright: black outlines, Montserrat, `Kit` + `Theme` + `Icons`. Every menu is flat and quiet, with the city visible
  behind it: `SoftKit` + `SoftTheme` + `SoftIcons`. Both kits have the same names and arguments, so a module changes its look with its
  `require`s. Never change `Kit` or `Theme` for the sake of a menu.
- **The menus are typography and lines, not boxes.** No pills, no card round every row, no glow, no gradient on a surface. Rows are a hairline
  apart (`Kit.line`), corners have a radius of 4, and a box is only drawn round something that can be chosen or that lies over the game.
- **Three voices.** `Kit.title` (Builder Extended Bold, capitals) for names of screens, weapons and maps and for large numbers; `Kit.heading`
  (Builder Sans Bold) for what matters in a row; `Kit.text` (Builder Sans Medium) for the rest. All three lie on every device. `Kit.title`
  turns its words into capitals once: when `.Text` is set later, use `words:upper()`.
- **Menus have one warm colour.** Amber goes on (Play, Confirm, Buy) and marks what is chosen, with a line below or beside it or a thin rim.
  One solid amber thing per screen. Red only ends something (leaving a match, stopping a search). Everything else is grey. Each weapon has
  its own colour from `WeaponConfig`.
- **Nothing large stays over the fight.** The panel after an elimination goes as soon as the camera looks over somebody's shoulder (`Watching` in `State`),
  a strip at the bottom takes its place.
- **Text on a roomy canvas is at least 15 units**, or nobody can read it in the small window of Studio.
- **The home screen is a stage.** The player's own avatar stands in the middle (`OwnAvatar` fetches it, it holds the weapon clicked last on the weapons page, `Controllers/MenuAvatar` shows it, `SceneController` STAGE), so
  everything else keeps to the edges. The state key `Stage` says whether it is shown.
- **Both abilities of a weapon are always in sight** (`Parts.ability`: the special, and the move on the rope), without scrolling.
- **Shards are always the cyan crystal.**
- **Rarity is only a colour.** `Rarity.of` works it out from the price or the mastery level of a cosmetic, so a new cosmetic needs no
  extra entry. No rule of the game looks at it.
- **Colours, fonts, times and layer order** come from `Theme.luau`. `Theme.Paint` holds the painted surfaces (top, bottom, lip and line
  of one colour); `Theme.paint(color)` makes one from any colour, such as a weapon's.
- **Long words get smaller, they are not cut off:** `Kit.fit(text, size, width, heavy)` gives the largest size that fits.
- **Movement** is short and never blocks input. `Theme.calm()` is true with "Reduced effects"; leave decoration out then.
- **Turned frames in lists:** a scrolling list may not cut off frames that are rotated. `Kit.scroll` hides them at its edges. It
  knows them by the attribute `Turned`: `"Inside"` on a box that contains turned frames, `"Self"` on a turned frame. `Icons.make` and
  `Kit.diamond` set it; set it yourself on anything else.

## Modules

| Module | Job |
|---|---|
| `UIController` | Starts everything, decides which screen is on top, menu keys (M, View, B) |
| `Flow`, `Layout`, `Board`, `Format`, `Mastery` | Plain rules without Roblox services, tested directly |
| `Router` | Builds a screen when it is shown and destroys it when it is left. Owns the state key `MenuOpen` |
| `Theme`, `Kit`, `Icons` | Look, basic parts and icons of the match display |
| `SoftTheme`, `SoftKit`, `SoftIcons` | The same for the menus |
| `Root`, `Parts` | Canvas; larger shared parts of the menus |
| `ScoreTable` | The table of everybody, in either look: results and scoreboard |
| `Rarity` | Colour group of a cosmetic, a plain rule |
| `Own` | My fighter: health, guard, state, weapon, alive |
| `MainMenu`, `MapVote`, `WeaponSelect`, `Results` | Screens chosen by the match (roots) |
| `FirstQuality` | Asks a new player once for Low, Medium or High, over the home screen |
| `Collection` | The page "Weapons", and "Change weapon" from the menu during a match |
| `Cosmetics`, `Stats`, `Settings`, `PauseMenu` | Pages on top of a root |
| `Hud`, `Reticle`, `KillFeed`, `Scoreboard`, `Notices`, `DamageNumbers`, `Nameplates` | During a match; do nothing while hidden |
| `Controls` | Text of the controls help. **Must match the keys in `InputController`** |

`Flow.root` is a pure function of the match phase and a few facts, so messages that arrive late or in another order still end on
the right screen.

## How to

- **Add a page:** a module with `build(frame, canvas, maid) -> first button`, then `Router.add` in `UIController`, then `Router.push`.
  Use `Parts.page` for the title and the arrow back (`SoftKit.window` for a small window over what is behind it). Inside it, group things
  with space and `Kit.line`. Give every connection and thread to `maid`.
- **Add a setting:** a row in `TABS` in `Settings.luau` with a `note` that says what it does, the default in `State.DefaultSettings`, and the rule in
  `ProfileSchema.Settings` on the server.
- **Add a button:** `Kit.button` with a `style` (Primary, Secondary, Danger, Quiet), `Kit.card`
  for one of several things to choose from.
- **Add an icon:** shapes on a 24 x 24 grid in `Icons.luau`. The outline is drawn for you; `c` gives a shape a colour of its own. Badges use the `style` of the cosmetic as the icon name.
- **Move something in the match display:** only in `Layout.hud`. The tests check that nothing overlaps.

## Touch

`Layout.touchZones` keeps the bottom corners free. It follows the numbers in `Controllers/Animation/TouchLayout`; the tests compare
the two. Health stands at the top left, and there are no cooldown dials, because the touch buttons show the cooldowns. Tap the standings
for the full scoreboard.

`Controllers/TouchController` decides what a finger means; its looks come from here. Each button is a `Kit.dial` drawn 100 units large and
brought to size by a UIScale: full ring when ready, filling ring and number during a cooldown, lit up while pressed. Attack and Special
show the weapon in hand.

Large buttons: announcements and callouts end where the special button begins, and `Layout.touchLimit` says how large the buttons may be
on a screen before they cover the standings or leave no room for news. The controller and the settings slider both stop there. A button the
player has moved by hand may still cover something.

"Edit layout" hides the menus and calls `TouchController.editLayout(true)`. The touch layer then lies above everything
(`Theme.Order.TouchEdit`), with a bar for Reset and Done. The menus come back when the state key `EditingTouch` turns false.

## Tests and pictures

```
lune run tests/ui [part]                    rules, then the real interface through a whole match on 8 screen sizes, then details
lune run tests/ui_tools/preview [name ...]  writes build/ui/*.html
node tests/ui_tools/preview.js [name ...]   takes pictures of them (needs Playwright's Chromium; the HTML opens in any browser)
```

`tests/ui_tools/engine.luau` stands in for Roblox: instances, layout, tweens, input. It is an approximation. Text is measured with the fonts
of the installed Roblox, so widths are close but not exact. The other controllers are replaced by the few functions the
interface calls (`USED` in that file); when the interface starts to call another one, add it there. Real 3D previews, sound, gamepad navigation and speed must be checked in
Studio or on a device.
