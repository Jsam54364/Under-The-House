"""Low-poly models for Under The House, built in Blender from code.

Every prop is assembled from boxes, cylinders, tubes and quads in a bmesh, UV-mapped by box
projection at a fixed texel density (or explicit 0..1 UVs for signs/screens), placed in the
room, AO-baked into vertex colours with Cycles, then exported to assets/models/*.glb.

Material names are the contract with Godot: res://scripts/core/material_lib.gd turns each
name into a PS1 ShaderMaterial using assets/textures/<name>.png and its own settings.

Run (needs the `bpy` module, e.g. `pip install bpy`):
    python3 tools/blender/build_assets.py

Coordinates are Blender's (Z up). glTF export converts to Godot's Y up:
    Godot (x, y, z) = Blender (x, z, -y)  ->  Blender +Y is Godot -Z ("north").
Every machine is modelled with its front facing Blender -Y, origin at floor centre.
"""
import math
import os
import sys

import bpy  # noqa: E402  (bpy must be imported before bmesh)
import bmesh
from mathutils import Euler, Matrix, Vector

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "assets", "models")

# Metres per texture repeat, per material (texel density ~110-130 px/m).
TILE = {
    "tile_floor": 0.6, "tile_wall": 0.6, "plaster": 0.8, "concrete": 0.8, "metal_rust": 0.5,
    "paint_red": 0.55, "paint_green": 0.55, "paint_black": 0.55, "pipe": 0.4, "chrome": 0.3,
    "brass": 0.55, "wood_dark": 0.5, "wood_light": 0.45, "felt_green": 0.6, "leather": 0.3,
    "vinyl_red": 0.3, "plastic_red": 0.12, "plastic_yellow": 0.12, "plastic_black": 0.15,
    "plastic_white": 0.12, "plastic_green": 0.12, "grate": 0.3, "cardboard": 0.35, "ivory": 0.1,
    "glass_dark": 0.4, "black": 1.0, "white": 1.0,
}

ROOM_HALF = 2.75
ROOM_H = 2.7

# Stations around the stool: (name, bearing degrees clockwise from north, distance).
STATIONS = [
    ("Slots", 0.0, 1.35),
    ("House", 64.0, 2.05),
    ("Blackjack", 122.0, 1.45),
    ("Roulette", 196.0, 1.5),
    ("Poker", 262.0, 1.45),
    ("Shop", 290.0, 2.15),
]


# --------------------------------------------------------------------------- builder

class MB:
    """Accumulates primitives into one bmesh with per-face materials and UVs."""

    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()
        self.uv = self.bm.loops.layers.uv.new("UVMap")
        self.explicit = self.bm.faces.layers.int.new("explicit")
        self.mats = []

    def mi(self, mat):
        if mat not in self.mats:
            self.mats.append(mat)
        return self.mats.index(mat)

    def _tag(self, faces, mat):
        idx = self.mi(mat)
        for f in faces:
            f.material_index = idx
        return faces

    @staticmethod
    def _m(loc=(0, 0, 0), rot=(0, 0, 0), scale=(1, 1, 1)):
        return Matrix.Translation(Vector(loc)) @ Euler(rot).to_matrix().to_4x4() @ Matrix.Diagonal((*scale, 1))

    def box(self, size, loc, mat, rot=(0, 0, 0), bevel=0.0, unit_uv=False):
        before = set(self.bm.faces)
        res = bmesh.ops.create_cube(self.bm, size=1.0, matrix=self._m(loc, rot, size))
        verts = res["verts"]
        if bevel > 0:
            edges = list({e for v in verts for e in v.link_edges})
            bmesh.ops.bevel(self.bm, geom=edges, offset=bevel, segments=1, affect="EDGES", profile=0.5)
        faces = [f for f in self.bm.faces if f not in before]
        self._tag(faces, mat)
        if unit_uv:
            for f in faces:
                self._unit_uv(f)
        return faces

    def cyl(self, r, depth, loc, mat, rot=(0, 0, 0), segs=8, r2=None, caps=True):
        before = set(self.bm.faces)
        bmesh.ops.create_cone(self.bm, cap_ends=caps, cap_tris=False, segments=segs, radius1=r,
                              radius2=r if r2 is None else r2, depth=depth, matrix=self._m(loc, rot))
        return self._tag([f for f in self.bm.faces if f not in before], mat)

    def sphere(self, r, loc, mat, segs=8, rings=5, scale=(1, 1, 1)):
        before = set(self.bm.faces)
        bmesh.ops.create_uvsphere(self.bm, u_segments=segs, v_segments=rings, radius=r,
                                  matrix=self._m(loc, (0, 0, 0), scale))
        return self._tag([f for f in self.bm.faces if f not in before], mat)

    def tube(self, path, r, mat, segs=6, closed=False):
        """Sweep a circle along a polyline (pipes, cords, rings)."""
        pts = [Vector(p) for p in path]
        rings = []
        n = len(pts)
        for i, p in enumerate(pts):
            if closed:
                t = (pts[(i + 1) % n] - pts[i - 1]).normalized()
            elif i == 0:
                t = (pts[1] - p).normalized()
            elif i == n - 1:
                t = (p - pts[i - 1]).normalized()
            else:
                t = ((pts[i + 1] - p).normalized() + (p - pts[i - 1]).normalized()).normalized()
            up = Vector((0, 0, 1)) if abs(t.z) < 0.9 else Vector((1, 0, 0))
            a = t.cross(up).normalized()
            b = t.cross(a).normalized()
            ring = [self.bm.verts.new(p + (a * math.cos(k * 2 * math.pi / segs) + b * math.sin(k * 2 * math.pi / segs)) * r)
                    for k in range(segs)]
            rings.append(ring)
        faces = []
        count = n if closed else n - 1
        for i in range(count):
            r0, r1 = rings[i], rings[(i + 1) % n]
            for k in range(segs):
                faces.append(self.bm.faces.new((r0[k], r0[(k + 1) % segs], r1[(k + 1) % segs], r1[k])))
        if not closed:
            faces.append(self.bm.faces.new(list(reversed(rings[0]))))
            faces.append(self.bm.faces.new(rings[-1]))
        return self._tag(faces, mat)

    def quad(self, corners, mat, uvs=((0, 0), (1, 0), (1, 1), (0, 1)), subdiv=(1, 1), bulge=0.0, normal_push=None):
        """Explicit-UV grid quad. corners: bl, br, tr, tl. bulge pushes the centre along normal_push."""
        bl, br, tr, tl = [Vector(c) for c in corners]
        nx, ny = subdiv
        grid = []
        for j in range(ny + 1):
            row = []
            for i in range(nx + 1):
                u, v = i / nx, j / ny
                p = (bl * (1 - u) + br * u) * (1 - v) + (tl * (1 - u) + tr * u) * v
                if bulge and normal_push is not None:
                    p = p + Vector(normal_push) * bulge * math.sin(u * math.pi) * math.sin(v * math.pi)
                row.append((self.bm.verts.new(p), u, v))
            grid.append(row)
        u0, v0 = uvs[0]
        u1, v1 = uvs[2]
        faces = []
        for j in range(ny):
            for i in range(nx):
                cells = [grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i]]
                f = self.bm.faces.new([c[0] for c in cells])
                f[self.explicit] = 1
                for loop, c in zip(f.loops, cells):
                    loop[self.uv].uv = (u0 + (u1 - u0) * c[1], v0 + (v1 - v0) * c[2])
                faces.append(f)
        return self._tag(faces, mat)

    def poly_prism(self, outline, z0, z1, mat, cap_mat=None, top_uv=None, bot_uv=False):
        """Extrude a 2D outline (x, y) between z0 and z1. top_uv=(minx, miny, maxx, maxy) for planar 0..1 top UVs."""
        bot = [self.bm.verts.new((x, y, z0)) for x, y in outline]
        top = [self.bm.verts.new((x, y, z1)) for x, y in outline]
        n = len(outline)
        sides = [self.bm.faces.new((bot[i], bot[(i + 1) % n], top[(i + 1) % n], top[i])) for i in range(n)]
        self._tag(sides, mat)
        tf = self.bm.faces.new(top)
        bf = self.bm.faces.new(list(reversed(bot)))
        self._tag([tf, bf], cap_mat or mat)
        if top_uv:
            x0, y0, x1, y1 = top_uv
            for face, flip in ((tf, False), (bf, True)) if bot_uv else ((tf, False),):
                face[self.explicit] = 1
                for loop in face.loops:
                    co = loop.vert.co
                    u = (co.x - x0) / (x1 - x0)
                    loop[self.uv].uv = (1 - u if flip else u, (co.y - y0) / (y1 - y0))
        return sides + [tf, bf]

    def _unit_uv(self, f):
        n = f.normal
        ax = max(range(3), key=lambda i: abs(n[i]))
        cos = [l.vert.co for l in f.loops]
        def proj(c):
            if ax == 2:
                return (c.x, c.y)
            if ax == 0:
                return (c.y * (1 if n.x > 0 else -1), c.z)
            return (c.x * (-1 if n.y > 0 else 1), c.z)
        ps = [proj(c) for c in cos]
        us = [p[0] for p in ps]
        vs = [p[1] for p in ps]
        du = max(us) - min(us) or 1
        dv = max(vs) - min(vs) or 1
        for loop, p in zip(f.loops, ps):
            loop[self.uv].uv = ((p[0] - min(us)) / du, (p[1] - min(vs)) / dv)
        f[self.explicit] = 1

    def build(self, parent=None, loc=(0, 0, 0), rot=(0, 0, 0)):
        bm = self.bm
        bm.normal_update()
        for f in bm.faces:
            if f[self.explicit]:
                continue
            mat = self.mats[f.material_index]
            tile = TILE.get(mat, 0.5)
            n = f.normal
            ax = max(range(3), key=lambda i: abs(n[i]))
            for loop in f.loops:
                c = loop.vert.co
                if ax == 2:
                    u, v = c.x, c.y * (1 if n.z > 0 else -1)
                elif ax == 0:
                    u, v = c.y * (1 if n.x > 0 else -1), c.z
                else:
                    u, v = c.x * (-1 if n.y > 0 else 1), c.z
                loop[self.uv].uv = (u / tile, v / tile)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0004)
        me = bpy.data.meshes.new(self.name)
        bm.to_mesh(me)
        bm.free()
        for m in self.mats:
            mat = bpy.data.materials.get(m) or bpy.data.materials.new(m)
            me.materials.append(mat)
        ob = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(ob)
        ob.location = loc
        ob.rotation_euler = rot
        if parent is not None:
            ob.parent = parent
        return ob


def empty(name, loc=(0, 0, 0), rot=(0, 0, 0), parent=None):
    e = bpy.data.objects.new(name, None)
    e.empty_display_size = 0.1
    bpy.context.scene.collection.objects.link(e)
    e.location = loc
    e.rotation_euler = rot
    if parent is not None:
        e.parent = parent
    return e


def colbox(name, size, loc, parent, rot=(0, 0, 0)):
    """Invisible collision box (Godot suffix -convcolonly)."""
    mb = MB(name + "-convcolonly")
    mb.box(size, loc, "black", rot=rot)
    return mb.build(parent)


def ring(cx, cy, z, r, n=12):
    return [(cx + math.cos(i * 2 * math.pi / n) * r, cy + math.sin(i * 2 * math.pi / n) * r, z) for i in range(n)]


# --------------------------------------------------------------------------- props

def build_slots(root):
    b = MB("SlotBody")
    # Base cabinet with chrome kick strip.
    b.box((0.78, 0.62, 0.84), (0, 0, 0.45), "paint_red", bevel=0.012)
    b.box((0.80, 0.64, 0.05), (0, 0, 0.025), "chrome", bevel=0.005)
    # Belly glass with chrome frame.
    b.box((0.62, 0.02, 0.34), (0, -0.312, 0.36), "chrome")
    b.quad([(-0.28, -0.324, 0.21), (0.28, -0.324, 0.21), (0.28, -0.324, 0.51), (-0.28, -0.324, 0.51)], "glass_dark")
    # Coin tray (high, under the button deck, so payouts pile up in view) + chute.
    b.box((0.52, 0.17, 0.02), (0, -0.395, 0.62), "chrome")
    b.box((0.52, 0.02, 0.08), (0, -0.48, 0.65), "chrome", bevel=0.004)
    b.box((0.02, 0.17, 0.08), (-0.25, -0.395, 0.65), "chrome")
    b.box((0.02, 0.17, 0.08), (0.25, -0.395, 0.65), "chrome")
    b.box((0.5, 0.15, 0.015), (0, -0.39, 0.6), "black")
    b.box((0.2, 0.02, 0.09), (0, -0.313, 0.76), "black")
    b.box((0.24, 0.03, 0.02), (0, -0.318, 0.815), "chrome")
    # Button deck.
    b.box((0.80, 0.34, 0.06), (0, -0.17, 0.9), "paint_black", bevel=0.01)
    b.box((0.82, 0.02, 0.05), (0, -0.345, 0.885), "chrome")
    # Angled button console on the deck, facing the player.
    b.box((0.44, 0.19, 0.03), (-0.15, -0.215, 0.96), "paint_black", rot=(0.96, 0, 0), bevel=0.006)
    b.box((0.18, 0.18, 0.08), (0.24, -0.21, 0.93), "hazard", rot=(0.96, 0, 0), bevel=0.008)
    # Arms that hold the two paytable boards.
    for side in (-1, 1):
        for z in (1.12, 1.52):
            b.box((0.3, 0.03, 0.03), (side * 0.53, -0.02, z), "chrome", bevel=0.004)
    # Upper body + screen bezel.
    b.box((0.76, 0.46, 0.72), (0, 0.06, 1.29), "paint_red", bevel=0.012)
    sz0, sz1, sx = 1.03, 1.43, 0.3
    fy = -0.174
    b.box((0.70, 0.05, 0.05), (0, fy - 0.02, sz1 + 0.035), "plastic_black", bevel=0.008)
    b.box((0.70, 0.05, 0.05), (0, fy - 0.02, sz0 - 0.035), "plastic_black", bevel=0.008)
    b.box((0.05, 0.05, 0.47), (-sx - 0.035, fy - 0.02, (sz0 + sz1) / 2), "plastic_black", bevel=0.008)
    b.box((0.05, 0.05, 0.47), (sx + 0.035, fy - 0.02, (sz0 + sz1) / 2), "plastic_black", bevel=0.008)
    # Coin slot plate and a speaker grille under the screen.
    b.box((0.07, 0.02, 0.12), (0.28, fy - 0.005, 0.97), "chrome", bevel=0.004)
    b.box((0.01, 0.01, 0.06), (0.28, fy - 0.016, 0.97), "black")
    for k in range(5):
        b.box((0.3, 0.01, 0.008), (-0.08, fy - 0.004, 0.95 + k * 0.016), "black")
    # Chrome seam between base and upper body.
    b.box((0.80, 0.50, 0.025), (0, 0.06, 0.935), "chrome")
    # Marquee housing + chrome cap.
    b.box((0.84, 0.50, 0.30), (0, 0.04, 1.80), "paint_red", bevel=0.012)
    b.box((0.88, 0.54, 0.035), (0, 0.04, 1.965), "chrome", bevel=0.006)
    b.box((0.88, 0.54, 0.03), (0, 0.04, 1.645), "chrome", bevel=0.006)
    # Lever mount on the right side.
    b.box((0.06, 0.16, 0.2), (0.41, 0.0, 1.06), "chrome", bevel=0.01)
    b.cyl(0.045, 0.05, (0.445, 0.0, 1.06), "chrome", rot=(0, math.pi / 2, 0), segs=10)
    # Bolts.
    for x in (-0.34, 0.34):
        for z in (0.12, 0.56):
            b.cyl(0.012, 0.01, (x, -0.312, z), "chrome", rot=(math.pi / 2, 0, 0), segs=6)
    b.build(root)

    s = MB("Screen")
    s.quad([(-sx, fy, sz0), (sx, fy, sz0), (sx, fy, sz1), (-sx, fy, sz1)], "screen_slots",
           subdiv=(6, 4), bulge=0.018, normal_push=(0, -1, 0))
    s.build(root)
    m = MB("Marquee")
    m.quad([(-0.39, -0.215, 1.683), (0.39, -0.215, 1.683), (0.39, -0.215, 1.917), (-0.39, -0.215, 1.917)], "marquee_slots")
    m.build(root)

    lv = MB("Lever")
    lv.cyl(0.03, 0.04, (0.0, 0, 0), "chrome", rot=(0, math.pi / 2, 0), segs=8)
    lv.tube([(0.02, 0, 0), (0.03, -0.02, 0.18), (0.03, -0.05, 0.42)], 0.016, "chrome", segs=6)
    lv.sphere(0.055, (0.03, -0.05, 0.46), "plastic_red", segs=10, rings=6)
    lv.build(root, loc=(0.47, 0.0, 1.06))

    bc = MB("Beacon")
    bc.cyl(0.07, 0.03, (0, 0, 0.015), "chrome", segs=10)
    bc.sphere(0.06, (0, 0, 0.05), "beacon", segs=10, rings=5, scale=(1, 1, 1.1))
    bc.build(root, loc=(0, 0.04, 1.98))

    # Big square buttons on the console (CloverPit-style): buy a FULL or SHORT spin
    # package at the start of a round, then SPIN.
    for name, x, size, cap in (("BtnFull", -0.27, 0.13, "btn_full"), ("BtnShort", -0.1, 0.13, "btn_short"),
                               ("BtnSpin", 0.24, 0.14, "btn_spin")):
        bt = MB(name)
        hs = size / 2
        bt.box((size + 0.02, size + 0.02, 0.012), (0, 0, -0.02), "hazard" if name != "BtnSpin" else "chrome")
        bt.box((size, size, 0.035), (0, 0, 0.0), "paint_black", bevel=0.006)
        bt.quad([(-hs + 0.004, -hs + 0.004, 0.0215), (hs - 0.004, -hs + 0.004, 0.0215), (hs - 0.004, hs - 0.004, 0.0215),
                 (-hs + 0.004, hs - 0.004, 0.0215)], cap)
        # Sit on the console surface: offset along the tilted normal (0, -sin, cos).
        cy, cz, h = (-0.215, 0.96, 0.041) if name != "BtnSpin" else (-0.21, 0.93, 0.066)
        bt.build(root, loc=(x, cy - math.sin(0.96) * h, cz + math.cos(0.96) * h), rot=(0.96, 0, 0))

    # Paytable boards on angled wings: symbols (left) and patterns (right), like a
    # casino's glowing info panels. Screens get live CRT textures in Godot.
    for name, side, mat in (("SymbolsBoard", -1, "screen_symbols"), ("PatternsBoard", 1, "screen_patterns")):
        bd = MB(name)
        bw, bh = 0.5, 0.69
        bd.box((bw + 0.07, 0.05, bh + 0.08), (0, 0.03, 0), "paint_black", bevel=0.01)
        bd.box((bw + 0.09, 0.03, 0.03), (0, -0.0, bh / 2 + 0.045), "chrome", bevel=0.004)
        bd.box((bw + 0.09, 0.03, 0.03), (0, -0.0, -bh / 2 - 0.045), "chrome", bevel=0.004)
        bd.box((0.03, 0.03, bh + 0.12), (-bw / 2 - 0.045, -0.0, 0), "chrome", bevel=0.004)
        bd.box((0.03, 0.03, bh + 0.12), (bw / 2 + 0.045, -0.0, 0), "chrome", bevel=0.004)
        for x in (-bw / 2 - 0.045, bw / 2 + 0.045):
            for z in (-bh / 2 - 0.045, bh / 2 + 0.045):
                bd.sphere(0.022, (x, -0.01, z), "bulb", segs=6, rings=3)
        bd.quad([(-bw / 2, -0.006, -bh / 2), (bw / 2, -0.006, -bh / 2), (bw / 2, -0.006, bh / 2), (-bw / 2, -0.006, bh / 2)], mat)
        bd.build(root, loc=(side * 0.86, -0.18, 1.34), rot=(0, 0, -side * 0.6))
        # Charm shelf hanging under the board on two rods: four charms each side. Its own
        # object, so the board's tap box doesn't swallow taps on the charms.
        sz = -0.56
        sh = MB(name.replace("Board", "Shelf"))
        for x in (-0.27, 0.27):
            sh.box((0.016, 0.016, 0.15), (x, 0.0, -0.475), "chrome")
        sh.box((0.6, 0.14, 0.022), (0, -0.05, sz), "wood_dark", bevel=0.004)
        sh.box((0.61, 0.012, 0.03), (0, -0.122, sz - 0.002), "brass", bevel=0.003)
        sh.box((0.6, 0.012, 0.05), (0, 0.016, sz + 0.03), "wood_dark")
        sh.build(root, loc=(side * 0.86, -0.18, 1.34), rot=(0, 0, -side * 0.6))
        rz = -side * 0.6
        for k, lx in enumerate((-0.2, -0.067, 0.067, 0.2)):
            ly, lz = -0.055, sz + 0.011
            wx = side * 0.86 + lx * math.cos(rz) - ly * math.sin(rz)
            wy = -0.18 + lx * math.sin(rz) + ly * math.cos(rz)
            idx = k + (0 if side < 0 else 4)
            empty("CharmSlot%d" % idx, (wx, wy, 1.34 + lz), rot=(0, 0, rz), parent=root)

    empty("CoinSpawn", (0, -0.33, 0.76), parent=root)
    # Collision for coins: tray floor, lips and the cabinet front.
    colbox("TrayFloor", (0.52, 0.17, 0.04), (0, -0.395, 0.61), root)
    colbox("TrayLipF", (0.52, 0.02, 0.14), (0, -0.48, 0.68), root)
    colbox("TrayLipL", (0.02, 0.17, 0.14), (-0.25, -0.395, 0.68), root)
    colbox("TrayLipR", (0.02, 0.17, 0.14), (0.25, -0.395, 0.68), root)
    colbox("Cabinet", (0.78, 0.62, 0.9), (0, 0, 0.45), root)


def build_house(root):
    b = MB("HouseBody")
    # Pedestal with claw feet.
    b.box((0.78, 0.62, 0.62), (0, 0.05, 0.36), "paint_black", bevel=0.015)
    b.box((0.84, 0.68, 0.05), (0, 0.05, 0.69), "brass", bevel=0.008)
    b.box((0.84, 0.68, 0.06), (0, 0.05, 0.05), "brass", bevel=0.008)
    for x in (-0.36, 0.36):
        for y in (-0.24, 0.34):
            b.sphere(0.06, (x, y, 0.04), "brass", segs=8, rings=4)
    # Body with a sloped key deck (the register keys).
    b.box((1.04, 0.64, 0.5), (0, 0.06, 0.97), "brass", bevel=0.015)
    deck = [(-0.5, -0.26), (0.5, -0.26), (0.5, -0.02), (-0.5, -0.02)]
    b.poly_prism([(x, y) for x, y in deck], 1.18, 1.22, "brass")
    b.box((1.0, 0.26, 0.06), (0, -0.16, 1.24), "paint_black", rot=(-0.35, 0, 0))
    for col in range(9):
        b.cyl(0.026, 0.025, (-0.4 + col * 0.1, -0.1, 1.29), "ivory", rot=(-0.35, 0, 0), segs=8)
    # Recessed neck behind the jaw drawer, then the head.
    b.box((0.96, 0.44, 0.28), (0, 0.16, 1.33), "brass", bevel=0.01)
    b.box((1.0, 0.62, 0.62), (0, 0.1, 1.76), "brass", bevel=0.02)
    # Mouth cavity + upper teeth.
    b.box((0.76, 0.06, 0.16), (0, -0.2, 1.53), "black")
    for i in range(10):
        x = -0.33 + i * 0.0733
        b.box((0.058, 0.04, 0.075 - abs(i - 4.5) * 0.004), (x, -0.22, 1.578), "ivory", bevel=0.006)
    b.box((0.82, 0.05, 0.035), (0, -0.215, 1.625), "chrome", bevel=0.006)  # upper lip
    # Eye sockets (chrome rims) and brows.
    for x in (-0.25, 0.25):
        b.cyl(0.14, 0.05, (x, -0.205, 1.86), "chrome", rot=(math.pi / 2, 0, 0), segs=12)
        b.box((0.3, 0.05, 0.04), (x, -0.215, 2.02), "chrome", rot=(0, 0.28 if x < 0 else -0.28, 0), bevel=0.006)
    # Nose: a coin slot.
    b.box((0.09, 0.04, 0.15), (0, -0.215, 1.72), "chrome", bevel=0.008)
    b.box((0.012, 0.02, 0.1), (0, -0.237, 1.72), "black")

    # Forehead CRT housing (big enough to read at 240p).
    b.box((0.9, 0.46, 0.5), (0, 0.12, 2.31), "brass", bevel=0.015)
    b.box((0.78, 0.04, 0.45), (0, -0.115, 2.31), "plastic_black", bevel=0.01)
    # Crown sign with two bulbs.
    b.box((0.86, 0.06, 0.16), (0, 0.12, 2.64), "brass", bevel=0.01)
    b.quad([(-0.4, 0.085, 2.57), (0.4, 0.085, 2.57), (0.4, 0.085, 2.71), (-0.4, 0.085, 2.71)], "plate_house")
    for x in (-0.47, 0.47):
        b.sphere(0.035, (x, 0.12, 2.68), "bulb", segs=8, rings=4)
    # Rivets around the head.
    for x in (-0.46, 0.46):
        for z in (1.5, 1.7, 1.9, 2.02):
            b.cyl(0.012, 0.012, (x, -0.21, z), "chrome", rot=(math.pi / 2, 0, 0), segs=6)
    b.build(root)

    for name, x in (("EyeL", -0.25), ("EyeR", 0.25)):
        e = MB(name)
        e.cyl(0.115, 0.02, (0, 0, 0), "eye_glow", rot=(math.pi / 2, 0, 0), segs=12)
        # Front face of the eye gets explicit planar UVs for the slit pupil.
        e.quad([(-0.115, -0.0105, -0.115), (0.115, -0.0105, -0.115), (0.115, -0.0105, 0.115), (-0.115, -0.0105, 0.115)],
               "eye_glow")
        e.build(root, loc=(x, -0.225, 1.86))

    jaw = MB("Jaw")
    # Hinged at the back of the mouth: a cash drawer with lower teeth.
    jaw.box((0.78, 0.36, 0.09), (0, -0.14, -0.02), "brass", bevel=0.01)
    jaw.box((0.8, 0.04, 0.05), (0, -0.33, -0.015), "chrome", bevel=0.006)
    for i in range(9):
        x = -0.3 + i * 0.075
        jaw.box((0.055, 0.035, 0.06), (x, -0.3, 0.045), "ivory", bevel=0.006)
    jaw.box((0.12, 0.02, 0.03), (0, -0.355, -0.02), "chrome")
    jaw.build(root, loc=(0, -0.0, 1.45))

    # Three big register keys standing up on the front of the deck, tilted to face you.
    # Angled console with three big buttons: DEPOSIT, HALF, PAY.
    ledge = MB("KeyLedge")
    ledge.box((1.0, 0.26, 0.05), (0, -0.36, 1.24), "paint_black", rot=(0.96, 0, 0), bevel=0.01)
    ledge.box((1.04, 0.08, 0.04), (0, -0.33, 1.13), "brass", bevel=0.008)
    ledge.box((0.1, 0.24, 0.24), (0.54, -0.12, 1.12), "brass", bevel=0.015)
    ledge.build(root)
    for name, x, size, cap in (("KeyAll", -0.3, 0.22, "btn_deposit"), ("KeyHalf", 0.0, 0.17, "btn_half"),
                               ("KeyPay", 0.3, 0.22, "btn_pay")):
        k = MB(name)
        hs = size / 2
        k.box((size + 0.03, size + 0.03, 0.014), (0, 0, -0.022), "hazard")
        k.box((size, size, 0.04), (0, 0, 0), "paint_black", bevel=0.008)
        k.quad([(-hs + 0.005, -hs + 0.005, 0.0245), (hs - 0.005, -hs + 0.005, 0.0245), (hs - 0.005, hs - 0.005, 0.0245),
                (-hs + 0.005, hs - 0.005, 0.0245)], cap)
        h = 0.025 + 0.029
        k.build(root, loc=(x, -0.36 - math.sin(0.96) * h, 1.24 + math.cos(0.96) * h), rot=(0.96, 0, 0))

    # Big crank on the right flank, brought forward so you can see it from the stool.
    # Big crank on the right, facing you: turn it to end the round.
    mount = MB("CrankMount")
    mount.box((0.3, 0.1, 0.3), (0.68, -0.2, 1.3), "brass", bevel=0.015)
    mount.box((0.3, 0.04, 0.08), (0.68, -0.27, 1.5), "brass", bevel=0.006)
    mount.quad([(0.535, -0.292, 1.465), (0.825, -0.292, 1.465), (0.825, -0.292, 1.535), (0.535, -0.292, 1.535)], "plate_end")
    mount.build(root)
    cr = MB("Crank")
    cr.cyl(0.075, 0.05, (0.0, 0, 0), "chrome", rot=(math.pi / 2, 0, 0), segs=12)
    cr.box((0.05, 0.035, 0.32), (0.0, -0.03, -0.14), "chrome", bevel=0.008)
    cr.cyl(0.04, 0.16, (0.0, -0.11, -0.28), "plastic_red", rot=(math.pi / 2, 0, 0), segs=10)
    cr.sphere(0.045, (0.0, -0.19, -0.28), "plastic_red", segs=8, rings=4)
    cr.build(root, loc=(0.68, -0.28, 1.3))

    s = MB("Screen")
    s.quad([(-0.35, -0.142, 2.115), (0.35, -0.142, 2.115), (0.35, -0.142, 2.505), (-0.35, -0.142, 2.505)], "screen_house",
           subdiv=(6, 3), bulge=0.012, normal_push=(0, -1, 0))
    s.build(root)
    empty("MouthTarget", (0, -0.25, 1.53), parent=root)
    empty("SpeechAnchor", (0, -0.3, 2.0), parent=root)


def build_stool(root):
    b = MB("Stool")
    b.cyl(0.21, 0.07, (0, 0, 0.66), "vinyl_red", segs=12)
    b.cyl(0.19, 0.03, (0, 0, 0.71), "vinyl_red", r2=0.16, segs=12)
    b.cyl(0.17, 0.03, (0, 0, 0.615), "chrome", segs=12)
    b.cyl(0.03, 0.56, (0, 0, 0.32), "chrome", segs=8)
    for k in range(3):
        a = k * 2 * math.pi / 3
        b.tube([(0, 0, 0.56), (math.cos(a) * 0.28, math.sin(a) * 0.28, 0.01)], 0.014, "chrome", segs=5)
        b.cyl(0.03, 0.02, (math.cos(a) * 0.28, math.sin(a) * 0.28, 0.01), "plastic_black", segs=6)
    b.tube(ring(0, 0, 0.26, 0.17, 12), 0.01, "chrome", segs=5, closed=True)
    b.build(root)


def build_blackjack(root):
    b = MB("TableBody")
    # Half-round table: curved edge toward the player (-Y), dealer side flat at +Y.
    R = 0.92
    n = 14
    outline = [(R * math.cos(math.pi + i * math.pi / n), 0.22 + R * math.sin(math.pi + i * math.pi / n)) for i in range(n + 1)]
    b.poly_prism(outline, 0.76, 0.8, "wood_dark", cap_mat="felt_green", top_uv=(-R, -0.7, R, 0.22))
    # Apron under the curve.
    apron = [(x * 0.92, 0.22 + (y - 0.22) * 0.92) for x, y in outline]
    b.poly_prism(apron, 0.62, 0.76, "wood_dark")
    # Padded leather rail around the curve.
    rail = [(x * 1.02, 0.22 + (y - 0.22) * 1.02, 0.805) for x, y in outline]
    b.tube(rail, 0.045, "leather", segs=6)
    # Pedestals.
    for x in (-0.45, 0.45):
        b.box((0.12, 0.3, 0.62), (x, -0.05, 0.31), "paint_black", bevel=0.01)
        b.box((0.3, 0.45, 0.04), (x, -0.05, 0.02), "chrome", bevel=0.005)
    # Chip tray, card shoe, discard holder.
    b.box((0.54, 0.13, 0.03), (0, 0.13, 0.815), "chrome", bevel=0.004)
    cols = ["plastic_red", "plastic_black", "plastic_white", "plastic_green", "plastic_yellow"]
    for i, c in enumerate(cols):
        for k in range(3 + (i % 3)):
            b.cyl(0.022, 0.009, (-0.2 + i * 0.1, 0.13, 0.835 + k * 0.009), c, segs=8)
    b.box((0.14, 0.22, 0.09), (0.6, 0.05, 0.845), "wood_dark", rot=(0, 0, 0.5), bevel=0.01)
    b.box((0.12, 0.02, 0.06), (0.575, -0.04, 0.85), "plastic_black", rot=(0, 0, 0.5))
    b.box((0.1, 0.14, 0.1), (-0.62, 0.05, 0.85), "glass_dark", rot=(0, 0, -0.5), bevel=0.006)
    b.build(root)

    # Hollis, the wooden automaton dealer.
    d = MB("HollisBody")
    d.cyl(0.17, 0.95, (0, 0.55, 0.47), "wood_dark", segs=10)
    d.cyl(0.24, 0.05, (0, 0.55, 0.025), "brass", segs=10)
    d.box((0.44, 0.26, 0.52), (0, 0.55, 1.21), "wood_light", bevel=0.03)
    d.box((0.42, 0.04, 0.36), (0, 0.415, 1.17), "paint_red", bevel=0.01)  # vest
    for z in (1.05, 1.13, 1.21):
        d.cyl(0.012, 0.01, (0, 0.392, z), "brass", rot=(math.pi / 2, 0, 0), segs=6)
    d.box((0.16, 0.03, 0.1), (0, 0.405, 1.42), "plastic_white")  # collar
    d.box((0.06, 0.03, 0.05), (-0.045, 0.39, 1.41), "plastic_black", rot=(0, 0.4, 0))
    d.box((0.06, 0.03, 0.05), (0.045, 0.39, 1.41), "plastic_black", rot=(0, -0.4, 0))
    d.cyl(0.05, 0.08, (0, 0.55, 1.5), "wood_dark", segs=8)  # neck
    for x in (-0.25, 0.25):
        d.sphere(0.07, (x, 0.55, 1.4), "brass", segs=8, rings=4)
    d.build(root)

    h = MB("HollisHead")
    h.box((0.25, 0.23, 0.27), (0, 0, 0.16), "wood_light", bevel=0.025)
    h.quad([(-0.11, -0.1175, 0.04), (0.11, -0.1175, 0.04), (0.11, -0.1175, 0.27), (-0.11, -0.1175, 0.27)], "dealer_face")
    # Green dealer's eyeshade + band.
    h.box((0.27, 0.25, 0.04), (0, 0, 0.29), "plastic_green", bevel=0.005)
    h.box((0.28, 0.14, 0.012), (0, -0.17, 0.27), "plastic_green", rot=(-0.3, 0, 0))
    for x in (-0.135, 0.135):
        h.cyl(0.025, 0.02, (x, 0, 0.15), "brass", rot=(0, math.pi / 2, 0), segs=6)
    h.build(root, loc=(0, 0.55, 1.53))

    for name, side in (("HollisArmL", -1), ("HollisArmR", 1)):
        a = MB(name)
        a.box((0.09, 0.09, 0.3), (0, 0, -0.15), "wood_light", bevel=0.015)
        a.sphere(0.05, (0, 0, -0.31), "brass", segs=8, rings=4)
        a.box((0.08, 0.28, 0.08), (0, -0.14, -0.34), "wood_light", bevel=0.015)
        a.box((0.1, 0.1, 0.05), (0, -0.31, -0.34), "wood_light", bevel=0.015)
        a.box((0.1, 0.02, 0.04), (0, -0.395, -0.33), "plastic_white")  # card between fingers
        a.build(root, loc=(side * 0.27, 0.55, 1.4), rot=(0.25, 0, -side * 0.1))

    sign = MB("OutOfOrder")
    sign.quad([(-0.17, 0.375, 1.0), (0.17, 0.375, 1.0), (0.17, 0.375, 1.17), (-0.17, 0.375, 1.17)], "sign_out_of_order")
    sign.tube([(-0.12, 0.38, 1.16), (0, 0.39, 1.38), (0.12, 0.38, 1.16)], 0.004, "black", segs=3)
    sign.build(root)

    m = MB("Marquee")
    m.box((0.82, 0.08, 0.28), (0, 0.95, 1.9), "wood_dark", bevel=0.01)
    m.quad([(-0.38, 0.905, 1.775), (0.38, 0.905, 1.775), (0.38, 0.905, 2.025), (-0.38, 0.905, 2.025)], "marquee_blackjack")
    m.box((0.03, 0.03, 0.8), (-0.36, 0.97, 1.4), "chrome")
    m.box((0.03, 0.03, 0.8), (0.36, 0.97, 1.4), "chrome")
    m.build(root)


def build_roulette(root):
    b = MB("RouletteBody")
    W, D = 1.7, 0.92
    b.box((W, D, 0.08), (0, 0, 0.78), "wood_dark", bevel=0.012)
    b.box((W - 0.12, D - 0.12, 0.08), (0, 0, 0.66), "paint_black", bevel=0.01)
    # Layout felt on the right, wheel bowl on the left.
    b.quad([(-0.22, -0.36, 0.822), (0.78, -0.36, 0.822), (0.78, 0.36, 0.822), (-0.22, 0.36, 0.822)], "roulette_layout")
    b.tube([(-0.84, -0.44, 0.84), (0.84, -0.44, 0.84), (0.84, 0.44, 0.84), (-0.84, 0.44, 0.84)], 0.03, "leather",
           segs=5, closed=True)
    for x in (-0.72, 0.72):
        for y in (-0.36, 0.36):
            b.box((0.08, 0.08, 0.62), (x, y, 0.31), "paint_black", bevel=0.01)
            b.cyl(0.06, 0.03, (x, y, 0.015), "brass", segs=8)
    # Wheel bowl.
    b.cyl(0.36, 0.1, (-0.5, 0, 0.87), "wood_dark", segs=16)
    b.tube(ring(-0.5, 0, 0.925, 0.35, 16), 0.018, "chrome", segs=5, closed=True)
    b.cyl(0.31, 0.02, (-0.5, 0, 0.9), "chrome", segs=16)
    b.build(root)

    wh = MB("Wheel")
    wh.cyl(0.29, 0.03, (0, 0, 0), "wood_dark", segs=16)
    pts = [(math.cos(i * 2 * math.pi / 16) * 0.285, math.sin(i * 2 * math.pi / 16) * 0.285) for i in range(16)]
    wh.poly_prism(pts, 0.015, 0.018, "wood_dark", cap_mat="roulette_wheel", top_uv=(-0.29, -0.29, 0.29, 0.29))
    wh.cyl(0.035, 0.08, (0, 0, 0.05), "brass", r2=0.012, segs=8)
    for k in range(4):
        a = k * math.pi / 2
        wh.tube([(0, 0, 0.07), (math.cos(a) * 0.08, math.sin(a) * 0.08, 0.075)], 0.006, "brass", segs=4)
        wh.sphere(0.012, (math.cos(a) * 0.085, math.sin(a) * 0.085, 0.075), "brass", segs=6, rings=3)
    wh.build(root, loc=(-0.5, 0, 0.93))
    ball = MB("Ball")
    ball.sphere(0.014, (0, 0, 0), "plastic_white", segs=6, rings=4)
    ball.build(root, loc=(-0.5 + 0.25, 0, 0.955))

    sign = MB("OutOfOrder")
    sign.quad([(-0.66, -0.1, 0.95), (-0.34, -0.1, 0.95), (-0.34, 0.0, 1.11), (-0.66, 0.0, 1.11)], "sign_out_of_order")
    sign.build(root)

    m = MB("Marquee")
    m.box((0.06, 0.06, 1.2), (0.86, 0.4, 0.6 + 0.6), "chrome")
    m.box((0.8, 0.08, 0.26), (0.5, 0.4, 1.9), "paint_black", bevel=0.01)
    m.quad([(0.12, 0.355, 1.785), (0.88, 0.355, 1.785), (0.88, 0.355, 2.015), (0.12, 0.355, 2.015)], "marquee_roulette")
    m.build(root)
    empty("CameraTarget", (0.1, 0, 0.82), parent=root)


def build_poker(root):
    b = MB("PokerBody")
    b.box((0.7, 0.6, 0.82), (0, 0, 0.44), "paint_green", bevel=0.012)
    b.box((0.72, 0.62, 0.05), (0, 0, 0.025), "chrome", bevel=0.005)
    b.box((0.74, 0.36, 0.06), (0, -0.16, 0.88), "paint_black", bevel=0.01)
    b.box((0.76, 0.02, 0.07), (0, -0.335, 0.88), "chrome")
    for i in range(5):
        b.box((0.075, 0.05, 0.022), (-0.24 + i * 0.12, -0.25, 0.92), "plastic_yellow", bevel=0.006)
    b.box((0.1, 0.06, 0.024), (0.0, -0.15, 0.92), "plastic_red", bevel=0.008)
    # Slanted upper body: build as a prism along X.
    prof = [(-0.3, 0.86), (0.3, 0.86), (0.3, 1.66), (-0.12, 1.66)]  # (y, z) profile
    v0 = [b.bm.verts.new((-0.34, y, z)) for y, z in prof]
    v1 = [b.bm.verts.new((0.34, y, z)) for y, z in prof]
    faces = [b.bm.faces.new((v0[i], v0[(i + 1) % 4], v1[(i + 1) % 4], v1[i])) for i in range(4)]
    faces += [b.bm.faces.new(list(reversed(v0))), b.bm.faces.new(v1)]
    b._tag(faces, "paint_green")
    # Screen on the slanted face (from (y=-0.3,z=0.86) to (y=-0.12,z=1.66)).
    def slant(t, inset=0.0):
        y = -0.3 + (0.18) * t
        z = 0.86 + 0.8 * t
        return y - inset, z
    y0, z0 = slant(0.22, 0.012)
    y1, z1 = slant(0.72, 0.012)
    b.quad([(-0.32, y0 - 0.005, z0 - 0.02), (0.32, y0 - 0.005, z0 - 0.02), (0.32, y1 - 0.005, z1 + 0.02), (-0.32, y1 - 0.005, z1 + 0.02)],
           "plastic_black")
    sc = MB("Screen")
    sc.quad([(-0.27, y0 - 0.008, z0), (0.27, y0 - 0.008, z0), (0.27, y1 - 0.008, z1), (-0.27, y1 - 0.008, z1)], "screen_poker",
            subdiv=(4, 3), bulge=0.01, normal_push=(0, -0.97, 0.22))
    sc.build(root)
    # Topper marquee.
    b.box((0.74, 0.34, 0.26), (0, 0.06, 1.8), "paint_green", bevel=0.012)
    b.box((0.78, 0.38, 0.03), (0, 0.06, 1.945), "chrome", bevel=0.005)
    b.build(root)
    m = MB("Marquee")
    m.quad([(-0.35, -0.116, 1.69), (0.35, -0.116, 1.69), (0.35, -0.116, 1.91), (-0.35, -0.116, 1.91)], "marquee_poker")
    m.build(root)
    sign = MB("OutOfOrder")
    sign.quad([(-0.16, -0.36, 0.5), (0.16, -0.36, 0.5), (0.16, -0.36, 0.66), (-0.16, -0.36, 0.66)], "sign_out_of_order")
    sign.build(root)


def build_shop(root):
    """CURIOS: a teal vending cabinet with four lit niches of charms behind a chrome
    frame, a BUY button under each, a REROLL button and a pickup flap."""
    b = MB("ShopBody")
    b.box((0.88, 0.56, 0.06), (0, 0, 0.03), "chrome", bevel=0.005)
    b.box((0.84, 0.52, 0.82), (0, 0, 0.47), "paint_teal", bevel=0.012)
    # Pickup flap with a chrome frame.
    b.box((0.44, 0.02, 0.2), (-0.12, -0.262, 0.3), "chrome", bevel=0.004)
    b.quad([(-0.32, -0.274, 0.22), (0.08, -0.274, 0.22), (0.08, -0.274, 0.38), (-0.32, -0.274, 0.38)], "glass_dark")
    b.box((0.16, 0.02, 0.03), (-0.12, -0.282, 0.36), "chrome", bevel=0.004)
    # Ticket slot plate.
    b.box((0.09, 0.02, 0.16), (0.3, -0.262, 0.32), "chrome", bevel=0.004)
    b.box((0.012, 0.012, 0.08), (0.3, -0.274, 0.34), "black")
    # Angled console for the BUY buttons.
    b.box((0.84, 0.2, 0.04), (0, -0.2, 0.9), "paint_black", rot=(0.96, 0, 0), bevel=0.006)
    # Display section: side walls, back velvet, niche floor and dividers.
    b.box((0.03, 0.5, 0.66), (-0.405, 0.0, 1.3), "paint_teal", bevel=0.006)
    b.box((0.03, 0.5, 0.66), (0.405, 0.0, 1.3), "paint_teal", bevel=0.006)
    b.box((0.84, 0.04, 0.66), (0, 0.23, 1.3), "paint_teal")
    b.quad([(-0.39, 0.205, 0.98), (0.39, 0.205, 0.98), (0.39, 0.205, 1.62), (-0.39, 0.205, 1.62)], "velvet",
           uvs=((0, 0), (0, 0), (3.0, 2.5), (0, 0)))
    b.box((0.84, 0.48, 0.03), (0, -0.01, 0.985), "velvet", unit_uv=True)
    b.box((0.84, 0.48, 0.03), (0, -0.01, 1.625), "paint_teal")
    b.box((0.86, 0.035, 0.035), (0, -0.255, 1.625), "chrome", bevel=0.005)
    b.box((0.86, 0.035, 0.035), (0, -0.255, 0.985), "chrome", bevel=0.005)
    xs = [-0.3075, -0.1025, 0.1025, 0.3075]
    for x in (-0.41, -0.205, 0.0, 0.205, 0.41):
        b.box((0.016, 0.46, 0.64), (x, -0.02, 1.3), "chrome" if abs(x) < 0.4 else "paint_teal")
        b.box((0.03, 0.03, 0.66), (x, -0.255, 1.3), "chrome", bevel=0.004)
    for x in xs:
        b.box((0.11, 0.09, 0.03), (x, -0.06, 1.015), "wood_dark", bevel=0.004)
        b.box((0.12, 0.01, 0.012), (x, -0.106, 1.02), "brass")
        b.quad([(x - 0.065, -0.274, 0.952), (x + 0.065, -0.274, 0.952), (x + 0.065, -0.274, 1.0), (x - 0.065, -0.274, 1.0)],
               "price_card")
        b.sphere(0.018, (x, -0.17, 1.59), "bulb", segs=6, rings=3)
        b.cyl(0.025, 0.02, (x, -0.17, 1.605), "chrome", segs=6)
    # Marquee housing.
    b.box((0.9, 0.52, 0.32), (0, 0.0, 1.8), "paint_teal", bevel=0.012)
    b.box((0.94, 0.56, 0.035), (0, 0.0, 1.975), "chrome", bevel=0.006)
    b.box((0.94, 0.56, 0.03), (0, 0.0, 1.645), "chrome", bevel=0.006)
    b.build(root)
    m = MB("ShopMarquee")
    m.quad([(-0.42, -0.264, 1.675), (0.42, -0.264, 1.675), (0.42, -0.264, 1.925), (-0.42, -0.264, 1.925)], "marquee_shop")
    m.build(root)
    sign = MB("ShopSign")
    sign.quad([(-0.4, -0.2635, 0.58), (-0.2, -0.2635, 0.58), (-0.2, -0.2635, 0.68), (-0.4, -0.2635, 0.68)], "sign_no_refunds")
    sign.build(root)
    for i, x in enumerate(xs):
        empty("ShopSlot%d" % i, (x, -0.06, 1.03), parent=root)
        empty("PriceTag%d" % i, (x, -0.279, 0.976), parent=root)
        bt = MB("BtnBuy%d" % i)
        size = 0.12
        hs = size / 2
        bt.box((size + 0.02, size + 0.02, 0.012), (0, 0, -0.02), "hazard")
        bt.box((size, size, 0.035), (0, 0, 0.0), "paint_black", bevel=0.006)
        bt.quad([(-hs + 0.004, -hs + 0.004, 0.0215), (hs - 0.004, -hs + 0.004, 0.0215), (hs - 0.004, hs - 0.004, 0.0215),
                 (-hs + 0.004, hs - 0.004, 0.0215)], "btn_buy")
        h = 0.041
        bt.build(root, loc=(x, -0.2 - math.sin(0.96) * h, 0.9 + math.cos(0.96) * h), rot=(0.96, 0, 0))
    # REROLL: a big button on the front of the cabinet, facing you.
    rr = MB("BtnReroll")
    size = 0.15
    hs = size / 2
    rr.box((size + 0.024, size + 0.024, 0.012), (0, 0, -0.02), "chrome")
    rr.box((size, size, 0.035), (0, 0, 0.0), "paint_black", bevel=0.006)
    rr.quad([(-hs + 0.004, -hs + 0.004, 0.0215), (hs - 0.004, -hs + 0.004, 0.0215), (hs - 0.004, hs - 0.004, 0.0215),
             (-hs + 0.004, hs - 0.004, 0.0215)], "btn_reroll")
    rr.build(root, loc=(0.24, -0.29, 0.62), rot=(math.pi / 2, 0, 0))
    empty("RerollTag", (0.24, -0.27, 0.735), parent=root)
    colbox("ShopCol", (0.84, 0.52, 1.95), (0, 0, 0.98), root)


def build_room(root):
    H, R = ROOM_H, ROOM_HALF
    f = MB("Floor")
    f.quad([(-R, -R, 0), (R, -R, 0), (R, R, 0), (-R, R, 0)], "tile_floor", uvs=((0, 0), (0, 0), (2 * R / 0.6, 2 * R / 0.6), (0, 0)),
           subdiv=(22, 22))
    f.build(root)
    colbox("FloorCol", (2 * R, 2 * R, 0.2), (0, 0, -0.1), root)

    w = MB("Walls")
    tile_top = 1.2
    walls = [  # (bl, br, normal-facing-in) as corners on the floor, walking clockwise seen from above
        ((-R, R), (R, R)),    # north wall, faces -Y
        ((R, R), (R, -R)),    # east wall, faces -X
        ((R, -R), (-R, -R)),  # south wall, faces +Y
        ((-R, -R), (-R, R)),  # west wall, faces +X
    ]
    for (ax, ay), (bx, by) in walls:
        length = math.hypot(bx - ax, by - ay)
        nx = int(length / 0.25)
        w.quad([(ax, ay, 0), (bx, by, 0), (bx, by, tile_top), (ax, ay, tile_top)], "tile_wall",
               uvs=((0, 0), (0, 0), (length / 0.6, tile_top / 0.6), (0, 0)), subdiv=(nx, 5))
        w.quad([(ax, ay, tile_top), (bx, by, tile_top), (bx, by, H), (ax, ay, H)], "plaster",
               uvs=((0, tile_top / 0.8), (0, 0), (length / 0.8, H / 0.8), (0, 0)), subdiv=(nx, 6))
    w.build(root)
    # Fix wall quads' UV origin: quad() interpolates uvs[0] -> uvs[2]; that is what we want.

    trim = MB("WallTrim")
    for (ax, ay), (bx, by) in walls:
        cx, cy = (ax + bx) / 2, (ay + by) / 2
        horizontal = abs(by - ay) < 0.01
        size = (2 * R, 0.05, 0.05) if horizontal else (0.05, 2 * R, 0.05)
        inset = Vector((-cx, -cy, 0)).normalized() * 0.02
        trim.box(size, (cx + inset.x, cy + inset.y, tile_top + 0.02), "tile_wall")
        size_b = (2 * R, 0.04, 0.1) if horizontal else (0.04, 2 * R, 0.1)
        trim.box(size_b, (cx + inset.x * 0.9, cy + inset.y * 0.9, 0.05), "metal_rust")
    trim.build(root)

    c = MB("Ceiling")
    c.quad([(-R, R, H), (R, R, H), (R, -R, H), (-R, -R, H)], "concrete",
           uvs=((0, 0), (0, 0), (2 * R / 0.8, 2 * R / 0.8), (0, 0)), subdiv=(11, 11))
    c.build(root)

    # Door on the south wall, east of the roulette table.
    d = MB("Door")
    dx = 1.55
    d.box((1.1, 0.12, 0.1), (dx, -R + 0.05, 2.1), "metal_rust", bevel=0.01)
    d.box((0.1, 0.12, 2.1), (dx - 0.5, -R + 0.05, 1.05), "metal_rust", bevel=0.01)
    d.box((0.1, 0.12, 2.1), (dx + 0.5, -R + 0.05, 1.05), "metal_rust", bevel=0.01)
    d.quad([(dx + 0.45, -R + 0.03, 0.0), (dx - 0.45, -R + 0.03, 0.0), (dx - 0.45, -R + 0.03, 2.05), (dx + 0.45, -R + 0.03, 2.05)],
           "door_metal")
    d.box((0.04, 0.08, 0.22), (dx - 0.33, -R + 0.08, 1.05), "chrome", bevel=0.008)
    d.box((0.5, 0.06, 0.14), (dx, -R + 0.06, 2.25), "plastic_black", bevel=0.01)
    d.build(root)
    exit_sign = MB("ExitSign")
    exit_sign.quad([(dx + 0.22, -R + 0.092, 2.19), (dx - 0.22, -R + 0.092, 2.19), (dx - 0.22, -R + 0.092, 2.31), (dx + 0.22, -R + 0.092, 2.31)],
                   "sign_exit")
    exit_sign.build(root)

    # Pipes along the north and east ceiling edges, dropping down the NE corner.
    p = MB("Pipes")
    zp = H - 0.18
    p.tube([(-R, R - 0.12, zp), (R - 0.12, R - 0.12, zp), (R - 0.12, -R, zp)], 0.055, "pipe", segs=8)
    p.tube([(-R, R - 0.26, zp + 0.05), (R - 0.3, R - 0.26, zp + 0.05), (R - 0.3, R - 0.26, 0.0)], 0.04, "pipe", segs=6)
    p.tube(ring(R - 0.3, R - 0.36, 1.25, 0.1, 10), 0.012, "plastic_red", segs=4, closed=True)
    for k in range(4):
        a = k * math.pi / 2
        p.tube([(R - 0.3, R - 0.3, 1.25), (R - 0.3 + math.cos(a) * 0.1, R - 0.36, 1.25 + math.sin(a) * 0.1)], 0.008,
               "plastic_red", segs=3)
    p.cyl(0.03, 0.08, (R - 0.3, R - 0.32, 1.25), "chrome", rot=(math.pi / 2, 0, 0), segs=6)
    for x in (-1.8, -0.6, 0.6, 1.8):
        p.box((0.05, 0.3, 0.04), (x, R - 0.15, zp + 0.08), "metal_rust")
        p.box((0.05, 0.04, 0.12), (x, R - 0.02, zp + 0.04), "metal_rust")
    # Electrical box + conduit on the west wall.
    p.box((0.08, 0.4, 0.5), (-R + 0.04, 0.9, 1.6), "metal_rust", bevel=0.01)
    p.box((0.02, 0.3, 0.06), (-R + 0.09, 0.9, 1.78), "plastic_black")
    p.tube([(-R + 0.05, 0.9, 1.85), (-R + 0.05, 0.9, H)], 0.02, "pipe", segs=5)
    p.tube([(-R + 0.05, 1.0, 1.35), (-R + 0.05, 1.0, 0.6), (-R + 0.05, 1.6, 0.6)], 0.015, "pipe", segs=5)
    p.build(root)

    # Pneumatic tube dropping into a receiver beside The House (Stage 5 envelopes).
    t = MB("TubeReceiver")
    tx, ty = R - 0.14, 0.55
    t.tube([(tx, ty, H), (tx, ty, 1.62)], 0.065, "brass", segs=8)
    t.box((0.22, 0.3, 0.4), (tx - 0.02, ty, 1.42), "brass", bevel=0.015)
    t.quad([(tx - 0.135, ty + 0.11, 1.28), (tx - 0.135, ty - 0.11, 1.28), (tx - 0.135, ty - 0.11, 1.56), (tx - 0.135, ty + 0.11, 1.56)],
           "glass_dark")
    t.box((0.24, 0.32, 0.03), (tx - 0.02, ty, 1.2), "chrome", bevel=0.005)
    t.build(root)
    empty("EnvelopeDrop", (tx - 0.2, ty, 1.25), parent=root)

    # Fluorescent fixture hanging over the slot/poker side: one tube lit, one dead.
    fl = MB("FluoroFixture")
    fx, fy, fz = -0.7, 0.55, 2.45
    fl.box((1.3, 0.28, 0.07), (fx, fy, fz), "metal_rust", bevel=0.01)
    for x in (fx - 0.5, fx + 0.5):
        fl.tube([(x, fy, fz + 0.03), (x, fy, H)], 0.006, "black", segs=3)
    fl.cyl(0.022, 1.18, (fx, fy - 0.06, fz - 0.06), "glass_dark", rot=(0, math.pi / 2, 0), segs=6)
    fl.build(root)
    tube = MB("FluoroTube")
    tube.cyl(0.024, 1.18, (0, 0, 0), "fluoro", rot=(0, math.pi / 2, 0), segs=6)
    tube.build(root, loc=(fx, fy + 0.06, fz - 0.06))
    empty("Light_Fluoro", (fx, fy, fz - 0.25), parent=root)

    # Warm bulb on a cord, with an enamel shade.
    bl = MB("BulbShade")
    bx, by, bz = 1.0, -0.62, 2.02
    bl.tube([(bx, by, H), (bx + 0.02, by, bz + 0.12)], 0.006, "black", segs=3)
    bl.cyl(0.2, 0.12, (bx, by, bz + 0.05), "metal_rust", r2=0.04, segs=10, caps=False)
    bl.cyl(0.03, 0.05, (bx, by, bz + 0.1), "chrome", segs=6)
    bl.build(root)
    bulb = MB("Bulb")
    bulb.sphere(0.045, (0, 0, 0), "bulb", segs=8, rings=5, scale=(1, 1, 1.25))
    bulb.build(root, loc=(bx, by, bz + 0.02))
    empty("Light_Bulb", (bx, by, bz - 0.08), parent=root)

    # Set dressing.
    junk = MB("Junk")
    for (x, y, z, s, a) in ((-2.3, -2.3, 0.3, 0.6, 0.1), (-2.3, -1.65, 0.25, 0.5, -0.15), (-2.25, -2.25, 0.85, 0.5, 0.35)):
        junk.box((s, s, s), (x, y, z), "crate", rot=(0, 0, a), unit_uv=True)
    junk.box((0.4, 0.3, 0.3), (-1.65, -2.4, 0.15), "cardboard", rot=(0, 0, 0.3))
    junk.box((0.3, 0.3, 0.25), (-1.6, -2.35, 0.425), "cardboard", rot=(0, 0, -0.2))
    # Bucket catching a drip.
    junk.cyl(0.15, 0.3, (2.25, -1.25, 0.15), "metal_rust", r2=0.17, segs=10, caps=False)
    junk.cyl(0.15, 0.01, (2.25, -1.25, 0.005), "metal_rust", segs=10)
    junk.cyl(0.14, 0.01, (2.25, -1.25, 0.2), "black", segs=10)
    junk.tube([(2.11, -1.25, 0.3), (2.25, -1.25, 0.42), (2.39, -1.25, 0.3)], 0.006, "chrome", segs=3)
    # Floor drain.
    junk.quad([(0.45, -0.75, 0.005), (0.75, -0.75, 0.005), (0.75, -0.45, 0.005), (0.45, -0.45, 0.005)], "grate")
    # Poster on the west wall.
    junk.quad([(-R + 0.01, -1.0, 1.35), (-R + 0.01, -0.5, 1.35), (-R + 0.01, -0.5, 2.02), (-R + 0.01, -1.0, 2.02)],
              "poster_casino")
    # A dead second stool knocked over in the corner.
    junk.cyl(0.2, 0.07, (2.2, 2.25, 0.2), "vinyl_red", rot=(1.3, 0, 0.4), segs=10)
    junk.tube([(2.15, 2.2, 0.2), (1.7, 2.0, 0.05)], 0.03, "chrome", segs=5)
    junk.build(root)

    empty("Chalk", (0.95, R - 0.012, 2.02), rot=(math.pi / 2, 0, 0), parent=root)
    build_details(root)
    empty("Drip", (2.25, -1.25, H - 0.01), parent=root)


# --------------------------------------------------------------------------- set dressing

def wall_quad(mb, wall, u0, z0, w, h, mat, off=0.006, uvs=((0, 0), (1, 0), (1, 1), (0, 1))):
    """A decal/panel quad on a wall, facing into the room, upright and readable.
    u0 is the left edge as seen from inside the room."""
    R = ROOM_HALF
    if wall == "N":
        a, b = (u0, R - off), (u0 + w, R - off)
    elif wall == "S":
        a, b = (u0, -R + off), (u0 - w, -R + off)
    elif wall == "E":
        a, b = (R - off, u0), (R - off, u0 - w)
    else:
        a, b = (-R + off, u0), (-R + off, u0 + w)
    mb.quad([(a[0], a[1], z0), (b[0], b[1], z0), (b[0], b[1], z0 + h), (a[0], a[1], z0 + h)], mat, uvs=uvs)


def floor_quad(mb, cx, cy, w, d, ang, mat, z=0.005, uvs=((0, 0), (1, 0), (1, 1), (0, 1))):
    c, s_ = math.cos(ang), math.sin(ang)
    pts = []
    for lx, ly in ((-w / 2, -d / 2), (w / 2, -d / 2), (w / 2, d / 2), (-w / 2, d / 2)):
        pts.append((cx + lx * c - ly * s_, cy + lx * s_ + ly * c, z))
    mb.quad(pts, mat, uvs=uvs)


def corner_web(mb, cx, cy, size, z_top):
    """Cobweb strung diagonally across a top corner, facing the room centre."""
    sx = -1 if cx > 0 else 1
    sy = -1 if cy > 0 else 1
    a = Vector((cx + sx * size, cy, 0))
    b = Vector((cx, cy + sy * size, 0))
    n = (b - a).cross(Vector((0, 0, 1)))
    if n.dot(Vector((-cx, -cy, 0))) < 0:
        a, b = b, a
    h = size * 0.85
    mb.quad([(a.x, a.y, z_top - h), (b.x, b.y, z_top - h), (b.x, b.y, z_top), (a.x, a.y, z_top)], "cobweb")


NEON = {  # strokes in letter space (0..0.7 wide, 0..1 tall)
    "L": [[(0, 1), (0, 0), (0.7, 0)]],
    "U": [[(0, 1), (0, 0.25), (0.15, 0), (0.55, 0), (0.7, 0.25), (0.7, 1)]],
    "C": [[(0.7, 0.85), (0.55, 1), (0.15, 1), (0, 0.85), (0, 0.15), (0.15, 0), (0.55, 0), (0.7, 0.15)]],
    "K": [[(0, 1), (0, 0)], [(0.7, 1), (0.05, 0.45), (0.7, 0)]],
    "Y": [[(0, 1), (0.35, 0.5), (0.7, 1)], [(0.35, 0.5), (0.35, 0)]],
}


def build_details(root):
    import random
    rnd = random.Random(1979)
    R, H = ROOM_HALF, ROOM_H

    # Wall clock, stopped at 3:33 (hands are separate so the second hand can twitch).
    cx, cz = -1.25, 2.05
    ck = MB("Clock")
    ck.cyl(0.185, 0.05, (cx, R - 0.025, cz), "wood_dark", rot=(math.pi / 2, 0, 0), segs=14)
    ck.quad([(cx - 0.16, R - 0.055, cz - 0.16), (cx + 0.16, R - 0.055, cz - 0.16), (cx + 0.16, R - 0.055, cz + 0.16),
             (cx - 0.16, R - 0.055, cz + 0.16)], "clock_face")
    ck.build(root)
    for name, size, z, mat in (("ClockHour", (0.014, 0.004, 0.085), 0.035, "black"),
                               ("ClockMinute", (0.009, 0.004, 0.125), 0.055, "black"),
                               ("ClockSecond", (0.004, 0.003, 0.135), 0.05, "plastic_red")):
        hnd = MB(name)
        hnd.box(size, (0, 0, z), mat)
        hnd.cyl(0.012, 0.006, (0, 0, 0), "brass", rot=(math.pi / 2, 0, 0), segs=6)
        hnd.build(root, loc=(cx, R - 0.062, cz))
    rim = MB("ClockRim")
    rim.tube(ring(0, 0, 0, 0.178, 14), 0.012, "brass", segs=4, closed=True)
    rim.build(root, loc=(cx, R - 0.05, cz), rot=(math.pi / 2, 0, 0))

    d = MB("Clutter")
    # Ashtray stand by the stool.
    ax, ay = 0.55, -0.35
    d.cyl(0.13, 0.02, (ax, ay, 0.01), "chrome", segs=10)
    d.cyl(0.015, 0.6, (ax, ay, 0.31), "chrome", segs=6)
    d.cyl(0.11, 0.04, (ax, ay, 0.63), "chrome", r2=0.12, segs=10)
    d.cyl(0.09, 0.004, (ax, ay, 0.652), "black", segs=10)
    for k in range(5):
        a = k * 1.3 + 0.4
        px, py = ax + math.cos(a) * 0.07, ay + math.sin(a) * 0.07
        d.cyl(0.006, 0.035, (px, py, 0.66), "plastic_white", rot=(0, math.pi / 2, a), segs=5)
        d.cyl(0.0062, 0.01, (px + math.cos(a) * 0.017, py + math.sin(a) * 0.017, 0.66), "plastic_yellow",
              rot=(0, math.pi / 2, a), segs=5)
    # Butts on the floor too.
    for k in range(6):
        px, py = rnd.uniform(-0.6, 0.6), rnd.uniform(-0.4, 0.6)
        d.cyl(0.006, 0.035, (px, py, 0.006), "plastic_white", rot=(0, math.pi / 2, rnd.uniform(0, 6.28)), segs=5)

    # Side table with a drink, a bottle and a short chip stack.
    tx, ty = -2.3, -0.85
    d.cyl(0.25, 0.03, (tx, ty, 0.62), "wood_dark", segs=12)
    d.cyl(0.03, 0.6, (tx, ty, 0.31), "chrome", segs=6)
    d.cyl(0.18, 0.02, (tx, ty, 0.01), "chrome", segs=10)
    d.cyl(0.035, 0.08, (tx + 0.08, ty - 0.05, 0.675), "glass_brown", r2=0.04, segs=8)
    d.cyl(0.04, 0.2, (tx - 0.08, ty + 0.06, 0.735), "glass_green", segs=8)
    d.cyl(0.014, 0.08, (tx - 0.08, ty + 0.06, 0.875), "glass_green", segs=6)
    d.cyl(0.016, 0.015, (tx - 0.08, ty + 0.06, 0.92), "chrome", segs=6)
    for k, c in enumerate(("plastic_red", "plastic_black", "plastic_red", "plastic_white")):
        d.cyl(0.022, 0.008, (tx + 0.02, ty + 0.12, 0.64 + k * 0.008), c, segs=8)

    # Playing cards scattered under the blackjack table and poker chips by the wheel.
    for k in range(10):
        px, py = 1.23 + rnd.uniform(-0.6, 0.5), -0.77 + rnd.uniform(-0.6, 0.6)
        u = rnd.choice([0, 0, 1, 2, 3]) * 0.25
        floor_quad(d, px, py, 0.064, 0.096, rnd.uniform(0, 6.28), "cards", z=0.006 + k * 0.0015,
                   uvs=((u, 0), (u + 0.25, 0), (u + 0.25, 1), (u, 1)))
    for k in range(9):
        px, py = -0.4 + rnd.uniform(-0.6, 0.6), -0.9 + rnd.uniform(-0.25, 0.3)
        d.cyl(0.02, 0.006, (px, py, 0.003), rnd.choice(["plastic_red", "plastic_black", "plastic_white", "plastic_green"]), segs=8)

    # Bottles by the crates, one knocked over.
    for (px, py, mat, lying) in ((-1.95, -2.45, "glass_green", False), (-1.8, -2.25, "glass_brown", False),
                                  (-1.55, -2.0, "glass_green", True), (-2.5, -1.2, "glass_brown", False)):
        if lying:
            d.cyl(0.04, 0.2, (px, py, 0.04), mat, rot=(0, math.pi / 2, 0.6), segs=8)
            d.cyl(0.014, 0.08, (px + math.cos(0.6) * 0.14, py + math.sin(0.6) * 0.14, 0.04), mat, rot=(0, math.pi / 2, 0.6), segs=6)
        else:
            d.cyl(0.04, 0.2, (px, py, 0.1), mat, segs=8)
            d.cyl(0.014, 0.08, (px, py, 0.24), mat, segs=6)

    # Hanging cables sagging from the ceiling.
    for (a, b, sag) in (((-0.3, -0.5, H), (0.7, -1.3, H), 0.45), ((-1.5, 1.6, H), (-0.4, 2.2, H), 0.3)):
        pts = []
        for i in range(9):
            t = i / 8.0
            pts.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, H - sag * 4 * t * (1 - t)))
        d.tube(pts, 0.008, "black", segs=4)

    # Mop leaning in the corner by the bucket.
    d.tube([(2.5, -1.72, 0.04), (2.68, -1.95, 1.35)], 0.014, "wood_light", segs=5)
    d.box((0.26, 0.08, 0.07), (2.5, -1.72, 0.04), "cloth", rot=(0, 0, 0.9))
    for k in range(7):
        d.box((0.015, 0.015, 0.12), (2.5 + (k - 3) * 0.03 * math.cos(0.9), -1.72 + (k - 3) * 0.03 * math.sin(0.9), 0.05),
              "cloth", rot=(rnd.uniform(-0.6, 0.6), rnd.uniform(-0.6, 0.6), 0))

    # Metal shelf in the north-west corner with cans, a toolbox and boxes.
    sx0, sx1 = -2.62, -1.92
    sy = R - 0.17
    for x in (sx0, sx1):
        for y in (R - 0.31, R - 0.03):
            d.box((0.03, 0.03, 1.8), (x, y, 0.9), "metal_rust")
    for z in (0.3, 0.8, 1.3, 1.78):
        d.box((sx1 - sx0 + 0.04, 0.3, 0.02), ((sx0 + sx1) / 2, sy, z), "metal_rust")
    for k in range(3):
        d.cyl(0.065, 0.15, (sx0 + 0.13 + k * 0.17, sy, 0.385), "paint_can", segs=10)
    d.box((0.32, 0.16, 0.12), (sx0 + 0.25, sy, 0.87), "paint_red", bevel=0.008)
    d.tube([(sx0 + 0.13, sy, 0.93), (sx0 + 0.15, sy, 0.98), (sx0 + 0.35, sy, 0.98), (sx0 + 0.37, sy, 0.93)], 0.008, "black", segs=4)
    d.box((0.22, 0.22, 0.2), (sx1 - 0.15, sy, 0.91), "cardboard", rot=(0, 0, 0.1))
    d.box((0.26, 0.24, 0.24), (sx0 + 0.2, sy, 1.43), "cardboard", rot=(0, 0, -0.15))
    d.cyl(0.05, 0.14, (sx1 - 0.12, sy, 1.38), "glass_green", segs=8)
    d.box((0.3, 0.2, 0.06), (sx0 + 0.35, sy, 1.82), "crate")
    # (an old, cracked reel drum)
    d.cyl(0.09, 0.07, (sx1 - 0.15, sy, 1.88), "paint_red", rot=(0, math.pi / 2, 0), segs=10)

    # Coat and hat on a hook by the door.
    d.box((0.03, 0.03, 0.06), (R - 0.02, -2.1, 1.78), "chrome")
    d.box((0.09, 0.4, 0.72), (R - 0.07, -2.1, 1.36), "cloth", rot=(0.0, -0.05, 0.03), bevel=0.02)
    d.box((0.1, 0.24, 0.1), (R - 0.07, -2.1, 1.73), "cloth", bevel=0.02)
    d.cyl(0.13, 0.015, (R - 0.12, -2.1, 1.83), "cloth", rot=(0, -0.2, 0), segs=10)
    d.cyl(0.075, 0.09, (R - 0.12, -2.1, 1.88), "cloth", rot=(0, -0.2, 0), segs=10)

    # Two rusty chains hanging from ceiling hooks.
    for (hx, hy, links) in ((-0.15, -1.05, 11), (0.05, -1.25, 7)):
        z = H
        for k in range(links):
            z -= 0.055
            if k % 2 == 0:
                pts = [(hx + math.cos(t * 2 * math.pi / 8) * 0.018, hy, z + math.sin(t * 2 * math.pi / 8) * 0.032) for t in range(8)]
            else:
                pts = [(hx, hy + math.cos(t * 2 * math.pi / 8) * 0.018, z + math.sin(t * 2 * math.pi / 8) * 0.032) for t in range(8)]
            d.tube(pts, 0.005, "pipe", segs=3, closed=True)

    # Vent with slats (the fan behind them spins in Godot).
    vx, vz = -0.95, 2.3
    d.quad([(vx + 0.2, -R + 0.004, vz - 0.15), (vx - 0.2, -R + 0.004, vz - 0.15), (vx - 0.2, -R + 0.004, vz + 0.15),
            (vx + 0.2, -R + 0.004, vz + 0.15)], "black")
    for (bx, bz, w, h) in ((vx, vz + 0.16, 0.44, 0.03), (vx, vz - 0.16, 0.44, 0.03), (vx - 0.21, vz, 0.03, 0.34), (vx + 0.21, vz, 0.03, 0.34)):
        d.box((w, 0.1, h), (bx, -R + 0.05, bz), "metal_rust")
    for k in range(5):
        d.box((0.4, 0.008, 0.035), (vx, -R + 0.095, vz - 0.12 + k * 0.06), "metal_rust", rot=(0.6, 0, 0))

    # Payphone on the west wall.
    py0 = -1.6
    ph = MB("Payphone")
    ph.box((0.04, 0.28, 0.5), (-R + 0.02, py0, 1.45), "metal_rust", bevel=0.006)
    ph.box((0.12, 0.22, 0.38), (-R + 0.1, py0, 1.47), "chrome", bevel=0.012)
    ph.box((0.02, 0.14, 0.14), (-R + 0.165, py0, 1.42), "plastic_black")
    for r_ in range(3):
        for c_ in range(3):
            ph.box((0.01, 0.03, 0.025), (-R + 0.178, py0 - 0.04 + c_ * 0.04, 1.38 + r_ * 0.04), "plastic_white")
    ph.box((0.02, 0.05, 0.012), (-R + 0.165, py0 + 0.03, 1.61), "black")  # coin slot
    ph.box((0.05, 0.05, 0.22), (-R + 0.12, py0 + 0.14, 1.52), "plastic_black", bevel=0.01)  # handset
    ph.box((0.06, 0.07, 0.05), (-R + 0.13, py0 + 0.14, 1.64), "plastic_black", bevel=0.01)
    ph.box((0.06, 0.07, 0.05), (-R + 0.13, py0 + 0.14, 1.40), "plastic_black", bevel=0.01)
    ph.tube([(-R + 0.12, py0 + 0.14, 1.38), (-R + 0.12, py0 + 0.13, 1.2), (-R + 0.12, py0 + 0.05, 1.1),
            (-R + 0.12, py0 - 0.02, 1.22), (-R + 0.12, py0 - 0.03, 1.28)], 0.008, "chrome", segs=4)
    ph.build(root)

    # Mousetrap with cheese near the poker cabinet.
    d.box((0.1, 0.05, 0.012), (-2.05, 0.35, 0.006), "wood_light")
    d.tube([(-2.09, 0.33, 0.014), (-2.01, 0.33, 0.014), (-2.01, 0.37, 0.014), (-2.09, 0.37, 0.014)], 0.002, "chrome",
           segs=3, closed=True)
    d.box((0.025, 0.02, 0.015), (-2.03, 0.35, 0.019), "plastic_yellow")

    # Light switch by the door, coins dropped by The House.
    d.box((0.07, 0.02, 0.11), (0.85, -R + 0.01, 1.2), "plastic_white", bevel=0.004)
    d.box((0.015, 0.02, 0.03), (0.85, -R + 0.025, 1.205), "plastic_white", rot=(0.4, 0, 0))
    hx, hy = 1.8, 0.9
    for k in range(6):
        px, py = hx + rnd.uniform(-0.6, -0.3), hy + rnd.uniform(-0.55, -0.2)
        octo = [(px + math.cos(i * math.pi / 4 + 0.3) * 0.02, py + math.sin(i * math.pi / 4 + 0.3) * 0.02) for i in range(8)]
        d.poly_prism(octo, 0.0, 0.005, "brass", cap_mat="coin", top_uv=(px - 0.02, py - 0.02, px + 0.02, py + 0.02))

    # Decals: cobwebs, stains, puddle, newspapers, posters, tally scratches.
    for (cx_, cy_) in ((R, R), (-R, R), (R, -R), (-R, -R)):
        corner_web(d, cx_ - 0.005 * (1 if cx_ > 0 else -1), cy_ - 0.005 * (1 if cy_ > 0 else -1), 0.45, H - 0.005)
    wall_quad(d, "N", 0.25, 1.75, 0.7, 0.75, "stain_wall")
    wall_quad(d, "W", 1.6, 1.3, 0.6, 0.7, "stain_wall")
    wall_quad(d, "E", 0.95, 1.1, 0.5, 1.2, "stain_rust")
    wall_quad(d, "S", -0.2, 1.6, 0.6, 0.7, "stain_wall")
    wall_quad(d, "N", 1.3, 0.8, 0.5, 0.55, "stain_rust")
    floor_quad(d, 2.05, -1.45, 0.8, 0.55, 0.3, "puddle")
    floor_quad(d, 0.75, 0.45, 0.5, 0.35, 1.2, "puddle")
    floor_quad(d, -1.7, -1.55, 0.3, 0.38, 0.45, "newspaper", z=0.007)
    floor_quad(d, 1.15, -2.3, 0.3, 0.38, -0.25, "newspaper", z=0.007)
    wall_quad(d, "S", 0.75, 1.32, 0.33, 0.5, "poster_missing")
    wall_quad(d, "N", -1.58, 1.0, 0.32, 0.16, "scratch_tally")
    d.build(root)

    # Neon "LUCKY" sign on the east wall: each letter its own object so one can die.
    word = "LUCKY"
    hgt, step = 0.22, 0.2
    y_start = -0.25 + (len(word) * step) / 2
    z0 = 1.74
    board = MB("NeonBoard")
    board.box((0.03, len(word) * step + 0.12, hgt + 0.16), (R - 0.02, -0.25, z0 + hgt / 2), "black")
    for k in range(6):
        board.box((0.05, 0.015, 0.015), (R - 0.045, y_start - 0.05 - k * 0.2, z0 + 0.01), "chrome")
    board.build(root)
    for i, ch in enumerate(word):
        nl = MB("Neon%d" % i)
        for stroke in NEON[ch]:
            pts = [(R - 0.07, y_start - 0.03 - (i * step + u * hgt), z0 + v * hgt) for (u, v) in stroke]
            nl.tube(pts, 0.009, "neon", segs=4)
        nl.build(root)
    empty("Light_Neon", (R - 0.4, -0.25, z0 + 0.1), parent=root)

    # Vent fan (spins), TV on the crates (static), both their own objects.
    fan = MB("VentFan")
    fan.cyl(0.03, 0.02, (0, 0, 0), "chrome", rot=(math.pi / 2, 0, 0), segs=8)
    for k in range(4):
        a = k * math.pi / 2
        fan.box((0.06, 0.006, 0.12), (math.cos(a) * 0.07, 0, math.sin(a) * 0.07), "metal_rust", rot=(0.3, a, 0))
    fan.build(root, loc=(vx, -R + 0.03, vz))

    tv = MB("TV")
    tv.box((0.4, 0.32, 0.3), (0, 0.02, 0), "plastic_black", bevel=0.02)
    tv.box((0.32, 0.03, 0.24), (0, -0.14, 0.0), "plastic_black", bevel=0.01)
    tv.quad([(-0.13, -0.158, -0.1), (0.13, -0.158, -0.1), (0.13, -0.158, 0.1), (-0.13, -0.158, 0.1)], "tv_static",
            subdiv=(3, 2), bulge=0.01, normal_push=(0, -1, 0))
    tv.tube([(0.0, 0.05, 0.15), (-0.12, 0.08, 0.42)], 0.004, "chrome", segs=3)
    tv.tube([(0.0, 0.05, 0.15), (0.15, 0.05, 0.4)], 0.004, "chrome", segs=3)
    tv.cyl(0.015, 0.03, (0.16, -0.155, -0.08), "chrome", rot=(math.pi / 2, 0, 0), segs=6)
    tv.build(root, loc=(-2.17, -2.17, 1.25), rot=(0, 0, 2.36))



# --------------------------------------------------------------------------- charms

CHARM_SIZE = 0.11          # a 32 px sprite is this tall/wide (metres)
PLINTH_H = 0.014


def _atlas():
    import numpy as np
    from PIL import Image
    im = np.array(Image.open(os.path.join(ROOT, "assets", "textures", "charms.png")).convert("RGBA"))
    return im, im.shape[1], im.shape[0]


def _cell_uv(index, px, py, w, h):
    """Atlas pixel coords inside a cell -> Blender UV (v up)."""
    r, c = divmod(index, 8)
    return ((c * 32 + px) / w, 1.0 - (r * 32 + py) / h)


def _plinth(mb, w=0.08, d=0.045):
    mb.box((w, d, PLINTH_H), (0, 0, PLINTH_H / 2), "wood_dark", bevel=0.003)
    mb.box((w + 0.004, 0.004, 0.005), (0, -d / 2 - 0.001, PLINTH_H - 0.004), "brass")


def _sprite(mb, index, alpha, w, h, base_z):
    """Extrude a 32x32 cut-out: front and back quads with the art (alpha-cut) and a
    side wall along every opaque/transparent edge, coloured by its pixel."""
    r0, c0 = divmod(index, 8)
    a = alpha[r0 * 32:(r0 + 1) * 32, c0 * 32:(c0 + 1) * 32] > 127
    rows = [r for r in range(32) if a[r].any()]
    cols = [c for c in range(32) if a[:, c].any()]
    rmin, rmax, cmin, cmax = min(rows), max(rows), min(cols), max(cols)
    px = CHARM_SIZE / 32.0
    t = px * 1.0  # half thickness: the cut-out is two pixels thick

    def X(c):
        return (c - 16) * px

    def Z(r):
        return base_z + (rmax + 1 - r) * px

    def uv(cx, cy):
        return _cell_uv(index, cx, cy, w, h)

    bm, uvl = mb.bm, mb.uv
    # Front (faces -Y) and back (faces +Y), covering the opaque bounding box.
    for y, flip in ((-t, False), (t, True)):
        corners = [(cmin, rmax + 1), (cmax + 1, rmax + 1), (cmax + 1, rmin), (cmin, rmin)]
        verts = [bm.verts.new((X(c), y, Z(r))) for c, r in corners]
        if flip:
            verts = list(reversed(verts))
            corners = list(reversed(corners))
        f = bm.faces.new(verts)
        f[mb.explicit] = 1
        f.material_index = mb.mi("charms")
        for loop, (c, r) in zip(f.loops, corners):
            loop[uvl].uv = uv(c, r)
    # Side walls.
    edge_mat = mb.mi("charm_edge")
    for r in range(32):
        for c in range(32):
            if not a[r, c]:
                continue
            cu = uv(c + 0.5, r + 0.5)
            for dc, dr in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                nr, nc = r + dr, c + dc
                if 0 <= nr < 32 and 0 <= nc < 32 and a[nr, nc]:
                    continue
                if dc == 1:
                    p0, p1 = (X(c + 1), Z(r + 1)), (X(c + 1), Z(r))
                elif dc == -1:
                    p0, p1 = (X(c), Z(r)), (X(c), Z(r + 1))
                elif dr == 1:
                    p0, p1 = (X(c), Z(r + 1)), (X(c + 1), Z(r + 1))
                else:
                    p0, p1 = (X(c + 1), Z(r)), (X(c), Z(r))
                vs = [bm.verts.new((p0[0], -t, p0[1])), bm.verts.new((p1[0], -t, p1[1])),
                      bm.verts.new((p1[0], t, p1[1])), bm.verts.new((p0[0], t, p0[1]))]
                f = bm.faces.new(vs)
                f[mb.explicit] = 1
                f.material_index = edge_mat
                for loop in f.loops:
                    loop[uvl].uv = cu


def _medal(mb, index, w, h):
    """Octagonal token standing in a little wooden stand, its face from the atlas."""
    _plinth(mb, 0.07, 0.035)
    rad = 0.048
    cz = PLINTH_H + rad - 0.004
    t = 0.0065
    n = 8
    ring_pts = [(math.cos(math.pi / 8 + k * 2 * math.pi / n) * rad, math.sin(math.pi / 8 + k * 2 * math.pi / n) * rad)
                for k in range(n)]
    bm, uvl = mb.bm, mb.uv

    def uv(x, z):
        return _cell_uv(index, 16 + x / rad * 16.4, 16 - (z) / rad * 16.4, w, h)

    for y, flip in ((-t, False), (t, True)):
        vs = [bm.verts.new((x, y, cz + z)) for x, z in ring_pts]
        pts = ring_pts
        if not flip:
            vs = list(reversed(vs))
            pts = list(reversed(pts))
        f = bm.faces.new(vs)
        f[mb.explicit] = 1
        f.material_index = mb.mi("charms")
        for loop, (x, z) in zip(f.loops, pts):
            loop[uvl].uv = uv(x, z)
    rim_uv = _cell_uv(index, 16.5, 1.5, w, h)
    for k in range(n):
        x0, z0 = ring_pts[k]
        x1, z1 = ring_pts[(k + 1) % n]
        vs = [bm.verts.new((x0, -t, cz + z0)), bm.verts.new((x0, t, cz + z0)), bm.verts.new((x1, t, cz + z1)),
              bm.verts.new((x1, -t, cz + z1))]
        f = bm.faces.new(vs)
        f[mb.explicit] = 1
        f.material_index = mb.mi("charm_edge")
        for loop in f.loops:
            loop[uvl].uv = rim_uv


def _die(mb, index, w, h, size, loc, yaw):
    bm, uvl = mb.bm, mb.uv
    before = set(bm.faces)
    bmesh.ops.create_cube(bm, size=1.0, matrix=MB._m(loc, (0, 0, yaw), (size, size, size)))
    for f in [f for f in bm.faces if f not in before]:
        f[mb.explicit] = 1
        f.material_index = mb.mi("charms")
        for loop, (u, v) in zip(f.loops, ((0, 0), (32, 0), (32, 32), (0, 32))):
            loop[uvl].uv = _cell_uv(index, u, v, w, h)


def _lathe(mb, index, w, h, profile, segs=8):
    """Revolve a profile [(radius, z, cell_row)] into a cylinder-ish shape whose sides
    wrap the cell's columns around it (u = 0.5 faces the front, -Y)."""
    bm, uvl = mb.bm, mb.uv
    mat = mb.mi("charms")

    def ang(u):
        return -math.pi / 2 + (u - 0.5) * 2 * math.pi

    for i in range(len(profile) - 1):
        r0, z0, v0 = profile[i]
        r1, z1, v1 = profile[i + 1]
        for k in range(segs):
            u0, u1 = k / segs, (k + 1) / segs
            pts = [(r0, z0, u0, v0), (r0, z0, u1, v0), (r1, z1, u1, v1), (r1, z1, u0, v1)]
            vs = [bm.verts.new((math.cos(ang(u)) * r, math.sin(ang(u)) * r, z)) for r, z, u, _ in pts]
            if (r0 == 0 and r1 == 0):
                continue
            f = bm.faces.new(vs)
            f[mb.explicit] = 1
            f.material_index = mat
            for loop, (_, _, u, v) in zip(f.loops, pts):
                loop[uvl].uv = _cell_uv(index, u * 32, v, w, h)
    # Top cap.
    r, z, v = profile[-1]
    if r > 0:
        vs = [bm.verts.new((math.cos(ang(k / segs)) * r, math.sin(ang(k / segs)) * r, z)) for k in range(segs)]
        f = bm.faces.new(vs)
        f[mb.explicit] = 1
        f.material_index = mat
        for loop in f.loops:
            loop[uvl].uv = _cell_uv(index, 16, v + 0.5, w, h)


def build_charms():
    """One object per charm, origin at the bottom centre, front facing -Y."""
    sys.path.insert(0, os.path.join(ROOT, "tools", "data"))
    from charm_table import CHARMS
    atlas, w, h = _atlas()
    alpha = atlas[:, :, 3]
    root = empty("Charms")
    for i, c in enumerate(CHARMS):
        cid, model = c[0], c[4]
        mb = MB("Charm_" + cid)
        if model == "sprite":
            _plinth(mb)
            _sprite(mb, i, alpha, w, h, PLINTH_H)
        elif model == "medal":
            _medal(mb, i, w, h)
        elif model == "die":
            _die(mb, i, w, h, 0.05, (0, 0, 0.025), 0.35)
        elif model == "dice2":
            _die(mb, i, w, h, 0.042, (-0.026, 0.004, 0.021), 0.25)
            _die(mb, i, w, h, 0.042, (0.028, -0.006, 0.021), -0.4)
        elif model == "bottle":
            _lathe(mb, i, w, h, [(0.0, 0.0, 31.5), (0.027, 0.0, 31.5), (0.027, 0.075, 8.0), (0.012, 0.09, 4.0),
                                 (0.011, 0.112, 3.0), (0.013, 0.114, 1.0), (0.013, 0.122, 0.5)])
        elif model == "jar":
            _lathe(mb, i, w, h, [(0.0, 0.0, 31.5), (0.034, 0.0, 31.5), (0.035, 0.07, 7.0), (0.03, 0.078, 6.5),
                                 (0.037, 0.08, 5.5), (0.037, 0.094, 1.0), (0.012, 0.098, 0.5), (0.012, 0.106, 0.5)])
        mb.build(root)
    return root


# --------------------------------------------------------------------------- pipeline

def station_xform(bearing_deg, dist):
    t = math.radians(bearing_deg)
    return (dist * math.sin(t), dist * math.cos(t), 0.0), (0, 0, -t)


def bake_ao():
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.samples = 64
    sc.cycles.device = "CPU"
    if sc.world is None:
        sc.world = bpy.data.worlds.new("World")
    sc.world.light_settings.distance = 0.55
    sc.render.bake.target = "VERTEX_COLORS"
    meshes = [o for o in sc.objects if o.type == "MESH" and not o.name.endswith("colonly")]
    for o in meshes:
        me = o.data
        if "Col" not in me.color_attributes:
            me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
        me.color_attributes.active_color = me.color_attributes["Col"]
    # Hide collision helpers from the bake so they don't occlude.
    for o in sc.objects:
        if o.name.endswith("colonly"):
            o.hide_render = True
    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    bpy.ops.object.bake(type="AO")
    # Emissive / screen surfaces stay fully lit.
    glow = ("screen_", "marquee_", "fluoro", "bulb", "eye_glow", "beacon", "sign_exit", "neon", "tv_static")
    for o in meshes:
        me = o.data
        col = me.color_attributes["Col"]
        for poly in me.polygons:
            mname = me.materials[poly.material_index].name if me.materials else ""
            if mname.startswith(glow):
                for li in poly.loop_indices:
                    col.data[li].color = (1, 1, 1, 1)


def export(root, filename):
    bpy.ops.object.select_all(action="DESELECT")
    # Move the group to the origin for export, then restore.
    loc, rot = root.location.copy(), root.rotation_euler.copy()
    root.location = (0, 0, 0)
    root.rotation_euler = (0, 0, 0)
    root.select_set(True)
    for c in root.children_recursive:
        c.select_set(True)
    bpy.context.view_layer.update()
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, filename), export_format="GLB", use_selection=True,
                              export_vertex_color="ACTIVE", export_apply=True, export_yup=True,
                              export_materials="EXPORT", export_image_format="NONE", export_extras=False,
                              export_animations=False)
    root.location, root.rotation_euler = loc, rot
    bpy.context.view_layer.update()


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    os.makedirs(OUT, exist_ok=True)

    room = empty("Room")
    build_room(room)
    stool = empty("StoolRoot", parent=room)
    build_stool(stool)

    groups = {}
    builders = {"Slots": build_slots, "House": build_house, "Blackjack": build_blackjack,
                "Roulette": build_roulette, "Poker": build_poker, "Shop": build_shop}
    for name, bearing, dist in STATIONS:
        loc, rot = station_xform(bearing, dist)
        empty("Anchor_" + name, loc, rot, parent=room)
        g = empty(name, loc, rot)
        builders[name](g)
        groups[name] = g

    bake_ao()

    export(room, "room.glb")
    files = {"Slots": "slots.glb", "House": "house.glb", "Blackjack": "blackjack.glb", "Roulette": "roulette.glb",
             "Poker": "poker.glb", "Shop": "shop.glb"}
    for name, g in groups.items():
        export(g, files[name])

    # Charms: built after the bake (no room around them to shade them), exported together.
    bpy.ops.object.select_all(action="DESELECT")
    charms = build_charms()
    export(charms, "charms.glb")

    # The coin is tiny and free-floating: build and export it on its own.
    bpy.ops.object.select_all(action="DESELECT")
    coin_root = empty("Coin")
    c = MB("CoinMesh")
    octo = [(math.cos(i * math.pi / 4 + math.pi / 8) * 0.02, math.sin(i * math.pi / 4 + math.pi / 8) * 0.02) for i in range(8)]
    c.poly_prism(octo, -0.0025, 0.0025, "brass", cap_mat="coin", top_uv=(-0.02, -0.02, 0.02, 0.02), bot_uv=True)
    c.build(coin_root)
    export(coin_root, "coin.glb")
    tris = sum(len(o.data.polygons) for o in bpy.context.scene.objects if o.type == "MESH")
    print("exported to", OUT, "faces:", tris)


if __name__ == "__main__":
    main()
