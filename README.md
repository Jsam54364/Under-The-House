# Under The House

A lo-fi PS1-horror roguelike gambling game for Android, built in Godot 4.7 (GDScript, Compatibility renderer, landscape).

You're locked in a damp back room under a dead casino. Four battered cabinets circle a stool: a slot machine, a blackjack table run by a wooden automaton, a roulette wheel and a draw-poker cabinet. A grinning coin-op register, **The House**, holds your debt. Bank enough before each deadline or the lights go out.

No real money, no ads, no in-app purchases. All names, characters and art are original.

## Get the APK

Every push to `main` builds a debug APK with GitHub Actions:

- **Phone:** open the repo's **Releases** page, tap **Latest APK**, then tap `under-the-house.apk` to install (allow installs from your browser). New builds install over old ones and keep your saves.
- Or download the `under-the-house-apk` artifact from the latest run on the **Actions** tab.

## How to play (Stage 1)

- **Swipe left/right** (or the ◀ ▶ buttons) to turn between stations. **Swipe down** at the slots to pull the lever.
- Each round gives you **7 plays**. A slot pull costs one play plus your bet.
- Coins **in hand** are what you bet with. Only coins **banked** at The House count toward the debt, and banked coins earn **10% interest** each round.
- A deadline is **3 rounds**. Pay early at The House for bonus tickets, or end the last round with enough banked. Miss it and The House collects.
- Clear deadline 10 to choose: **escape**, or **endless** mode where the debt keeps multiplying.

### Slots: DEAD MAN'S REELS

5x3 reels, weighted symbols. A line pays `symbol value x pattern multiplier x bet`.

| Symbol | Value | | Pattern | Multiplier |
|---|---|---|---|---|
| Lemon | 1 | | 3 in a row | x1 |
| Cherry | 2 | | 4 in a row | x2 |
| Bell | 2 | | Full row | x4 |
| Horseshoe | 3 | | Column, diagonal | x1.5 |
| Diamond | 5 | | Zig / zag (V shapes) | x5 |
| Seven | 8 | | Full-grid jackpot | x10 |
| The Eye | cursed | | | |

Three Eyes anywhere void the spin. A bigger shape hides the smaller ones inside it (a full row isn't also paid as 4s and 3s).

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
assets/fonts/      Debtor, a 5x7 pixel font from tools/font/make_font.py
data/              .tres content: symbols, patterns, slot config, run config
scripts/autoload/  EventBus, RNG (seeded streams), GameState, SaveManager, AudioManager
scripts/core/      render pipeline, room, station camera, materials, coin physics
scripts/games/     GameMachine interface, PlayContext scoring, slots
scripts/house/     The House and its CRT
scripts/ui/        HUD, menus, theme
shaders/           PS1 surface, CRT screen, post-process
scenes/tests/      headless smoke test (CI) and a screenshot tour (dev)
```

Content is data: add a symbol or pattern by adding a `.tres` and listing it in `data/slots/slot_config.tres`; rebalance the economy in `data/run_config.tres`.

## The look

- The 3D room renders into a low-res viewport (about 426x240, picked per device so each low-res pixel is a whole block of screen pixels) and is upscaled nearest-neighbour.
- `shaders/ps1.gdshader`: vertex snapping, affine texture warping, nearest sampling, per-vertex lighting, ambient occlusion baked into vertex colours.
- `shaders/post_retro.gdshader`: 15-bit colour with 4x4 Bayer dithering, vignette, optional scanlines, flash/fade hooks.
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
