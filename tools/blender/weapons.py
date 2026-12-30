"""The four weapons. Hand grip at the origin, blade up (+z), cutting edge towards +y (Roblox: +Y up, edge to -Z).
From grip to tip about as long as their hits reach beyond an outstretched arm: 7.5, 3.2, 10.4 and 7 studs.

Three materials each: one deep body colour, faceted brass with wide bevels, and one glowing accent (edge, gem and core).
Parts are modelled in greys, where white is the part's own colour, so a skin can recolour any of them.
To add a weapon: write a function that returns its parts, add it to WEAPONS, run tools/build_assets.sh.
"""
import math
import numpy as np
from kit import *

LIGHT, MAIN, DARK, DEEP = "#ffffff", "#c6c6cc", "#9a9aa6", "#6c6c78"  # bevels, flats, recesses, creases
BRASS, BRASS_FLAT = "#ffffff", "#dcd8d4"


def split(shape, tags, want):
    """Faces of a slab whose tag passes the test, and the rest"""
    keep = np.array([want(t) for t in tags])
    pick = lambda m: Shape(shape.V, [f for f, k in zip(shape.F, m) if k], shape.C[m], shape.K[m])
    return pick(keep), pick(~keep)


def forged(outline, sharp, edge=0.15, ground=0.2, half=(0.02, 0.10, 0.17), holes=(), hole_rings=((0.07, 0.17), (0.0, 0.1)), smooth=20.0):
    """A blade body and its glowing edge. sharp: the outline's sides (by index) that cut"""
    out = ccw(outline)
    n = len(out)
    s = slab(out, [(0, half[0]), (edge, half[1]), (edge + ground, half[2])], holes, hole_rings, MAIN, LIGHT, rim_colour=LIGHT, smooth=smooth)
    # slab makes the rim first, then two faces per side for each ring
    tags = [("rim", i) for i in range(n)] + [("edge", i // 2) for i in range(2 * n)]
    tags += [("body", 0)] * (len(s.F) - len(tags))
    glow, body = split(s, tags, lambda t: t[0] in ("rim", "edge") and t[1] in sharp)
    return body, glow.coloured(LIGHT)


def both(shape):
    """The same piece on both faces of the blade"""
    return shape + shape.mirrored("X")


def on_face(shape, x, y, z):
    """Turns something modelled looking up (+z) to look along +x and puts it there"""
    return shape.turned("Y", 90).at(x, y, z)


def cut_gem(r, h, n, phase=0.0, long=1.0):
    s = lathe([(r, 0, DARK), (r * 0.98, h * 0.35, MAIN), (r * 0.55, h, LIGHT), (0, h, LIGHT)], n, MAIN, phase, smooth=1)
    s = s.scaled(long, 1, 1)
    _, nor, _ = s.facts()
    s.C = np.clip(s.C * (0.86 + 0.2 * nor[:, 2:3] + 0.1 * nor[:, 1:2]), 0, 1)
    return s


def bezel(r, w, h, n, phase=0.0, long=1.0):
    """A chunky ring that holds a gem"""
    s = lathe([(r + w, 0), (r + w, h * 0.45, BRASS), (r + w * 0.45, h, BRASS), (r, h, BRASS_FLAT), (r * 0.94, h * 0.3)], n, BRASS_FLAT, phase, smooth=20)
    return s.scaled(long, 1, 1)


def wrapped(z0, z1, r, turns, n=8, flat=0.9, deep=DEEP):
    """A grip bound with leather"""
    step = (z1 - z0) / turns
    prof = [(0, z0, MAIN)]
    for i in range(turns):
        z = z0 + i * step
        prof += [(r * 0.86, z + step * 0.02, MAIN), (r, z + step * 0.22, LIGHT if i % 2 else MAIN), (r, z + step * 0.72, DARK), (r * 0.86, z + step * 0.98, deep)]
    prof.append((0, z1, MAIN))
    return lathe(prof, n, MAIN, TAU / 2 / n, 35).scaled(flat, 1.12, 1)


def collar(z, r, h, n=8, flare=1.18):
    return lathe([(0, z - h / 2), (r, z - h / 2, BRASS), (r * flare, z - h * 0.18, BRASS_FLAT), (r * flare, z + h * 0.18, BRASS), (r, z + h / 2, BRASS_FLAT), (0, z + h / 2)], n, BRASS_FLAT, TAU / 2 / n, 20)


def pommel(z, r, h, n=6):
    """Faceted brass knob with a point"""
    return lathe([(0, z - h * 0.62), (r * 0.42, z - h * 0.5, BRASS_FLAT), (r, z - h * 0.12, BRASS), (r, z + h * 0.12, BRASS_FLAT), (r * 0.5, z + h * 0.45, BRASS_FLAT), (0, z + h * 0.45)], n, BRASS_FLAT, 0, 20)


def grown(shapes, k, about=0.0, to=0.0):
    """Everything k times as big, measured from height `about`, which ends up at height `to`"""
    return [s.at(0, 0, -about).scaled(k).at(0, 0, to) for s in shapes]


def greatsword():
    right = [(0.38, 0.75), (0.38, 1.28), (1.06, 0.98), (0.93, 1.62), (0.84, 2.3), (0.88, 3.5), (1.02, 4.35), (0.10, 5.62)]
    left = [(-0.10, 5.62), (-1.02, 4.35), (-0.93, 3.86), (-0.62, 3.62), (-0.90, 3.40), (-0.84, 2.3), (-0.93, 1.62), (-1.06, 0.98), (-0.38, 1.28), (-0.38, 0.75)]
    outline = right + left[0:]
    slot = [(0.0, 1.98), (0.25, 2.28), (0.21, 2.6), (0.21, 3.5), (0.30, 3.95), (0.0, 4.65), (-0.30, 3.95), (-0.21, 3.5), (-0.21, 2.6), (-0.25, 2.28)]
    body, edge = forged(outline, set(range(2, 8)) | {8, 9, 12, 13, 14}, edge=0.13, ground=0.2, half=(0.025, 0.10, 0.19), holes=[slot], hole_rings=((0.09, 0.19), (0.0, 0.11)))
    for z, w in ((2.80, 0.33), (3.30, 0.33)):  # two bridges hold the core
        body += both(box((0.12, w * 2, 0.17), MAIN, 0.045).at(0.15, 0, z))
    core = slab(inset(ccw(slot), -0.01), [(0, 0.05), (0.13, 0.13)], colour=LIGHT, bevel_colour=MAIN, smooth=5)
    wing = [(0.0, 0.40), (0.42, 0.44), (0.95, 0.60), (1.42, 1.02), (1.36, 0.42), (1.02, 0.16), (0.40, 0.06), (0.0, 0.0)]
    cross = [(y, z + 0.42) for y, z in wing] + [(-y, z + 0.42) for y, z in wing[-2:0:-1]]
    guard = slab(cross, [(0, 0.13), (0.13, 0.30)], colour=BRASS_FLAT, bevel_colour=BRASS, smooth=20)
    guard += both(on_face(bezel(0.25, 0.12, 0.17, 6, TAU / 4, 1.15), 0.27, 0, 0.64))
    guard += collar(0.36, 0.20, 0.2) + collar(-1.28, 0.19, 0.18) + pommel(-1.58, 0.36, 0.72)
    gemmed = both(on_face(cut_gem(0.25, 0.22, 6, TAU / 4, 1.15), 0.30, 0, 0.64))
    grip = wrapped(-1.25, 0.32, 0.18, 7)
    body, edge, guard, grip, light = grown([body, edge, guard, grip, core + gemmed], 1.335)
    return dict(
        parts=dict(Blade=body, Edge=edge, Guard=guard, Grip=grip, Gem=light),
        looks=dict(Blade="#58659c", Edge="#ff8c1f", Guard="#e8ab3f", Grip="#5b3a3f", Gem="#ff7a14"),
        base=(0, 0, 1.6), tip=(0, 0, 7.45), left=(0, 0, -1.2),
    )


def dagger():
    # a fang: full belly on the cutting side, hooked back near the guard
    belly = smooth_path([(0.30, 0.52), (0.50, 0.95), (0.56, 1.40), (0.36, 1.90), (-0.14, 2.36)], 3)
    spine = [(-0.10, 1.92), (-0.04, 1.62), (-0.10, 1.34), (-0.36, 1.30), (-0.22, 1.04), (-0.20, 0.80), (-0.26, 0.52)]
    outline = [tuple(p) for p in belly] + spine
    sharp = set(range(1, len(belly) - 1)) | {len(belly) - 1}
    body, edge = forged(outline, sharp, edge=0.10, ground=0.10, half=(0.016, 0.06, 0.105), smooth=22)
    run = smooth_path([(0.06, 0.66), (0.14, 1.0), (0.16, 1.36), (0.06, 1.72)], 2)
    wide = [0.03, 0.075, 0.085, 0.085, 0.08, 0.06, 0.012]
    channel = [(y + w, z) for (y, z), w in zip(run, wide)] + [(y - w, z) for (y, z), w in list(zip(run, wide))[::-1]]
    inlay = slab(channel, [(0, 0.10), (0.03, 0.135)], colour=LIGHT, bevel_colour=MAIN, smooth=5)
    cross = [(0.0, 0.36), (0.34, 0.34), (0.66, 0.16), (0.74, 0.42), (0.48, 0.62), (0.22, 0.66), (0.0, 0.76), (-0.22, 0.66), (-0.44, 0.62), (-0.52, 0.44), (-0.34, 0.34)]
    guard = slab(cross, [(0, 0.09), (0.08, 0.20)], colour=BRASS_FLAT, bevel_colour=BRASS, smooth=20)
    guard += both(on_face(bezel(0.12, 0.07, 0.10, 6, TAU / 4), 0.18, 0.0, 0.53))
    guard += collar(-0.44, 0.15, 0.14, 8)
    ring = lathe([(0.17, -0.05), (0.30, -0.075, BRASS), (0.30, 0.075, BRASS_FLAT), (0.17, 0.05, BRASS), (0.17, -0.05)], 10, BRASS_FLAT, 0, 20)
    guard += ring.turned("Y", 90).at(0, 0, -0.72)
    gemmed = both(on_face(cut_gem(0.12, 0.13, 6, TAU / 4), 0.20, 0.0, 0.53))
    grip = wrapped(-0.42, 0.40, 0.145, 5, 8)
    body, edge, guard, grip, light = grown([body, edge, guard, grip, inlay + gemmed], 1.36)
    return dict(
        parts=dict(Blade=body, Edge=edge, Guard=guard, Grip=grip, Gem=light),
        looks=dict(Blade="#6a4390", Edge="#22e6b4", Guard="#e8ab3f", Grip="#3b2b4c", Gem="#14dcaa"),
        base=(0, 0.27, 0.95), tip=(0, -0.15, 3.15),
    )


def spear():
    half = [(0.0, 4.75), (0.20, 4.90), (0.27, 5.14), (0.94, 4.86), (0.92, 5.50), (0.70, 6.20), (0.34, 7.02), (0.0, 7.62)]
    outline = half + [(-y, z) for y, z in half[-2:0:-1]]
    n = len(half) - 1
    hole = [(0.0, 5.62), (0.21, 5.94), (0.0, 6.72), (-0.21, 5.94)]
    body, edge = forged(outline, set(range(3, n)) | set(range(n, 2 * n - 3)), edge=0.13, ground=0.17, half=(0.02, 0.09, 0.18), holes=[hole], hole_rings=((0.08, 0.18), (0.0, 0.11)))
    core = slab(inset(ccw(hole), -0.01), [(0, 0.06), (0.13, 0.17)], colour=LIGHT, bevel_colour=MAIN, smooth=5)
    wing = [(0.0, 4.56), (0.24, 4.62), (0.66, 4.44), (1.22, 4.86), (1.16, 4.22), (0.74, 3.90), (0.26, 4.08), (0.0, 4.02)]
    wings = slab(wing + [(-y, z) for y, z in wing[-2:0:-1]], [(0, 0.10), (0.13, 0.24)], colour=BRASS_FLAT, bevel_colour=BRASS, smooth=20)
    guard = wings + lathe([(0, 3.66), (0.20, 3.66, BRASS), (0.27, 3.80, BRASS_FLAT), (0.22, 3.98, BRASS_FLAT), (0.27, 4.72, BRASS), (0.18, 5.08, BRASS), (0, 5.08)], 8, BRASS_FLAT, TAU / 16, 20)
    guard += both(on_face(bezel(0.18, 0.10, 0.14, 6, TAU / 4), 0.22, 0, 4.34))
    gemmed = both(on_face(cut_gem(0.18, 0.17, 6, TAU / 4), 0.25, 0, 4.34))
    # two stiff pennants, swept back from the head and curling a little
    def pennant(points, w0, w1, curl):
        mid = smooth_path(points, 4)
        k = np.linspace(0, 1, len(mid))
        t = unit(np.gradient(mid, axis=0))
        nrm = np.stack([-t[:, 1], t[:, 0]], 1)
        w = (w0 + (w1 - w0) * k)[:, None] * 0.5
        a, b = mid + nrm * w, mid - nrm * w
        b[-1] = b[-1] + (t[-1]) * 0.28  # slanted end
        V, F = [], []
        for i in range(len(mid)):
            x = curl * math.sin(k[i] * 5.2) * (0.3 + k[i])
            for q in (a[i], b[i]):
                V += [(x + 0.028, q[0], q[1]), (x - 0.028, q[0], q[1])]
        for i in range(len(mid) - 1):
            p, q = i * 4, i * 4 + 4
            F += [(p, p + 2, q + 2, q), (p + 1, q + 1, q + 3, p + 3), (p, q, q + 1, p + 1), (p + 2, p + 3, q + 3, q + 2)]
        F += [(0, 1, 3, 2), tuple(len(V) - 4 + i for i in (0, 2, 3, 1))]
        s = Shape(V, F, MAIN, 50)
        if s.volume() < 0:
            s.F = [f[::-1] for f in s.F]
        return s.paint(lambda m, n_, c: np.repeat(np.where((np.abs(n_[:, :1]) < 0.4), 1.0, 0.86 + 0.14 * np.sin(m[:, 2:3] * 3.1)), 3, 1))
    ribbon = pennant([(-0.12, 3.74), (-0.62, 3.36), (-0.92, 2.66), (-1.44, 2.22)], 0.34, 0.50, 0.12)
    ribbon += pennant([(-0.10, 3.58), (-0.36, 3.0), (-0.50, 2.22), (-0.94, 1.54)], 0.28, 0.40, -0.12)
    # the head is drawn a third larger than life; shaft and grip stay slim enough for a hand
    body, edge, guard, light, ribbon = grown([body, edge, guard, core + gemmed, ribbon], 1.35, 3.66, 5.0)
    guard += collar(2.55, 0.215, 0.22) + collar(-0.92, 0.215, 0.22) + collar(-3.5, 0.215, 0.2)
    guard += lathe([(0, -4.55), (0.12, -4.2, BRASS), (0.30, -3.85, BRASS_FLAT), (0.22, -3.5, BRASS_FLAT), (0, -3.5)], 6, BRASS_FLAT, 0, 20)
    grip = lathe([(0, -3.55), (0.16, -3.55, MAIN), (0.17, 0, MAIN), (0.16, 5.1, MAIN), (0, 5.1)], 8, MAIN, TAU / 16, 50) + wrapped(-0.84, 2.46, 0.21, 9)
    return dict(
        parts=dict(Blade=body, Edge=edge, Guard=guard, Grip=grip, Gem=light, Ribbon=ribbon),
        looks=dict(Blade="#3f5fae", Edge="#3c9dff", Guard="#e8ab3f", Grip="#6d3540", Gem="#2f8dff", Ribbon="#3f8cf0"),
        base=(0, 0, 6.4), tip=(0, 0, 10.3), left=(0, 0, 1.75),
    )


def battle_axe():
    arc = [(0.62 + 1.72 * math.cos(a), 3.05 + 1.86 * math.sin(a)) for a in np.radians(np.linspace(-74, 74, 13))]
    inner = [(0.78, 4.10), (0.42, 3.62), (0.18, 3.55), (0.18, 2.55), (0.42, 2.48), (0.78, 2.0)]
    window = [(1.13, 3.05), (1.20, 2.66), (1.42, 2.36), (1.54, 2.66), (1.60, 3.05), (1.54, 3.44), (1.42, 3.74), (1.20, 3.44)]
    body, edge = forged(arc + inner, set(range(12)), edge=0.20, ground=0.24, half=(0.03, 0.13, 0.25), smooth=22,
                        holes=[window], hole_rings=((0.11, 0.25), (0.0, 0.13)))
    # a rib across the window, so the crescent still looks forged from one piece
    body += both(box((0.12, 0.72, 0.24), LIGHT, 0.05).at(0.13, 1.36, 3.05))
    # the counterweight: a short blunt wedge that balances the crescent
    back = [(-0.18, 3.66), (-0.62, 3.70), (-1.18, 4.02), (-1.42, 3.05), (-1.18, 2.08), (-0.62, 2.40), (-0.18, 2.44)]
    b2, e2 = forged(back, {2, 3}, edge=0.13, ground=0.20, half=(0.10, 0.20, 0.31), smooth=20)
    body, edge = body + b2, edge + e2
    head = lathe([(0, 2.18), (0.27, 2.18, BRASS), (0.36, 2.34, BRASS_FLAT), (0.33, 2.62, BRASS_FLAT), (0.33, 3.48, BRASS), (0.36, 3.74, BRASS), (0.27, 3.92, BRASS_FLAT), (0.17, 4.08, BRASS), (0.20, 4.2, BRASS_FLAT), (0, 4.72)], 8, BRASS_FLAT, TAU / 16, 20)
    guard = head + both(on_face(bezel(0.34, 0.15, 0.22, 8, TAU / 16), 0.26, 0, 3.05))
    gemmed = both(on_face(cut_gem(0.34, 0.24, 8, TAU / 16), 0.30, 0, 3.05))
    body, edge, guard, light = grown([body, edge, guard, gemmed], 1.24, 3.05, 4.93)
    guard += collar(3.0, 0.23, 0.26) + collar(1.12, 0.23, 0.24) + collar(-1.62, 0.23, 0.24)
    guard += lathe([(0, -2.36), (0.20, -2.28, BRASS_FLAT), (0.40, -1.98, BRASS), (0.31, -1.66, BRASS_FLAT), (0, -1.66)], 6, BRASS_FLAT, 0, 20)
    grip = lathe([(0, -1.7), (0.19, -1.7, MAIN), (0.18, 1.0, MAIN), (0.19, 3.95, MAIN), (0, 3.95)], 8, MAIN, TAU / 16, 50) + wrapped(-1.52, 1.02, 0.235, 8)
    return dict(
        parts=dict(Blade=body, Edge=edge, Guard=guard, Grip=grip, Gem=light),
        looks=dict(Blade="#6b5468", Edge="#ff4a20", Guard="#e8ab3f", Grip="#7a3230", Gem="#ff2f22"),
        base=(0, 1.85, 3.2), tip=(0, 1.85, 6.85), left=(0, 0, -1.15),
    )


WEAPONS = dict(Greatsword=greatsword, DualDaggers=dagger, Spear=spear, BattleAxe=battle_axe)
NEON = ("Edge", "Gem")


def build():
    """name -> {parts: name -> Mesh, looks, base, tip, left}"""
    out = {}
    for name, make in WEAPONS.items():
        w = make()
        whole = join(list(w["parts"].values()))
        size = whole.bounds()
        meshes = {}
        for part, shape in w["parts"].items():
            glow = part in NEON
            lo, hi = shape.bounds()
            # blades darken towards the guard, so the head stays the brightest thing on the weapon
            fade = (lambda P, N: np.repeat(0.74 + 0.26 * np.clip((P[:, 2:3] - lo[2]) / (hi[2] - lo[2]), 0, 1) ** 0.8, 3, 1)) if part == "Blade" else None
            meshes[part] = finish(shape, f"{name}/{part}", ao=0.0 if glow else 0.7, reach=0.5, tint="#8c86a8", rays=24, grade=fade)
        w["parts"], w["bounds"] = meshes, size
        out[name] = w
    return out
