# Monetisation

Switched off. `MonetizationConfig.Enabled` is `false` and every id is `0`, so nothing is shown, sold or checked. The game is complete without it: everything a pass or product gives can also be earned with Shards or mastery.

## The rule

Only looks are for sale. Never damage, health, speed, range, cooldowns, mastery, match rewards, Shards or anything random. A product can only grant ids from `ProgressionConfig.Cosmetics`, which hold no gameplay values; an unknown id stops the whole item from being sold.

## Where things are

| File | What it does |
| --- | --- |
| `src/shared/MonetizationConfig.luau` | The switch and the list: key, id, name, description, `grants` |
| `src/server/Services/MonetizationService.luau` | Receipts and pass checks |
| `src/server/Services/DataService.luau` | `flush` stores the save now; `receipts` in the save holds the last 100 purchase ids |

## What is planned

| Item | Kind | Ready? |
| --- | --- | --- |
| Founder's Bundle, Forge Bundle | Game pass | Yes, needs an id |
| Four weapon skins, Petals and Deep Freeze (effects), Sunset and Ultraviolet (trails) | Product | Yes, needs an id |
| Emote Pack | Game pass | No: needs an `Emote` kind in `ProgressionConfig`, animations and a key |
| Victory Pose Pack | Game pass | No: needs a `VictoryPose` kind and a scene for the winner |
| Private servers | Experience setting | No code needed, see below |

An item with empty `grants` is not sold, even if it has an id.

## Switching it on

1. Publish the experience and create the passes and products in the Creator Dashboard. Names, pictures and prices are set there; the price is not in the code.
2. Copy each id into `MonetizationConfig`. Leave the rest at `0`.
3. Set `Enabled = true`.
4. Test as described below, then publish.

The server sells nothing by itself. The shop has to open Roblox's own window, for items with an id other than `0` that the player does not have yet: `MarketplaceService:PromptGamePassPurchase(player, id)` or `:PromptProductPurchase(player, id)`. Show Roblox's price, from `GetProductInfo`.

Never reuse a product id for something else: old receipts may still arrive.

## How a purchase is handled

**Products** go through `ProcessReceipt`, which Roblox repeats until it hears `PurchaseGranted`:

1. Wait up to 20 seconds for the save. No player, no save, or a stand-in save that is not being stored: `NotProcessedYet`.
2. If the purchase id is not in `receipts` yet, add it and the cosmetics in one change.
3. Store the save. Only if that worked: `PurchaseGranted`. If not: `NotProcessedYet`, and the next try finds the purchase id and only stores.

So nothing is given twice, and nothing is confirmed that could still be lost.

**Passes** are asked for with `UserOwnsGamePassAsync` when a save has loaded, and again after the purchase window closes. What the client says about a purchase is never believed; it only makes the server ask Roblox. The cosmetics stay in the save afterwards.

## Private servers

Switch them on in the experience's settings, free or for a price. The match runs the same there: bots fill the empty places. Two things to keep in mind:

- Rewards are the same as on public servers, so friends could feed each other wins. It only buys looks, so this is accepted for now.
- Owning a private server must not give access to developer commands.

## Testing

Purchases in Studio are test purchases and cost nothing. The save has to be real, though: publish the place and allow Studio access to API services, otherwise every receipt answers `NotProcessedYet`. Studio has its own data store (`Studio_v1`), so live saves are not touched.

Check that:

- a product gives its cosmetics, and they are still there after rejoining;
- a purchase made while the save is still loading arrives once;
- a pass bought in the game, and one bought on the website before joining, both arrive;
- with `Enabled = false` nothing appears and nothing is checked.

The receipt and pass logic has been run against a simulated data store only. No real purchase has been made.
