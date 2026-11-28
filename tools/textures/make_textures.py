"""Procedural pixel textures for Under The House.

Every material is a value field (tileable noise, shapes, masks) mapped through a short colour
ramp with 4x4 Bayer dithering, which gives the crunchy PS1 look. All output goes to
assets/textures/*.png at its final pixel size (no filtering is ever applied in game).

Run:  python3 tools/textures/make_textures.py
"""
import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "assets", "textures")
FONT = os.path.join(ROOT, "assets", "fonts", "debtor.ttf")

BAYER4 = np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]], dtype=float) / 16.0


# ---------------------------------------------------------------- noise helpers

def _interp(r, w, h, cx, cy, ox=0.0, oy=0.0):
    xs = (np.arange(w) + ox) * cx / w
    ys = (np.arange(h) + oy) * cy / h
    x0 = np.floor(xs).astype(int)
    y0 = np.floor(ys).astype(int)
    fx = xs - x0
    fy = ys - y0
    fx = fx * fx * (3 - 2 * fx)
    fy = fy * fy * (3 - 2 * fy)
    x0 %= cx
    y0 %= cy
    x1 = (x0 + 1) % cx
    y1 = (y0 + 1) % cy
    a = r[np.ix_(y0, x0)]
    b = r[np.ix_(y0, x1)]
    c = r[np.ix_(y1, x0)]
    d = r[np.ix_(y1, x1)]
    fx = fx[None, :]
    fy = fy[:, None]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def noise(w, h, cx, cy, seed):
    """Tileable value noise in [0,1]; cx/cy are lattice cells across the texture."""
    r = np.random.default_rng(seed).random((cy, cx))
    return _interp(r, w, h, cx, cy)


def fbm(w, h, cx, cy, seed, octaves=4, gain=0.5):
    total = np.zeros((h, w))
    amp = 1.0
    norm = 0.0
    for o in range(octaves):
        total += amp * noise(w, h, cx * 2 ** o, cy * 2 ** o, seed + o * 101)
        norm += amp
        amp *= gain
    return total / norm


def stretch(v, lo=None, hi=None):
    lo = v.min() if lo is None else lo
    hi = v.max() if hi is None else hi
    return np.clip((v - lo) / max(hi - lo, 1e-6), 0, 1)


def white(w, h, seed):
    return np.random.default_rng(seed).random((h, w))


def bayer(w, h):
    return np.tile(BAYER4, (h // 4 + 1, w // 4 + 1))[:h, :w]


def ramp(v, colors, dither=1.0):
    """Map a [0,1] field through a colour ramp with ordered dithering."""
    h, w = v.shape
    n = len(colors)
    t = bayer(w, h)
    idx = np.clip(np.floor(np.clip(v, 0, 1) * (n - 1) + (t - 0.5) * dither + 0.5), 0, n - 1).astype(int)
    return np.array(colors, dtype=float)[idx]


def mix(base, over, mask):
    m = mask[..., None].astype(float)
    return base * (1 - m) + over * m


def save(name, rgb, alpha=None):
    rgb = np.clip(rgb, 0, 255).astype(np.uint8)
    if alpha is not None:
        a = np.clip(alpha * 255 if alpha.max() <= 1.0 else alpha, 0, 255).astype(np.uint8)
        img = Image.fromarray(np.dstack([rgb, a]), "RGBA")
    else:
        img = Image.fromarray(rgb, "RGB")
    img.save(os.path.join(OUT, name + ".png"))


def font(size=10):
    return ImageFont.truetype(FONT, size)


def text_mask(w, h, lines, size=10, spacing=2, y=None, x=None, align="center", bold=False):
    """Crisp 1-bit text mask blitted straight from the Debtor font's pixel grids
    (no font rasteriser, so no hinting surprises). size 10 = 1 px per font pixel."""
    import sys
    sys.path.insert(0, os.path.join(ROOT, "tools", "font"))
    from make_font import G
    px = max(1, size // 10)
    m = np.zeros((h, w), bool)
    line_h = 7 * px
    total = len(lines) * line_h + (len(lines) - 1) * spacing
    cy = (h - total) // 2 if y is None else y
    for line in lines:
        tw = len(line) * 6 * px - px
        cx = (w - tw) // 2 if x is None else x
        for i, ch in enumerate(line):
            rows = G.get(ch.upper(), G[" "])
            for r, row in enumerate(rows):
                for c, p in enumerate(row):
                    if p != "#":
                        continue
                    y0 = cy + r * px
                    x0 = cx + (i * 6 + c) * px
                    if 0 <= y0 < h and 0 <= x0 < w:
                        m[y0:y0 + px, x0:x0 + px + (1 if bold else 0)] = True
        cy += line_h + spacing
    return m


def dilate(mask, r=1):
    out = mask.copy()
    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            if dx == 0 and dy == 0:
                continue
            out |= np.roll(np.roll(mask, dy, 0), dx, 1)
    return out


def scratches(w, h, seed, count, length=(4, 14), horizontal_bias=0.0):
    rng = np.random.default_rng(seed)
    m = np.zeros((h, w), bool)
    for _ in range(count):
        x, y = rng.uniform(0, w), rng.uniform(0, h)
        ang = rng.uniform(0, math.pi)
        if horizontal_bias:
            ang = ang * (1 - horizontal_bias)
        ln = rng.integers(*length)
        for i in range(ln):
            m[int(y + math.sin(ang) * i) % h, int(x + math.cos(ang) * i) % w] = True
    return m


def cracks(w, h, seed, count, steps=(8, 24)):
    rng = np.random.default_rng(seed)
    m = np.zeros((h, w), bool)
    for _ in range(count):
        x, y = rng.integers(0, w), rng.integers(0, h)
        ang = rng.uniform(0, 2 * math.pi)
        for _ in range(rng.integers(*steps)):
            m[y % h, x % w] = True
            ang += rng.normal(0, 0.6)
            x += int(round(math.cos(ang)))
            y += int(round(math.sin(ang)))
    return m


# ---------------------------------------------------------------- palettes

TILE_FLOOR = [(34, 34, 30), (50, 50, 44), (68, 68, 59), (88, 88, 76), (108, 108, 93), (126, 125, 108)]
GROUT = [(16, 15, 12), (27, 25, 21), (40, 37, 31)]
STAIN = [(30, 22, 14), (46, 33, 20), (64, 46, 27), (82, 60, 36)]
TILE_GREEN = [(26, 38, 32), (38, 55, 46), (52, 74, 62), (70, 94, 78), (90, 116, 96), (112, 138, 114)]
PLASTER = [(30, 29, 25), (45, 43, 37), (62, 59, 50), (80, 76, 64), (98, 93, 78)]
CONCRETE = [(26, 26, 25), (38, 38, 36), (52, 51, 48), (66, 65, 61), (80, 79, 74)]
STEEL = [(26, 30, 34), (38, 44, 50), (52, 60, 66), (68, 76, 82), (86, 94, 98)]
RUST = [(36, 18, 10), (60, 30, 14), (88, 46, 20), (116, 66, 28), (142, 88, 40)]
RED_PAINT = [(42, 10, 10), (68, 16, 14), (96, 24, 19), (124, 34, 26), (148, 50, 36)]
GREEN_PAINT = [(12, 30, 22), (18, 46, 32), (26, 62, 42), (36, 80, 54), (50, 98, 66)]
TEAL_PAINT = [(8, 28, 30), (12, 44, 46), (18, 62, 62), (28, 84, 80), (44, 106, 98)]
VELVET = [(22, 4, 8), (38, 8, 14), (58, 12, 22), (80, 20, 32), (104, 32, 44)]
BLACK_PAINT = [(14, 13, 13), (22, 21, 20), (32, 30, 28), (44, 41, 38), (58, 54, 49)]
CHROME = [(46, 48, 52), (72, 75, 80), (102, 106, 110), (134, 138, 140), (166, 168, 168), (196, 196, 192)]
BRASS = [(36, 25, 9), (62, 44, 16), (94, 70, 27), (128, 98, 40), (162, 128, 58), (192, 160, 86)]
VERDIGRIS = [(28, 52, 44), (44, 78, 64), (66, 106, 86)]
WOOD_DARK = [(26, 14, 9), (40, 22, 12), (56, 32, 17), (74, 44, 24), (94, 58, 32)]
WOOD_LIGHT = [(56, 34, 17), (84, 54, 28), (112, 76, 40), (138, 98, 54), (162, 120, 70)]
FELT = [(8, 24, 15), (12, 34, 21), (17, 46, 28), (23, 58, 35), (30, 70, 42)]
LEATHER = [(26, 9, 8), (40, 14, 12), (56, 21, 17), (74, 30, 24)]
VINYL = [(48, 10, 12), (74, 16, 18), (102, 26, 26), (130, 40, 36)]
CARDBOARD = [(70, 52, 30), (96, 72, 42), (122, 94, 56), (146, 116, 72)]
IVORY = [(98, 90, 70), (130, 122, 98), (162, 154, 126), (190, 182, 152), (214, 206, 176)]


# ---------------------------------------------------------------- materials

def tile_floor():
    w = h = 64
    T = 32
    y, x = np.mgrid[0:h, 0:w]
    grout = ((x % T) < 2) | ((y % T) < 2)
    tile_id = (y // T) * 2 + (x // T)
    rng = np.random.default_rng(3)
    tint = rng.uniform(-0.12, 0.1, 4)[tile_id]
    v = 0.62 + tint + (fbm(w, h, 4, 4, 11) - 0.5) * 0.55 + (white(w, h, 12) - 0.5) * 0.12
    # Bevel: light top-left lip, dark bottom-right lip on each tile.
    v += np.where(((x % T) == 2) | ((y % T) == 2), 0.12, 0)
    v -= np.where(((x % T) == T - 1) | ((y % T) == T - 1), 0.14, 0)
    rgb = ramp(stretch(v, 0.1, 1.0), TILE_FLOOR)
    g = ramp(stretch(fbm(w, h, 8, 8, 13), 0.2, 0.8), GROUT)
    rgb = mix(rgb, g, grout)
    stain_f = fbm(w, h, 5, 5, 14, 5)
    stain = stain_f > 0.63
    rgb = mix(rgb, ramp(stretch(stain_f, 0.63, 0.8) * 0.8 + white(w, h, 15) * 0.2, STAIN), stain & ~grout)
    c = cracks(w, h, 16, 3, (10, 26)) & ~grout
    rgb = mix(rgb, np.array(GROUT[0], float)[None, None, :].repeat(h, 0).repeat(w, 1), c)
    # Darker grime pooled in the grout near stains.
    rgb = mix(rgb, rgb * 0.7, (fbm(w, h, 6, 6, 17) > 0.6) & grout)
    save("tile_floor", rgb)


def tile_wall():
    w = h = 64
    T = 16
    y, x = np.mgrid[0:h, 0:w]
    grout = ((x % T) == 0) | ((y % T) == 0)
    rng = np.random.default_rng(21)
    tid = (y // T) * 4 + (x // T)
    tint = rng.uniform(-0.1, 0.08, 16)[tid]
    v = 0.66 + tint + (fbm(w, h, 4, 4, 22) - 0.5) * 0.3
    v += np.where(((x % T) == 1) | ((y % T) == 1), 0.14, 0)
    v -= np.where(((x % T) == T - 1) | ((y % T) == T - 1), 0.12, 0)
    # Glossy glint stripe across each tile.
    v += np.where(((x % T) + (y % T)) % T == 5, 0.1, 0)
    # Vertical grime drips.
    drip = stretch(noise(w, h, 16, 2, 23) * 0.7 + noise(w, h, 32, 4, 24) * 0.3)
    v -= np.clip(drip - 0.45, 0, 1) * 0.8
    rgb = ramp(stretch(v, 0.15, 1.0), TILE_GREEN)
    rgb = mix(rgb, ramp(fbm(w, h, 8, 8, 25), GROUT), grout)
    chips = (white(w, h, 26) > 0.985) & ~grout
    rgb = mix(rgb, np.full((h, w, 3), GROUT[1], float), chips)
    save("tile_wall", rgb)


def plaster():
    w = h = 64
    v = fbm(w, h, 4, 4, 31, 5) * 0.7 + white(w, h, 32) * 0.15
    streak = stretch(noise(w, h, 12, 1, 33) * 0.6 + noise(w, h, 24, 3, 34) * 0.4)
    v -= np.clip(streak - 0.5, 0, 1) * 0.9
    rgb = ramp(stretch(v, 0.05, 0.85), PLASTER)
    st = fbm(w, h, 3, 3, 35, 5)
    rgb = mix(rgb, ramp(stretch(st, 0.6, 0.85), STAIN), st > 0.6)
    c = cracks(w, h, 36, 4, (12, 30))
    rgb = mix(rgb, np.full((h, w, 3), PLASTER[0], float), c)
    save("plaster", rgb)


def concrete():
    w = h = 64
    v = fbm(w, h, 4, 4, 41, 5) * 0.75 + white(w, h, 42) * 0.25
    rgb = ramp(stretch(v, 0.15, 0.85), CONCRETE)
    pits = white(w, h, 43) > 0.97
    rgb = mix(rgb, np.full((h, w, 3), CONCRETE[0], float), pits)
    st = fbm(w, h, 2, 2, 44, 5)
    rgb = mix(rgb, ramp(stretch(st, 0.62, 0.8), STAIN), st > 0.62)
    # Formwork seams every 32 px.
    y, x = np.mgrid[0:h, 0:w]
    rgb = mix(rgb, rgb * 0.6, (x % 32) == 0)
    save("concrete", rgb)


def painted_metal(name, paint, seed, chip_amount=0.6, rust_amount=0.55, streaks=True):
    w = h = 64
    v = fbm(w, h, 4, 4, seed, 4) * 0.6 + 0.35
    if streaks:
        v -= np.clip(stretch(noise(w, h, 10, 1, seed + 1)) - 0.55, 0, 1) * 0.7
    rgb = ramp(stretch(v, 0.1, 1.0), paint)
    rustf = fbm(w, h, 3, 3, seed + 2, 5)
    rust_mask = rustf > (1.0 - rust_amount * 0.55)
    rust_rgb = ramp(stretch(rustf * 0.7 + white(w, h, seed + 3) * 0.3, 0.3, 0.9), RUST)
    # Paint chips: bright bare-metal rim around rust.
    edge = dilate(rust_mask, 1) & ~rust_mask
    rgb = mix(rgb, np.full((h, w, 3), STEEL[3], float), edge & (white(w, h, seed + 4) < chip_amount))
    rgb = mix(rgb, rust_rgb, rust_mask)
    sc = scratches(w, h, seed + 5, 10)
    rgb = mix(rgb, np.full((h, w, 3), paint[-1], float) * 1.1, sc & ~rust_mask)
    save(name, rgb)


def chrome():
    w = h = 32
    y, x = np.mgrid[0:h, 0:w]
    v = 0.55 + 0.35 * np.sin(x / w * math.pi * 2) + (noise(w, h, 2, 8, 51) - 0.5) * 0.5
    rgb = ramp(stretch(v, 0.0, 1.0), CHROME)
    pits = fbm(w, h, 4, 4, 52) > 0.66
    rgb = mix(rgb, ramp(white(w, h, 53), RUST[1:4]), pits)
    save("chrome", rgb)


def brass():
    w = h = 64
    y, x = np.mgrid[0:h, 0:w]
    v = 0.55 + (fbm(w, h, 4, 4, 61) - 0.5) * 0.7
    # Art-deco engraving: chevrons + border lines.
    chev = ((x + np.abs((y % 16) - 8)) % 16) == 0
    border = ((y % 32) == 1) | ((y % 32) == 3)
    v -= np.where(chev | border, 0.35, 0)
    v += np.where(np.roll(chev | border, 1, 0), 0.15, 0)
    rgb = ramp(stretch(v, 0.0, 1.0), BRASS)
    vf = fbm(w, h, 3, 3, 62, 5)
    rgb = mix(rgb, ramp(stretch(vf, 0.74, 0.85), VERDIGRIS), (vf > 0.74) & (fbm(w, h, 8, 8, 64) > 0.45))
    grime = fbm(w, h, 6, 6, 63) > 0.62
    rgb = mix(rgb, rgb * 0.55, grime)
    save("brass", rgb)


def wood(name, colors, seed, planks=4, knots=2):
    w = h = 64
    y, x = np.mgrid[0:h, 0:w]
    warp = fbm(w, h, 2, 4, seed, 3) * 8
    grain = np.sin((x + warp) * 1.4) * 0.5 + 0.5
    v = 0.45 + grain * 0.25 + (noise(w, h, 4, 16, seed + 1) - 0.5) * 0.4
    pw = w // planks
    pid = x // pw
    v += np.random.default_rng(seed + 2).uniform(-0.12, 0.12, planks)[pid]
    gap = (x % pw) == 0
    v = np.where(gap, 0.0, v)
    rng = np.random.default_rng(seed + 3)
    for _ in range(knots):
        kx, ky = rng.integers(0, w), rng.integers(0, h)
        d = np.sqrt(((x - kx + w // 2) % w - w // 2) ** 2 * 1.0 + (((y - ky + h // 2) % h - h // 2) * 0.5) ** 2)
        v -= np.clip(1.6 - d * 0.6, 0, 1) * 0.5
    rgb = ramp(stretch(v, 0.0, 1.0), colors)
    holes = white(w, h, seed + 4) > 0.993
    rgb = mix(rgb, np.full((h, w, 3), colors[0], float) * 0.5, holes)
    save(name, rgb)


def felt():
    w = h = 64
    v = fbm(w, h, 4, 4, 71, 4) * 0.5 + white(w, h, 72) * 0.35
    wear = fbm(w, h, 2, 2, 73, 4)
    v += np.clip(wear - 0.55, 0, 1) * 1.2
    rgb = ramp(stretch(v, 0.1, 0.95), FELT)
    burns = (fbm(w, h, 8, 8, 74) > 0.72)
    rgb = mix(rgb, np.full((h, w, 3), (8, 8, 6), float), burns)
    save("felt_green", rgb)


def velvet():
    w = h = 32
    v = fbm(w, h, 4, 4, 81, 3) * 0.45 + white(w, h, 82) * 0.4
    y, x = np.mgrid[0:h, 0:w]
    v += 0.12 * np.sin(x * 0.9 + y * 0.2)  # crushed nap
    save("velvet", ramp(stretch(v, 0.1, 0.95), VELVET))


def price_card():
    """Little black price plate the shop's Label3D numbers sit on."""
    w, h = 32, 16
    v = 0.3 + (white(w, h, 91) - 0.5) * 0.15
    y, x = np.mgrid[0:h, 0:w]
    rgb = ramp(stretch(v, 0.0, 1.0), [(10, 10, 12), (18, 18, 22), (26, 26, 30)])
    edge = (x == 0) | (x == w - 1) | (y == 0) | (y == h - 1)
    rgb = mix(rgb, np.full((h, w, 3), (150, 120, 60), float), edge)
    save("price_card", rgb)


def leather(name, colors, seed):
    w = h = 32
    v = fbm(w, h, 4, 4, seed, 4) * 0.6 + white(w, h, seed + 1) * 0.3
    cr = cracks(w, h, seed + 2, 6, (4, 12))
    v = np.where(cr, 0.05, v)
    y, x = np.mgrid[0:h, 0:w]
    stitch = ((y % 16) == 2) & ((x % 3) != 0)
    rgb = ramp(stretch(v, 0.1, 0.9), colors)
    rgb = mix(rgb, np.full((h, w, 3), (150, 130, 100), float), stitch)
    save(name, rgb)


def plastic(name, base, seed):
    w = h = 16
    v = 0.55 + (noise(w, h, 2, 2, seed) - 0.5) * 0.4 + (white(w, h, seed + 1) - 0.5) * 0.15
    y, x = np.mgrid[0:h, 0:w]
    v += np.where((x + y) < 6, 0.25, 0)
    b = np.array(base, float)
    colors = [tuple(b * f) for f in (0.35, 0.55, 0.78, 1.0, 1.2)]
    save(name, ramp(stretch(v, 0.1, 1.0), colors))


def door():
    w, h = 64, 128
    y, x = np.mgrid[0:h, 0:w]
    v = fbm(w, h, 4, 8, 81, 4) * 0.6 + 0.35
    frame = (x < 3) | (x > w - 4) | (y < 3) | (y > h - 4)
    panel = ((y == 60) | (y == 61)) & ~frame
    v = np.where(frame, v + 0.15, v)
    v = np.where(panel, 0.1, v)
    rivet = ((((x - 6) % 12) == 0) & ((y < 8) | (y > h - 9) | ((y > 56) & (y < 66))) & ((y % 3) == 1)) | \
            ((((y - 6) % 12) == 0) & ((x < 6) | (x > w - 7)) & (x % 3 == 1))
    rgb = ramp(stretch(v, 0.1, 1.0), STEEL)
    rustf = fbm(w, h, 3, 6, 82, 5)
    # Rust runs downward under rivets.
    run = np.zeros((h, w), bool)
    ry, rx = np.nonzero(rivet)
    rng = np.random.default_rng(83)
    for yy, xx in zip(ry, rx):
        if rng.random() < 0.5:
            run[yy:yy + rng.integers(3, 14), xx] = True
    rust_mask = (rustf > 0.64) | run
    rgb = mix(rgb, ramp(stretch(rustf * 0.6 + white(w, h, 84) * 0.4, 0.2, 0.9), RUST), rust_mask)
    rgb = mix(rgb, np.full((h, w, 3), STEEL[4], float), rivet)
    # Stencilled "07" and a scraped warning.
    tm = text_mask(w, h, ["07"], size=20, y=18)
    rgb = mix(rgb, np.full((h, w, 3), (150, 140, 110), float), tm & (white(w, h, 85) > 0.25))
    tm2 = text_mask(w, h, ["NO EXIT"], size=10, y=92)
    rgb = mix(rgb, np.full((h, w, 3), (120, 30, 22), float), tm2 & (white(w, h, 86) > 0.3))
    save("door_metal", rgb)


def grate():
    w = h = 32
    y, x = np.mgrid[0:h, 0:w]
    bars = ((x % 4) < 2) | ((y % 16) < 2) | (x < 2) | (y < 2) | (x > w - 3) | (y > h - 3)
    v = fbm(w, h, 4, 4, 91) * 0.6 + 0.3
    rgb = ramp(stretch(v), STEEL)
    rgb = mix(rgb, ramp(white(w, h, 92), RUST), (fbm(w, h, 4, 4, 93) > 0.55))
    rgb = mix(np.full((h, w, 3), (4, 4, 4), float), rgb, bars)
    save("grate", rgb)


def crate():
    w = h = 64
    y, x = np.mgrid[0:h, 0:w]
    warp = fbm(w, h, 4, 2, 101, 3) * 6
    grain = np.sin((y + warp) * 1.2) * 0.5 + 0.5
    v = 0.5 + grain * 0.2 + (noise(w, h, 16, 4, 102) - 0.5) * 0.35
    plank = (y % 16) == 0
    border = (x < 5) | (x > w - 6)
    v = np.where(plank, 0.05, v)
    v = np.where(border, v + 0.12, v)
    v = np.where(border & ((x == 5) | (x == w - 6)), 0.05, v)
    rgb = ramp(stretch(v, 0.0, 1.0), WOOD_LIGHT)
    nails = border & (((y - 8) % 16) == 0) & ((x == 2) | (x == w - 3))
    rgb = mix(rgb, np.full((h, w, 3), STEEL[1], float), nails)
    tm = text_mask(w, h, ["FRAGILE"], size=10, y=28)
    rgb = mix(rgb, np.full((h, w, 3), (60, 20, 14), float), tm & (white(w, h, 103) > 0.3))
    save("crate", rgb)


def cardboard():
    w = h = 32
    y, x = np.mgrid[0:h, 0:w]
    v = 0.55 + (noise(w, h, 2, 8, 111) - 0.5) * 0.4 + (white(w, h, 112) - 0.5) * 0.2
    v -= np.where((y % 8) == 0, 0.1, 0)
    rgb = ramp(stretch(v), CARDBOARD)
    wet = fbm(w, h, 2, 2, 113) > 0.6
    rgb = mix(rgb, rgb * 0.7, wet)
    save("cardboard", rgb)


def coin():
    w = h = 32
    y, x = np.mgrid[0:h, 0:w]
    cx = cy = 15.5
    r = np.sqrt((x - cx) ** 2 + (y - cy) ** 2)
    v = 0.6 + (noise(w, h, 4, 4, 121) - 0.5) * 0.3
    v -= np.where((r > 12.5) & (r < 13.8), 0.35, 0)
    v += np.where((r > 13.8), 0.15, 0)
    # Embossed "H" for The House.
    hm = text_mask(w, h, ["H"], size=20, y=9)
    v += np.where(hm, 0.3, 0)
    v -= np.where(np.roll(np.roll(hm, 1, 0), 1, 1) & ~hm, 0.3, 0)
    v += (x - y) * 0.006
    save("coin", ramp(stretch(v, 0.1, 1.0), BRASS))


def ivory():
    w = h = 32
    v = 0.6 + (noise(w, h, 2, 6, 131) - 0.5) * 0.4
    v -= cracks(w, h, 132, 3, (5, 14)) * 0.5
    rgb = ramp(stretch(v, 0.0, 1.0), IVORY)
    rgb = mix(rgb, ramp(white(w, h, 133), STAIN[1:]), fbm(w, h, 3, 3, 134) > 0.66)
    save("ivory", rgb)


def solid(name, color, size=4):
    save(name, np.full((size, size, 3), color, float))


def glass_dark():
    w = h = 32
    y, x = np.mgrid[0:h, 0:w]
    v = 0.25 + (x + y) / (w + h) * 0.25 + np.where(np.abs((x - y) - 6) < 2, 0.35, 0)
    save("glass_dark", ramp(stretch(v, 0, 1), [(6, 10, 9), (12, 18, 16), (22, 30, 27), (40, 52, 48), (70, 86, 80)]))


# ---------------------------------------------------------------- signs & marquees

def bulbs_border(w, h, inset=2, step=6):
    y, x = np.mgrid[0:h, 0:w]
    on_edge = ((x == inset) | (x == w - 1 - inset)) & ((y - inset) % step == 0) | \
              ((y == inset) | (y == h - 1 - inset)) & ((x - inset) % step == 0)
    return dilate(on_edge, 1) & ~(((x + y) % 2) == 1) | on_edge


def marquee(name, lines, bg, fg, bulb, size=20, h=48, w=160, seed=0):
    v = fbm(w, h, 8, 3, 141 + seed) * 0.6 + 0.2
    bgc = [tuple(np.array(bg) * f) for f in (0.4, 0.6, 0.8, 1.0)]
    rgb = ramp(stretch(v), bgc)
    y, x = np.mgrid[0:h, 0:w]
    # Sunburst rays behind the text.
    ang = np.arctan2(y - h / 2, (x - w / 2) * 0.4)
    rays = (np.floor((ang + math.pi) / (math.pi / 10)) % 2) == 0
    rgb = mix(rgb, np.array(bg, float)[None, None, :] * 1.25 * np.ones((h, w, 1)), rays & (white(w, h, 142) > 0.3))
    tm = text_mask(w, h, lines, size=size, spacing=4)
    shadow = np.roll(np.roll(tm, 1, 0), 1, 1) & ~tm
    outline = dilate(tm, 1) & ~tm
    rgb = mix(rgb, np.full((h, w, 3), (10, 6, 4), float), outline | shadow)
    hi = tm & np.roll(~tm, 1, 0)
    rgb = mix(rgb, np.full((h, w, 3), fg, float), tm)
    rgb = mix(rgb, np.minimum(np.array(fg, float) * 1.3 + 40, 255)[None, None, :] * np.ones((h, w, 1)), hi)
    bm = bulbs_border(w, h)
    rgb = mix(rgb, np.full((h, w, 3), bulb, float), bm)
    # Dead bulbs and a burnt corner.
    dead = bm & (fbm(w, h, 16, 4, 143 + seed) > 0.62)
    rgb = mix(rgb, np.full((h, w, 3), (40, 34, 26), float), dead)
    burn = fbm(w, h, 3, 2, 144 + seed) > 0.7
    rgb = mix(rgb, rgb * 0.35, burn)
    save(name, rgb)


def cardboard_sign(name, lines):
    w, h = 64, 32
    v = 0.6 + (noise(w, h, 3, 8, 151) - 0.5) * 0.35 + (white(w, h, 152) - 0.5) * 0.2
    rgb = ramp(stretch(v), CARDBOARD)
    tm = text_mask(w, h, lines, size=10, spacing=3, bold=True)
    # Hand-lettered wobble: shift alternate rows by a pixel.
    wob = tm
    rgb = mix(rgb, np.full((h, w, 3), (20, 14, 10), float), wob & (white(w, h, 153) > 0.06))
    y, x = np.mgrid[0:h, 0:w]
    torn = (y < 2) & (white(w, h, 154) > 0.5) | (x > w - 3) & (white(w, h, 155) > 0.6)
    a = np.where(torn, 0.0, 1.0)
    save(name, rgb, a)


def brass_plate(name, text):
    w, h = 64, 16
    v = 0.55 + (fbm(w, h, 8, 2, 161) - 0.5) * 0.5
    tm = text_mask(w, h, [text], size=10)
    v += np.where(tm, 0.35, 0)
    v -= np.where(np.roll(np.roll(tm, 1, 0), 1, 1) & ~tm, 0.35, 0)
    y, x = np.mgrid[0:h, 0:w]
    v -= np.where((x < 1) | (x > w - 2) | (y < 1) | (y > h - 2), 0.3, 0)
    screws = ((x == 3) | (x == w - 4)) & (y == h // 2)
    v = np.where(screws, 0.1, v)
    save(name, ramp(stretch(v, 0.1, 1.0), BRASS))


def poster():
    w, h = 48, 64
    y, x = np.mgrid[0:h, 0:w]
    v = 0.5 + (fbm(w, h, 3, 4, 171) - 0.5) * 0.5
    paper = [(60, 46, 30), (88, 70, 46), (116, 94, 62), (140, 116, 80)]
    rgb = ramp(stretch(v), paper)
    # A faded wishbone emblem and lettering for the dead casino upstairs.
    cx, cy = w / 2, 26
    arm = (np.abs((x - cx) - (y - cy) * 0.6) < 1.6) | (np.abs((x - cx) + (y - cy) * 0.6) < 1.6)
    wish = arm & (y > 16) & (y < 34) | ((np.abs(x - cx) < 2) & (y >= 33) & (y < 40))
    rgb = mix(rgb, np.full((h, w, 3), (128, 40, 30), float), wish & (white(w, h, 172) > 0.25))
    t1 = text_mask(w, h, ["GOLDEN"], size=10, y=3)
    t2 = text_mask(w, h, ["WISHBONE"], size=10, y=44)
    t3 = text_mask(w, h, ["LUCK LIVES", "HERE"], size=10, y=54, spacing=1)
    ink = (60, 28, 20)
    rgb = mix(rgb, np.full((h, w, 3), ink, float), (t1 | t2) & (white(w, h, 173) > 0.2))
    rgb = mix(rgb, np.full((h, w, 3), (90, 60, 36), float), t3 & (white(w, h, 174) > 0.45))
    torn = (fbm(w, h, 6, 6, 175) > 0.6) & ((y > h - 14) | (x > w - 10))
    a = np.where(torn, 0.0, 1.0)
    save("poster_casino", rgb, a)


# ---------------------------------------------------------------- game surfaces

TINY = {  # 3x5 digits for felt layouts
    "0": ["###", "#.#", "#.#", "#.#", "###"], "1": [".#.", "##.", ".#.", ".#.", "###"],
    "2": ["###", "..#", "###", "#..", "###"], "3": ["###", "..#", ".##", "..#", "###"],
    "4": ["#.#", "#.#", "###", "..#", "..#"], "5": ["###", "#..", "###", "..#", "###"],
    "6": ["###", "#..", "###", "#.#", "###"], "7": ["###", "..#", ".#.", ".#.", ".#."],
    "8": ["###", "#.#", "###", "#.#", "###"], "9": ["###", "#.#", "###", "..#", "###"],
}
REDS = {1, 3, 5, 7, 9, 12, 14, 16, 18, 19, 21, 23, 25, 27, 30, 32, 34, 36}


def tiny_text(mask, s, x, y):
    for i, ch in enumerate(s):
        g = TINY[ch]
        for r, row in enumerate(g):
            for c, p in enumerate(row):
                if p == "#":
                    yy, xx = y + r, x + i * 4 + c
                    if 0 <= yy < mask.shape[0] and 0 <= xx < mask.shape[1]:
                        mask[yy, xx] = True


def roulette_layout():
    """Felt for the roulette table: 0 + 3x12 numbers, dozens and even-money bets."""
    w, h = 192, 80
    v = fbm(w, h, 8, 4, 181) * 0.5 + white(w, h, 182) * 0.3
    rgb = ramp(stretch(v, 0.1, 0.9), FELT)
    line = np.zeros((h, w), bool)
    red_cells = np.zeros((h, w), bool)
    black_cells = np.zeros((h, w), bool)
    digits = np.zeros((h, w), bool)
    x0, y0, cw, ch = 20, 6, 13, 14
    for col in range(12):
        for row in range(3):
            n = col * 3 + (3 - row)
            cx, cy = x0 + col * cw, y0 + row * ch
            line[cy, cx:cx + cw + 1] = True
            line[cy + ch, cx:cx + cw + 1] = True
            line[cy:cy + ch + 1, cx] = True
            line[cy:cy + ch + 1, cx + cw] = True
            s = str(n)
            tx = cx + (cw - (len(s) * 4 - 1)) // 2 + 1
            box = (red_cells if n in REDS else black_cells)
            box[cy + 3:cy + 11, tx - 2:tx + len(s) * 4 + 1] = True
            tiny_text(digits, s, tx, cy + 5)
    # Zero
    line[y0:y0 + 3 * ch + 1, x0 - 14] = True
    line[y0, x0 - 14:x0] = True
    line[y0 + 3 * ch, x0 - 14:x0] = True
    tiny_text(digits, "0", x0 - 9, y0 + 3 * ch // 2 - 2)
    # Columns "2:1"
    for row in range(3):
        cy = y0 + row * ch
        line[cy, x0 + 12 * cw:x0 + 12 * cw + 14] = True
        line[cy + ch, x0 + 12 * cw:x0 + 12 * cw + 14] = True
        line[cy:cy + ch + 1, x0 + 12 * cw + 14] = True
    # Dozens and outside bets rows
    yd = y0 + 3 * ch
    for i in range(3):
        cx = x0 + i * 4 * cw
        line[yd + 10, cx:cx + 4 * cw + 1] = True
        line[yd:yd + 20, cx] = True
    line[yd:yd + 20, x0 + 12 * cw] = True
    line[yd + 20, x0:x0 + 12 * cw + 1] = True
    for i in range(6):
        cx = x0 + i * 2 * cw
        line[yd + 10:yd + 20, cx] = True
        if i == 2:
            red_cells[yd + 12:yd + 18, cx + 8:cx + 18] = True
        if i == 3:
            black_cells[yd + 12:yd + 18, cx + 8:cx + 18] = True
    rgb = mix(rgb, np.full((h, w, 3), (120, 22, 18), float), red_cells)
    rgb = mix(rgb, np.full((h, w, 3), (14, 12, 12), float), black_cells)
    rgb = mix(rgb, np.full((h, w, 3), (196, 176, 120), float), line | digits)
    wear = fbm(w, h, 6, 3, 183) > 0.66
    rgb = mix(rgb, rgb * 0.7 + 12, wear)
    save("roulette_layout", rgb)


def roulette_wheel():
    w = h = 64
    y, x = np.mgrid[0:h, 0:w]
    dx, dy = x - 31.5, y - 31.5
    r = np.sqrt(dx * dx + dy * dy)
    a = (np.arctan2(dy, dx) + math.pi) / (2 * math.pi)
    pocket = np.floor(a * 37).astype(int)
    order = [0, 32, 15, 19, 4, 21, 2, 25, 17, 34, 6, 27, 13, 36, 11, 30, 8, 23, 10, 5, 24, 16, 33, 1, 20, 14,
             31, 9, 22, 18, 29, 7, 28, 12, 35, 3, 26]
    num = np.array(order)[pocket % 37]
    is_red = np.isin(num, list(REDS))
    rgb = np.zeros((h, w, 3))
    wood = ramp(stretch(np.sin(r * 1.3) * 0.5 + 0.5 + (white(w, h, 191) - 0.5) * 0.3), WOOD_DARK)
    rgb[:] = wood
    ring = (r > 19) & (r < 27)
    col = np.where(is_red[..., None], np.array([120, 20, 16]), np.array([16, 14, 14]))
    col = np.where((num == 0)[..., None], np.array([20, 90, 40]), col)
    rgb = np.where(ring[..., None], col, rgb)
    sep = ring & ((np.abs((a * 37) % 1 - 0.0) < 0.08))
    rgb = mix(rgb, np.full((h, w, 3), (190, 160, 90), float), sep)
    inner = (r > 9) & (r <= 19)
    rgb = np.where(inner[..., None], ramp(stretch(np.cos(a * 8 * 2 * math.pi) * 0.5 + 0.5), BRASS[1:5]), rgb)
    hub = r <= 9
    rgb = np.where(hub[..., None], ramp(stretch(9 - r, 0, 9), BRASS), rgb)
    rim = (r >= 27) & (r < 30)
    rgb = np.where(rim[..., None], ramp(stretch(r, 27, 30), CHROME[1:]), rgb)
    save("roulette_wheel", rgb)


def dealer_face():
    """Carved, painted face of Hollis the automaton dealer."""
    w = h = 32
    y, x = np.mgrid[0:h, 0:w]
    v = 0.55 + (noise(w, h, 2, 6, 201) - 0.5) * 0.35
    rgb = ramp(stretch(v), WOOD_LIGHT)
    cheeks = (((x - 8) ** 2 + (y - 19) ** 2) < 8) | (((x - 23) ** 2 + (y - 19) ** 2) < 8)
    rgb = mix(rgb, np.full((h, w, 3), (150, 70, 56), float), cheeks & (bayer(w, h) > 0.3))
    eye_white = (((x - 10) ** 2 / 9 + (y - 13) ** 2 / 4) < 1) | (((x - 21) ** 2 / 9 + (y - 13) ** 2 / 4) < 1)
    pupil = (((x - 10) ** 2 + (y - 13) ** 2) < 2) | (((x - 21) ** 2 + (y - 13) ** 2) < 2)
    rgb = mix(rgb, np.full((h, w, 3), (200, 192, 168), float), eye_white)
    rgb = mix(rgb, np.full((h, w, 3), (12, 10, 8), float), pupil | (eye_white & ~dilate(eye_white, 0) ))
    brow = ((y == 9) & (((x > 6) & (x < 14)) | ((x > 17) & (x < 25))))
    stache = (y >= 21) & (y <= 23) & (np.abs(x - 15.5) < 7 - (y - 21) * 1.5)
    mouth = (y == 26) & (np.abs(x - 15.5) < 6) | ((y == 25) & ((np.abs(x - 15.5) > 5) & (np.abs(x - 15.5) < 7)))
    teeth = (y == 27) & (np.abs(x - 15.5) < 5) & (x % 2 == 0)
    hinge = ((x == 9) | (x == 22)) & (y > 23)
    rgb = mix(rgb, np.full((h, w, 3), (30, 18, 10), float), brow | stache | mouth | hinge)
    rgb = mix(rgb, np.full((h, w, 3), (190, 180, 150), float), teeth)
    nose = (np.abs(x - 15.5) < 1.5) & (y > 14) & (y < 20)
    rgb = mix(rgb, rgb * 1.2, nose)
    save("dealer_face", rgb)


def crt_text(name, lines, fg, w=64, h=48, size=10):
    rgb = np.zeros((h, w, 3)) + np.array(fg, float) * 0.06
    tm = text_mask(w, h, lines, size=size, spacing=3)
    glow = dilate(tm, 1) & ~tm
    rgb = mix(rgb, np.array(fg, float)[None, None, :] * 0.35 * np.ones((h, w, 1)), glow)
    rgb = mix(rgb, np.full((h, w, 3), fg, float), tm)
    y, x = np.mgrid[0:h, 0:w]
    rgb = np.where(((y % 2) == 1)[..., None], rgb * 0.7, rgb)
    save(name, rgb)


def eye_red():
    """The House's eye: glowing red iris with a slit pupil; transparent outside the disc."""
    w = h = 16
    y, x = np.mgrid[0:h, 0:w]
    r = np.sqrt((x - 7.5) ** 2 + (y - 7.5) ** 2)
    v = np.clip(1.0 - r / 8.0, 0, 1) * 0.8 + 0.2
    rgb = ramp(v, [(90, 6, 4), (170, 20, 10), (240, 60, 24), (255, 150, 60), (255, 230, 150)], dither=0.8)
    slit = (np.abs(x - 7.5) < 1.0) & (np.abs(y - 7.5) < 5.5 - np.abs(x - 7.5))
    rgb = mix(rgb, np.full((h, w, 3), (10, 0, 0), float), slit)
    rgb = mix(rgb, np.full((h, w, 3), (255, 255, 220), float), (x == 5) & (y == 4))
    save("eye_red", rgb, np.where(r <= 7.9, 1.0, 0.0))


def sign_exit():
    w, h = 48, 16
    rgb = np.full((h, w, 3), (20, 6, 6), float)
    tm = text_mask(w, h, ["EXIT"], size=10)
    rgb = mix(rgb, np.full((h, w, 3), (150, 20, 16), float), tm)
    rgb = mix(rgb, np.full((h, w, 3), (40, 30, 28), float), (white(w, h, 191) > 0.9) & ~tm)
    save("sign_exit", rgb)


# ---------------------------------------------------------------- stage 1b: labels & set dressing

def label_button(name, symbol, base):
    """Top cap of a round deck button with a printed symbol."""
    w = h = 16
    y, x = np.mgrid[0:h, 0:w]
    r = np.sqrt((x - 7.5) ** 2 + (y - 7.5) ** 2)
    b = np.array(base, float)
    v = 0.6 - r / 20.0 + np.where((x + y) < 9, 0.2, 0)
    rgb = ramp(stretch(v, 0.1, 1.0), [tuple(b * f) for f in (0.45, 0.65, 0.85, 1.0, 1.2)], dither=0.6)
    ink = np.zeros((h, w), bool)
    if symbol == "-":
        ink[7:9, 3:13] = True
    elif symbol == "+":
        ink[7:9, 3:13] = True
        ink[3:13, 7:9] = True
    else:
        ink |= text_mask(w, h, ["MAX"], size=10, y=5) if False else np.zeros((h, w), bool)
        # "MAX" is too wide for 16px: draw a chunky up-arrow instead.
        for i in range(5):
            ink[3 + i, 7 - i:9 + i] = True
        ink[8:13, 6:10] = True
    rgb = mix(rgb, np.full((h, w, 3), (16, 10, 8), float), ink)
    save(name, rgb, np.where(r <= 8.2, 1.0, 0.0))


def key_cap(name, text):
    """Ivory register key with a printed label (The House's deck)."""
    w, h = 64, 24
    y, x = np.mgrid[0:h, 0:w]
    v = 0.62 + (noise(w, h, 2, 2, 401) - 0.5) * 0.2 - np.where((x < 2) | (y > h - 3), 0.3, 0) + np.where(y < 3, 0.15, 0)
    rgb = ramp(stretch(v, 0.1, 1.0), IVORY)
    tm = text_mask(w, h, [text], size=20)
    rgb = mix(rgb, ramp(white(w, h, 402), IVORY[:2]), (fbm(w, h, 4, 2, 403) > 0.7) & ~dilate(tm, 1))
    rgb = mix(rgb, np.full((h, w, 3), (24, 12, 8), float), tm)
    save(name, rgb)


def clock_face():
    w = h = 32
    y, x = np.mgrid[0:h, 0:w]
    r = np.sqrt((x - 15.5) ** 2 + (y - 15.5) ** 2)
    v = 0.65 + (noise(w, h, 3, 3, 411) - 0.5) * 0.25 - r / 60.0
    rgb = ramp(stretch(v, 0.2, 1.0), IVORY)
    a = np.arctan2(y - 15.5, x - 15.5)
    for k in range(12):
        ang = k * math.pi / 6
        for rr in np.arange(11.0, 14.0 if k % 3 else 14.5, 0.5):
            px, py = int(round(15.5 + math.cos(ang) * rr)), int(round(15.5 + math.sin(ang) * rr))
            rgb[py, px] = (20, 16, 12)
    rgb = mix(rgb, np.full((h, w, 3), (90, 70, 40), float), (r > 14.6) & (r <= 15.6))
    stain = fbm(w, h, 3, 3, 412) > 0.62
    rgb = mix(rgb, rgb * 0.75, stain)
    save("clock_face", rgb, np.where(r <= 15.6, 1.0, 0.0))


def cards():
    """Atlas of four 16x24 cards: back, A spade, 7 heart, K diamond."""
    w, h = 64, 24
    rgb = np.zeros((h, w, 3))
    yy, xx = np.mgrid[0:h, 0:16]
    back = np.full((h, 16, 3), (120, 20, 20), float)
    lattice = ((xx + yy) % 4 == 0) | ((xx - yy) % 4 == 0)
    back = mix(back, np.full((h, 16, 3), (170, 60, 50), float), lattice)
    border = (xx == 0) | (xx == 15) | (yy == 0) | (yy == 23) | (xx == 2) | (xx == 13) | (yy == 2) | (yy == 21)
    back = mix(back, np.full((h, 16, 3), (220, 210, 190), float), border)
    rgb[:, 0:16] = back
    faces = [("A", (14, 12, 12), [(7, 10), (8, 10), (6, 11), (7, 11), (8, 11), (9, 11), (7, 12), (8, 12), (7, 13), (8, 13)]),
             ("7", (180, 20, 20), [(5, 7), (10, 7), (5, 11), (10, 11), (5, 15), (10, 15), (7, 9)]),
             ("K", (180, 20, 20), [(7, 9), (6, 10), (8, 10), (7, 11), (6, 12), (8, 12), (7, 13)])]
    for i, (ch, col, pips) in enumerate(faces):
        x0 = 16 * (i + 1)
        face = np.full((h, 16, 3), (226, 220, 204), float)
        face = mix(face, np.full((h, 16, 3), (150, 140, 120), float), (xx == 0) | (xx == 15) | (yy == 0) | (yy == 23))
        tm = text_mask(16, h, [ch], size=10, x=2, y=2)
        face = mix(face, np.full((h, 16, 3), col, float), tm)
        for (px, py) in pips:
            face[py, px] = col
        face = mix(face, face * 0.8, fbm(16, h, 2, 3, 420 + i) > 0.62)
        rgb[:, x0:x0 + 16] = face
    save("cards", rgb)


def newspaper():
    w, h = 32, 40
    y, x = np.mgrid[0:h, 0:w]
    v = 0.6 + (noise(w, h, 3, 4, 431) - 0.5) * 0.3
    rgb = ramp(stretch(v), [(96, 92, 80), (124, 120, 104), (150, 146, 128), (172, 168, 150)])
    head = text_mask(w, h, ["CASINO"], size=10, y=2) | text_mask(w, h, ["CLOSES"], size=10, y=11)
    rgb = mix(rgb, np.full((h, w, 3), (24, 22, 20), float), head)
    lines = ((y > 21) & ((y % 3) == 0) & (x > 1) & (x < w - 2) & ((x < 15) | (x > 16)))
    rgb = mix(rgb, np.full((h, w, 3), (70, 68, 60), float), lines & (white(w, h, 432) > 0.25))
    rgb = mix(rgb, rgb * 0.7, fbm(w, h, 2, 3, 433) > 0.6)
    save("newspaper", rgb)


def cobweb():
    w = h = 32
    y, x = np.mgrid[0:h, 0:w]
    cx, cy = 16, 0
    r = np.sqrt((x - cx) ** 2 + (y - cy) ** 2)
    a = np.arctan2(y - cy, x - cx)
    spokes = np.zeros((h, w), bool)
    for k in range(7):
        ang = 0.25 + k * (math.pi - 0.5) / 6
        spokes |= np.abs(np.sin(a - ang)) * r < 0.6
    rings = (np.abs((r % 5.0) - 2.5) < 0.45) & (r < 30)
    web = (spokes | rings) & (r < 31) & (white(w, h, 441) > 0.15)
    rgb = np.full((h, w, 3), (190, 190, 180), float)
    save("cobweb", rgb, np.where(web, 1.0, 0.0))


def stain(name, color, seed, drips=True):
    w = h = 32
    y, x = np.mgrid[0:h, 0:w]
    f = fbm(w, h, 3, 3, seed, 5)
    r = np.sqrt((x - 15.5) ** 2 + (y - 12) ** 2) / 16.0
    m = f - r * 0.55 > 0.28
    if drips:
        rng = np.random.default_rng(seed)
        for _ in range(5):
            cx = rng.integers(8, 24)
            m[16:16 + rng.integers(4, 15), cx] = True
    rgb = ramp(stretch(f, 0.3, 0.8), [tuple(np.array(color) * k) for k in (0.6, 0.8, 1.0)])
    save(name, rgb, np.where(m, 1.0, 0.0))


def puddle():
    w = h = 32
    y, x = np.mgrid[0:h, 0:w]
    f = fbm(w, h, 3, 3, 451, 4)
    r = np.sqrt(((x - 15.5) / 15) ** 2 + ((y - 15.5) / 12) ** 2)
    m = (f - r * 0.6) > 0.05
    rgb = ramp(stretch(f, 0.3, 0.8), [(8, 10, 10), (14, 18, 18), (24, 30, 30), (60, 70, 70)])
    rgb = mix(rgb, np.full((h, w, 3), (110, 120, 115), float), (np.abs((x - y) - 4) < 1) & m & (r < 0.7))
    save("puddle", rgb, np.where(m, 1.0, 0.0))


def tally():
    w, h = 32, 16
    m = np.zeros((h, w), bool)
    rng = np.random.default_rng(461)
    x = 2
    for g in range(3):
        for k in range(4):
            top = 2 + rng.integers(0, 2)
            for yy in range(top, 13):
                m[yy, x + k * 2 + (1 if yy > 8 and rng.random() < 0.3 else 0)] = True
        for k in range(9):
            m[11 - k, x - 1 + k] = True
        x += 10
    rgb = np.full((h, w, 3), (170, 160, 140), float)
    save("scratch_tally", rgb, np.where(m, 1.0, 0.0))


def poster_missing():
    w, h = 32, 48
    y, x = np.mgrid[0:h, 0:w]
    v = 0.6 + (fbm(w, h, 3, 4, 471) - 0.5) * 0.4
    rgb = ramp(stretch(v), [(110, 104, 90), (140, 134, 116), (168, 162, 142), (190, 184, 162)])
    rgb = mix(rgb, np.full((h, w, 3), (20, 18, 16), float), text_mask(w, h, ["MISSING"], size=10, y=2))
    face = ((x - 15.5) ** 2 / 64 + (y - 22) ** 2 / 100) < 1
    edge = face & ~(((x - 15.5) ** 2 / 46 + (y - 22) ** 2 / 78) < 1)
    feats = ((y == 20) & ((x == 12) | (x == 19))) | ((y == 27) & (np.abs(x - 15.5) < 4))
    rgb = mix(rgb, np.full((h, w, 3), (40, 36, 32), float), edge | feats)
    rgb = mix(rgb, np.full((h, w, 3), (60, 54, 48), float), text_mask(w, h, ["SEEN", "HIM?"], size=10, y=33, spacing=1))
    torn = (fbm(w, h, 6, 6, 472) > 0.62) & ((y < 4) | (x < 3) | (y > h - 6))
    save("poster_missing", rgb, np.where(torn, 0.0, 1.0))


def glass(name, base, seed):
    w = h = 16
    y, x = np.mgrid[0:h, 0:w]
    v = 0.4 + np.where((x % 16) < 3, 0.5, 0) + (noise(w, h, 2, 4, seed) - 0.5) * 0.3
    b = np.array(base, float)
    save(name, ramp(stretch(v, 0.0, 1.0), [tuple(b * f) for f in (0.4, 0.7, 1.0, 1.6)], dither=0.7))


def paint_can():
    w = h = 16
    y, x = np.mgrid[0:h, 0:w]
    v = 0.6 + (noise(w, h, 2, 2, 481) - 0.5) * 0.3
    rgb = ramp(stretch(v), [(60, 62, 64), (90, 92, 96), (120, 122, 126)])
    label = (y > 4) & (y < 12)
    rgb = mix(rgb, np.full((h, w, 3), (150, 120, 30), float), label)
    rgb = mix(rgb, np.full((h, w, 3), (40, 30, 10), float), label & (y == 8) & (x % 3 != 0))
    drip = (fbm(w, h, 4, 2, 482) > 0.6) & (y < 6)
    rgb = mix(rgb, np.full((h, w, 3), (170, 140, 40), float), drip)
    save("paint_can", rgb)


def cloth():
    w = h = 32
    y, x = np.mgrid[0:h, 0:w]
    weave = ((x + y) % 4 < 2) * 0.12
    v = 0.45 + weave + (fbm(w, h, 4, 4, 491) - 0.5) * 0.5
    save("cloth", ramp(stretch(v), [(18, 16, 20), (30, 28, 34), (44, 40, 48), (58, 54, 62)]))


# ---------------------------------------------------------------- big buttons (CloverPit-style)

def big_button(name, base, icon, label, ink=(255, 240, 200), label_col=None):
    """64x64 square cap: bevelled colour, a big icon and a bold label."""
    w = h = 64
    y, x = np.mgrid[0:h, 0:w]
    b = np.array(base, float)
    v = 0.62 + (noise(w, h, 3, 3, sum(map(ord, name))) - 0.5) * 0.12
    v += np.where((x < 5) | (y < 5), 0.25, 0) - np.where((x > w - 6) | (y > h - 6), 0.3, 0)
    rgb = ramp(stretch(v, 0.1, 1.0), [tuple(np.clip(b * f, 0, 255)) for f in (0.45, 0.65, 0.85, 1.0, 1.25)], dither=0.5)
    m = np.zeros((h, w), bool)
    cx = 32
    if icon == "up":
        for i in range(14):
            m[8 + i, cx - i - 1:cx + i + 1] = True
        m[22:36, cx - 7:cx + 7] = True
    elif icon == "plus":
        m[13:33, cx - 4:cx + 4] = True
        m[19:27, cx - 10:cx + 10] = True
    elif icon == "minus":
        m[19:27, cx - 10:cx + 10] = True
    elif icon == "coin":
        r = np.sqrt((x - cx + 0.5) ** 2 + (y - 22.5) ** 2)
        m = (r < 13) & ~((r > 8) & (r < 10))
        m &= ~(text_mask(w, h, ["¢"], size=20, y=16) & (r < 8))
    elif icon == "half":
        m |= text_mask(w, h, ["1/2"], size=30, y=10)
    elif icon == "spin":
        r = np.sqrt((x - cx + 0.5) ** 2 + (y - 22.5) ** 2)
        a = np.arctan2(y - 22.5, x - cx + 0.5)
        m = (r > 7) & (r < 13) & (a > -2.6)
        for i in range(6):
            m[8 + i - 6 + 6, 20 + i:24 + i] |= True
    elif icon in ("full", "short"):
        # A row of reel windows: many for FULL, few for SHORT.
        n = 7 if icon == "full" else 3
        bw, gap = 5, 2
        total = n * bw + (n - 1) * gap
        x0 = cx - total // 2
        for i in range(n):
            m[12:32, x0 + i * (bw + gap):x0 + i * (bw + gap) + bw] = True
            m[14:30, x0 + i * (bw + gap) + 1:x0 + i * (bw + gap) + bw - 1] = False
            m[20:23, x0 + i * (bw + gap) + 1:x0 + i * (bw + gap) + bw - 1] = True
    elif icon == "ticket":
        tk = (x >= 14) & (x <= 49) & (y >= 12) & (y <= 33)
        notch = (np.sqrt((x - 14) ** 2 + (y - 22.5) ** 2) < 4) | (np.sqrt((x - 49) ** 2 + (y - 22.5) ** 2) < 4)
        perf = (x == 39) & (y % 3 == 0)
        m = tk & ~notch & ~perf
        m &= ~(text_mask(w, h, ["¤"], size=10, y=19, x=23) & tk)
    elif icon == "dice":
        for (ox, oy) in ((14, 10), (32, 16)):
            sq = (x >= ox) & (x < ox + 18) & (y >= oy) & (y < oy + 18)
            m |= sq
            for (px, py) in ((ox + 4, oy + 4), (ox + 13, oy + 13), (ox + 8, oy + 8)):
                m &= ~((x >= px) & (x < px + 2) & (y >= py) & (y < py + 2)) | ~sq
    elif icon == "max":
        for k in range(2):
            for i in range(8):
                m[10 + k * 9 + i, cx - i - 1:cx + i + 1] = True
        m[10:12] |= False
    shadow = np.roll(np.roll(m, 2, 0), 2, 1) & ~m
    rgb = mix(rgb, rgb * 0.45, shadow)
    rgb = mix(rgb, np.full((h, w, 3), ink, float), m)
    tm = text_mask(w, h, [label], size=20 if len(label) <= 4 else 10, y=44 if len(label) <= 4 else 47)
    tshadow = np.roll(np.roll(tm, 1, 0), 1, 1) & ~tm
    rgb = mix(rgb, rgb * 0.4, tshadow)
    rgb = mix(rgb, np.full((h, w, 3), label_col or ink, float), tm)
    grime = fbm(w, h, 4, 4, sum(map(ord, name))) > 0.74
    rgb = mix(rgb, rgb * 0.85, grime & ~m & ~tm)
    save(name, rgb)


def hazard():
    w = h = 32
    y, x = np.mgrid[0:h, 0:w]
    stripe = ((x + y) // 8) % 2 == 0
    rgb = np.where(stripe[..., None], np.array([220, 176, 30], float), np.array([22, 20, 18], float))
    rgb = mix(rgb, rgb * 0.7, fbm(w, h, 4, 4, 611) > 0.6)
    rgb = mix(rgb, ramp(white(w, h, 612), RUST[1:4]), fbm(w, h, 3, 3, 613) > 0.78)
    save("hazard", rgb)


def main():
    os.makedirs(OUT, exist_ok=True)
    eye_red()
    sign_exit()
    tile_floor()
    tile_wall()
    plaster()
    concrete()
    painted_metal("metal_rust", STEEL, 300, rust_amount=0.75)
    painted_metal("paint_red", RED_PAINT, 310, rust_amount=0.45)
    painted_metal("paint_green", GREEN_PAINT, 320, rust_amount=0.5)
    painted_metal("paint_black", BLACK_PAINT, 330, rust_amount=0.35, streaks=False)
    painted_metal("pipe", STEEL, 340, rust_amount=0.95)
    chrome()
    brass()
    wood("wood_dark", WOOD_DARK, 350)
    wood("wood_light", WOOD_LIGHT, 360, planks=2, knots=3)
    felt()
    leather("leather", LEATHER, 370)
    leather("vinyl_red", VINYL, 380)
    plastic("plastic_red", (160, 34, 28), 390)
    plastic("plastic_yellow", (190, 150, 40), 391)
    plastic("plastic_black", (40, 38, 36), 392)
    plastic("plastic_white", (180, 176, 164), 393)
    plastic("plastic_green", (40, 130, 70), 394)
    door()
    grate()
    crate()
    cardboard()
    coin()
    ivory()
    glass_dark()
    solid("white", (255, 255, 255))
    solid("black", (6, 6, 6))
    marquee("marquee_slots", ["DEAD MAN'S", "REELS"], (90, 14, 14), (255, 196, 64), (255, 236, 160), seed=1)
    marquee("marquee_blackjack", ["HOLLIS", "DEALS 21"], (16, 50, 30), (230, 220, 180), (255, 220, 140), seed=2)
    marquee("marquee_roulette", ["WHEEL OF", "RUIN"], (60, 12, 40), (255, 120, 90), (255, 200, 170), seed=3)
    marquee("marquee_poker", ["DRAW", "OR DIE"], (14, 30, 60), (120, 230, 140), (200, 255, 200), seed=4)
    cardboard_sign("sign_out_of_order", ["OUT OF", "ORDER"])
    cardboard_sign("sign_no_refunds", ["NO", "REFUNDS"])
    brass_plate("plate_house", "THE HOUSE")
    brass_plate("plate_end", "END ROUND")
    poster()
    roulette_layout()
    roulette_wheel()
    dealer_face()
    label_button("label_minus", "-", (200, 196, 184))
    label_button("label_plus", "+", (210, 170, 60))
    label_button("label_max", "^", (190, 50, 40))
    key_cap("key_all", "ALL")
    key_cap("key_half", "1/2")
    key_cap("key_pay", "PAY")
    clock_face()
    cards()
    newspaper()
    cobweb()
    stain("stain_wall", (40, 30, 18), 455)
    stain("stain_rust", (90, 42, 16), 456)
    puddle()
    tally()
    poster_missing()
    glass("glass_green", (30, 80, 40), 501)
    glass("glass_brown", (90, 50, 16), 502)
    paint_can()
    cloth()
    big_button("btn_spin", (190, 30, 24), "spin", "SPIN")
    big_button("btn_full", (200, 150, 30), "full", "FULL", ink=(30, 18, 8))
    big_button("btn_short", (210, 90, 20), "short", "SHORT", ink=(30, 18, 8))
    big_button("btn_buy", (200, 150, 30), "ticket", "BUY", ink=(30, 18, 8))
    big_button("btn_reroll", (30, 110, 120), "dice", "REROLL", ink=(240, 250, 230), label_col=(230, 255, 250))
    painted_metal("paint_teal", TEAL_PAINT, 350, rust_amount=0.5)
    velvet()
    price_card()
    marquee("marquee_shop", ["CURIOS", "& CHARMS"], (12, 56, 58), (255, 214, 110), (220, 255, 240), seed=5)
    big_button("btn_bet_up", (200, 150, 30), "plus", "BET", ink=(30, 18, 8))
    big_button("btn_bet_down", (200, 150, 30), "minus", "BET", ink=(30, 18, 8))
    big_button("btn_max", (210, 90, 20), "max", "MAX")
    big_button("btn_deposit", (190, 30, 24), "up", "DEPOSIT", ink=(255, 214, 40), label_col=(255, 240, 200))
    big_button("btn_half", (200, 150, 30), "half", "HALF", ink=(30, 18, 8))
    big_button("btn_pay", (40, 140, 60), "coin", "PAY", ink=(255, 230, 120), label_col=(240, 255, 230))
    hazard()
    crt_text("crt_poker_idle", ["DRAW", "OR DIE", "-SOON-"], (90, 255, 120))
    print("textures ->", OUT, len(os.listdir(OUT)), "files")


if __name__ == "__main__":
    main()
