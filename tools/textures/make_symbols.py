"""Slot symbol pixel art: 20x20 sprites, shaded and outlined, packed into one atlas.

Each symbol is built from analytic shapes (supersampled, then thresholded to crisp pixels),
shaded with a dithered colour ramp lit from the upper left, then given a dark outline.
Output: assets/textures/symbols.png (N x 20 wide, 20 tall, RGBA). The atlas order must
match the `atlas_index` in each data/symbols/*.tres.

Run:  python3 tools/textures/make_symbols.py
"""
import math
import os

import numpy as np
from PIL import Image

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
S = 20
SS = 4  # supersampling
BAYER = np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]], float) / 16.0

YELLOW = [(96, 64, 8), (160, 116, 16), (220, 176, 32), (250, 220, 72), (255, 248, 168)]
RED = [(70, 8, 12), (132, 16, 20), (196, 32, 32), (236, 76, 60), (255, 160, 140)]
GREEN = [(16, 52, 18), (34, 96, 30), (64, 148, 44), (120, 196, 80)]
BROWN = [(52, 30, 12), (92, 56, 24), (130, 86, 40)]
GOLD = [(84, 52, 8), (148, 100, 16), (212, 160, 32), (244, 208, 80), (255, 244, 180)]
IRON = [(36, 38, 44), (66, 70, 78), (104, 108, 116), (150, 154, 160), (210, 212, 216)]
CYAN = [(10, 50, 80), (20, 100, 150), (40, 170, 210), (120, 224, 240), (230, 255, 255)]
SCLERA = [(120, 112, 92), (176, 168, 136), (220, 214, 180), (250, 246, 220)]
IRIS = [(40, 8, 52), (90, 20, 110), (150, 50, 170), (200, 120, 220)]
OUTLINE = (14, 8, 10)


def grid():
    c = (np.arange(S * SS) + 0.5) / SS
    x, y = np.meshgrid(c, c)
    return x, y


def down(m):
    return m.reshape(S, SS, S, SS).mean(axis=(1, 3)) >= 0.5


def dist_in(mask):
    """Chebyshev-ish distance from the region edge, in pixels."""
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


def shade(mask, colors, light=0.6, spec=None, dither=0.6, bias=0.0):
    d = dist_in(mask)
    dn = d / max(d.max(), 1)
    yy, xx = np.mgrid[0:S, 0:S]
    ys, xs = np.nonzero(mask)
    if len(xs) == 0:
        return np.zeros((S, S, 3))
    cx, cy = xs.mean(), ys.mean()
    span = max(np.ptp(xs), np.ptp(ys), 1)
    directional = -((xx - cx) + (yy - cy)) / span  # brighter toward upper-left
    v = 0.35 + dn * 0.35 + directional * light + bias
    n = len(colors)
    idx = np.clip(np.floor(np.clip(v, 0, 1) * (n - 1) + (BAYER[yy % 4, xx % 4] - 0.5) * dither + 0.5), 0, n - 1)
    out = np.array(colors, float)[idx.astype(int)]
    if spec is not None:
        for (sx, sy) in spec:
            if 0 <= sy < S and 0 <= sx < S and mask[sy, sx]:
                out[sy, sx] = colors[-1]
    return out


def compose(layers):
    """layers: list of (mask, rgb) drawn in order. Returns rgb, alpha with outline."""
    rgb = np.zeros((S, S, 3))
    alpha = np.zeros((S, S), bool)
    for m, col in layers:
        rgb[m] = col[m]
        alpha |= m
    ring = np.zeros_like(alpha)
    for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        ring |= np.roll(np.roll(alpha, dy, 0), dx, 1)
    ring &= ~alpha
    rgb[ring] = OUTLINE
    return rgb, alpha | ring


def ellipse(x, y, cx, cy, rx, ry, rot=0.0):
    c, s = math.cos(rot), math.sin(rot)
    dx, dy = x - cx, y - cy
    u = dx * c + dy * s
    v = -dx * s + dy * c
    return (u / rx) ** 2 + (v / ry) ** 2 <= 1


def capsule(x, y, ax, ay, bx, by, r):
    px, py = x - ax, y - ay
    vx, vy = bx - ax, by - ay
    t = np.clip((px * vx + py * vy) / (vx * vx + vy * vy), 0, 1)
    return (px - vx * t) ** 2 + (py - vy * t) ** 2 <= r * r


def poly(x, y, pts):
    inside = np.zeros(x.shape, bool)
    n = len(pts)
    for i in range(n):
        x1, y1 = pts[i]
        x2, y2 = pts[(i + 1) % n]
        cond = ((y1 > y) != (y2 > y)) & (x < (x2 - x1) * (y - y1) / (y2 - y1 + 1e-9) + x1)
        inside ^= cond
    return inside


def lemon():
    x, y = grid()
    body = down(ellipse(x, y, 10, 11, 7.2, 5.6, -0.45) | ellipse(x, y, 3.6, 14.4, 1.6, 1.3, -0.45)
                | ellipse(x, y, 16.4, 7.6, 1.6, 1.3, -0.45))
    leaf = down(ellipse(x, y, 15.0, 3.6, 3.2, 1.5, 0.5)) & ~body
    return compose([(body, shade(body, YELLOW, spec=[(7, 8), (8, 8)])), (leaf, shade(leaf, GREEN))])


def cherry():
    x, y = grid()
    a = down(ellipse(x, y, 6.5, 14, 4.0, 4.0))
    b = down(ellipse(x, y, 13.5, 13, 4.0, 4.0))
    stem = down(capsule(x, y, 7, 10.5, 11, 3.5, 0.7) | capsule(x, y, 13.5, 9.5, 11, 3.5, 0.7))
    leaf = down(ellipse(x, y, 14.5, 3.5, 3.0, 1.3, -0.3))
    stem &= ~(a | b)
    leaf &= ~stem
    return compose([(stem, shade(stem, BROWN, light=0.2)), (leaf, shade(leaf, GREEN)),
                    (a, shade(a, RED, spec=[(5, 12)])), (b, shade(b, RED, spec=[(12, 11)]))])


def bell():
    x, y = grid()
    # Profile: half-width as a function of height, flaring at the lip.
    t = np.clip((y - 3) / 13.0, 0, 1)
    half = 2.2 + 3.6 * np.sqrt(t) + np.where(y > 13.5, (y - 13.5) * 1.6, 0)
    body = down((y >= 3) & (y <= 16) & (np.abs(x - 10) <= half) | ellipse(x, y, 10, 4, 3.0, 2.0))
    knob = down(ellipse(x, y, 10, 1.9, 1.3, 1.3)) & ~body
    clap = down(ellipse(x, y, 10, 17.6, 1.8, 1.4)) & ~body
    band = body & down((y > 12) & (y < 13.6))
    out = shade(body, GOLD, spec=[(7, 6), (7, 7)])
    out[band] = GOLD[1]
    return compose([(body, out), (knob, shade(knob, GOLD)), (clap, shade(clap, BROWN))])


def horseshoe():
    x, y = grid()
    r = np.sqrt((x - 10) ** 2 + (y - 9) ** 2)
    arc = (r <= 7.6) & (r >= 3.6) & ~((y > 9) & (np.abs(x - 10) < 3.6))
    legs = ((np.abs(x - 4.4) <= 2.0) | (np.abs(x - 15.6) <= 2.0)) & (y >= 9) & (y <= 17.2)
    shoe = down(arc | legs)
    out = shade(shoe, IRON, spec=[(5, 4), (6, 3)])
    holes = np.zeros((S, S), bool)
    for hx, hy in ((4, 12), (4, 15), (15, 12), (15, 15), (6, 5), (13, 5)):
        holes[hy, hx] = True
    out[holes & shoe] = IRON[0]
    return compose([(shoe, out)])


def diamond():
    x, y = grid()
    top = [(5, 5), (15, 5), (18.5, 9), (1.5, 9)]
    bottom = [(1.5, 9), (18.5, 9), (10, 18.5)]
    t = down(poly(x, y, top))
    b = down(poly(x, y, bottom)) & ~t
    gem = t | b
    out = np.zeros((S, S, 3))
    yy, xx = np.mgrid[0:S, 0:S]
    # Facets: bands of fixed brightness give a cut-gem read.
    facet = np.where(t, np.where(xx < 7, 3, np.where(xx < 13, 4, 2)), np.where(xx < 10, 2, 1))
    facet = np.where(b & (np.abs(xx - 10) < 2), 3, facet)
    out[gem] = np.array(CYAN, float)[facet[gem]]
    out[(yy == 9) & gem] = CYAN[0]
    out[(yy == 6) & (xx == 7)] = CYAN[4]
    return compose([(gem, out)])


def seven():
    x, y = grid()
    top = poly(x, y, [(3.5, 2.5), (16.5, 2.5), (16.5, 6.2), (8.0, 18.0), (3.8, 18.0), (11.8, 6.5), (3.5, 6.5)])
    m = down(top)
    out = shade(m, RED, light=0.5, spec=[(5, 3), (6, 3), (7, 3)])
    # Gold inline stripe down the stroke.
    stripe = down(poly(x, y, [(5, 4.0), (15.2, 4.0), (15.2, 4.8), (5, 4.8)]) |
                  capsule(x, y, 14.6, 5.2, 7.0, 16.6, 0.45)) & m
    out[stripe] = GOLD[3]
    return compose([(m, out)])


def eye():
    x, y = grid()
    almond = down(ellipse(x, y, 10, 10, 9.0, 5.6))
    iris = down(ellipse(x, y, 10, 10, 3.8, 3.8)) & almond
    pupil = down(ellipse(x, y, 10, 10, 1.2, 3.0)) & almond
    out = shade(almond, SCLERA, light=0.3)
    rng = np.random.default_rng(7)
    veins = np.zeros((S, S), bool)
    for _ in range(4):
        vx, vy = rng.choice([2, 3, 16, 17]), rng.integers(8, 12)
        for k in range(4):
            veins[int(vy + rng.integers(-1, 2)) % S, int(vx + (k if vx < 10 else -k)) % S] = True
    out[veins & almond & ~iris] = (170, 30, 30)
    ir = shade(iris, IRIS, light=0.4)
    out[iris] = ir[iris]
    out[pupil] = (6, 4, 8)
    out[7, 8] = (255, 255, 255)
    lids = almond & ~down(ellipse(x, y, 10, 10, 8.0, 4.6))
    out[lids] = (90, 20, 60)
    return compose([(almond, out)])


def key():
    x, y = grid()
    bow = down(ellipse(x, y, 6.0, 6.0, 4.6, 4.6)) & ~down(ellipse(x, y, 6.0, 6.0, 2.0, 2.0))
    shaft = down(capsule(x, y, 9.0, 9.0, 16.5, 16.5, 1.25))
    teeth = down(capsule(x, y, 14.2, 16.8, 12.4, 18.6, 1.0) | capsule(x, y, 16.6, 14.4, 18.4, 12.6, 1.0))
    gem = down(ellipse(x, y, 6.0, 6.0, 1.3, 1.3))
    m = bow | shaft | teeth
    out = shade(m, GOLD, light=0.55, spec=[(4, 3), (3, 4)])
    out[gem] = RED[2]
    return compose([(m | gem, np.where(gem[..., None], np.array(RED[2], float), out))])


SYMBOLS = [("lemon", lemon), ("cherry", cherry), ("bell", bell), ("horseshoe", horseshoe),
           ("diamond", diamond), ("seven", seven), ("eye", eye), ("key", key)]


def main():
    atlas = np.zeros((S, S * len(SYMBOLS), 4), np.uint8)
    for i, (name, fn) in enumerate(SYMBOLS):
        rgb, a = fn()
        atlas[:, i * S:(i + 1) * S, :3] = np.clip(rgb, 0, 255).astype(np.uint8)
        atlas[:, i * S:(i + 1) * S, 3] = np.where(a, 255, 0)
    path = os.path.join(ROOT, "assets", "textures", "symbols.png")
    Image.fromarray(atlas, "RGBA").save(path)
    print("wrote", path, [n for n, _ in SYMBOLS])


if __name__ == "__main__":
    main()
