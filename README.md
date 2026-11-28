# Under The House

A lo-fi PS1-horror roguelike gambling game for Android, built in Godot 4.7 (GDScript, Compatibility renderer, landscape).

You're locked in a damp back room under a dead casino. Four battered cabinets circle a stool: a slot machine, a blackjack table run by a wooden automaton, a roulette wheel and a draw-poker cabinet. A grinning coin-op register, **The House**, holds your debt. Bank enough before each deadline or the lights go out.

No real money, no ads, no in-app purchases. All names, characters and art are original.

## Get the APK

Every push to `main` builds a debug APK with GitHub Actions:

- **Phone:** open the repo's **Releases** page, tap **Latest APK**, then tap `under-the-house.apk` to install (allow installs from your browser). New builds install over old ones and keep your saves.
- Or download the `under-the-house-apk` artifact from the latest run on the **Actions** tab.

## How to play

Everything is played by touching things in the room. Black boxes show your coins (top left) and tickets (top right); whatever you tap is named in the box at the bottom, and The House's lines appear at the top.

- **Look around:** drag anywhere to look around the room from the stool.
- **Use a machine:** tap it to sit down at it. The camera stays on it (a drag only glances around) until you tap **◀ LEAVE** (bottom left) or press back.
- **Slots:** each round starts at the reels' screen: buy your spins with the yellow **FULL** button (7 spins, +1 ticket) or the orange **SHORT** one (3 spins, +2 tickets, cheaper). Then hit the big red **SPIN** button or pull the **lever**. Tap either side **board** to read it up close. Tap a **charm** on the shelves under the boards to look at it and read what it does; you can **sell** it for tickets from its card.
- **CURIOS & CHARMS** (the teal cabinet left of the reels): four charms on lit plinths, restocked every round. Tap a charm to look at it, press its **BUY** button once to pick it and again to buy it with tickets. **REROLL** buys new stock (1 ticket, then 2, 3 ... each round). Your shelves hold 8 charms.
- **The House:** **DEPOSIT** banks all your coins, **½ HALF** banks half, **PAY** pays the deadline early (bonus tickets for every round you skip). Turn the **END ROUND** crank to end the round. Its forehead CRT shows the debt, the bank, coins in hand and tickets, and plays the round summary.
- **Props:** try the door, the payphone, the TV and the clock.
- Coins **in hand** buy spins. Only **banked** coins count toward the debt, and they earn **10% interest** each round. If you can't afford a SHORT package at the start of a round, The House lends you the difference and adds double to your debt.
- A deadline is **3 rounds**. Miss it and The House collects. Clear deadline 10 to choose **escape** or **endless**.
- The run saves after every spin, so closing the app never replays spins you've already seen.

### Slots: DEAD MAN'S REELS

5x3 reels, weighted symbols. A line pays `symbol value x pattern multiplier`; charms add to that and multiply the total. The two boards beside the machine show the live numbers, charms included.

| Symbol | Pays | Chance | Rarity |
|---|---|---|---|
| Lemon | 2 | 19% | Common |
| Cherry | 2 | 19% | Common |
| Bell | 3 | 14% | Uncommon |
| Horseshoe | 4 | 14% | Uncommon |
| Diamond | 5 | 11% | Rare |
| Key | 6 | 11% | Rare |
| Seven | 8 | 6.7% | Legendary |
| The Eye | void | 4.8% | Cursed |

| Pattern | Shape | x |
|---|---|---|
| TRIO / QUAD / FULL ROW | 3 / 4 / 5 in a row | 1 / 2 / 3 |
| PILLAR | a column | 2 |
| FALL / RISE | 3-cell diagonals | 2 |
| FANG / CROWN | V and ^ across all 5 reels | 4 |
| GRIN / SCOWL | U and ∩ (a full row plus both ends of the middle) | 7 |
| THE PIT | the ring around the centre | 8 |
| JACKPOT | all 15 the same | 10 |

Three Eyes anywhere void the spin. A bigger shape hides the smaller ones inside it (a full row isn't also paid as 4s and 3s). **Luck** shifts weight from common symbols to rare ones and away from the Eye.

### Economy

| Deadline | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 |
|---|---|---|---|---|---|---|---|---|---|---|
| Debt | 15 | 28 | 48 | 75 | 110 | 150 | 210 | 300 | 420 | 600 |
| FULL (7 spins) | 3 | 4 | 6 | 8 | 11 | 15 | 20 | 27 | 36 | 48 |
| SHORT (3 spins) | 1 | 2 | 3 | 4 | 6 | 8 | 11 | 15 | 20 | 27 |

Tickets come from spin packages, paying deadlines (+4) and paying early (+2 per round skipped). The numbers were tuned with `scenes/tests/balance_sim.tscn`, a bot that plays whole runs headless; a simple bot clears deadline 1 every time, deadline 4 about half the time and deadline 10 about 2% of the time, so smart charm picks matter.

### Charms

37 charms, each a little low-poly object with hand-made pixel art: tokens (octagonal medals with a symbol), dice, a bottle, a jar, and cut-out figurines on plinths. Rarer charms show up more in the shop as deadlines go by.

| Charm | Rarity | Price | Effect |
|---|---|---|---|
| Lemon Token | Common | 2 | Lemons land twice as often. |
| Cherry Token | Common | 2 | Cherries land twice as often. |
| Bell Token | Common | 3 | Bells land twice as often. |
| Horseshoe Token | Uncommon | 4 | Horseshoes land twice as often. |
| Diamond Token | Uncommon | 4 | Diamonds land twice as often. |
| Key Token | Uncommon | 5 | Keys land twice as often. |
| Seven Token | Rare | 6 | Sevens land twice as often. |
| Lucky Paw | Common | 3 | +1 luck. |
| Wishbone | Uncommon | 4 | +3 luck. 1 in 8 chance to snap after each spin. |
| Loaded Die | Uncommon | 4 | +1 luck for every losing spin in a row (up to +6). A win resets it. |
| Black Cat | Rare | 6 | +4 luck, but eyes land 50% more often. |
| Blindfold | Uncommon | 4 | Eyes land much less often. |
| Snake Eyes | Rare | 6 | Exactly two eyes on the reels: the spin pays x3. |
| Third Eye | Legendary | 10 | Eyes never void a spin. Each eye on the reels adds +1x to the payout. |
| Gilded Lemon | Common | 3 | Lemons are worth +2¢. |
| Cherry Bomb | Uncommon | 4 | Cherries are worth +3¢. |
| Pawned Ring | Uncommon | 5 | Diamonds are worth +4¢. |
| Skeleton Key | Rare | 6 | Keys are worth +5¢. |
| Matchbook | Rare | 7 | Sevens are worth +7¢. |
| Folding Ruler | Common | 3 | Full row +2x. Quad +1x. |
| Plumb Bob | Common | 3 | Pillar +2x. |
| Tiny Ladder | Uncommon | 4 | Fall and rise +2x. |
| Paper Crown | Uncommon | 5 | Crown and fang +3x. |
| Smiley Pin | Rare | 6 | Grin and scowl +4x. |
| Pea Pod | Uncommon | 4 | Trio +2x. |
| Sea Shell | Rare | 7 | The biggest line of every spin pays twice. |
| Brass Knuckles | Uncommon | 5 | Spins with 3 or more lines pay x2. |
| Last Call | Uncommon | 5 | The last spin of each round pays x3. |
| Tally Chalk | Rare | 6 | Every losing spin adds +0.1x to all payouts. Forever. |
| Alchemy Jar | Legendary | 9 | Lemons and cherries are worth as much as sevens. |
| Coin Purse | Rare | 7 | +1 spin in every package. |
| Hourglass | Legendary | 10 | +2 spins in every package. |
| Piggy Bank | Uncommon | 4 | The bank pays +5% more interest. |
| Ticket Punch | Common | 3 | +1 ticket whenever you buy spins. |
| Coupon | Uncommon | 4 | Curios cost 1 ticket less. Rerolls cost 1 less. |
| Gold Tooth | Rare | 6 | +4 tickets whenever you pay a deadline. |
| Fly Swatter | Uncommon | 4 | Lemons never land. |

## Build stages

1. **Room, retro render pipeline, camera stations, slot machine, debt/deadline/deposit loop, APK workflow**
2. Blackjack, unified scoring and the EventBus (scoring is already `payout = base x mult` through `PlayContext`; the EventBus is in place)
3. Roulette
4. Poker with the persistent deck
5. Charm system, shop, envelope deals (**charms, the CURIOS shop and spin packages are in**; envelope deals to come)
6. Meta progression, stakes, saves, collection book
7. Polish: juice, audio, balance, 100+ charms

## Project layout

```
assets/models/     .glb models built by tools/blender/build_assets.py
assets/textures/   pixel textures from tools/textures/*.py
assets/fonts/      Debtor and Debtor Bold, 5x7 pixel fonts from tools/font/make_font.py
data/              .tres content: symbols, patterns, charms, slot config, run config
scripts/autoload/  EventBus, RNG (seeded streams), GameState, SaveManager, AudioManager
scripts/core/      render pipeline, room and props, free-look camera, materials, tappable objects, coins
scripts/charms/    CharmSystem (effects), charm models, the charm shelves
scripts/games/     GameMachine interface, PlayContext scoring, slots, the CURIOS shop
scripts/house/     The House and its CRT
scripts/ui/        HUD, menus, theme
shaders/           PS1 surface, CRT screen, post-process
scenes/tests/      headless smoke test (CI), balance sim and a screenshot tour (dev)
```

Content is data: add a symbol or pattern by adding a `.tres` and listing it in `data/slots/slot_config.tres`; add a charm in `tools/data/charm_table.py` (then rerun the data, art and model tools) or by hand in `data/charms/`; rebalance the economy in `data/run_config.tres`.

## The look

- The 3D room renders into a low-res viewport and is upscaled nearest-neighbour. Settings → **PIXELS** picks **CRISP** (about 540 lines, the default), **CLASSIC** (360) or **CHUNKY** (240).
- The UI is drawn at 960x540 and scaled by whole numbers, with a bold pixel font (`debtor_bold.ttf`), so text stays sharp on any phone. Machine screens and boards render at twice their old resolution.
- `shaders/ps1.gdshader`: vertex snapping, affine texture warping, nearest sampling with nearest mipmaps (no far-away moire), per-vertex lighting, ambient occlusion baked into vertex colours.
- The camera only moves when you drag or tap, so vertex snapping doesn't make the room crawl while you play. Vertex wobble (Settings) snaps to a 300-line grid whatever the pixel mode.
- `shaders/post_retro.gdshader`: reduced colour with mixed Bayer and noise dithering (a film-grain look), vignette, optional scanlines, flash/fade hooks.
- Every sound is synthesised in `scripts/audio/synth.gd` at 22,050 Hz and played through a lo-fi distortion + small-room reverb bus.

## Regenerating assets (optional; outputs are committed)

```
pip install bpy numpy pillow fonttools
python3 tools/font/make_font.py
python3 tools/textures/make_textures.py
python3 tools/textures/make_symbols.py
python3 tools/textures/make_charms.py    # charm atlas (before the models: Blender extrudes it)
python3 tools/blender/build_assets.py   # models + AO bake (Blender as a Python module)
python3 tools/data/make_data.py         # overwrites the .tres data (symbols, patterns, charms, economy)
```

## Tests

```
godot --headless --path . --import
godot --headless --path . --fixed-fps 60 res://scenes/tests/smoke.tscn
```

The smoke test checks the slot rules, the economy, spin packages, every kind of charm effect, the shop, save/load (including that resumed runs don't replay spins) and a scripted session that taps through the reels, a charm, the shop and The House. It runs on every CI build.

```
godot --headless --path . res://scenes/tests/balance_sim.tscn -- runs=300
```
