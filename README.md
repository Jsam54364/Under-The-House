# Under The House

A lo-fi PS1-horror roguelike gambling game for Android, built in Godot 4.7 (GDScript, Compatibility renderer, landscape).

You're locked in a damp back room under a dead casino. Four battered cabinets circle a stool: a slot machine, a blackjack table run by a wooden automaton, a roulette wheel and a draw-poker cabinet. A grinning coin-op register, **The House**, holds your debt. Bank enough before each deadline or the lights go out.

No real money, no ads, no in-app purchases. All names, characters and art are original.

## Get the APK

Every push to `main` builds a debug APK with GitHub Actions:

- **Phone:** open the repo's **Releases** page, tap **Latest APK**, then tap `under-the-house.apk` to install (allow installs from your browser). New builds install over old ones and keep your saves.
- Or download the `under-the-house-apk` artifact from the latest run on the **Actions** tab.

## How to play (Stage 1)

Everything is played by touching things in the room. The only on-screen button is the menu button in the corner. Black boxes show your coins (top left) and tickets (top right); whatever you tap is named in the box at the bottom, and The House's lines appear at the top.

- **Look around:** swipe left/right, or tap another machine to walk over to it.
- **Slots:** hit the big red **SPIN** button, the **lever**, or swipe down to pull. The yellow deck buttons set the bet: **−BET**, **+BET** and **MAX**. Tap either side **board** to read it up close; tap again to step back. Tap the coin tray to hear what's in your hand.
- **The House:** the big buttons under its jaw: **DEPOSIT** banks all your coins, **½ HALF** banks half, **PAY** pays the deadline early. Turn the **END ROUND** crank on its right to end the round (crank twice if you still have plays). Its forehead CRT shows the debt, the bank, coins in hand and tickets, and plays the round summary.
- **Props:** try the door, the payphone, the TV and the clock.
- Each round gives you **7 plays**. A slot pull costs one play plus your bet.
- Coins **in hand** are what you bet with. Only **banked** coins count toward the debt, and they earn **10% interest** each round. Start a round broke and The House lends you 3¢, adding double that to your debt.
- A deadline is **3 rounds**. Miss it and The House collects. Clear deadline 10 to choose **escape** or **endless**.

### Slots: DEAD MAN'S REELS

5x3 reels, weighted symbols. A line pays `symbol value x pattern multiplier x bet`. The two boards beside the machine show the live numbers (charms and the shop will change them in Stage 5).

| Symbol | Pays | Chance | Rarity |
|---|---|---|---|
| Lemon | 1 | 19% | Common |
| Cherry | 2 | 19% | Common |
| Bell | 2 | 14% | Uncommon |
| Horseshoe | 3 | 14% | Uncommon |
| Diamond | 4 | 11% | Rare |
| Key | 5 | 11% | Rare |
| Seven | 7 | 6.7% | Legendary |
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

Three Eyes anywhere void the spin. A bigger shape hides the smaller ones inside it (a full row isn't also paid as 4s and 3s). Run modifiers (`GameState.slot_mods`) can raise symbol values, change chances, add to pattern multipliers and add luck, which shifts weight from common symbols to rare ones and away from the Eye.

## Build stages

1. **Room, retro render pipeline, camera stations, slot machine, debt/deadline/deposit loop, APK workflow** (this build)
2. Blackjack, unified scoring and the EventBus (scoring is already `payout = base x mult` through `PlayContext`; the EventBus is in place)
3. Roulette
4. Poker with the persistent deck
5. Charm system (first 40), shop, envelope deals
6. Meta progression, stakes, saves, collection book
7. Polish: juice, audio, balance, 100+ charms

## Project layout

```
assets/models/     .glb models built by tools/blender/build_assets.py
assets/textures/   pixel textures from tools/textures/*.py
assets/fonts/      Debtor and Debtor Bold, 5x7 pixel fonts from tools/font/make_font.py
data/              .tres content: symbols, patterns, slot config, run config
scripts/autoload/  EventBus, RNG (seeded streams), GameState, SaveManager, AudioManager
scripts/core/      render pipeline, room and props, station camera, materials, tappable objects, coins
scripts/games/     GameMachine interface, PlayContext scoring, slots
scripts/house/     The House and its CRT
scripts/ui/        HUD, menus, theme
shaders/           PS1 surface, CRT screen, post-process
scenes/tests/      headless smoke test (CI) and a screenshot tour (dev)
```

Content is data: add a symbol or pattern by adding a `.tres` and listing it in `data/slots/slot_config.tres`; rebalance the economy in `data/run_config.tres`.

## The look

- The 3D room renders into a low-res viewport and is upscaled nearest-neighbour. Settings → **PIXELS** picks **CRISP** (about 540 lines, the default), **CLASSIC** (360) or **CHUNKY** (240).
- The UI is drawn at 960x540 and scaled by whole numbers, with a bold pixel font (`debtor_bold.ttf`), so text stays sharp on any phone. Machine screens and boards render at twice their old resolution.
- `shaders/ps1.gdshader`: vertex snapping, affine texture warping, nearest sampling with nearest mipmaps (no far-away moire), per-vertex lighting, ambient occlusion baked into vertex colours.
- The camera holds perfectly still between moves, so vertex snapping doesn't make the room crawl. Vertex wobble (Settings) snaps to a 300-line grid whatever the pixel mode.
- `shaders/post_retro.gdshader`: reduced colour with mixed Bayer and noise dithering (a film-grain look), vignette, optional scanlines, flash/fade hooks.
- Every sound is synthesised in `scripts/audio/synth.gd` at 22,050 Hz and played through a lo-fi distortion + small-room reverb bus.

## Regenerating assets (optional; outputs are committed)

```
pip install bpy numpy pillow fonttools
python3 tools/font/make_font.py
python3 tools/textures/make_textures.py
python3 tools/textures/make_symbols.py
python3 tools/blender/build_assets.py   # models + AO bake (Blender as a Python module)
python3 tools/data/make_data.py         # overwrites the starter .tres data
```

## Tests

```
godot --headless --path . --import
godot --headless --path . --fixed-fps 60 res://scenes/tests/smoke.tscn
```

The smoke test checks the slot rules, the economy, save/load and a scripted slot session, and runs on every CI build.
