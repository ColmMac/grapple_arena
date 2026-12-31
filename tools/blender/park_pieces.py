"""The pieces of Hollowmere, the abandoned amusement park. park_plan.py says where they go.

Same rules as city_pieces.py, whose helpers and common pieces are used here too: Blender's axes (z up, 1 unit = 1 stud), a front looks to
-y, which is +z in the game, none has a body. A round roof and its body (Plan.cloth) must agree: corners at whole steps from +x.
"""
from city_pieces import *
import park_plan

RED, CREAM, GOLD, NAVY, PLUM, MOSS = "#8f3a34", "#b3a68c", "#a8843c", "#3a566c", "#5f4a6e", "#3f6058"
RUST, TIMBER, DARK, IRON = "#6a4232", "#5e4e40", "#24262a", "#4a4e52"
GAY = (RED, GOLD, NAVY, PLUM, MOSS, CREAM)
LEGS = []  # of the coaster, set by park.py
B = lambda q: Vector((q[0], -q[2], q[1]))  # from the game's axes


def both(s, shade=0.7):
    """A cloth seen from below as well"""
    back = Shape(s.V, [f[::-1] for f in s.F], s.C * shade, 1)
    return s + back


def spot_on(r, k, n, z=0.0):
    a = TAU * k / n
    return (r * math.cos(a), r * math.sin(a), z)


def ball(r, c=W, level=1):
    return blob(c, level, 60).scaled(r)


def bulb_row(a, b, step, r=0.28, c=W, gap=0.0, rng=None):
    """Bulbs in a row, some of them gone"""
    a, b = Vector(a), Vector(b)
    n = max(1, int((b - a).length / step))
    return [bx(*(a + (b - a) * ((k + 0.5) / n)), 2 * r, 2 * r, 2 * r, c) for k in range(n) if not rng or rng.random() > gap]


def roof(r0, r1, high, n, colours, skip=(), valance=2.2, seed_=0):
    """A striped pointed roof of n sides, its rim at z = 0, with a scalloped edge hanging from it"""
    out, rng = [], seed("roof", r0, n, seed_)
    for k in range(n):
        a0, a1 = spot_on(r0, k, n), spot_on(r0, k + 1, n)
        b0, b1 = spot_on(r1, k, n, high), spot_on(r1, k + 1, n, high)
        mix_ = lambda p, q, t: tuple(i + (j - i) * t for i, j in zip(p, q))
        for h in range(2):
            c = colours[(2 * k + h) % len(colours)]
            p, q, s, t = mix_(a0, a1, h / 2), mix_(a0, a1, (h + 1) / 2), mix_(b0, b1, (h + 1) / 2), mix_(b0, b1, h / 2)
            if k in skip:  # what is left of it: strips
                u = rng.uniform(0.2, 0.55)
                out.append(both(Shape([mix_(p, t, 0), mix_(p, q, 0.5), mix_(p, t, u)], [(0, 1, 2)], c, 1)))
                u = rng.uniform(0.4, 0.7)
                out.append(both(Shape([mix_(t, p, u), s, t], [(0, 1, 2)], c, 1)))
                continue
            out.append(both(Shape([p, q, s, t], [(0, 1, 2, 3)], c, 1)))
            if valance:
                for v in range(2):
                    e, f = mix_(p, q, v / 2), mix_(p, q, (v + 1) / 2)
                    d = valance * rng.uniform(0.75, 1.05)
                    m = mix_(e, f, 0.5)
                    out.append(both(Shape([(e[0], e[1], -d * 0.55), (m[0], m[1], -d), (f[0], f[1], -d * 0.55), f, e], [(0, 1, 2, 3, 4)], colours[(2 * k + h + v) % len(colours)], 1)))
    return join(out + [lathe([(r1 + 0.1, high - 0.2, GOLD), (r1 * 0.5, high + 1.2, GOLD), (0, high + 1.6)], 8)])


# Lamps and strings -------------------------------------------------------------------------------------------------------------------
def fair_lamp():
    """An iron ring with bulbs' sockets round the light the hook looks for"""
    out = [lathe([(2.1, 1.3, W), (0.7, 2.3, L2), (0.3, 2.6)], 8, smooth=1)]
    out += [tube([(1.75 * math.cos(a), 1.75 * math.sin(a), 1.3), (2.1 * math.cos(a), 2.1 * math.sin(a), -0.4), (0.9 * math.cos(a), 0.9 * math.sin(a), -2.2)], 0.12, 3, W, cap=False) for a in (TAU * k / 6 for k in range(6))]
    return join(out + [lathe([(0.9, -2.4, W), (0.9, -2.1)], 6)])


def balloons():
    out = []
    for k, (x, y, z, r, c) in enumerate(((0, 0, 5.4, 1.9, W), (1.9, 0.6, 3.6, 1.6, L2), (-1.6, 1.0, 3.9, 1.7, M), (0.1, -1.8, 3.4, 1.5, W), (-0.7, -0.4, 7.7, 1.4, L2))):
        out += [ball(r, c).scaled(1, 1, 1.15).at(x, y, z), beam((x, y, z - r), (0, 0, 0), 0.07, K, 3)]
    return join(out)


def bulbs(length, sag):
    rng, n = seed("bulbs", length), int(length / 2)
    return join([bx(length * (t - 0.5), 0, -4 * t * (1 - t) * sag * length - 0.6, 0.45, 0.45, 0.55, W) for t in ((k + 0.5) / n for k in range(n)) if rng.random() > 0.35] + [bx(0, 0, -sag * length - 0.6, 0.45, 0.45, 0.55, W)])


def pennants(length, sag):
    rng, n, out = seed("pennants", length), int(length / 2.2), []
    for k in range(n):
        if rng.random() < 0.25:
            continue
        t = (k + 0.5) / n
        x, z = length * (t - 0.5), -4 * t * (1 - t) * sag * length
        out.append(both(Shape([(x - 0.8, 0, z), (x + rng.uniform(-0.5, 0.5), rng.uniform(-0.5, 0.5), z - rng.uniform(1.2, 2.4)), (x + 0.8, 0, z)], [(0, 1, 2)], GAY[k % 6], 1)))
    return join(out)


def park_lamp():
    out = [lathe([(1.0, 0, W), (0.8, 1.0, W), (0.4, 1.6)], 8), lathe([(0.5, 11.4, W), (1.0, 11.9, W), (0.5, 12.2)], 8), lathe([(1.2, 13.8, W), (0.3, 14.7, W), (0, 15.2)], 8)]
    return join(out + [bx(0.9 * math.cos(a), 0.9 * math.sin(a), 12, 0.12, 0.12, 1.9, W, "BT") for a in (TAU * k / 4 for k in range(4))])


def globe():
    return ball(0.95)


def strut():
    return join([bx(0, 0, -0.35, 0.6, 14.4, 0.6, W), bx(0, 0, -0.9, 0.25, 0.25, 0.6, W)])


def arm(length):
    return join([bx(0, 0, -0.3, length, 0.5, 0.6, W), beam((-length / 2, 0, -5), (length * 0.2, 0, -0.3), 0.3, W), bx(length / 2 - 0.1, 0, -1.4, 0.2, 0.2, 1.4, W)])


# The ground ------------------------------------------------------------------------------------------------------------------------------
def bridge_rails():
    """Both sides of a bridge 38 long and 24 wide. Broken in places."""
    rng, out = seed("bridge"), []
    for q in (-1, 1):
        y = q * 11.6
        out.append(bx(0, y, -2.6, 38, 0.5, 2.4, M, "LR"))
        for k in range(9):
            x = -18 + 4.5 * k
            out.append(bx(x, y, 0, 0.5, 0.5, 3.6, W, "B"))
            if k < 8 and rng.random() > 0.3:
                out += [bx(x + 2.25, y, z, 4.5, 0.25, 0.4, L2, "LR") for z in (1.5, 3.1)]
            elif k < 8:
                out.append(beam((x, y, 3.2), (x + 3.8, y, 0.2), 0.3, L2))
    return join(out + [bx(rng.uniform(-18, 18), 0, 0.03, 0.12, 23, 0.02, K, "BFKLR") for _ in range(14)])


def crack(kind):
    rng, out = seed("crack", kind), []
    for a in (rng.uniform(0, TAU) for _ in range(4)):
        x = y = 0.0
        w = 0.32
        for _ in range(4):
            a += rng.uniform(-0.6, 0.6)
            d = rng.uniform(1.2, 2.6)
            u, v = x + d * math.cos(a), y + d * math.sin(a)
            nx, ny = -math.sin(a), math.cos(a)
            out.append(Shape([(x + nx * w, y + ny * w, 0), (x - nx * w, y - ny * w, 0), (u - nx * w * 0.6, v - ny * w * 0.6, 0), (u + nx * w * 0.6, v + ny * w * 0.6, 0)], [(0, 1, 2, 3)], W, 1))
            x, y, w = u, v, w * 0.6
    return join(out)


def roots(kind):
    """Turf hanging over an edge, 15 long; the shore is behind it (+y)"""
    rng, out, n = seed("roots", kind), [], 9
    top = [(-7.5 + 15 * k / n, rng.uniform(-1.1, -0.3), 2.65) for k in range(n + 1)]
    low = [(x + rng.uniform(-0.3, 0.3), -0.1, rng.uniform(-1.4, 1.2)) for x, _, _ in top]
    back = [(x, 1.2, 2.72) for x, _, _ in top]
    for k in range(n):
        out += [Shape([low[k], low[k + 1], top[k + 1], top[k]], [(0, 1, 2, 3)], rng.choice(("#8a9468", "#7a8860")), 1), Shape([top[k], top[k + 1], back[k + 1], back[k]], [(0, 1, 2, 3)], "#94a070", 1)]
    return join(out + [tube([(x, -0.4, 1.5), (x + rng.uniform(-1, 1), -0.7, -1.5), (x + rng.uniform(-1.5, 1.5), -0.3, rng.uniform(-7, -3))], [0.22, 0.15, 0.05], 3, "#b09a84", cap=False) for x in (rng.uniform(-7, 7) for _ in range(5))])


def raft():
    return join([bx(-5 + 2 * k, 0, 0, 1.8, 6.8, 0.12, seed("raft", k).choice((W, L2, M)), "B") for k in range(6)] + [bx(4.5, 2.5, 0, 0.5, 0.5, 4.5, L2, "B")])


# The wheel ------------------------------------------------------------------------------------------------------------------------------------
def on_wheel(a, d, y=0.0):
    return (d * math.sin(a), y, -d * math.cos(a))


def wheel_lattice():
    r, w, out = park_plan.WHEEL["r"], park_plan.WHEEL["z"], []
    for k in range(24):
        a, b = TAU * k / 24, TAU * (k + 1) / 24
        out += [beam(on_wheel(a, r, -w), on_wheel(b, r, w), 0.3, L2), beam(on_wheel(b, r, -w), on_wheel(a, r, w), 0.3, L2), beam(on_wheel(a, r, -w), on_wheel(a, r, w), 0.4, W)]
        for y in (-w, w):
            out += [beam(on_wheel(a, r - 7, y), on_wheel(b, r - 7, y), 0.4, W), beam(on_wheel(a, r - 22, y), on_wheel(b, r - 22, y), 0.35, L2), beam(on_wheel(a, r - 7, y), on_wheel(b, r, y), 0.25, L2), beam(on_wheel(b, r - 7, y), on_wheel(a, r, y), 0.25, L2)]
    for k in range(12):
        a, b = TAU * k / 12, TAU * (k + 1) / 12
        out += [beam(on_wheel(a, r - 40, y), on_wheel(b, r - 22, y), 0.22, L2) for y in (-w, w)]
    return join(out)


def wheel_bulbs(part):
    """Every fourth bulb, so that groups of them can fail by themselves; whole arcs are dark"""
    rng, r, out = seed("wheel", part), park_plan.WHEEL["r"], []
    dark = lambda a: 0.9 < a < 1.5 or 3.6 < a < 4.0 or 5.2 < a < 5.5
    for y in (-8.3, 8.3):
        for k in range(part, 144, 4):
            a = TAU * k / 144
            if not dark(a) and rng.random() > 0.12:
                x, _, z = on_wheel(a, r)
                out.append(bx(x, y, z - 0.45, 0.9, 0.5, 0.9, W))
        for s in range(12):
            if s in (3, 7, 10):
                continue
            for k in range(part, 20, 4):
                if rng.random() > 0.15:
                    x, _, z = on_wheel(TAU * s / 12, 9 + 2.5 * k)
                    out.append(bx(x, y, z - 0.35, 0.7, 0.5, 0.7, W))
    return join(out)


def wheel_star():
    out = [ring(5.6, 6.2, 20, 0, W)]
    for k in range(8):
        a, b = TAU * k / 8, TAU * (k + 0.5) / 8
        c = TAU * (k - 0.5) / 8
        out.append(Shape([(0, -0.1, 0), (2.2 * math.cos(c), -0.1, 2.2 * math.sin(c)), (5 * math.cos(a), -0.1, 5 * math.sin(a)), (2.2 * math.cos(b), -0.1, 2.2 * math.sin(b))], [(0, 1, 2, 3)], W if k % 2 else "#c89070", 1))
    return join(out)


def cabin():
    """A gondola hanging from z = 0; floor and roof are bodies of their own"""
    out = [lathe([(4.7, -1.7, W), (4.75, -0.9, W), (1.2, 0.9, L2), (0.3, 1.0)], 12, smooth=1), lathe([(3.4, -11.4, D), (4.4, -10.4, W), (4.6, -6.8, W), (4.75, -6.6, L2), (4.4, -6.5, D), (4.2, -9.6)], 12, smooth=1)]
    out += [bx(4.4 * math.cos(a), 4.4 * math.sin(a), -6.7, 0.3, 0.3, 5.1, W, "BT") for a in (TAU * k / 6 for k in range(6))]
    return join(out + [lathe([(4.62, -9, GOLD), (4.68, -8.2)], 12, smooth=1), bx(0, 0, -1, 0.7, 0.7, 2, D)])


def spare_cabin():
    return join([lathe([(3.4, 0, D), (4.4, 0.8, W), (4.6, 3.3, W), (4.75, 3.5, L2), (4.2, 3.5, D), (4.0, 1.4, D), (0, 1.2)], 12, smooth=1)] + [beam((4.3 * math.cos(a), 4.3 * math.sin(a), 3.3), (4.6 * math.cos(a), 4.6 * math.sin(a), 3.3 + h), 0.3, W) for a, h in ((0.3, 4), (1.7, 2.2), (3.4, 5), (4.9, 1.5))])


# Stalls ---------------------------------------------------------------------------------------------------------------------------------------
def bear(c=W):
    return join([ball(0.8, c).scaled(1, 0.85, 1.1).at(0, 0, 0.85), ball(0.55, c).at(0, -0.1, 2.0), ball(0.22, M).at(-0.42, -0.1, 2.5), ball(0.22, M).at(0.42, -0.1, 2.5), ball(0.24, L2).at(0, -0.6, 1.9)]
                + [ball(0.33, M).at(x, -0.55, z) for x, z in ((-0.75, 0.3), (0.75, 0.3), (-0.8, 1.2), (0.8, 1.2))])


def bottle(c):
    return lathe([(0.32, 0, c), (0.32, 0.8, c), (0.12, 1.2, c), (0.12, 1.5)], 6)


def stall(kind, w, d, h):
    rng, out = seed("stall", kind, w), []
    back = d / 2 - 0.85
    out += [bx(x, -d / 2 + 0.4, 0, 0.6, 0.6, h, TIMBER, "BT") for x in (-w / 2 + 0.3, w / 2 - 0.3)]
    n = int((w - 1.6) / 1.3)  # painted boards on the counter
    out += [bx(-w / 2 + 0.8 + (k + 0.5) * (w - 1.6) / n, -d / 2 + 0.95, 0.1, (w - 1.6) / n - 0.08, 0.12, 3.3, RED if k % 2 else CREAM, "BKT") for k in range(n) if rng.random() > 0.08]
    out.append(bx(0, -d / 2 + 1.6, 3.6, w - 1.2, 1.7, 0.12, "#7a6650", "B"))
    shelf = lambda z: bx(0, back - 0.55, z, w - 2, 1.2, 0.18, TIMBER, "K")
    xs = [-w / 2 + 1.8 + 1.6 * k for k in range(int((w - 3.4) / 1.6) + 1)]
    if kind in ("prizes", "balls", "rings", "ducks"):
        for z in (3.4, 6.4):
            out.append(shelf(z))
            for x in xs:
                if rng.random() < 0.62:
                    out.append((bear(rng.choice(("#8a6448", "#a08a78", "#7a5a70", "#5a7080"))) if kind != "rings" or z > 5 else bottle(rng.choice((MOSS, NAVY, "#7a5a34")))).turned("Z", rng.uniform(-25, 25)).at(x, back - 0.6, z + 0.18))
    if kind == "rings":
        for i in range(5):
            for j in range(3):
                out.append(bottle(rng.choice((MOSS, NAVY, "#7a5a34"))).at(-3 + 1.5 * i, -0.4 + 1.1 * j, 1.6))
        out.append(bx(0, 0.7, 0, 8, 4, 1.6, "#5a4a5a", "B"))
    elif kind == "ducks":
        out += [bx(0, 0.6, 0, 10, 4.2, 2.4, NAVY, "B"), bx(0, 0.6, 2.4, 9.4, 3.6, 0.05, "#28404a", "B")]
        for k in range(6):
            x, y = rng.uniform(-4.2, 4.2), rng.uniform(-0.8, 2)
            out += [ball(0.42, "#b89a3c").scaled(1.3, 1, 0.8).at(x, y, 2.7), ball(0.26, "#b89a3c").at(x + 0.4, y, 3.15)]
    elif kind == "balls":
        out += [lathe([(0.55, 0, L2), (0.6, 1.1, W), (0.5, 1.1, D), (0, 1.05)], 8, GOLD).at(x, 1.4, 1.6 + 1.1 * z) for z, row in enumerate(((-1.4, 0, 1.4), (-0.7, 0.7), (0,))) for x in row] + [bx(0, 1.4, 0, 7, 2, 1.6, RED, "B")]
    elif kind == "shooting":
        for z in (3.2, 5.6, 8):
            out.append(bx(0, back - 0.6, z, w - 2, 0.5, 0.3, IRON))
            out += [ring(0.01, 0.75, 8, 0, rng.choice((RED, CREAM, GOLD))).at(x, back - 0.9, z + 1.05) for x in xs if rng.random() < 0.7]
        for x in (-4, 0, 4):  # a toy gun chained to the counter
            out += [bx(x, -d / 2 + 1.6, 4.0, 0.22, 2.6, 0.22, IRON), bx(x, -d / 2 + 3.2, 3.8, 0.26, 1.2, 0.5, TIMBER)]
    elif kind == "fortune":
        out += [lathe([(1.9, 0, PLUM), (1.9, 2.5, PLUM), (0, 2.55)], 10).at(0, 0.4), ball(0.75, "#9ab8c0", 2).at(0, 0.4, 3.3), lathe([(0.7, 2.5, GOLD), (0.5, 2.8)], 8).at(0, 0.4)]
        for q in (-1, 1):
            out += [both(Shape([(q * (w / 2 - 1), back - 0.3, 0), (q * 1.4, back - 0.6, 0), (q * 3.4, back - 0.5, h - 4), (q * 1.0, back - 0.4, h), (q * (w / 2 - 1), back - 0.3, h)], [(0, 1, 2, 3, 4)], PLUM, 1))]
    elif kind == "tickets":
        out += [quad(-w / 2 + 1, 3.8, w / 2 - 1, h - 0.4, -d / 2 + 2.6, "#33302e"), bx(0, -d / 2 + 2.5, 3.7, 0.4, 0.4, h - 4, GOLD, "BT")] + [bx(q * 3, -d / 2 + 2.5, 5, 3.6, 0.2, 0.2, GOLD) for q in (-1, 1)] + [bx(q * 3 - 1.5 + j, -d / 2 + 2.5, 4, 0.14, 0.14, h - 4.6, GOLD, "BT") for q in (-1, 1) for j in range(4)]
    elif kind == "sweets":
        out += [lathe([(1.6, 0, CREAM), (1.6, 3.4, L2), (1.9, 4.3, L2), (1.4, 4.3, D), (0, 3.8)], 10).at(-3, 0.6), shelf(5)]
        out += [lathe([(0.1, 0, CREAM), (0.14, 1), (0.6, 1.4, "#a0607a"), (0.7, 2.2, "#a0607a"), (0, 2.8)], 6).at(x, back - 0.6, 5.2) for x in xs if rng.random() < 0.6]
    elif kind == "food":
        out += [bx(-2.5, 1.2, 0, 5, 2.4, 3.6, "#6a7074", "B"), bx(3.2, 1.2, 0, 3.4, 2.4, 5.4, "#8a4038", "B"), quad(1.8, 2.2, 4.6, 5, -0.02, DARK).at(0, 0), shelf(7), bx(-2.5, 1.2, 8.4, 5.4, 3, 1.2, "#5a6064")]
    # a board that came down
    out.append(bx(0, 0, 0, 5, 0.2, 0.9, TIMBER).turned("Z", rng.uniform(-40, 40)).at(rng.uniform(-3, 3), -d / 2 - rng.uniform(1, 2.4), 0.05))
    return join(out)


def awning(w, d):
    """Striped cloth over the front of a booth, from its roof (z = 0) down and out"""
    rng, n, out = seed("awning", w), int(w / 1.75), []
    for k in range(n):
        x0, x1 = -w / 2 - 0.8 + (w + 1.6) * k / n, -w / 2 - 0.8 + (w + 1.6) * (k + 1) / n
        c = W if k % 2 else "#6a6a6a"
        if rng.random() < 0.1:
            continue
        y0, y1, z1 = -d / 2 - 0.85, -d / 2 - 3.6, -1.5 + rng.uniform(-0.25, 0.1)
        out += [both(Shape([(x0, y0, 0.7), (x0, y1, z1), (x1, y1, z1), (x1, y0, 0.7)], [(0, 1, 2, 3)], c, 1)), both(Shape([(x0, y1, z1), (x0, y1, z1 - 0.8), ((x0 + x1) / 2, y1, z1 - 1.3), (x1, y1, z1 - 0.8), (x1, y1, z1)], [(0, 1, 2, 3, 4)], c, 1))]
    return join(out + [beam((x, -d / 2, -2.4), (x, -d / 2 - 3.5, -1.5), 0.2, D) for x in (-w / 2, w / 2)])


def stall_bulbs(w, d):
    rng = seed("stall_bulbs", w)
    return join(bulb_row((-w / 2, -d / 2 - 0.95, -0.2), (w / 2, -d / 2 - 0.95, -0.2), 1.2, 0.24, W, 0.25, rng) + [bx(q * (w / 2 - 0.3), -d / 2 + 0.05, z, 0.45, 0.2, 0.45, W) for q in (-1, 1) for z in (4.4, 6, 7.6)])


# The north -------------------------------------------------------------------------------------------------------------------------------------
def station_trim():
    out, rng = [], seed("station")
    for q in (-1, 1):
        for k in range(32):
            x = -31 + 2 * k
            if rng.random() > 0.12:
                out.append(Shape([(x - 0.95, q * 14.1, 0), (x - 0.95, q * 14.1, -1.6), (x, q * 14.1, -2.6), (x + 0.95, q * 14.1, -1.6), (x + 0.95, q * 14.1, 0)], [(0, 1, 2, 3, 4)], W if k % 2 else L2, 1))
        out.append(bx(0, q * 14, -0.1, 64.4, 0.4, 1.5, W, "B"))
    out = [both(s, 0.8) if len(s.F) == 1 else s for s in out]
    out += [bx(x, 0, -0.7, 0.6, 27, 0.7, M, "T") for x in range(-28, 29, 8)]
    for x in (-25, -7, 9, 25):  # braces at the posts
        out += [beam((x, y, -5), (x + s * 3.5, y, -0.3), 0.35, L2) for y in (-10.2, 10.2) for s in (-1, 1)]
    for x in range(-20, 21, 5):  # gates on the platform
        out += [bx(x, 3.6, -14.6, 0.25, 0.25, 3.2, D, "B"), bx(x + 1.6, 3.6, -12, 3, 0.18, 0.2, D)]
    return join(out)


def cups_floor():
    out = [lathe([(17.05, -0.4, GOLD), (17.05, 0.05, GOLD), (16.2, 0.06)], 24, smooth=1)]
    return join(out + [ring(4.4, 5, 20, 0, CREAM).turned("X", -90).at(0, 0, 0.04)] + [Shape([spot_on(6, k, 20, 0.03), spot_on(15, k - 0.35, 20, 0.03), spot_on(15, k + 0.35, 20, 0.03)], [(0, 1, 2)], M, 1) for k in range(20)])


def teacup():
    return join([lathe([(1.7, 0, GOLD), (2.0, 0.4, W), (3.0, 1.8, W), (3.2, 3.1, GOLD), (3.25, 3.5, L2), (2.9, 3.5, M), (2.6, 1.4, D), (0, 1.3)], 14), tube([(3.0, 0, 2.9), (4.4, 0, 2.9), (4.4, 0, 1.4), (2.7, 0, 1.2)], 0.24, 4, L2), lathe([(0.25, 1.3, K), (0.25, 2.6, GOLD), (0.9, 2.6, GOLD), (0.9, 2.8), (0, 2.8)], 8)])


def teapot():
    return join([lathe([(1.4, 0, GOLD), (2.4, 1, W), (2.7, 3, W), (2.0, 5, GOLD), (1.4, 5.4, W), (0.4, 6.2, GOLD), (0.5, 6.8), (0, 7.2)], 14), tube([(2.4, 0, 2), (4.0, 0, 3), (4.6, 0, 5)], [0.6, 0.4, 0.3], 6, W), tube([(-2.2, 0, 4.4), (-4.2, 0, 4.4), (-4.2, 0, 2), (-2.4, 0, 1.6)], 0.28, 5, L2)])


def arcade_bays(w):
    n = int(w // 10)
    return [(-w / 2 + (k + 0.5) * w / n, k) for k in range(n)], w / n


def arcade_front(w, h):
    bays, step = arcade_bays(w)
    out = [bx(0, -0.4, h - 1.2, w + 0.8, 1.4, 1.2, W, "K"), bx(0, -0.3, 12.6, w, 0.8, 1.0, L2, "K"), bx(0, -0.3, 0, w, 0.7, 1.4, M, "BK")]
    for k in range(len(bays) + 1):
        out += [bx(-w / 2 + k * step, -0.5, 0, 1.4, 1.2, h - 1.2, W, "BKT"), bx(-w / 2 + k * step, -0.7, 11.6, 2, 1.6, 1, L2, "K")]
    for x, k in bays:
        arch = [(x + 3.4 * math.cos(math.pi * j / 8), 8 + 3.4 * math.sin(math.pi * j / 8)) for j in range(9)]
        out += [beam((a[0], -0.4, a[1]), (b[0], -0.4, b[1]), 0.5, GOLD) for a, b in zip(arch, arch[1:])] + [bx(x + q * 3.4, -0.4, 1.4, 0.5, 0.6, 6.6, GOLD, "BK") for q in (-1, 1)]
        if k % 2:
            out += [bx(x, -0.3, 2 + 1.5 * j, 6.6, 0.2, 1.0, "#5e4e40", "K").turned("Y", 0) for j in range(4)]
        out += [quad(x - 1.6, 14.6, x + 1.6, 19.6, -0.1, PANE), bx(x, -0.4, 14, 4.2, 0.8, 0.5, W, "K"), bx(x, -0.25, 19.6, 4.2, 0.5, 0.6, L2, "K")]
    return join(out)


def arcade_glow(w, h):
    bays, _ = arcade_bays(w)
    rng, out = seed("arcade"), []
    for x, k in bays:
        if k % 2 == 0:
            arch = [(x + 3.1 * math.cos(math.pi * j / 8), -0.12, 8 + 3.1 * math.sin(math.pi * j / 8)) for j in range(9)]
            out.append(Shape([(x - 3.1, -0.12, 1.4), (x + 3.1, -0.12, 1.4)] + arch, [tuple(range(11))], rng.choice((W, "#b0a0a0", "#706868")), 1))
        out += bulb_row((x - 4, -1.1, 12.2), (x + 4, -1.1, 12.2), 1.6, 0.25, W, 0.3, rng)
    return join(out)


def cornice(w, d):
    """The rim of a flat roof; nothing of it stands higher than the roof"""
    out = []
    for y, l, turn in ((d / 2, w, 0), (d / 2, w, 180), (w / 2, d, 90), (w / 2, d, 270)):
        side = [bx(0, -0.45, -1, l + 1.8, 0.9, 0.95, W, "K"), bx(0, -0.25, -1.9, l + 0.8, 0.5, 0.9, L2, "KT")] + [bx(-l / 2 + 1.5 + 3 * k, -0.4, -2.6, 0.7, 0.7, 0.8, W, "KT") for k in range(int((l - 1) / 3))]
        out.append(join(side).at(0, -y).turned("Z", turn))
    return join(out)


def dodgem_floor():
    out = [bx(x, 0, -0.02, 0.12, 44, 0.03, K, "BFKLR") for x in range(-27, 28, 9)] + [bx(0, y, -0.02, 60, 0.12, 0.03, K, "BFKLR") for y in (-14, 0, 14)]
    out += [bx(0, q * 22.4, 0, 57, 0.7, 0.45, RED, "B") for q in (-1, 1)] + [bx(q * 30.4, 0, 0, 0.7, 41, 0.45, RED, "B") for q in (-1, 1)]
    return join(out)


def dodgem_roof():
    out, rng = [], seed("dodgems")
    for y, l, turn in ((26.2, 68, 0), (26.2, 68, 180), (34.2, 52, 90), (34.2, 52, 270)):
        side = [bx(0, 0, -2.6, l, 0.5, 4.8, W, "K")] + [bx(-l / 2 + 2 + 4 * k, -0.3, -2.2, 2.6, 0.2, 4, RED if k % 2 else NAVY, "BKT") for k in range(int(l / 4))]
        out.append(join(side).at(0, -y).turned("Z", turn))
    out += [bx(x, 0, -1.4, 0.4, 46, 0.5, M, "FK") for x in (-26, -20, 20, 26)] + [bx(0, y, -1.4, 60, 0.4, 0.5, M, "LR") for y in (-20, -13, 13, 20)]
    for k in range(9):  # sheets hanging in the hole
        x = -12 + 3 * k + rng.uniform(-1, 1)
        q = rng.choice((-1, 1))
        d = rng.uniform(2, 5)
        out.append(both(Shape([(x, q * 9, 0), (x + 2.4, q * 9, 0), (x + 1.6, q * (9 - d * 0.6), -d), (x + 0.2, q * (9 - d * 0.5), -d * 0.8)], [(0, 1, 2, 3)], L2, 1)))
    return join(out)


def dodgem_bulbs():
    rng, out = seed("dodgem_bulbs"), []
    for q in (-1, 1):
        for z in (-2.9, 2.5):
            out += bulb_row((-33, q * 26.7, z), (33, q * 26.7, z), 1.8, 0.3, W, 0.35, rng)
    return join(out)


def dodgem_chain():
    return join([bx(0, 0, 4.6, 27, 0.7, 0.7, W), bx(0, 0, 2, 0.2, 0.2, 2.8, W)] + [beam((-13 + 5.2 * k, 0, 4.7), (-10.4 + 5.2 * k, 0, 6.2), 0.2, L2) for k in range(5)] + [bx(0, 0, 6.1, 27, 0.4, 0.4, L2)])


def dodgem():
    out = [prism([(-2.3, -2.6), (-1.4, -3.4), (1.4, -3.4), (2.3, -2.6), (2.3, 2.6), (1.4, 3.4), (-1.4, 3.4), (-2.3, 2.6)], 0.2, 1.1, K, 0), hull([(-1.9, -3, 1.1), (1.9, -3, 1.1), (-2, 0, 1.1), (2, 0, 1.1), (-1.3, -2.6, 2.4), (1.3, -2.6, 2.4), (-1.7, -0.4, 2.8), (1.7, -0.4, 2.8)], W)]
    out += [bx(q * 1.8, 1.4, 1.1, 0.4, 3.2, 1.7, W, "B") for q in (-1, 1)] + [bx(0, 2.9, 1.1, 3.8, 0.6, 2.6, W, "B"), bx(0, 1.8, 1.1, 3, 1.4, 0.8, "#5a4038", "B"), bx(0, 3.3, 3, 0.18, 0.18, 9, D)]
    return join(out + [ball(0.35, "#d0c090").at(q * 1.1, -3.05, 1.9) for q in (-1, 1)] + [ring(0.45, 0.65, 8, 0, K).turned("X", 40).at(0, 0.1, 3)])


def tower_crown():
    out = [Shape([(3.2 * math.cos(a - 0.2), 3.2 * math.sin(a - 0.2), 0), (3.2 * math.cos(a + 0.2), 3.2 * math.sin(a + 0.2), 0), (4.6 * math.cos(a), 4.6 * math.sin(a), 7)], [(0, 1, 2), (0, 2, 1)], W, 1) for a in (TAU * k / 8 for k in range(8))]
    return join(out + [beam((0, 0, 0), (0, 0, 13.4), 0.5, "#806050")] + bulb_row((-6, -5.2, -1), (6, -5.2, -1), 1.5, 0.35) + bulb_row((-6, 5.2, -1), (6, 5.2, -1), 1.5, 0.35))


def carriage(wide, deep):
    """The seats of the drop tower; its floor is at 0"""
    out = [bx(0, 0, -1.6, wide, deep, 1.5, RED, "T"), bx(0, 0, -0.12, wide, deep, 0.12, "#8a8a88", "B"), bx(0, deep / 2 - 0.4, 0, 8, 0.6, 3.4, GOLD, "B")]
    return join(out + [bx(q * (wide / 2 - 0.3), 0, 0, 0.25, deep, 0.3, GOLD, "B") for q in (-1, 1)] + [bx(x, deep / 2 + 0.2, -2.6, 1, 0.6, 5, K) for x in (-2, 2)])


# The works ----------------------------------------------------------------------------------------------------------------------------------------
def scaffold_frame(w, d, levels, step):
    out = []
    for k in range(levels):
        z = k * step
        for y, l, turn in ((d / 2 - 0.6, w - 1.4, 0), (d / 2 - 0.6, w - 1.4, 180), (w / 2 - 0.6, d - 1.4, 90), (w / 2 - 0.6, d - 1.4, 270)):
            side = [beam((-l / 2, 0, z + 0.4), (l / 2, 0, z + step - 1), 0.28, L2), bx(0, 0, z + step - 1.5, l, 0.5, 0.6, W, "LR")]
            if (k + turn // 90) % 2:
                side.append(beam((l / 2, 0, z + 0.4), (-l / 2, 0, z + step - 1), 0.28, L2))
            if k == levels - 1:
                side += [bx(0, 0, z + step + 3, l, 0.2, 0.2, W, "LR")]
            out.append(join(side).at(0, -y).turned("Z", turn))
    return join(out)


def shed_front(w, h):
    n = int(w / 2)
    out = [bx(-w / 2 + (k + 0.5) * w / n, -0.1, 0.4, 0.35, 0.2, h - 1, L2, "BKT") for k in range(n)]
    g = min(5, w / 4)
    out += [quad(-g, 0, g, min(12, h - 3), -0.24, "#3a3e42"), bx(0, -0.35, min(12, h - 3), 2 * g + 1.4, 0.7, 0.7, W, "K")] + [bx(q * (g + 0.4), -0.35, 0, 0.7, 0.7, min(12, h - 3), W, "BK") for q in (-1, 1)]
    out += [bx(0, -0.32, 1 + 2.2 * k, 2 * g, 0.14, 0.2, K, "BKLR") for k in range(int(min(12, h - 3) / 2.2))]
    return join(out + [bx(0, -0.3, h - 0.9, w + 0.4, 0.6, 0.8, W, "K")])


def rails(points, frames, holes=0.0, key="rails"):
    """Rails, spine and sleepers along points; frames: (side, up) at each"""
    rng, out = seed(key, len(points), round(points[0][0])), []
    teal = lambda: rng.choice(("#5a8a80", "#4f7c74", "#4f7c74", "#6a6a58", "#7a5240"))
    at = lambda i, s, u: points[i] + frames[i][0] * s + frames[i][1] * u
    for s, u, r in ((-2.3, 0.3, 0.32), (2.3, 0.3, 0.32), (0, -1.8, 0.6)):
        for i in range(len(points) - 1):
            out.append(beam(at(i, s, u), at(i + 1, s, u), r * 1.45, teal()))
    for i in range(len(points)):
        if rng.random() < holes:
            continue
        side, up = frames[i]
        ahead = side.cross(up)
        m = Matrix((side, ahead, up)).transposed().to_4x4()
        m.translation = points[i]
        out.append(bx(rng.uniform(-0.2, 0.2), 0, -0.55, 6.2, 0.9, 0.5, rng.choice(("#6a5a4a", "#5a4c40", "#746450"))).by(m))
        out += [beam(at(i, q * 2.2, -0.4), at(i, 0, -1.8), 0.3, "#5a7a70") for q in (-1, 1)]
    return join(out)


def track_frames(run):
    out = []
    for i, (q, up, _) in enumerate(run):
        t = (B(run[min(i + 1, len(run) - 1)][0]) - B(run[max(i - 1, 0)][0])).normalized()
        u = B(up)
        side = t.cross(u).normalized()
        out.append((side, side.cross(t).normalized()))
    return out


def track_section(k):
    n = park_plan.SECTION
    for run in park_plan.track():
        count = (len(run) - 2) // n + 1
        if k < count:
            a, b = k * n, min((k + 1) * n, len(run) - 1)
            f = track_frames(run)
            return rails([B(q[0]) for q in run[a:b + 1]], f[a:b + 1], 0.07, k)
        k -= count


def coaster_braces(half):
    out, n = [], len(LEGS) // 2
    for a, b, c, d in LEGS[n:] if half else LEGS[:n]:
        a, b, c, d = B(a), B(b), B(c), B(d)
        out.append(beam(a, c, 0.8, W))
        for foot in (b, d):
            if foot.z > 90:
                out.append(bx(foot.x, foot.y, foot.z + 1, 3, 3, 1.2, "#8a8a84", "B"))
        low = max(b.z, 66)
        m = max(1, round((a.z - low) / 17))
        at = lambda p, q, z: p + (q - p) * ((z - p.z) / (q.z - p.z))
        for k in range(m):
            z0, z1 = low + (a.z - low) * k / m, low + (a.z - low) * (k + 1) / m
            out += [beam(at(a, b, z0 + 0.5), at(c, d, z1 - 0.5), 0.3, L2), beam(at(c, d, z0 + 0.5), at(a, b, z1 - 0.5), 0.3, L2)]
            if k:
                out.append(beam(at(a, b, z0), at(c, d, z0), 0.4, W))
    return join(out)


def coaster_car(front):
    out = [prism([(-3.9, -2.4), (3.9, -2.4), (3.9, 2.4), (-3.9, 2.4)], -1.7, -0.9, K, 0)]
    out += [bx(0, q * 2.2, -0.9, 7.6, 0.4, 1.7, W, "B") for q in (-1, 1)] + [bx(x, 0, -0.9, 0.6, 4.2, 2.7, "#5a4038", "B") for x in (-3.4, -0.2)] + [bx(x, 0, -0.9, 1.5, 4, 0.8, "#5a4038", "B") for x in (-2.2, 1.0)]
    out += [tube([(x, -1.8, -0.4), (x + 0.4, -1.8, 1.1), (x + 0.4, 1.8, 1.1), (x, 1.8, -0.4)], 0.14, 4, "#a8a8a0") for x in (-1.2, 2.0)]
    if front:
        out += [hull([(3.6, -2.4, -1), (3.6, 2.4, -1), (3.6, -2.2, 1.4), (3.6, 2.2, 1.4), (5.6, -1.4, -0.9), (5.6, 1.4, -0.9), (5.2, 0, 0.4)], W), ball(0.4, "#c8b880").at(5.2, -0.9, 0), ball(0.4, "#c8b880").at(5.2, 0.9, 0)]
    else:
        out.append(bx(3.6, 0, -0.9, 0.5, 4.4, 1.8, W, "B"))
    return join(out + [lathe([(0.55, -0.2, DARK), (0.55, 0.2, D), (0, 0.2)], 8).turned("X", 90 * q).at(x, q * 2.5, -1.7) for x in (-2.8, 2.8) for q in (-1, 1)])


def straight(length, holes):
    n = int(length / 3)
    P = [Vector((-length / 2 + length * k / n, 0, 0)) for k in range(n + 1)]
    return rails(P, [(Vector((0, 1, 0)), Vector((0, 0, 1)))] * (n + 1), holes, "straight")


def fallen_track():
    return straight(26, 0.35)


def spare_track():
    return straight(18, 0.1).at(0, 0, 2.2)


# The midway ----------------------------------------------------------------------------------------------------------------------------------------
def carousel_floor():
    out = [lathe([(19.05, -0.4, GOLD), (19.05, 0.05, GOLD), (18.4, 0.06)], 24, smooth=1)]
    return join(out + [Shape([spot_on(4.4, k + 0.03, 24, 0.03), spot_on(18.2, k + 0.03, 24, 0.03), spot_on(18.2, k + 0.97, 24, 0.03), spot_on(4.4, k + 0.97, 24, 0.03)], [(0, 1, 2, 3)], seed("floor", k).choice((L2, M, "#c0b8a8")), 1) for k in range(24)])


def carousel_core():
    out = [lathe([(5.4, 0, RED), (5.4, 1, GOLD), (4.3, 1.4)], 12, smooth=1), lathe([(4.3, 12, GOLD), (5.6, 13.6, RED), (5.6, 14.6, GOLD), (4.3, 15.2)], 12, smooth=1)]
    for k in range(12):
        s = join([quad(-0.85, 2.4, 0.85, 10.6, -4.06, ("#7a8a8c", "#93887a", "#6a7a80")[k % 3]), bx(0, -4.1, 10.6, 2, 0.4, 0.5, GOLD, "K"), bx(0, -4.1, 1.9, 2, 0.4, 0.5, GOLD, "K"), bx(-1.07, -4.15, 1.4, 0.3, 0.4, 10.6, GOLD, "BKT")])
        out.append(s.turned("Z", 30 * k + 15))
    return join(out)


def carousel_roof():
    out = [roof(21, 3, 11, 12, (RED, CREAM), valance=3), lathe([(20.4, -2.2, CREAM), (20.4, -0.2, GOLD), (20.9, 0)], 12, smooth=1)]
    out += [Shape([spot_on(20.95, k - 0.28, 12, -0.4), spot_on(20.95, k + 0.28, 12, -0.4), spot_on(21.6, k, 12, 3.2)], [(0, 1, 2), (0, 2, 1)], GOLD, 1) for k in range(12)]
    return join(out + [beam(spot_on(4, k, 12, -0.4), spot_on(20.4, k, 12, -0.8), 0.4, TIMBER) for k in range(12)])


def carousel_bulbs():
    rng, out = seed("carousel"), []
    for k in range(12):
        a, b = spot_on(21.5, k, 12, -1.2), spot_on(21.5, k + 1, 12, -1.2)
        if k != 4:
            out += bulb_row(a, b, 1.3, 0.3, W, 0.12, rng)
        out += bulb_row(spot_on(19.8, k, 12, 1.3), spot_on(4, k, 12, 11), 1.7, 0.28, W, 0.35, rng) + bulb_row(spot_on(5, k, 12, -1.4), spot_on(19.5, k, 12, -1.4), 2.4, 0.26, W, 0.3, rng)
    return join(out)


def horse(c, mane):
    """A carved horse in full gallop, heading +x, its pole through the saddle"""
    out = [ball(1, c).scaled(1.9, 0.75, 0.85), ball(1, c).scaled(0.9, 0.72, 0.95).at(1.2, 0, 0.1), hull([(1.3, -0.4, 0.2), (1.3, 0.4, 0.2), (2.0, -0.35, -0.1), (2.0, 0.35, -0.1), (2.3, -0.25, 1.9), (2.3, 0.25, 1.9), (2.9, -0.22, 1.7), (2.9, 0.22, 1.7)], c),
           hull([(2.2, -0.3, 1.6), (2.2, 0.3, 1.6), (2.3, -0.28, 2.3), (2.3, 0.28, 2.3), (3.7, -0.18, 1.3), (3.7, 0.18, 1.3), (3.5, -0.15, 0.95), (3.5, 0.15, 0.95)], c)]
    out += [hull([(1.0, -0.12, 0.8), (1.0, 0.12, 0.8), (2.1, -0.12, 2.5), (2.1, 0.12, 2.5), (1.5, 0, 2.1), (2.3, 0, 2.2)], mane), tube([(-1.8, 0, 0.3), (-2.7, 0, 0.4), (-3.1, 0, -0.9)], [0.3, 0.3, 0.05], 4, mane)]
    for y in (-0.42, 0.42):
        out += [tube([(1.4, y, -0.4), (2.6, y, -0.7 - y * 0.4), (2.3, y, -1.8)], [0.32, 0.2, 0.18], 4, c), tube([(-1.3, y, -0.3), (-1.7, y, -1.3), (-2.8, y, -1.7 + y * 0.3)], [0.4, 0.22, 0.18], 4, c)]
    return join(out + [bx(-0.1, 0, 0.55, 1.4, 1.3, 0.5, RED), bx(0, 0, -5, 0.22, 0.22, 19, GOLD, "BT")])


def horses():
    out = []
    for r, n in ((8.6, 6), (14, 10)):
        for k in range(n):
            if (r, k) in ((14, 3), (8.6, 4)):  # only a pole is left
                out.append(bx(*spot_on(r, k, n), 0.22, 0.22, 17.4, GOLD, "BT"))
                continue
            c = ("#c8c0b0", "#8a8078", "#b0a48c", "#6e625a", "#a8a4a0")[k % 5]
            m = Matrix.Rotation(TAU * k / n, 4, "Z") @ Matrix.Translation((r, 0, 4.4 + 1.4 * math.sin(k * 2.1))) @ Matrix.Rotation(math.radians(90), 4, "Z")
            out.append(horse(c, ("#4a3a30", "#8a7a60")[k % 2]).by(m))
    top = [bx(*spot_on(16.4, k + 0.5, 4, 17.2), 0.1, 0.1, 0.1, GOLD) for k in range(4)]  # so that its middle is the axle
    return join(out + top + [bx(q * 17.3, 0, 0, 0.1, 0.1, 0.1, GOLD) for q in (-1, 1)] + [bx(0, q * 17.3, 0, 0.1, 0.1, 0.1, GOLD) for q in (-1, 1)])


def flag():
    return join([bx(0, 0, 0, 0.3, 0.3, 6.6, D), both(Shape([(0, 0, 6.2), (3, 0.6, 5.6), (5.6, -0.2, 5.2), (4.2, 0.3, 4.6), (5, 0, 3.6), (2.6, 0.5, 3.2), (0, 0, 3)], [(0, 1, 2, 3, 4, 5, 6)], W, 1))])


def ring_kerb():
    out = [lathe([(15, 0, W), (15, 0.35, "#c8b890"), (13.6, 0.35, W), (13.6, 0)], 24, smooth=1)]
    return join(out + [bx(0, -18.5 - 2.6 * j, 0.1 + 0.05 * j, 9 + 2 * j, 1.2, 0.35 + 0.05 * j, TIMBER, "B").turned("Z", a) for a in (30, 90, 150, 210, 270, 330) for j in range(2)])


def tent():
    # the game's angles run the other way round: side k there is side 11 - k here
    out = [roof(31, 3, 24, 12, (RED, CREAM), skip=(8, 3), valance=3.2, seed_=1)]
    out += [beam(spot_on(31, k, 12, 0.1), spot_on(3, k, 12, 24.1), 0.35, TIMBER) for k in range(12)]
    out += [beam(spot_on(31, k, 12, 0), spot_on(39, k, 12, -16.8), 0.14, K, 3) for k in range(12) if k not in (0, 3, 6, 9)]
    rng = seed("walls")
    for k in range(12):  # what is left of its walls
        if k in (1, 5, 10):
            a, b = spot_on(30.2, k + 0.03, 12), spot_on(30.2, k + 0.45, 12)
            out.append(both(Shape([(a[0], a[1], -17), (b[0], b[1], -13 + rng.uniform(-2, 3)), (b[0], b[1], 0), (a[0], a[1], 0)], [(0, 1, 2, 3)], RED if k % 2 else CREAM, 1)))
    return join(out)


def helter():
    out, n = [], 11
    for k in range(n):
        out.append(lathe([(6.12, 4 * k, RED if k % 2 else CREAM), (6.12, 4 * k + 4)], 16, smooth=60))
    out += [bx(0, -6.2, 0, 3.6, 0.6, 8, DARK, "BK"), bx(0, -6.3, 8, 4.8, 0.9, 0.8, GOLD, "K")] + [bx(q * 2.1, -6.3, 0, 0.6, 0.8, 8, GOLD, "BK") for q in (-1, 1)]
    for k in range(5):
        out.append(join([quad(-0.9, 0, 0.9, 2.8, -6.35, PANE), bx(0, -6.4, 2.8, 2.4, 0.4, 0.4, GOLD), bx(0, -6.4, -0.4, 2.4, 0.5, 0.4, GOLD)]).at(0, 0, 14 + 6 * k).turned("Z", 70 * k))
    return join(out + [lathe([(8.5, 43, GOLD), (8.6, 44.3)], 16)] + [beam((8.3 * math.cos(a), 8.3 * math.sin(a), 47.4), (8.3 * math.cos(b), 8.3 * math.sin(b), 47.4), 0.25, GOLD) for a, b in ((TAU * k / 12, TAU * (k + 1) / 12) for k in range(1, 12))])


def chute_rails():
    n, turns, out = 80, 2.75, []
    P = lambda k, r, up: (r * math.cos(TAU * turns * k / n), -r * math.sin(TAU * turns * k / n), 42.6 - 41.4 * k / n + up)
    for k in range(n):
        a, b, c, d = P(k, 12.2, -0.3), P(k + 1, 12.2, -0.3), P(k + 1, 12.5, 1.5), P(k, 12.5, 1.5)
        out.append(both(Shape([a, b, c, d], [(0, 1, 2, 3)], W if (k // 4) % 2 else "#6a5a4a", 1), 0.8))
        if k % 6 == 0:
            out.append(beam(P(k, 12, -0.6), P(k, 6, -5), 0.3, D))
    return join(out)


def helter_roof():
    return roof(9.4, 1.5, 9, 8, (RED, CREAM), valance=1.8)


def striker():
    out = [bx(0, -0.2, 0, 3.4, 0.5, 27, CREAM, "BK"), bx(0, -0.5, 1, 0.5, 0.3, 24, DARK, "BK"), bx(0, -2.6, 0, 5, 5, 1, RED, "B"), lathe([(1.2, 1, K), (1.2, 1.5, D), (0, 1.5)], 10).at(0, -3.4)]
    out += [bx(-1.1, -0.5, 4 + 3 * k, 0.9, 0.2, 0.4, c, "K") for k, c in enumerate((NAVY, MOSS, MOSS, GOLD, GOLD, RED, RED))]
    out += [ball(1.3, GOLD, 2).scaled(1, 0.8, 1).at(0, -0.6, 26.4), beam((2.2, -4, 0.2), (1.4, -1, 5.6), 0.25, TIMBER), bx(2.3, -4.2, 0, 1.6, 1.0, 1.0, "#6a4a34")]
    return join(out)


def gate_tower():
    out = []
    for k in range(4):
        s = [bx(-5.7, -6.1, 0, 1, 0.5, 34, CREAM, "BKT"), bx(5.7, -6.1, 0, 1, 0.5, 34, CREAM, "BKT"), bx(0, -6.4, 32.4, 13.4, 1.0, 1.5, GOLD, "K"), bx(0, -6.2, 17, 12, 0.6, 0.9, GOLD, "K"), quad(-1.8, 21, 1.8, 28, -6.1, PANE), bx(0, -6.3, 20.2, 4.8, 0.7, 0.7, CREAM, "K")]
        s += [quad(-4.6 + 2.3 * j, 1.5, -3.45 + 2.3 * j, 16.4, -6.07, RED) for j in range(4)]
        out.append(join(s).turned("Z", 90 * k))
    return join(out)


def gate_roof():
    return roof(7, 1, 14, 6, (RED, CREAM), valance=1.6)


def disc(r, n, y, c, squash=1.0, x=0.0, z=0.0):
    return Shape([(x + r * math.cos(TAU * k / n), y, z + r * squash * math.sin(TAU * k / n)) for k in range(n)], [tuple(range(n))], c, 1)


def clown():
    """The face over the gate: 28 across, its middle at 0. Grinning, and coming apart."""
    out, n = [], 28
    face = "#b8b0a2"
    out.append(disc(14, n, -0.2, face))
    for k in range(n):
        a, b = TAU * k / n, TAU * (k + 1) / n
        out.append(Shape([(14 * math.cos(a), -0.2, 14 * math.sin(a)), (14 * math.cos(a), 3.2, 14 * math.sin(a)), (14 * math.cos(b), 3.2, 14 * math.sin(b)), (14 * math.cos(b), -0.2, 14 * math.sin(b))], [(0, 1, 2, 3), (3, 2, 1, 0)], M, 1))
    for q in (-1, 1):
        out += [Shape([(q * 5 + x, -0.35, z) for x, z in ((0, 11), (-2.4, 4), (0, -2.4), (2.4, 4))], [(1, 2, 3, 0)], NAVY, 1), disc(2.3, 14, -0.5, "#d0c8b8", 1.15, q * 5, 4), ring(2.2, 2.6, 14, -0.55, K).at(q * 5, 0, 4)]
        out += [disc(2.2, 12, -0.4, "#9a4a48", 0.8, q * 9.4, -3), beam((q * 2.6, -0.6, 8.8), (q * 8, -0.6, 9.8), 0.6, K)]
        for x, z, r in ((14, 3, 4), (16, -1.5, 3.4), (14.5, 7.5, 3.6), (17, 3.8, 3)):
            out.append(ball(r, "#8a3f2a", 1).scaled(1, 0.55, 1).at(q * x, 1.4, z))
    mouth = [(-9, -4.5), (-6.5, -9.2), (0, -11.6), (6.5, -9.2), (9, -4.5), (5, -6.4), (0, -7), (-5, -6.4)]
    out.append(Shape([(x, -0.45, z) for x, z in mouth], [tuple(range(8))], RED, 1))
    inner = [(-7.4, -6), (-5.4, -8.6), (0, -10.6), (5.4, -8.6), (7.4, -6), (4.4, -7.3), (0, -7.9), (-4.4, -7.3)]
    out.append(Shape([(x, -0.55, z) for x, z in inner], [tuple(range(8))], "#1a1214", 1))
    top = [(-7.4, -6), (-4.4, -7.3), (0, -7.9), (4.4, -7.3), (7.4, -6)]
    for k in range(9):
        t = (k + 0.5) / 9 * 4
        i = min(3, int(t))
        x, z = (top[i][j] + (top[i + 1][j] - top[i][j]) * (t - i) for j in (0, 1))
        if k not in (2, 6):
            out.append(Shape([(x - 0.6, -0.65, z + 0.1), (x - 0.35, -0.65, z - 1.5), (x + 0.35, -0.65, z - 1.5), (x + 0.6, -0.65, z + 0.1)], [(0, 1, 2, 3)], "#c0b490", 1))
    out += [ball(2.5, "#a03430", 2).at(0, -1.2, -1.2), lathe([(5, 13, NAVY), (4.4, 14, NAVY), (0.3, 24, NAVY), (0, 24)], 8).turned("Y", 10).at(-1, 1.4, 0), ball(1.2, GOLD).at(3.4, 1.4, 23.4)]
    for a, b in (((-11, 5), (-7.6, 9)), ((-7.6, 9), (-8.4, 12)), ((3, -3), (6, 1)), ((9, 7), (12, 2)), ((10.4, -7), (7.6, -11))):  # cracks
        out.append(beam((a[0], -0.25, a[1]), (b[0], -0.25, b[1]), 0.2, K, 3))
    return join(out)


def clown_glow():
    rng = seed("clown")
    out = [disc(0.95, 8, -0.7, W, 1, q * 5, 3.8) for q in (-1, 1)]
    for k in range(40):
        a = TAU * k / 40
        if rng.random() > 0.3:
            out.append(bx(13.2 * math.cos(a), -0.4, 13.2 * math.sin(a) - 0.3, 0.6, 0.4, 0.6, "#ffb080"))
    return join(out + [disc(0.9, 8, -0.7, W, 1, 13.2, 0).scaled(0.01, 1, 0.01)])


def bandstand():
    out = [roof(14, 1.5, 8, 8, ("#7a8078", "#5e6660"), valance=1.6).at(0, 0, 13.5), lathe([(12.05, -0.5, CREAM), (12.05, 0.02, CREAM), (11.4, 0.03)], 8 * 3, smooth=1)]
    for k in range(8):
        if k in (0, 2, 4, 6):
            a, b = spot_on(11.4, k + 0.5, 8), spot_on(11.4, k + 1.5, 8)
            a, b = Vector(a), Vector(b)
            out += [beam(a + Vector((0, 0, z)), b + Vector((0, 0, z)), 0.25, CREAM) for z in (0.8, 3)] + [bx(*(a + (b - a) * (j / 6)), 0.18, 0.18, 3, CREAM, "BT") for j in range(1, 6)]
    return join(out)


def swing_top():
    out = [lathe([(2.6, -8, GOLD), (5, -5, RED), (9, -1.6, CREAM), (13.2, 0, GOLD), (13.4, 1.4, RED), (13.4, 3.2, GOLD), (12.9, 3.3)], 16, smooth=1)]
    out += [lathe([(2.6, z, c), (2.6, z + 6)], 10) for z, c in ((-36, RED), (-24, CREAM), (-16, RED))] + [Shape([spot_on(13.42, k - 0.3, 16, 0.4), spot_on(13.42, k + 0.3, 16, 0.4), spot_on(13.42, k, 16, 2.8)], [(0, 1, 2)], CREAM, 1) for k in range(16)]
    return join(out + [lathe([(3, 6, GOLD), (0, 10)], 8), bx(0, 0, 3, 0.8, 0.8, 4, GOLD)])


def swing_bulbs():
    rng, out = seed("swing"), []
    for k in range(48):
        if rng.random() > 0.22:
            x, y, _ = spot_on(13.6, k, 48)
            out.append(bx(x, y, -0.5, 0.55, 0.55, 0.55, W))
    for k in range(16):
        out += bulb_row(spot_on(4.6, k, 16, -5.6), spot_on(12.4, k, 16, -0.7), 1.8, 0.25, W, 0.3, rng)
    return join(out + [bx(*spot_on(13.6, k, 4, -0.5), 0.55, 0.55, 0.55, W) for k in range(4)])


def chairs():
    rng, out = seed("chairs"), []
    for k in range(16):
        x, y, _ = spot_on(12.4, k, 16)
        low = -20 if k % 4 == 0 or rng.random() > 0.25 else -rng.uniform(8, 14)
        for q in (-0.6, 0.6):
            t = Vector((-y, x, 0)).normalized() * q
            out.append(beam((x + t.x, y + t.y, 0), (x * 1.04 + t.x, y * 1.04 + t.y, low + 3), 0.09, D, 3))
        if low == -20:
            s = join([bx(0, 0, 0, 1.5, 1.5, 0.25, RED), bx(0, 0.7, 0.2, 1.5, 0.2, 1.7, RED)] + [bx(d, 0, 0.2, 0.12, 0.12, 2.9, IRON) for d in (-0.65, 0.65)])
            out.append(s.by(Matrix.Translation((x * 1.04, y * 1.04, low)) @ Matrix.Rotation(TAU * k / 16, 4, "Z")))
    return join(out)


# The haunted house ------------------------------------------------------------------------------------------------------------------------------------
def frame_round(x0, x1, z0, z1, c=W, broken=True):
    """Woodwork round an opening, and what is left of the panes in it"""
    out = [bx(q, -0.2, z0, 0.6, 0.7, z1 - z0, c, "BT") for q in (x0 - 0.2, x1 + 0.2)] + [bx((x0 + x1) / 2, -0.35, z1, x1 - x0 + 2, 1.0, 0.9, c), bx((x0 + x1) / 2, -0.35, z0 - 0.6, x1 - x0 + 1.8, 1.0, 0.6, c)]
    if broken:
        out += [both(Shape([(x0, 0.2, z0), (x0 + 1.6, 0.2, z0), (x0, 0.2, z0 + 3)], [(0, 1, 2)], "#7a94a0", 1)), both(Shape([(x1, 0.2, z1), (x1 - 2, 0.2, z1), (x1, 0.2, z1 - 2.6)], [(0, 1, 2)], "#7a94a0", 1))]
    return out


def house_front(back):
    """One long side, 52 wide, 30 high. Its openings are those of park_plan.west."""
    door, windows = ((-17, -8), ((11, 18), (-18, -11))) if back else ((-5, 5), ((-20, -13), (6, 12)))
    out = [bx(0, -0.3, 28.6, 55, 1.6, 1.4, W, "K"), bx(0, -0.15, 13.6, 52, 0.7, 1.0, L2, "K")] + [bx(x, -0.1, 0, 1.2, 0.5, 28.6, W, "BKT") for x in (-25.4, 25.4)]
    out += [bx(-24 + 3 * k, -0.7, 27.4, 0.5, 1.2, 1.2, W, "KT") for k in range(17)]
    out += frame_round(door[0], door[1], 0, 10 if back else 11, W, False)
    for a, b in windows:
        out += frame_round(a, b, 15, 25)
        out += [bx(a - 1.6, -0.1, 15, 2, 0.3, 10, D, "K"), bx(b + 1.6, -0.1, 14.4, 2, 0.3, 10, D, "K").turned("Y", 5 if back else -4)]
    if not back:  # a porch roof that has given up on one side
        out += [bx(0, -3, 0, 15, 5.6, 0.5, D).turned("Y", -4).at(0, 0, 12.4), beam((-6.6, -5, 0), (-6.6, -5, 12), 0.6, L2), beam((6.6, -5, 0), (5.6, -5, 12), 0.6, L2)]
    return join(out)


def tower_dress():
    out = []
    for k in range(4):
        s = [bx(q * 6.8, -7.1, 0, 0.9, 0.5, 55, W, "BKT") for q in (-1, 1)] + [bx(0, -7.2, z, 14.4, 0.7, 0.9, L2, "K") for z in (14, 29, 46)] + [bx(-6 + 2.4 * j, -8, 54, 0.6, 1.8, 1.8, W, "KT") for j in range(6)]
        s += [bx(0, -8.9, 60.6, 18, 0.3, 0.3, W)] + [bx(-8.8 + 2.2 * j, -8.9, 57.6, 0.24, 0.24, 3, W, "BT") for j in range(9) if (j + k) % 5]
        out.append(join(s).turned("Z", 90 * k))
    return join(out)


def witch_hat():
    r = [(7.6, 0, W), (6.8, 1.2, L2), (3.2, 9, W), (1.2, 18, L2), (0.15, 27, W), (0, 27.2)]
    s = lathe(r, 4, phase=TAU / 8, smooth=1)
    s.V[:, 0] += (s.V[:, 2] / 27) ** 2 * 2.4  # crooked
    return s


def house_window():
    out = [bx(q * 1.9, -0.3, -3.6, 0.6, 0.6, 7.2, W, "K") for q in (-1, 1)] + [bx(0, -0.4, 3.4, 5.4, 0.9, 0.8, W, "K"), bx(0, -0.5, -4.2, 5.2, 1.1, 0.7, W, "K"), bx(0, -0.25, -3.6, 0.25, 0.3, 7.2, D), bx(0, -0.25, 0, 3.6, 0.3, 0.25, D)]
    return join(out + [bx(0.4, -0.45, 1.4, 4.8, 0.2, 0.8, TIMBER).turned("Y", 14), bx(-0.2, -0.45, -2.2, 4.8, 0.2, 0.8, TIMBER).turned("Y", -9)])


def house_pane():
    return join([quad(-1.7, 0, 0, 3.4, -0.1), quad(0, -3.5, 1.7, 3.4, -0.1, L2), quad(-1.7, -3.5, 0, 0, -0.1, "#808080")])


def grave(kind):
    if kind == 0:
        s = join([bx(0, 0, 0, 2.6, 0.7, 3, W, "B"), lathe([(1.3, -0.35, W), (1.3, 0.35, W), (0, 0.35)], 12).turned("X", 90).at(0, 0, 3), disc(1.3, 12, -0.35, W, 1, 0, 3)])
    elif kind == 1:
        s = join([bx(0, 0, 0, 0.7, 0.6, 5.2, W, "B"), bx(0, 0, 3.4, 2.8, 0.6, 0.7, W), bx(0, 0, 0, 1.8, 1.6, 0.8, L2, "B")])
    else:
        s = join([bx(0, 0, 0, 2.4, 0.8, 3.6, L2, "B"), hull([(-1.4, -0.5, 3.6), (1.4, -0.5, 3.6), (-1.4, 0.5, 3.6), (1.4, 0.5, 3.6), (0, 0, 4.8)], W)])
    return s.turned("Y", (kind - 1) * 6) + bx(0, -2.4, 0, 2.6, 4, 0.3, "#8a8068", "B")


def ghost_front():
    """28 wide, 20 high: a painted ghost whose mouth is the way in"""
    wood = "#6a6670"
    out = [bx(-13 + 2 * k, -0.15, 0, 1.9, 0.3, 19.4 - (k % 3) * 0.5, seed("ghost", k).choice((wood, "#5e5a66", "#75707a")), "BK") for k in range(14)]
    P = [(-9, 0), (-9, 8), (-7.4, 14), (-3.4, 18), (0, 19), (3.4, 18), (7.4, 14), (9, 8), (9, 0), (6.6, 1.6), (4.8, 0), (-4.8, 0), (-6.6, 1.6)]
    out.append(Shape([(x, -0.45, z) for x, z in P], [tuple(range(len(P)))[::-1]], "#a8b4b0", 1))
    out += [disc(3.6, 14, -0.6, "#121416", 1.25, 0, 4.4), disc(1.7, 12, -0.6, "#15181a", 1.4, -3.6, 12.6), disc(1.7, 12, -0.6, "#15181a", 1.4, 3.6, 12.6)]
    out += [bx(q * 1.4, -2.6, 0, 0.3, 5, 0.3, "#8a8a84", "B") for q in (-1, 1)] + [bx(0, -0.8 - 1.1 * k, 0, 4.2, 0.6, 0.18, TIMBER, "B") for k in range(5)]
    return join(out)


def ghost_eyes():
    return join([disc(0.65, 8, -0.75, W, 1, q * 3.6, 12) for q in (-1, 1)] + [bx(-11.5 + 23 * k / 14, -0.6, 19.2, 0.5, 0.4, 0.5, W) for k in range(15) if k not in (3, 4, 9)])


# Green things and litter ---------------------------------------------------------------------------------------------------------------------------------
def tree(kind):
    """Dead, or nearly"""
    rng, out = seed("tree", kind), []
    if kind == 2:  # a pine
        out.append(tube([(0, 0, 0), (0.2, 0, 14), (0, 0.2, 30)], [1.0, 0.7, 0.1], 6, "#b0a090"))
        for k in range(6):
            z, r = 8 + 3.7 * k, 7.4 - 1.05 * k
            s = lathe([(r, z - 1.6, "#6f8a70"), (r * 0.35, z + 2.6, "#7d9a78"), (0, z + 4.2)], 7, phase=rng.uniform(0, 1), smooth=1)
            s.V[:, 2] += np.array([rng.uniform(-0.7, 0.7) for _ in s.V])
            out.append(both(s, 0.5))
        return join(out)
    lean = rng.uniform(-1.5, 1.5)
    trunk = [(0, 0, 0), (lean * 0.3, 0.2, 7), (lean, -0.5, 13), (lean * 1.4, 0.3, 19)]
    out.append(tube(trunk, [1.4, 0.95, 0.7, 0.35], 6, W))
    out += [tube([(0, 0, 0.9), (2.4 * math.cos(a), 2.4 * math.sin(a), 0)], [0.6, 0.1], 4, W, cap=False) for a in (0.4, 2.3, 4.4)]
    for k in range(9):
        z = rng.uniform(7, 18)
        a, up, l = TAU * k * 0.382, rng.uniform(0.35, 0.9), rng.uniform(5, 9) * (1.3 - z / 24)
        s = Vector((lean * z / 15, 0, z))
        d = Vector((math.cos(a), math.sin(a), up))
        m, e = s + d * l * 0.55, s + d * l + Vector((0, 0, rng.uniform(-0.5, 1.6)))
        out.append(tube([s, m, e], [0.42, 0.26, 0.05], 4, L2, cap=False))
        for _ in range(2):
            f = Vector((math.cos(a + rng.uniform(-1.2, 1.2)), math.sin(a + rng.uniform(-1.2, 1.2)), rng.uniform(0.1, 0.9)))
            out.append(tube([m, m + f * l * 0.45], [0.2, 0.04], 3, L2, cap=False))
        if kind == 1:  # some leaves are left
            out.append(both(hull([e + Vector((rng.uniform(-2, 2), rng.uniform(-2, 2), rng.uniform(-1, 1.2))) for _ in range(8)], rng.choice(("#8a8a58", "#7a8254", "#96804e"))), 0.8))
    return join(out)


def grass(kind):
    rng, out = seed("grass", kind), []
    for _ in range(16):
        x, y, a = rng.gauss(0, 1.3), rng.gauss(0, 1.3), rng.uniform(0, TAU)
        h, w = rng.uniform(1.2, 3.4), rng.uniform(0.14, 0.3)
        dx, dy = math.cos(a) * w, math.sin(a) * w
        l = (rng.uniform(-1, 1), rng.uniform(-1, 1))
        out.append(both(Shape([(x - dx, y - dy, 0), (x + dx, y + dy, 0), (x + l[0], y + l[1], h)], [(0, 1, 2)], rng.choice((W, L2, "#c8c0a0")), 1), 0.9))
    return join(out)


def bench():
    out = [bx(0, -0.2 + 0.62 * k, 1.8, 6, 0.5, 0.18, W if k else L2) for k in (-1, 0, 1)] + [bx(0, 0.85, 2.5 + 0.7 * k, 6, 0.16, 0.5, W) for k in range(1 + 1)]
    return join(out + [bx(x, 0, 0, 0.3, 1.8, 1.8, K, "B") for x in (-2.5, 2.5)] + [bx(x, 0.95, 1.8, 0.3, 0.16, 2.2, K) for x in (-2.5, 2.5)])


def bin():
    return join([lathe([(1.0, 0, W), (1.25, 3.2, L2), (1.3, 3.4, D), (1.05, 3.4, K), (0, 2.8)], 9), ball(0.5, "#b8b0a0").at(0.3, 0.2, 3.1), bx(1.8, -0.8, 0, 0.7, 0.5, 0.4, "#c0b8a8"), bx(1.5, 0.9, 0, 0.5, 0.8, 0.2, "#a07060")])


def fence():
    rng, out = seed("fence"), [bx(x, 0, 0, 0.5, 0.5, 4.4, W, "B") for x in (-4.8, 0, 4.8)]
    out += [beam((-4.8, -0.3, 1.2), (4.8, -0.3, 1.2), 0.3, L2), beam((-4.8, -0.3, 3.2), (4.8, -0.3, 2.6), 0.3, L2)]
    return join(out + [bx(-4.3 + 0.95 * k, -0.45, 0.2, 0.7, 0.16, rng.uniform(2.4, 4.4), rng.choice((W, L2, M))).turned("Y", rng.uniform(-6, 6)) for k in range(10) if rng.random() > 0.3])


def litter():
    rng, out = seed("litter"), []
    for k in range(9):
        c = rng.choice(("#a89a80", "#8a5a50", "#6a7a80", "#b0a890", "#9a8a50"))
        out.append(bx(0, 0, 0, rng.uniform(0.4, 1.1), rng.uniform(0.4, 0.9), 0.06, c, "B").turned("Z", rng.uniform(0, 180)).at(rng.uniform(-3, 3), rng.uniform(-3, 3), 0.02))
    return join(out + [ball(0.7, "#8a4a44").at(1.6, 0.6, 0.65), lathe([(0.35, 0, CREAM), (0.45, 1.0, RED), (0.36, 1.0, DARK), (0, 0.8)], 7).turned("X", 82).at(-1.4, -0.8, 0.4)])


def poster():
    """A board with the programme of a summer long gone"""
    out = [bx(x, 0.1, 0, 0.35, 0.35, 6.4, TIMBER, "B") for x in (-2, 2)] + [bx(0, 0, 1.8, 4.2, 0.24, 4.6, TIMBER)]
    out += [quad(-1.8, 2.1, 0.1, 5.9, -0.16, "#a8946a"), quad(-1.6, 4.5, -0.1, 5.7, -0.18, RED), quad(0.3, 3.2, 1.8, 6, -0.16, "#6a8a88"), disc(0.55, 10, -0.18, GOLD, 1, 1.05, 4.9), quad(0.5, 2, 1.7, 2.9, -0.17, CREAM)]
    return join(out + [bx(-0.75, -0.2, 2.5 + 0.45 * k, 1.3, 0.02, 0.16, K, "BKLRT") for k in range(4)])


# What moves, and what hangs in the sky -----------------------------------------------------------------------------------------------------------------------
def airship():
    """An old balloon: its ropes hold a platform"""
    out = [lathe([(2.6, 2, GOLD), (3.0, 3.4)], 12)]
    for k in range(12):
        c = (W, "#d8d0c0", "#707070")[k % 3]
        prof = [(3, 3.4), (7.6, 9), (9.6, 15), (8.6, 21), (5, 24.6), (0, 25.6)]
        for (r0, z0), (r1, z1) in zip(prof, prof[1:]):
            a, b, e, d = spot_on(r0, k, 12, z0), spot_on(r0, k + 1, 12, z0), spot_on(r1, k + 1, 12, z1), spot_on(r1, k, 12, z1)
            out.append(Shape([a, b, e] if r1 == 0 else [a, b, e, d], [(0, 1, 2) if r1 == 0 else (0, 1, 2, 3)], c, 40))
    out += [lathe([(9.75, 14.4, GOLD), (9.75, 15.6)], 12), Shape([(-2, -9.5, 11), (0.6, -9.7, 11.4), (0.2, -9.9, 13.6), (-1.8, -9.8, 13.2)], [(0, 1, 2, 3)], "#a89060", 1)]
    return join(out + [beam(spot_on(3, k, 6, 3.4), spot_on(3.2, k, 6, 2), 0.14, K, 3) for k in range(6)])


def swan_boat(wide, deep):
    """A pleasure boat shaped like a swan, its deck at 0. It swims along +z and back."""
    white = "#a8a498"
    out = [bx(0, 0, -0.5, wide, deep, 0.5, "#6a5a48", "B"), prism([(-wide / 2, -deep / 2 + 3), (-wide / 4, -deep / 2), (wide / 4, -deep / 2), (wide / 2, -deep / 2 + 3), (wide / 2, deep / 2 - 3), (wide / 4, deep / 2), (-wide / 4, deep / 2), (-wide / 2, deep / 2 - 3)], -6, -0.5, white, 0)]
    y = -deep / 2 + 0.6
    out += [tube(smooth_path([(0, y, -1), (0, y - 1.6, 2.4), (0, y + 0.4, 5), (0, y - 1, 7.4), (0, y - 2.6, 7)], 3), 0.8, 6, white), ball(1.1, white).at(0, y - 2, 7.2), lathe([(0.5, 0, "#a06030"), (0, 1.8)], 6).turned("X", 100).at(0, y - 2.9, 7.1)]
    for q in (-1, 1):
        out.append(both(Shape([(q * wide / 2, y + 3, -1), (q * (wide / 2 + 0.6), y + 9, -1), (q * (wide / 2 + 1.2), y + 13.5, 2.6), (q * (wide / 2 + 0.4), y + 8, 2.2), (q * wide / 2, y + 4, 1.4)], [(0, 1, 2, 3, 4)], white, 1)))
    return join(out)


def hills(k):
    """A third of the country round the lake: black hills with pines on them, and far pylons. (hills, lights)"""
    rng, out, lights = seed("hills", k), [], []
    for r, n, low, high, tone in ((400, 14, 10, 34, "#4a5a58"), (560, 12, 40, 85, "#5a6c70"), (760, 10, 80, 150, "#6c8088")):
        P = [(TAU / 3 * i / n, r * rng.uniform(0.96, 1.05), rng.uniform(low, high) if 0 < i < n else (low + high) / 2) for i in range(n + 1)]
        for (a, d, h), (b, e, g) in zip(P, P[1:]):
            u, v = (d * math.cos(a), d * math.sin(a)), (e * math.cos(b), e * math.sin(b))
            out.append(Shape([(v[0], v[1], -2), (u[0], u[1], -2), (u[0] * 1.06, u[1] * 1.06, h), (v[0] * 1.06, v[1] * 1.06, g)], [(0, 1, 2, 3)], tone, 1))
        for _ in range(int(150 * 400 / r)):
            i = rng.randrange(n)
            t, down = rng.random(), rng.random()
            (a, d, h), (b, e, g) = P[i], P[i + 1]
            c, q, z = a + (b - a) * t, (d + (e - d) * t) * (1 + 0.06 * down), (h + (g - h) * t) * down
            s = rng.uniform(16, 34) * (r / 400) ** 0.6
            turn = Matrix.Rotation(c, 4, "Z") @ Matrix.Translation((q - 1, 0, z - 2)) @ Matrix.Rotation(math.radians(-90), 4, "Z")
            out += [Shape([(-s * w, 0, s * f), (s * w, 0, s * f), (0, 0, s * (f + 0.5))], [(0, 1, 2)], (rgb(tone) * 0.72), 1).by(turn) for w, f in ((0.2, 0), (0.14, 0.32))]
    for _ in range(12):
        a, r = rng.uniform(0, TAU / 3), 396
        lights.append(quad(-1, 0, 1, 2, 0).by(Matrix.Rotation(a, 4, "Z") @ Matrix.Translation((r - 6, 0, rng.uniform(6, 14))) @ Matrix.Rotation(math.radians(-90), 4, "Z")))
    return join(out), join(lights)
