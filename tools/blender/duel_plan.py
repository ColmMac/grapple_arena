"""python tools/blender/duel_plan.py

The two small maps of duels, a piece of Blackwater and a piece of Hollowmere, in the same axes and with the same pieces as the big
ones (city_plan.py, park_plan.py), which stay as they are. Plain Python, no Blender needed. It leads to
  src/shared/Layouts/DuelCity.json and DuelPark.json   what the game has to know (written when this file is run)
  Plan.solids, Plan.props                              what city.py turns into the models

Both are fair by construction: only one half is drawn, and `both` adds the same again, turned by half a circle round the middle.
Team 1 begins in the east (+x), team 2 in the west. Both are as wide as the islands of duels: ground in the middle, water round it,
a bridge to each side. The two health pads lie on the line between the sides, as far from one team as from the other, and next to
the water, so that fetching health is a risk.
"""
import math, os, random, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import city_plan, park_plan
from city_plan import Plan, TOP, BED, SOUTH, EAST, NORTH, WEST, STEEL, DECK, CONCRETE, STONE, AMBER, CYAN, ROOT
from park_plan import Park, RED, CREAM, YELLOW, BLUE, PURPLE, TEAL, MINT, ROSE, WOOD, TURF, EARTH

FLOOR = 62  # below it somebody is out


# One half, and the same again --------------------------------------------------------------------------------------------------
def marks(p):
    return len(p.solids), len(p.props), len(p.hooks), len(p.roofs), len(p.lights), len(getattr(p, "shores", []))


def move(p, since, yaw=0, scale=1, to=(0, 0)):
    """Turns what was drawn since then round the middle at street level, makes it smaller, and moves it"""
    a = math.radians(yaw)
    c, n = round(math.cos(a), 9), round(math.sin(a), 9)

    def place(at):
        x, y, z = at[0] * scale, TOP + (at[1] - TOP) * scale, at[2] * scale
        return (x * c + z * n + to[0], y, -x * n + z * c + to[1])
    flat = lambda x, z: (lambda q: (q[0], q[2]))(place((x, TOP, z)))
    for s in p.solids[since[0]:]:
        s["at"], s["size"] = place(s["at"]), tuple(v * scale for v in s["size"])
        if s["shape"] == "Tri":  # the signs of its size say where its sides go
            assert yaw % 180 == 0
            s["size"] = (s["size"][0] * c, s["size"][1], s["size"][2] * c)
        elif s["shape"] != "Drum":
            s["yaw"] = (s["yaw"] + yaw) % 360
    for q in p.props[since[1]:]:
        q["at"], q["yaw"], q["scale"] = place(q["at"]), (q["yaw"] + yaw) % 360, tuple(v * scale for v in q["scale"])
    p.hooks[since[2]:] = [place(h) for h in p.hooks[since[2]:]]
    for i in range(since[3], len(p.roofs)):
        x0, z0, x1, z1, y = p.roofs[i]
        (ax, az), (bx, bz) = flat(x0, z0), flat(x1, z1)
        p.roofs[i] = (min(ax, bx), min(az, bz), max(ax, bx), max(az, bz), TOP + (y - TOP) * scale)
    for l in p.lights[since[4]:]:
        l["at"] = place(l["at"])
    for i in range(since[5], len(getattr(p, "shores", []))):
        x0, z0, x1, z1 = p.shores[i]
        p.shores[i] = [*flat(x0, z0), *flat(x1, z1)]


def both(p, draw):
    """draw(p, side): side 0 is the east, 1 the west. Only words and colours may depend on it."""
    draw(p, 0)
    since = marks(p)
    draw(p, 1)
    move(p, since, 180)


def round_edge(x, z, r, n):
    at = lambda k: (x + r * math.cos(math.tau * k / n), z + r * math.sin(math.tau * k / n))
    return [[*at(k), *at(k + 1)] for k in range(n)]


# Blackwater: a square under a small clock tower, between two quays ------------------------------------------------------------------
MID_X, MID_Z = 36, 46  # half of the block in the middle
QUAY = (54, -38, 92, 38)


def city_ground(p):
    pave, cobble, wet = ("Pavement", "#4a4e52"), ("Cobblestone", "#484a4d"), ("Asphalt", "#2b2e32")
    p.block("Land", -MID_X, -MID_Z, MID_X, MID_Z, BED, TOP, pave, "Ground")

    def half(p, side):
        p.block("Land", *QUAY, BED, TOP, cobble, "Ground")
        p.block("Bridge", MID_X, -9, QUAY[0], 9, TOP - 4, TOP, ("Slate", "#4b4f55"), "Ground")
        p.block("Bridge", MID_X, 27, QUAY[0], 33, TOP - 0.8, TOP, DECK, "Ground")
        p.prop("catwalk", 45, TOP, 30, 0, (18, 6), colour="#3a4046", look="Metal", group="Details", shadow=False)
        for a in ((20, -7, QUAY[2], 7), (-7, 20, 7, MID_Z)):
            s = p.block("Road", *a, TOP - 0.1, TOP + 0.06, wet, "Ground", shine=0.12, shadow=False, grid=False)
            s["ghost"] = True
        for x, z, s in ((27, 8, 1.1), (-5, 27, 1.2), (66, -5, 1.3), (70, 17, 0.9), (62, 31, 1.0)):
            p.prop("puddle", x, TOP + 0.1, z, (x * 37 + z * 11) % 360, (abs(int(x + z)) % 2,), s, "#1b2329", "Glass", "Details", False)
        # a stone ledge and a ladder above the water: a last chance
        p.block("Ledge", MID_X, -30, MID_X + 4, -14, 78, 80, STONE, "Ground")
        p.block("Ledge", QUAY[0] - 4, 12, QUAY[0], 24, 78, 80, STONE, "Ground")
        for x, z, yaw in ((MID_X, -22, EAST), (QUAY[0], 18, WEST), (QUAY[2], -8, EAST)):
            p.prop("ladder", x, 72, z, yaw, colour="#4a3a30", look="Metal", shadow=False)
        p.prop("grate", 21, TOP + 0.1, -12, 0, colour="#2a2d30", look="Metal", shadow=False, tag="Steam", group="Effects")
    both(p, half)
    s = p.block("Road", -20, -20, 20, 20, TOP - 0.1, TOP + 0.07, wet, "Ground", shine=0.12, shadow=False, grid=False)
    s["ghost"] = True


SMALL = 0.6  # the tower is that of the big city in this size, without the long shaft


def small_tower(p):
    """Four legs with open arches, a gallery, the room of the clock and a belfry"""
    stone, dark = ("Slate", "#51545a"), ("Slate", "#3f4349")
    since = marks(p)
    corner = {(1, 1): 45, (1, -1): 135, (-1, -1): 225, (-1, 1): 315}
    for (dx, dz), yaw in corner.items():
        x, z = dx * 16, dz * 16
        p.block("TowerLeg", x - 4, z - 4, x + 4, z + 4, TOP - 1, 139, stone, "ClockTower")
        p.prop("buttress", x, TOP, z, yaw, colour="#62656a", group="ClockTower")
        p.block("Pinnacle", dx * 21 - 2.2, dz * 21 - 2.2, dx * 21 + 2.2, dz * 21 + 2.2, 174, 190, stone, "ClockTower")
        p.prop("pinnacle", dx * 21, 190, dz * 21, 0, (4.4, 18), colour="#4b4f55", group="ClockTower")
        p.prop("statue", dx * 22.6, 142, dz * 22.6, yaw, scale=1.5, colour="#74787a", group="ClockTower")
    for yaw, x, z in ((SOUTH, 0, 1), (EAST, 1, 0), (NORTH, 0, -1), (WEST, -1, 0)):
        p.prop("tower_arch", x * 20, 139, z * 20, yaw, colour="#5d6066", group="ClockTower")
        p.prop("clock", x * 17.05, 158, z * 17.05, yaw, colour="#2a2624", look="Metal", group="ClockTower", shadow=False)
        p.prop("clock_glow", x * 17.05, 158, z * 17.05, yaw, colour="#dfa050", look="Neon", group="ClockTower", shadow=False, light=dict(color="#ffb765", range=40, brightness=1.3))
    p.block("Gallery", -25, -25, 25, 25, 139, 142, dark, "ClockTower")
    p.block("ClockRoom", -17, -17, 17, 17, 142, 171, stone, "ClockTower")
    p.block("Belfry", -24, -24, 24, 24, 171, 174, dark, "ClockTower")
    p.roofs.append((-24, -24, 24, 24, 174))
    p.block("Spire", -7, -7, 7, 7, 174, 196, stone, "ClockTower")
    p.prop("pinnacle", 0, 196, 0, 0, (14, 44), colour="#3f444a", group="ClockTower")
    move(p, since, 0, SMALL)
    p.beacon(0, 184.5, 0)
    p.hook(0, 118, 0, 3.4)  # under the vault
    for x, z, yaw in ((1, 0, EAST), (0, 1, SOUTH), (-1, 0, WEST), (0, -1, NORTH)):  # on arms, over the four ways out
        p.hook(x * 20, 131, z * 20, 0)
        p.prop("bracket", x * 20, 134, z * 20, yaw, (9.8,), colour="#2c3034", look="Metal", group="ClockTower", shadow=False)


def city_half(p, side):
    """The square with its two houses, and the quay of one team"""
    glow = (AMBER, CYAN)[side]
    # two houses: the low one with a water tower, the high one with a fire escape towards the square
    p.building(16, -46, 34, -30, 2, "gothic", shade=side)
    p.building(14, 34, 36, 46, 3, "brick", shade=side * 2)
    p.water_tower(26, -38, 124, 10, 5.5)
    p.escape(25, 34, NORTH, 3)
    p.solid("Vent", (30, 137.7, 41), (5, 3.4, 5), STEEL, "Rooftop"); p.prop("ac", 30, 136, 41, 0, colour="#5a6064", look="Metal", group="Rooftop", shadow=False)
    p.block("Chimney", 15.4, 41.4, 18.6, 44.6, 136, 144, ("Brick", "#4b3630"), "Rooftop"); p.prop("chimney_pots", 17, 144, 43, 0, colour="#5a4a40", group="Rooftop", shadow=False)
    p.sign(("THE LEDGER", "TIDEWAY")[side], 25, 136, 35.4, NORTH, 16, 5, glow)
    p.wall_lamp(25, -29.9, SOUTH)
    # low cover at the edge of the square
    p.solid("Dumpster", (30, TOP + 2, -24), (7, 4, 4.4), ("CorrodedMetal", "#2f4a44"), "Props"); p.prop("dumpster", 30, TOP, -24, 0, colour="#3a5a52", look="Metal", shadow=False)
    # the quay: a crane in one corner, a store in the other, a container and crates between
    crane = p.tower_crane(81, -29, math.degrees(math.atan2(-33, -81)), 92, 164)
    for d, drop in ((32, 36), (60, 30)):
        x, y, z = crane(d, drop)
        p.hook(x, y, z, 0); p.prop("hook_block", x, y + 2, z, colour="#7a5a2c", look="Metal", group="Cranes", shadow=False)
        p.cable((x - 0.6, y + 6, z), (x - 0.59, y + drop, z)); p.cable((x + 0.6, y + 6, z), (x + 0.61, y + drop, z))
    p.building(66, 24, 92, 38, 2, "warehouse", shade=side)
    p.sign(("FOUNDRY ST", "COLD STORE")[side], 79, 113, 23.4, NORTH, 20, 6, glow)
    p.container(60, -26, 0, 90, ("#6e3a2c", "#2f5560")[side]); p.roof_of(60, -26, 4, 10, 1)
    p.solid("Crates", (64, TOP + 2, 13), (5, 4, 5), ("WoodPlanks", "#54473a"), "Props"); p.prop("crates", 64, TOP, 13, 0, colour="#6a5a48", shadow=False)
    p.prop("cones", 70, TOP, -24, 40, colour="#b05a2a", shadow=False)
    # lanterns: over both bridges, over the health pad, on the quay and on the high roof
    for z in (-11.5, 11.5):
        p.block("Pole", 44.5, z - 0.5, 45.5, z + 0.5, BED, 129, STEEL, "Props", shadow=False)
    p.strung((45, -11.5), (45, 11.5), 128.5)
    p.strung((36, 40), (66, 30), 123)
    p.strung((-16, 40), (14, 40), 123.5)
    p.post_lamp(84, 15)
    p.post_lamp(56, -12)
    p.mast(20, 37.5, 136, 22)
    for x, z, yaw in ((33, -13, WEST), (57, 12, EAST), (88, -14, WEST), (11, 33, WEST)):
        p.street_lamp(x, z, yaw)
    for x, z in ((70, -37), (90, 8)):
        p.prop("ladder", x, 72, z, NORTH if x == 70 else EAST, colour="#4a3a30", look="Metal", shadow=False)


def roof_of(p, x, z, hx, hz, n):
    """The top of a pile of n containers"""
    p.roofs.append((x - hx, z - hz, x + hx, z + hz, TOP + 8.6 * n))


Plan.roof_of = roof_of


def city():
    p = Plan()
    p.rng = random.Random(5)
    city_ground(p)
    small_tower(p)
    both(p, city_half)

    def loft(p, side):  # a platform on ropes, from the jib of the crane
        x, y, z = 0, 122, -62
        p.hook(x, y + 22, z, 0)
        p.cable((x, y + 27, z), (x + 0.01, 164, z))
        for dx, dz in ((1, 1), (1, -1), (-1, 1), (-1, -1)):
            p.cable((x + dx * 7.5, y, z + dz * 7.5), (x, y + 27, z))
    both(p, loft)
    edges = []
    for x0, z0, x1, z1 in ((-MID_X, -MID_Z, MID_X, MID_Z), QUAY, (-QUAY[2], -QUAY[3], -QUAY[0], -QUAY[1])):
        edges += [[x0, z0, x1, z0], [x1, z0, x1, z1], [x1, z1, x0, z1], [x0, z1, x0, z0]]
    layout = dict(
        common("City", edges),
        centre=dict(name="Square", position=[0, TOP, 0], apothem=28, thickness=6, depth=40),
        outer=[dict(name="Outer1", district="East Quay", angle=0, position=[73, TOP, 0], apothem=19, thickness=5), dict(name="Outer2", district="West Quay", angle=180, position=[-73, TOP, 0], apothem=19, thickness=5)],
        elevated=[dict(name="High1", angle=270, position=[0, 122, -62], apothem=11, thickness=2), dict(name="High2", angle=90, position=[0, 122, 62], apothem=11, thickness=2)],
        bridges=[dict(name=f"Bridge{i + 1}", angle=a, **{"from": 28, "to": 56}, width=18, planks=0, thickness=4, top=TOP) for i, a in enumerate((0, 180))],
        pads=[dict(name="Pad1", position=[25, TOP, -17], radius=3.5, target="High1"), dict(name="Pad2", position=[-25, TOP, 17], radius=3.5, target="High2")],
        healthPads=[dict(name="Health1", position=[0, TOP, -37], radius=3.6), dict(name="Health2", position=[0, TOP, 37], radius=3.6)],
        spawns=spawns(((76, 0), (73, 11), (73, -11))),
        lobbyCamera=dict(position=[84, 158, 104], lookAt=[0, 116, 0]),
    )
    return finish(p, layout)


# Hollowmere: a small Ferris wheel on an island, between two shores with a helter-skelter each --------------------------------------------
ISLE, SHORE = 36, (56, 92, 30, 42)  # radius of the middle; the shore: x from, x to, half its length, and that behind the cut corners
STAND = (0, 60, 14)  # the islets in the north and south, each with a bandstand
WHEEL = 0.6  # of the big one


def park_ground(p):
    cobble, path, worn = ("Cobblestone", "#4c4b4a"), ("Cobblestone", "#54514d"), ("Pavement", "#55534f")
    p.drum("Land", 0, 0, ISLE, TOP - 3, TOP, cobble, "Ground"); p.drum("Bank", 0, 0, ISLE - 1.4, BED, TOP - 3, EARTH, "Ground")
    p.shores += round_edge(0, 0, ISLE - 0.2, 24)

    def half(p, side):
        x0, x1, z0, z1 = SHORE
        cut = x1 - (z1 - z0)
        for a in ((x0, -z0, x1, z0), (x0, z0, cut, z1), (x0, -z1, cut, -z0)):
            p.block("Land", *a, TOP - 3, TOP, TURF, "Ground")
            p.block("Bank", a[0] + 0.8, a[1], a[2] - 0.8, a[3], BED, TOP - 3, EARTH, "Ground")
        for s in (-1, 1):
            p.corner("Land", cut, s * z0, x1 - cut, s * (z1 - z0), TOP - 3, TOP, TURF); p.corner("Bank", cut, s * z0, (x1 - cut) * 0.95, s * (z1 - z0) * 0.95, BED, TOP - 3, EARTH)
        line = [(x0, -z1), (cut, -z1), (x1, -z0), (x1, z0), (cut, z1), (x0, z1), (x0, -z1)]
        p.shores += [[*a, *b] for a, b in zip(line, line[1:])]
        p.block("Bridge", ISLE - 2, -8.5, x0 + 2, 8.5, TOP - 2.5, TOP + 0.02, WOOD, "Ground")
        p.prop("bridge_rails", 46, TOP, 0, 0, scale=(20 / 38, 1, 17 / 24), colour="#5a4a3c", look="Wood", group="Ground")
        # the islet, and the narrow bridge to it
        x, z, r = STAND[0], -STAND[1], STAND[2]
        p.drum("Land", x, z, r, TOP - 3, TOP, TURF, "Ground"); p.drum("Bank", x, z, r - 1, BED, TOP - 3, EARTH, "Ground")
        p.shores += round_edge(x, z, r - 0.2, 12)
        p.block("Bridge", -4, -48, 4, -34, TOP - 1.5, TOP + 0.02, WOOD, "Ground")
        # paving, puddles, cracks
        p.ghost("Path", x0, -8, x1, 8, look=path, y=0.06); p.ghost("Path", 70, -18, 84, 27, look=worn, y=0.1)
        for k, (x, z, s) in enumerate(((27, 6, 1.1), (-8, 30, 0.9), (72, -6, 1.2), (80, 18, 0.9))):
            p.prop("puddle", x, TOP + 0.17, z, k * 47, (k % 2,), s, "#1c282c", "Glass", "Details", False)
        for k, (x, z) in enumerate(((19, 10), (-12, 20), (64, 4), (77, 20))):
            p.prop("crack", x, TOP + 0.18, z, k * 71, (k % 3,), 1.3, "#1f2021", "SmoothPlastic", "Details", False)
        for x, z, yaw in ((x0, 22, WEST), (x1, 4, EAST)):
            p.prop("ladder", x, 72, z, yaw, colour="#4a3a30", look="Metal", shadow=False)
        for a, b, c, d in (line[0] + line[1], line[2] + line[3], line[4] + line[5], (x0, -z1, x0, -12), (x0, 12, x0, z1)):  # turf that hangs over the edge
            n = int(math.hypot(c - a, d - b) // 12)
            out = 0 if b == d and b > 0 else 180 if b == d else 90 if a > 70 else 270
            for k in range(n):
                t = (k + 0.5) / n
                p.prop("roots", a + (c - a) * t, TOP - 2.6, b + (d - b) * t, out, (k % 3,), (1, 1, 1), "#5a5244", "SmoothPlastic", "Ground", False)
        for x, z in ((46, -28), (46, 30), (24, -58), (104, 0), (30, 84)):
            p.prop("mist", x, 64, z, tag="Mist", group="Effects", shadow=False, colour="#7f98a0")
    both(p, half)
    p.ghost("Round", 0, 0, look=("Pavement", "#5b5650"), y=0.05, r=27); p.ghost("Round", 0, 0, look=("Cobblestone", "#6a4a42"), y=0.1, r=10)


def small_wheel(p):
    """The wheel of the big park, smaller, and turned so that both sides see its face. Its lamps keep their size."""
    lamps, balloons = [], []
    p.hook = lambda x, y, z, *_, **__: lamps.append((x, y, z))
    p.float = lambda x, y, z, colour=RED: balloons.append((x, y, z, colour))
    since = marks(p)
    park_plan.wheel(p)
    move(p, since, 90, WHEEL)
    del p.hook, p.float
    place = lambda x, y, z: (z * WHEEL, TOP + (y - TOP) * WHEEL, -x * WHEEL)
    for at in lamps[1:]:  # without the one under it: here people would bump into it
        p.hook(*place(*at), 0)
    for x, y, z, colour in balloons:
        p.float(*place(x, y, z), colour)


def park_half(p, side):
    """A stall and a cup on the island, the bandstand, and the shore of one team"""
    colour, glow = ((RED, AMBER), (TEAL, MINT))[side]
    p.stall(20, -19, SOUTH, ("rings", "ducks")[side], colour, ("RING TOSS", "HOOK A DUCK")[side], glow=glow)
    p.drum("Cup", 22, 17, 3.2, TOP, TOP + 3.5, ("SmoothPlastic", colour), "Rides")["hidden"] = True; p.prop("teacup", 22, TOP, 17, 40, colour=colour, group="Rides")
    p.solid("Car", (14, TOP + 1.5, 24), (4.6, 3, 6.6), ("SmoothPlastic", (YELLOW, PURPLE)[side]), "Dodgems", 60)["hidden"] = True; p.prop("dodgem", 14, TOP, 24, 60, colour=(YELLOW, PURPLE)[side], look="SmoothPlastic", group="Dodgems")
    # the bandstand: a roof over the health pad, open towards the middle and the water
    x, z = STAND[0], -STAND[1]
    p.drum("Bandstand", x, z, 12, TOP - 0.5, TOP + 0.5, WOOD, "Carnival"); p.cloth(x, z, 14, 114, 1.5, 122, 8, 1, what="BandstandRoof"); p.prop("bandstand", x, TOP + 0.5, z, 0, colour="#ffffff", look="Wood", group="Carnival")
    p.prop("globe", x, 113, z, 0, colour=AMBER, look="Neon", group="Carnival", shadow=False, tag="Flicker", light=dict(color=AMBER, range=34, brightness=1.0)); p.roof(x - 8, z - 8, x + 8, z + 8, 116)
    for k in range(8):
        a = math.tau * (k + 0.5) / 8
        px, pz = x + 11.4 * math.cos(a), z + 11.4 * math.sin(a)
        p.block("Pillar", px - 0.35, pz - 0.35, px + 0.35, pz + 0.35, TOP + 0.5, 114.4, WOOD, "Carnival", shadow=False)
    # the shore: a helter-skelter whose chute ends towards the bridge, and a stall
    since = marks(p)
    park_plan.helter_skelter(p, 0, 0)
    move(p, since, 180, to=(79, -29))
    p.stall(72, 34, NORTH, ("prizes", "sweets")[side], (PURPLE, YELLOW)[side], ("PRIZES", "TOFFEE")[side], glow=glow)
    p.tree(87, 24, side, 0.9); p.tree(60, 37, 2, 1.0)
    for x, z, yaw, piece, c, look in ((88, -9, 90, "bench", "#6a5644", "Wood"), (62, 12, 10, "bin", "#4a5a50", "Metal"), (88, 12, 90, "poster", "#ffffff", "SmoothPlastic"), (66, 22, 30, "litter", "#ffffff", "SmoothPlastic"), (30, -6, 80, "litter", "#ffffff", "SmoothPlastic"), (62, 26, 200, "bear", "#8a6a50", "Fabric")):
        p.prop(piece, x, TOP + 0.05, z, yaw, (), 1, c, look, "Details", False)
    for k, (x, z) in enumerate(((58, -13), (59, 30), (66, 40), (80, 39), (90, 17), (90, -16), (89, -27), (58, -39), (66, -40), (83, 31), (64, 14), (10, -66), (-11, -68), (9, -50))):
        p.prop("grass", x, TOP - 0.1, z, k * 53 % 360, (k % 3,), 0.9 + 0.1 * (k % 5), ("#5a6440", "#6a6844", "#4c5a3c")[k % 3], "SmoothPlastic", "Vegetation", False)
    # lamps: over the bridge, over the narrow bridge, on the shore and over the water at both flanks
    for z in (-11, 11):
        p.block("Pole", 45.6, z - 0.4, 46.4, z + 0.4, BED, 128, STEEL, "Props", shadow=False)
    p.garland((46, -11), (46, 11), 127.5, (0.5,))
    p.pole(28, 12)
    p.pole(86, 8)
    p.pole(59, 18)
    p.float(10, 124, -42, (YELLOW, BLUE)[side])
    p.float(44, 128, 44, (PURPLE, CREAM)[side])
    p.float(24, 130, -74, (RED, TEAL)[side])
    p.street_lamp(33, -11); p.street_lamp(59, -12); p.street_lamp(7, 31)


def park():
    p = Park()
    p.rng = random.Random(17)
    park_ground(p)
    small_wheel(p)
    both(p, park_half)

    def loft(p, side):  # a platform under an old balloon
        x, y, z = 44, 124, -46
        p.hook(x, y + 20, z, 0)
        p.prop("airship", x, y + 23, z, 45, colour=(YELLOW, BLUE)[side], look="Fabric", group="Balloons")
        for dx, dz in ((1, 1), (1, -1), (-1, 1), (-1, -1)):
            p.cable((x + dx * 7.5, y, z + dz * 7.5), (x + dx * 2.4, y + 25, z + dz * 2.4))
    both(p, loft)
    x, z = (SHORE[0] + SHORE[1]) / 2, STAND[1]
    layout = dict(
        common("Park", p.shores),
        centre=dict(name="Plaza", position=[0, TOP, 0], apothem=28, thickness=3, depth=40),
        outer=[dict(name="Outer1", district="East Shore", angle=0, position=[x, TOP, 0], apothem=18, thickness=3), dict(name="Outer2", district="West Shore", angle=180, position=[-x, TOP, 0], apothem=18, thickness=3)],
        elevated=[dict(name="High1", angle=315, position=[44, 124, -46], apothem=11, thickness=2), dict(name="High2", angle=135, position=[-44, 124, 46], apothem=11, thickness=2)],
        bridges=[dict(name=f"Bridge{i + 1}", angle=a, **{"from": 28, "to": 58}, width=17, planks=0, thickness=2.5, top=TOP) for i, a in enumerate((0, 180))],
        pads=[dict(name="Pad1", position=[60.5, TOP, -25], radius=3.5, target="High1"), dict(name="Pad2", position=[-60.5, TOP, 25], radius=3.5, target="High2")],
        healthPads=[dict(name="Health1", position=[0, TOP + 0.5, -z], radius=3.6), dict(name="Health2", position=[0, TOP + 0.5, z], radius=3.6)],
        spawns=spawns(((77, 0), (74, 11), (74, -11))),
        lobbyCamera=dict(position=[104, 150, 92], lookAt=[0, 124, 0]),
    )
    return finish(p, layout)


# What both have in common -------------------------------------------------------------------------------------------------------
def common(kind, edges):
    return dict(kind="Duel" + kind, top=TOP, bounds=dict(radius=150, floor=FLOOR), movers=[], vents=[], pillars=[], arches=[], perches=[], ledges=[[round(v, 1) for v in e] for e in edges])


def spawns(east):
    """Three for each team: `team` says whose"""
    places = [(x, z, 1) for x, z in east] + [(-x, -z, 2) for x, z in east]
    return [dict(name=f"Spawn{i + 1}", position=[x, TOP, z], team=t) for i, (x, z, t) in enumerate(places)]


CELL, MARGIN, CELLS = 6, 2.2, 35


def streets(p):
    """As in the big maps, for the bots: `.` can be walked. An odd number of squares, so that one row runs along each bridge."""
    first = -CELLS * CELL / 2
    land = park_plan.on_land(p)
    walls = [b for s in p.solids if s["grid"] and s["group"] != "Ground" for b in park_plan.bodies(s) if b[6] > TOP + 0.6 and b[5] < TOP + 6.5]
    steps = (-MARGIN, 0, MARGIN)
    rows = []
    for j in range(CELLS):
        z = first + (j + 0.5) * CELL
        row = ""
        for i in range(CELLS):
            x = first + (i + 0.5) * CELL
            good = all(land(x + dx, z + dz) for dx in steps for dz in steps) and not any(park_plan.inside(b, x, z, MARGIN) for b in walls)
            row += "." if good else "#"
        rows.append(row)
    return dict(cell=CELL, x=first, z=first, rows=rows)


def finish(p, layout):
    for s in p.solids:
        s.setdefault("tilt", 0)
    layout.update(roofs=[[round(v, 1) for v in r] for r in p.roofs], streets=streets(p), boxes=park_plan.boxes(p),
                  hooks=[dict(name=f"Hook{i + 1}", position=[round(v, 2) for v in h], bare=True) for i, h in enumerate(p.hooks)])
    return p, layout


PLANS = {"DuelCity": city, "DuelPark": park}


def write(name, layout):
    return city_plan.write(layout, name, "Made by tools/blender/duel_plan.py: change that and run it, not this file. Same form as City.json and Park.json, in the size of Duel.json. Point symmetric; `team` on a spawn says whose it is.")


if __name__ == "__main__":
    for name, lay_out in PLANS.items():
        plan, layout = lay_out()
        path = write(name, layout)
        print(f"{os.path.relpath(path, ROOT)}: {os.path.getsize(path) // 1024} KB, {len(plan.solids)} solid parts, {len(plan.props)} pieces, {len(layout['hooks'])} hook points, {len(layout['roofs'])} roofs, {len(plan.lamps())} lamps")
        print("\n".join(layout["streets"]["rows"]))
