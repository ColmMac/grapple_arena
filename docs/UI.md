# Interface

Built in code under `src/client/UI`. No uploaded images: icons are drawn from frames (`Icons.luau`), weapons are shown with
`WeaponModels.create` in a ViewportFrame, or as a drawn icon while there is no model.

## Rules

- **Units, not pixels.** Screens are laid out on a canvas: at least 1280 x 720 units on roomy screens, about 640 x 360 on phones
  (`canvas.compact`). One `UIScale` per layer turns units into pixels (`Root.luau`, `Layout.canvas`). When the size or device
  changes, `Root.Changed` fires and screens are rebuilt.
- **Anything that is tapped is at least `canvas.target` units high and wide** (44 pixels).
- **The look: chunky and bright, like a toy.** Navy windows, black outlines round everything, glossy buttons with a lip they are
  pressed down onto. All text is Montserrat: `Kit.heading` is white, very heavy and outlined, `Kit.text` is plain and for reading.
- **Colour says what a button does.** Green goes on (Play, Confirm), red leaves, closes or takes off, gold buys, blue and purple lead to other
  pages, slate is for the rest. One green or gold button per screen. An active tab and your own row in a table are cyan. Each
  weapon has its own colour from `WeaponConfig`.
- **Numbers you earn are gold**, shards are always the cyan crystal.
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
| `Theme`, `Root`, `Kit`, `Icons`, `Parts` | Look, canvas, basic parts, icons, larger shared parts |
| `Rarity` | Colour group of a cosmetic, a plain rule |
| `Own` | My fighter: health, guard, state, weapon, alive |
| `MainMenu`, `MapVote`, `WeaponSelect`, `Results` | Screens chosen by the match (roots) |
| `FirstQuality` | Asks a new player once for Low, Medium or High, over the home screen |
| `Collection`, `Cosmetics`, `Stats`, `Settings`, `PauseMenu` | Pages on top of a root |
| `Hud`, `Reticle`, `KillFeed`, `Scoreboard`, `Notices`, `DamageNumbers`, `Nameplates` | During a match; do nothing while hidden |
| `Controls` | Text of the controls help. **Must match the keys in `InputController`** |

`Flow.root` is a pure function of the match phase and a few facts, so messages that arrive late or in another order still end on
the right screen.

## How to

- **Add a page:** a module with `build(frame, canvas, maid) -> first button`, then `Router.add` in `UIController`, then `Router.push`.
  Use `Parts.page` for the window with its icon, title and red close button (`Kit.window` for a smaller one). Inside it, group things
  in wells: `Kit.panel(parent, props, { well = true })`. Give every connection and thread to `maid`.
- **Add a setting:** a row in `TABS` in `Settings.luau`, the default in `State.DefaultSettings`, and the rule in
  `ProfileSchema.Settings` on the server.
- **Add a button:** `Kit.button` with a `style` (Primary, Danger, Gold, Blue ...), `Kit.tile` for a square one with a large icon, `Kit.card`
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
lune run tests/ui [part]                    rules, then the real interface through a whole match on 7 screen sizes, then details
lune run tests/ui_tools/preview [name ...]  writes build/ui/*.html
node tests/ui_tools/preview.js [name ...]   takes pictures of them (needs Playwright's Chromium; the HTML opens in any browser)
```

`tests/ui_tools/engine.luau` stands in for Roblox: instances, layout, tweens, input. It is an approximation. Text is measured with the fonts
of the installed Roblox, so widths are close but not exact. The other controllers are replaced by the few functions the
interface calls (`USED` in that file); when the interface starts to call another one, add it there. Real 3D previews, sound, gamepad navigation and speed must be checked in
Studio or on a device.
