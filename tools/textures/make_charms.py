"""Charm pixel art: one 32x32 cell per charm, packed 8 per row into
assets/textures/charms.png, in the order of tools/data/charm_table.py.

Most cells are cut-out sprites (alpha) that Blender extrudes into thin figurines. A few
are face or wrap textures for real low-poly shapes: medal faces (the symbol on a
token), die faces, and unrolled labels for the bottle and the jar.

Same recipe as the slot symbols: analytic shapes, supersampled then thresholded to
crisp pixels, shaded with a dithered ramp lit from the upper left, dark outline.
Transparent pixels get their neighbours' colour so mipmaps don't bleed black.

Run:  python3 tools/textures/make_charms.py
"""
import math
import os
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(ROOT, "tools", "data"))
import make_symbols as sym  # noqa: E402
from charm_table import CHARMS  # noqa: E402
from make_textures import text_mask  # noqa: E402

S = 32
SS = 4
COLS = 8
BAYER = sym.BAYER
OUTLINE = (14, 8, 10)

GOLD = sym.GOLD
IRON = sym.IRON
RED = sym.RED
GREEN = sym.GREEN
YELLOW = sym.YELLOW
CYAN = sym.CYAN
IRIS = sym.IRIS
BONE = [(92, 80, 60), (150, 134, 104), (200, 186, 150), (236, 226, 196), (255, 250, 232)]
WHITEFUR = [(96, 88, 80), (150, 142, 130), (200, 192, 180), (234, 230, 222), (255, 252, 246)]
BLACK = [(8, 8, 12), (20, 20, 28), (36, 36, 48), (62, 62, 80)]
CLOTH = [(44, 8, 12), (88, 16, 22), (132, 28, 32), (176, 52, 48), (210, 90, 76)]
PAPER = [(110, 100, 80), (166, 154, 126), (212, 202, 174), (240, 234, 214), (255, 252, 240)]
WOOD = [(56, 32, 14), (96, 58, 28), (138, 90, 46), (180, 128, 70), (214, 168, 104)]
PINK = [(104, 42, 56), (164, 76, 92), (214, 120, 136), (244, 166, 176), (255, 212, 218)]
SHELL = [(116, 70, 56), (180, 116, 92), (226, 166, 136), (248, 208, 184), (255, 240, 226)]
CHALK = [(150, 150, 146), (196, 196, 190), (228, 228, 222), (250, 250, 246)]
SLATE = [(16, 20, 22), (28, 34, 38), (42, 50, 56), (60, 70, 78)]
LEATHER = [(44, 22, 10), (80, 42, 20), (118, 68, 34), (156, 98, 54), (190, 132, 80)]
GLASS = [(70, 110, 120), (120, 170, 180), (180, 220, 226), (230, 250, 252)]
LEAF = [(14, 48, 16), (30, 90, 28), (60, 140, 40), (110, 190, 70), (170, 226, 120)]
PURPLE = [(36, 10, 52), (80, 24, 110), (134, 52, 170), (190, 112, 226), (236, 190, 255)]


# ---------------------------------------------------------------- helpers

def G():
    c = (np.arange(S * SS) + 0.5) / SS
    return np.meshgrid(c, c)


def D(m):
    return m.reshape(S, SS, S, SS).mean(axis=(1, 3)) >= 0.5


def ell(x, y, cx, cy, rx, ry, rot=0.0):
    return sym.ellipse(x, y, cx, cy, rx, ry, rot)


def cap(x, y, ax, ay, bx, by, r):
    return sym.capsule(x, y, ax, ay, bx, by, r)


def poly(x, y, pts):
    return sym.poly(x, y, pts)


def rect(x, y, x0, y0, x1, y1):
    return (x >= x0) & (x <= x1) & (y >= y0) & (y <= y1)


def ring(x, y, cx, cy, r0, r1):
    d = np.sqrt((x - cx) ** 2 + (y - cy) ** 2)
    return (d >= r0) & (d <= r1)


def dist_in(mask):
    d = np.zeros(mask.shape)
    cur = mask.copy()
    k = 0
    while cur.any():
        k += 1
        d[cur] = k
        n = cur.copy()
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            n &= np.roll(np.roll(cur, dy, 0), dx, 1)
        cur = n
    return d


def shade(mask, colors, light=0.6, dither=0.6, bias=0.0, spec=()):
    """Dithered ramp: brighter toward the upper left and toward the middle of the shape."""
    d = dist_in(mask)
    dn = d / max(d.max(), 1)
    yy, xx = np.mgrid[0:S, 0:S]
    ys, xs = np.nonzero(mask)
    if len(xs) == 0:
        return np.zeros((S, S, 3))
    cx, cy = xs.mean(), ys.mean()
    span = max(np.ptp(xs), np.ptp(ys), 1)
    directional = -((xx - cx) + (yy - cy)) / span
    v = 0.35 + dn * 0.35 + directional * light + bias
    n = len(colors)
    idx = np.clip(np.floor(np.clip(v, 0, 1) * (n - 1) + (BAYER[yy % 4, xx % 4] - 0.5) * dither + 0.5), 0, n - 1)
    out = np.array(colors, float)[idx.astype(int)]
    for (sx, sy) in spec:
        if 0 <= sy < S and 0 <= sx < S and mask[sy, sx]:
            out[sy, sx] = colors[-1]
    return out


def flat(color):
    return np.tile(np.array(color, float), (S, S, 1))


def compose(layers, outline=True):
    rgb = np.zeros((S, S, 3))
    alpha = np.zeros((S, S), bool)
    for m, col in layers:
        rgb[m] = col[m]
        alpha |= m
    if outline:
        r = np.zeros_like(alpha)
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            r |= np.roll(np.roll(alpha, dy, 0), dx, 1)
        r &= ~alpha
        rgb[r] = OUTLINE
        alpha |= r
    return rgb, alpha


def text(lines, size=10, y=None, x=None, bold=False):
    return text_mask(S, S, lines, size=size, y=y, x=x, bold=bold)


def symbol_sprite(name):
    fn = dict(sym.SYMBOLS)[name]
    rgb, a = fn()
    return rgb, a


# ---------------------------------------------------------------- face / wrap cells

MEDAL_RIMS = {0: [(70, 34, 14), (128, 66, 30), (184, 104, 52), (226, 150, 90), (250, 200, 150)],  # copper
              1: IRON, 2: GOLD, 3: GOLD}


def medal(symbol, rarity):
    """Token face: a rim, a dark enamel field with a ring of dots, the symbol inside."""
    x, y = G()
    disc = D(ell(x, y, 16, 16, 15.5, 15.5))
    field = D(ell(x, y, 16, 16, 12.0, 12.0))
    rim = disc & ~field
    out = shade(rim, MEDAL_RIMS[rarity], light=0.7)
    yy, xx = np.mgrid[0:S, 0:S]
    rnd = np.sqrt((xx - 15.5) ** 2 + (yy - 15.5) ** 2)
    enamel = np.where((rnd < 11.2)[..., None], np.array((26, 14, 18), float), np.array((44, 24, 28), float))
    out[field] = enamel[field]
    # Dot ring on the rim.
    for k in range(16):
        a = k * math.pi / 8
        px, py = int(round(15.5 + math.cos(a) * 13.7)), int(round(15.5 + math.sin(a) * 13.7))
        out[py, px] = MEDAL_RIMS[rarity][0]
    srgb, sa = symbol_sprite(symbol)
    oy, ox = 6, 6
    region = np.zeros((S, S), bool)
    region[oy:oy + 20, ox:ox + 20] = sa
    tmp = np.zeros((S, S, 3))
    tmp[oy:oy + 20, ox:ox + 20] = srgb
    out[region] = tmp[region]
    return out, disc


def die_face(pips, red=None, eye=False):
    x, y = G()
    sq = D(rect(x, y, 1, 1, 31, 31) & ~(
        (ell(x, y, 4, 4, 3, 3) == 0) & ((x < 4) & (y < 4)) |
        (ell(x, y, 28, 4, 3, 3) == 0) & ((x > 28) & (y < 4)) |
        (ell(x, y, 4, 28, 3, 3) == 0) & ((x < 4) & (y > 28)) |
        (ell(x, y, 28, 28, 3, 3) == 0) & ((x > 28) & (y > 28))))
    ivory = [(150, 140, 116), (196, 186, 160), (226, 218, 196), (246, 240, 224), (255, 252, 242)]
    out = shade(sq, ivory, light=0.35, dither=0.8)
    for (px, py) in pips:
        p = D(ell(x, y, px, py, 3.2, 3.2))
        col = RED[2] if red == (px, py) else (22, 16, 18)
        out[p] = col
        out[int(py) - 1, int(px) - 1] = (90, 70, 70) if red != (px, py) else RED[4]
    if eye:
        a = D(ell(x, y, 16, 16, 10, 6.5))
        iris = D(ell(x, y, 16, 16, 4.6, 4.6)) & a
        pupil = D(ell(x, y, 16, 16, 1.4, 3.6)) & a
        out[a] = (236, 228, 200)
        out[iris] = shade(iris, PURPLE, light=0.4)[iris]
        out[pupil] = (6, 4, 8)
        out[13, 14] = (255, 255, 255)
    return out, sq


def bottle_wrap():
    """Unrolled whiskey bottle: rows 0-7 neck and cap, 8-31 body with a label."""
    yy, xx = np.mgrid[0:S, 0:S]
    glass = [(30, 16, 6), (62, 34, 12), (104, 60, 22), (150, 96, 40)]
    v = 0.45 + 0.35 * np.cos((xx / S) * 2 * math.pi - 0.8)
    idx = np.clip(np.floor(v * 3 + (BAYER[yy % 4, xx % 4] - 0.5) * 0.8 + 0.5), 0, 3).astype(int)
    out = np.array(glass, float)[idx]
    out[0:3] = np.array(RED[2], float)            # wax cap
    out[3] = RED[1]
    label = (yy >= 13) & (yy <= 26)
    out[label] = PAPER[3]
    out[(yy == 13) | (yy == 26)] = np.where(label[(yy == 13) | (yy == 26)][..., None], PAPER[1], 0)
    out[(yy == 13) | (yy == 26)] = PAPER[1]
    stripe = (yy >= 15) & (yy <= 16)
    out[stripe] = RED[2]
    t = text(["X3"], 10, y=18, x=10, bold=True)
    out[t] = (40, 20, 12)
    out[(yy == 25) & (xx % 2 == 0)] = RED[2]
    # Highlight streak down the glass.
    out[(xx == 6) & ~label & (yy > 3)] = glass[3]
    return out, np.ones((S, S), bool)


def jar_wrap():
    """Unrolled jar: rows 0-6 brass lid, 7-31 green glass with swirling gold and a '7' label."""
    yy, xx = np.mgrid[0:S, 0:S]
    rng = np.random.default_rng(77)
    out = np.zeros((S, S, 3))
    v = 0.4 + 0.3 * np.cos((xx / S) * 2 * math.pi - 0.6)
    gl = [(10, 40, 26), (22, 72, 44), (40, 112, 68), (90, 170, 120)]
    idx = np.clip(np.floor(v * 3 + (BAYER[yy % 4, xx % 4] - 0.5) * 0.8 + 0.5), 0, 3).astype(int)
    out[:] = np.array(gl, float)[idx]
    swirl = (np.sin(xx * 0.55 + yy * 0.35) + np.sin(xx * 0.2 - yy * 0.6)) > 0.9
    out[swirl & (yy > 8)] = GOLD[3]
    bubbles = rng.random((S, S)) > 0.93
    out[bubbles & (yy > 8)] = GOLD[4]
    lid = yy <= 6
    lv = 0.5 + 0.35 * np.cos((xx / S) * 2 * math.pi - 0.8) - (yy == 6) * 0.3
    lidx = np.clip(np.floor(lv * 4 + (BAYER[yy % 4, xx % 4] - 0.5) * 0.7 + 0.5), 0, 4).astype(int)
    out[lid] = np.array(GOLD, float)[lidx][lid]
    out[(yy == 2) & (xx % 3 == 0)] = GOLD[0]
    label = (yy >= 14) & (yy <= 26) & (xx >= 8) & (xx <= 23)
    out[label] = PAPER[3]
    out[label & ((yy == 14) | (yy == 26) | (xx == 8) | (xx == 23))] = PAPER[1]
    t = text(["7"], 10, y=17, x=13, bold=True)
    out[t] = RED[2]
    return out, np.ones((S, S), bool)


# ---------------------------------------------------------------- sprites (cut-outs)

def lucky_paw():
    x, y = G()
    # A rabbit's foot on a key-chain, hanging at a slant: cap and ring top left, toes bottom right.
    chain = D(ring(x, y, 7, 4.5, 1.4, 2.7))
    capm = D(ell(x, y, 10.5, 9.0, 3.6, 2.6, 0.75) | cap(x, y, 9, 7.5, 12.5, 10.5, 2.2))
    body = D(ell(x, y, 17.5, 18.5, 5.6, 11.0, -0.62)) & ~capm
    toes = D(ell(x, y, 21.0, 27.8, 2.6, 2.2, -0.6) | ell(x, y, 24.6, 25.6, 2.6, 2.2, -0.6)
             | ell(x, y, 26.2, 21.8, 2.4, 2.1, -0.6)) & ~body
    pads = D(ell(x, y, 21.4, 28.6, 1.1, 0.8) | ell(x, y, 25.4, 26.2, 1.1, 0.8) | ell(x, y, 27.1, 22.2, 1.0, 0.8))
    claws = D(cap(x, y, 22.0, 29.8, 22.4, 30.9, 0.5) | cap(x, y, 26.0, 27.6, 27.0, 28.4, 0.5)
              | cap(x, y, 27.8, 23.4, 28.9, 23.8, 0.5))
    tan = [(70, 46, 26), (126, 88, 52), (178, 136, 90), (218, 184, 136), (244, 224, 190)]
    fur = shade(body | toes, tan, light=0.55, dither=1.0)
    yy, xx = np.mgrid[0:S, 0:S]
    tufts = ((xx * 5 + yy * 7) % 9 == 0) & (body | toes)
    fur[tufts] = tan[1]
    streak = ((xx * 3 - yy * 2) % 7 == 0) & body
    fur[streak] = tan[4]
    fur[pads & (body | toes)] = (200, 110, 120)
    return compose([(chain, shade(chain, GOLD)), (capm, shade(capm, GOLD, spec=[(9, 7), (10, 7)])),
                    (body | toes, fur), (claws & ~body & ~toes, flat((40, 34, 30)))])


def wishbone():
    x, y = G()
    arms = cap(x, y, 7, 5, 15, 23, 1.7) | cap(x, y, 25, 5, 17, 23, 1.7)
    ends = ell(x, y, 6.5, 4, 2.4, 2.0, -0.4) | ell(x, y, 25.5, 4, 2.4, 2.0, 0.4)
    knob = ell(x, y, 16, 26, 4.2, 3.6)
    m = D(arms | ends | knob)
    return compose([(m, shade(m, BONE, light=0.55, spec=[(7, 3), (24, 3), (14, 24)]))])


def black_cat():
    x, y = G()
    body = ell(x, y, 15, 22.5, 8.5, 7.8)
    head = ell(x, y, 15, 11, 6.6, 5.8)
    ears = poly(x, y, [(9.2, 9), (10, 2.5), (13.5, 6.5)]) | poly(x, y, [(16.5, 6.5), (20, 2.5), (20.8, 9)])
    tail = cap(x, y, 22, 28, 27.5, 24, 1.6) | cap(x, y, 27.5, 24, 28, 15, 1.6) | cap(x, y, 28, 15, 25.5, 12.5, 1.6)
    paws = ell(x, y, 11.5, 29.5, 2.6, 1.6) | ell(x, y, 17.5, 29.5, 2.6, 1.6)
    m = D(body | head | ears | tail | paws)
    out = shade(m, BLACK, light=0.5, dither=0.8)
    for ex in (12, 17):
        out[10, ex] = (250, 210, 40)
        out[10, ex + 1] = (250, 210, 40)
        out[11, ex] = (190, 140, 20)
        out[11, ex + 1] = (20, 14, 6)
    out[13, 14] = (190, 90, 110)
    out[13, 15] = (190, 90, 110)
    inner = D(poly(x, y, [(10.3, 7.6), (10.8, 4.2), (12.6, 6.6)]) | poly(x, y, [(17.4, 6.6), (19.2, 4.2), (19.7, 7.6)]))
    out[inner & m] = (110, 50, 70)
    return compose([(m, out)])


def blindfold():
    x, y = G()
    # A satin sleep mask with closed eyes stitched on, its strap looping down to the base.
    mask = ell(x, y, 10, 14, 8.6, 6.4) | ell(x, y, 22, 14, 8.6, 6.4) | rect(x, y, 10, 9, 22, 18)
    nose = ell(x, y, 16, 21.5, 3.2, 3.6)
    m = D(mask & ~nose)
    strap = D(cap(x, y, 2.2, 14, 4.5, 29.5, 1.1) | cap(x, y, 29.8, 14, 27.5, 29.5, 1.1)
              | cap(x, y, 4.5, 29.5, 27.5, 29.5, 1.1)) & ~m
    satin = [(14, 8, 22), (32, 18, 48), (58, 32, 82), (92, 58, 120), (140, 104, 170)]
    out = shade(m, satin, light=0.6, dither=0.8, spec=[(7, 10), (8, 10)])
    yy, xx = np.mgrid[0:S, 0:S]
    edge = m & ~D(ell(x, y, 10, 14, 7.4, 5.2) | ell(x, y, 22, 14, 7.4, 5.2) | rect(x, y, 10, 10.2, 22, 16.8))
    out[edge & ((xx + yy) % 2 == 0)] = (200, 160, 220)
    lids = D((ring(x, y, 10, 11.5, 3.6, 4.6) | ring(x, y, 22, 11.5, 3.6, 4.6)) & (y > 13.2))
    out[lids & m] = GOLD[3]
    for lx in (7, 10, 13):
        out[17, lx] = GOLD[2]
        out[17, lx + 12] = GOLD[2]
    return compose([(m, out), (strap, shade(strap, satin[1:], light=0.3))])


def third_eye():
    x, y = G()
    tri = D(poly(x, y, [(16, 1.5), (30.5, 29.5), (1.5, 29.5)]))
    inner = D(poly(x, y, [(16, 6.5), (26.4, 27), (5.6, 27)]))
    out = shade(tri, GOLD, light=0.6)
    out[inner] = shade(inner, [(40, 18, 40), (64, 30, 64), (90, 40, 90)], light=0.4)[inner]
    a = D(ell(x, y, 16, 20, 7.5, 4.2)) & inner
    iris = D(ell(x, y, 16, 20, 3.4, 3.4)) & a
    pupil = D(ell(x, y, 16, 20, 1.0, 2.6)) & a
    out[a] = (236, 226, 196)
    out[iris] = shade(iris, PURPLE, light=0.4)[iris]
    out[pupil] = (6, 4, 8)
    out[18, 15] = (255, 255, 255)
    yy, xx = np.mgrid[0:S, 0:S]
    rays = inner & ~a & (((xx - 16) * 3 + (yy - 20) * 0) % 5 == 0) & (yy < 15)
    out[rays] = GOLD[1]
    return compose([(tri, out)])


def gilded_lemon():
    x, y = G()
    body = D(ell(x, y, 16, 19, 11, 8.6, -0.35) | ell(x, y, 5.4, 23.2, 2.4, 1.9, -0.35) | ell(x, y, 26.6, 14.8, 2.4, 1.9, -0.35))
    leaf = D(ell(x, y, 24.5, 8, 4.6, 2.0, 0.55)) & ~body
    stalk = D(cap(x, y, 25.5, 12.5, 24, 9, 0.7)) & ~body
    out = shade(body, GOLD, light=0.7, spec=[(11, 14), (12, 14), (12, 13)])
    yy, xx = np.mgrid[0:S, 0:S]
    dimples = body & ((xx * 5 + yy * 9) % 13 == 0)
    out[dimples] = GOLD[1]
    return compose([(body, out), (leaf, shade(leaf, LEAF)), (stalk, flat(BONE[0]))])


def cherry_bomb():
    x, y = G()
    bomb = D(ell(x, y, 15, 20, 10, 10))
    neck = D(rect(x, y, 12.5, 8.5, 17.5, 11.5)) & ~bomb
    fuse = D(cap(x, y, 15, 9, 17, 5, 0.9) | cap(x, y, 17, 5, 22, 3.5, 0.9))
    leaf = D(ell(x, y, 10.5, 7.5, 3.6, 1.6, 0.5))
    spark = D(ell(x, y, 24.5, 3, 2.2, 2.2))
    out = shade(bomb, RED, light=0.6, spec=[(10, 14), (11, 14), (10, 15)])
    sp = flat(YELLOW[4])
    sp[3, 24] = (255, 255, 255)
    return compose([(bomb, out), (neck, shade(neck, IRON)), (fuse, shade(fuse, sym.BROWN, light=0.2)),
                    (leaf, shade(leaf, LEAF)), (spark, sp)])


def pawned_ring():
    x, y = G()
    band = D(ring(x, y, 16, 21, 6.4, 9.2))
    setting = D(poly(x, y, [(11, 13), (21, 13), (19, 16), (13, 16)]))
    gem_t = D(poly(x, y, [(10.5, 6), (21.5, 6), (24, 9), (8, 9)]))
    gem_b = D(poly(x, y, [(8, 9), (24, 9), (16, 14.5)])) & ~gem_t
    gem = gem_t | gem_b
    out = np.zeros((S, S, 3))
    yy, xx = np.mgrid[0:S, 0:S]
    facet = np.where(gem_t, np.where(xx < 13, 3, np.where(xx < 19, 4, 2)), np.where(xx < 16, 2, 1))
    out[gem] = np.array(CYAN, float)[facet[gem]]
    out[(yy == 9) & gem] = CYAN[0]
    out[7, 12] = CYAN[4]
    return compose([(band, shade(band, GOLD, light=0.7, spec=[(10, 17), (10, 18)])), (setting, shade(setting, GOLD)),
                    (gem, out)])


def skeleton_key():
    x, y = G()
    bow = ell(x, y, 16, 7.5, 6.5, 6.5)
    holes = ell(x, y, 13.4, 6.4, 1.5, 1.5) | ell(x, y, 18.6, 6.4, 1.5, 1.5) | ell(x, y, 16, 10.2, 1.5, 1.5)
    shaft = cap(x, y, 16, 13, 16, 29.5, 1.6)
    collar = rect(x, y, 13, 14, 19, 16)
    bit = rect(x, y, 16, 23, 24, 29.5) & ~rect(x, y, 19.5, 25.5, 21.5, 29.6)
    m = D(bow | shaft | collar | bit) & ~D(holes)
    out = shade(m, IRON, light=0.6, spec=[(13, 3), (12, 4)])
    rust = m & (np.random.default_rng(5).random((S, S)) > 0.86)
    out[rust] = (120, 70, 40)
    return compose([(m, out)])


def matchbook():
    x, y = G()
    cover = D(rect(x, y, 5, 5, 27, 30))
    heads = D(ell(x, y, 8.5, 4, 1.6, 2.0) | ell(x, y, 12.5, 3.5, 1.6, 2.0) | ell(x, y, 16.5, 3.8, 1.6, 2.0)
              | ell(x, y, 20.5, 3.4, 1.6, 2.0) | ell(x, y, 24, 4, 1.6, 2.0)) & ~cover
    out = shade(cover, RED, light=0.35, dither=0.5)
    yy, xx = np.mgrid[0:S, 0:S]
    out[cover & (yy == 9)] = RED[0]
    striker = cover & (yy >= 25) & (yy <= 28)
    out[striker] = (70, 44, 28)
    out[striker & ((xx + yy) % 2 == 0)] = (100, 66, 40)
    seven = text(["7"], 20, y=10, x=11, bold=True) & cover
    out[seven] = GOLD[3]
    out[np.roll(seven, 1, 0) & ~seven & cover] = RED[0]
    return compose([(cover, out), (heads, shade(heads, [(90, 10, 14), (160, 30, 30), (220, 70, 60)]))])


def folding_ruler():
    x, y = G()
    pts = [(4, 29), (11, 5), (19, 29), (27, 5)]
    m = np.zeros((S * SS, S * SS), bool)
    for a, b in zip(pts, pts[1:]):
        m |= cap(x, y, a[0], a[1], b[0], b[1], 2.3)
    m = D(m)
    out = shade(m, YELLOW, light=0.4, dither=0.5)
    yy, xx = np.mgrid[0:S, 0:S]
    ticks = m & (((yy + xx // 3) % 3) == 0)
    out[ticks] = (40, 30, 10)
    joints = D(ell(x, y, 11, 5, 1.6, 1.6) | ell(x, y, 19, 29, 1.6, 1.6))
    return compose([(m, out), (joints, shade(joints, IRON))])


def plumb_bob():
    x, y = G()
    string = D(cap(x, y, 16, 0.6, 16, 8, 0.5))
    capm = D(rect(x, y, 12, 8, 20, 11))
    yy = y
    t = np.clip((yy - 11) / 19.0, 0, 1)
    half = 7.2 * np.sin(np.clip(t * 1.1, 0, 1) * math.pi * 0.55 + 0.25) * (1 - t) ** 0.6
    body = D((yy >= 11) & (yy <= 30.5) & (np.abs(x - 16) <= half + 0.2))
    out = shade(body, GOLD, light=0.7, spec=[(13, 13), (13, 14)])
    return compose([(string, flat((200, 190, 170))), (capm, shade(capm, IRON)), (body, out)])


def tiny_ladder():
    x, y = G()
    rails = cap(x, y, 8, 1.5, 8, 30.5, 1.4) | cap(x, y, 24, 1.5, 24, 30.5, 1.4)
    rungs = np.zeros(x.shape, bool)
    for ry in (6, 12.5, 19, 25.5):
        rungs |= rect(x, y, 8, ry - 1.0, 24, ry + 1.0)
    m = D(rails | rungs)
    return compose([(m, shade(m, WOOD, light=0.4, dither=0.7))])


def paper_crown():
    x, y = G()
    pts = [(2, 28), (2, 9), (8.5, 18), (16, 4), (23.5, 18), (30, 9), (30, 28)]
    m = D(poly(x, y, pts))
    out = shade(m, YELLOW, light=0.45, dither=0.9)
    yy, xx = np.mgrid[0:S, 0:S]
    band = m & (yy >= 21) & (yy <= 24)
    out[band] = YELLOW[1]
    for (gx, gy, c) in ((8, 22, RED[2]), (16, 22, CYAN[2]), (24, 22, RED[2]), (16, 10, GREEN[3])):
        out[gy:gy + 2, gx:gx + 2] = c
    folds = m & (((xx - yy) % 9) == 0)
    out[folds] = YELLOW[1]
    tips = D(ell(x, y, 2.5, 8.5, 1.4, 1.4) | ell(x, y, 16, 3.5, 1.4, 1.4) | ell(x, y, 29.5, 8.5, 1.4, 1.4))
    return compose([(m, out), (tips, shade(tips, RED))])


def smiley_pin():
    x, y = G()
    disc = D(ell(x, y, 16, 16, 13.6, 13.6))
    rim = disc & ~D(ell(x, y, 16, 16, 12.2, 12.2))
    out = shade(disc, YELLOW, light=0.55, spec=[(9, 8), (10, 8), (9, 9)])
    out[rim] = YELLOW[1]
    eyes = D(ell(x, y, 11.5, 12.5, 1.6, 2.8) | ell(x, y, 20.5, 12.5, 1.6, 2.8))
    smile = D(ring(x, y, 16, 15, 7.2, 9.0) & (y > 18.5))
    out[eyes | smile] = (30, 20, 10)
    out[smile & np.roll(eyes, 0, 0)] = (30, 20, 10)
    return compose([(disc, out)])


def pea_pod():
    x, y = G()
    a = ell(x, y, 16, 25, 15, 9.5, -0.5)
    b = ell(x, y, 16, 32.5, 15.5, 10.5, -0.5)
    pod = D(a & ~b)
    inner = D(ell(x, y, 16, 24.5, 12.5, 6.0, -0.5) & ~b)
    peas = D(ell(x, y, 8.5, 25.5, 2.9, 2.9) | ell(x, y, 14.5, 22.2, 3.0, 3.0) | ell(x, y, 20.8, 19.2, 3.0, 3.0))
    stem = D(cap(x, y, 28.5, 13, 30, 9.5, 0.8))
    out = shade(pod, LEAF, light=0.5)
    out[inner & ~peas] = LEAF[1]
    return compose([(pod | stem, np.where(stem[..., None], np.array(LEAF[1], float), out)),
                    (peas, shade(peas, [(60, 140, 40), (110, 190, 70), (170, 226, 120), (220, 250, 180)],
                                 light=0.7, spec=[(8, 24), (14, 21), (20, 18)]))])


def sea_shell():
    x, y = G()
    a = np.arctan2(y - 26.5, x - 16)
    r = np.sqrt((x - 16) ** 2 + (y - 26.5) ** 2)
    scallop = 14.2 + 0.9 * np.abs(np.cos((a + math.pi / 2) * 6.5))
    fan = (r <= scallop) & (a < -0.32) & (a > -2.82)
    ears = poly(x, y, [(9.5, 30.5), (11.5, 23.5), (16, 26.5), (20.5, 23.5), (22.5, 30.5)])
    m = D(fan | ears)
    out = shade(m, SHELL, light=0.45, dither=0.6, spec=[(10, 15), (11, 14)])
    yy, xx = np.mgrid[0:S, 0:S]
    aa = np.arctan2(yy + 0.5 - 26.5, xx + 0.5 - 16)
    rr = np.sqrt((xx + 0.5 - 16) ** 2 + (yy + 0.5 - 26.5) ** 2)
    phase = np.sin((aa + math.pi / 2) * 6.5)
    groove = m & (np.abs(phase) < 0.35) & (rr > 3.5) & (yy < 27)
    lit = m & (phase > 0.55) & (rr > 3.5) & (yy < 27)
    out[lit] = np.minimum(out[lit] + 28, 255)
    out[groove] = SHELL[0]
    ribs = groove
    bands = m & (np.abs(rr - 9.0) < 0.5) & (yy < 26)
    out[bands & ~ribs] = SHELL[1]
    return compose([(m, out)])


def brass_knuckles():
    x, y = G()
    rings = np.zeros(x.shape, bool)
    holes = np.zeros(x.shape, bool)
    for cx in (6.5, 12.8, 19.2, 25.5):
        rings |= ell(x, y, cx, 11, 3.9, 4.6)
        holes |= ell(x, y, cx, 11, 2.0, 2.6)
    grip = poly(x, y, [(4, 15), (28, 15), (24, 25), (8, 25)]) | ell(x, y, 16, 25, 8, 3)
    m = D(rings | grip) & ~D(holes)
    return compose([(m, shade(m, GOLD, light=0.6, spec=[(4, 8), (11, 8), (17, 8), (23, 8)]))])


def tally_chalk():
    x, y = G()
    frame = D(rect(x, y, 2, 4, 30, 27))
    slate = D(rect(x, y, 4, 6, 28, 25))
    out = shade(frame, WOOD, light=0.4)
    out[slate] = shade(slate, SLATE, light=0.3)[slate]
    yy, xx = np.mgrid[0:S, 0:S]
    marks = np.zeros((S, S), bool)
    for k, mx in enumerate((7, 10, 13, 16)):
        marks |= D(cap(x, y, mx, 9, mx + 0.5, 20, 0.5))
    marks |= D(cap(x, y, 5.5, 18, 18, 11, 0.5))
    marks |= D(cap(x, y, 21, 9, 21.4, 20, 0.5)) | D(cap(x, y, 24, 9, 24.4, 20, 0.5))
    out[marks & slate] = CHALK[2]
    stick = D(cap(x, y, 14, 29.5, 27, 26, 1.6))
    return compose([(frame, out), (stick, shade(stick, CHALK, light=0.5))])


def coin_purse():
    x, y = G()
    body = ell(x, y, 16, 21.5, 11.5, 9.0)
    neck = rect(x, y, 11.5, 10, 20.5, 14)
    frill = poly(x, y, [(9, 10.5), (11, 5), (13.5, 8), (16, 4), (18.5, 8), (21, 5), (23, 10.5)])
    m = D(body | neck | frill)
    out = shade(m, LEATHER, light=0.55, dither=0.7)
    yy, xx = np.mgrid[0:S, 0:S]
    string = D(cap(x, y, 9.5, 12.5, 22.5, 12.5, 0.7))
    out[string] = GOLD[3]
    out[(yy >= 15) & m & ((xx * 3 + yy) % 7 == 0)] = LEATHER[1]
    coin = D(ell(x, y, 16, 4.5, 3.2, 2.2)) & ~m
    knot = D(ell(x, y, 23, 14.5, 1.4, 1.4) | cap(x, y, 23, 14.5, 24, 19, 0.6))
    return compose([(m, out), (coin, shade(coin, GOLD, spec=[(15, 3)])), (knot & ~m, flat(GOLD[3]))])


def hourglass():
    x, y = G()
    top = rect(x, y, 5, 1.5, 27, 4.5)
    bot = rect(x, y, 5, 27.5, 27, 30.5)
    posts = rect(x, y, 6, 4, 7.6, 28) | rect(x, y, 24.4, 4, 26, 28)
    yy = y
    half = np.where(yy < 16, 8.2 * np.clip(1 - (yy - 4.5) / 12.0, 0, 1) ** 0.8 + 0.9,
                    8.2 * np.clip((yy - 16) / 11.5, 0, 1) ** 0.8 + 0.9)
    bulb = (yy > 4.5) & (yy < 27.5) & (np.abs(x - 16) <= half)
    frame = D(top | bot | posts)
    glass = D(bulb) & ~frame
    out = np.zeros((S, S, 3))
    out[glass] = shade(glass, GLASS, light=0.6)[glass]
    yy2, xx2 = np.mgrid[0:S, 0:S]
    sand_b = glass & (yy2 >= 22)
    sand_t = glass & (yy2 >= 10) & (yy2 <= 14)
    stream = glass & (xx2 == 16) & (yy2 > 14) & (yy2 < 22)
    sand = sand_b | sand_t | stream
    out[sand] = shade(sand, GOLD, light=0.3)[sand]
    return compose([(glass, out), (frame, shade(frame, WOOD, light=0.5))])


def piggy_bank():
    x, y = G()
    body = ell(x, y, 15, 18, 12, 8.4)
    snout = ell(x, y, 27.2, 18, 2.6, 3.0)
    ear = poly(x, y, [(19, 11), (21, 4.5), (24, 11.5)])
    legs = rect(x, y, 7, 23, 10, 29.5) | rect(x, y, 19, 23, 22, 29.5)
    tail = ring(x, y, 3.2, 15, 1.2, 2.1)
    m = D(body | snout | ear | legs | tail)
    out = shade(m, PINK, light=0.55, spec=[(9, 12), (10, 12), (9, 13)])
    yy, xx = np.mgrid[0:S, 0:S]
    out[D(rect(x, y, 11, 9.4, 17, 10.6))] = (40, 16, 24)
    out[16, 22] = (20, 10, 14)
    out[17:19, 27] = PINK[0]
    out[17:19, 28] = PINK[0]
    return compose([(m, out)])


def ticket_punch():
    x, y = G()
    jaw = rect(x, y, 9.5, 2.5, 22.5, 10.5)
    die = ell(x, y, 16, 6.5, 2.0, 2.0)
    h1 = cap(x, y, 12.5, 10, 8.5, 29.5, 1.6)
    h2 = cap(x, y, 19.5, 10, 23.5, 29.5, 1.6)
    grips = D(cap(x, y, 11.2, 17, 8.5, 29.5, 2.4) | cap(x, y, 20.8, 17, 23.5, 29.5, 2.4))
    metal = D(jaw | h1 | h2) & ~grips
    out = shade(metal, IRON, light=0.6, spec=[(11, 3), (12, 3)])
    out[D(die) & metal] = IRON[0]
    stub = D(rect(x, y, 2.5, 4.5, 10, 8.5)) & ~metal
    st = flat(PAPER[3])
    st[6, 4] = PAPER[1]
    return compose([(metal, out), (grips, shade(grips, RED, light=0.5)), (stub, st)])


def coupon():
    x, y = G()
    card = D(rect(x, y, 2, 4, 30, 29))
    yy, xx = np.mgrid[0:S, 0:S]
    notches = ((xx == 2) | (xx == 29)) & (yy % 3 == 1) & card
    card &= ~notches
    out = shade(card, PAPER, light=0.35, dither=0.8)
    border = card & ((xx == 4) | (xx == 27) | (yy == 6) | (yy == 27)) & ((xx + yy) % 2 == 0)
    out[border] = RED[2]
    sale = text(["SALE"], 10, y=8) & card
    out[sale] = (40, 30, 20)
    t = text(["-1"], 20, y=16, bold=True) & card
    out[t] = RED[2]
    out[np.roll(np.roll(t, 1, 0), 1, 1) & ~t & card] = RED[0]
    return compose([(card, out)])


def gold_tooth():
    x, y = G()
    crown = ell(x, y, 16, 12, 11, 8.6) | ell(x, y, 10.5, 6.5, 4.6, 3.6) | ell(x, y, 21.5, 6.5, 4.6, 3.6)
    notch = ell(x, y, 16, 3.2, 2.0, 2.2)
    roots = cap(x, y, 11, 17, 9.5, 29.5, 3.0) | cap(x, y, 21, 17, 22.5, 29.5, 3.0)
    gap = ell(x, y, 16, 26, 3.2, 8)
    m = D((crown | roots) & ~notch & ~gap)
    return compose([(m, shade(m, GOLD, light=0.75, spec=[(9, 5), (10, 5), (9, 6), (10, 4)]))])


def fly_swatter():
    x, y = G()
    head = D(rect(x, y, 4, 2, 28, 19) & ~(
        (ell(x, y, 6.5, 4.5, 2.5, 2.5) == 0) & (x < 6.5) & (y < 4.5) |
        (ell(x, y, 25.5, 4.5, 2.5, 2.5) == 0) & (x > 25.5) & (y < 4.5)))
    neck = D(poly(x, y, [(12, 19), (20, 19), (17, 22), (15, 22)]))
    handle = D(cap(x, y, 16, 21, 16, 30, 1.2))
    out = shade(head, LEAF, light=0.4, dither=0.7)
    yy, xx = np.mgrid[0:S, 0:S]
    grid_l = head & ((xx % 3 == 0) | (yy % 3 == 0))
    out[grid_l] = LEAF[1]
    out[10:12, 11:13] = (20, 14, 10)
    out[9, 10] = (180, 190, 200)
    out[9, 13] = (180, 190, 200)
    return compose([(head | neck, np.where(neck[..., None], np.array(LEAF[1], float), out)),
                    (handle, shade(handle, IRON, light=0.3))])


SPRITES = {
    "lucky_paw": lucky_paw, "wishbone": wishbone, "black_cat": black_cat, "blindfold": blindfold,
    "third_eye": third_eye, "gilded_lemon": gilded_lemon, "cherry_bomb": cherry_bomb, "pawned_ring": pawned_ring,
    "skeleton_key": skeleton_key, "matchbook": matchbook, "folding_ruler": folding_ruler, "plumb_bob": plumb_bob,
    "tiny_ladder": tiny_ladder, "paper_crown": paper_crown, "smiley_pin": smiley_pin, "pea_pod": pea_pod,
    "sea_shell": sea_shell, "brass_knuckles": brass_knuckles, "tally_chalk": tally_chalk, "coin_purse": coin_purse,
    "hourglass": hourglass, "piggy_bank": piggy_bank, "ticket_punch": ticket_punch, "coupon": coupon,
    "gold_tooth": gold_tooth, "fly_swatter": fly_swatter,
}
TOKENS = {"lemon_token": "lemon", "cherry_token": "cherry", "bell_token": "bell", "shoe_token": "horseshoe",
          "diamond_token": "diamond", "key_token": "key", "seven_token": "seven"}


def cell(cid, rarity):
    if cid in TOKENS:
        return medal(TOKENS[cid], rarity)
    if cid == "loaded_die":
        return die_face([(9, 9), (9, 16), (9, 23), (23, 9), (23, 16), (23, 23)], red=(23, 23))
    if cid == "snake_eyes":
        return die_face([], eye=True)
    if cid == "last_call":
        return bottle_wrap()
    if cid == "alchemy_jar":
        return jar_wrap()
    return SPRITES[cid]()


def bleed(rgb, alpha, steps=4):
    """Copy edge colours outward into transparent pixels (mipmaps then stay clean)."""
    rgb = rgb.copy()
    have = alpha.copy()
    for _ in range(steps):
        acc = np.zeros_like(rgb)
        cnt = np.zeros(alpha.shape)
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            sh = np.roll(np.roll(have, dy, 0), dx, 1)
            acc += np.roll(np.roll(rgb, dy, 0), dx, 1) * sh[..., None]
            cnt += sh
        new = (~have) & (cnt > 0)
        rgb[new] = acc[new] / cnt[new][..., None]
        have |= new
    return rgb


def main():
    rows = (len(CHARMS) + COLS - 1) // COLS
    atlas = np.zeros((rows * S, COLS * S, 4), np.uint8)
    for i, c in enumerate(CHARMS):
        cid, rarity = c[0], c[2]
        rgb, a = cell(cid, rarity)
        rgb = bleed(rgb, a)
        r, col = divmod(i, COLS)
        atlas[r * S:(r + 1) * S, col * S:(col + 1) * S, :3] = np.clip(rgb, 0, 255).astype(np.uint8)
        atlas[r * S:(r + 1) * S, col * S:(col + 1) * S, 3] = np.where(a, 255, 0)
    path = os.path.join(ROOT, "assets", "textures", "charms.png")
    Image.fromarray(atlas, "RGBA").save(path)
    print("wrote", path, len(CHARMS), "charms")


if __name__ == "__main__":
    main()
