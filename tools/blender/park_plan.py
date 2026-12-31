"""python tools/blender/park_plan.py

The plan of Hollowmere, the abandoned amusement park: every ride, stall, lamp and tree, in studs and in Roblox's axes (y up, +z
south, paths at y = 100). Plain Python, no Blender needed. Works like city_plan.py, whose Plan it builds on:
  src/shared/Layouts/Park.json   what the game has to know (written when this file is run)
  Plan.solids, Plan.props        what tools/blender/park.py turns into the model, with the pieces from park_pieces.py

The shape of it: a round island under a giant wheel that has rusted fast, a sunken lake all round it, and behind that a ring of
grounds: coaster station (north), works (east), midway and gate (south), haunted house (west). The rollercoaster runs round all of it.
The hook takes whatever is solid within 75 studs, so the wheel, the track and the tents have bodies where one sees steel or cloth.
"""
import math, os, random, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import city_plan
from city_plan import Plan, TOP, WATER, BED, SOUTH, EAST, NORTH, WEST, STEEL, DECK, CONCRETE, STONE, AMBER, ROOT

RED, CREAM, YELLOW, BLUE, PURPLE, TEAL = "#8a3a32", "#b8a988", "#a8863a", "#3d6078", "#66507a", "#3f7068"
RUST, WOOD, PAINT = ("CorrodedMetal", "#6e4434"), ("WoodPlanks", "#5c4b3b"), ("Metal", "#4a4f54")
TRACK = ("Metal", TEAL)
TURF, EARTH = ("Grass", "#46503a"), ("Slate", "#3b3a36")
MINT, ROSE = "#4fb8a4", "#d8506a"

WHEEL = dict(y=188, r=60, z=7, gondolas=12)
LAKE = (-150, 60, -60, 145)  # x0, z0, x1, z1: where the water reaches out to the south-west
SWING = (-108, 122)
TENT = (142, 142, 30)


# The track of the coaster --------------------------------------------------------------------------------------------------
STEP = 3  # studs between two samples
LOOP = dict(x=-30, y=122, z=111, r=19, aside=10)
BEFORE = [(-78, 120, -130), (-52, 120, -130), (-26, 120, -130), (2, 129, -130), (40, 154, -130), (78, 180, -128), (104, 192, -118), (123, 189, -98), (134, 168, -72), (140, 143, -46), (142, 128, -18), (142, 128, 14),
          (140, 146, 44), (133, 165, 72), (116, 172, 96), (92, 164, 110), (66, 140, 115), (42, 125, 113), (18, 122, 111), (-6, 122, 111), (-30, 122, 111)]
AFTER = [(-30, 122, 101), (-56, 124, 101), (-84, 133, 99), (-110, 145, 84), (-125, 151, 58), (-128, 148, 30), (-125, 136, 4), (-121, 134, -18), (-117, 143, -42), (-114, 149, -66), (-108, 144, -92), (-101, 131, -114), (-91, 122, -127), (-78, 120, -130)]


def _curve(P, per=24):
    out = []
    for i in range(len(P) - 1):
        a, b, c, d = P[max(i - 1, 0)], P[i], P[i + 1], P[min(i + 2, len(P) - 1)]
        for s in range(per):
            t = s / per
            out.append(tuple(0.5 * (2 * b[k] + (c[k] - a[k]) * t + (2 * a[k] - 5 * b[k] + 4 * c[k] - d[k]) * t * t + (3 * b[k] - a[k] - 3 * c[k] + d[k]) * t ** 3) for k in range(3)))
    return out + [P[-1]]


def _dist(a, b):
    return math.sqrt(sum((i - j) ** 2 for i, j in zip(a, b)))


def track():
    """The two halves of the track, each a list of (point, up): they end at the gap over the west shore, where a piece has fallen out"""
    L = LOOP
    ring = []
    for k in range(97):
        a = math.tau * k / 96
        ring.append((L["x"] - L["r"] * math.sin(a), L["y"] + L["r"] - L["r"] * math.cos(a), L["z"] - L["aside"] * k / 96))
    dense = [(q, None) for q in _curve(BEFORE)[:-1]] + [(q, (L["x"], L["y"] + L["r"], q[2])) for q in ring] + [(q, None) for q in _curve(AFTER)[1:]]
    out, rest = [dense[0]], 0.0
    for (a, _), (b, mid) in zip(dense, dense[1:]):
        d = _dist(a, b)
        while rest + d >= STEP and d > 0:
            k = (STEP - rest) / d
            a = tuple(i + (j - i) * k for i, j in zip(a, b))
            out.append((a, mid))
            d, rest = _dist(a, b), 0.0
        rest += d
    runs = [[], []]
    half = 0
    for q, mid in out:
        if q[0] < -118 and 28 < q[2] < 54:
            half = 1
            continue
        up = (0, 1, 0)
        if mid:
            n = _dist(q, mid)
            up = tuple((j - i) / n for i, j in zip(q, mid))
        runs[half].append((q, up, mid is not None))
    return runs


# ---------------------------------------------------------------------------------------------------------------------------
class Park(Plan):
    def __init__(self):
        super().__init__()
        self.rng = random.Random(31)
        self.shores = []

    def solid(self, what, at, size, look, group="Buildings", yaw=0, shape="Block", shine=0, shadow=True, grid=True, tilt=0):
        s = super().solid(what, at, size, look, group, yaw, shape, shine, shadow, grid)
        s["tilt"] = tilt
        return s

    def bar(self, what, a, b, wide, look, group, high=None, **more):
        """A straight beam from a to b, whatever way it leans"""
        dx, dy, dz = (j - i for i, j in zip(a, b))
        flat = math.hypot(dx, dz)
        yaw = -math.degrees(math.atan2(dz, dx)) if flat > 1e-6 else 0
        return self.solid(what, tuple((i + j) / 2 for i, j in zip(a, b)), (_dist(a, b), high or wide, wide), look, group, yaw, tilt=math.degrees(math.atan2(dy, flat)), **more)

    def corner(self, what, x, z, dx, dz, y0, y1, look, group="Ground"):
        """Three-cornered ground: the right angle at x, z, one side dx long, the other dz (with their signs)"""
        return self.solid(what, (x + dx / 2, (y0 + y1) / 2, z + dz / 2), (dx, y1 - y0, dz), look, group, shape="Tri")

    def ghost(self, what, *where, look, y=0.08, yaw=0, r=None):
        """Paving: seen, but without a body"""
        if r:
            s = self.drum(what, where[0], where[1], r, TOP - 0.2, TOP + y, look, "Ground")
        else:
            x0, z0, x1, z1 = where
            s = self.solid(what, ((x0 + x1) / 2, TOP - 0.1 + y / 2, (z0 + z1) / 2), (x1 - x0, 0.2 + y, z1 - z0), look, "Ground", yaw)
        s["grid"], s["ghost"], s["shadow"] = False, True, False
        return s

    def hook(self, x, y, z, hung=3.0, light=True, colour=AMBER):
        """A fairground lamp: the brightest thing around, and the hook finds it by itself"""
        self.hooks.append((x, y, z))
        self.prop("fair_lamp", x, y, z, 0, (), colour="#7a4038", look="Metal", group="Lanterns", shadow=False)
        if hung:
            self.prop("rod", x, y + 2 + hung / 2, z, 0, (), (hung, 1, 1), "#17191c", group="Lanterns", shadow=False, tilt=90)
        if light:
            self.lamp(x, y, z, colour, reach=38, bright=1.3)

    def float(self, x, y, z, colour=RED):
        """A lamp under a bunch of balloons that never came down: a hook point where there is nothing to hang it from"""
        self.hook(x, y, z, 0)
        self.prop("balloons", x, y + 2.2, z, (x * 13 + z * 7) % 360, colour=colour, group="Lanterns", shadow=False, tag="Sway")

    def garland(self, a, b, y, lamps=(), kind="bulbs"):
        """A string of bulbs or flags between two places at height y; lamps: where along it a hook point hangs"""
        dx, dz = b[0] - a[0], b[1] - a[1]
        flat = math.hypot(dx, dz)
        length = max(8, 8 * round(flat / 8))
        for piece, look, colour in (("cable", "SmoothPlastic", "#17191c"), (kind, "Neon" if kind == "bulbs" else "SmoothPlastic", "#d89a4a" if kind == "bulbs" else "#a09a90")):
            self.prop(piece, (a[0] + b[0]) / 2, y, (a[1] + b[1]) / 2, -math.degrees(math.atan2(dz, dx)), (length, 0.05), (flat / length, flat / length, 1), colour, look, "Cables", False)
        for k in lamps:
            self.hook(a[0] + dx * k, y - 0.2 * k * (1 - k) * flat - 3.5, a[1] + dz * k, 1.5)

    def lamps(self, near=43):
        """Fewer than in the city: the bulbs of the rides give light as well"""
        out = []
        for l in super().lamps():
            if all(_dist(l["at"], o["at"]) > near for o in out):
                out.append(l)
        return out

    def pole(self, x, z, y=TOP, high=27, arm=True):
        """A tall post with a lamp on its arm"""
        self.block("Pole", x - 0.5, z - 0.5, x + 0.5, z + 0.5, y, y + high + 3, STEEL, "Props", shadow=False)
        self.prop("mast_arm", x, y + high + 3, z, 0, colour="#3a3230", look="Metal", group="Lanterns", shadow=False)
        self.hook(x + 4, y + high, z, 0)

    def street_lamp(self, x, z, yaw=0):
        self.solid("LampPost", (x, TOP + 6, z), (0.7, 12, 0.7), STEEL, "Props", shadow=False)
        self.prop("park_lamp", x, TOP, z, yaw, colour="#34383a", look="Metal", group="Details", shadow=False)
        self.prop("globe", x, TOP + 13, z, 0, colour=AMBER, look="Neon", group="Details", shadow=False, tag="Flicker" if self.rng.random() < 0.3 else None, light=dict(color=AMBER, range=30, brightness=1.0))

    def place(self, x, z, yaw):
        """Turns places of something that looks to yaw into places of the park"""
        a = math.radians(yaw)
        return lambda u, w: (x + u * math.cos(a) + w * math.sin(a), z - u * math.sin(a) + w * math.cos(a))

    def roof(self, x0, z0, x1, z1, y):
        self.roofs.append((min(x0, x1), min(z0, z1), max(x0, x1), max(z0, z1), y))

    def stall(self, x, z, yaw, kind, colour, text=None, w=14, d=9, h=11, glow=AMBER):
        """An open booth: a counter to vault, a roof to stand on"""
        at = self.place(x, z, yaw)
        wood = ("WoodPlanks", "#54473c")
        for what, u, w0, size, y in (("StallBack", 0, -d / 2 + 0.4, (w, h, 0.8), h / 2), ("StallSide", -w / 2 + 0.4, -d * 0.2, (0.8, h, d * 0.55), h / 2), ("StallSide", w / 2 - 0.4, -d * 0.2, (0.8, h, d * 0.55), h / 2),
                                     ("Counter", 0, d / 2 - 1.6, (w - 1.6, 3.6, 1.2), 1.8)):
            px, pz = at(u, w0)
            self.solid(what, (px, TOP + y, pz), size, wood, "Carnival", yaw)
        self.solid("StallRoof", (x, TOP + h + 0.4, z), (w + 1.6, 0.8, d + 1.6), ("WoodPlanks", "#4d423a"), "Carnival", yaw)
        self.prop("stall", x, TOP, z, yaw, (kind, w, d, h), colour="#ffffff", group="Carnival")
        self.prop("awning", x, TOP + h, z, yaw, (w, d), colour=colour, look="Fabric", group="Carnival", shadow=False)
        self.prop("stall_bulbs", x, TOP + h, z, yaw, (w, d), colour="#e0a050", look="Neon", group="Carnival", shadow=False, tag="Flicker" if self.rng.random() < 0.4 else None, light=dict(color=glow, range=24, brightness=0.9))
        a, b = at(-w / 2, -d / 2), at(w / 2, d / 2)
        self.roof(a[0], a[1], b[0], b[1], TOP + h + 0.8)
        if text:
            px, pz = at(0, d / 2 - 0.5)
            self.sign(text, px, TOP + h + 0.8, pz, yaw, w - 1, 3.6, glow)

    def tree(self, x, z, kind=0, scale=1.0, lamp=False):
        self.block("Trunk", x - 0.8, z - 0.8, x + 0.8, z + 0.8, TOP - 1, TOP + 18 * scale, ("Wood", "#3a332c"), "Vegetation", shadow=False)["hidden"] = True
        self.prop("tree", x, TOP - 0.3, z, (x * 31 + z * 17) % 360, (kind,), scale, "#4a4038", "Wood", "Vegetation")

    def cloth(self, x, z, r0, y0, r1, y1, n, rows, skip=(), what="Cloth"):
        """The body of a pointed roof: n leaning slabs in each of so many rows. What one sees is a mesh."""
        for j in range(rows):
            a, b = (j / rows, (j + 1) / rows)
            ra, rb, ya, yb = r0 + (r1 - r0) * a, r0 + (r1 - r0) * b, y0 + (y1 - y0) * a, y0 + (y1 - y0) * b
            for k in range(n):
                if k in skip:
                    continue
                t = math.tau * (k + 0.5) / n
                q = math.cos(math.pi / n)  # the slab touches the middle of its side
                s = self.bar(what, (x + ra * q * math.cos(t), ya - 0.4, z + ra * q * math.sin(t)), (x + rb * q * math.cos(t), yb - 0.4, z + rb * q * math.sin(t)), 2 * (ra + rb) / 2 * math.sin(math.pi / n) + 0.5, ("Fabric", RED), "Tents", 0.8)
                s["hidden"] = True

    def wall(self, a, b, y0, y1, look, holes=(), thick=1.2, group="HauntedHouse"):
        """A wall from a to b (x, z) along one axis. holes: (from, to, foot, head) along it, in studs from a, and above y0"""
        along_x = abs(b[0] - a[0]) > abs(b[1] - a[1])
        length = abs(b[0] - a[0]) if along_x else abs(b[1] - a[1])
        way = 1 if (b[0] - a[0] if along_x else b[1] - a[1]) > 0 else -1

        def piece(u0, u1, v0, v1):
            if u1 - u0 < 0.05 or v1 - v0 < 0.05:
                return
            if along_x:
                self.block("Wall", a[0] + way * u0, a[1] - thick / 2, a[0] + way * u1, a[1] + thick / 2, y0 + v0, y0 + v1, look, group)
            else:
                self.block("Wall", a[0] - thick / 2, a[1] + way * u0, a[0] + thick / 2, a[1] + way * u1, y0 + v0, y0 + v1, look, group)
        at = 0
        for u0, u1, v0, v1 in sorted(holes):
            piece(at, u0, 0, y1 - y0)
            piece(u0, u1, 0, v0)
            piece(u0, u1, v1, y1 - y0)
            at = u1
        piece(at, length, 0, y1 - y0)

    def frame(self, x0, z0, x1, z1, levels, step):
        """An open steel tower with a deck on every level; every other deck is only half, so there is a way up inside"""
        for x in (x0 + 0.7, x1 - 0.7):
            for z in (z0 + 0.7, z1 - 0.7):
                self.block("Column", x - 0.7, z - 0.7, x + 0.7, z + 0.7, TOP, TOP + levels * step + 4, RUST, "Works")
        for k in range(1, levels + 1):
            y = TOP + k * step
            half = k % 2 == 0 and k < levels
            self.block("Deck", x0, z0, x1, (z0 + z1) / 2 if half else z1, y - 0.8, y, DECK, "Works")
            self.roof(x0, z0, x1, (z0 + z1) / 2 if half else z1, y)
        self.prop("scaffold_frame", (x0 + x1) / 2, TOP, (z0 + z1) / 2, 0, (x1 - x0, z1 - z0, levels, step), colour="#7a6a58", look="Metal", group="Works", shadow=False)


# The ground ---------------------------------------------------------------------------------------------------------------
def ground(p):
    def land(x0, z0, x1, z1):
        p.block("Land", x0, z0, x1, z1, TOP - 3, TOP, TURF, "Ground")
        p.block("Bank", x0 + 0.8, z0 + 0.8, x1 - 0.8, z1 - 0.8, BED, TOP - 3, EARTH, "Ground")

    def cut(x, z, dx, dz):
        p.corner("Land", x, z, dx, dz, TOP - 3, TOP, TURF)
        p.corner("Bank", x, z, dx * 0.98, dz * 0.98, BED, TOP - 3, EARTH)
    # the island in the middle
    p.drum("Land", 0, 0, 60, TOP - 3, TOP, ("Cobblestone", "#4c4b4a"), "Ground")
    p.drum("Bank", 0, 0, 58.6, BED, TOP - 3, EARTH, "Ground")
    # the ring: north, east, south, west, and the cut corners
    x0, z0, x1, z1 = LAKE
    land(-145, -195, 145, -88); land(88, -88, 195, 88); land(x1, 88, 145, 195); land(-195, -88, -88, z0)
    land(145, -145, 195, -88); land(145, 88, 195, 145); land(-195, -145, -145, -88)
    land(-195, z0, x0, z1); land(x0, z1, x1, 195)
    cut(145, -145, 50, -50); cut(145, 145, 50, 50); cut(-145, -145, -50, -50); cut(x0, z1, -45, 50)
    cut(88, -88, -36, 36); cut(88, 88, -36, -36); cut(-88, -88, 36, 36)
    p.drum("Land", *SWING, 17, TOP - 3, TOP, ("WoodPlanks", "#5a4c3e"), "Ground"); p.drum("Bank", *SWING, 14, BED, TOP - 3, EARTH, "Ground")
    # bridges to the island, and the pier behind the gate
    for a in ((-12, -92, 12, -55), (-12, 55, 12, 92), (55, -12, 92, 12), (-92, -12, -55, 12)):
        p.block("Bridge", *a, TOP - 2.5, TOP + 0.02, WOOD, "Ground")
    for x, z, yaw in ((0, -74, 90), (0, 74, 90), (74, 0, 0), (-74, 0, 0)):
        p.prop("bridge_rails", x, TOP, z, yaw, colour="#5a4a3c", look="Wood", group="Ground")
    p.block("Pier", -12, 192, 12, 236, TOP - 2.5, TOP + 0.02, WOOD, "Ground")
    for z in (204, 219, 234):
        for x in (-10.5, 10.5):
            p.drum("Pile", x, z, 1.2, BED, TOP - 2.5, ("Wood", "#3a322c"), "Ground")
    p.prop("bridge_rails", 0, TOP, 214, 90, colour="#5a4a3c", look="Wood", group="Ground")
    # edges, where the hook of somebody who falls finds hold
    ring = lambda x, z, r, n: [[x + r * math.cos(math.tau * k / n), z + r * math.sin(math.tau * k / n), x + r * math.cos(math.tau * (k + 1) / n), z + r * math.sin(math.tau * (k + 1) / n)] for k in range(n)]
    p.shores = ring(0, 0, 59.8, 24) + ring(*SWING, 16.8, 10)
    outline = [(-88, -52), (-52, -88), (52, -88), (88, -52), (88, 52), (52, 88), (x1, 88), (x1, z1), (x0, z1), (x0, z0), (-88, z0), (-88, -52)]
    outside = [(-145, -195), (145, -195), (195, -145), (195, 145), (145, 195), (x0, 195), (-195, z1), (-195, -145), (-145, -195)]
    for line in (outline, outside):
        p.shores += [[*a, *b] for a, b in zip(line, line[1:])]
    p.shores += [[-12, 195, -12, 236], [12, 195, 12, 236], [-12, 236, 12, 236]]
    # paving. Each layer a hair above the last
    path, worn, tar = ("Cobblestone", "#54514d"), ("Pavement", "#55534f"), ("Asphalt", "#3a3b3d")
    for a in ((-12, -195, 12, -88), (-12, 88, 12, 195), (88, -12, 195, 12), (-195, -12, -88, 12)):
        p.ghost("Path", *a, look=path, y=0.06)
    for a in ((-120, -112, 120, -98), (98, -112, 112, 112), (x1, 97, 112, 110), (-112, -112, -98, 48)):
        p.ghost("Path", *a, look=worn, y=0.1)
    for x, z in ((138, 0), (0, 138), (-138, 0), (0, -138)):
        p.ghost("Round", x, z, look=path if x == 0 else tar if x > 0 else ("Slate", "#4b4d50"), y=0.14, r=24)
    p.ghost("Round", 0, 0, look=("Pavement", "#5b5650"), y=0.05, r=34); p.ghost("Round", 0, 0, look=("Cobblestone", "#6a4a42"), y=0.1, r=14)
    p.ghost("Yard", 100, -84, 190, 84, look=("Concrete", "#4c4d4b"), y=0.03)
    for k, (x, z, s) in enumerate(((10, 20, 1.2), (-24, -9, 1), (4, -100, 1.3), (-6, 104, 1.4), (108, 6, 1.4), (150, -16, 1.6), (-104, 4, 1.2), (-148, 12, 1.3), (30, -104, 1.1), (-60, -106, 1), (104, 60, 1.3), (60, 104, 1), (-20, 178, 1.2), (0, 210, 1), (128, -96, 1.2))):
        p.prop("puddle", x, TOP + 0.17, z, k * 47, (k % 2,), s, "#1c282c", "Glass", "Details", False)
    for k, (x, z) in enumerate(((-16, 26), (28, -14), (2, 150), (-9, -122), (124, -8), (146, 14), (-130, -10), (-150, 6), (104, -40), (-104, -30), (50, -104), (86, 103))):
        p.prop("crack", x, TOP + 0.18, z, k * 71, (k % 3,), 1.3, "#1f2021", "SmoothPlastic", "Details", False)
    # ledges over the water, and things that drift on it: a second chance
    for k, (x, z, yaw) in enumerate(((30, 68, 20), (-34, -72, 200), (-72, 34, 100), (-128, 78, 40), (-72, 128, 160))):
        p.solid("Wreck", (x, 71, z), (12, 3, 7), ("WoodPlanks", "#4c4036"), "Lake", yaw)
        p.prop("raft", x, 72.5, z, yaw, colour="#6a5a4a", look="Wood", group="Lake", shadow=False)
    for x, z, yaw in ((88, -40, WEST), (88, 40, WEST), (-88, -40, EAST), (-88, 40, EAST), (-36, -88, SOUTH), (36, -88, SOUTH), (36, 88, NORTH), (x1, 120, WEST), (x0, 100, EAST), (-100, z1, NORTH)):
        p.prop("ladder", x, 72, z, yaw, colour="#4a3a30", look="Metal", shadow=False)
    # overhanging turf and roots along the shores
    for a, b, c, d in p.shores[34:]:
        n = int(math.hypot(c - a, d - b) // 15)
        for k in range(n):
            if p.rng.random() < 0.62:
                t = (k + 0.5) / n
                yaw = math.degrees(math.atan2(-(d - b), c - a))
                x, z = a + (c - a) * t, b + (d - b) * t
                inner = math.hypot(x, z) < math.hypot(x + (d - b) * 0.01, z - (c - a) * 0.01)
                p.prop("roots", x, TOP - 2.6, z, yaw + (180 if inner else 0), (k % 3,), (1, 1, 1), "#5a5244", "SmoothPlastic", "Ground", False)
    for x, z in ((40, -72), (-40, 74), (-74, -34), (74, 40), (-100, 86), (-130, 110), (-80, 136), (0, 80), (80, -14), (-30, -78), (214, 40), (-214, -60), (60, 214), (-70, 212)):
        p.prop("mist", x, 64, z, tag="Mist", group="Effects", shadow=False, colour="#7f98a0")
    for x, z in ((104, -100), (-104, -104), (-150, 30), (60, 170), (150, 60), (-60, -170), (-110, 176)):
        p.prop("mist", x, TOP + 1, z, tag="Mist", group="Effects", shadow=False, colour="#7f98a0")


# The wheel ----------------------------------------------------------------------------------------------------------------
def wheel(p):
    y, r, w = WHEEL["y"], WHEEL["r"], WHEEL["z"]
    iron = ("CorrodedMetal", "#7a4438")
    on = lambda a, d, z: (d * math.sin(a), y - d * math.cos(a), z)  # from the lowest point, eastwards
    for z in (-w, w):
        for k in range(24):
            p.bar("Rim", on(math.tau * k / 24, r, z), on(math.tau * (k + 1) / 24, r, z), 1.8, iron, "FerrisWheel", 1.6)
        for k in range(12):
            p.bar("Spoke", on(math.tau * k / 12, 5, z), on(math.tau * k / 12, r - 0.8, z), 1.2, iron, "FerrisWheel", shadow=False)
    p.solid("Hub", (0, y, 0), (32, 11, 11), ("CorrodedMetal", "#5a3a34"), "FerrisWheel", 90, "Pipe")
    for z in (-1, 1):
        for x in (-1, 1):
            p.bar("WheelLeg", (x * 44, TOP - 1, z * 17), (x * 1.5, y, z * 13), 4, ("Metal", "#46525a"), "FerrisWheel")
            p.block("WheelFoot", x * 44 - 4, z * 17 - 4, x * 44 + 4, z * 17 + 4, TOP - 1, TOP + 3, CONCRETE, "FerrisWheel")
        p.bar("WheelTie", (-22, 144, z * 15.1), (22, 144, z * 15.1), 2, ("Metal", "#46525a"), "FerrisWheel")
    p.prop("wheel_lattice", 0, y, 0, colour="#8a5040", look="Metal", group="FerrisWheel", shadow=False)
    for k in range(4):
        p.prop("wheel_bulbs", 0, y, 0, 0, (k,), colour=(AMBER, "#e8b070", ROSE, AMBER)[k], look="Neon", group="FerrisWheel", shadow=False, tag="Flicker" if k % 2 else None)
    for z, yaw in ((16.3, 0), (-16.3, 180)):
        p.prop("wheel_star", 0, y, z, yaw, colour="#e0a050", look="Neon", group="FerrisWheel", shadow=False, tag="Flicker", light=dict(color=AMBER, range=55, brightness=1.3))
    colours = (RED, YELLOW, BLUE, PURPLE, CREAM, TEAL)
    for k in range(12):
        x, gy, _ = on(math.tau * (k + 0.5) / 12, r, 0)
        p.bar("Axle", (x, gy, -w), (x, gy, w), 0.8, iron, "FerrisWheel", shadow=False)
        p.drum("CabinRoof", x, 0, 4.6, gy - 1.6, gy - 0.8, ("Metal", colours[k % 6]), "FerrisWheel")
        p.drum("CabinFloor", x, 0, 4.3, gy - 10.4, gy - 9.6, DECK, "FerrisWheel")
        p.prop("cabin", x, gy, 0, 30 * k, colour=colours[k % 6], look="Metal", group="FerrisWheel", shadow=False)
        p.roof(x - 3, -3, x + 3, 3, gy - 0.8)
    # lamps in and round it: they lead from the plaza up and over
    p.hook(0, 121, 0, 5)
    for k in (2, 4, 8, 10):
        hx, hy, _ = on(math.tau * k / 12, r - 22, 0)
        p.hook(hx, hy, 0, 0)
        p.prop("strut", hx, hy + 2.6, 0, 0, colour="#6a4034", look="Metal", group="FerrisWheel", shadow=False)
    for x, hy, z in ((70, 176, 0), (-70, 176, 0), (52, 224, 0), (-52, 224, 0), (0, 168, 26), (0, 168, -26), (30, 206, 20), (-30, 206, -20)):
        p.float(x, hy, z, p.rng.choice((RED, YELLOW, BLUE, PURPLE)))
    p.beacon(0, y + r + 2, w); p.beacon(0, y + r + 2, -w)


def island(p):
    """The plaza under the wheel"""
    p.stall(-26, 47, NORTH, "rings", RED, "RING TOSS"); p.stall(26, 47, NORTH, "ducks", BLUE, "HOOK A DUCK", glow=MINT)
    p.stall(-26, -47, SOUTH, "sweets", PURPLE, "CANDY FLOSS", glow=ROSE); p.stall(26, -47, SOUTH, "tickets", YELLOW, "TICKETS")
    for dx in (-1, 1):
        for dz in (-1, 1):
            p.garland((dx * 26, dz * 43), (dx * 40, dz * 17.2), 113.5)
            p.street_lamp(dx * 14.5, dz * 54); p.street_lamp(dx * 55, dz * 14.5)
            p.hook(dx * 36, 126, dz * 27, 0)
            p.prop("mast_arm", dx * 36 - 4, 129, dz * 27, 0, colour="#3a3230", look="Metal", group="Lanterns", shadow=False)
            p.block("Pole", dx * 36 - 4.5, dz * 27 - 0.5, dx * 36 - 3.5, dz * 27 + 0.5, TOP, 129, STEEL, "Props", shadow=False)
    for x, z, yaw in ((18, 30, 200), (-18, 30, 160), (18, -30, -20), (-18, -30, 20)):
        p.prop("bench", x, TOP, z, yaw, colour="#6a5644", look="Wood", shadow=False)
    # over the water between the bridges
    for x, y, z in ((0, 127, 74), (0, 127, -74), (74, 127, 0), (-74, 127, 0), (56, 130, 52), (56, 130, -52), (-56, 130, -52), (-54, 130, 54)):
        p.float(x, y, z, p.rng.choice((RED, YELLOW, BLUE, PURPLE, CREAM)))


# North: the station, the underpass, the arcade, the dodgems, the drop tower --------------------------------------------------
def north(p):
    # the station: a raised platform on both sides of the track, under a long roof
    for z0, z1 in ((-140, -134), (-126, -118)):
        p.block("Platform", -84, z0, -26, z1, 117, 119.4, WOOD, "Station")
        for x in (-80, -62, -46, -30):
            p.block("Post", x - 0.8, (z0 + z1) / 2 - 0.8, x + 0.8, (z0 + z1) / 2 + 0.8, TOP, 117, ("Wood", "#4a3c32"), "Station", shadow=False)
            p.block("Post", x - 0.6, z0 + 0.4 if z0 < -135 else z1 - 1.6, x + 0.6, z0 + 1.6 if z0 < -135 else z1 - 0.4, 119.4, 134, ("Wood", "#4a3c32"), "Station", shadow=False)
    p.block("StationRoof", -87, -143, -23, -115, 134, 135.2, ("CorrodedMetal", "#5a4438"), "Station"); p.roof(-87, -143, -23, -115, 135.2); p.roof(-84, -126, -26, -118, 119.4)
    p.prop("station_trim", -55, 134, -129, 0, colour="#8a7a5c", look="Wood", group="Station", shadow=False)
    p.sign("THE WIDOWMAKER", -55, 135.2, -114.6, SOUTH, 46, 10, ROSE)
    p.solid("Stair", (-55, 109.7, -108), (8, 19.4, 20), WOOD, "Station", 180, "Wedge"); p.prop("stair", -55, TOP, -108, 0, (20, 19.4, 8), colour="#6a5846", look="Wood", shadow=False)
    p.hook(-70, 129, -122, 3); p.hook(-38, 129, -122, 3)
    # teacups between the station and the shore
    p.drum("Cups", -66, -170, 17, TOP - 0.5, TOP + 0.5, ("Metal", "#5a4a58"), "Rides"); p.prop("cups_floor", -66, TOP + 0.5, -170, 0, colour="#8a7a80", group="Rides", shadow=False)
    for k, c in enumerate((RED, BLUE, YELLOW, PURPLE, TEAL)):
        a = math.tau * k / 5 + 0.3
        x, z = -66 + 11 * math.cos(a), -170 + 11 * math.sin(a)
        p.drum("Cup", x, z, 3.2, TOP + 0.5, TOP + 4, ("SmoothPlastic", c), "Rides")["hidden"] = True
        p.prop("teacup", x, TOP + 0.5, z, k * 80, colour=c, group="Rides", scale=1.0)
    p.drum("Pot", -66, -170, 2.6, TOP + 0.5, TOP + 7, ("SmoothPlastic", CREAM), "Rides")["hidden"] = True; p.prop("teapot", -66, TOP + 0.5, -170, 30, colour=CREAM, group="Rides")
    # the arcade
    arcade = ("Brick", "#5e4744")
    p.block("Arcade", 32, -186, 92, -158, TOP - 1, 122, arcade); p.block("Arcade", 44, -182, 80, -162, 122, 138, arcade)
    p.roof(32, -186, 92, -158, 122); p.roof(44, -182, 80, -162, 138)
    p.prop("arcade_front", 62, TOP, -158, SOUTH, (60, 22), colour="#a8987c", group="Buildings"); p.prop("arcade_glow", 62, TOP, -158, SOUTH, (60, 22), colour="#b87848", look="Neon", group="Buildings", shadow=False)
    p.prop("cornice", 62, 138, -172, 0, (36, 20), colour="#8a7a64", group="Buildings", shadow=False); p.prop("cornice", 62, 122, -172, 0, (60, 28), colour="#8a7a64", group="Buildings", shadow=False)
    p.sign("PENNY ARCADE", 62, 124, -161.6, SOUTH, 32, 8, AMBER)
    p.stall(34, -148, SOUTH, "shooting", TEAL, "LAST SHOT", w=16); p.stall(58, -148, SOUTH, "fortune", PURPLE, "FORTUNES", glow=MINT); p.stall(82, -146, SOUTH, "prizes", RED, "PRIZES")
    # dodgems: a wide hall, open on all sides, with a hole where the skylight was
    x0, z0, x1, z1 = 112, -180, 174, -134
    p.block("Dodgems", x0, z0, x1, z1, TOP - 0.5, TOP + 0.5, ("Metal", "#3e4247"), "Dodgems"); p.prop("dodgem_floor", 143, TOP + 0.52, -157, 0, colour="#8a8478", group="Dodgems", shadow=False)
    for x in (x0 + 2, 133, 153, x1 - 2):
        for z in (z0 + 2, z1 - 2):
            p.block("Column", x - 1, z - 1, x + 1, z + 1, TOP, 126, ("CorrodedMetal", "#6a4038"), "Dodgems")
    roof = ("CorrodedMetal", "#4c5a62")
    for a in ((x0 - 3, z0 - 3, x1 + 3, -166), (x0 - 3, -148, x1 + 3, z1 + 3), (x0 - 3, -166, 130, -148), (156, -166, x1 + 3, -148)):
        p.block("DodgemRoof", *a, 126, 128, roof, "Dodgems")
    p.roof(x0 - 3, -148, x1 + 3, z1 + 3, 128); p.roof(x0 - 3, z0 - 3, x1 + 3, -166, 128)
    p.prop("dodgem_roof", 143, 126, -157, 0, colour="#7a6a5c", look="Metal", group="Dodgems", shadow=False)
    p.prop("dodgem_bulbs", 143, 126, -157, 0, colour="#58b8b0", look="Neon", group="Dodgems", shadow=False, tag="Flicker", light=dict(color=MINT, range=40, brightness=1.0))
    p.sign("DODGEMS", 143, 128, -131.6, SOUTH, 34, 10, MINT)
    for k, (x, z, yaw) in enumerate(((124, -146, 30), (131, -170, 100), (150, -172, 200), (163, -160, 260), (160, -143, 320), (120, -160, 170), (146, -144, 75))):
        c = (RED, BLUE, YELLOW, TEAL, PURPLE)[k % 5]
        p.solid("Car", (x, TOP + 2, z), (4.6, 3, 6.6), ("SmoothPlastic", c), "Dodgems", yaw)["hidden"] = True
        p.prop("dodgem", x, TOP + 0.5, z, yaw, colour=c, look="SmoothPlastic", group="Dodgems")
    p.hook(143, 120, -157, 0); p.prop("dodgem_chain", 143, 122, -157, 0, colour="#2c3034", look="Metal", group="Dodgems", shadow=False)
    p.hook(121, 119, -140, 5); p.hook(165, 119, -140, 5); p.hook(121, 119, -174, 5); p.hook(165, 119, -174, 5)
    # the drop tower. Its carriage is a moving platform, see `movers`
    x, z = -150, -152
    p.block("TowerFoot", x - 8, z - 8, x + 8, z + 6, TOP - 1, TOP + 2.5, CONCRETE, "DropTower")
    p.block("Tower", x - 2.9, z - 2.9, x + 2.9, z + 2.9, TOP + 2.5, 224, RUST, "DropTower", shadow=False)["hidden"] = True
    for k in range(10):
        p.prop("mast", x, TOP + 2.5 + 12.15 * k, z, 0, (), (1.12, 12.15 / 12, 1.12), RED if k % 2 else CREAM, "Metal", "DropTower")
    p.block("TowerDeck", x - 12, z - 9, x + 12, z + 5, 206, 208, DECK, "DropTower"); p.roof(x - 12, z - 9, x + 12, z + 5, 208)
    p.block("TowerCrown", x - 7, z - 5, x + 7, z + 5, 224, 226, DECK, "DropTower"); p.prop("tower_crown", x, 226, z, 0, colour="#b07a40", look="Neon", group="DropTower", shadow=False, tag="Flicker", light=dict(color=ROSE, range=40, brightness=1.2))
    p.beacon(x, 240, z)
    p.block("TowerRing", x - 17, z - 8, x + 17, z + 4, 152, 153.2, DECK, "DropTower"); p.roof(x - 17, z - 8, x + 17, z + 4, 153.2)
    for hx, y, hz in ((-136, 134, -158), (-164, 158, -142), (-136, 184, -146), (-166, 196, -160), (-150, 214, -132)):
        p.float(hx, y, hz, p.rng.choice((RED, BLUE, YELLOW)))
    p.stall(-118, -172, SOUTH, "food", YELLOW, "HOT DOGS"); p.stall(-176, -112, EAST, "tickets", BLUE)
    # lamps
    for a in ((18, -120), (-18, -160), (100, -122), (-100, -150), (20, -186), (-96, -186), (102, -186), (-176, -132), (180, -118)):
        p.pole(*a)
    p.garland((44, -157), (12, -148), 119); p.garland((-84, -146), (-118, -167), 114)
    for x, z, yaw in ((22, -96, 0), (-22, -96, 0), (-90, -146, 0), (96, -140, 0), (-20, -186, 0), (186, -140, 0), (-130, -110, 0), (60, -120, 0)):
        p.street_lamp(x, z)


# East: the works, where the rides were mended ------------------------------------------------------------------------------
def works(p):
    p.frame(98, -80, 120, -58, 4, 15); p.frame(168, -30, 188, -10, 3, 15); p.frame(98, 46, 118, 66, 3, 15)
    # a walkway on legs right across the avenue
    p.block("Gantry", 105, -58, 111, 46, 144, 145, DECK, "Works"); p.prop("catwalk", 108, 145, -6, 90, (104, 6), colour="#6a5a4c", look="Metal", group="Works", shadow=False)
    for z in (-30, 18):
        for x in (105.6, 110.4):
            p.block("GantryLeg", x - 0.8, z - 0.8, x + 0.8, z + 0.8, TOP, 144, RUST, "Works", shadow=False)
    p.hook(108, 132, -6, 10); p.hook(108, 132, -44, 10); p.hook(108, 132, 32, 10)
    # the crane that was to take the coaster down
    crane = p.tower_crane(176, -62, math.degrees(math.atan2(52, -78)), 92, 216)
    for d, drop in ((88, 40), (58, 36), (28, 42)):
        x, y, z = crane(d, drop)
        p.hook(x, y, z, 0); p.prop("hook_block", x, y + 2, z, colour="#7a5a2c", look="Metal", group="Cranes", shadow=False)
        p.cable((x - 0.6, y + 6, z), (x - 0.59, y + drop, z)); p.cable((x + 0.6, y + 6, z), (x + 0.61, y + drop, z))
    # sheds
    shed = ("CorrodedMetal", "#4f5c5c")
    p.block("Shed", 158, 36, 190, 66, TOP - 1, 124, shed); p.gable(157.2, 35.2, 190.8, 66.8, 124, 9, ("CorrodedMetal", "#5a4a40"), "x")
    p.prop("shed_front", 174, TOP, 36, NORTH, (32, 24), colour="#8a8478", group="Buildings", shadow=False); p.prop("shed_front", 158, TOP, 51, WEST, (30, 24), colour="#8a8478", group="Buildings", shadow=False)
    p.sign("WORKS", 157.4, 113, 51, WEST, 16, 6, AMBER)
    p.block("Shed", 128, -84, 156, -64, TOP - 1, 116, shed); p.roof(128, -84, 156, -64, 116); p.prop("shed_front", 142, TOP, -64, SOUTH, (28, 16), colour="#8a8478", group="Buildings", shadow=False)
    p.solid("Unit", (136, 117.7, -76), (5, 3.4, 5), STEEL, "Rooftop"); p.prop("ac", 136, 116, -76, 0, colour="#5a6064", look="Metal", group="Rooftop", shadow=False)
    # pipes to run along, on trestles
    p.pipe((116, 128, 74), (186, 128, 74), 1.8, (124, 150)); p.pipe((124, 122, -52), (124, 122, -22), 1.6, (-26,))
    # containers, spare parts
    for x, z, n, yaw in ((132, 40, 2, 0), (132, 49, 1, 0), (182, 14, 1, 90), (182, -46, 2, 90), (160, -46, 1, 0), (128, 64, 1, 90)):
        for level in range(n):
            p.container(x, z, level, yaw, p.rng.choice((RED, BLUE, "#5d5a3a", TEAL)))
        half = (10, 4) if yaw == 0 else (4, 10)
        p.roof(x - half[0], z - half[1], x + half[0], z + half[1], TOP + n * 8.6)
    for x, z, yaw, c in ((120, 26, 20, YELLOW), (164, 26, 75, PURPLE)):
        p.drum("Spare", x, z, 4.4, TOP, TOP + 3.4, ("Metal", c), "Props")["hidden"] = True
        p.prop("spare_cabin", x, TOP, z, yaw, colour=c, look="Metal")
    p.solid("Rails", (152, TOP + 1.2, -34), (18, 2.4, 6), TRACK, "Props", 25)["hidden"] = True; p.prop("spare_track", 152, TOP, -34, 25, colour=TEAL, look="Metal")
    for x, y, z in ((158, 134, -44), (150, 136, 28), (180, 142, 34), (186, 128, 0), (160, 156, 4), (124, 146, 70)):
        p.float(x, y, z, p.rng.choice((YELLOW, RED, CREAM)))
    for a in ((186, -84), (186, 82), (138, 84), (94, 26), (94, -26)):
        p.pole(*a)
    for x, z in ((100, -20), (100, 20), (164, 16), (156, -20), (126, -90), (192, 26), (120, 90)):
        p.street_lamp(x, z)
    for x, z in ((118, -44), (166, 70), (140, 30), (190, -4)):
        p.solid("Crates", (x, TOP + 2, z), (5, 4, 5), ("WoodPlanks", "#54473a"), "Props"); p.prop("crates", x, TOP, z, 0, colour="#6a5a48", shadow=False)
    for x, z in ((125, 10), (160, -8), (104, 38)):
        p.prop("grate", x, TOP + 0.16, z, 0, colour="#2a2d30", look="Metal", shadow=False, tag="Steam", group="Effects")


# South: the midway, carousel, big top, helter skelter, gate -----------------------------------------------------------------
def carousel(p, x, z):
    p.drum("Carousel", x, z, 19, TOP - 0.5, TOP + 0.5, ("WoodPlanks", "#6a5344"), "Carousel"); p.prop("carousel_floor", x, TOP + 0.5, z, 0, colour="#a08a6c", group="Carousel", shadow=False)
    p.drum("Core", x, z, 4, TOP + 0.5, 121, ("WoodPlanks", "#6e4a44"), "Carousel"); p.prop("carousel_core", x, TOP + 0.5, z, 0, colour="#ffffff", group="Carousel", shadow=False)
    p.cloth(x, z, 21, 118, 3, 129, 12, 2, what="CarouselRoof"); p.prop("carousel_roof", x, 118, z, 0, colour="#ffffff", look="Fabric", group="Carousel")
    p.prop("carousel_bulbs", x, 118, z, 0, colour="#f0a850", look="Neon", group="Carousel", shadow=False, light=dict(color=AMBER, range=44, brightness=1.5))
    p.prop("horses", x, TOP + 0.5, z, 0, colour="#ffffff", group="Carousel", shadow=False, tag="Spin")
    p.block("Finial", x - 0.6, z - 0.6, x + 0.6, z + 0.6, 128, 140, STEEL, "Carousel", shadow=False); p.prop("flag", x, 134, z, 40, colour=RED, look="Fabric", group="Carousel", shadow=False)
    for k in range(8):
        a = math.tau * (k + 0.5) / 8
        p.block("Pillar", x + 18 * math.cos(a) - 0.4, z + 18 * math.sin(a) - 0.4, x + 18 * math.cos(a) + 0.4, z + 18 * math.sin(a) + 0.4, TOP + 0.5, 118.6, ("Metal", "#8a6a3a"), "Carousel", shadow=False)
    p.roof(x - 13, z - 13, x + 13, z + 13, 120.5)


def big_top(p):
    x, z, r = TENT
    p.ghost("Ring", x, z, look=("Sand", "#6a5a44"), y=0.08, r=r - 1); p.prop("ring_kerb", x, TOP, z, 0, colour="#8a4a40", group="BigTop", shadow=False)
    p.cloth(x, z, r + 1, 117, 3, 141, 12, 3, skip=(3, 8), what="Tent"); p.prop("tent", x, 117, z, 0, colour="#ffffff", look="Fabric", group="BigTop")
    for k in range(12):
        a = math.tau * k / 12
        q = (x + r * math.cos(a), z + r * math.sin(a))
        p.block("TentPole", q[0] - 0.5, q[1] - 0.5, q[0] + 0.5, q[1] + 0.5, TOP, 117.4, ("Wood", "#5a4a3c"), "BigTop", shadow=False)
    for dx in (-13, 13):
        p.block("KingPole", x + dx - 0.8, z - 0.8, x + dx + 0.8, z + 0.8, TOP, 148, ("Wood", "#5a4a3c"), "BigTop", shadow=False); p.prop("flag", x + dx, 142, z, 40, colour=YELLOW, look="Fabric", group="BigTop", shadow=False)
    p.solid("Trapeze", (x, 126, z), (26, 1, 2.4), WOOD, "BigTop", 0, shadow=False)
    p.hook(x, 119, z + 8, 5); p.hook(x, 119, z - 8, 5); p.hook(x + 20, 115, z, 6); p.hook(x - 20, 115, z, 6)
    p.roof(x - 18, z - 18, x + 18, z + 18, 124)
    p.prop("globe", x, 124.4, z, 0, colour=AMBER, look="Neon", group="BigTop", shadow=False, tag="Flicker", light=dict(color=AMBER, range=44, brightness=1.2))
    p.sign("BIG TOP", x - 21.6, 117, z - 21.6, 225, 20, 7, AMBER)


def helter_skelter(p, x, z):
    """A tower with a chute wound round it: hold the slide key at the top"""
    p.drum("Helter", x, z, 6, TOP - 1, 144, ("WoodPlanks", "#7a5a4c"), "Helter"); p.prop("helter", x, TOP, z, 0, colour="#ffffff", group="Helter")
    p.drum("HelterDeck", x, z, 8.5, 143, 144.2, WOOD, "Helter"); p.roof(x - 6, z - 6, x + 6, z + 6, 144.2)
    n, turns = 40, 2.75
    at = lambda k: (math.tau * turns * k / n, 142.6 - 41.4 * k / n)
    for k in range(n):
        (a, y0), (b, y1) = at(k), at(k + 1)
        s = p.bar("Chute", (x + 9.6 * math.cos(a), y0, z + 9.6 * math.sin(a)), (x + 9.6 * math.cos(b), y1, z + 9.6 * math.sin(b)), 5.4, ("Metal", "#8a7a5a"), "Helter", 0.7, shadow=False)
    p.prop("chute_rails", x, TOP, z, 0, colour=YELLOW, look="Metal", group="Helter", shadow=False)
    for k in range(6):
        a = math.tau * k / 6
        p.block("HelterPost", x + 7.6 * math.cos(a) - 0.3, z + 7.6 * math.sin(a) - 0.3, x + 7.6 * math.cos(a) + 0.3, z + 7.6 * math.sin(a) + 0.3, 144.2, 152, WOOD, "Helter", shadow=False)
    p.cloth(x, z, 9.4, 152, 1.5, 161, 8, 1, what="HelterRoof"); p.prop("helter_roof", x, 152, z, 0, colour="#ffffff", look="Fabric", group="Helter"); p.prop("flag", x, 161, z, 10, colour=RED, look="Fabric", group="Helter", shadow=False)
    p.hook(x, 149, z + 14, 0); p.prop("bracket", x, 152, z + 14, SOUTH, (6,), colour="#3a3230", look="Metal", group="Helter", shadow=False)


def south(p):
    carousel(p, 58, 150); big_top(p); helter_skelter(p, 98, 178)
    # the midway: stalls on both sides of the avenue
    p.stall(-26, 122, EAST, "food", YELLOW, "HOT DOGS"); p.stall(-26, 160, EAST, "balls", BLUE, "BALL TOSS", glow=MINT); p.stall(27, 172, WEST, "prizes", PURPLE, "PRIZES", glow=ROSE); p.stall(27, 118, WEST, "sweets", RED, "TOFFEE")
    p.stall(-50, 178, EAST, "rings", TEAL)
    # try your strength
    p.block("Striker", -43, 139, -39, 141.4, TOP, 128, ("WoodPlanks", "#7a4438"), "Carnival"); p.prop("striker", -41, TOP, 141.4, SOUTH, colour="#ffffff", group="Carnival"); p.beacon(-41, 130, 140)
    # the gate: a face that swallows whoever comes in
    for x in (-1, 1):
        p.block("GateTower", x * 26 - 6, 178, x * 26 + 6, 190, TOP - 1, 134, ("WoodPlanks", "#6a4440"), "Gate"); p.roof(x * 26 - 6, 178, x * 26 + 6, 190, 134)
        p.prop("gate_tower", x * 26, TOP, 184, 0, colour="#ffffff", group="Gate", shadow=False)
        p.cloth(x * 26, 184, 7, 146, 1, 160, 6, 1, what="GateRoof"); p.prop("gate_roof", x * 26, 146, 184, 0, colour="#ffffff", look="Fabric", group="Gate")
        for dx in (-4, 4):
            for dz in (-4, 4):
                p.block("GatePost", x * 26 + dx - 0.4, 184 + dz - 0.4, x * 26 + dx + 0.4, 184 + dz + 0.4, 134, 146.6, WOOD, "Gate", shadow=False)
    p.block("GateBeam", -20, 181, 20, 187, 124, 128, ("WoodPlanks", "#6a4440"), "Gate"); p.block("GateFace", -12, 182.4, 12, 185.6, 128, 150, ("WoodPlanks", "#8a7a68"), "Gate")["hidden"] = True
    for z, yaw in ((180.9, NORTH), (187.1, SOUTH)):
        p.prop("clown", 0, 138, z, yaw, colour="#ffffff", group="Gate"); p.prop("clown_glow", 0, 138, z, yaw, colour="#d84a40", look="Neon", group="Gate", shadow=False, tag="Flicker", light=dict(color="#e86050", range=36, brightness=1.0))
    p.sign("HOLLOWMERE", 0, 153, 184.4, SOUTH, 44, 9, AMBER); p.sign("HOLLOWMERE", 0, 153, 183.6, NORTH, 44, 9, AMBER)
    p.hook(0, 117, 184, 5)
    for z, lamps in ((98, (0.5,)), (126, (0.5,)), (166, (0.5,))):
        p.garland((-21, z), (22, z), 124 if z > 100 else 121, lamps)
        for x in (-21, 22):
            p.block("Pole", x - 0.4, z - 0.4, x + 0.4, z + 0.4, TOP, 125, STEEL, "Props", shadow=False)
    p.garland((-21, 112), (22, 112), 113, (), "pennants"); p.garland((-21, 146), (22, 146), 118, (), "pennants")
    # the far shore of the lake: a bandstand among the trees
    x, z = -106, 170
    p.drum("Bandstand", x, z, 12, TOP - 0.5, TOP + 0.5, WOOD, "Carnival"); p.cloth(x, z, 14, 114, 1.5, 122, 8, 1, what="BandstandRoof"); p.prop("bandstand", x, TOP + 0.5, z, 0, colour="#ffffff", look="Wood", group="Carnival")
    p.prop("globe", x, 113, z, 0, colour=AMBER, look="Neon", group="Carnival", shadow=False, tag="Flicker", light=dict(color=AMBER, range=34, brightness=1.0)); p.roof(x - 8, z - 8, x + 8, z + 8, 116)
    for k in range(8):
        a = math.tau * (k + 0.5) / 8
        p.block("Pillar", x + 11.4 * math.cos(a) - 0.35, z + 11.4 * math.sin(a) - 0.35, x + 11.4 * math.cos(a) + 0.35, z + 11.4 * math.sin(a) + 0.35, TOP + 0.5, 114.4, WOOD, "Carnival", shadow=False)
    # the boathouse and its landing stage
    p.block("Boathouse", -59, 112, -46, 130, TOP - 1, 114, ("WoodPlanks", "#4e5a5c")); p.gable(-59.6, 111.4, -45.4, 130.6, 114, 6, ("Slate", "#3a3d40"), "z"); p.block("Stage", -74, 116, -60, 126, TOP - 6, TOP - 5, WOOD, "Lake")
    p.prop("shed_front", -46, TOP, 121, EAST, (18, 14), colour="#8a8478", group="Buildings", shadow=False)
    # the flying chairs on their own island
    x, z = SWING
    p.drum("SwingFoot", x, z, 5, TOP - 1, TOP + 4, ("Metal", "#6a4038"), "FlyingChairs"); p.drum("SwingMast", x, z, 2.4, TOP + 4, 152, ("Metal", "#7a6a50"), "FlyingChairs"); p.drum("SwingTop", x, z, 13, 146, 149, ("Metal", "#7a4038"), "FlyingChairs"); p.roof(x - 9, z - 9, x + 9, z + 9, 149)
    p.prop("swing_top", x, 146, z, 0, colour="#ffffff", group="FlyingChairs"); p.prop("swing_bulbs", x, 146, z, 0, colour="#e8a050", look="Neon", group="FlyingChairs", shadow=False, light=dict(color=AMBER, range=46, brightness=1.4)); p.prop("chairs", x, 146, z, 0, colour="#8a7060", group="FlyingChairs", shadow=False, tag="Spin")
    for a in (30, 150, 270):
        t = math.radians(a)
        p.hook(x + 20 * math.cos(t), 134, z + 20 * math.sin(t), 0); p.prop("arm", x + 10 * math.cos(t), 137, z + 10 * math.sin(t), -a, (20,), colour="#5a4a40", look="Metal", group="FlyingChairs", shadow=False)
    # lamps
    for a in ((40, 100), (84, 120), (30, 190), (76, 186), (124, 184), (176, 116), (116, 112), (-64, 184), (-140, 164), (-168, 100), (-60, 148), (-164, 138), (182, 90)):
        p.pole(*a)
    for x, y, z in ((58, 142, 122), (-30, 141, 88), (-12, 150, 126), (-46, 150, 126), (-84, 124, 60), (-128, 128, 100), (-84, 130, 146), (142, 154, 118), (172, 140, 150), (0, 128, 214), (0, 126, 232)):
        p.float(x, y, z, p.rng.choice((RED, YELLOW, BLUE, PURPLE, CREAM)))
    for x, z in ((16, 92), (-16, 92), (16, 150), (-16, 142), (36, 130), (84, 104), (104, 150), (150, 104), (-90, 154), (-126, 180), (-180, 90), (60, 188), (178, 168), (-10, 232), (10, 204)):
        p.street_lamp(x, z)


# West: the haunted house and its courtyard ----------------------------------------------------------------------------------
def west(p):
    boards, slate = ("WoodPlanks", "#4b4650"), ("Slate", "#2f3238")
    x0, z0, x1, z1 = -180, -88, -128, -46
    up, eave = 115, 130
    # two storeys one can walk through: a door south, one north, a broken wall west; windows upstairs without glass
    p.wall((x0, z1), (x1, z1), TOP - 1, up, boards, ((21, 31, 1, 12),))
    p.wall((x0, z0), (x1, z0), TOP - 1, up, boards, ((34, 43, 1, 11),))
    p.wall((x0, z0), (x0, z1), TOP - 1, up, boards, ((14, 26, 1, 10),))
    p.wall((x1, z0), (x1, z1), TOP - 1, up, boards)
    p.wall((x0, z1), (x1, z1), up, eave, boards, ((6, 13, 1, 11), (32, 38, 1, 11)))
    p.wall((x0, z0), (x1, z0), up, eave, boards, ((8, 15, 1, 11), (37, 44, 1, 11)))
    p.wall((x0, z0), (x0, z1), up, eave, boards, ((17, 25, 1, 11),))
    p.wall((x1, z0), (x1, z1), up, eave, boards, ((14, 22, 1, 11),))
    wood = ("WoodPlanks", "#4a3c34")
    p.block("Floor", x0 + 0.6, z0 + 0.6, x1 - 0.6, -76, up - 1, up, wood, "HauntedHouse"); p.block("Floor", x0 + 0.6, -62, x1 - 0.6, z1 - 0.6, up - 1, up, wood, "HauntedHouse"); p.block("Floor", x0 + 0.6, -76, -162, -62, up - 1, up, wood, "HauntedHouse"); p.block("Floor", -140, -76, x1 - 0.6, -62, up - 1, up, wood, "HauntedHouse")
    p.solid("Stair", (-151, TOP + 7.5, -73), (6, 15, 22), wood, "HauntedHouse", 90, "Wedge"); p.prop("stair", -151, TOP, -73, 270, (22, 15, 6), colour="#5a4a40", look="Wood", shadow=False)
    p.gable(x0 - 1.6, z0 - 1.6, x1 + 1.6, z1 + 1.6, eave, 17, slate, "x"); p.block("Ridge", x0 - 1.6, -68.2, x1 + 1.6, -65.8, eave + 16, eave + 17.3, slate, "Roofs"); p.block("Lid", x0 - 1.6, z0 - 1.6, x1 + 1.6, z1 + 1.6, eave - 0.6, eave, wood, "HauntedHouse")
    # the crooked tower on its corner
    p.block("HouseTower", -138, -56, -124, -42, TOP - 1, 156, ("WoodPlanks", "#443f4a"), "HauntedHouse"); p.block("TowerWalk", -140, -58, -122, -40, 156, 157.6, wood, "HauntedHouse"); p.roof(-140, -58, -122, -40, 157.6)
    p.block("TowerRoom", -135, -53, -127, -45, 157.6, 168, ("WoodPlanks", "#443f4a"), "HauntedHouse"); p.prop("witch_hat", -131, 168, -49, 0, colour="#3a3d46", group="HauntedHouse")
    p.prop("house_front", (x0 + x1) / 2, TOP, z1 + 0.6, SOUTH, (0,), colour="#8f8894", group="HauntedHouse"); p.prop("house_front", (x0 + x1) / 2, TOP, z0 - 0.6, NORTH, (1,), colour="#8f8894", group="HauntedHouse"); p.prop("tower_dress", -131, TOP, -49, 0, colour="#8f8894", group="HauntedHouse")
    for x, y, z, yaw in ((-131, 122, -41.9, SOUTH), (-123.9, 140, -49, EAST), (-131, 140, -41.9, SOUTH), (-131, 162, -44.9, SOUTH), (-126.9, 162, -49, EAST), (-172, 105, -45.3, SOUTH), (-141, 105, -45.3, SOUTH), (-127.4, 105, -76, EAST), (-180.7, 105, -80, WEST)):
        p.prop("house_window", x, y, z, yaw, colour="#8f8894", group="HauntedHouse", shadow=False); p.prop("house_pane", x, y, z, yaw, colour="#5fa070" if y > 130 else "#a8763c", look="Neon", group="HauntedHouse", shadow=False, tag="Flicker")
    
    for x, y, z in ((-168, 111, -55), (-138, 111, -82), (-134, 127, -62), (-170, 127, -78)):  # somebody left the lights on
        p.prop("globe", x, y, z, 0, colour="#7fd090", look="Neon", group="HauntedHouse", shadow=False, tag="Flicker", light=dict(color="#7fd090", range=30, brightness=1.1))
    p.lamp(-131, 164, -40, "#7fd090", 40, 1.2)
    p.sign("GRIEVING HOUSE", -157.6, 118, -44.6, SOUTH, 16, 5, "#8fd0a0")
    p.hook(-154, 126, -66, 2); p.hook(-154, 125, -36, 0); p.prop("bracket", -154, 128, -36, SOUTH, (9,), colour="#2c3034", look="Metal", group="HauntedHouse", shadow=False)
    p.hook(-114, 150 - 34, -34, 0); p.block("Pole", -114.5, -38.5, -113.5, -37.5, TOP, 119, STEEL, "Props", shadow=False); p.prop("bracket", -114, 119, -34, SOUTH, (4,), colour="#2c3034", look="Metal", shadow=False)
    # a churchyard for show
    for k, (x, z) in enumerate(((-186, -36), (-180, -30), (-187, -26), (-174, -36), (-168, -30), (-186, -96), (-178, -101))):
        p.prop("grave", x, TOP, z, 180 + (k * 37) % 30 - 15, (k % 3,), 1, "#6a6e70", "Slate", "Details")
    # the ghost train
    dark = ("Brick", "#40404a")
    p.block("GhostTrain", -190, 28, -160, 56, TOP - 1, 120, dark); p.roof(-190, 28, -160, 56, 120); p.block("GhostTrain", -190, 34, -174, 50, 120, 134, dark); p.roof(-190, 34, -174, 50, 134)
    p.prop("ghost_front", -160, TOP, 42, EAST, colour="#ffffff", group="Buildings"); p.prop("ghost_eyes", -160, TOP, 42, EAST, colour="#6fd890", look="Neon", group="Buildings", shadow=False, tag="Flicker", light=dict(color="#7fd890", range=34, brightness=1.1))
    p.prop("cornice", -175, 120, 42, 0, (30, 28), colour="#6a6a74", group="Buildings", shadow=False); p.sign("GHOST TRAIN", -161, 120, 42, EAST, 24, 6, "#7fd890")
    p.stall(-104, 38, WEST, "fortune", PURPLE, "PALMS", glow=MINT)
    for a in ((-178, 14), (-116, 20), (-100, -34), (-186, -14), (-160, 66), (-100, -72)):
        p.pole(*a)
    for x, y, z in ((-140, 136, 26), (-110, 158, 38), (-140, 162, -30), (-160, 150, -40), (-186, 142, -66), (-150, 146, -100), (-108, 168, -52)):
        p.float(x, y, z, p.rng.choice((PURPLE, BLUE, RED)))
    for x, z in ((-98, 18), (-98, -18), (-116, 30), (-166, 20), (-166, -20), (-186, 72), (-120, -96), (-190, -60)):
        p.street_lamp(x, z)


# The coaster --------------------------------------------------------------------------------------------------------------
def on_land(p):
    lands = [s for s in p.solids if s["group"] == "Ground" and s["name"].startswith(("Land", "Bridge", "Pier"))]

    def ask(x, z):
        for s in lands:
            sx, _, sz = s["size"]
            dx, dz = x - s["at"][0], z - s["at"][2]
            if s["shape"] == "Drum":
                if dx * dx + dz * dz <= (sz / 2) ** 2:
                    return True
            elif abs(dx) <= abs(sx) / 2 and abs(dz) <= abs(sz) / 2:
                if s["shape"] != "Tri" or (dx / sx + 0.5) + (dz / sz + 0.5) <= 1:
                    return True
        return False
    return ask


def bodies(s):
    """What a solid takes up, as upright boxes or discs: (x, z, half length, half width, yaw, from, to, round)"""
    x, y, z = s["at"]
    sx, sy, sz = (abs(v) for v in s["size"])
    if s["shape"] == "Drum":
        return [(x, z, sz / 2, sz / 2, 0, y - sx / 2, y + sx / 2, True)]
    if not s.get("tilt"):
        return [(x, z, sx / 2, sz / 2, s["yaw"], y - sy / 2, y + sy / 2, False)]
    a, t = math.radians(s["yaw"]), math.radians(s["tilt"])
    n = max(1, int(sx / 4))
    flat, rise = sx * math.cos(t), sx * math.sin(t)
    out = []
    for k in range(n):
        u = (k + 0.5) / n - 0.5
        high = abs(rise) / n / 2 + sy / 2 * abs(math.cos(t))
        out.append((x + math.cos(a) * flat * u, z - math.sin(a) * flat * u, abs(flat) / n / 2 + sy / 2 * abs(math.sin(t)), sz / 2, s["yaw"], y + rise * u - high, y + rise * u + high, False))
    return out


def inside(b, x, z, margin):
    dx, dz = x - b[0], z - b[1]
    if b[7]:
        return dx * dx + dz * dz < (b[2] + margin) ** 2
    a = math.radians(b[4])
    u, w = dx * math.cos(a) - dz * math.sin(a), dx * math.sin(a) + dz * math.cos(a)
    return abs(u) < b[2] + margin and abs(w) < b[3] + margin


def supports(p):
    """Where the track stands on legs: [(top left, foot left, top right, foot right)]. Keeps out of buildings, plazas and avenues."""
    land = on_land(p)
    taken = [b for s in p.solids if s["grid"] and s["group"] not in ("Ground", "Coaster") for b in bodies(s)]
    plazas = [(138, 0), (0, 138), (-138, 0), (0, -138)]

    def fits(q, side):
        (x, y, z), foot = q
        if any(math.hypot(foot[0] - a, foot[2] - b) < 20.5 for a, b in plazas) or (abs(foot[0]) < 11 and abs(foot[2]) > 50) or (abs(foot[2]) < 11 and abs(foot[0]) > 50):
            return False
        for k in range(13):
            t = k / 12
            px, py, pz = (i + (j - i) * t for i, j in zip((x, y, z), foot))
            if any(inside(b, px, pz, 1.4) and b[5] - 1 < py < b[6] + 1 for b in taken):
                return False
        return True
    out = []
    for run in track():
        last = -99
        for i in range(2, len(run) - 2):
            (q, _, loop) = run[i]
            if loop or (i - last) * STEP < 24 or q[1] < TOP + 12:
                continue
            a, b = run[i - 1][0], run[i + 1][0]
            hx, hz = b[0] - a[0], b[2] - a[2]
            n = math.hypot(hx, hz)
            nx, nz = -hz / n, hx / n
            spread = 3.4 + min(8, (q[1] - TOP) * 0.09)
            pair = []
            for side in (-1, 1):
                top = (q[0] + nx * 2.4 * side, q[1] - 1.2, q[2] + nz * 2.4 * side)
                fx, fz = q[0] + nx * spread * side, q[2] + nz * spread * side
                foot = (fx, TOP - 1 if land(fx, fz) else BED, fz)
                if fits((top, foot), side):
                    pair.append((top, foot))
            if len(pair) == 2:
                out.append((*pair[0], *pair[1]))
                last = i
    return out


def coaster(p):
    legs = supports(p)
    for a, b, c, d in legs:
        p.bar("CoasterLeg", b, a, 1.2, TRACK, "Coaster"); p.bar("CoasterLeg", d, c, 1.2, TRACK, "Coaster")
    p.legs = legs
    runs = track()
    for run in runs:
        for i in range(0, len(run) - 1, 3):
            j = min(i + 3, len(run) - 1)
            # sunk by half its height, so that feet are where the sleepers are
            a, b = (tuple(q[k] - u[k] * 0.6 for k in range(3)) for q, u, _ in (run[i], run[j]))
            p.bar("Track", a, b, 6, TRACK, "Coaster", 1.2)["hidden"] = True
    count = sum((len(run) - 2) // SECTION + 1 for run in runs)
    for k in range(count):
        p.prop("track_section", 0, 0, 0, 0, (k,), colour="#ffffff", look="Metal", group="Coaster")
    p.prop("coaster_braces", 0, 0, 0, 0, (0,), colour=TEAL, look="Metal", group="Coaster", shadow=False); p.prop("coaster_braces", 0, 0, 0, 0, (1,), colour=TEAL, look="Metal", group="Coaster", shadow=False)
    L = LOOP
    for s in (-1, 1):
        z = L["z"] - L["aside"] * (0.25 if s < 0 else 0.75)
        for dz in (-5, 5):
            p.bar("LoopLeg", (L["x"] + s * 27, TOP - 1, z + dz), (L["x"] + s * (L["r"] + 1.6), L["y"] + L["r"], z), 1.4, TRACK, "Coaster")
    p.hook(L["x"], L["y"] + L["r"], L["z"] - 5, 15)
    # what is left of the trains: one stopped on the lift hill, one in the station, one that did not make it over the gap
    def train(run, places, c):
        for i in places:
            (a, u, _), (b, _, _) = run[i - 1], run[i + 1]
            q = run[i][0]
            flat = math.hypot(b[0] - a[0], b[2] - a[2])
            yaw, tilt = -math.degrees(math.atan2(b[2] - a[2], b[0] - a[0])), math.degrees(math.atan2(b[1] - a[1], flat))
            t = math.radians(tilt)
            at = (q[0] - math.sin(t) * 2.4 * (b[0] - a[0]) / flat, q[1] + math.cos(t) * 2.4, q[2] - math.sin(t) * 2.4 * (b[2] - a[2]) / flat)
            p.solid("CoasterCar", at, (8, 3.6, 5), ("Metal", c), "Coaster", yaw, tilt=tilt)["hidden"] = True
            p.prop("coaster_car", *at, yaw, (i == places[-1],), 1, c, "Metal", "Coaster", tilt=tilt)
    train(runs[0], (4, 7, 10), YELLOW); train(runs[0], (31, 34, 37, 40), RED)
    p.solid("CoasterCar", (-134, TOP + 1.8, 34), (8, 3.6, 5), ("Metal", BLUE), "Coaster", 60)["hidden"] = True; p.prop("coaster_car", -134, TOP + 1.8, 34, 60, (True,), 1, BLUE, "Metal", "Coaster")
    p.solid("FallenTrack", (-120, 106, 44), (26, 1.2, 6), TRACK, "Coaster", 100, tilt=24)["hidden"] = True; p.prop("fallen_track", -120, 106, 44, 100, (), 1, TEAL, "Metal", "Coaster", tilt=24)
    # lamps under the track, where it crosses open ground or water
    for run, places in ((runs[0], (18, 26, 58, 74, 112, 132, 158, 176)), (runs[1], (6, 16, 30))):
        for i in places:
            if i < len(run) - 1:
                q = run[i][0]
                p.hook(q[0], q[1] - 9, q[2], 5)


SECTION = 19


# Greenery and litter ---------------------------------------------------------------------------------------------------------
def nature(p):
    land = on_land(p)
    taken = [b for s in p.solids if s["grid"] and s["group"] != "Ground" for b in bodies(s) if b[5] < TOP + 22]
    open_ = [(138, 0, 30), (0, 138, 28), (-138, 0, 30), (0, -138, 28), (142, 142, 34), (0, 0, 64)]

    def free(x, z, r):
        if any(math.hypot(x - a, z - b) < c for a, b, c in open_) or abs(x) < 15 or abs(z) < 15:
            return False
        if not all(land(x + dx * (r + 2), z + dz * (r + 2)) for dx in (-1, 0, 1) for dz in (-1, 0, 1)):
            return False
        return not any(inside(b, x, z, r) for b in taken)
    fixed = [(-172, 92), (-182, 112), (-160, 118), (-78, 168), (-90, 188), (-132, 158), (-146, 176), (-124, 188), (-184, -72), (-104, -88), (-92, -58), (-30, -184), (-104, -164), (186, 104), (190, 126), (120, 178), (-92, 30), (92, 60), (92, -60), (-190, -120)]
    near = [(q[0], q[2]) for q in p.hooks]
    n = 0
    for k in range(900):
        x, z = fixed[k] if k < len(fixed) else (p.rng.uniform(-190, 190), p.rng.uniform(-190, 190))
        edge = max(abs(x), abs(z)) > 165 or k < len(fixed)
        if n < 44 and edge and free(x, z, 4) and all(math.hypot(x - a, z - b) > 6 for a, b in near):
            p.tree(x, z, n % 3, p.rng.uniform(0.85, 1.35))
            taken.append((x, z, 6, 6, 0, TOP, TOP + 20, True))
            n += 1
    for k in range(520):
        x, z = p.rng.uniform(-192, 192), p.rng.uniform(-192, 192)
        if free(x, z, 1.5) and p.rng.random() < 0.62:
            paved = 96 < abs(x) < 114 and abs(z) < 112 or 96 < abs(z) < 112 and abs(x) < 112 or (x > 98 and abs(z) < 84)
            if not paved:
                p.prop("grass", x, TOP - 0.1, z, k * 53 % 360, (k % 3,), p.rng.uniform(0.8, 1.5), p.rng.choice(("#5a6440", "#6a6844", "#4c5a3c")), "SmoothPlastic", "Vegetation", False)
    clutter = (("bench", "#6a5644", "Wood"), ("bin", "#4a5a50", "Metal"), ("fence", "#5a4a40", "Wood"), ("litter", "#ffffff", "SmoothPlastic"), ("poster", "#ffffff", "SmoothPlastic"), ("bear", "#8a6a50", "Fabric"))
    done = 0
    for k in range(700):
        x, z = p.rng.uniform(-186, 186), p.rng.uniform(-186, 186)
        if done < 78 and free(x, z, 3):
            piece, colour, look = clutter[done % len(clutter)]
            p.prop(piece, x, TOP + 0.05, z, p.rng.choice((0, 90, 180, 270)) + p.rng.uniform(-14, 14), (), 1, colour, look, "Details", False)
            taken.append((x, z, 6, 6, 0, TOP, TOP + 4, True))
            done += 1


# ----------------------------------------------------------------------------------------------------------------------------
CELL, MARGIN = 6, 2.2


def streets(p):
    """A map of the ground for the bots: `.` can be walked, `#` cannot. One row per z, one character per x."""
    n = 66
    first = -(n * CELL) / 2
    land = on_land(p)
    walls = [b for s in p.solids if s["grid"] and s["group"] != "Ground" for b in bodies(s) if b[6] > TOP + 0.6 and b[5] < TOP + 6.5]
    rows = []
    for j in range(n + 8):
        z = first + (j + 0.5) * CELL
        row = ""
        for i in range(n):
            x = first + (i + 0.5) * CELL
            good = all(land(x + dx, z + dz) for dx in (-MARGIN, 0, MARGIN) for dz in (-MARGIN, 0, MARGIN)) and not any(inside(b, x, z, MARGIN) for b in walls)
            row += "." if good else "#"
        rows.append(row)
    return dict(cell=CELL, x=first, z=first, rows=rows)


SHAPES = {"Block": 0, "Wedge": 1, "Drum": 2, "Pipe": 3, "Tri": 4}


def boxes(p):
    """As in the city, and: shape 4 is three-cornered ground (its size along x and z has a sign), a ninth number leans the box"""
    tidy = lambda v: round(v) if abs(v - round(v)) < 1e-6 else round(v, 3)
    return [[tidy(v) for v in (*s["at"], *s["size"], s["yaw"])] + [SHAPES[s["shape"]]] + ([tidy(s["tilt"])] if s["tilt"] else []) for s in p.solids if not s.get("ghost") and s["grid"]]


def lay_out():
    p = Park()
    ground(p); wheel(p); island(p); north(p); works(p); south(p); west(p); coaster(p)
    outer = [dict(name=f"Outer{i + 1}", district=d, angle=a, position=[x, TOP, z], apothem=22, thickness=3)
             for i, (d, a, x, z) in enumerate((("Works", 0, 138, 0), ("Midway", 90, 0, 138), ("Courtyard", 180, -138, 0), ("Underpass", 270, 0, -138)))]
    lofts = [("High1", 45, 76, 136, 74), ("High2", 135, -78, 134, 70), ("High3", 225, -76, 148, -74), ("High4", 315, 76, 146, -74)]
    for (n, a, x, y, z), c in zip(lofts, (RED, BLUE, PURPLE, YELLOW)):  # each hangs from an old balloon
        p.hook(x, y + 20, z, 0)
        p.prop("airship", x, y + 23, z, a, colour=c, look="Fabric", group="Balloons")
        for dx, dz in ((1, 1), (1, -1), (-1, 1), (-1, -1)):
            p.cable((x + dx * 7.5, y, z + dz * 7.5), (x + dx * 2.4, y + 25, z + dz * 2.4))
    nature(p)
    layout = dict(
        kind="Park", top=TOP, bounds=dict(radius=290, floor=62),
        centre=dict(name="Plaza", position=[0, TOP, 0], apothem=28, thickness=3, depth=40),
        outer=outer,
        elevated=[dict(name=n, angle=a, position=[x, y, z], apothem=11, thickness=2) for n, a, x, y, z in lofts],
        bridges=[dict(name=f"Bridge{i + 1}", angle=o["angle"], **{"from": 28, "to": 116}, width=20, planks=0, thickness=2.5, top=TOP) for i, o in enumerate(outer)],
        movers=[dict(name="Mover1", **{"from": [-150, 104, -141], "to": [-150, 204, -141]}, size=[14, 1.6, 10], period=22, phase=0),
                dict(name="Mover2", **{"from": [74, 72, -38], "to": [74, 72, 38]}, size=[10, 6, 16], period=26, phase=0),
                dict(name="Mover3", **{"from": [-76, 72, -34], "to": [-76, 72, 100]}, size=[10, 6, 16], period=40, phase=0.5)],
        pads=[dict(name=f"Pad{i + 1}", position=[x, TOP, z], radius=3.5, target=t)
              for i, (x, z, t) in enumerate(((46, 33, "High1"), (94, 96, "High1"), (-46, 33, "High2"), (-40, 95, "High2"), (-46, -33, "High3"), (-94, -96, "High3"), (46, -33, "High4"), (94, -94, "High4")))],
        vents=[dict(name=f"Vent{i + 1}", position=[x, TOP, z], radius=4.5) for i, (x, z) in enumerate(((0, 38), (131, 14), (-14, 131), (-131, -14), (14, -131)))],
        healthPads=[dict(name=f"Health{i + 1}", position=[x, y, z], radius=r) for i, (x, y, z, r) in enumerate((
            (142, TOP, 142, 3.6), (143, TOP + 0.5, -157, 3.6), (-151, TOP, -57, 3.6), (-108, TOP, 110, 3.2), (-158, 208, -154, 3.0)))],
        pillars=[], arches=[], perches=[],
        spawns=[dict(name=f"Spawn{i + 1}", position=[x, y, z]) for i, (x, y, z) in enumerate((
            (131, 100, -14), (142, 100, 19), (172, 100, 4), (0, 100, 170), (20, 100, 134), (0, 100, 206), (-144, 100, 22), (-148, 100, -20), (-172, 100, 0), (0, 100, -172), (16, 100, -138), (-18, 100, -150),
            (0, 100, 50), (0, 100, -50), (50, 100, 0), (-50, 100, 0), (104, 100, -124), (-108, 100, -114), (128, 100, 128), (-96, 100, 156), (-176, 100, 84), (84, 100, 166)))],
        flags=[[156, TOP, 0], [-156, TOP, 0]],
        lobbyCamera=dict(position=[-96, 150, 214], lookAt=[0, 158, 0]),
        ledges=[[round(v, 1) for v in e] for e in p.shores],
        roofs=[[round(v, 1) for v in r] for r in p.roofs],
        streets=streets(p),
        boxes=boxes(p),
    )
    layout["hooks"] = [dict(name=f"Hook{i + 1}", position=[round(v, 2) for v in h], bare=True) for i, h in enumerate(p.hooks)]
    return p, layout


def write(layout):
    return city_plan.write(layout, "Park", "Made by tools/blender/park_plan.py: change that and run it, not this file. Same form as City.json. `ledges`: the shores. `roofs`: flat places above the ground (x0, z0, x1, z1, y). `boxes`: everything solid; a ninth number leans one.")


if __name__ == "__main__":
    plan, layout = lay_out()
    path = write(layout)
    print(f"{os.path.relpath(path, ROOT)}: {os.path.getsize(path) // 1024} KB, {len(plan.solids)} solid parts, {len(plan.props)} pieces, {len(layout['hooks'])} hook points, {len(layout['roofs'])} roofs, {len(plan.legs)} pairs of coaster legs, {len(plan.lamps())} lamps")
    print("\n".join(layout["streets"]["rows"]))
