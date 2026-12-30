"""The pieces the arena is made of. Every function returns a Shape around its own origin; arena.py places them.

Local axes for anything that belongs to an island: +x points away from the arena's centre, z = 0 is the walking surface.
Colours: warm ochre rock, mossy green lips, cool blue-violet slate for everything built, brass inlays, a few glows.
"""
import math, random
import numpy as np
from kit import *

T8 = math.tan(TAU / 16)

# Slate, from light to dark
S1, S2, S3, S4, S5 = "#b4b2d0", "#9d9cc0", "#7c7eac", "#5b5f92", "#42456f"
# Floors: greyer and a little warmer than the slate around them, so that fighters stand out
F1, F2, F3, F_ROAD = "#b9b1b6", "#a79fa8", "#857e90", "#c6bcba"
BRASS, BRASS_D = "#e8b04a", "#b07a35"
ROCK = ("#e6a063", "#cb7d49", "#8e4f45", "#573a5c")  # sunlit top to shaded tip
MOSS = ("#9cc654", "#6fa445", "#4b7c3c")
WOOD, WOOD_D = "#a8683f", "#704231"
CLOTH = "#ffffff"


def lum(c):
    return np.asarray(c).mean(-1, keepdims=True)


# Rock ------------------------------------------------------------------------------------------------------------------
def rock_paint(depth, seed=0, ramp=ROCK, z0=0.0):
    """Layers and height give the colour; the shape's own colours (white edges, grey faces) are kept as light and dark"""
    c = [rgb(h) for h in ramp]

    def fn(mid, nor, col):
        t = np.clip((z0 - mid[:, 2]) / depth, 0, 1)
        t = np.clip(t + np.array([wobble(p, 0.12, seed) for p in mid]) * 0.13, 0, 1)
        out = np.stack([np.interp(t, (0, 0.28, 0.66, 1), [k[i] for k in c]) for i in range(3)], 1)
        layers = 1 + 0.07 * np.sign(np.sin(mid[:, 2] * 1.15 + np.array([wobble(p, 0.06, seed + 3) for p in mid]) * 4))
        shade = 0.92 + 0.16 * nor[:, 2] + 0.05 * nor[:, 0]
        return out * (layers * shade)[:, None] * lum(col) / 0.86
    return fn


def clip_octagon(p, outer=None, inner=None):
    k = max(p[0] * math.cos(a) + p[1] * math.sin(a) for a in np.arange(8) * TAU / 8)
    if outer and k > outer:
        return (p[0] * outer / k, p[1] * outer / k, p[2])
    if inner and k < inner:
        f = inner / max(k, 0.5)
        return (p[0] * f, p[1] * f, p[2])
    return p


def column(rng, x, y, r, depth, sides=6, lean=0.25, outer=None, inner=None, top=0.0, stretch=1.0, edge=0.07):
    """One hanging strand of cliff: a faceted column that narrows to a broken point"""
    pts, turn = [], rng.uniform(0, TAU)
    away = math.atan2(y, x)
    for z, s in ((0, 1.0), (-0.30, 0.97), (-0.66, 0.70), (-0.9, 0.36), (-1.0, 0.14)):
        shift = 1 - lean * (-z) ** 1.4
        for k in range(sides if s > 0.2 else 3):
            a = turn + TAU * k / (sides if s > 0.2 else 3) + rng.uniform(-0.25, 0.25)
            q = r * s * rng.uniform(0.86, 1.1)
            u, v = math.cos(a) * q, math.sin(a) * q * stretch
            px = x * shift + u * math.cos(away) - v * math.sin(away)
            py = y * shift + u * math.sin(away) + v * math.cos(away)
            pz = top + z * depth + (rng.uniform(-0.05, 0.05) * depth if z else 0)
            pts.append(clip_octagon((px, py, pz), outer, inner))
    return hull(pts, "#dcdcdc", r * edge, 1.25, merge=15)


def cliff(apothem, depth, seed, rings, top, inner=None, ramp=ROCK, edge=0.07):
    """The underside of an island: rings of (radius share, columns, width share, depth from, depth to)"""
    rng = random.Random(seed)
    out = []
    for share, count, width, d0, d1 in rings:
        turn = rng.uniform(0, TAU)
        for k in range(count):
            a = turn + TAU * (k + rng.uniform(-0.18, 0.18)) / count
            r = apothem * share
            w = apothem * width * rng.uniform(0.85, 1.2)
            out.append(column(rng, r * math.cos(a), r * math.sin(a), w, depth * rng.uniform(d0, d1), rng.choice((5, 6, 6, 7)), 0.22,
                              apothem * 0.99, inner, top, edge=edge))
    s = join(out)
    return s.paint(rock_paint(depth, seed, ramp, top))


def boulder(rng, r, colour="#dcdcdc", flat_bottom=True, squash=0.75, points=13):
    pts = []
    for _ in range(points):
        v = unit(np.array([rng.gauss(0, 1), rng.gauss(0, 1), rng.gauss(0, 1)]))
        v = v * r * rng.uniform(0.8, 1.1)
        v[2] *= squash
        if flat_bottom:
            v[2] = max(v[2], -r * 0.25)
        pts.append(v)
    return hull(pts, colour, r * 0.10, 1.22, merge=16)


def slate_paint(light=S2, dark=S4, seed=0):
    a, b = rgb(light), rgb(dark)

    def fn(mid, nor, col):
        k = np.clip(0.55 + 0.5 * nor[:, 2] + np.array([wobble(p, 0.3, seed) for p in mid]) * 0.3, 0, 1)[:, None]
        return (b * (1 - k) + a * k) * lum(col) / 0.86
    return fn


# Moss and grass ----------------------------------------------------------------------------------------------------------
def outline_points(apothem, n):
    """Points along the octagon's edge, corners included, going round counter-clockwise"""
    c = octagon(apothem)
    per = n // 8
    return [(c[i][0] + (c[(i + 1) % 8][0] - c[i][0]) * k / per, c[i][1] + (c[(i + 1) % 8][1] - c[i][1]) * k / per) for i in range(8) for k in range(per)]


def meadow(apothem, seed, moss=MOSS, n=80, drop=(0.9, 3.4), hole=None):
    """A mossy top with a thick lip that hangs over the rock in uneven tongues"""
    rng = random.Random(seed)
    edge = np.array(outline_points(apothem, n))
    out_dir = unit(edge)
    lengths, i = [], 0
    while i < n:  # tongues: a few points wide, each its own length
        w = rng.choice((3, 4, 4, 5, 6))
        l = rng.uniform(*drop) if rng.random() < 0.8 else drop[1] * 1.25
        for k in range(w):
            lengths.append(max(drop[0] * 0.55, l * math.sin(math.pi * (k + 0.5) / w) ** 0.7))
        i += w
    lengths = np.array(lengths[:n])
    bulge = np.array([rng.uniform(0.10, 0.42) for _ in range(n)])
    V, F, C = [], [], []

    def ring(xy, z):
        a = len(V)
        z = np.broadcast_to(z, n)
        V.extend((p[0], p[1], q) for p, q in zip(xy, z))
        return a

    light, main, dark = (rgb(c) for c in moss)
    rings = [ring(edge * (1 - s), -0.04) for s in (0.80, 0.55, 0.32, 0.13, 0.035)]
    rings.append(ring(edge + out_dir * (bulge * 0.5)[:, None], -0.32))
    rings.append(ring(edge + out_dir * bulge[:, None], -0.62 - lengths * 0.3))
    rings.append(ring(edge + out_dir * (bulge * 0.55)[:, None], -0.5 - lengths))
    rings.append(ring(edge - out_dir * 0.9, -0.3 - lengths * 0.75))
    F.append(tuple(range(n))); C.append(main)
    colours = [main, main, main, main * 1.02, light, light * 0.97, main * 0.92, dark]
    for a, b, c in zip(rings, rings[1:], colours):
        for i in range(n):
            j = (i + 1) % n
            F.append((a + i, b + i, b + j, a + j)); C.append(c)
    s = Shape(V, F, np.array(C), 62)
    # soft patches of lighter and darker moss
    def fn(mid, nor, col):
        k = np.array([wobble(p, 0.16, seed) + 0.5 * wobble(p, 0.45, seed + 5) for p in mid])[:, None]
        return col * (1 + 0.09 * k)
    return s.paint(fn)


def patches(seed, amount=0.10, scale=0.12):
    """For finish(grade=): soft light and dark patches, on upward faces only"""
    def fn(P, N):
        k = np.array([wobble(p, scale, seed) + 0.6 * wobble(p, scale * 3, seed + 2) for p in P])
        k = np.where(N[:, 2] > 0.7, k * amount, k * amount * 0.3)
        return 1 + k[:, None] * np.array([1.0, 0.75, 0.6])
    return fn


def tuft(rng, h, colour, n=5):
    out = []
    for i in range(n):
        a = TAU * i / n + rng.uniform(-0.4, 0.4)
        r, q = rng.uniform(0.05, 0.2) * h, rng.uniform(0.65, 1.1) * h
        x, y = math.cos(a) * r, math.sin(a) * r
        w = 0.11 * h
        tip = (x * 3.4, y * 3.4, q)
        base = [(x + w * math.cos(a + TAU * k / 3), y + w * math.sin(a + TAU * k / 3), -0.1) for k in range(3)]
        out.append(Shape(base + [tip], [(0, 1, 3), (1, 2, 3), (2, 0, 3)], rgb(colour) * rng.uniform(0.85, 1.12), 70))
    s = join(out)
    s.C = np.clip(s.C, 0, 1)
    return s


def flower(rng, h, petal, heart="#ffe08a"):
    a = rng.uniform(0, TAU)
    x, y = math.cos(a) * h * 0.2, math.sin(a) * h * 0.2
    stem = tube([(0, 0, -0.1), (x * 0.4, y * 0.4, h * 0.6), (x, y, h)], 0.035, 3, MOSS[2], cap=False)
    head = lathe([(0, 0), (0.17, 0.10, petal), (0.24, 0.17, petal), (0.08, 0.13, heart), (0, 0.2)], 5, petal, a, smooth=20).at(x, y, h)
    return stem + head


def pine(h, r, colour="#35685a", trunk="#6a4638", tiers=4, seed=0):
    """Dark cone of a tree: an upright accent"""
    rng = random.Random(seed)
    out = [lathe([(r * 0.16, -0.3), (r * 0.12, h * 0.3)], 6, trunk)]
    for i in range(tiers):
        k = i / tiers
        z0, z1 = h * (0.16 + 0.70 * k), h * min(1.0, 0.16 + 0.70 * k + 0.40 - 0.05 * i)
        q = r * (1 - 0.78 * k)
        n = 9
        ring = [(q * (1.0 if j % 2 else 0.80) * math.cos(TAU * j / n + i), q * (1.0 if j % 2 else 0.80) * math.sin(TAU * j / n + i), z0 - (0.05 * h if j % 2 else 0)) for j in range(n)]
        lean = (rng.uniform(-0.04, 0.04) * h, rng.uniform(-0.04, 0.04) * h)
        V = ring + [(lean[0] * k, lean[1] * k, z1), (0, 0, z0 + 0.06 * h)]
        F = [(j, (j + 1) % n, n) for j in range(n)] + [((j + 1) % n, j, n + 1) for j in range(n)]
        c = rgb(colour) * (0.82 + 0.42 * k)
        out.append(Shape(V, F, [c * (1.06 if j % 2 else 0.94) for j in range(n)] + [c * 0.55] * n, 25))
    s = join(out)
    s.C = np.clip(s.C, 0, 1)
    return s


# Paving ----------------------------------------------------------------------------------------------------------------
def tone(rng, c, amount=0.04):
    return np.clip(rgb(c) * (1 + rng.uniform(-amount, amount)) + rng.uniform(-amount, amount) * 0.15, 0, 1)


def fan(rng, d0, d1, count, colour, rib=0.35, gap=0.07, z=0.0, depth=0.4, amount=0.03, width=0.09, split=0.0, edge=1.10):
    """A row of paving stones between two distances from the centre, filling one eighth of the octagon"""
    out = []
    y = lambda d, f: f * (d * T8 - rib)
    for i in range(count):
        f0, f1 = -1 + 2 * i / count, -1 + 2 * (i + 1) / count
        a, b = d0 + gap, d1 - gap
        quad = [(a, y(a, f0) + gap), (b, y(b, f0) + gap), (b, y(b, f1) - gap), (a, y(a, f1) - gap)]
        if quad[3][1] - quad[0][1] < 0.3:
            quad = [(a, 0.0), quad[1], quad[2]]
        c = tone(rng, colour, amount)
        if len(quad) == 4 and rng.random() < split:  # a stone broken in two
            s, t = rng.uniform(0.3, 0.7), rng.uniform(0.3, 0.7)
            q = [np.array(p) for p in quad]
            m, n = q[0] + (q[1] - q[0]) * s, q[3] + (q[2] - q[3]) * t
            g = unit(q[1] - q[0]) * 0.05
            out.append(tile([q[0], m - g, n - g, q[3]], z, depth, c, width, edge))
            out.append(tile([m + g, q[1], q[2], n + g], z - 0.05, depth, c * 0.95, width, edge))
        else:
            out.append(tile(quad, z, depth, c, width, edge))
    return join(out)


def beside(rng, d0, d1, sizes, colour, clear, rib=0.35, gap=0.07, depth=0.4, amount=0.03, width=0.09, edge=1.10):
    """A row of paving on both sides of a road that is 2 * clear wide. sizes: about how wide the stones are"""
    out = []
    a, b = d0 + gap, d1 - gap
    ya, yb = a * T8 - rib, b * T8 - rib
    if yb - clear < 0.4:
        return Shape()
    n = max(1, round(((ya + yb) / 2 - clear) / sizes))
    for side in (-1, 1):
        for i in range(n):
            lo = lambda y: clear + max(y - clear, 0.0) * i / n + gap
            hi = lambda y: clear + max(y - clear, 0.0) * (i + 1) / n - gap
            quad = [(a, side * lo(ya)), (b, side * lo(yb)), (b, side * hi(yb)), (a, side * hi(ya))]
            if hi(ya) - lo(ya) < 0.25:  # the sector is still too narrow here: a three-cornered stone
                quad = [(a + (b - a) * max(0.0, (clear + 2 * gap - ya) / max(yb - ya, 1e-6)), side * lo(clear)), (b, side * lo(yb)), (b, side * hi(yb))]
            out.append(tile(quad, 0.0, depth, tone(rng, colour, amount), width, edge))
    return join(out)


def strip(x0, y0, x1, y1, w, z, h, colour, width=0.03, edge=1.1):
    """A flat bar between two points, for inlays and runes"""
    a, b = np.array([x0, y0], float), np.array([x1, y1], float)
    d = unit(b - a)
    n = np.array([-d[1], d[0]]) * w / 2
    return tile([a - n, b - n, b + n, a + n], z, h, colour, width, edge)


def ring_sector(kind, seed):
    """One eighth of the central ring, from the core to the rim, with the wall below. kind: 'road' leads to a bridge,
    'pad' to a launch pad. The middle stays calm so fighters stand out; detail is kept for the rim."""
    rng = random.Random(seed)
    A, core = 48.0, 15.0
    road = kind == "road"
    clear = 5.36
    out = []
    w = lambda d: d * T8
    base = Shape([(core, -w(core), -0.3), (A - 0.6, -w(A - 0.6), -0.3), (A - 0.6, w(A - 0.6), -0.3), (core, w(core), -0.3)], [(0, 1, 2, 3)], mix(S4, F2, 0.45))
    out.append(base)
    out.append(fan(rng, 15.0, 17.2, 3, S4, rib=0.0, width=0.14))
    out.append(fan(rng, 17.2, 17.7, 1, BRASS, rib=0.0, gap=0.0, width=0.05, z=-0.02))
    if road:
        out += [beside(rng, d0, d1, w0, c, clear, amount=q) for d0, d1, w0, c, q in (
            (17.7, 24.4, 3.0, F1, 0.03), (24.4, 31.2, 3.4, F1, 0.03), (31.2, 37.6, 3.6, mix(F1, F2, 0.4), 0.03), (38.1, 44.4, 4.0, F2, 0.05))]
    else:
        out += [fan(rng, 17.7, 24.4, 4, F1, split=0.08), fan(rng, 24.4, 31.2, 5, F1, split=0.10), fan(rng, 31.2, 37.6, 6, mix(F1, F2, 0.4), split=0.12),
                fan(rng, 38.1, 44.4, 7, F2, split=0.22, amount=0.05)]
    out.append(fan(rng, 37.6, 38.1, 1, BRASS, gap=0.0, width=0.05, z=-0.02))
    for side in (-1, 1):  # half of the rib shared with the next sector
        a, b = np.array([17.7, side * w(17.7)]), np.array([44.4, side * w(44.4)])
        n = np.array([-T8 * side, 1.0]); n = n / np.linalg.norm(n) * -side * 0.32
        out.append(tile([a, b, b + n, a + n], -0.02, 0.35, S3, 0.06))
        c, d = np.array([39.6, side * w(39.6)]), np.array([42.8, side * w(42.8)])
        m = (c + d) / 2
        out.append(tile([c, m + n * 2.6, d], 0.0, 0.35, BRASS, 0.08) if side < 0 else tile([d, m + n * 2.6, c], 0.0, 0.35, BRASS, 0.08))
    if road:
        d = 17.8
        while d < 44:
            e = min(d + rng.uniform(2.6, 3.4), 44.4)
            if e > 42.6:
                e = 44.4
            half = min(5.3, w(d) - 0.35)
            cut = rng.uniform(-1.6, 1.6)
            for a, b in ((-half, cut), (cut, half)):
                out.append(tile([(d + 0.06, a + 0.07), (e - 0.06, a + 0.07), (e - 0.06, b - 0.07), (d + 0.06, b - 0.07)], 0.0, 0.4, tone(rng, F_ROAD, 0.03), 0.1))
            d = e
    # rim: heavy dark kerb stones, flush with the floor
    count = 7
    for i in range(count):
        f0, f1 = -1 + 2 * i / count, -1 + 2 * (i + 1) / count
        a, b = 44.4 + 0.06, A
        jut = rng.uniform(0, 0.10)
        quad = [(a, f0 * w(a) + 0.07), (b - jut, f0 * w(b) + 0.07), (b - jut, f1 * w(b) - 0.07), (a, f1 * w(a) - 0.07)]
        out.append(tile(quad, 0.0, 1.7, tone(rng, S5 if i % 2 else S4, 0.06), 0.22, 1.28))
        if i % 2 == 0:
            m = (f0 + f1) / 2 * w(46.2)
            out.append(tile([(45.5, m), (46.2, m - 0.7), (46.9, m), (46.2, m + 0.7)], 0.03, 0.3, BRASS, 0.08))
    # wall below: a brass band, then big courses
    face = lambda d, z0, z1, n, c, bev, amount=0.07: [box((1.6, 2 * w(d) / n - 0.08, z1 - z0 - 0.06), tone(rng, c, amount), bev, 1.22).at(d - 0.8 - rng.uniform(0, 0.12), (-1 + (2 * i + 1) / n) * w(d), (z0 + z1) / 2) for i in range(n)]
    out += face(47.3, -2.4, -1.6, 1, BRASS, 0.12)
    out += face(47.9, -4.3, -2.4, 6, S3, 0.2)
    out += face(47.6, -6.2, -4.3, 5, S4, 0.2)
    # the shaft around the core
    inner = [box((1.4, 2 * w(15) / 3 - 0.05, 2.8), tone(rng, S5, 0.06), 0.15, 1.2).at(15.72, (-1 + (2 * i + 1) / 3) * w(15.2), z) for i in range(3) for z in (-1.8, -4.7)]
    return join(out + inner)


def buttress():
    """Clasps a corner of the central wall. Stays below the edge, so it never looks like floor."""
    s = prism([(-1.4, -1.5), (1.0, -1.15), (1.0, 1.15), (-1.4, 1.5)], -9.5, -1.9, S4, 0.28, 1.25, top=1.12)
    s += prism([(-1.4, -1.8), (1.5, -1.45), (1.5, 1.45), (-1.4, 1.8)], -2.9, -1.75, BRASS, 0.2, 1.15)
    s += hull([(-1.2, -1.2, -9.4), (-1.2, 1.2, -9.4), (0.9, 1.0, -9.4), (0.9, -1.0, -9.4), (-0.6, 0, -13.2)], S5, 0.12, 1.25)
    return s


GLYPHS = [  # strokes in a box from -1 to 1
    [(-0.7, -1, -0.7, 1), (-0.7, 1, 0.7, 0.2), (0.7, 0.2, -0.7, -0.3)],
    [(0, -1, 0, 1), (0, 1, 0.8, 0.3), (0, 1, -0.8, 0.3)],
    [(-0.7, -1, -0.7, 1), (0.7, -1, 0.7, 1), (-0.7, 0.3, 0.7, -0.3)],
    [(0, -1, 0.8, 0), (0.8, 0, 0, 1), (0, 1, -0.8, 0), (-0.8, 0, 0, -1)],
    [(0.6, 1, -0.6, 0.1), (-0.6, 0.1, 0.6, -0.1), (0.6, -0.1, -0.6, -1)],
    [(-0.8, 1, 0, 0), (0.8, 1, 0, 0), (0, 0, 0, -1)],
    [(-0.7, -1, 0, 1), (0, 1, 0.7, -1), (-0.4, -0.2, 0.4, -0.2)],
    [(-0.8, -0.8, 0.8, 0.8), (-0.8, 0.8, 0.8, -0.8)],
]


def core_wedge(seed):
    rng = random.Random(seed)
    w = lambda d: d * T8
    out = [prism([(0.12, 0), (14.95, -w(14.95) + 0.05), (14.95, w(14.95) - 0.05)], -4.2, -0.3, S5, 0.12, 1.2)]
    out.append(fan(rng, 0.0, 4.7, 1, F3, rib=0.1, width=0.14, edge=1.16))
    out.append(fan(rng, 5.1, 10.4, 1, mix(F2, F3, 0.35), rib=0.16, width=0.16, amount=0.02, edge=1.16))
    out.append(fan(rng, 10.8, 14.97, 3, F3, rib=0.10, width=0.14, edge=1.16))
    pts = [(d + rng.uniform(-0.4, 0.4), y * w(d) * 0.86, z + rng.uniform(-0.3, 0.3)) for d, z in ((2, -4), (13.6, -4), (4, -6.4), (10.5, -7.0)) for y in (-1, 1)]
    out.append(hull(pts, "#dcdcdc", 0.3, 1.25, 12).paint(rock_paint(10, seed, z0=0)))
    return join(out)


def core_glow(k):
    """The light in a wedge: two rings and a rune"""
    w = lambda d: d * T8
    out = [strip(d, -w(d) + 0.1, d, w(d) - 0.1, 0.30, -0.03, 0.2, "#ffffff", 0.0) for d in (4.9, 10.6)]
    for x0, y0, x1, y1 in GLYPHS[k % 8]:
        out.append(strip(8.0 - y0 * 1.55, x0 * 1.3, 8.0 - y1 * 1.55, x1 * 1.3, 0.34, 0.03, 0.2, "#ffffff", 0.0))
    return join(out)


def flagstones(rng, places, colour, size=1.5, z=0.0):
    """Irregular stones around the given points: (x, y, radius)"""
    out = []
    for x, y, r in places:
        n = rng.choice((5, 6, 6, 7))
        a = rng.uniform(0, TAU)
        pts = [(x + r * rng.uniform(0.82, 1.08) * math.cos(a + TAU * k / n), y + r * rng.uniform(0.82, 1.08) * math.sin(a + TAU * k / n)) for k in range(n)]
        out.append(tile(pts, z, 0.35, tone(rng, colour, 0.06), 0.13, 1.14))
    return join(out)


def arc_stones(rng, cx, cy, r0, r1, count, colour, keep=1.0, start=0.0, limit=None, steps=2):
    out = []
    for i in range(count):
        if rng.random() > keep:
            continue
        a0, a1 = start + TAU * i / count + 0.012 * 8 / r0, start + TAU * (i + 1) / count - 0.012 * 8 / r0
        r = r1 + rng.uniform(-0.25, 0.25) * (r1 - r0) * 0.5
        ang = [a0 + (a1 - a0) * k / steps for k in range(steps + 1)]
        pts = [(cx + r0 * math.cos(a), cy + r0 * math.sin(a)) for a in ang[::-1]] + [(cx + r * math.cos(a), cy + r * math.sin(a)) for a in ang]
        if limit and any(not limit(*p) for p in pts):
            continue
        out.append(tile(pts, 0.0, 0.35, tone(rng, colour, 0.05), 0.12, 1.14))
    return join(out)


def in_octagon(x, y, apothem):
    return max(x * math.cos(a) + y * math.sin(a) for a in np.arange(8) * TAU / 8) <= apothem


def outer_paving(seed, stone=F1, dark=F3):
    """Path from the bridge, a ring round the vent and one round the launch pad"""
    rng = random.Random(seed)
    inside = lambda x, y: in_octagon(x, y, 21.2)
    out = [arc_stones(rng, 4, 0, 5.35, 8.3, 13, stone), arc_stones(rng, 4, 0, 8.5, 10.6, 18, dark, 0.62, 0.1, inside)]
    out.append(arc_stones(rng, -10.13, -12.38, 3.75, 5.2, 11, dark, 0.95, 0.2, inside, 1))
    x = -21.7
    while x < -6.0:
        e = x + rng.uniform(2.2, 3.0)
        cuts = [-4.6 + rng.uniform(-0.4, 0.4), rng.uniform(-1.9, -0.9), rng.uniform(0.9, 1.9), 4.6 + rng.uniform(-0.4, 0.4)]
        for a, b in zip(cuts, cuts[1:]):
            q = [(x + 0.08, a + 0.1), (e - 0.08, a + 0.1), (e - 0.08, b - 0.1), (x + 0.08, b - 0.1)]
            if all(math.hypot(px - 4, py) > 8.5 for px, py in q):
                out.append(tile(q, 0.0, 0.35, tone(rng, stone, 0.06), 0.12, 1.14))
        x = e
    return join(out)


def duel_paving(seed=36, stone=F1, dark=F3):
    """Two rings of stones round the core of the duel arena"""
    rng = random.Random(seed)
    return join([arc_stones(rng, 0, 0, 16.7, 19.6, 30, stone), arc_stones(rng, 0, 0, 23.2, 25.8, 40, dark, 0.75, 0.1)])


def base_paving(seed=37, stone=F1, dark=F3):
    """Island of a flag: a path from each of the two bridges, a ring where they meet, one round the flag and one round the pad"""
    rng = random.Random(seed)
    inside = lambda x, y: in_octagon(x, y, 28.2)
    out = [arc_stones(rng, 0, 0, 2.6, 5.0, 9, dark), arc_stones(rng, 13, 0, 5.5, 7.7, 15, stone), arc_stones(rng, 13, 0, 7.9, 9.4, 20, dark, 0.6, 0.1, inside)]
    out.append(arc_stones(rng, -24, 0, 3.75, 5.2, 11, dark, 0.95, 0.2, inside, 1))
    for turn in (135, 225):
        x = 5.8
        while x < 26.4:
            e = min(x + rng.uniform(2.2, 3.0), 28.6)
            cuts = [-4.6 + rng.uniform(-0.4, 0.4), rng.uniform(-1.9, -0.9), rng.uniform(0.9, 1.9), 4.6 + rng.uniform(-0.4, 0.4)]
            for a, b in zip(cuts, cuts[1:]):
                q = [(x + 0.08, a + 0.1), (e - 0.08, a + 0.1), (e - 0.08, b - 0.1), (x + 0.08, b - 0.1)]
                out.append(tile(q, 0.0, 0.35, tone(rng, stone, 0.06), 0.12, 1.14).turned("Z", turn))
            x = e
    return join(out)


# Landmarks ---------------------------------------------------------------------------------------------------------------
def courses(rng, w, d, h, rows, colour, jitter=0.12, taper=1.0, bev=0.2, amount=0.07):
    """A pier of big stacked blocks"""
    out, z = [], 0.0
    for i in range(rows):
        k = i / max(rows - 1, 1)
        q = 1 + (taper - 1) * k
        t = h / rows
        c = tone(rng, colour, amount)
        a, b = w * q + rng.uniform(-jitter, jitter), d * q + rng.uniform(-jitter, jitter)
        out.append(box((a, b, t - 0.05), c, bev, 1.22).turned("Z", rng.uniform(-2, 2)).at(rng.uniform(-1, 1) * jitter * 0.5, rng.uniform(-1, 1) * jitter * 0.5, z + t / 2))
        z += t
    return join(out)


def mound(rng, x0, x1, half, h, seed, ramp=ROCK, count=7):
    """Low rock the landmark stands on, partly beyond the edge of the island"""
    out = []
    for i in range(count):
        y = -half + 2 * half * (i + 0.5) / count + rng.uniform(-0.5, 0.5)
        x = rng.uniform(x0 + 1.5, x1 - 1.5)
        r = rng.uniform(2.4, 3.6)
        pts = []
        for z, s in ((h * rng.uniform(0.75, 1.05), 0.62), (0.2, 1.0), (-4, 0.9), (-9 * rng.uniform(0.8, 1.3), 0.35)):
            for k in range(6):
                a = TAU * k / 6 + rng.uniform(-0.3, 0.3)
                pts.append((max(x + r * s * math.cos(a) * 1.1, x0), y + r * s * math.sin(a) * 1.15, z + rng.uniform(-0.2, 0.2)))
        out.append(hull(pts, "#dcdcdc", 0.24, 1.25, 14))
    return join(out).paint(rock_paint(22, seed, ramp, h))


def gate(seed=1):
    """Outer1: a two-pillar stone gate, readable from the far side of the arena"""
    rng = random.Random(seed)
    out = []
    for side in (-1, 1):
        out.append(box((5.2, 5.2, 1.6), S4, 0.3, 1.25).at(0, side * 8, 0.8))
        out.append(box((4.7, 4.7, 0.6), BRASS, 0.16, 1.15).at(0, side * 8, 1.85))
        out.append(courses(rng, 3.9, 3.9, 13.2, 6, S3, 0.16, 0.86).at(0, side * 8, 2.1))
        out.append(box((4.2, 4.2, 0.7), BRASS, 0.16, 1.15).at(0, side * 8, 15.6))
        out.append(box((4.9, 5.0, 1.5), S4, 0.3, 1.25, taper=(1.12, 1.12)).at(0, side * 8, 16.7))
    # the lintel: long, tipped up at the ends, one end broken off
    def beam(half0, half1, z, h, d, lift, c):
        ys = np.linspace(-half0, half1, 7)
        up = [lift * (abs(y) / 13) ** 2.4 for y in ys]
        poly = [(y, z + u) for y, u in zip(ys, up)] + [(y * 1.03, z + h + u * 1.35) for y, u in list(zip(ys, up))[::-1]]
        s = prism([(p[0], p[1]) for p in poly], -d / 2, d / 2, c, 0.28, 1.25)
        return Shape(s.V[:, [2, 0, 1]], s.F, s.C, s.K)
    out.append(beam(13.4, 13.4, 17.4, 2.6, 4.6, 2.4, S3))
    out.append(beam(14.6, 11.4, 20.0, 1.2, 5.6, 3.0, S5))
    out.append(beam(9.4, 9.4, 13.2, 1.3, 2.4, 0.0, S4))
    out.append(box((3.0, 2.6, 3.2), S4, 0.3, 1.25).at(0, 0, 15.7))
    out.append(boulder(rng, 1.3).paint(slate_paint(S3, S5, 2)).at(-0.8, 13.6, 22.6))
    out.append(boulder(rng, 0.8).paint(slate_paint(S3, S5, 3)).at(0.4, 15.0, 24.2))
    for x, y, r in ((-3.4, 5.0, 1.0), (-2.9, 11.6, 0.8), (3.0, -4.6, 1.1)):
        out.append(boulder(rng, r).paint(slate_paint(S2, S4, 4)).at(x, y, 0.1))
    return join(out)


def gate_glow():
    out = [both_x(gem(1.25, 3.4, 6, "#ffffff", 0.62, 0.0).at(0, 0, 8.4))]
    for side in (-1, 1):
        for z in (6.2, 10.6):
            g = GLYPHS[1 if z < 8 else 3]
            for x0, y0, x1, y1 in g:
                bar = strip(x0 * 0.75, y0 * 1.2, x1 * 0.75, y1 * 1.2, 0.26, 0.12, 0.3, "#ffffff", 0.0)
                out.append(Shape(np.stack([-bar.V[:, 2] - 1.86, -bar.V[:, 0], bar.V[:, 1]], 1), bar.F, bar.C, bar.K).at(0, side * 8, z))
    return join(out)


def arch(half, leg, under, lintel, seed=6):
    """Spans the mouth of a bridge: wide enough to swing through, and its lintel is something to hook"""
    rng = random.Random(seed)
    out = []
    for side in (-1, 1):
        out.append(box((leg + 0.3, leg + 0.3, 1.5), S5, 0.26, 1.25).at(0, side * half, 0.7))
        out.append(box((leg, leg, 0.5), BRASS, 0.14, 1.15).at(0, side * half, 1.7))
        out.append(courses(rng, leg * 0.88, leg * 0.88, under - 3.6, 5, S3, 0.12, 0.9).at(0, side * half, 1.95))
        out.append(box((leg, leg + 0.6, 1.65), S4, 0.26, 1.25, taper=(1.05, 1.12)).at(0, side * half, under - 0.83))
    long = 2 * half + leg
    out.append(box((leg, long, lintel - 0.7), S3, 0.28, 1.25).at(0, 0, under + (lintel - 0.7) / 2))
    out.append(box((leg + 0.5, long + 1.4, 0.7), S5, 0.2, 1.25).at(0, 0, under + lintel - 0.35))
    for x in (-1, 1):
        out.append(box((0.24, long - 2.0, 0.4), BRASS, 0.06, 1.15).at(x * (leg / 2 + 0.02), 0, under + 0.7))
    return join(out)


def both_x(s):
    return s


def grove(seed=2, light="#d6fff4", main="#6ff0de", deep="#3f8fd0"):
    """Outer2: a fan of giant crystals"""
    rng = random.Random(seed)
    out = []
    for x, y, r, h, lean, way in ((1.2, 0, 2.7, 20, 4, 180), (0.4, -4.4, 1.9, 14.5, 13, -95), (0.6, 4.6, 2.0, 12.5, 15, 95), (-1.4, 1.8, 1.25, 8.6, 14, 150),
                                  (2.6, -7.4, 1.4, 9.5, 24, -80), (2.2, 7.8, 1.3, 8.4, 26, 80), (-1.6, -2.4, 0.95, 5.6, 20, 200), (-0.8, 9.6, 0.7, 4.2, 26, 110), (-0.6, -9.6, 0.8, 4.6, 24, -110)):
        c = crystal(r, h, 6, mix(light, main, 0.55), 0.26, lean, rng.uniform(0, 1), deep=deep).turned("Z", way)
        out.append(c.at(x, y, 0.2))
    return join(out)


def grove_glow(seed=5):
    rng = random.Random(seed)
    return join([crystal(r, h, 5, "#ffffff", 0.35, lean, rng.uniform(0, 1), deep="#d8d8d8").turned("Z", way).at(x, y, 0.6)
                 for x, y, r, h, lean, way in ((-2.4, -0.4, 0.5, 3.4, 16, 170), (-1.9, 4.2, 0.45, 2.8, 22, 130), (-1.9, -5.6, 0.5, 3.0, 22, 220), (3.4, 2.4, 0.7, 6.4, 16, 30))])


def fallen_sword():
    """Outer3: a giant's broken sword, driven into the rock"""
    half = 2.5
    blade = [(-half, -3), (half, -3), (half, 7.4), (half - 0.9, 8.0), (half - 1.2, 9.6), (half, 10.2), (half, 15.6), (-half, 15.6), (-half, 5.2), (-half + 0.8, 4.4), (-half + 0.6, 3.2), (-half, 2.8)]
    s = slab(blade, [(0, 0.12), (0.9, 0.66)], colour=S3, bevel_colour=S1, rim_colour="#d9d8ee", smooth=20)
    s += both_sides(box((0.24, 0.7, 11.5), S5, 0.08, 1.2).at(0.68, 0, 9.4))
    guard = [(0, 15.2), (3.2, 15.4), (6.2, 14.2), (7.0, 15.6), (6.2, 17.2), (3.0, 17.4), (1.4, 18.3), (-1.4, 18.3), (-3.0, 17.4), (-6.2, 17.2), (-7.0, 15.6), (-6.2, 14.2), (-3.2, 15.4)]
    s += slab(guard, [(0, 0.7), (0.5, 1.35)], colour=BRASS_D, bevel_colour=BRASS, smooth=20)
    grip = [(0, 18.0)]
    for i in range(5):
        z = 18.2 + i * 1.02
        grip += [(0.72, z, "#8a3b3f"), (0.86, z + 0.2, "#a34c48"), (0.86, z + 0.72, "#6d2f3c"), (0.72, z + 0.96, "#4c2436")]
    s += lathe(grip + [(0, 23.4)], 8, "#7a3440", TAU / 16, 35)
    s += lathe([(0, 23.0), (1.0, 23.2, BRASS_D), (1.55, 24.3, BRASS), (1.1, 25.4, BRASS), (0, 25.8)], 6, BRASS, 0, 20)
    # a torn cloth tied under the guard
    path = smooth_path([(0.4, 14.6), (3.4, 13.0), (4.4, 9.8), (6.4, 7.6)], 3)
    s += ribbon(path, 1.5, 2.6, "#c9444a", 0.5, 0.95)
    s += ribbon(smooth_path([(-0.6, 14.8), (-2.8, 12.2), (-3.2, 9.6), (-4.8, 8.2)], 3), 1.2, 1.9, "#b23a48", -0.5, 0.95)
    s += tube([(0.75, -2.9, 14.6), (0.95, 0, 14.75), (0.75, 2.9, 14.6)], 0.42, 6, "#c9444a") + tube([(-0.75, -2.9, 14.6), (-0.95, 0, 14.75), (-0.75, 2.9, 14.6)], 0.42, 6, "#c9444a")
    return s


def both_sides(s):
    return s + s.mirrored("X")


def ribbon(mid, w0, w1, colour, curl, offset=0.0, thick=0.10):
    """A strip of cloth in the (y, z) plane along a path of (y, z) points"""
    k = np.linspace(0, 1, len(mid))
    t = unit(np.gradient(mid, axis=0))
    n = np.stack([-t[:, 1], t[:, 0]], 1) * ((w0 + (w1 - w0) * k) / 2)[:, None]
    a, b = mid + n, mid - n
    b[-1] = b[-1] + t[-1] * w1 * 0.5
    V, F = [], []
    for i in range(len(mid)):
        x = offset + curl * math.sin(k[i] * 6) * (0.3 + k[i])
        for q in (a[i], b[i]):
            V += [(x + thick / 2, q[0], q[1]), (x - thick / 2, q[0], q[1])]
    for i in range(len(mid) - 1):
        p, q = i * 4, i * 4 + 4
        F += [(p, p + 2, q + 2, q), (p + 1, q + 1, q + 3, p + 3), (p, q, q + 1, p + 1), (p + 2, p + 3, q + 3, q + 2)]
    F += [(0, 1, 3, 2), tuple(len(V) - 4 + i for i in (0, 2, 3, 1))]
    c = rgb(colour)
    s = Shape(V, F, colour, 50)
    if s.volume() < 0:
        s.F = [f[::-1] for f in s.F]
    return s.paint(lambda m, nn, col: np.clip(col * (0.86 + 0.18 * np.sin(m[:, 2:3] * 1.4 + m[:, 1:2])), 0, 1))


def tower(seed=4):
    """Outer4: an old watchtower with a broken crown and long banners"""
    rng = random.Random(seed)
    out = [prism(ngon(8, 5.4, TAU / 16), -0.5, 1.7, S5, 0.3, 1.25), prism(ngon(8, 4.9, TAU / 16), 1.7, 2.3, BRASS, 0.16, 1.15)]
    z = 2.3
    for row in range(7):  # courses of eight wide stones, turned half a stone each time
        r, h = 4.4 - row * 0.09, 2.3
        for k in range(8):
            a = TAU * (k + 0.5 * (row % 2)) / 8
            if row == 6 and k in (1, 2):
                continue
            w = 2 * r * math.tan(TAU / 16)
            out.append(box((1.5, w - 0.07, h - 0.07), tone(rng, S3 if (row + k) % 3 else S2, 0.07), 0.18, 1.2).at(r - 0.75 + rng.uniform(-0.08, 0.08), 0, z + h / 2).turned("Z", math.degrees(a)))
        z += h
    out.append(prism(ngon(8, 4.0, TAU / 16), 2, 16.4, S5, 0))
    out.append(prism(ngon(8, 5.6, TAU / 16), 16.2, 17.3, S4, 0.3, 1.25))
    for k in range(8):
        if k in (1, 2):
            continue
        out.append(box((1.5, 2.3, 2.3 if k != 0 else 1.2), tone(rng, S3, 0.06), 0.22, 1.22).at(4.5, 0, 17.3 + (1.15 if k != 0 else 0.6)).turned("Z", 45 * k))
    # broken stones hanging in the air next to the gap
    out.append(boulder(rng, 1.0).paint(slate_paint(S2, S4, 1)).at(4.4, 5.0, 17.6))
    out.append(boulder(rng, 0.7).paint(slate_paint(S2, S4, 2)).at(3.2, 6.9, 19.2))
    out.append(tube([(0, 0, 16.5), (0, 0, 31)], 0.28, 6, WOOD_D) + lathe([(0, 30.8), (0.6, 31.4, BRASS), (0, 32.6)], 6, BRASS, 0, 20))
    out.append(tube([(-4.9, -2.1, 15.2), (-4.9, 2.1, 15.2)], 0.2, 6, BRASS))
    # doorway
    out.append(prism([(-1.3, 0), (1.3, 0), (1.3, 2.8), (0.7, 3.7), (-0.7, 3.7), (-1.3, 2.8)], 0, 0.3, "#2d2b4d", 0.05).by(Matrix(((0, 0, -1, -4.45), (-1, 0, 0, 0), (0, 1, 0, 2.2), (0, 0, 0, 1)))))
    return join(out)


def tower_glow():
    """Lit windows and the lantern in the crown"""
    win = prism([(-0.5, 0), (0.5, 0), (0.5, 1.6), (0, 2.2), (-0.5, 1.6)], 0, 0.3, "#ffffff", 0)
    at = lambda a, z, r: win.by(Matrix(((0, 0, 1, r), (1, 0, 0, 0), (0, 1, 0, z), (0, 0, 0, 1)))).turned("Z", a)
    return join([at(135, 9.0, 3.95), at(225, 9.0, 3.95), at(90, 11.5, 3.95), at(270, 11.5, 3.95), at(0, 10, 3.95)] + [gem(0.7, 1.8, 6, "#ffffff", 0.5, 0.3).at(0, 0, 17.6)])


def flag(length, height, colour=CLOTH, wave=0.7):
    """A pennant flying along +y from its pole"""
    path = np.stack([np.linspace(0, length, 9), 0.35 * np.sin(np.linspace(0, 5, 9))], 1)
    s = ribbon(path, height, height * 0.35, colour, wave, thick=0.12)
    return s


def banner(w, h, seed=0):
    """Hanging cloth in the (y, z) plane, facing -x, with a brass rod and a woven emblem. White takes the part's colour."""
    n = 7
    V, F = [], []
    zs = np.linspace(0, -h, n)
    for i, z in enumerate(zs):
        x = 0.22 * math.sin(i * 1.3 + seed) * i / n
        for y in (-w / 2, 0, w / 2):
            tail = -h * 0.12 if (i == n - 1 and y == 0) else 0
            for t in (-0.06, 0.06):
                V.append((x + t, y, z - (0 if y == 0 else h * 0.10 if i == n - 1 else 0) - tail * -1 * 0))
    at = lambda i, j, k: i * 6 + j * 2 + k
    for i in range(n - 1):
        for j in range(2):
            F.append((at(i, j, 0), at(i, j + 1, 0), at(i + 1, j + 1, 0), at(i + 1, j, 0)))
            F.append((at(i, j, 1), at(i + 1, j, 1), at(i + 1, j + 1, 1), at(i, j + 1, 1)))
        F.append((at(i, 0, 0), at(i + 1, 0, 0), at(i + 1, 0, 1), at(i, 0, 1)))
        F.append((at(i, 2, 0), at(i, 2, 1), at(i + 1, 2, 1), at(i + 1, 2, 0)))
    for j in range(2):
        F.append((at(n - 1, j, 0), at(n - 1, j + 1, 0), at(n - 1, j + 1, 1), at(n - 1, j, 1)))
        F.append((at(0, j, 0), at(0, j, 1), at(0, j + 1, 1), at(0, j + 1, 0)))
    s = Shape(V, F, "#e6e6e6", 60)
    if s.volume() < 0:
        s.F = [f[::-1] for f in s.F]
    dark = lambda pts, z: Shape([(-0.16 + 0.10 * math.sin(2.6 + seed) * 0.3, y, z + q) for y, q in pts], [tuple(range(len(pts)))[::-1]], "#8f8f98")
    m = w * 0.30
    s += Shape([(-0.24, 0, -h * 0.30), (-0.24, m, -h * 0.30 - m * 1.4), (-0.24, 0, -h * 0.30 - m * 2.8), (-0.24, -m, -h * 0.30 - m * 1.4)], [(0, 1, 2, 3)], "#9a9aa6")
    if s.facts()[1][-1][0] > 0:
        s.F[-1] = s.F[-1][::-1]
    return s


# Moving things -------------------------------------------------------------------------------------------------------------
def high_top(seed=11):
    """A floating platform: carved slate with a brass star, clearly made and not grown"""
    rng = random.Random(seed)
    A = 13.0
    out = []
    for k in range(8):
        s = fan(rng, 0.0, 4.4, 1, S3, rib=0.12, width=0.12)
        s += fan(rng, 4.4, 4.8, 1, BRASS, rib=0, gap=0, width=0.05, z=-0.02)
        s += fan(rng, 4.8, 10.2, 2, F1, rib=0.14, amount=0.03)
        s += fan(rng, 10.2, A, 2, S4 if k % 2 else S5, rib=0.02, depth=1.5, width=0.2, edge=1.28)
        w = lambda d: d * T8
        s += Shape([(0, 0, -0.3), (A - 0.3, -w(A - 0.3), -0.3), (A - 0.3, w(A - 0.3), -0.3)], [(0, 1, 2)], S4)
        s += box((1.2, 2 * w(12.6) - 0.1, 0.7), BRASS, 0.14, 1.15).at(11.95, 0, -1.85)
        s += box((1.6, 2 * w(12.4) - 0.1, 1.7), S4, 0.24, 1.25).at(11.5, 0, -3.05)
        out.append(s.turned("Z", 45 * k))
    return join(out)


def high_rock(seed=12):
    s = cliff(12.2, 15, seed, ((0.60, 5, 0.52, 0.45, 0.75), (0.0, 1, 0.62, 1.0, 1.0)), -3.4)
    rng = random.Random(seed)
    for k in range(3):
        a = TAU * k / 3 + 0.4
        s += crystal(0.7, 4.2, 6, "#e6c8ff", 0.3, 16, 0, deep="#7a55c0").mirrored("Z").turned("Z", math.degrees(a)).at(6.5 * math.cos(a), 6.5 * math.sin(a), -8.6)
    return s


def high_glow():
    """A band of light in the wall, and a small star in the floor"""
    w = lambda d: d * T8
    out = []
    for k in range(8):
        s = box((0.4, 2 * w(12.7) - 0.6, 0.22), "#ffffff", 0).at(12.5, 0, -2.32)
        s += strip(5.6, 0, 9.4, 0, 0.26, 0.02, 0.2, "#ffffff", 0)
        out.append(s.turned("Z", 45 * k))
    return join(out)


def plank(seed):
    """Two boards and the beams they rest on. Along +x: 4.75 studs, across: 11."""
    rng = random.Random(seed)
    out = []
    x = -2.375
    for w in ((1.62, 1.56, 1.57) if seed % 2 else (2.45, 2.30)):
        a, b = 5.5 + rng.uniform(-0.45, 0.0), 5.5 + rng.uniform(-0.45, 0.0)
        c = tone(rng, WOOD if rng.random() < 0.6 else mix(WOOD, WOOD_D, 0.45), 0.10)
        out.append(prism([(x + 0.07, -a), (x + w - 0.07, -a + rng.uniform(-0.12, 0.12)), (x + w - 0.07, b), (x + 0.07, b + rng.uniform(-0.12, 0.12))], -0.62, 0.0, c, 0.12, 1.25))
        for y in (-3.7, 3.7):
            out.append(box((0.26, 0.26, 0.1), BRASS_D, 0.05).at(x + w / 2, y, 0.02))
        x += w
    for y in (-3.7, 3.7):
        out.append(box((4.7, 0.62, 0.6), WOOD_D, 0.1, 1.2).at(0, y, -0.92))
    return join(out)


def rail(k, n=8):
    """Rope on both sides for plank k of n (the first half; the other half is the same turned round)"""
    L = 4.75 * n
    x0 = -L / 2 + (k - 1) * L / n
    z = lambda x: 1.75 + 2.0 * abs(x / (L / 2)) ** 2.1
    out = []
    for y in (-5.25, 5.25):
        xs = np.linspace(x0, x0 + 4.75, 4)
        out.append(tube([(x - x0 - 2.375, y, z(x)) for x in xs], 0.13, 4, "#d9b27c"))
        if k > 1:
            out.append(tube([(-2.275, y, -0.3), (-2.275, y, z(x0))], 0.075, 4, "#b98f5e"))
            out.append(box((0.4, 0.34, 0.34), "#b98f5e", 0.08).at(-2.275, y, z(x0)))
    return join(out)


def post():
    """Bridge post with a lantern on top"""
    s = lathe([(0.95, -1.2, S5), (0.95, 0.36, S4), (0.80, 0.5, S5), (0.66, 0.5, S3), (0.60, 3.38, BRASS_D), (0.86, 3.38, BRASS), (0.86, 3.76, BRASS), (0.74, 3.88, BRASS), (0.58, 3.88, S5), (0.58, 4.05, S5), (0, 4.05)], 6, S3, 0, 20)
    for k in range(3):
        a = TAU * k / 3
        s += box((0.13, 0.13, 1.1), BRASS_D, 0).at(0.52 * math.cos(a), 0.52 * math.sin(a), 4.6)
    s += lathe([(0, 5.1), (0.84, 5.1, S5), (0.7, 5.35, S4), (0.16, 5.95, BRASS), (0.2, 6.1, BRASS), (0, 6.45)], 6, S5, 0, 20)
    return s


def post_glow():
    return gem(0.42, 1.05, 6, "#ffffff", 0.5, 0.6).at(0, 0, 4.05)


def pad_base():
    """Launch pad: a brass-rimmed disc. Everything lies within a finger's width of the floor."""
    s = lathe([(3.5, -0.2), (3.5, 0.03, BRASS), (3.28, 0.14, BRASS), (3.02, 0.14, BRASS_D), (2.96, 0.04, S5), (2.42, 0.04, S4), (2.36, 0.09, S4), (0, 0.09)], 18, S4, 0, 30)
    for k in range(4):
        s += box((0.7, 0.8, 0.12), S5, 0.04, 1.3).at(3.26, 0, 0.12).turned("Z", 45 + 90 * k)
    return s


def pad_glow():
    """The ring, and arrows that point to where the pad throws you (+x)"""
    s = lathe([(2.94, 0.0), (2.94, 0.10), (2.46, 0.10), (2.46, 0.0)], 18, "#ffffff", 0, 30)
    for x in (-1.1, 0.1, 1.3):
        s += tile([(x - 0.55, -1.15), (x + 0.45, 0), (x - 0.55, 1.15), (x - 1.0, 1.15), (x - 0.05, 0), (x - 1.0, -1.15)], 0.15, 0.1, "#ffffff", 0.0)
    return s


def vent_rock(seed=21):
    """Cracked dark crust over something hot"""
    rng = random.Random(seed)
    out = []
    n = 9
    for ring, (r0, r1, count) in enumerate(((0.0, 1.5, 1), (1.75, 3.35, 6), (3.6, 5.0, 10))):
        for k in range(count):
            a0, a1 = TAU * (k + 0.5 * ring) / count, TAU * (k + 1 + 0.5 * ring) / count
            if count == 1:
                pts = [(r1 * rng.uniform(0.75, 1.1) * math.cos(TAU * j / 7), r1 * rng.uniform(0.75, 1.1) * math.sin(TAU * j / 7)) for j in range(7)]
            else:
                g = 0.13
                j = lambda: rng.uniform(-0.18, 0.18)
                m = (a0 + a1) / 2
                pts = [((r0 + j()) * math.cos(a0 + g / max(r0, 1)), (r0 + j()) * math.sin(a0 + g / max(r0, 1))), ((r1 + j()) * math.cos(a0 + g / r1), (r1 + j()) * math.sin(a0 + g / r1)),
                       ((r1 + 0.1 + j()) * math.cos(m), (r1 + 0.1 + j()) * math.sin(m)), ((r1 + j()) * math.cos(a1 - g / r1), (r1 + j()) * math.sin(a1 - g / r1)),
                       ((r0 + j()) * math.cos(a1 - g / max(r0, 1)), (r0 + j()) * math.sin(a1 - g / max(r0, 1)))]
            out.append(tile(pts, rng.uniform(0.04, 0.16), 0.3, tone(rng, "#4a3a50" if ring < 2 else "#5a4458", 0.10), 0.16, 1.45))
    return join(out)


def vent_glow():
    return Shape([(x, y, 0.0) for x, y in ngon(20, 4.75)], [tuple(range(20))], "#ffffff")


def mover_body(seed=31):
    """The ferry: 14 across, 16 along, 2 deep. Teal metal and brass, so nobody takes it for the ground."""
    rng = random.Random(seed)
    s = prism([(-7, -6.4), (-5.6, -8), (5.6, -8), (7, -6.4), (7, 6.4), (5.6, 8), (-5.6, 8), (-7, 6.4)], -1.5, -0.12, S5, 0.3, 1.3)
    s += prism([(-6.2, -5.8), (-5.0, -7.2), (5.0, -7.2), (6.2, -5.8), (6.2, 5.8), (5.0, 7.2), (-5.0, 7.2), (-6.2, 5.8)], -2.6, -1.5, S4, 0.3, 1.25)
    for y in np.arange(-6.6, 6.7, 2.64):
        s += tile([(-4.6, y - 1.24), (4.6, y - 1.24), (4.6, y + 1.24), (-4.6, y + 1.24)], 0.0, 0.3, tone(rng, "#5fa3a8", 0.05), 0.12, 1.2)
    for x in (-5.7, 5.7):
        for y in np.arange(-5.0, 5.1, 3.33):
            s += tile([(x - 0.95, y - 1.6), (x + 0.95, y - 1.6), (x + 0.95, y + 1.6), (x - 0.95, y + 1.6)], 0.0, 0.3, tone(rng, S3, 0.05), 0.14, 1.25)
    for x in (-1, 1):
        for y in (-1, 1):
            s += prism([(x * 4.7, y * 8.05), (x * 5.75, y * 8.05), (x * 7.05, y * 6.55), (x * 7.05, y * 5.4), (x * 6.2, y * 5.4), (x * 4.7, y * 7.2)], -1.7, 0.02, BRASS, 0.16, 1.15)
            s += lathe([(0, -5.0), (0.5, -4.4, BRASS_D), (1.3, -3.2, BRASS), (1.0, -2.5, S5), (0, -2.5)], 8, BRASS, 0, 20).at(x * 4.0, y * 5.0, 0)
    s += hull([(a * 4.4, b * 5.4, -2.5) for a in (-1, 1) for b in (-1, 1)] + [(a * 1.6, b * 3.0, -4.6) for a in (-1, 1) for b in (-1, 1)], S5, 0.3, 1.25)
    return s


def mover_glow():
    s = Shape()
    for side in (-1, 1):
        for y in (3.4, 5.4):
            s += tile([(-2.0, side * (y - 0.9)), (0, side * y), (2.0, side * (y - 0.9)), (2.0, side * (y - 0.35)), (0, side * (y + 0.55)), (-2.0, side * (y - 0.35))], 0.03, 0.12, "#ffffff", 0)
        s += box((0.2, 10.4, 0.3), "#ffffff", 0).at(side * 6.98, 0, -0.95)
        s += box((9.0, 0.2, 0.3), "#ffffff", 0).at(0, side * 7.98, -0.95)
    return s


def pillar(broken=False, seed=41):
    rng = random.Random(seed)
    s = prism(ngon(8, 2.35, TAU / 16), -0.2, 1.0, S5, 0.24, 1.28)
    s += prism(ngon(8, 2.12, TAU / 16), 1.0, 1.4, BRASS, 0.12, 1.15)
    rows = 3 if broken else 4
    z = 1.4
    for i in range(rows):
        h = 2.45 if i < rows - 1 or not broken else 2.0
        s += prism(ngon(8, 1.86 - 0.05 * i, TAU / 16), z + 0.03, z + h - 0.03, tone(rng, S3 if i % 2 else mix(S3, S2, 0.5), 0.04), 0.17, 1.2)
        z += h
    if broken:
        pts = [(1.72 * math.cos(a), 1.72 * math.sin(a), z) for a in np.arange(8) * TAU / 8 + TAU / 16] + [(1.2, 0.8, z + 2.2), (0.2, 1.3, z + 2.9), (-0.9, 0.4, z + 1.2), (0.6, -0.9, z + 1.0)]
        s += hull(pts, S3, 0.15, 1.25)
        s += boulder(rng, 0.95).paint(slate_paint(S2, S4, 3)).at(-0.6, -0.4, z + 3.3) + boulder(rng, 0.5).paint(slate_paint(S2, S4, 4)).at(1.0, 0.3, z + 4.2)
    else:
        s += prism(ngon(8, 1.95, TAU / 16), z, z + 0.45, BRASS, 0.12, 1.15)
        s += prism(ngon(8, 1.9, TAU / 16), z + 0.45, 13.0, S4, 0.22, 1.28, top=1.2)
    return s


def pillar_glow(broken=False):
    out = []
    for k in range(4):
        for x0, y0, x1, y1 in GLYPHS[(k * 2 + (1 if broken else 0)) % 8]:
            bar = strip(x0 * 0.42, y0 * 0.8, x1 * 0.42, y1 * 0.8, 0.17, 0.05, 0.2, "#ffffff", 0)
            out.append(Shape(np.stack([bar.V[:, 2] + 1.78, bar.V[:, 0], bar.V[:, 1]], 1), bar.F, bar.C, bar.K).at(0, 0, 5.1).turned("Z", 90 * k + 0))
    if not broken:
        out.append(gem(0.75, 2.3, 6, "#ffffff", 0.45, 0.0).at(0, 0, 13.3))
    return join(out)


# Far away ------------------------------------------------------------------------------------------------------------------
def islet(r, depth, seed, trees=0, ruin=False, moss=MOSS, edge=0.0, level=False):
    """A small floating rock with a green cap. Larger, on the horizon; level: one to stand on, trees along the rim."""
    rise = 0.15 if level else 1.0
    rng = random.Random(seed)
    rock = cliff(r, depth, seed, ((0.55, 5, 0.50, 0.45, 0.8), (0.0, 1, 0.62, 1.0, 1.0)), -0.3, edge=edge)
    n = 16
    pts = [(r * (1 + 0.07 * math.sin(3 * a + seed)) * math.cos(a), r * (1 + 0.07 * math.sin(3 * a + seed)) * math.sin(a)) for a in np.arange(n) * TAU / n]
    V, F, C = [], [], []
    light, main, dark = (rgb(c) for c in moss)
    rings = []
    for s, z in ((0.55, 0.10 * r * rise), (0.9, 0.03 * r * rise), (1.04, -0.05 * r), (1.0, None)):
        rings.append(len(V))
        V += [(x * s, y * s, -r * rng.uniform(0.12, 0.36) if z is None else z) for x, y in pts]
    V.append((0, 0, 0.13 * r * rise))
    for i in range(n):
        F.append((rings[0] + i, rings[0] + (i + 1) % n, len(V) - 1)); C.append(main)
    for a, b, c in zip(rings, rings[1:], (main * 1.04, light, main * 0.8)):
        for i in range(n):
            j = (i + 1) % n
            F.append((a + i, b + i, b + j, a + j)); C.append(c)
    s = rock + Shape(V, F, np.clip(C, 0, 1), 40)
    for k in range(trees):
        a, q = rng.uniform(0, TAU), r * (rng.uniform(0.78, 0.86) if level else rng.uniform(0.15, 0.62))
        h = r * rng.uniform(0.55, 1.0)
        s += pine(h, h * 0.30, seed=k, tiers=3).at(q * math.cos(a), q * math.sin(a), 0.07 * r * rise)
    if ruin:
        for side in (-1, 1):
            s += box((r * 0.16, r * 0.16, r * 0.8), S3, r * 0.02, 1.25).at(0, side * r * 0.32, r * 0.45)
        s += box((r * 0.2, r * 0.95, r * 0.14), S4, r * 0.02, 1.25).at(0, 0, r * 0.9)
    return s


def citadel(seed=77):
    """The landmark on the horizon: a slate citadel with brass roofs in front of a broken ring. About 260 studs tall."""
    rng = random.Random(seed)
    out = [cliff(105, 150, seed, ((0.80, 11, 0.34, 0.30, 0.55), (0.42, 7, 0.40, 0.6, 0.85), (0.0, 1, 0.42, 1.0, 1.0)), -2, edge=0.0)]
    out.append(meadow(100, seed, n=40, drop=(8, 26)))
    def spire(x, y, r, h, roof, n=8):
        s = lathe([(r, -4, S5), (r, h * 0.08, S4), (r * 0.86, h * 0.10, S3), (r * 0.79, h * 0.6, BRASS), (r * 0.78, h * 0.65, S3), (r * 0.72, h * 0.96, S2), (r * 0.94, h, S4), (r * 0.94, h * 1.03, S4), (0, h * 1.03)], n, S3, 0.2, 20)
        s += lathe([(r * 1.02, h * 1.03, BRASS), (r * 0.42, h * 1.03 + roof * 0.45, BRASS), (0, h * 1.03 + roof)], n, BRASS, 0.2, 20)
        return s.at(x, y, 0)
    out += [spire(0, 0, 24, 130, 62), spire(-20, -38, 15, 84, 40), spire(-14, 40, 16, 98, 44), spire(-46, 10, 11, 52, 28), spire(14, -66, 11, 50, 26), spire(20, 68, 10, 44, 26), spire(-52, -34, 9, 36, 22)]
    out.append(prism(ngon(8, 58, 0.2), -4, 16, S4, 3, 1.2) + prism(ngon(8, 44, 0.2), 16, 34, S3, 3, 1.2, top=0.9))
    # the ring behind, with a gap
    R, w = 128, 11
    segs = [k for k in range(24) if k not in (4, 5, 9)]
    for k in segs:
        a0, a1 = TAU * k / 24 + 0.012, TAU * (k + 1) / 24 - 0.012
        q = R + (6 if k in (3, 6, 10, 8) else 0)
        poly = [((q - w) * math.cos(a), (q - w) * math.sin(a)) for a in (a1, a0)] + [((q + w) * math.cos(a), (q + w) * math.sin(a)) for a in (a0, a1)]
        b = prism(poly, -7, 7, S2 if k % 2 else S3, 0)
        out.append(Shape(b.V[:, [2, 0, 1]], b.F, b.C, b.K).at(38, 0, 96))
        if k % 3 == 0:
            m = (a0 + a1) / 2
            out.append(box((17, 9, 9), BRASS, 1.6, 1.1).at(38, q * math.cos(m), 96 + q * math.sin(m)))
    return join(out)


def cloud(seed, big=4, small=13):
    """A heap of soft balls on a flat base, about 1 unit in radius: a few large ones, many small lumps on top of them"""
    rng = random.Random(seed)
    flat_at = -0.13
    balls = [(0, 0, 0.0, 0.40, 0.62)]  # x, y, z, radius, height share
    for k in range(big):
        a = TAU * k / big + rng.uniform(-0.35, 0.35)
        d, r = rng.uniform(0.40, 0.68), rng.uniform(0.20, 0.34)
        balls.append((d * math.cos(a), d * math.sin(a) * 0.75, rng.uniform(-0.10, 0.0), r, 0.66))
    heap = list(balls)
    for k in range(small):  # lumps sit on the upper side of a large ball
        x, y, z, r, h = heap[k % len(heap)]
        a, up = rng.uniform(0, TAU), rng.uniform(0.15, 0.95)
        out = math.sqrt(1 - up * up)
        balls.append((x + r * out * math.cos(a), y + r * out * math.sin(a), z + r * h * up * 0.95, r * rng.uniform(0.24, 0.52), 0.85))
    out = []
    for i, (x, y, z, r, h) in enumerate(balls):
        s = blob("#ffffff", 2 if r > 0.115 else 1).turned("Z", rng.uniform(0, 72)).scaled(r, r, r * h).at(x, y, z)
        s.V[:, 2] = np.maximum(s.V[:, 2], flat_at)
        keep = []
        for f in s.F:
            p = s.V[list(f)]
            hidden = any(j != i and all(((q[0] - a) / c) ** 2 + ((q[1] - b) / c) ** 2 + ((q[2] - e) / (c * g)) ** 2 < 0.97 for q in p) for j, (a, b, e, c, g) in enumerate(balls))
            keep.append(not hidden and p[:, 2].max() > flat_at + 1e-4)  # nobody sees the base from below
        k = np.array(keep)
        out.append(Shape(s.V, [f for f, q in zip(s.F, k) if q], s.C[k], s.K[k]))
    s = join(out)
    top, low = rgb("#fff3e8"), rgb("#aea3cf")
    return s, (lambda P, N: low + (top - low) * np.clip((P[:, 2:3] - flat_at) / 0.34 * 0.62 + N[:, 2:3] * 0.38, 0, 1))


def horizon(seed, r=300):
    """A huge island so far away that only its outline is left: table mountains on a broad plate, a ragged underside.
    Blunt shapes only, because sharp ones look like stars at that distance."""
    rng = random.Random(seed)

    def ring(x, w, z, k=9, deep=0.4, rough=0.08):
        return [(x + w * math.cos(a) * rng.uniform(1 - rough, 1 + rough), w * deep * math.sin(a), z + rng.uniform(-0.02, 0.02) * r) for a in np.arange(k) * TAU / k]

    s = hull(ring(0, r, 0) + ring(0, r * 0.93, -r * 0.10) + ring(rng.uniform(-0.05, 0.05) * r, r * 0.66, -r * 0.20), "#ffffff", 0)
    for x, w, deep in ((-0.50, 0.30, 0.34), (-0.08, 0.40, 0.56), (0.42, 0.30, 0.40)):  # the rock it hangs on
        x, w, deep = (x + rng.uniform(-0.06, 0.06)) * r, w * r, deep * r * rng.uniform(0.85, 1.15)
        s += hull(ring(x, w, -r * 0.12, 7) + ring(x, w * 0.62, -r * 0.12 - deep * 0.55, 7) + ring(x + rng.uniform(-0.1, 0.1) * w, w * 0.20, -r * 0.12 - deep, 5), "#ffffff", 0)
    main = rng.choice((-1, 1))
    for x, w, high in ((0.28 * main, 0.34, 0.34), (0.10 * main, 0.17, 0.52), (-0.42 * main, 0.26, 0.17), (0.66 * main, 0.17, 0.13)):  # steps up to one summit
        x, w, high = x * r, w * r, high * r * rng.uniform(0.9, 1.1)
        s += hull(ring(x, w, -0.02 * r, 7) + ring(x, w * 0.80, high * 0.55, 7) + ring(x + rng.uniform(-0.1, 0.1) * w, w * 0.46, high, 6), "#ffffff", 0)
    low, high = rgb("#aaa0c8"), rgb("#7f86b8")  # dissolves downwards
    return s.paint(lambda m, n, c: (low + (high - low) * np.clip((m[:, 2:3] + r * 0.5) / (r * 0.8), 0, 1)) * (0.95 + 0.07 * n[:, 2:3]))


def bush(rng, r, colours):
    """A round shrub from a few chunky balls"""
    out = []
    for k in range(3):
        a, q = TAU * k / 3 + rng.uniform(-0.4, 0.4), r * rng.uniform(0.55, 0.85)
        b = blob("#ffffff", 1, 20).scaled(q, q, q * 0.85).turned("Z", rng.uniform(0, 90)).at(math.cos(a) * r * 0.5, math.sin(a) * r * 0.5, q * 0.45)
        c0, c1 = rgb(colours[2]), rgb(colours[0])
        out.append(b.paint(lambda m, n, c: c0 + (c1 - c0) * np.clip(0.5 + 0.5 * n[:, 2:3] + rng.uniform(-0.08, 0.08), 0, 1)))
    return join(out)


def soft_cloud(P, N):
    return N * 0.65 + unit(P + np.array([0, 0, 0.35])) * 0.35
