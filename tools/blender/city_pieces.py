"""The pieces of Blackwater. city_plan.py says where they go; each function here makes one shape for the arguments given there.

Axes are Blender's (z up, 1 unit = 1 stud). Whatever has a front looks to -y, which is +z in the game. A piece's colour is multiplied by
that of its place, so most of them are painted in greys. None has a body: people stand on the plain parts of the plan, and everything
here either lies flat against those or is too thin to matter. Shapes are made of flat boxes, because hundreds of them are drawn at once.
"""
import math, random, zlib
import bpy
import numpy as np
from mathutils import Matrix, Vector
from kit import *

W, L2, M, D, K = "#ffffff", "#d0d0d0", "#a8a8a8", "#707070", "#2e3236"  # white, light, middle, dark, nearly black
PANE = "#20262c"
FLOOR = 12
BOX = {"B": (0, 2, 3, 1), "T": (4, 5, 7, 6), "F": (0, 1, 5, 4), "K": (2, 6, 7, 3), "L": (0, 4, 6, 2), "R": (1, 3, 7, 5)}


def bx(x, y, z, sx, sy, sz, c=W, skip=""):
    """A box round (x, y) standing on z. skip: faces nobody sees: Bottom Top Front bacK Left Right"""
    V = [(x + a * sx / 2, y + b * sy / 2, z + (sz if up else 0)) for up in (0, 1) for b in (-1, 1) for a in (-1, 1)]
    return Shape(V, [f for k, f in BOX.items() if k not in skip], c, 1)


def quad(x0, z0, x1, z1, y, c=W):
    """An upright face looking to -y"""
    return Shape([(x0, y, z0), (x1, y, z0), (x1, y, z1), (x0, y, z1)], [(0, 1, 2, 3)], c, 1)


def beam(a, b, t=0.3, c=W, n=4):
    """A straight bar with n sides"""
    return tube([a, b], t * 0.7, n, c, cap=False, smooth=1 if n < 6 else 60)


def seed(*what):
    return random.Random(zlib.crc32(repr(what).encode()))


# Facades ------------------------------------------------------------------------------------------------------------------
# wide, tall: the opening; foot: from the floor to the sill
WINDOWS = {
    "brick": dict(bay=5.4, wide=2.7, tall=5.4, foot=3.2), "gothic": dict(bay=5.0, wide=2.2, tall=7.0, foot=2.6), "concrete": dict(bay=7.0, wide=5.2, tall=4.6, foot=3.6),
    "factory": dict(bay=9.0, wide=6.2, tall=7.0, foot=2.8), "warehouse": dict(bay=10.0, wide=5.0, tall=2.6, foot=7.4),
}


def grid(style, width, floors):
    """The middle of every window: (bay, floor, x, z of the sill)"""
    w = WINDOWS[style]
    n = max(1, int((width - 2) // w["bay"]))
    step = (width - 2) / n
    return [(i, k, -width / 2 + 1 + (i + 0.5) * step, k * FLOOR + w["foot"]) for k in range(floors) for i in range(n)], n, step


def pointed(x, z, wide, tall, y, c):
    """A lancet: straight sides and a pointed head, as a flat face"""
    s, h = wide / 2, tall - wide * 0.9
    return Shape([(x - s, y, z), (x + s, y, z), (x + s, y, z + h), (x + s * 0.62, y, z + h + wide * 0.55), (x, y, z + tall), (x - s * 0.62, y, z + h + wide * 0.55), (x - s, y, z + h)], [tuple(range(7))], c, 1)


def facade(style, width, floors):
    w, rng = WINDOWS[style], seed(style, width, floors)
    spots, n, step = grid(style, width, floors)
    high, out = floors * FLOOR, []
    s, t = w["wide"], w["tall"]
    for i, k, x, z in spots:
        shade = rng.choice((W, W, L2))
        if k == 0 and style in ("brick", "gothic") and i == n // 2:  # the door
            out += [quad(x - 1.7, 0, x + 1.7, 8, -0.1, "#3a2c26"), bx(x - 2, -0.35, 0, 0.6, 0.7, 8.4, W, "BK"), bx(x + 2, -0.35, 0, 0.6, 0.7, 8.4, W, "BK"), bx(x, -0.7, 8.4, 5.4, 1.4, 0.7, W, "K"),
                    quad(x - 1.4, 6.4, x + 1.4, 7.7, -0.14, PANE), bx(x, -0.7, 0, 5, 1.4, 0.5, L2, "BK")]
            continue
        if k == 0 and style in ("warehouse", "factory") and i % 2 == 0:  # a gate one could drive through
            out += [quad(x - 3.6, 0, x + 3.6, 9.2, -0.1, "#4c5054"), bx(x, -0.3, 9.2, 8.4, 0.6, 0.7, L2, "K")]
            out += [bx(x, -0.16, 1.4 + 1.5 * j, 7.2, 0.12, 0.2, "#36393c", "BKLR") for j in range(5)]
            continue
        if k == 0 and style == "brick" and floors > 2 and (i + n) % 2 == 0:  # a boarded shop window
            out += [quad(x - 2.2, 1.6, x + 2.2, 7.4, -0.1, "#4a4038"), bx(x, -0.3, 7.4, 5, 0.6, 0.9, W, "K")]
            out += [bx(x, -0.18, 2.1 + 1.35 * j, 4.4, 0.16, 0.9, rng.choice(("#6a5a4a", "#5a4c40", "#746455")), "BKLR") for j in range(4)]
            continue
        if style == "gothic":
            out += [pointed(x, z, s, t, -0.08, PANE), bx(x, -0.4, z - 0.6, s + 1.2, 0.8, 0.6, shade, "K"), bx(x - s / 2 - 0.25, -0.25, z, 0.5, 0.5, t - 1.6, W, "BK"), bx(x + s / 2 + 0.25, -0.25, z, 0.5, 0.5, t - 1.6, W, "BK"),
                    bx(x, -0.14, z, 0.22, 0.2, t - 0.4, D, "BTK")]
            for q in (-1, 1):
                out.append(beam((x + q * (s / 2 + 0.3), -0.25, z + t - 1.8), (x, -0.25, z + t + 0.35), 0.38, W))
        elif style == "brick":
            out += [quad(x - s / 2, z, x + s / 2, z + t, -0.08, PANE), bx(x, -0.45, z - 0.5, s + 1, 0.9, 0.5, shade, "K"), bx(x, -0.25, z + t, s + 0.9, 0.5, 0.8, shade, "K"), bx(x, -0.16, z + t / 2 - 0.12, s, 0.2, 0.24, D, "KLR"),
                    bx(x, -0.14, z, 0.2, 0.18, t, D, "BTK")]
            if k and rng.random() < 0.09:  # somebody's cooler
                out += [bx(x, -1.0, z, 2.2, 1.8, 1.7, "#8c9296", "K"), quad(x - 0.8, z + 0.3, x + 0.8, z + 1.4, -1.92, "#4a4e52")]
            elif rng.random() < 0.08:
                out += [bx(x, -0.2, z + 0.5 + 1.7 * j, s + 0.5, 0.2, 1.0, "#6a5a4a", "BK") for j in range(3)]
        elif style == "concrete":
            out += [quad(x - s / 2, z, x + s / 2, z + t, -0.08, PANE), bx(x, -0.35, z - 0.5, step, 0.7, 0.5, W, "KLR"), bx(x - s / 6, -0.12, z, 0.2, 0.16, t, D, "BTK"), bx(x + s / 6, -0.12, z, 0.2, 0.16, t, D, "BTK")]
        elif style == "factory":
            out += [quad(x - s / 2, z, x + s / 2, z + t, -0.08, PANE), bx(x, -0.4, z - 0.5, s + 1, 0.8, 0.5, L2, "K"), bx(x, -0.25, z + t, s + 1, 0.5, 0.9, L2, "K")]
            out += [bx(x + s * q, -0.12, z, 0.16, 0.14, t, D, "BTK") for q in (-0.25, 0, 0.25)] + [bx(x, -0.12, z + t * q, s, 0.14, 0.16, D, "KLR") for q in (0.33, 0.66)]
        else:
            out += [quad(x - s / 2, z, x + s / 2, z + t, -0.08, PANE), bx(x, -0.25, z + t, s + 0.6, 0.5, 0.4, L2, "K"), bx(x, -0.25, z - 0.3, s + 0.6, 0.5, 0.3, L2, "K"), bx(x, -0.12, z, 0.16, 0.14, t, D, "BTK")]
    # what runs along the whole wall. Nothing rises above the roof: a hook thrown at the edge must reach the wall
    out.append(bx(0, -0.3, 0, width, 0.6, 1.3, L2, "BK"))
    if style in ("brick", "gothic"):
        out += [bx(0, -0.7, high - 0.9, width + 0.6, 1.4, 0.9, W, "K"), bx(0, -0.4, high - 1.7, width, 0.8, 0.8, L2, "KT"), bx(0, -0.25, FLOOR - 0.6, width, 0.5, 0.6, L2, "KLR")]
        m = int(width / 2.6)
        out += [bx(-width / 2 + (j + 0.5) * width / m, -0.55, high - 2.6, 0.55, 0.9, 0.9, W, "KT") for j in range(m)]
    else:
        out.append(bx(0, -0.35, high - 0.9, width + 0.3, 0.7, 0.9, W, "K"))
        out += [bx(0, -0.18, k * FLOOR - 0.35, width, 0.36, 0.7, L2, "KLR") for k in range(1, floors)] if style != "warehouse" else []
    if style in ("gothic", "factory"):
        out += [bx(-width / 2 + j * step + 1, -0.45, 0, 1.1, 0.9, high - 1.7, W, "BKT") for j in range(n + 1)]
    if style == "warehouse":
        m = int(width / 2)
        out += [bx(-width / 2 + (j + 0.5) * width / m, -0.08, 1.3, 0.5, 0.16, high - 2.2, "#c4c4c4", "BKT") for j in range(m)]
    x = width / 2 - 0.7  # a rain pipe
    out.append(tube([(x, -0.9 if style == "gothic" else -0.5, 0.4), (x, -0.9 if style == "gothic" else -0.5, high - 1.6)], 0.28, 5, D, cap=False))
    return join(out)


def lit(style, width, floors):
    """The panes behind which there is light"""
    w, rng = WINDOWS[style], seed("lit", style, width, floors)
    spots, n, _ = grid(style, width, floors)
    s, t, out = w["wide"], w["tall"], []
    for i, k, x, z in spots:
        if k == 0 and (style == "brick" or i == n // 2 or style in ("warehouse", "factory")) or rng.random() > 0.2:
            continue
        c = rng.choice(("#ffffff", "#e8c8a0", "#c09878", "#fff0d0"))
        if style == "gothic":
            out.append(pointed(x, z, s, t, -0.1, c))
        elif rng.random() < 0.4:
            out.append(quad(x - s / 2, z, x + s / 2, z + t * 0.48, -0.1, c))
        else:
            out.append(quad(x - s / 2, z, x + s / 2, z + t, -0.1, c))
    if not out:
        i, k, x, z = spots[-1]
        out.append(quad(x - s / 2, z, x + s / 2, z + t * 0.45, -0.1))
    return join(out)


def rail(length, high=3.2):
    n = max(2, round(length / 5))
    out = [bx(0, 0, high - 0.15, length, 0.16, 0.16, W), bx(0, 0, high * 0.5, length, 0.1, 0.1, M, "LR")]
    return join(out + [bx(-length / 2 + 0.1 + (length - 0.2) * k / n, 0, 0, 0.16, 0.16, high, W, "BT") for k in range(n + 1)])


def escape(flip, last):
    """One storey of a fire escape: rails round the landing, brackets, and the ladder down to the landing below"""
    q = -1 if flip else 1
    out = [rail(13).at(0, -4.3), rail(4.2).turned("Z", 90).at(-6.4, -2.2), rail(4.2).turned("Z", 90).at(6.4, -2.2)]
    out += [beam((x, 0, -3.6), (x, -4.2, -0.5), 0.2, L2) for x in (-5, 5)]
    if last:  # the lowest one: a ladder that ends out of reach
        out += [bx(q * 5 + d, -4.6, -6, 0.16, 0.16, 6, W, "BT") for d in (-0.7, 0.7)] + [bx(q * 5, -4.6, -5.6 + 1.1 * k, 1.4, 0.12, 0.12, L2, "LR") for k in range(5)]
    else:
        a, b = (q * 4.6, -11.9), (-q * 4.2, -0.4)
        for y in (-1.4, -3.2):
            out.append(beam((a[0], y, a[1]), (b[0], y, b[1]), 0.22, W))
        out += [bx(a[0] + (b[0] - a[0]) * t, -2.3, a[1] + (b[1] - a[1]) * t, 1.1, 1.8, 0.12, L2, "BLR") for t in (k / 9 for k in range(1, 9))]
    return join(out)


def catwalk(length, width):
    out = [rail(length, 3).at(0, q * (width / 2 - 0.1)) for q in (-1, 1)]
    n = max(2, round(length / 7))
    for q in (-1, 1):
        y = q * (width / 2 - 0.3)
        out.append(bx(0, y, -2.6, length, 0.3, 0.3, L2, "LR"))
        for k in range(n):
            a, b = -length / 2 + length * k / n, -length / 2 + length * (k + 1) / n
            out.append(beam((a, y, -0.8 if k % 2 else -2.5), (b, y, -2.5 if k % 2 else -0.8), 0.2, L2))
    return join(out)


# Cables, lanterns, lamps ----------------------------------------------------------------------------------------------------
def cable(length, sag):
    n = max(4, min(10, round(length / 7)))
    return tube([(length * (t - 0.5), 0, -4 * t * (1 - t) * sag * length) for t in (k / n for k in range(n + 1))], 0.13, 3, W, cap=False)


def rod():
    return tube([(-0.5, 0, 0), (0.5, 0, 0)], 0.12, 4, W, cap=False)


def lantern():
    """An iron cage round the light the hook looks for"""
    out = [lathe([(1.7, 1.5, W), (0.5, 2.4, L2), (0.2, 2.5)], 6), lathe([(0.6, -2.3, W), (1.6, -1.9, W), (1.6, -1.6)], 6)]
    return join(out + [bx(1.55 * math.cos(a), 1.55 * math.sin(a), -1.7, 0.2, 0.2, 3.3, W, "BT") for a in (TAU * k / 6 for k in range(6))])


def bracket(reach):
    """An arm from a wall behind it (+y) out to a lantern"""
    return join([bx(0, reach / 2, -0.4, 0.4, reach, 0.4, W), beam((0, reach, -3.6), (0, reach * 0.35, -0.5), 0.3, W), bx(0, 0, -1.4, 0.16, 0.16, 1.2, W, "BT"), bx(0, reach - 0.2, -4, 0.9, 0.4, 4.4, L2)])


def mast_arm():
    return join([bx(2, 0, -0.5, 4.6, 0.4, 0.4, W), beam((0, 0, -3), (3, 0, -0.4), 0.25, W), bx(4, 0, -1.3, 0.14, 0.14, 1.0, W, "BT"), bx(0, 0, -0.1, 1, 1, 0.5, W)])


def street_lamp():
    out = [lathe([(1.2, 0, W), (0.9, 1.1, W), (0.55, 1.8, L2), (0.5, 2.0)], 8), lathe([(0.8, 14.6, W), (0.5, 15.4, W), (0, 15.9)], 6)]
    arm = smooth_path([(0, 0, 13.4), (0, -0.7, 15.6), (0, -2.6, 16.6), (0, -4.2, 15.9)], 3)
    return join(out + [tube(arm, 0.2, 4, W), lathe([(1.25, 15.3, W), (0.8, 16.0, W), (0.2, 16.4)], 8).at(0, -4.2)])


def bulb():
    return lathe([(0, -0.55), (0.6, -0.2), (0.85, 0.3), (0, 0.32)], 8)


def beacon():
    return blob(W, 1, 60).scaled(0.7)


# The clock tower ------------------------------------------------------------------------------------------------------------------
def pinnacle(wide, high):
    r = wide * 0.72
    out = [lathe([(r, 0, W), (r * 0.94, high * 0.07, L2), (r * 0.72, high * 0.09, W), (r * 0.12, high * 0.92, L2), (r * 0.22, high * 0.94, W), (0, high)], 4, phase=TAU / 8, smooth=1)]
    if wide > 4:  # crockets up the edges
        for k in range(1, 6):
            t = k / 6.5
            d = r * (0.74 - 0.6 * t)
            out += [bx(d * math.cos(a), d * math.sin(a), high * (0.09 + 0.83 * t), wide * 0.09, wide * 0.09, wide * 0.13, W, "B") for a in (TAU * (j + 0.5) / 4 for j in range(4))]
    return join(out)


def buttress():
    return join([bx(0, -6.6, 0, 3, 3.4, 13, W, "BK"), bx(0, -6.1, 13, 2.4, 2.4, 12, L2, "BK"), pinnacle(2.6, 8).at(0, -6.1, 25), bx(0, -6.6, 12.4, 3.6, 4, 0.8, W, "K"), bx(0, -6.7, 0, 3.8, 4.2, 1.6, L2, "BK")])


def tower_arch():
    """The vault between two legs, hanging from the first gallery"""
    out, n = [], 10
    foot = lambda x: -2.4 - (20.8 - math.sqrt(max(0, 576 - (abs(x) + 12) ** 2))) * 0.62
    xs = [-12 + 24 * k / n for k in range(n + 1)]
    for a, b in zip(xs, xs[1:]):
        for y, back in ((-0.9, False), (0.9, True)):
            f = [(a, y, foot(a)), (b, y, foot(b)), (b, y, 0), (a, y, 0)]
            out.append(Shape(f, [(3, 2, 1, 0) if back else (0, 1, 2, 3)], L2, 1))
        out.append(Shape([(a, 0.9, foot(a)), (b, 0.9, foot(b)), (b, -0.9, foot(b)), (a, -0.9, foot(a))], [(0, 1, 2, 3)], D, 1))
        out.append(beam((a, -1.1, foot(a) + 0.3), (b, -1.1, foot(b) + 0.3), 0.55, W))
    return join(out + [bx(0, -1.1, -1, 24, 0.6, 1, W, "K"), bx(0, -1.3, -3.6, 1.4, 0.9, 2.8, W, "K")])


LANCETS = (-9.5, 0, 9.5)


def tower_wall():
    """53 studs of wall between the two galleries, 36 wide"""
    out = []
    for x in LANCETS:
        out += [pointed(x, 9, 5, 33, -0.1, PANE), bx(x, -0.6, 7.8, 7, 1.2, 1.2, W, "K"), bx(x, -0.2, 9, 0.35, 0.3, 32, D, "BTK")]
        out += [bx(x, -0.2, 9 + 5.6 * k, 5, 0.3, 0.3, D, "KLR") for k in range(1, 6)]
        out += [bx(x + q * 2.8, -0.4, 9, 0.7, 0.8, 28.6, W, "BK") for q in (-1, 1)]
        out += [beam((x + q * 2.9, -0.5, 37.3), (x, -0.5, 42.8), 0.6, W) for q in (-1, 1)]
        out += [bx(x, -0.35, 46, 5.4, 0.7, 0.6, L2, "K")]
    out += [bx(x, -0.7, 0, 1.6, 1.4, 50, W, "BK") for x in (-17.2, -4.75, 4.75, 17.2)]
    out += [bx(0, -0.4, 0, 36, 0.8, 3, L2, "BK"), bx(0, -0.7, 47, 36, 1.4, 1.2, W, "K"), bx(0, -1.4, 50.4, 37, 2.8, 2.6, L2, "KT")]
    return join(out + [bx(-16.5 + 3 * k, -2.2, 48.2, 1, 3, 2.4, W, "KT") for k in range(12)])


def tower_lit():
    rng, out = seed("tower"), []
    for x in LANCETS:
        for k in range(6):
            for q in (-1, 1):
                if rng.random() < 0.45:
                    out.append(quad(x + q * 1.25 - 0.95, 9.4 + 5.6 * k, x + q * 1.25 + 0.95, 14.2 + 5.6 * k if k < 5 else 38.6, -0.13, rng.choice((W, "#d8b890", "#b89070"))))
    return join(out)


def ring(r0, r1, n, y, c):
    V = [(r * math.cos(TAU * k / n), y, r * math.sin(TAU * k / n)) for r in (r0, r1) for k in range(n)]
    return Shape(V, [(k, n + k, n + (k + 1) % n, (k + 1) % n) for k in range(n)], c, 1)


def clock():
    out = [ring(11.3, 13, 32, -0.9, L2), ring(8.2, 8.5, 32, -0.35, K)]
    for r, inner in ((13, False), (11.3, True)):  # the rim has a depth
        c = [(r * math.cos(TAU * k / 32), r * math.sin(TAU * k / 32)) for k in range(32)]
        for (a, b), (e, f) in zip(c, c[1:] + c[:1]):
            s = Shape([(a, 0, b), (e, 0, f), (e, -0.9, f), (a, -0.9, b)], [(0, 1, 2, 3)], M, 40)
            if inner:
                s.F = [s.F[0][::-1]]
            out.append(s)
    for k in range(12):
        out.append(bx(0, -0.35, 8.7, 0.9 if k % 3 else 1.6, 0.2, 2.1, K, "K").turned("Y", 30 * k))
    for angle, long, wide in ((-8, 9.8, 0.7), (-34, 6.6, 1.1)):  # some minutes to twelve
        out.append(Shape([(-wide * 0.6, -0.5, -1.8), (wide * 0.6, -0.5, -1.8), (wide, -0.5, long * 0.6), (0, -0.5, long), (-wide, -0.5, long * 0.6)], [(0, 1, 2, 3, 4)], K, 1).turned("Y", angle))
    return join(out + [ring(0.01, 1.2, 12, -0.6, K), bx(0, -0.6, -14.4, 30, 1.2, 1, W, "K"), bx(0, -0.6, 13.2, 30, 1.2, 0.9, W, "K")])


def clock_glow():
    return Shape([(11.4 * math.cos(TAU * k / 32), -0.2, 11.4 * math.sin(TAU * k / 32)) for k in range(32)], [tuple(range(32))], W, 1)


def rose():
    out = [ring(4.7, 5.6, 20, -0.5, W), ring(1.2, 1.7, 10, -0.4, W)]
    return join(out + [bx(0, -0.35, 1.5, 0.35, 0.3, 3.4, W, "KBT").turned("Y", 45 * k) for k in range(8)])


def rose_glow():
    return Shape([(4.8 * math.cos(TAU * k / 20), -0.15, 4.8 * math.sin(TAU * k / 20)) for k in range(20)], [tuple(range(20))], W, 1)


def statue():
    """A winged watcher, crouching on the edge"""
    out = [bx(0, 0, 0, 1.9, 1.9, 1, L2), hull([(-0.7, -0.6, 1), (0.7, -0.6, 1), (-0.7, 0.8, 1), (0.7, 0.8, 1), (-0.8, -0.7, 2.2), (0.8, -0.7, 2.2), (0, 0.5, 2.8)], W), blob(W, 1, 40).scaled(0.42, 0.5, 0.45).at(0, -1.0, 2.9)]
    for q in (-1, 1):
        s = Shape([(q * 0.4, 0.5, 2.4), (q * 1.9, 1.1, 3.9), (q * 2.2, 1.2, 2.6), (q * 1.4, 0.9, 1.5)], [(0, 1, 2, 3)], L2, 1)
        out += [s, Shape(s.V, [(3, 2, 1, 0)], L2, 1), beam((q * 0.55, -0.7, 1.6), (q * 0.6, -1.0, 0.9), 0.35, W)]
    return join(out)


# Roofs and machines ---------------------------------------------------------------------------------------------------------------
def ac():
    return join([bx(0, 0, 0, 5.2, 5.2, 0.4, D, "B"), quad(-2, 0.6, 2, 2.8, -2.53, K), quad(-2, 0.6, 2, 2.8, -2.53, K).turned("Z", 180), lathe([(1.7, 3.4, L2), (1.7, 3.9, D), (1.4, 3.9, K), (0, 3.6)], 10), bx(3.4, 1, 0.2, 1.8, 0.7, 0.7, M)])


def chimney_pots():
    return join([bx(0, 0, -0.7, 4, 4, 0.7, W)] + [lathe([(0.55, 0, W), (0.45, 1.5, L2), (0.6, 1.6, W), (0.4, 1.6, K), (0, 1.2)], 7).at(x, y) for x, y in ((-0.8, 0.7), (0.8, 0.7), (0, -0.8))])


def water_tower(high, r):
    out = [lathe([(r + 1, high + 13.6, W), (r * 0.45, high + 17.5, L2), (0, high + 19.5)], 12, smooth=1)]
    out += [lathe([(r + 0.1, high + z, D), (r + 0.1, high + z + 0.35)], 12) for z in (2.4, 6, 9.8)]
    a = r * 0.66
    for i in range(4):
        for up in (0, 1):
            out.append(beam((-a, -a, 0.3 if up else high - 0.3), (a, -a, high - 0.3 if up else 0.3), 0.18, L2).turned("Z", 90 * i))
    out += [bx(r + 0.6, d, 0, 0.14, 0.14, high + 12, L2, "BT") for d in (-0.6, 0.6)] + [bx(r + 0.6, 0, 0.8 + 1.6 * k, 0.1, 1.2, 0.1, L2, "LR") for k in range(int((high + 11) / 1.6))]
    return join(out + [tube([(0, 0, 0), (0, 0, high)], 0.5, 6, M, cap=False)])


def stack_rings(high, r):
    out = [lathe([(r + 0.15, z, W), (r + 0.15, z + 0.6)], 14) for z in range(8, high - 6, 10)]
    out += [lathe([(r + 0.2, high - 4, W), (r + 0.8, high - 2.6, W), (r + 0.8, high + 0.3, W), (r - 0.6, high + 0.3, K), (0, high + 0.1)], 14)]
    out += [bx(0, -r - 0.4 + 0, 2, 0.14, 0.14, high - 4, L2, "BT").at(d) for d in (-0.5, 0.5)]
    return join(out + [bx(0, -r - 0.4, 3 + 2 * k, 1, 0.1, 0.1, L2, "LR") for k in range(int((high - 6) / 2))])


def tank(high, r):
    out = [lathe([(r + 0.12, z, W), (r + 0.12, z + 0.5)], 20) for z in np.linspace(high * 0.2, high * 0.86, 3)] + [lathe([(r + 0.5, high - 0.7, W), (r + 0.5, high - 0.05, W), (r - 0.4, high - 0.05)], 20)]
    out += [bx(d, -r - 0.5, 0, 0.16, 0.16, high, L2, "BT") for d in (-0.7, 0.7)] + [bx(0, -r - 0.5, 1 + 1.7 * k, 1.4, 0.12, 0.12, L2, "LR") for k in range(int(high / 1.7))]
    return join(out + [tube([(r * 0.7, -r * 0.85, 0), (r * 0.7, -r * 0.85, 4), (r * 0.5, -r * 0.6, 5.5)], 0.6, 6, D)])


def gas_holder():
    pts = [(17.6 * math.cos(TAU * k / 6), 17.6 * math.sin(TAU * k / 6)) for k in range(6)]
    out = [lathe([(15.15, z, W), (15.15, z + 0.7)], 20) for z in (8, 17, 26, 33)]
    for (a, b), (c, d) in zip(pts, pts[1:] + pts[:1]):
        for z in (19, 38):
            out.append(beam((a, b, z), (c, d, z), 0.5, W))
        for z0, z1 in ((0, 19), (19, 38), (38, 56)):
            out += [beam((a, b, z0), (c, d, z1), 0.2, L2), beam((a, b, z1), (c, d, z0), 0.2, L2)]
    return join(out)


def pipe_rings(length, r):
    n = max(2, round(length / 14))
    return join([tube([(x - 0.3, 0, 0), (x + 0.3, 0, 0)], r + 0.35, 12, W) for x in (-length / 2 + length * (k + 0.5) / n for k in range(n))])


def sawtooth():
    """The band of glass on the steep side of a saw-tooth roof"""
    return join([quad(-13.8 + 3.1 * i, 0.8 + 3.2 * j, -13.8 + 3.1 * i + 2.7, 3.6 + 3.2 * j, -0.12, c) for i, j, c in ((i, j, seed("saw", i, j).choice((W, L2, D, D, K))) for i in range(9) for j in range(2))])


def gantry():
    return join([bx(0, 0, 0, 7, 8, 1.6, W), bx(-1, 0, 1.6, 3.6, 5, 2.4, L2), lathe([(1, -2.2, D), (1, 2.2)], 8).turned("X", 90).at(2, 0, 2.6)] + [bx(x, q * 5.1, -2.6, 1.2, 0.2, 1.4, K) for x in range(-20, 21, 5) for q in (-1, 1)])


def container():
    """Ribs, frame and doors of a freight container 20 long"""
    out = [bx(x, y, 0, 0.5, 0.5, 8.6, L2, "BT") for x in (-9.9, 9.9) for y in (-3.95, 3.95)] + [bx(0, y, z, 20, 0.4, 0.5, L2, "LR") for y in (-3.95, 3.95) for z in (0, 8.1)]
    out += [bx(-8.6 + 1.72 * k, q * 4.02, 0.6, 0.8, 0.14, 7.4, "#c8c8c8", "BT" + ("K" if q < 0 else "F")) for k in range(11) for q in (-1, 1)]
    return join(out + [bx(10.05, y, 0.6, 0.16, 0.16, 7.6, M, "BTL") for y in (-2.6, -1, 1, 2.6)])


def mast():
    """12 studs of lattice mast, 5.2 wide"""
    a, out = 2.4, []
    for k in range(4):
        out += [s.turned("Z", 90 * k) for s in (bx(-a, -a, 0, 0.6, 0.6, 12, W, "BT"), bx(0, -a, 5.8, 2 * a, 0.3, 0.3, L2, "LR"), beam((-a, -a, 0), (a, -a, 6), 0.26, L2), beam((a, -a, 6), (-a, -a, 12), 0.26, L2))]
    return join(out)


def jib():
    """12 studs of crane arm: a deck to walk on at height 4, lattice below"""
    out = [bx(0, y, z, 12, 0.5, 0.5, W, "LR") for y in (-1.95, 1.95) for z in (0, 3.5)] + [bx(0, 0, 3.7, 12, 4, 0.25, M, "LR")]
    for y in (-1.95, 1.95):
        out += [beam((x, y, 0.3), (x + 2, y, 3.6), 0.22, L2) for x in (-6, -2, 2)] + [beam((x + 2, y, 3.6), (x + 4, y, 0.3), 0.22, L2) for x in (-6, -2, 2)]
    return join(out + [bx(x, 0, 0, 0.25, 4, 0.25, L2, "FK") for x in (-4, 0, 4)])


def hook_block():
    return join([bx(0, 0, 0.6, 2, 1.2, 2, W), tube(smooth_path([(0, 0, 0.8), (0, 0, -0.4), (0.9, 0, -1.4), (0, 0, -2.2), (-0.9, 0, -1.5)], 2), 0.2, 4, L2)])


def quay_crane():
    """The bracing between the legs, and the ribs of the boom"""
    out = []
    for x in (-10, 10):
        out += [beam((x, -6.5, 20), (x, 6.5, 56), 0.5, W), beam((x, 6.5, 20), (x, -6.5, 56), 0.5, W), bx(x, 0, 18, 1, 13, 1.4, W, "FK")]
    for y in (-6.5, 6.5):
        out += [bx(0, y, 55, 17, 1, 1.6, W, "LR"), beam((-9, y, 40), (0, y, 55), 0.5, L2), beam((9, y, 40), (0, y, 55), 0.5, L2)]
    out += [bx(q * 2.6, 34.5 - 86 * (k + 0.5) / 15, 62.8, 0.2, 0.6, 4.4, L2) for k in range(15) for q in (-1, 1)]
    return join(out + [beam((0, 0, 75), (0, -46, 67), 0.3, L2), beam((0, 0, 75), (0, 32, 67), 0.3, L2)])


# The railway -----------------------------------------------------------------------------------------------------------------------
def track():
    """16 studs of rails, sleepers and girder ribs; the deck under it is 12 wide"""
    out = [bx(0, y, 0.35, 16, 0.35, 0.55, W, "BLR") for y in (-2.4, 2.4)] + [bx(-7 + 2.33 * k, 0, 0, 0.9, 7.4, 0.36, "#6a5c50", "B") for k in range(7)]
    for q in (-1, 1):
        out += [bx(-6 + 4 * k, q * 6.15, -4.6, 0.5, 0.3, 4.4, W, "K" if q < 0 else "F") for k in range(4)] + [bx(0, q * 6.2, z, 16, 0.5, 0.4, L2, "LR") for z in (-5, -0.4)]
    return join(out)


def pier_head():
    return join([bx(0, 0, -2, 6.5, 13, 2, W), bx(0, 0, -5, 5.6, 8, 3, L2, "T")] + [beam((0, q * 5.6, -1.9), (0, q * 2.4, -9), 0.7, W) for q in (-1, 1)])


def canopy():
    """The arms under a platform roof"""
    return join([beam((0, 0, -4.5), (q * 4.6, 0, -0.3), 0.35, W) for q in (-1, 1)] + [bx(0, 0, -0.5, 10.6, 0.5, 0.5, L2)] + [bx(q * 5.4, 0, -0.9, 0.2, 14, 1.2, W) for q in (-1, 1)])


def train():
    """One dead carriage, 26 long"""
    out = [bx(0, 0, 13, 25, 7.4, 1.0, L2, "B"), bx(0, 0, 1, 24, 7, 1, K)]
    for q in (-1, 1):
        s = join([quad(-11.5 + 3.4 * k, 6.4, -11.5 + 3.4 * k + 2.6, 10.6, -5.1, c) for k, c in ((k, seed("train", k).choice((PANE, PANE, "#3c464c"))) for k in range(7))] + [bx(0, -5.05, 5.4, 26, 0.2, 0.5, "#c89a60", "KLR"), bx(0, -5.05, 11.4, 26, 0.2, 0.4, L2, "KLR")])
        out.append(s if q < 0 else s.turned("Z", 180))
        out += [lathe([(1.3, -0.3, K), (1.3, 0.3)], 10).turned("X", 90).at(x, q * 2.6, 1.3) for x in (-9, -6, 6, 9)]
    return join(out)


def signal():
    return join([bx(0, 0, 0, 0.5, 0.5, 10, W, "B"), bx(0, -0.4, 6.4, 1.6, 0.6, 3.4, W)] + [lathe([(0.5, 0, D), (0.5, 0.5)], 8).turned("X", 90).at(0, -0.7, z) for z in (7.2, 8.8)])


def gate():
    """Ironwork on a beam over a bridge, 38 long"""
    out = [bx(0, 0, 0, 38, 0.6, 0.5, W)]
    for q in (-1, 1):
        out.append(tube(smooth_path([(q * 17, 0, 0), (q * 14, 0, 5), (q * 7, 0, 3.4), (q * 2.4, 0, 7), (0, 0, 9)], 4), 0.3, 4, W))
    out += [bx(-16 + 2.9 * k, 0, 0, 0.22, 0.22, 3.4 + 2 * math.cos((k - 5.5) / 5.5), L2, "B") for k in range(12)]
    return join(out + [ring(1.2, 1.7, 10, -0.3, W).at(0, 0, 3.6), pinnacle(1, 3).at(0, 0, 9)])


# On the building site ------------------------------------------------------------------------------------------------------------
def scaffold():
    """One storey, 26 long and 4.8 deep"""
    out = [bx(-12.8 + 6.4 * i, y, 0, 0.28, 0.28, 12, W, "BT") for i in range(5) for y in (-2.2, 2.2)]
    out += [bx(0, y, z, 25.8, 0.2, 0.2, L2, "LR") for y in (-2.2, 2.2) for z in (3, 11.2)]
    return join(out + [beam((-12.8 + 12.8 * i, 2.2, 0.2), (0 + 12.8 * i, 2.2, 11.2), 0.2, L2) for i in range(2)])


def rebar(wide, deep):
    rng, out = seed("rebar"), []
    for x in (-wide / 2 + 1.5, 0, wide / 2 - 1.5):
        for y in (-deep / 2 + 1.5, deep / 2 - 1.5):
            for a, b in ((-0.9, -0.9), (0.9, -0.9), (0.9, 0.9), (-0.9, 0.9)):
                out.append(beam((x + a, y + b, 2), (x + a + rng.uniform(-0.7, 0.7), y + b + rng.uniform(-0.7, 0.7), rng.uniform(11, 14)), 0.12, W, 3))
    return join(out)


def cones():
    c = lambda x, y: join([bx(x, y, 0, 1.5, 1.5, 0.2, K, "B"), lathe([(0.55, 0.2, W), (0.34, 1.0, "#ffffff"), (0.25, 1.4, W), (0.1, 2.0, W), (0, 2.0)], 7).at(x, y)])
    return join([c(0, 0), c(2.6, 0.5), c(-2.2, 1.2)])


# In the streets --------------------------------------------------------------------------------------------------------------------
def dumpster():
    return join([bx(0, 0, 3.6, 7.3, 4.7, 0.5, L2), bx(0, 0, 0.1, 7.2, 4.6, 0.4, D, "T")] + [bx(-2.8 + 1.4 * k, q * 2.25, 0.5, 0.3, 0.2, 3.1, L2, "BT") for k in range(5) for q in (-1, 1)])


def van():
    out = [bx(0, 0, 1.2, 6.6, 14.2, 0.5, D), quad(-2.6, 3.4, 2.6, 5.4, -7.06, PANE), quad(-2.7, 1.6, -1.6, 2.4, -7.06, L2), quad(1.6, 1.6, 2.7, 2.4, -7.06, L2), bx(0, -7.2, 0.8, 6.6, 0.5, 0.8, D)]
    for q in (-1, 1):
        out += [lathe([(1.25, -0.35, K), (1.25, 0.35, D), (0, 0.36)], 10).turned("Y", 90 * q).at(q * 3.1, y, 1.2) for y in (-4.4, 4.4)]
        s = quad(-5.8, 3.4, -3.2, 5.4, -3.24, PANE)
        out.append(s.turned("Z", 90) if q > 0 else quad(3.2, 3.4, 5.8, 5.4, -3.24, PANE).turned("Z", -90))
    return join(out)


def crates():
    out = []
    for y in (-2.55, 2.55):
        out += [bx(0, y, z, 5.2, 0.14, 0.5, W, "") for z in (0, 1.75, 3.5)] + [bx(x, y, 0, 0.5, 0.18, 4, L2, "BT") for x in (-2.3, 2.3)]
    out += [s.turned("Z", 90) for s in list(out)]
    return join(out + [bx(0.6, 0.3, 4, 2.6, 2.4, 0.0 + 0.3, L2)])


def grate():
    return join([ring(0.01, 2.2, 14, 0, K).turned("X", -90), ring(1.9, 2.5, 14, 0, W).turned("X", -90).at(0, 0, 0.08)] + [bx(-1.5 + 0.6 * k, 0, 0.0, 0.22, 2 * math.sqrt(4 - (-1.5 + 0.6 * k) ** 2), 0.1, W, "B") for k in range(6)])


def puddle(kind):
    rng = seed("puddle", kind)
    P = smooth_path([(math.cos(a) * rng.uniform(2.4, 5), math.sin(a) * rng.uniform(1.8, 3.6), 0) for a in (TAU * k / 9 for k in range(9))], 3, True)
    return Shape(P, [tuple(range(len(P)))], W, 1)


def ladder():
    return join([bx(d, -0.7, 0, 0.18, 0.18, 28, W, "B") for d in (-0.8, 0.8)] + [bx(0, -0.7, 1 + 1.6 * k, 1.6, 0.14, 0.14, L2, "LR") for k in range(17)] + [bx(d, -0.3, z, 0.14, 0.8, 0.14, L2) for d in (-0.8, 0.8) for z in (3, 14, 25)])


def stair(run, rise, width):
    """Steps on a ramp that is lowest at the front (-y) and rises to the back"""
    n = 24
    out = [bx(0, -run / 2 + run * (k + 0.5) / n, rise * k / n, width, run / n, rise / n + 0.05, W, "BKLR") for k in range(n)]
    for x in (-width / 2, width / 2):
        out += [beam((x, -run / 2, 3.4), (x, run / 2, rise + 3.4), 0.2, L2)] + [bx(x, -run / 2 + run * k / 9, rise * k / 9, 0.18, 0.18, 3.4, L2, "BT") for k in range(10)]
    return join(out)


# Signs --------------------------------------------------------------------------------------------------------------------------------
def sign_frame(wide, high):
    out = [bx(0, 0, z, wide + 0.4, 0.3, 0.35, W) for z in (-0.1, high - 0.25)] + [bx(x, 0, 0, 0.35, 0.3, high, W, "BT") for x in (-wide / 2, wide / 2)]
    return join(out + [beam((x, 0.8, -0.2), (x, 1.4, 0.6), 0.2, D) for x in (-wide / 3, wide / 3)])


def letters(text, wide, high):
    curve = bpy.data.curves.new("Letters", "FONT")
    curve.body, curve.align_x, curve.align_y, curve.resolution_u = text, "CENTER", "CENTER", 2
    ob = bpy.data.objects.new("Letters", curve)
    bpy.context.scene.collection.objects.link(ob)
    bpy.context.view_layer.update()
    me = ob.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
    V, F = np.array([tuple(v.co) for v in me.vertices]), [tuple(q.vertices) for q in me.polygons]
    bpy.data.objects.remove(ob); bpy.data.curves.remove(curve)
    lo, hi = V.min(0), V.max(0)
    k = min(wide / (hi[0] - lo[0]), high / (hi[1] - lo[1]))
    V = (V - (lo + hi) / 2) * k
    s = Shape(np.stack([V[:, 0], np.zeros(len(V)), V[:, 1]], 1), F, W, 1)
    _, nor, _ = s.facts()
    s.F = [f if n[1] < 0 else f[::-1] for f, n in zip(s.F, nor)]
    return s


# Docks -------------------------------------------------------------------------------------------------------------------------------
def ship():
    """What stands on the deck of the freighter, 82 long"""
    out = [rail(80, 2.6).at(0, q * 9.8) for q in (-1, 1)] + [bx(-14 + 12.5 * k - 8, 0, 4, 11, 10, 0.4, L2, "B") for k in range(3)]
    out += [bx(-36, 0, 0, 1.4, 1.4, 34, W, "B"), beam((-36, 0, 30), (-14, 0, 14), 0.6, W), lathe([(3, 28, "#b0483a"), (2.8, 40, K), (2.4, 40, K), (0, 39)], 12).at(29, 0)]
    out += [quad(-5.8 + 2.4 * k, 20, -5.8 + 2.4 * k + 1.7, 23, -7.1, PANE).at(29) for k in range(5)] + [quad(-6 + 2.4 * k, 20, -6 + 2.4 * k + 1.7, 23, -8.1, PANE).turned("Z", -90).at(29) for k in range(5)]
    return join(out + [bx(0, q * 10.05, -3, 82, 0.3, 1, "#b0483a", "LR") for q in (-1, 1)])


def barge():
    return join([rail(54, 2.4).at(0, q * 7.8) for q in (-1, 1)] + [bx(-12, 0, 0, 18, 11, 1.6, M, "B"), hull([(4, -4, 0), (22, -5, 0), (22, 5, 0), (4, 4, 0), (12, 0, 4.4), (17, 1, 3.6)], "#5a4a3a"), lathe([(1.1, 0, K), (1.1, 1.2)], 8).at(-24, 5)])


def lighthouse():
    out = [lathe([(6.12, z, c), (6.12, z + 10)], 20) for z, c in ((8, W), (30, W), (52, W))]
    out += [rail(7).turned("Z", 60 * k).by(Matrix.Rotation(math.radians(60 * k), 4, "Z") @ Matrix.Translation((0, -8.6, 64)) @ Matrix.Rotation(math.radians(-60 * k), 4, "Z")) for k in range(6)]
    return join(out + [lathe([(5.2, 74, W), (3, 77, W), (0.3, 79, L2), (0, 82)], 12), bx(0, -6.2, 2, 3, 0.6, 6, K)])


def light_room():
    return lathe([(4.15, 1, W), (4.15, 8)], 12)


# What moves -------------------------------------------------------------------------------------------------------------------------
def platform():
    """A load of planks on ropes; its top is at 0"""
    o = octagon(11)
    out = [prism(o, -2, -0.12, "#8a7a68", 0, bottom=True)]
    for k in range(11):
        x = -10 + 2 * k
        h = min(11, 11 * math.sqrt(2) - abs(x)) if abs(x) > 4.55 else 11
        out.append(bx(x, 0, -0.3, 1.84, 2 * h - 0.2, 0.3, seed("plank", k).choice(("#a08c74", "#8c7a66", "#96846e", "#7c6c5a")), "B"))
    return join(out + [tube([(q * 7.5, -7.5, 0.1), (q * 7.5, 7.5, 0.1)], 0.18, 4, K) for q in (-1, 1)])


def platform_glow():
    return ring(10.2, 10.7, 8, 0, W).turned("X", -90).turned("Z", 22.5).scaled(1.0).at(0, 0, 0.05)


def pad():
    """A steam catapult in the street"""
    out = [lathe([(3.9, 0, D), (3.7, 0.3, W), (3.0, 0.3, M), (2.9, 0.18, D), (0, 0.18)], 20, smooth=1)]
    return join(out + [bx(x, 0, 0.18, 0.5, 3.4, 0.14, L2, "B") for x in (-1.4, 0, 1.4)])


def pad_glow():
    a = lambda x: Shape([(x, -1.6, 0.36), (x + 1.4, 0, 0.36), (x, 1.6, 0.36), (x - 0.5, 1.6, 0.36), (x + 0.9, 0, 0.36), (x - 0.5, -1.6, 0.36)], [(0, 1, 4, 5), (1, 2, 3, 4)], W, 1)
    return join([ring(3.1, 3.45, 24, 0, W).turned("X", -90).at(0, 0, 0.34), a(-1.2), a(0.4)])


def vent():
    return join([lathe([(4.9, 0, D), (4.7, 0.3, W), (4.1, 0.3, D)], 20, smooth=1)] + [bx(-3.6 + 0.9 * k, 0, 0.1, 0.35, 2 * math.sqrt(max(0.5, 17 - (-3.6 + 0.9 * k) ** 2)), 0.2, W, "B") for k in range(9)])


def vent_glow():
    return ring(0.01, 4.2, 20, 0, W).turned("X", -90).at(0, 0, 0.12)


def lift():
    """The hoist on the building site, 12 by 14; its floor is at 0"""
    out = [bx(0, 0, -1.6, 12, 14, 1.5, M), bx(0, 0, -0.12, 12, 14, 0.12, W, "B")] + [rail(14, 3).turned("Z", 90).at(q * 5.9, 0) for q in (-1, 1)]
    return join(out + [bx(q * 6.2, 0, -1.4, 0.6, 2.6, 4.6, "#c8a050") for q in (-1, 1)])


def ferry(wide, deep):
    """A barge that goes to and fro in the canal; its deck is at 0"""
    out = [bx(0, 0, -0.5, wide, deep, 0.5, L2, "B"), prism([(-wide / 2 + 0.6, -deep / 2 + 0.6), (wide / 2 - 0.6, -deep / 2 + 0.6), (wide / 2 - 0.6, deep / 2 - 0.6), (-wide / 2 + 0.6, deep / 2 - 0.6)], -6, -0.5, D, 0)]
    return join(out + [lathe([(0.5, 0, K), (0.5, 0.9, M), (0, 0.9)], 7).at(a * (wide / 2 - 1.2), b * (deep / 2 - 1.2)) for a in (-1, 1) for b in (-1, 1)])


def ferry_glow(wide, deep):
    return join([bx(a * (wide / 2 - 0.5), b * (deep / 2 - 0.5), 0.0, 0.5, 0.5, 0.5, W, "B") for a in (-1, 1) for b in (-1, 1)])


# Far away ---------------------------------------------------------------------------------------------------------------------------
def skyline(k):
    """A third of the city beyond the water, as dark shapes: (the houses, their lights)"""
    rng, houses, lights = seed("skyline", k), [], []
    for ring_, (r, n, low, high) in enumerate(((430, 26, 30, 95), (560, 24, 60, 170), (740, 20, 100, 260))):
        for i in range(n):
            a = TAU / 3 * (i + rng.uniform(-0.3, 0.3)) / n
            w, d, h = rng.uniform(24, 56) * (1 + ring_ * 0.3), 30, rng.uniform(low, high) * rng.choice((0.7, 1, 1, 1.15))
            tone = (("#5c6670", "#525c66"), ("#4c5866", "#465260"), ("#42505e", "#3c4a58"))[ring_][i % 2]
            s = [bx(0, 0, 0, w, d, h, tone, "BK")]
            kind = rng.random()
            if kind < 0.22:
                s += [bx(0, 0, h, w * 0.5, d * 0.6, h * 0.2, tone, "BK"), lathe([(w * 0.3, h * 1.2, tone), (0, h * 1.55)], 4, phase=TAU / 8, smooth=1)]
            elif kind < 0.4:
                s += [lathe([(3, h, tone), (2.4, h + 46, tone), (0, h + 46)], 6).at(q * w / 4) for q in (-1, 1)]
            elif kind < 0.5:
                s += [bx(0, 0, h, 2, 2, 50, tone, "B"), bx(14, 0, h + 44, 60, 2, 2.4, tone)]
            elif kind < 0.75:
                s += [bx(-w * 0.2, 0, h, w * 0.4, d * 0.5, h * 0.14, tone, "BK")]
            for _ in range(int(w * h / 260)):
                if rng.random() < 0.5:
                    x, z = rng.uniform(-w / 2 + 2, w / 2 - 4), rng.uniform(8, h - 6)
                    lights.append(quad(x, z, x + 1.8, z + 2.6, -d / 2 - 0.3, rng.choice((W, "#c8a078", "#906a50"))).by(Matrix.Rotation(a, 4, "Z") @ Matrix.Translation((0, r, 0))))
            houses.append(join(s).by(Matrix.Rotation(a, 4, "Z") @ Matrix.Translation((0, r, 0))))
    return join(houses), join(lights)
