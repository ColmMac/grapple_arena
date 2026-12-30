"""Puts the arena together from src/shared/Layouts/<name>.json: which piece goes where, what people stand on, and what moves.

Result: meshes (name -> kit.Mesh) and a flat list of parts that tools/bake.luau turns into assets/roblox/Arena.rbxm.
Placements are Blender matrices (z up). A layout angle runs from Roblox +x to +z, which is clockwise in Blender.
"""
import json, math, os, random
import numpy as np
from mathutils import Matrix, Vector
from kit import *
import pieces as p

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
AXES = np.array([[1, 0, 0], [0, 0, 1], [0, -1, 0]], float)  # Blender -> Roblox

# Neon comes out much brighter in the game than its colour says, hence the deep tones
CORE_GLOW, PAD_GLOW, VENT_GLOW, LAMP = "#7a45ff", "#22b8ff", "#ff5a1a", "#ff9a3c"
MATTE = "Plaster"  # SmoothPlastic shines too much for a floor or a cloud
# Moss, cloth and light of each outer island, so that you always know which one you are looking at
STYLE = {
    "Outer1": dict(moss=("#b9c552", "#8fa645", "#5f7a38"), accent="#ff9a24", flower=("#ffd34d", "#ff9d3b")),
    "Outer2": dict(moss=("#7fd09a", "#4fae86", "#2f7f73"), accent="#46dccf", flower=("#c6fff2", "#7fe0ff")),
    "Outer3": dict(moss=("#a9bd55", "#7a9a44", "#52703b"), accent="#e0484f", flower=("#ff6b62", "#ff9a86")),
    "Outer4": dict(moss=("#94ca55", "#63a548", "#437d3f"), accent="#4a78e8", flower=("#8fb2ff", "#e6ecff")),
    # the islands of the flags, in the colours of the teams (ModeConfig.Teams)
    "Base1": dict(moss=("#86c777", "#559f66", "#38755a"), accent="#3f86f0", flower=("#8fc4ff", "#e6f2ff"), glow="#2a6cff"),
    "Base2": dict(moss=("#c2b95a", "#93994a", "#66703c"), accent="#e8443f", flower=("#ff7d6b", "#ffc0a8"), glow="#ff352c"),
}


def cframe(m):
    """Roblox CFrame:GetComponents() order from a Blender matrix without scale"""
    m = np.array(m, float)
    r = AXES @ m[:3, :3] @ AXES.T
    t = AXES @ m[:3, 3]
    return [*t, *r.ravel()]


def from_axes(pos, x, y, z):
    """The same from Roblox vectors"""
    return [*map(float, pos), x[0], y[0], z[0], x[1], y[1], z[1], x[2], y[2], z[2]]


def spot(pos, angle=0.0):
    """Blender matrix for a Roblox position and a layout angle"""
    return Matrix.Translation((pos[0], -pos[2], pos[1])) @ Matrix.Rotation(-math.radians(angle), 4, "Z")


def shift(x=0, y=0, z=0, turn=0.0, scale=1.0, lean=0.0):
    return Matrix.Translation((x, y, z)) @ Matrix.Rotation(math.radians(turn), 4, "Z") @ Matrix.Rotation(math.radians(lean), 4, "Y") @ Matrix.Scale(scale, 4)


class Arena:
    def __init__(self, name, meshes, block=None):
        """meshes: finished shapes, shared by all arenas. block: only this part of the layout"""
        self.layout = json.load(open(os.path.join(ROOT, f"src/shared/Layouts/{name}.json"), encoding="utf8"))
        if block:
            self.layout = dict(self.layout[block], top=self.layout["top"], elevated=self.layout["elevated"])
        self.meshes, self.parts, self.groups, self.shown = meshes, [], {}, []

    def group(self, path, kind="Folder", pivot=None, **attributes):
        self.groups[path] = dict(kind=kind, attributes=attributes, pivot=pivot)

    def mesh(self, name, shape, **how):
        """Finishes a shape once and remembers it under Arena/<name>"""
        key = f"Arena/{name}"
        if key not in self.meshes:
            self.meshes[key] = finish(shape() if callable(shape) else shape, key, **how)
        return key

    def put(self, path, name, key, at, colour="#ffffff", look="SmoothPlastic", shadow=True, light=None):
        """Places a mesh"""
        m = self.meshes[key]
        at = Matrix(at)
        loc, rot, scale = at.decompose()
        lo, hi = m.lo, m.hi
        mid = at @ Vector((lo + hi) / 2)
        size = (hi - lo) * np.array(scale)
        flatm = Matrix.Translation(mid) @ rot.to_matrix().to_4x4()
        stand = hexed(m.average() * rgb(colour))
        self.parts.append(dict(path=path, name=name, cls="Part", cf=cframe(flatm), size=[size[0], size[2], size[1]], color=stand, material=look,
                               transparency=1, shadow=shadow, light=light,
                               attributes=dict(Mesh=key, MeshColor=colour, MeshOnly=True)))
        self.shown.append((m, look, colour, at))

    def solid(self, path, name, cf, size, colour, cls="Part", shape="Block", primary=False, pivot=None, collide=True, touch=False, query=True, material="SmoothPlastic", stand=None):
        """Something people stand on or bump into. Invisible, but in a sensible colour: MeshStore shows it if the mesh
        that should cover it (stand) could not be made."""
        self.parts.append(dict(path=path, name=name, cls=cls, shape=shape, cf=[float(v) for v in cf], size=[float(v) for v in size], color=colour, material=material,
                               transparency=1, shadow=False, collide=collide, touch=touch, query=query, primary=primary, pivot=pivot, attributes=dict(StandIn=f"Arena/{stand}") if stand else {}))

    # Collision -----------------------------------------------------------------------------------------------------------
    def octagon_boxes(self, path, name, pos, apothem, thickness, colour, stand, primary=False, pivot=None):
        """Four crossed boxes make the octagon exactly"""
        side = 2 * apothem * p.T8
        for k in range(4):
            a = math.radians(45 * k)
            x, z = (math.cos(a), 0, math.sin(a)), (-math.sin(a), 0, math.cos(a))
            self.solid(path, name if primary else f"{name}{k + 1}", from_axes((pos[0], pos[1] - thickness / 2, pos[2]), x, (0, 1, 0), z), (2 * apothem, thickness, side), colour,
                       primary=primary and k == 0, pivot=pivot, stand=stand)

    def triangle(self, path, name, corner, e1, l1, e2, l2, top, thickness, colour, **more):
        """A lying wedge with its right angle at `corner` (x, z) and legs along e1 and e2"""
        y, z = np.array([e1[0], 0, e1[1]]), -np.array([e2[0], 0, e2[1]])
        x = np.cross(y, z)
        c = np.array([corner[0], top - thickness / 2, corner[1]]) + y * l1 / 2 - z * l2 / 2
        self.solid(path, name, from_axes(c, x, y, z), (thickness, l1, l2), colour, cls="WedgePart", **more)


def build(name="Main", meshes=None):
    A = Arena(name, {} if meshes is None else meshes)
    L = A.layout
    for path in ("Static", "Collision", "Core", "Bridges", "High", "Pads", "Movers", "Vents", "Spawns"):
        A.group(path)
    if L.get("kind") == "Duel":
        small_centre(A, L)
    else:
        centre(A, L)
    standing(A, L)
    outer(A, L)
    rope_places(A, L)
    movable(A, L)
    sky(A, L)
    spawns(A, L)
    return A


def build_flags(meshes):
    """What only capture the flag has: ArenaService puts it into the big arena for such a match"""
    A = Arena("Main", meshes, "flagIslands")
    L = A.layout
    for path in ("Static", "Collision", "Bridges", "Pads", "Spawns"):
        A.group(path)
    for o in L["outer"]:
        flag_base(A, o)
    posts(A, L)
    rope_places(A, L, "Flag")
    bridges(A, L)
    pads(A, L)
    spawns(A, L)
    return A


def spawns(A, L):
    for s in L["spawns"]:
        x, y, z = s["position"]
        look = -np.array([x, 0, z]) / math.hypot(x, z)
        back = -look
        right = np.cross((0, 1, 0), back)
        A.solid("Spawns", s["name"], from_axes((x, y, z), right, (0, 1, 0), back), (4, 1, 4), "#ffffff", collide=False, query=False)


def along(q, d):
    """Roblox x and z of a point d studs along a bridge or on the line of an arch"""
    ox, oz = q.get("at", (0, 0))
    a = math.radians(q["angle"])
    return ox + math.cos(a) * d, oz + math.sin(a) * d


def base_of(q, top):
    ox, oz = q.get("at", (0, 0))
    return spot((ox, top, oz), q["angle"])


def centre(A, L):
    c = L["centre"]
    x, top, z = c["position"]
    ap, core, thick = c["apothem"], c["core"], c["thickness"]
    A.group("Static/Centre")
    A.mesh("RingRoad", lambda: p.ring_sector("road", 1), ao=0.55, reach=2.2, grade=p.patches(1, 0.05, 0.08))
    A.mesh("RingPad", lambda: p.ring_sector("pad", 2), ao=0.55, reach=2.2, grade=p.patches(2, 0.05, 0.08))
    for k in range(8):
        A.put("Static/Centre", f"Floor{k + 1}", "Arena/RingRoad" if k % 2 else "Arena/RingPad", spot((x, top, z), 45 * k), look=MATTE)
    A.mesh("Buttress", p.buttress, ao=0.4, reach=2)
    for k in range(8):
        a = math.radians(22.5 + 45 * k)
        r = ap / math.cos(math.pi / 8) - 0.7
        A.put("Static/Centre", f"Buttress{k + 1}", "Arena/Buttress", spot((x + r * math.cos(a), top, z + r * math.sin(a)), 22.5 + 45 * k))
    A.mesh("CentreRock", lambda: centre_rock(ap, core, thick), ao=0.75, reach=9, tint="#6a3a66")
    A.put("Static/Centre", "Rock", "Arena/CentreRock", spot((x, top, z)))
    A.mesh("CentreMoss", lambda: centre_moss(ap), ao=0.5, reach=2)
    A.put("Static/Centre", "Moss", "Arena/CentreMoss", spot((x, top, z)))
    A.mesh("ShaftGlow", lambda: join([box((0.3, 2 * 15 * p.T8 - 0.8, 0.5), "#ffffff", 0).at(15.0, 0, -3.25).turned("Z", 45 * k) for k in range(8)]), ao=0)
    A.put("Static/Centre", "ShaftGlow", "Arena/ShaftGlow", spot((x, top, z)), CORE_GLOW, "Neon", False)
    A.mesh("Banner", lambda: p.banner(5.0, 13.0), ao=0.35, reach=2)
    for k, colour in enumerate((STYLE["Outer4"]["accent"], STYLE["Outer1"]["accent"], STYLE["Outer2"]["accent"], STYLE["Outer3"]["accent"])):
        # on the walls below the launch pads, facing out
        a = 90 * k
        A.put("Static/Centre", f"Banner{k + 1}", "Arena/Banner", spot((x, top, z), a) @ shift(48.35, 0, -2.0, 180), colour)


def small_centre(A, L):
    """The middle of the duel arena: a meadow with two rings of stones round the same core"""
    c = L["centre"]
    ap = c["apothem"]
    here = spot(c["position"])
    A.group("Static/Centre")
    A.mesh("DuelMoss", lambda: p.meadow(ap, 26, STYLE["Outer2"]["moss"], n=96), ao=0.45, reach=2.5, grade=p.patches(6, 0.09))
    A.put("Static/Centre", "Ground", "Arena/DuelMoss", here, look=MATTE)
    A.mesh("DuelPaving", p.duel_paving, ao=0.3, reach=1.0, floor=-0.1)
    A.put("Static/Centre", "Paving", "Arena/DuelPaving", here, look=MATTE, shadow=False)
    A.mesh("DuelRock", lambda: p.cliff(ap, 36, 47, ((0.80, 12, 0.26, 0.32, 0.70), (0.45, 6, 0.34, 0.70, 0.95), (0.0, 1, 0.38, 1.0, 1.0)), -0.7), ao=0.75, reach=7, tint="#6a3a66")
    A.put("Static/Centre", "Rock", "Arena/DuelRock", here)


def standing(A, L):
    """What is solid in the middle, and the pillars on it"""
    c = L["centre"]
    x, top, z = c["position"]
    ap, core, thick = c["apothem"], c["core"], c["thickness"]
    small = L.get("kind") == "Duel"
    # what people stand on: eight boxes and sixteen wedges round the core
    s1, s2 = core * p.T8, ap * p.T8
    for k in range(8):
        a = math.radians(45 * k)
        out, side = (math.cos(a), math.sin(a)), (-math.sin(a), math.cos(a))
        mid = (core + ap) / 2
        floor = "DuelMoss" if small else "RingRoad" if k % 2 else "RingPad"
        A.solid("Collision", f"Ring{k + 1}", from_axes((x + out[0] * mid, top - thick / 2, z + out[1] * mid), (out[0], 0, out[1]), (0, 1, 0), (side[0], 0, side[1])), (ap - core, thick, 2 * s1), "#a3a2c4", stand=floor)
        for s, tag in ((-1, "A"), (1, "B")):
            corner = (x + out[0] * ap + side[0] * s1 * s, z + out[1] * ap + side[1] * s1 * s)
            A.triangle("Collision", f"Ring{k + 1}{tag}", corner, (-out[0], -out[1]), ap - core, (side[0] * s, side[1] * s), s2 - s1, top, thick, "#a3a2c4", stand=floor)
    for i, q in enumerate(L["pillars"]):
        broken = i % 2 == 1
        tag = "PillarBroken" if broken else "Pillar"
        A.mesh(tag, lambda: p.pillar(broken), ao=0.5, reach=2)
        A.mesh(tag + "Glow", lambda: p.pillar_glow(broken), ao=0)
        turn = math.degrees(math.atan2(q["position"][2], q["position"][0]))
        A.put("Static/Centre", q["name"], f"Arena/{tag}", spot(q["position"], turn))
        A.put("Static/Centre", q["name"] + "Glow", f"Arena/{tag}Glow", spot(q["position"], turn), CORE_GLOW, "Neon", False)
        px, py, pz = q["position"]
        A.solid("Collision", q["name"], from_axes((px, py + q["height"] / 2, pz), (0, 1, 0), (-1, 0, 0), (0, 0, 1)), (q["height"], 2 * q["radius"], 2 * q["radius"]), "#6d6f9e", shape="Cylinder", stand=tag)


def centre_rock(ap, core, thick):
    s = p.cliff(ap, 44, 7, ((0.855, 17, 0.17, 0.30, 0.62), (0.62, 11, 0.20, 0.62, 1.0)), -thick + 0.8, core + 1.8)
    rng = random.Random(3)
    for k in range(7):  # violet crystals growing down between the strands
        a = TAU * k / 7 + rng.uniform(-0.2, 0.2)
        r, h = rng.uniform(24, 40), rng.uniform(7, 13)
        for q in (1.0, 0.55):
            s += crystal(1.7 * q, h * q, 6, "#e3c4ff", 0.3, 14 if q < 1 else 5, 0, deep="#6d4bb4").mirrored("Z").turned("Z", rng.uniform(0, 360)).at((r + 2.4 * (1 - q)) * math.cos(a), (r + 2.4 * (1 - q)) * math.sin(a), -20 + rng.uniform(-3, 3))
    return s


def centre_moss(ap):
    """Moss has climbed over the wall in a few places, away from the bridges and pads"""
    rng = random.Random(8)
    out = []
    for k in range(8):
        for side in (-1, 1):
            if rng.random() < 0.25:
                continue
            f = side * rng.uniform(0.62, 0.86)
            y = f * ap * p.T8
            w, drop = rng.uniform(2.0, 3.4), rng.uniform(3.0, 6.5)
            n = 7
            V, F, C = [], [], []
            c = [rgb(h) for h in p.MOSS]
            for i in range(n):
                q = -1 + 2 * i / (n - 1)
                fall = drop * (1 - 0.75 * abs(q) ** 1.6) * rng.uniform(0.85, 1.1)
                yy = y + q * w
                reach = rng.uniform(1.2, 2.6) * (1 - 0.6 * q * q)
                for px, pz in ((ap - reach, 0.03), (ap - 0.1, 0.05), (ap + 0.42, -0.35), (ap + 0.5, -fall * 0.6), (ap + 0.1, -fall)):
                    V.append((px, yy, pz))
            for i in range(n - 1):
                for j, col in enumerate((c[1], c[0], c[1], c[2])):
                    q = i * 5 + j
                    F.append((q, q + 1, q + 6, q + 5)); C.append(col)
            out.append(Shape(V, F, np.array(C), 62).turned("Z", 45 * k))
    return join(out)


def dressing(seed, style, crystals=False):
    """Grass, flowers and stones of one outer island. Along the edge and in corners: the fighting space stays clear."""
    rng = random.Random(seed)
    out = []
    moss = style["moss"]

    def free(x, y, margin=0.0):
        return not (x < 0 and abs(y) < 5.6 + margin) and math.hypot(x - 4, y) > 11.0 + margin and math.hypot(x + 10.1, y + 12.4) > 5.6 + margin and p.in_octagon(x, y, 21.3 - margin * 0.4) and not (x > 16.5 and abs(y) < 11)

    def scatter(n, margin=0.0, rim=0.0):
        got, tries = [], 0
        while len(got) < n and tries < 4000:
            tries += 1
            x, y = rng.uniform(-22, 22), rng.uniform(-22, 22)
            if free(x, y, margin) and (rim == 0 or not p.in_octagon(x, y, rim)):
                got.append((x, y))
        return got
    for x, y in scatter(26, rim=15):
        out.append(p.tuft(rng, rng.uniform(0.7, 1.35), moss[rng.choice((0, 1, 1))], rng.choice((3, 4, 5))).at(x, y, -0.05))
    for x, y in scatter(6, 0.6, 14):  # flowers in small groups
        for _ in range(rng.choice((2, 3, 4))):
            out.append(p.flower(rng, rng.uniform(0.6, 1.0), rng.choice(style["flower"])).at(x + rng.uniform(-0.9, 0.9), y + rng.uniform(-0.9, 0.9), -0.05))
    for x, y in scatter(9, 0.2, 17):
        out.append(p.boulder(rng, rng.uniform(0.35, 0.8), points=9).paint(p.slate_paint(p.S1, p.S4, seed)).at(x, y, 0))
    for x, y in ((-17.5, 10.6), (-13.5, 16.3), (8.5, 18.6), (8.0, -18.9), (-17.6, -9.8)):  # one group in each quiet corner
        r = rng.uniform(1.0, 1.5)
        out.append(p.bush(rng, r, moss).at(x, y, -0.1))
        if rng.random() < 0.7:
            out.append(p.boulder(rng, rng.uniform(0.8, 1.2), points=11).paint(p.slate_paint(p.S2, p.S5, seed)).at(x + rng.uniform(-0.4, 0.4), y - math.copysign(1.9, y), 0))
        for k in range(3):
            a = rng.uniform(0, TAU)
            out.append(p.tuft(rng, rng.uniform(1.0, 1.6), moss[0], 5).at(x + 1.7 * math.cos(a), y * 0.96 + 1.5 * math.sin(a), -0.05))
    for side in (-1, 1):  # dark trees beside the landmark, outside the fighting space
        for q in range(2):
            h = rng.uniform(5.5, 9.5)
            out.append(p.pine(h, h * 0.30, "#2f6a5c", tiers=3, seed=seed + q + side).at(20.4 + q * 2.4 + rng.uniform(-0.4, 0.4), side * (10.2 + q * 0.6), (0.2, -0.4)[q]))
    if crystals:
        for x, y in scatter(5, 0.2, 17.5):
            for q in range(rng.choice((2, 3))):
                out.append(crystal(rng.uniform(0.22, 0.42), rng.uniform(1.2, 2.6), 5, "#aef7ea", 0.35, rng.uniform(5, 26), 0, deep="#2f7fae").turned("Z", rng.uniform(0, 360)).at(x + rng.uniform(-0.5, 0.5), y + rng.uniform(-0.5, 0.5), -0.1))
    return join(out)


def outer(A, L):
    for o in L["outer"]:
        name, pos, ap, thick = o["name"], o["position"], o["apothem"], o["thickness"]
        look = o.get("look", name)  # the island of the big arena it is made like
        i = int(look[-1]) - 1
        style = STYLE[look]
        path = f"Static/{name}"
        A.group(path)
        here = spot(pos, o["angle"])
        A.mesh(f"{look}Moss", lambda: p.meadow(ap, 20 + i, style["moss"]), ao=0.45, reach=2.5, grade=p.patches(i, 0.09))
        A.put(path, "Ground", f"Arena/{look}Moss", here, look=MATTE)
        A.mesh(f"{look}Paving", lambda: p.outer_paving(30 + i), ao=0.3, reach=1.0, floor=-0.1)
        A.put(path, "Paving", f"Arena/{look}Paving", here, look=MATTE, shadow=False)
        A.mesh(f"{look}Rock", lambda: p.cliff(ap, 30, 40 + i, ((0.79, 10, 0.30, 0.34, 0.72), (0.40, 5, 0.38, 0.72, 0.95), (0.0, 1, 0.40, 1.0, 1.0)), -0.7), ao=0.75, reach=6, tint="#6a3a66")
        A.put(path, "Rock", f"Arena/{look}Rock", here)
        A.mesh(f"{look}Dressing", lambda: dressing(50 + i, style, look == "Outer2"), ao=0.0, grade=lambda P, N: np.repeat(0.84 + 0.16 * np.clip(P[:, 2:3] / 0.8, 0, 1), 3, 1))
        A.put(path, "Dressing", f"Arena/{look}Dressing", here, shadow=False)
        A.mesh(f"{look}Mound", lambda: p.mound(random.Random(60 + i), 17.6, 27, 10.5, 2.6, 60 + i), ao=0.6, reach=4, tint="#6a3a66")
        A.put(path, "Mound", f"Arena/{look}Mound", here)
        A.octagon_boxes("Collision", name, pos, ap, thick, hexed(rgb(style["moss"][1])), f"{look}Moss")
        landmark(A, name, look, path, here, pos, o["angle"], style)
    posts(A, L)


def base_dressing(seed, style):
    """Grass, flowers, stones and trees along the edge of a flag's island. Paths, pad and the places to appear stay clear."""
    rng = random.Random(seed)
    out, moss = [], style["moss"]

    def free(x, y, margin=0.0):
        for turn in (135, 225):
            c, s = math.cos(math.radians(turn)), math.sin(math.radians(turn))
            if x * c + y * s > 0 and abs(y * c - x * s) < 5.8 + margin:
                return False
            if any(math.hypot(x - (20.5 * c - side * 11.3 * s), y - (20.5 * s + side * 11.3 * c)) < 3.4 + margin for side in (-1, 1)):
                return False  # the arches
        return math.hypot(x - 13, y) > 10 + margin and math.hypot(x + 24, y) > 5.6 + margin and p.in_octagon(x, y, 28.2 - margin * 0.4) and not (x > 23.5 and abs(y) < 13) and x + abs(y) < 32

    def scatter(n, margin=0.0, rim=0.0):
        got, tries = [], 0
        while len(got) < n and tries < 4000:
            tries += 1
            x, y = rng.uniform(-29, 29), rng.uniform(-29, 29)
            if free(x, y, margin) and not p.in_octagon(x, y, rim):
                got.append((x, y))
        return got
    for x, y in scatter(34, rim=19):
        out.append(p.tuft(rng, rng.uniform(0.7, 1.4), moss[rng.choice((0, 1, 1))], rng.choice((3, 4, 5))).at(x, y, -0.05))
    for x, y in scatter(8, 0.6, 19):
        for _ in range(rng.choice((2, 3, 4))):
            out.append(p.flower(rng, rng.uniform(0.6, 1.0), rng.choice(style["flower"])).at(x + rng.uniform(-0.9, 0.9), y + rng.uniform(-0.9, 0.9), -0.05))
    for x, y in scatter(10, 0.2, 22):
        out.append(p.boulder(rng, rng.uniform(0.35, 0.8), points=9).paint(p.slate_paint(p.S1, p.S4, seed)).at(x, y, 0))
    for side in (-1, 1):
        for x, y in ((1.5, 26.2), (9.0, 26.6)):  # bushes on the flanks
            out.append(p.bush(rng, rng.uniform(1.0, 1.4), moss).at(x, side * y, -0.1))
        for x, y in ((26.4, 14.0), (10.6, 28.0)):  # dark trees beside the towers
            h = rng.uniform(7.0, 11.0)
            out.append(p.pine(h, h * 0.30, "#2f6a5c", tiers=3, seed=seed + side + int(x)).at(x, side * y, -0.25))
    return join(out)


def flag_base(A, o):
    """The island of a flag: a gate behind the flag, a watchtower to either side of it, all in the colour of the team"""
    name, pos, ap, angle = o["name"], o["position"], o["apothem"], o["angle"]
    style, path, here = STYLE[name], f"Static/{name}", spot(pos, angle)
    A.group(path)
    A.mesh(f"{name}Moss", lambda: p.meadow(ap, 24 + o["team"], style["moss"], n=96), ao=0.45, reach=2.5, grade=p.patches(7, 0.09))
    A.put(path, "Ground", f"Arena/{name}Moss", here, look=MATTE)
    A.mesh("BasePaving", p.base_paving, ao=0.3, reach=1.0, floor=-0.1)
    A.put(path, "Paving", "Arena/BasePaving", here, look=MATTE, shadow=False)
    A.mesh("BaseRock", lambda: p.cliff(ap, 36, 48, ((0.80, 10, 0.30, 0.34, 0.72), (0.42, 5, 0.38, 0.72, 0.95), (0.0, 1, 0.40, 1.0, 1.0)), -0.7), ao=0.75, reach=7, tint="#6a3a66")
    A.put(path, "Rock", "Arena/BaseRock", here)
    A.mesh(f"{name}Dressing", lambda: base_dressing(56, style), ao=0.0, grade=lambda P, N: np.repeat(0.84 + 0.16 * np.clip(P[:, 2:3] / 0.8, 0, 1), 3, 1))
    A.put(path, "Dressing", f"Arena/{name}Dressing", here, shadow=False)
    A.octagon_boxes("Collision", name, pos, ap, o["thickness"], hexed(rgb(style["moss"][1])), f"{name}Moss")

    def block(tag, stand, turn, x, y, z, sx, sy, sz):
        """x: towards the back, y: to the side, both turned by `turn`"""
        q = math.radians(angle + turn)
        out, side = np.array([math.cos(q), 0, math.sin(q)]), np.array([-math.sin(q), 0, math.cos(q)])
        A.solid("Collision", f"{name}{tag}", from_axes(np.array(pos) + out * x + side * y + np.array([0, z, 0]), out, (0, 1, 0), side), (sx, sz, sy), p.ROCK[1] if "Mound" in tag else "#6d6f9e", stand=stand)
    # the gate
    s = 1.15
    A.mesh("BaseMound", lambda: p.mound(random.Random(66), 24.4, 34.5, 12.5, 2.6, 66, count=8), ao=0.6, reach=4, tint="#6a3a66")
    A.put(path, "Mound", "Arena/BaseMound", here)
    block("Mound", "BaseMound", 0, 29.4, 0, 0.5, 9, 24, 2.6)
    at = here @ shift(29.0, 0, 1.4, scale=s)
    A.put(path, "Gate", "Arena/Gate", at)
    A.put(path, "GateGlow", "Arena/GateGlow", at, style["glow"], "Neon", False, light=dict(color=style["accent"], range=18, brightness=0.7))
    for k in (-1, 1):
        block("Leg" + "AB"[k > 0], "Gate", 0, 29.0, 8 * s * k, 11, 5.3, 5.3, 20)
    block("Lintel", "Gate", 0, 29.0, 0, 1.4 + 19.1 * s, 5.3, 27 * s, 3.8 * s)
    # the towers
    A.mesh("TowerMound", lambda: p.mound(random.Random(67), 23.4, 33.5, 5.6, 2.2, 67, count=3), ao=0.6, reach=4, tint="#6a3a66")
    for k, turn in enumerate((-45, 45)):
        tag = "AB"[k]
        base = spot(pos, angle + turn)
        A.put(path, f"TowerMound{tag}", "Arena/TowerMound", base)
        block(f"TowerMound{tag}", "TowerMound", turn, 28.4, 0, 0.4, 9, 12, 2.4)
        up = base @ shift(28.6, 0, 1.0)
        A.put(path, f"Tower{tag}", "Arena/Tower", up)
        A.put(path, f"TowerGlow{tag}", "Arena/TowerGlow", up, LAMP, "Neon", False, light=dict(color=LAMP, range=14, brightness=0.7))
        A.put(path, f"Flag{tag}", "Arena/Flag", up @ shift(0, 0.2, 28.6, 25), style["accent"])
        A.put(path, f"Banner{tag}", "Arena/Banner", up @ shift(-5.0, 0, 15.2, 0, 0.7), style["accent"])
        block(f"Tower{tag}", "Tower", turn, 28.6, 0, 9.4, 9.4, 9.4, 18.4)


def posts(A, L):
    for b in L["bridges"]:
        A.mesh("Post", p.post, ao=0.45, reach=1.2)
        A.mesh("PostGlow", p.post_glow, ao=0)
        path = f"Static/{b['name']}Posts"
        A.group(path)
        n = 0
        for d in (b["from"] - 0.9, b["to"] + 0.9):
            for side in (-1, 1):
                n += 1
                m = base_of(b, b["top"]) @ shift(d, side * (b["width"] / 2 + 0.35), 0, 30)
                A.put(path, f"Post{n}", "Arena/Post", m)
                A.put(path, f"Lamp{n}", "Arena/PostGlow", m, LAMP, "Neon", False, light=dict(color=LAMP, range=12, brightness=0.8) if side > 0 else None)


ISLETS = {"Islet1": (5.2, 11, 70, 2), "Islet2": (3.6, 8, 71, 1), "Islet3": (4.4, 10, 72, 1)}  # radius, depth, seed, trees


def rope_places(A, L, prefix=""):
    """What is there for the grapple hook: arches over the mouths of the bridges, and small rocks all round to land on"""
    arches, perches = f"Static/{prefix}Arches", f"Static/{prefix}Perches"
    A.group(arches)
    A.group(perches)
    for q in L["arches"]:
        half, leg, under, lintel = q["half"], q["leg"], q["under"], q["lintel"]
        A.mesh("Arch", lambda: p.arch(half, leg, under, lintel), ao=0.5, reach=3)
        A.put(arches, q["name"], "Arena/Arch", base_of(q, L["top"]) @ shift(q["distance"]))
        ox, oz = q.get("at", (0, 0))
        a = math.radians(q["angle"])
        out, side = (math.cos(a), 0, math.sin(a)), (-math.sin(a), 0, math.cos(a))

        def block(tag, across, height, size):
            c = [(ox, 0, oz)[i] + out[i] * q["distance"] + side[i] * across for i in range(3)]
            A.solid("Collision", q["name"] + tag, from_axes((c[0], L["top"] + height, c[2]), out, (0, 1, 0), side), size, "#6d6f9e", stand="Arch")
        block("LegA", -half, under / 2, (leg, under, leg))
        block("LegB", half, under / 2, (leg, under, leg))
        block("Lintel", 0, under + lintel / 2, (leg, lintel, 2 * half + leg))
    for k, q in enumerate(L["perches"]):
        r, depth, seed, trees = ISLETS[q["mesh"]]
        A.mesh(q["mesh"], lambda: p.islet(r, depth, seed, trees, level=True), ao=0.6, reach=3, tint="#6a3a66")
        A.put(perches, q["name"], f"Arena/{q['mesh']}", spot(q["position"], 137 * k) @ Matrix.Scale(q["apothem"] / (0.95 * r), 4))
        A.octagon_boxes("Collision", q["name"], q["position"], q["apothem"], q["thickness"], p.MOSS[1], q["mesh"])


def landmark(A, name, look, path, here, pos, angle, style):
    """The one tall thing on each outer island, on the outer side so the floor stays free"""
    a = math.radians(angle)
    out, side = np.array([math.cos(a), 0, math.sin(a)]), np.array([math.sin(a), 0, -math.cos(a)])  # local +x and +y in Roblox

    def block(tag, stand, x, y, z, sx, sy, sz, lean=None):
        c = np.array(pos) + out * x + side * y + np.array([0, z, 0])
        X, Y = out, np.array([0.0, 1, 0])
        if lean:
            q = math.radians(lean)
            X, Y = out * math.cos(q) - Y * math.sin(q), Y * math.cos(q) + out * math.sin(q)
        A.solid("Collision", f"{name}{tag}", from_axes(c, X, Y, np.cross(X, Y)), (sx, sz, sy), p.ROCK[1] if tag == "Mound" else "#6d6f9e", stand=stand)

    block("Mound", f"{look}Mound", 22.4, 0, 0.5, 8.2, 20, 2.6)
    if look == "Outer1":
        at = here @ shift(22.0, 0, 1.5)
        A.mesh("Gate", p.gate, ao=0.5, reach=3)
        A.mesh("GateGlow", p.gate_glow, ao=0)
        A.put(path, "Landmark", "Arena/Gate", at)
        A.put(path, "LandmarkGlow", "Arena/GateGlow", at, style["accent"], "Neon", False, light=dict(color=style["accent"], range=15, brightness=0.6))
        for s in (-1, 1):
            block("Leg" + "AB"[s > 0], "Gate", 22.0, 8 * s, 10, 4.6, 4.6, 17.4)
        block("Lintel", "Gate", 22.0, 0, 20.6, 4.6, 27, 3.8)
    elif look == "Outer2":
        at = here @ shift(22.2, 0, 1.2)
        A.mesh("Grove", p.grove, ao=0.25, reach=4, tint="#5a8fd0")
        A.mesh("GroveGlow", p.grove_glow, ao=0)
        A.put(path, "Landmark", "Arena/Grove", at)
        A.put(path, "LandmarkGlow", "Arena/GroveGlow", at, "#2fe0d0", "Neon", False, light=dict(color=style["accent"], range=15, brightness=0.6))
        block("CrystalA", "Grove", 22.6, 0, 10, 4.4, 4.4, 20)
        block("CrystalB", "Grove", 22.2, 5.8, 6, 3.6, 4.6, 12)
        block("CrystalC", "Grove", 22.2, -5.8, 7, 3.6, 4.6, 14)
    elif look == "Outer3":
        at = here @ shift(22.0, 0, 0.6, 0, 1.0, 11) @ Matrix.Rotation(math.radians(9), 4, "X")
        A.mesh("GiantSword", p.fallen_sword, ao=0.5, reach=2.5)
        A.put(path, "Landmark", "Arena/GiantSword", at)
        block("Blade", "GiantSword", 23.6, 0.6, 9, 2.6, 5.4, 18, 11)
    else:
        at = here @ shift(22.4, 0, 1.2)
        A.mesh("Tower", p.tower, ao=0.5, reach=3)
        A.mesh("TowerGlow", p.tower_glow, ao=0)
        A.mesh("Flag", lambda: p.flag(9, 4.2), ao=0.2, reach=2)
        A.put(path, "Landmark", "Arena/Tower", at)
        A.put(path, "LandmarkGlow", "Arena/TowerGlow", at, LAMP, "Neon", False, light=dict(color=LAMP, range=14, brightness=0.7))
        A.put(path, "Flag", "Arena/Flag", at @ shift(0, 0.2, 28.6, 25), style["accent"])
        A.put(path, "BannerA", "Arena/Banner", at @ shift(-5.0, 0, 15.2, 0, 0.7), style["accent"])
        block("Tower", "Tower", 22.4, 0, 9.6, 9.4, 9.4, 18.4)


def movable(A, L):
    top = L["top"]
    core = L["centre"]["core"]
    A.group("Core")
    for k in range(8):
        path, angle = f"Core/Core{k + 1}", 45 * k
        A.group(path, "Model")
        a = math.radians(angle)
        out, side = (math.cos(a), math.sin(a)), (-math.sin(a), math.cos(a))
        s = core * p.T8
        pivot = cframe(spot((out[0] * core * 0.6, top, out[1] * core * 0.6), angle))
        for q, first in ((-1, True), (1, False)):
            A.triangle(path, "Hit", (out[0] * core, out[1] * core), (-out[0], -out[1]), core, (side[0] * q, side[1] * q), s, top, 4.0, "#8f8db5", primary=first, pivot=pivot if first else None, stand=f"Core{k % 2 + 1}")
        v = k % 2 + 1
        A.mesh(f"Core{v}", lambda: p.core_wedge(v), ao=0.5, reach=2)
        A.mesh(f"Rune{k + 1}", lambda: p.core_glow(k), ao=0)
        A.put(path, "Stone", f"Arena/Core{v}", spot((0, top, 0), angle), look=MATTE)
        A.put(path, "Glow", f"Arena/Rune{k + 1}", spot((0, top, 0), angle), CORE_GLOW, "Neon", False)
    bridges(A, L)
    platforms(A, L)
    pads(A, L)
    machines(A, L)


def bridges(A, L):
    for b in L["bridges"]:
        n, step = b["planks"], (b["to"] - b["from"]) / b["planks"]
        A.group(f"Bridges/{b['name']}", "Model")
        rng = random.Random(b["angle"])
        a = math.radians(b["angle"])
        for i in range(n):
            path = f"Bridges/{b['name']}/Plank{i + 1}"
            A.group(path, "Model")
            d = b["from"] + step * (i + 0.5)
            m = base_of(b, b["top"]) @ shift(d)
            v = (i * 2 + rng.randrange(2)) % 3 + 1
            x, z = along(b, d)
            c = (x, b["top"] - b["thickness"] / 2, z)
            A.solid(path, "Hit", from_axes(c, (math.cos(a), 0, math.sin(a)), (0, 1, 0), (-math.sin(a), 0, math.cos(a))), (step, b["thickness"], b["width"]), p.WOOD, primary=True, pivot=cframe(m), stand=f"Plank{v}")
            A.mesh(f"Plank{v}", lambda: p.plank(v), ao=0.5, reach=1.5)
            A.put(path, "Boards", f"Arena/Plank{v}", m @ shift(turn=180 * rng.randrange(2)))
            r = i + 1 if i < n / 2 else n - i
            if n > 8:
                rail = A.mesh(f"LongRail{r}", lambda: p.rail(r, n), ao=0)
            else:
                r += 4 - n // 2  # a short bridge has only the middle of the rope
                rail = A.mesh(f"Rail{r}", lambda: p.rail(r), ao=0)
            A.put(path, "Rail", rail, m @ shift(turn=0 if i < n / 2 else 180), shadow=False)


def platforms(A, L):
    A.mesh("HighTop", p.high_top, ao=0.5, reach=2)
    A.mesh("HighRock", p.high_rock, ao=0.7, reach=5, tint="#6a3a66")
    A.mesh("HighGlow", p.high_glow, ao=0)
    for h in L["elevated"]:
        path = f"High/{h['name']}"
        A.group(path, "Model")
        m = spot(h["position"])
        A.octagon_boxes(path, "Hit", h["position"], h["apothem"], h["thickness"], "#8f8db5", "HighTop", True, cframe(m))
        A.put(path, "Top", "Arena/HighTop", m, look=MATTE)
        A.put(path, "Rock", "Arena/HighRock", spot(h["position"], h["angle"]))
        A.put(path, "Glow", "Arena/HighGlow", m, PAD_GLOW, "Neon", False)


UPRIGHT = lambda pos, r, t: (from_axes((pos[0], pos[1] - t / 2, pos[2]), (0, 1, 0), (-1, 0, 0), (0, 0, 1)), (t, 2 * r, 2 * r))


def pads(A, L):
    A.mesh("Pad", p.pad_base, ao=0.3, reach=0.6)
    A.mesh("PadGlow", p.pad_glow, ao=0)
    where = {h["name"]: h["position"] for h in L["elevated"]}
    for q in L["pads"]:
        path, pos, to = f"Pads/{q['name']}", q["position"], where[q["target"]]
        A.group(path, "Model", Target=q["target"])
        turn = math.degrees(math.atan2(to[2] - pos[2], to[0] - pos[0]))
        A.solid(path, "Hit", *UPRIGHT(pos, q["radius"], 1.0), PAD_GLOW, shape="Cylinder", primary=True, touch=True, pivot=cframe(spot(pos)), stand="Pad")
        A.put(path, "Base", "Arena/Pad", spot(pos, turn), shadow=False)
        A.put(path, "Glow", "Arena/PadGlow", spot(pos, turn), PAD_GLOW, "Neon", False)


def machines(A, L):
    """Vents and moving platforms"""
    A.mesh("VentRock", p.vent_rock, ao=0.0)
    A.mesh("VentGlow", p.vent_glow, ao=0)
    for q in L["vents"]:
        path, pos = f"Vents/{q['name']}", q["position"]
        A.group(path, "Model")
        turn = math.degrees(math.atan2(pos[2], pos[0]))
        A.solid(path, "Hit", *UPRIGHT(pos, q["radius"], 1.0), "#5a4458", shape="Cylinder", primary=True, touch=True, pivot=cframe(spot(pos)), stand="VentRock")
        A.put(path, "Crust", "Arena/VentRock", spot(pos, turn), shadow=False)
        A.put(path, "Glow", "Arena/VentGlow", spot(pos, turn), VENT_GLOW, "Neon", False, light=dict(color=VENT_GLOW, range=12, brightness=0.8))
    A.mesh("Mover", p.mover_body, ao=0.5, reach=2)
    A.mesh("MoverGlow", p.mover_glow, ao=0)
    for q in L["movers"]:
        path, pos, size = f"Movers/{q['name']}", q["from"], q["size"]
        A.group(path, "Model")
        m = spot(pos)
        A.solid(path, "Hit", from_axes((pos[0], pos[1] - size[1] / 2, pos[2]), (1, 0, 0), (0, 1, 0), (0, 0, 1)), size, "#5fa3a8", primary=True, pivot=cframe(m), stand="Mover")
        A.put(path, "Body", "Arena/Mover", m)
        A.put(path, "Glow", "Arena/MoverGlow", m, PAD_GLOW, "Neon", False)


def sky(A, L):
    A.group("Static/Sky")
    far = [(20, 34, 81, 3, False), (26, 44, 82, 0, True), (16, 30, 83, 4, False)]
    for k, (r, d, seed, trees, ruin) in enumerate(far):
        A.mesh(f"Far{k + 1}", lambda: p.islet(r, d, seed, trees, ruin), ao=0.5, reach=12, tint="#6a3a66")
    rng = random.Random(4)
    for i in range(13):
        a = 360 * (i + rng.uniform(-0.3, 0.3)) / 13
        d = rng.uniform(300, 620)
        s = rng.uniform(0.8, 1.9)
        if abs((a - 238 + 180) % 360 - 180) < 22:
            d = 330; s = 0.8  # leave the view of the citadel open
        A.put("Static/Sky", f"Far{i + 1}", f"Arena/Far{i % 3 + 1}", spot((d * math.cos(math.radians(a)), 84 + rng.uniform(-46, 74), d * math.sin(math.radians(a))), rng.uniform(0, 360)) @ Matrix.Scale(s, 4), shadow=False)
    A.mesh("Citadel", p.citadel, ao=0.45, reach=40, tint="#5a3f7a")
    a = 238.0
    A.put("Static/Sky", "Citadel", "Arena/Citadel", spot((760 * math.cos(math.radians(a)), 95, 760 * math.sin(math.radians(a))), a) @ Matrix.Scale(1.15, 4), shadow=False)
    for k in range(3):
        s, grade = p.cloud(90 + k, (4, 3, 4)[k], (13, 12, 14)[k])
        A.mesh(f"Cloud{k + 1}", s, ao=0.0, grade=grade, soften=p.soft_cloud)
    n = 0
    # (how many, nearest, farthest, lowest, highest, smallest, largest)
    for count, near, distant, y0, y1, s0, s1 in ((5, 45, 120, 6, 26, 56, 90), (4, 90, 230, 20, 38, 28, 50), (5, 190, 320, 0, 30, 100, 150), (5, 380, 760, -14, 34, 170, 270)):
        for i in range(count):
            a = 360 * (i + rng.uniform(-0.35, 0.35)) / count + near
            d = rng.uniform(near, distant)
            n += 1
            A.put("Static/Sky", f"Cloud{n}", f"Arena/Cloud{n % 3 + 1}", spot((d * math.cos(math.radians(a)), rng.uniform(y0, y1), d * math.sin(math.radians(a))), rng.uniform(0, 360)) @ Matrix.Diagonal((1, 1, rng.uniform(0.75, 1.05), 1)) @ Matrix.Scale(rng.uniform(s0, s1), 4), look=MATTE, shadow=False)
    # outlines on the horizon
    for k, (a, d, y, size) in enumerate(((20, 1500, 70, 1.0), (140, 1700, 40, 1.25), (285, 1600, 95, 0.9))):
        A.mesh(f"Horizon{k + 1}", lambda: p.horizon(110 + k), ao=0)
        A.put("Static/Sky", f"Horizon{k + 1}", f"Arena/Horizon{k + 1}", spot((d * math.cos(math.radians(a)), y, d * math.sin(math.radians(a))), a + 90) @ Matrix.Scale(size, 4), look=MATTE, shadow=False)


def count(A):
    """Triangles as drawn, parts, and the number of different meshes"""
    drawn = sum(m.tris for m, *_ in A.shown)
    return dict(triangles=drawn, unique=sum(m.tris for m in A.meshes.values()), meshes=len(A.meshes), parts=len(A.parts))
