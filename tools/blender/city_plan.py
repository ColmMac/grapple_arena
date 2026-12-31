"""python tools/blender/city_plan.py

The plan of Blackwater, the dark city: every building, crane, bridge and lantern, in studs and in Roblox's axes (y up, +z south,
streets at y = 100). Plain Python, no Blender needed.

It leads to two things:
  src/shared/Layouts/City.json   what the game has to know (written when this file is run). `boxes` in it is all that is solid,
                                 so the city can be played as a greybox without any model.
  Plan.solids, Plan.props        what tools/blender/city.py turns into the model: solid parts people stand on and hook, and the
                                 pieces from city_pieces.py that dress them.

The shape of it: a middle block with the clock tower, a canal all round it, and a ring of four districts behind the canal, each
with a plaza where its avenue ends. Water lies round all of it. Falling into a street costs time, falling into the water is a
ring-out. The hook reaches 75 studs, so nothing people should get onto is higher than about 60 above the next lower place.
"""
import json, math, os, random

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TOP, WATER, BED = 100, 60, 52
FLOOR = 12  # studs a storey is high
SOUTH, EAST, NORTH, WEST = 0, 90, 180, 270  # yaw of something that faces that way

# walls: material and colour; trim: colour of sills and cornices; roof
STYLES = {
    "brick": dict(wall=("Brick", ["#5b4038", "#4c3833", "#63493c", "#453a38"]), trim="#5a554f", roof=("Slate", "#33363b")),
    "gothic": dict(wall=("Slate", ["#4d5157", "#454a52", "#565557"]), trim="#6d6b67", roof=("Slate", "#2f3338")),
    "concrete": dict(wall=("Concrete", ["#565a5c", "#4c5052", "#5f5f5c"]), trim="#6b6c69", roof=("Concrete", "#41454a")),
    "factory": dict(wall=("Brick", ["#4f3b34", "#473f3b", "#55453a"]), trim="#4a4a48", roof=("CorrodedMetal", "#4b4540")),
    "warehouse": dict(wall=("CorrodedMetal", ["#4b5a5c", "#5d4a40", "#46525a"]), trim="#3c4042", roof=("Metal", "#3a4045")),
}
STEEL, RUST, DECK, CONCRETE, STONE = ("Metal", "#3b4147"), ("CorrodedMetal", "#5c4336"), ("DiamondPlate", "#464c51"), ("Concrete", "#5a5d5e"), ("Slate", "#50545a")
AMBER, WINDOW, CYAN, RED = "#ff9f45", "#e0a458", "#3f9fae", "#e0332a"


class Plan:
    def __init__(self):
        self.solids, self.props, self.hooks, self.roofs, self.lights = [], [], [], [], []
        self.rng = random.Random(11)
        self.count = {}

    def name(self, what):
        self.count[what] = self.count.get(what, 0) + 1
        return f"{what}{self.count[what]}"

    # solid things ------------------------------------------------------------------------------------------------------
    def block(self, what, x0, z0, x1, z1, y0, y1, look, group="Buildings", **more):
        """A box between two corners. look: (material, colour)"""
        x0, x1, z0, z1 = min(x0, x1), max(x0, x1), min(z0, z1), max(z0, z1)
        return self.solid(what, ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), (x1 - x0, y1 - y0, z1 - z0), look, group, **more)

    def solid(self, what, at, size, look, group="Buildings", yaw=0, shape="Block", shine=0, shadow=True, grid=True):
        s = dict(name=self.name(what), group=group, at=at, size=size, yaw=yaw, shape=shape, material=look[0], colour=look[1], shine=shine, shadow=shadow, grid=grid)
        self.solids.append(s)
        return s

    def drum(self, what, x, z, r, y0, y1, look, group="Buildings"):
        """An upright cylinder. size: (height, diameter, diameter), as Roblox wants it"""
        return self.solid(what, (x, (y0 + y1) / 2, z), (y1 - y0, 2 * r, 2 * r), look, group, shape="Drum")

    def gable(self, x0, z0, x1, z1, y, rise, look, along="x"):
        """A pitched roof of two wedges, its ridge along x or z. A wedge is high at its +z end."""
        w, d, cx, cz = x1 - x0, z1 - z0, (x0 + x1) / 2, (z0 + z1) / 2
        if along == "x":
            self.solid("Roof", (cx, y + rise / 2, cz - d / 4), (w, rise, d / 2), look, "Roofs", 0, "Wedge")
            self.solid("Roof", (cx, y + rise / 2, cz + d / 4), (w, rise, d / 2), look, "Roofs", 180, "Wedge")
        else:
            self.solid("Roof", (cx - w / 4, y + rise / 2, cz), (d, rise, w / 2), look, "Roofs", 90, "Wedge")
            self.solid("Roof", (cx + w / 4, y + rise / 2, cz), (d, rise, w / 2), look, "Roofs", 270, "Wedge")

    # things that are only looked at --------------------------------------------------------------------------------------
    def prop(self, piece, x, y, z, yaw=0, args=(), scale=1, colour="#ffffff", look="SmoothPlastic", group="Details", shadow=True, light=None, tag=None, tilt=0):
        self.props.append(dict(piece=piece, args=tuple(args), at=(x, y, z), yaw=yaw, scale=scale if isinstance(scale, tuple) else (scale,) * 3, colour=colour, look=look,
                               group=group, shadow=shadow, light=light, tag=tag, tilt=tilt, name=self.name(piece.title().replace("_", ""))))

    def lamps(self):
        """The lights of the lanterns that no other light is near to: a street lamp does as well, and every light costs"""
        near = [q["at"] for q in self.props if q["light"] and q["piece"] != "beacon"]
        out = []
        for l in self.lights:
            if all(sum((i - j) ** 2 for i, j in zip(l["at"], at)) ** 0.5 > 32 for at in near):
                out.append(l)
                near.append(l["at"])
        return out

    def lamp(self, x, y, z, colour=AMBER, reach=34, bright=1.1, flicker=False):
        self.lights.append(dict(at=(x, y, z), colour=colour, range=reach, brightness=bright, flicker=flicker))

    # buildings ---------------------------------------------------------------------------------------------------------
    def building(self, x0, z0, x1, z1, floors, style, sides="NESW", shade=None, roof=True, gable=None, base=TOP, dress=True):
        """A block with flat faces: its roof is a place to stand, its walls carry a facade each. sides: which walls are seen"""
        kind = STYLES[style]
        material, colours = kind["wall"]
        colour = colours[(self.count.get("Building", 0) if shade is None else shade) % len(colours)]
        top = base + floors * FLOOR
        self.block("Building", x0, z0, x1, z1, base - (1 if base == TOP else 0), top, (material, colour))
        if gable:
            self.gable(x0 - 0.8, z0 - 0.8, x1 + 0.8, z1 + 0.8, top, gable[1], kind["roof"], gable[0])
        elif roof:
            self.block("RoofTop", x0 + 0.3, z0 + 0.3, x1 - 0.3, z1 - 0.3, top, top + 0.12, kind["roof"], "Roofs", shadow=False, grid=False)
            self.roofs.append((x0, z0, x1, z1, top))
        if dress:
            cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
            for side, x, z, yaw, width in (("S", cx, z1, SOUTH, x1 - x0), ("E", x1, cz, EAST, z1 - z0), ("N", cx, z0, NORTH, x1 - x0), ("W", x0, cz, WEST, z1 - z0)):
                if side in sides:
                    key = (style, round(width, 1), floors)
                    self.prop("facade", x, base, z, yaw, key, colour=kind["trim"], group="Facades")
                    self.prop("lit", x, base, z, yaw, key, colour="#b8803c", look="Neon", group="Facades", shadow=False)
        return top

    def escape(self, x, z, yaw, floors, first=1, base=TOP):
        """A fire escape: a landing to stand on at every storey, on the wall that faces yaw"""
        a = math.radians(yaw)
        ox, oz = math.sin(a), math.cos(a)
        for k in range(first, floors):
            y = base + k * FLOOR + 1
            self.solid("Landing", (x + ox * 2.2, y - 0.25, z + oz * 2.2), (13, 0.5, 4.4), DECK, "Walkways", yaw, shadow=False)
            self.prop("escape", x, y, z, yaw, (k % 2, k == first), colour="#33383c", look="Metal", group="Details", shadow=False)

    def catwalk(self, x0, z0, x1, z1, y, width=5):
        """A steel bridge between roofs, along x or z. Its deck is flush with the roof at y."""
        if abs(x1 - x0) > abs(z1 - z0):
            z = (z0 + z1) / 2
            self.block("Catwalk", x0, z - width / 2, x1, z + width / 2, y - 0.8, y, DECK, "Walkways")
            length, yaw, cx, cz = abs(x1 - x0), 0, (x0 + x1) / 2, z
        else:
            x = (x0 + x1) / 2
            self.block("Catwalk", x - width / 2, z0, x + width / 2, z1, y - 0.8, y, DECK, "Walkways")
            length, yaw, cx, cz = abs(z1 - z0), 90, x, (z0 + z1) / 2
        self.prop("catwalk", cx, y, cz, yaw, (round(length, 1), width), colour="#3a4046", look="Metal", group="Details", shadow=False)

    def cable(self, a, b, sag=0.05):
        dx, dy, dz = b[0] - a[0], b[1] - a[1], b[2] - a[2]
        flat = math.hypot(dx, dz)
        if abs(dy) < 0.5:
            length = max(4, 6 * round(flat / 6))  # few lengths, stretched a little
            self.prop("cable", (a[0] + b[0]) / 2, a[1], (a[2] + b[2]) / 2, -math.degrees(math.atan2(dz, dx)), (length, sag), (flat / length, flat / length, 1), "#17191c", group="Cables", shadow=False)
        else:
            self.prop("rod", (a[0] + b[0]) / 2, (a[1] + b[1]) / 2, (a[2] + b[2]) / 2, -math.degrees(math.atan2(dz, dx)), (), (math.sqrt(flat * flat + dy * dy), 1, 1), "#17191c", group="Cables",
                      shadow=False, tilt=math.degrees(math.atan2(dy, flat)))

    # what the hook is thrown at ------------------------------------------------------------------------------------------
    def hook(self, x, y, z, hung=3.0, light=True):
        """A lantern: the brightest thing around, and the hook finds it by itself. hung: length of its chain"""
        self.hooks.append((x, y, z))
        self.prop("lantern", x, y, z, 0, (), colour="#2c3034", look="Metal", group="Lanterns", shadow=False)
        if hung:
            self.prop("rod", x, y + 2 + hung / 2, z, 0, (), (hung, 1, 1), "#17191c", group="Lanterns", shadow=False, tilt=90)
        if light:
            self.lamp(x, y, z, reach=38, bright=1.3)

    def strung(self, a, b, y, at=(0.5,)):
        """Lanterns on a cable between two walls, both at height y. at: where along it"""
        self.cable((a[0], y, a[1]), (b[0], y, b[1]))
        for k in at:
            low = 4 * k * (1 - k) * 0.05 * 10 * 0.1 * math.hypot(b[0] - a[0], b[1] - a[1])
            self.hook(a[0] + (b[0] - a[0]) * k, y - low - 3.5, a[1] + (b[1] - a[1]) * k, 1.5)

    # machines ----------------------------------------------------------------------------------------------------------
    def tower_crane(self, x, z, yaw, reach, y, back=26):
        """A tower crane standing at x, z. Its jib points to yaw (0 = +x, clockwise seen from above) and is a road to walk on."""
        a = math.radians(yaw)
        ex, ez = math.cos(a), math.sin(a)
        paint = ("CorrodedMetal", "#8a6a2f")
        self.block("CraneFoot", x - 6, z - 6, x + 6, z + 6, TOP, TOP + 3, CONCRETE, "Cranes")
        self.block("Mast", x - 2.6, z - 2.6, x + 2.6, z + 2.6, TOP + 3, y - 3, paint, "Cranes", shadow=False)["hidden"] = True
        n = round((y - 3 - TOP - 3) / 12)
        for k in range(n):
            self.prop("mast", x, TOP + 3 + k * (y - 6 - TOP) / n, z, 0, (), (1, (y - 6 - TOP) / n / 12, 1), "#8a6a2f", "Metal", "Cranes")
        self.solid("CraneDeck", (x, y - 1.5, z), (13, 3, 13), DECK, "Cranes", -yaw)
        mid = (reach - back) / 2
        self.solid("Jib", (x + ex * (reach / 2 + 3), y + 2, z + ez * (reach / 2 + 3)), (reach - 6, 4, 4.4), paint, "Cranes", -yaw)["hidden"] = True
        self.solid("Jib", (x - ex * (back / 2 + 3), y + 2, z - ez * (back / 2 + 3)), (back - 6, 4, 4.4), paint, "Cranes", -yaw)["hidden"] = True
        k, n = 0, round((reach - 6) / 12)
        for k in range(n):
            d = 6 + (k + 0.5) * (reach - 6) / n
            self.prop("jib", x + ex * d, y, z + ez * d, -yaw, (), ((reach - 6) / n / 12, 1, 1), "#8a6a2f", "Metal", "Cranes")
        for k in range(2):
            d = -6 - (k + 0.5) * (back - 6) / 2
            self.prop("jib", x + ex * d, y, z + ez * d, -yaw, (), ((back - 6) / 24, 1, 1), "#8a6a2f", "Metal", "Cranes")
        self.solid("Counterweight", (x - ex * (back - 2), y - 2.5, z - ez * (back - 2)), (6, 9, 7), CONCRETE, "Cranes", -yaw)
        self.solid("Cab", (x + ex * 5 - ez * 5.2, y + 3, z + ez * 5 + ex * 5.2), (6, 6, 5), ("Metal", "#6e5a30"), "Cranes", -yaw)
        peak = y + 24
        self.block("Peak", x - 1.6, z - 1.6, x + 1.6, z + 1.6, y, peak, paint, "Cranes", shadow=False)
        self.cable((x, peak, z), (x + ex * reach * 0.72, y + 4, z + ez * reach * 0.72))
        self.cable((x, peak, z), (x - ex * (back - 3), y + 4, z - ez * (back - 3)))
        self.beacon(x, peak + 1, z)
        self.beacon(x + ex * (reach + 1), y + 4, z + ez * (reach + 1))
        return lambda d, drop: (x + ex * d, y - drop, z + ez * d)

    def beacon(self, x, y, z):
        self.prop("beacon", x, y, z, 0, (), colour=RED, look="Neon", group="Beacons", shadow=False, tag="Pulse")

    def water_tower(self, x, z, y, high=14, r=6.5):
        for dx in (-1, 1):
            for dz in (-1, 1):
                self.block("Leg", x + dx * r * 0.66 - 0.5, z + dz * r * 0.66 - 0.5, x + dx * r * 0.66 + 0.5, z + dz * r * 0.66 + 0.5, y, y + high, STEEL, "Roofs", shadow=False)
        self.drum("TankDeck", x, z, r + 1.6, y + high, y + high + 0.8, DECK, "Roofs")
        self.drum("Tank", x, z, r, y + high + 0.8, y + high + 13, ("WoodPlanks", "#4a3a30"), "Roofs")
        self.prop("water_tower", x, y, z, 0, (high, r), colour="#3a3d40", look="Metal", group="Rooftop")

    def smokestack(self, x, z, y0, high, r=4.2):
        self.drum("Smokestack", x, z, r, y0, y0 + high, ("Brick", "#4d3a34"), "Machines")
        self.prop("stack_rings", x, y0, z, 0, (round(high), r), colour="#3a3634", group="Rooftop")
        self.prop("smoke", x, y0 + high + 1, z, tag="Smoke", group="Effects", shadow=False)
        self.beacon(x + r, y0 + high - 4, z)

    def container(self, x, z, level, yaw=0, colour=None):
        colours = ["#6e3a2c", "#2f5560", "#5d5a3a", "#3e4a56", "#6a4a2c"]
        c = colour or self.rng.choice(colours)
        size = (20, 8.6, 8) if yaw == 0 else (8, 8.6, 20)
        self.solid("Container", (x, TOP + level * 8.6 + 4.3, z), size, ("CorrodedMetal", c), "Props")
        self.prop("container", x, TOP + level * 8.6, z, yaw, colour=c, look="Metal", group="Details", shadow=False)

    def wall_lamp(self, x, z, yaw):
        a = math.radians(yaw)
        for piece, out, y, colour, look, light in (("bracket", 1.6, 111.4, "#2a2e32", "Metal", None), ("bulb", 1.6, 110, AMBER, "Neon", dict(color=AMBER, range=24, brightness=0.9))):
            self.prop(piece, x + math.sin(a) * out, y, z + math.cos(a) * out, yaw, (1.6,) if piece == "bracket" else (), colour=colour, look=look, shadow=False, light=light)

    def street_lamp(self, x, z, yaw=0):
        self.solid("LampPost", (x, TOP + 7.5, z), (0.8, 15, 0.8), STEEL, "Props", shadow=False)
        self.prop("street_lamp", x, TOP, z, yaw, colour="#2a2e32", look="Metal", group="Details", shadow=False)
        a = math.radians(yaw)
        self.prop("bulb", x + math.sin(a) * 4.2, TOP + 15, z + math.cos(a) * 4.2, yaw, colour=AMBER, look="Neon", group="Details", shadow=False, tag="Flicker" if self.rng.random() < 0.2 else None,
                  light=dict(color=AMBER, range=32, brightness=1.0))


def ground(p):
    pave, cobble, yard, quay = ("Pavement", "#4a4e52"), ("Cobblestone", "#484a4d"), ("Concrete", "#4b4d4c"), ("Concrete", "#4a4f50")
    mud = ("Ground", "#48413a")
    land = lambda x0, z0, x1, z1, look: p.block("Land", x0, z0, x1, z1, BED, TOP, look, "Ground")
    land(-64, -64, 64, 64, pave)
    land(-160, -194, 90, -90, cobble); land(-194, -160, -160, -90, cobble)
    land(90, -194, 160, -90, yard); land(160, -160, 194, -90, yard); land(90, -90, 194, 90, yard)
    land(-90, 90, 160, 194, quay); land(160, 90, 194, 160, quay)
    land(-194, -90, -90, 90, mud)
    # the south-west corner has a flooded pit in it
    land(-194, 90, -160, 160, mud); land(-160, 90, -90, 118, mud); land(-160, 152, -90, 194, mud); land(-118, 118, -90, 152, mud)
    # the four bridges over the canal, and the pier
    for x0, z0, x1, z1 in ((-16, -90, 16, -64), (-16, 64, 16, 90), (64, -16, 90, 16), (-90, -16, -64, 16)):
        p.block("Bridge", x0, z0, x1, z1, TOP - 4, TOP, ("Slate", "#4b4f55"), "Ground")
    p.block("Pier", -15, 194, 15, 238, TOP - 3, TOP, ("WoodPlanks", "#4b4038"), "Ground")
    for z in (200, 216, 232):
        for x in (-12, 12):
            p.drum("Pile", x, z, 1.5, BED, TOP - 3, ("Wood", "#3a322c"), "Ground")
    # roads: wet asphalt, a hair above the ground and without a body
    for x0, z0, x1, z1 in ((-11, -194, 11, -30), (-11, 30, 11, 194), (30, -11, 194, 11), (-194, -11, -30, 11), (-30, -30, 30, 30)):
        s = p.block("Road", x0, z0, x1, z1, TOP - 0.1, TOP + 0.06, ("Asphalt", "#2b2e32"), "Ground", shine=0.12, shadow=False, grid=False)
        s["ghost"] = True
    for x, z, s in ((8, 24, 1.3), (-22, 6, 1.0), (4, -52, 1.2), (-7, 98, 1.4), (100, 5, 1.2), (150, -9, 1.5), (-104, -5, 1.3), (-150, 8, 1.1), (6, -120, 1.5), (-5, -170, 1.2), (52, -131, 0.8),
                    (-53, -131, 0.9), (97, 40, 1.0), (-97, -60, 1.1), (60, 98, 1.0), (3, 150, 1.6), (-60, 97, 1.1), (99, -99, 1.3), (110, 95, 1.0), (-98, 97, 1.0), (0, 214, 1.0)):
        p.prop("puddle", x, TOP + 0.1, z, (x * 37 + z * 11) % 360, (abs(int(x + z)) % 2,), s, "#1b2329", "Glass", "Details", False)
    # the quay walls: a stone rim, ledges and ladders for a last chance above the water
    for x0, z0, x1, z1 in ((64, -52, 68, -26), (64, 26, 68, 52), (-68, -52, -64, -26), (-68, 26, -64, 52), (-52, 64, -26, 68), (26, 64, 52, 68), (-52, -68, -26, -64), (26, -68, 52, -64)):
        p.block("Ledge", x0, z0, x1, z1, 78, 80, STONE, "Ground")
    for x, z, yaw in ((90, -58, WEST), (90, 58, WEST), (-90, -34, EAST), (-90, 50, EAST), (-44, 90, NORTH), (44, 90, NORTH), (-36, -90, SOUTH), (36, -90, SOUTH)):
        p.prop("ladder", x, 72, z, yaw, colour="#4a3a30", look="Metal", shadow=False)
    # steps from the promenade up to the station
    p.solid("Stair", (96.5, TOP + 18.5, 51), (7, 37, 50), ("Metal", "#3d4348"), "Walkways", 180, "Wedge")
    p.prop("stair", 96.5, TOP, 51, 180, (50, 37, 7), colour="#4a5056", look="Metal", shadow=False)
    p.block("StairHead", 90, 20, 100, 26, 135.6, 137, DECK, "Walkways")


def clock_tower(p):
    stone, dark = ("Slate", "#51545a"), ("Slate", "#3f4349")
    for dx in (-1, 1):
        for dz in (-1, 1):
            x, z = dx * 16, dz * 16
            p.block("TowerLeg", x - 4, z - 4, x + 4, z + 4, TOP - 1, 139, stone, "ClockTower")
            p.prop("buttress", x, TOP, z, {(1, 1): 45, (1, -1): 135, (-1, -1): 225, (-1, 1): 315}[(dx, dz)], colour="#62656a", group="ClockTower")
    for yaw, x, z in ((SOUTH, 0, 18), (EAST, 18, 0), (NORTH, 0, -18), (WEST, -18, 0)):
        p.prop("tower_arch", x / 0.9, 139, z / 0.9, yaw, colour="#5d6066", group="ClockTower")
        p.prop("tower_wall", x, 142, z, yaw, colour="#666a6f", group="ClockTower")
        p.prop("tower_lit", x, 142, z, yaw, colour="#b8803c", look="Neon", group="ClockTower", shadow=False)
        a = math.radians(yaw)
        p.prop("clock", math.sin(a) * 17.05, 214, math.cos(a) * 17.05, yaw, colour="#2a2624", look="Metal", group="ClockTower", shadow=False)
        p.prop("clock_glow", math.sin(a) * 17.05, 214, math.cos(a) * 17.05, yaw, colour="#dfa050", look="Neon", group="ClockTower", shadow=False,
               light=dict(color="#ffb765", range=48, brightness=1.4))
        p.prop("rail", math.sin(a) * 24.6, 142, math.cos(a) * 24.6, yaw, (49,), colour="#3c4045", look="Metal", group="ClockTower", shadow=False)
    p.block("Gallery", -25, -25, 25, 25, 139, 142, dark, "ClockTower")
    p.block("Tower", -18, -18, 18, 18, 142, 195, stone, "ClockTower")
    p.block("Gallery", -24, -24, 24, 24, 195, 198, dark, "ClockTower")
    p.block("ClockRoom", -17, -17, 17, 17, 198, 227, stone, "ClockTower")
    p.block("Belfry", -24, -24, 24, 24, 227, 230, dark, "ClockTower")
    p.roofs += [(-24, -24, 24, 24, 230)]
    for dx in (-1, 1):
        for dz in (-1, 1):
            p.block("Pinnacle", dx * 21 - 2.2, dz * 21 - 2.2, dx * 21 + 2.2, dz * 21 + 2.2, 230, 246, stone, "ClockTower")
            p.prop("pinnacle", dx * 21, 246, dz * 21, 0, (4.4, 18), colour="#4b4f55", group="ClockTower")
            p.beacon(dx * 21, 264.5, dz * 21)
            p.prop("statue", dx * 22.6, 142, dz * 22.6, {(1, 1): 45, (1, -1): 135, (-1, -1): 225, (-1, 1): 315}[(dx, dz)], scale=1.5, colour="#74787a", group="ClockTower")
    p.block("Spire", -7, -7, 7, 7, 230, 252, stone, "ClockTower")
    p.prop("pinnacle", 0, 252, 0, 0, (14, 44), colour="#3f444a", group="ClockTower")
    p.prop("searchlight", 0, 262, 0, colour="#9fb4bd", look="Neon", group="Beacons", shadow=False, tag="Sweep")
    # a lantern under the vault, and one on an arm at each corner of the galleries
    p.hook(0, 131, 0, 6)
    for dx, dz, y in ((1, 0, 176), (0, 1, 176), (-1, 0, 176), (0, -1, 176), (1, 1, 216), (-1, -1, 216)):
        d = 30 if dx * dz == 0 else 25
        p.hook(dx * d, y, dz * d, 0)
        r = math.hypot(dx * d, dz * d)
        inner = 18 if dx * dz == 0 else 24
        p.prop("bracket", dx * d, y + 3, dz * d, math.degrees(math.atan2(dx, dz)), (round(r - inner, 1),), colour="#2c3034", look="Metal", group="ClockTower", shadow=False)


def middle(p):
    """The old civic quarter round the tower"""
    p.building(30, -56, 56, -30, 5, "gothic", shade=0)
    p.building(30, 30, 56, 56, 4, "gothic", shade=1)
    p.building(-56, 30, -30, 56, 6, "gothic", shade=0)
    p.building(-56, -56, -30, -30, 4, "gothic", shade=2)
    for x0, z0, x1, z1, sides in ((16, -56, 30, -40, "NWS"), (40, -30, 56, -16, "ESW"), (16, 40, 30, 56, "SWN"), (40, 16, 56, 30, "ENW"), (-30, 40, -16, 56, "SEN"), (-56, 16, -40, 30, "WNE"),
                                  (-30, -56, -16, -40, "NES"), (-56, -30, -40, -16, "WSE")):
        p.building(x0, z0, x1, z1, 2, "gothic", sides, shade=2)
    p.water_tower(47, 47, 148)
    p.water_tower(-47, -46, 148, 12)
    p.block("StairHouse", -50, 34, -40, 44, 172, 181, ("Brick", "#4c3833"), "Roofs")
    p.sign("HOTEL MERROW", 43, 162, -30.6, SOUTH, 24, 9, CYAN)
    p.sign("THE LEDGER", -43, 174, 56.6, SOUTH, 22, 7, AMBER)
    for x, z in ((49, -48), (37, 37), (-36, -50), (-36, 49), (24, 50), (-23, -49)):
        roof = next(r[4] for r in reversed(p.roofs) if r[0] < x < r[2] and r[1] < z < r[3])
        p.solid("Vent", (x, roof + 1.7, z), (5, 3.4, 5), STEEL, "Rooftop")
        p.prop("ac", x, roof, z, 0, colour="#5a6064", look="Metal", group="Rooftop", shadow=False)
    p.escape(56, -43, EAST, 5); p.escape(-43, 56, SOUTH, 6); p.escape(-56, -43, WEST, 4); p.escape(43, 56, SOUTH, 4)
    # lanterns: over the avenues, at the corners of the square, over the canal
    for a, b in (((-30, -48), (30, -48)), ((-30, 48), (30, 48))):
        p.strung(a, b, 138)
    for a, b in (((48, -30), (48, 30)), ((-48, -30), (-48, 30))):
        p.strung(a, b, 138)
    for dx in (-1, 1):
        for dz in (-1, 1):
            p.hook(dx * 26.5, 129, dz * 26.5, 0)
            p.prop("bracket", dx * 26.5, 132, dz * 26.5, math.degrees(math.atan2(-dx, -dz)), (5,), colour="#2c3034", look="Metal", shadow=False)
    for x, z, yaw in ((-22, 33, NORTH), (22, -33, SOUTH), (33, 22, WEST), (-33, -22, EAST), (60, -40, EAST), (60, 40, EAST), (-60, 40, WEST), (-60, -40, WEST), (-40, 60, SOUTH), (40, 60, SOUTH), (40, -60, NORTH), (-40, -60, NORTH)):
        p.street_lamp(x, z, yaw)


def sign(p, text, x, y, z, yaw, wide, high, colour):
    """Letters on a frame that stands before a wall or on a roof. The frame is solid: something to hook and to hide behind."""
    a = math.radians(yaw)
    p.solid("Sign", (x + math.sin(a) * 0.4, y + high / 2, z + math.cos(a) * 0.4), (wide, high, 1), ("Metal", "#23272b"), "Signs", yaw)
    p.prop("sign_frame", x + math.sin(a) * 0.9, y, z + math.cos(a) * 0.9, yaw, (wide, high), colour="#3b3f42", look="Metal", group="Signs", shadow=False)
    p.prop("letters", x + math.sin(a) * 1.0, y + high / 2, z + math.cos(a) * 1.0, yaw, (text, round(wide * 0.86), round(high * 0.62, 1)), colour=colour, look="Neon", group="Signs", shadow=False,
           tag="Flicker" if len(text) % 2 else None, light=dict(color=colour, range=30, brightness=0.9))


Plan.sign = sign


def railway(p):
    """The elevated line over the north and the east canal, with a station over the east bridge. Its ends are broken off."""
    girder = ("CorrodedMetal", "#4a4440")
    p.block("Track", -98, -83, 83, -71, 129, 134, girder, "Railway")
    p.block("Track", 71, -71, 83, 62, 129, 134, girder, "Railway")
    for k in range(11):
        p.prop("track", -90 + 16 * k, 134, -77, 0, colour="#4d4742", look="Metal", group="Railway", shadow=False)
    for k in range(8):
        p.prop("track", 77, 134, -62 + 16 * k, 90, colour="#4d4742", look="Metal", group="Railway", shadow=False)
    for x in (-78, -52, -26, 26, 52, 77):
        p.block("Pier", x - 2.5, -79.5, x + 2.5, -74.5, BED, 129, ("Slate", "#474b51"), "Railway")
        p.prop("pier_head", x, 129, -77, 0, colour="#4d4742", look="Metal", group="Railway")
    for z in (-50, -26, 26, 54):
        p.block("Pier", 74.5, z - 2.5, 79.5, z + 2.5, BED, 129, ("Slate", "#474b51"), "Railway")
        p.prop("pier_head", 77, 129, z, 90, colour="#4d4742", look="Metal", group="Railway")
    for x0, x1 in ((62, 71), (83, 92)):
        p.block("Platform", x0, -26, x1, 26, 134.5, 137, ("Concrete", "#55585a"), "Railway")
        c = (x0 + x1) / 2
        p.block("Canopy", x0 - 1, -24, x1 + 1, 24, 151, 152, ("Metal", "#343a40"), "Railway")
        p.roofs.append((x0 - 1, -24, x1 + 1, 24, 152))
        for z in (-20, 0, 20):
            p.block("Post", c - 0.5, z - 0.5, c + 0.5, z + 0.5, 137, 151, STEEL, "Railway", shadow=False)
            p.prop("canopy", c, 151, z, 0, colour="#3a4046", look="Metal", group="Railway", shadow=False)
    p.sign("FOUNDRY ST", 62.6, 140, 0, WEST, 22, 5.5, "#d8c9a0")
    # what is left of the last train
    for x in (30, 57.5):
        p.block("Train", x - 13, -82, x + 13, -72, 135.5, 147, ("Metal", "#3e3230"), "Railway")
        p.prop("train", x, 134, -77, 0, colour="#5a4038", look="Metal", group="Railway")
    p.hook(0, 125, -77, 3); p.hook(-39, 124, -77, 4); p.hook(40, 124, -77, 4)
    p.hook(77, 125, 0, 3); p.hook(77, 124, -39, 4); p.hook(77, 124, 41, 4)
    p.hook(77, 146, -13, 0); p.hook(77, 146, 14, 0)
    for z in (-13, 14):
        p.cable((71, 151.4, z), (83, 151.4, z), 0.02)
        p.prop("rod", 77, 149.4, z, 0, (), (3, 1, 1), "#17191c", group="Lanterns", shadow=False, tilt=90)
    for x in (-66, -14):
        p.prop("signal", x, 134, -70.5, 90, colour="#2c3034", look="Metal", group="Railway", shadow=False)
        p.beacon(x, 144, -70.5)
    # gates over the two bridges without a railway
    for x0, z0, x1, z1, yaw in ((-19, 75, 19, 79, 0), (-79, -19, -75, 19, 90)):
        p.block("Gate", x0, z0, x1, z1, 133, 137, ("CorrodedMetal", "#453d39"), "Walkways")
        for k in (-1, 1):
            x, z = (17.5 * k, 77) if yaw == 0 else (-77, 17.5 * k)
            p.block("GatePost", x - 1.5, z - 1.5, x + 1.5, z + 1.5, BED, 133, STONE, "Walkways")
        p.prop("gate", (x0 + x1) / 2, 137, (z0 + z1) / 2, yaw, colour="#54483f", look="Metal", group="Details")
        p.hook((x0 + x1) / 2, 127, (z0 + z1) / 2, 4)


def old_town(p):
    b = lambda *a, **k: p.building(*a, **k)
    # east of the avenue
    b(26, -126, 48, -104, 3, "brick"); b(58, -128, 80, -104, 5, "brick")
    b(26, -158, 48, -136, 4, "brick"); b(58, -160, 80, -138, 3, "brick", gable=("x", 9))
    b(16, -184, 46, -168, 5, "gothic"); b(56, -184, 82, -170, 4, "brick")
    # west of it
    b(-48, -126, -26, -104, 4, "brick"); b(-80, -126, -58, -104, 3, "brick", gable=("z", 9))
    b(-48, -158, -26, -136, 3, "brick"); b(-80, -160, -58, -136, 6, "gothic")
    b(-46, -184, -16, -168, 4, "brick"); b(-82, -184, -56, -170, 5, "brick")
    # the corner, round the church
    b(-126, -160, -104, -140, 4, "brick"); b(-156, -160, -138, -142, 3, "brick", gable=("x", 8))
    b(-126, -186, -100, -170, 3, "brick"); b(-154, -186, -136, -170, 5, "brick"); b(-186, -156, -168, -138, 4, "brick")
    # Saint Merrow: a nave with a steep roof and a tower
    b(-150, -128, -108, -106, 3, "gothic", "NES", gable=("x", 15), shade=2)
    top = b(-170, -130, -150, -104, 7, "gothic", shade=2)
    p.block("Steeple", -165, -122, -155, -112, top, top + 14, STONE, "Roofs")
    p.prop("pinnacle", -160, top + 14, -117, 0, (10, 34), colour="#3b4046", group="Rooftop")
    p.prop("rose", -107.9, 122, -117, EAST, colour="#5d6066", group="Details", shadow=False)
    p.prop("rose_glow", -107.9, 122, -117, EAST, colour="#9a6a3c", look="Neon", group="Details", shadow=False)
    for x in (-141, -129, -117):
        for z in (-129.5, -104.5):
            p.block("Buttress", x - 1.2, z - 1.5, x + 1.2, z + 1.5, TOP, 130, STONE)
            p.prop("pinnacle", x, 130, z, 0, (2.4, 9), colour="#4b4f55", group="Details")
    # ways between the roofs
    p.catwalk(37, -136, 37, -126, 136); p.catwalk(-104, -150, -80, -150, 148); p.catwalk(-41.5, -104, -41.5, -56, 148)
    p.catwalk(48, -148, 58, -148, 136, 6); p.catwalk(-37, -136, -37, -126, 136, 5); p.catwalk(-58, -148, -48, -148, 136, 6); p.catwalk(80, -117.5, 108, -117.5, 160)
    p.catwalk(-56, -177, -46, -177, 148); p.catwalk(-100, -177, -82, -177, 136); p.catwalk(-138, -152, -126, -152, 136, 6)
    p.escape(69, -104, SOUTH, 5); p.escape(26, -147, WEST, 4); p.escape(-26, -115, EAST, 4); p.escape(-58, -148, EAST, 6, 4); p.escape(31, -168, SOUTH, 5); p.escape(-104, -150, EAST, 4, 1)
    p.escape(-80, -148, WEST, 6, 5); p.escape(80, -116, EAST, 5); p.escape(-145, -170, SOUTH, 5); p.escape(-160, -130, NORTH, 7); p.escape(-177, -138, SOUTH, 4); p.escape(-69, -170, SOUTH, 5)
    p.water_tower(69, -120, 160); p.water_tower(-37, -176, 148, 11, 5.5); p.water_tower(-69, -147, 172, 12); p.water_tower(-177, -148, 148, 10, 5.5)
    for x, z, y in ((31, -121, 136), (43, -109, 136), (31, -154, 148), (44, -140, 148), (-31, -121, 148), (-45, -109, 148), (-31, -154, 136), (20, -180, 160), (60, -181, 148), (-78, -181, 160), (-122, -157, 148), (-106, -183, 136)):
        p.block("Chimney", x - 1.6, z - 1.6, x + 1.6, z + 1.6, y, y + 8, ("Brick", "#4b3630"), "Rooftop")
        p.prop("chimney_pots", x, y + 8, z, 0, colour="#5a4a40", group="Rooftop", shadow=False)
    p.sign("BOOKS", 26, 112, -115, WEST, 13, 5, "#d8a860"); p.sign("CHANDLER & SON", -37, 148, -104.6, SOUTH, 20, 6, "#cfb98a"); p.sign("TIDEWAY", 69, 136, -103.4, SOUTH, 15, 6, CYAN)
    for x, z, yaw in ((31, -135.9, SOUTH), (43, -126.1, NORTH), (57.9, -120, WEST), (48.1, -108, EAST), (63, -137.9, SOUTH), (-31, -135.9, SOUTH), (-48.1, -112, WEST), (-57.9, -122, EAST), (-64, -135.9, SOUTH), (-104, -145, EAST), (-116, -139.9, SOUTH),
                      (-145, -160.1, NORTH), (-150, -141.9, SOUTH), (30, -167.9, SOUTH), (-30, -167.9, SOUTH), (62, -169.9, SOUTH), (-118, -169.9, SOUTH)):
        p.wall_lamp(x, z, yaw)
    # washing lines, wires and lanterns over the alleys
    p.strung((48, -115), (58, -115), 130); p.strung((-58, -115), (-48, -115), 130); p.strung((48, -153), (58, -153), 131)
    p.strung((-26, -138), (26, -138), 140, (0.25, 0.75)); p.strung((-26, -109), (26, -109), 134); p.strung((-16, -176), (16, -176), 138)
    p.strung((-80, -115), (-108, -115), 133)
    p.strung((-126, -165), (-80, -165), 134, (0.3, 0.8))
    p.strung((-147, -160), (-147, -170), 131); p.strung((-168, -147), (-156, -147), 130); p.strung((37, -168), (37, -158), 131); p.strung((69, -170), (69, -160), 130)
    p.strung((-37, -168), (-37, -158), 129); p.strung((82, -177), (104, -177), 134)
    for a, b, y in (((48, -110), (58, -110), 122), ((48, -122), (58, -122), 146), ((-58, -108), (-48, -108), 124), ((-26, -120), (26, -120), 128), ((26, -132), (-26, -146), 126), ((-104, -145), (-80, -140), 140)):
        p.cable((a[0], y, a[1]), (b[0], y, b[1]), 0.08)
    for x in (-128, -34, 30, 86):  # along the quay in the north
        p.post_lamp(x, -193)
    # lanterns above the roofs, on masts
    for x, z, y in ((37, -114, 136), (-37, -147, 136), (69, -177, 148), (-113, -178, 136), (-113, -152, 148)):
        p.mast(x, z, y, 24)
    for x, z, yaw in ((22, -100, SOUTH), (-22, -100, SOUTH), (53, -98, SOUTH), (-53, -98, SOUTH), (20, -165, WEST), (-20, -112, EAST), (86, -140, WEST), (-92, -132, EAST), (-131, -99, SOUTH), (-164, -99, SOUTH), (-131, -165, EAST), (0, -190, NORTH), (-60, -190, NORTH), (60, -190, NORTH)):
        p.street_lamp(x, z, yaw)


def mast(p, x, z, y, high):
    """A pole on a roof with a lantern on its arm"""
    p.block("Pole", x - 0.5, z - 0.5, x + 0.5, z + 0.5, y, y + high + 3, STEEL, "Rooftop", shadow=False)
    p.prop("mast_arm", x, y + high + 3, z, 0, colour="#2c3034", look="Metal", group="Rooftop", shadow=False)
    p.hook(x + 4, y + high, z, 0)


Plan.mast = mast


def industrial(p):
    # the foundry: a long hall under a saw-tooth roof
    p.building(104, -84, 134, -30, 2, "factory", roof=False)
    for k in range(3):
        z0 = -84 + 18 * k
        p.solid("SawTooth", (119, 128, z0 + 9), (30, 8, 18), ("Metal", "#3b4146"), "Roofs", 180, "Wedge")
        p.prop("sawtooth", 119, 124, z0, 180, colour="#7a6a48", look="Neon", group="Rooftop", shadow=False)
    p.building(146, -84, 180, -58, 3, "factory")
    for x, high in ((152, 74), (163, 92), (174, 64)):
        p.smokestack(x, -71, 136, high)
    p.catwalk(134, -71, 146, -71, 130, 6)
    # tanks and the pipes over them
    for x, z, r, h in ((117, 42, 11, 24), (144, 46, 12, 30), (131, 72, 12, 24)):
        p.drum("Tank", x, z, r, TOP - 1, TOP + h, ("CorrodedMetal", "#54504a"), "Machines")
        p.prop("tank", x, TOP, z, 0, (h, r), colour="#4a4d4c", look="Metal", group="Machines", shadow=False)
        p.roofs.append((x - r * 0.7, z - r * 0.7, x + r * 0.7, z + r * 0.7, TOP + h))
    p.building(164, 30, 184, 58, 4, "factory"); p.building(156, 68, 184, 84, 4, "factory", shade=1)
    p.pipe((56, 142, 49), (164, 142, 49), 2.4, (100, 130.5, 158))
    p.pipe((150, 128, -58), (150, 128, -24), 1.8, (-26,)); p.pipe((108, 118, 24), (160, 118, 24), 1.6, (110, 134, 158))
    # the corner: a power station, a gas holder and a store
    p.building(108, -150, 148, -108, 5, "factory", shade=2)
    p.smokestack(118, -140, 160, 58, 4.8); p.smokestack(136, -140, 160, 44, 4.8)
    p.drum("GasHolder", 170, -124, 15, TOP - 1, 134, ("CorrodedMetal", "#4c5254"), "Machines")
    p.prop("gas_holder", 170, TOP, -124, 0, colour="#43484b", look="Metal", group="Machines")
    p.drum("GasRing", 170, -124, 18.6, 156, 157.4, STEEL, "Machines")
    for k in range(6):
        a = math.tau * k / 6
        x, z = 170 + 17.6 * math.cos(a), -124 + 17.6 * math.sin(a)
        p.block("Column", x - 0.8, z - 0.8, x + 0.8, z + 0.8, TOP, 156, STEEL, "Machines", shadow=False)
    p.roofs.append((158, -136, 182, -112, 157.4))
    p.building(104, -186, 150, -166, 3, "warehouse")
    p.catwalk(125, -166, 125, -150, 136, 6)
    # an overhead crane across the plaza
    p.block("Gantry", 112, -28, 116, 28, 146, 150, ("CorrodedMetal", "#7a5a2c"), "Cranes"); p.block("Gantry", 158, -28, 162, 28, 146, 150, ("CorrodedMetal", "#7a5a2c"), "Cranes")
    p.block("GantryBeam", 112, -5, 162, 5, 150, 154, ("CorrodedMetal", "#7a5a2c"), "Cranes")
    for x in (114, 160):
        for z in (-26.5, 26.5):
            p.block("GantryLeg", x - 1.5, z - 1.5, x + 1.5, z + 1.5, TOP, 146, ("CorrodedMetal", "#7a5a2c"), "Cranes")
    p.prop("gantry", 137, 154, 0, 0, colour="#8a6a2f", look="Metal", group="Cranes", shadow=False)
    p.hook(137, 134, 0, 14); p.hook(114, 132, 13, 12); p.hook(160, 132, -13, 12)
    p.escape(134, -44, EAST, 2); p.escape(163, -58, SOUTH, 3); p.escape(108, -129, WEST, 5); p.escape(164, 44, WEST, 4); p.escape(128, -108, SOUTH, 5); p.escape(170, 84, SOUTH, 4)
    p.sign("FOUNDRY No 9", 103.6, 113, -57, WEST, 26, 7, "#d08a48"); p.sign("BLACKWATER GAS", 174, 148, 57.4, SOUTH, 19, 6, "#d8c9a0")
    for x, z in ((139, -44), (97, -97), (187, 14), (152, -160), (181, -97)):
        p.post_lamp(x, z)
    for x, z, y in ((166, -64, 136), (128, -118, 160), (176, 38, 148), (140, -178, 136)):
        p.mast(x, z, y, 24)
    for x, z in ((168, 74), (178, 78), (112, -172), (144, -112), (113, -114)):
        roof = next(r[4] for r in reversed(p.roofs) if r[0] < x < r[2] and r[1] < z < r[3])
        p.solid("Vent", (x, roof + 1.7, z), (5, 3.4, 5), STEEL, "Rooftop")
        p.prop("ac", x, roof, z, 90, colour="#5a6064", look="Metal", group="Rooftop", shadow=False)
    for x, z, yaw in ((102, -24, SOUTH), (102, -90, WEST), (140, -88, NORTH), (186, -40, WEST), (186, 62, WEST), (150, 62, SOUTH), (104, 88, SOUTH), (152, -104, SOUTH), (156, -156, EAST), (99, -160, WEST)):
        p.street_lamp(x, z, yaw)


def post_lamp(p, x, z, high=27):
    """A tall lamp standing in a yard"""
    p.block("Pole", x - 0.6, z - 0.6, x + 0.6, z + 0.6, TOP, TOP + high + 3, STEEL, "Props", shadow=False)
    p.prop("mast_arm", x, TOP + high + 3, z, 0, colour="#2c3034", look="Metal", group="Rooftop", shadow=False)
    p.hook(x + 4, TOP + high, z, 0)


Plan.post_lamp = post_lamp


def pipe(p, a, b, r, posts):
    """A big pipe to run along or swing from, on trestles"""
    length = math.sqrt(sum((i - j) ** 2 for i, j in zip(a, b)))
    mid = tuple((i + j) / 2 for i, j in zip(a, b))
    along_x = abs(a[0] - b[0]) > abs(a[2] - b[2])
    p.solid("Pipe", mid, (length, 2 * r, 2 * r), ("CorrodedMetal", "#57483d"), "Machines", 0 if along_x else 90, "Pipe")
    p.prop("pipe_rings", mid[0], mid[1], mid[2], 0 if along_x else 90, (round(length), r), colour="#3f3a36", look="Metal", group="Machines", shadow=False)
    for k in posts:
        x, z = (k, mid[2]) if along_x else (mid[0], k)
        p.block("Trestle", x - 0.8, z - 0.8, x + 0.8, z + 0.8, TOP, mid[1] - r + 0.2, STEEL, "Machines", shadow=False)


Plan.pipe = pipe


def construction(p):
    raw, slab = ("Concrete", "#666866"), ("Concrete", "#5a5c5b")

    def skeleton(x0, z0, x1, z1, levels, step, core):
        for x in (x0 + 1.5, (x0 + x1) / 2, x1 - 1.5):
            for z in (z0 + 1.5, z1 - 1.5):
                p.block("Column", x - 1.5, z - 1.5, x + 1.5, z + 1.5, TOP, TOP + levels * step + (4 if (x + z) % 2 else 9), raw, "Construction")
        for k in range(1, levels + 1):
            y = TOP + k * step
            if k % 3 == 2:  # half a floor: a way up through the inside
                p.block("Floor", x0, z0, (x0 + x1) / 2, z1, y - 1.4, y, slab, "Construction"); p.roofs.append((x0, z0, (x0 + x1) / 2, z1, y))
                p.block("Beam", (x0 + x1) / 2, z0, x1, z0 + 3, y - 1.4, y, STEEL, "Construction"); p.block("Beam", (x0 + x1) / 2, z1 - 3, x1, z1, y - 1.4, y, STEEL, "Construction")
            else:
                p.block("Floor", x0, z0, x1, z1, y - 1.4, y, slab, "Construction"); p.roofs.append((x0, z0, x1, z1, y))
        if core:
            p.block("Core", x0 + 11, z0 + 11, x1 - 11, z1 - 11, TOP, TOP + levels * step + 14, raw, "Construction")
        p.prop("rebar", (x0 + x1) / 2, TOP + levels * step, (z0 + z1) / 2, 0, (x1 - x0, z1 - z0), colour="#5c4336", look="Metal", group="Construction", shadow=False)

    skeleton(-134, -78, -104, -48, 6, 16, True)
    skeleton(-178, 34, -148, 64, 4, 16, False)
    p.building(-180, -78, -152, -48, 3, "concrete")
    p.building(-128, 30, -104, 60, 6, "concrete")
    for k in range(6):  # scaffolding on the block's north side
        p.block("Scaffold", -129, 25, -103, 29.8, TOP + 12 * k + 11.4, TOP + 12 * k + 12, ("WoodPlanks", "#5a4c3c"), "Walkways", shadow=False)
        p.prop("scaffold", -116, TOP + 12 * k, 27.4, 0, colour="#5b5f60", look="Metal", group="Construction", shadow=False)
    # the lift stands between the two unfinished houses: a moving platform, see `movers`
    for x in (-149.5, -136.5):
        p.block("LiftRail", x - 0.5, -64.5, x + 0.5, -61.5, TOP, 200, ("CorrodedMetal", "#8a6a2f"), "Construction", shadow=False)
    p.catwalk(-104, -51.5, -56, -51.5, 148); p.catwalk(-104, 45, -56, 45, 172); p.catwalk(-148, 50, -128, 50, 148)
    north = p.tower_crane(-142, -34, math.degrees(math.atan2(-43, 65)), 96, 238)
    south = p.tower_crane(-108, 110, math.degrees(math.atan2(-33, 31)), 88, 208)
    for crane, d, drop in ((north, 92, 40), (north, 52, 34), (north, 22, 38), (south, 80, 24), (south, 24, 36)):
        x, y, z = crane(d, drop)
        p.hook(x, y, z, 0)
        p.prop("hook_block", x, y + 2, z, colour="#7a5a2c", look="Metal", group="Cranes", shadow=False)
        p.cable((x - 0.6, y + 6, z), (x - 0.59, y + drop, z)); p.cable((x + 0.6, y + 6, z), (x + 0.61, y + drop, z))
    # the corner: a flooded pit with beams across, and what stands round it
    for z in (126, 143):
        p.block("PitBeam", -160, z - 1.6, -118, z + 1.6, TOP - 2, TOP, ("CorrodedMetal", "#6a4a34"), "Construction")
    p.block("PitBeam", -141, 118, -137, 152, TOP - 2, TOP, ("WoodPlanks", "#5a4c3c"), "Construction")
    p.building(-184, 104, -166, 146, 4, "concrete"); p.building(-150, 166, -106, 186, 3, "concrete")
    for x, z in ((-168, 20), (-168, -34), (-120, 72)):
        p.container(x, z, 0, 0, "#7a5f34")
    p.block("SitePlates", -146, 74, -134, 84, TOP, TOP + 3.2, ("WoodPlanks", "#5a4c3c"), "Props")
    p.escape(-166, -48, SOUTH, 3); p.escape(-166, 125, EAST, 4); p.escape(-128, 166, NORTH, 3); p.escape(-104, 52, EAST, 6)
    p.strung((-152, -30), (-152, 34), 137, (0.25, 0.7)); p.strung((-104, -48), (-104, 30), 134, (0.3, 0.75))
    for x, z in ((-140, 90), (-186, 84), (-139, 158), (-186, -34), (-97, 150), (-186, 4)):
        p.post_lamp(x, z)
    p.mast(-166, -64, 136, 24); p.mast(-116, 36, 172, 22); p.mast(-128, 176, 136, 24); p.mast(-175, 116, 148, 24)
    p.sign("RISING 2031", -151.6, 118, -63, EAST, 24, 9, "#a9b6ba")
    for x, z, yaw in ((-98, -30, WEST), (-98, 24, WEST), (-98, 72, WEST), (-188, -60, EAST), (-188, 72, EAST), (-140, -88, NORTH), (-164, 158, SOUTH), (-98, 160, WEST)):
        p.street_lamp(x, z, yaw)
    for x, z in ((-162, -14), (-120, 14), (-119, -14), (-155, 15), (-112, 120), (-164, 114)):
        p.prop("cones", x, TOP, z, x * 7 % 360, colour="#b05a2a", shadow=False)


def docks(p):
    p.building(28, 108, 84, 132, 2, "warehouse", gable=("x", 8)); p.building(28, 146, 84, 172, 3, "warehouse")
    p.building(-52, 164, -26, 184, 4, "brick", shade=2)
    # containers: walls, steps and cover
    for x, z, n, yaw in ((-38, 109, 2, 0), (-38, 118.4, 1, 0), (-60, 109, 3, 0), (-60, 118.4, 2, 0), (-82, 112, 1, 90), (-78, 136, 2, 90), (-69.4, 136, 1, 90), (-46, 136, 2, 0), (-46, 145, 3, 0),
                         (-76, 162, 3, 90), (-67.4, 162, 2, 90), (-80, 184, 1, 0), (90, 150, 2, 90), (112, 168, 2, 0), (112, 177, 1, 0), (134, 172, 3, 0)):
        for level in range(n):
            p.container(x, z, level, yaw)
        half = (10, 4) if yaw == 0 else (4, 10)
        p.roofs.append((x - half[0], z - half[1], x + half[0], z + half[1], TOP + n * 8.6))
    # the corner
    p.building(108, 128, 142, 156, 3, "warehouse", shade=1); p.building(156, 104, 184, 146, 4, "concrete")
    p.catwalk(170, 84, 170, 104, 148); p.catwalk(142, 137, 156, 137, 136, 6)
    p.water_tower(125, 107, TOP, 36, 9)
    p.sign("BLACKWATER DOCKS", 56, 136, 172.6, SOUTH, 36, 8, "#c98a4a"); p.sign("COLD STORE", 170, 150, 146.4, SOUTH, 22, 7, CYAN)
    # quay cranes: legs on the quay, a boom out over the water
    for x in (54, -60):
        c = ("CorrodedMetal", "#50616a" if x > 0 else "#6a4a34")
        for dx in (-10, 10):
            for z in (178, 191):
                p.block("QuayLeg", x + dx - 1.5, z - 1.5, x + dx + 1.5, z + 1.5, TOP, 158, c, "Cranes")
            p.block("QuayBeam", x + dx - 1.5, 176, x + dx + 1.5, 193, 158, 161, c, "Cranes")
        p.block("QuayDeck", x - 12, 173, x + 12, 196, 161, 163, DECK, "Cranes")
        p.block("Boom", x - 2.5, 150, x + 2.5, 236, 163, 167, c, "Cranes")
        p.block("Winch", x - 9, 187, x + 9, 195, 163, 175, ("Metal", "#3e464b"), "Cranes")
        p.prop("quay_crane", x, TOP, 184.5, 0, colour=c[1], look="Metal", group="Cranes", shadow=False)
        p.beacon(x, 168, 235)
        p.hook(x, 140, 206, 21); p.hook(x, 138, 160, 23)
        p.roofs.append((x - 12, 173, x + 12, 187, 163))
    # a derrick on the corner of the quay, holding the platform over the canal
    p.block("Derrick", 99, 99, 105, 105, TOP, 164, ("CorrodedMetal", "#50616a"), "Cranes", shadow=False)["hidden"] = True
    for k in range(5):
        p.prop("mast", 102, TOP + 12.8 * k, 102, 0, (), (1.12, 12.8 / 12, 1.12), "#50616a", "Metal", "Cranes")
    p.block("DerrickTop", 97, 97, 107, 107, 164, 166, DECK, "Cranes")
    p.solid("DerrickBoom", (86, 168, 86), (52, 4, 4.4), ("CorrodedMetal", "#50616a"), "Cranes", -45)["hidden"] = True
    for k in range(4):
        d = (k - 1.5) * 13 / math.sqrt(2)
        p.prop("jib", 86 + d, 166, 86 + d, -45, (), (13 / 12, 1, 1), "#50616a", "Metal", "Cranes")
    p.beacon(102, 172, 102)
    # ships: the last ground before the water
    hull = ("Metal", "#3a2f2d")
    p.block("Hull", 22, 206, 104, 226, BED, 84, hull, "Ships"); p.block("Bridge", 84, 209, 100, 223, 84, 112, ("Metal", "#5c5f5e"), "Ships"); p.block("Hatch", 36, 211, 74, 221, 84, 88, RUST, "Ships")
    p.prop("ship", 63, 84, 216, 0, colour="#4a4442", look="Metal", group="Ships")
    p.block("Barge", -96, 206, -40, 222, BED, 72, hull, "Ships"); p.prop("barge", -68, 72, 214, 0, colour="#4a4442", look="Metal", group="Ships")
    p.block("Barge", 206, -40, 222, 16, BED, 72, hull, "Ships"); p.prop("barge", 214, 72, -12, 90, colour="#4a4442", look="Metal", group="Ships")
    # the lighthouse on its rock
    p.drum("Rock", 184, 184, 15, BED, 98, ("Slate", "#43484c"), "Ground")
    p.drum("Lighthouse", 184, 184, 6, 98, 160, ("Concrete", "#75736d"), "Docks"); p.drum("LightDeck", 184, 184, 9.5, 160, 162, DECK, "Docks"); p.drum("LightRoom", 184, 184, 4, 162, 172, ("Metal", "#30353a"), "Docks")
    p.prop("lighthouse", 184, 98, 184, 0, colour="#8a3a30", group="Details"); p.prop("light_room", 184, 163, 184, 0, colour="#ffd9a0", look="Neon", group="Beacons", shadow=False, light=dict(color="#ffd9a0", range=50, brightness=1.6))
    p.prop("searchlight", 184, 167.5, 184, colour="#c9b894", look="Neon", group="Beacons", shadow=False, tag="Sweep")
    p.escape(28, 160, WEST, 3); p.escape(-26, 174, EAST, 4); p.escape(156, 118, WEST, 4); p.escape(120, 156, SOUTH, 3); p.escape(-39, 164, NORTH, 4)
    p.strung((-26, 172), (28, 160), 134)
    for x, z in ((0, 126), (-88, 150), (98, 124), (150, 162), (0, 222), (-14, 190), (92, 184), (18, 140), (148, 98)):
        p.post_lamp(x, z)
    p.mast(70, 160, 136, 24); p.mast(-39, 176, 148, 22); p.mast(128, 142, 136, 24); p.mast(176, 124, 148, 24)
    # over the south canal
    p.strung((-43, 56), (-43, 105), 132); p.strung((43, 56), (43, 108), 131)
    for x, z, yaw in ((24, 98, SOUTH), (-24, 98, SOUTH), (70, 98, NORTH), (-70, 98, NORTH), (22, 176, WEST), (-20, 152, EAST), (100, 162, WEST), (148, 122, WEST), (150, 188, NORTH), (-90, 186, EAST), (12, 236, NORTH)):
        p.street_lamp(x, z, yaw)
    for x, z in ((-22, 128), (21, 142), (88, 128), (101, 172), (-30, 152), (146, 166), (-8, 208), (9, 228)):
        p.solid("Crates", (x, TOP + 2, z), (5, 4, 5), ("WoodPlanks", "#54473a"), "Props")
        p.prop("crates", x, TOP, z, 0, colour="#6a5a48", shadow=False)


def west_canal(p):
    p.strung((-56, 34), (-104, 34), 134) ; p.strung((-56, -40), (-104, -40), 132, (0.45,))


def clutter(p):
    """Street things that give scale and cover: nothing in the way of a plaza or an avenue"""
    for x, z, yaw in ((53, -106, 0), (-53, -122, 0), (53, -142, 90), (-96, -120, 90), (145, -98, 0), (188, 44, 90), (-131, -148, 90), (60, 102, 0), (100, 140, 90), (-52, -141, 0)):
        p.solid("Dumpster", (x, TOP + 2, z), (7, 4, 4.4) if yaw == 0 else (4.4, 4, 7), ("CorrodedMetal", "#2f4a44"), "Props")
        p.prop("dumpster", x, TOP, z, yaw, colour="#3a5a52", look="Metal", shadow=False)
    for x, z, yaw, c in ((-23, -97, 80, "#3a3f46"), (27, 98, 95, "#4a3a34"), (94, -110, 5, "#2f3b40"), (-97, 40, 0, "#4a4538"), (150, 98, 85, "#32383d"), (-54, -164, 90, "#3a332f")):
        p.solid("Van", (x, TOP + 3, z), (6.4, 6, 14), ("Metal", c), "Props", yaw)
        p.prop("van", x, TOP, z, yaw, colour=c, look="Metal")
    # steam from the drains, and the haze of the works
    for x, z in ((20, -21), (-21, 23), (53, -118), (-53, -146), (99, 10), (-99, -12), (12, 104), (120, -101), (-132, -162), (-20, 142)):
        p.prop("grate", x, TOP + 0.1, z, 0, colour="#2a2d30", look="Metal", shadow=False, tag="Steam", group="Effects")


def lay_out():
    """Everything, and what the game has to know about it"""
    p = Plan()
    ground(p); clock_tower(p); middle(p); railway(p); old_town(p); industrial(p); construction(p); docks(p); west_canal(p); clutter(p)
    outer = [dict(name=f"Outer{i + 1}", district=d, angle=a, position=[x, TOP, z], apothem=22, thickness=5)
             for i, (d, a, x, z) in enumerate((("Industrial", 0, 138, 0), ("Docks", 90, 0, 138), ("Construction", 180, -138, 0), ("Old Town", 270, 0, -138)))]
    lofts = [("High1", 45, 74, 130, 74), ("High2", 135, -74, 132, 74), ("High3", 225, -77, 150, -77)]
    layout = dict(
        kind="City", top=TOP, bounds=dict(radius=290, floor=62),
        centre=dict(name="Square", position=[0, TOP, 0], apothem=28, thickness=6, depth=40),
        outer=outer,
        elevated=[dict(name=n, angle=a, position=[x, y, z], apothem=11, thickness=2) for n, a, x, y, z in lofts],
        bridges=[dict(name=f"Bridge{i + 1}", angle=o["angle"], **{"from": 28, "to": 116}, width=20, planks=0, thickness=4, top=TOP) for i, o in enumerate(outer)],
        movers=[dict(name="Mover1", **{"from": [-143, 104, -63], "to": [-143, 184, -63]}, size=[12, 1.6, 14], period=20, phase=0),
                dict(name="Mover2", **{"from": [-77, 72, -44], "to": [-77, 72, 44]}, size=[14, 6, 24], period=26, phase=0),
                dict(name="Mover3", **{"from": [-44, 72, 77], "to": [44, 72, 77]}, size=[24, 6, 14], period=26, phase=0.5)],
        pads=[dict(name=f"Pad{i + 1}", position=[x, TOP, z], radius=3.5, target=t)
              for i, (x, z, t) in enumerate(((60, 60, "High1"), (94, 94, "High1"), (-60, 60, "High2"), (-95, 95, "High2"), (-60, -60, "High3"), (-97, -96, "High3")))],
        vents=[dict(name=f"Vent{i + 1}", position=[x, TOP, z], radius=4.5) for i, (x, z) in enumerate(((0, 40), (131, 14), (-14, 131), (-131, -14), (14, -131)))],
        # one for each district, away from the plazas, and one on the first gallery of the clock tower
        healthPads=[dict(name=f"Health{i + 1}", position=[x, y, z], radius=r) for i, (x, y, z, r) in enumerate((
            (153, TOP, -45, 3.6), (-123, TOP, -33, 3.6), (-93, TOP, -147, 3.6), (99, TOP, 153, 3.6), (0, 142, 21.3, 2.7)))],
        pillars=[], arches=[], perches=[],
        spawns=[dict(name=f"Spawn{i + 1}", position=[x, y, z]) for i, (x, y, z) in enumerate((
            (138, 100, -20), (138, 100, 21), (176, 100, 0), (0, 100, 166), (20, 100, 128), (0, 100, 208), (-138, 100, 20), (-150, 100, -20), (-176, 100, 0), (0, 100, -170), (20, 100, -138), (-20, 100, -128),
            (0, 100, 56), (0, 100, -56), (56, 100, 0), (-56, 100, 0), (97, 100, -130), (-96, 100, 130), (149, 100, 112), (-131, 100, -136)))],
        flags=[[156, TOP, 0], [-156, TOP, 0]],
        lobbyCamera=dict(position=[150, 206, 196], lookAt=[0, 150, 0]),
        ledges=ledges(),
        roofs=[[round(v, 1) for v in r] for r in p.roofs],
        streets=streets(p),
        boxes=boxes(p),
    )
    # the platforms on ropes hang from the cranes, or from cables between houses
    for n, a, x, y, z in lofts:
        high = {"High1": 166, "High2": 208, "High3": 238}[n]
        p.hook(x, y + 22, z, 0)
        p.cable((x, y + 27, z), (x + 0.01, high, z))
        for dx, dz in ((1, 1), (1, -1), (-1, 1), (-1, -1)):
            p.cable((x + dx * 7.5, y, z + dz * 7.5), (x, y + 27, z))
    layout["hooks"] = [dict(name=f"Hook{i + 1}", position=[round(v, 2) for v in h], bare=True) for i, h in enumerate(p.hooks)]
    return p, layout


def ledges():
    """The edges of the quays, [x0, z0, x1, z1]: where somebody who falls towards the water can still catch hold"""
    out = []
    for s in (-64, 64):
        out += [[-64, s, 64, s], [s, -64, s, 64]]
    for s in (-90, 90):
        out += [[-90, s, 90, s], [s, -90, s, 90]]
    for s in (-194, 194):
        out += [[-160, s, 160, s], [s, -160, s, 160]]
    out += [[160, -194, 160, -160], [160, -160, 194, -160], [160, 160, 160, 194], [160, 160, 194, 160], [-160, 160, -160, 194], [-194, 160, -160, 160], [-160, -194, -160, -160], [-194, -160, -160, -160]]
    out += [[-160, 118, -118, 118], [-160, 152, -118, 152], [-160, 118, -160, 152], [-118, 118, -118, 152], [-15, 194, -15, 238], [15, 194, 15, 238], [-15, 238, 15, 238]]
    return out


def corners(s):
    """Half extents along x and z of a solid, whatever way it is turned (good enough: the box round it)"""
    sx, sy, sz = s["size"]
    if s["shape"] == "Drum":
        return sy / 2, sx / 2, sz / 2
    a = math.radians(s["yaw"])
    c, n = abs(math.cos(a)), abs(math.sin(a))
    return (sx * c + sz * n) / 2, sy / 2, (sx * n + sz * c) / 2


CELL, MARGIN = 6, 2.2


def streets(p):
    """A map of the ground for the bots: `.` can be walked, `#` cannot. One row per z, one character per x."""
    n = 66
    first = -(n * CELL) / 2
    lands = [(s["at"][0] - s["size"][0] / 2, s["at"][2] - s["size"][2] / 2, s["at"][0] + s["size"][0] / 2, s["at"][2] + s["size"][2] / 2) for s in p.solids if s["name"].startswith(("Land", "Bridge", "Pier")) and s["group"] == "Ground"]
    walls = []
    for s in p.solids:
        hx, hy, hz = corners(s)
        x, y, z = s["at"]
        if s["grid"] and y + hy > TOP + 0.6 and y - hy < TOP + 6.5:
            walls.append((x - hx - MARGIN, z - hz - MARGIN, x + hx + MARGIN, z + hz + MARGIN))
    on_land = lambda x, z: any(a <= x <= c and b <= z <= d for a, b, c, d in lands)
    rows = []
    for j in range(n + 8):  # the pier reaches further south
        z = first + (j + 0.5) * CELL
        row = ""
        for i in range(n):
            x = first + (i + 0.5) * CELL
            good = all(on_land(x + dx, z + dz) for dx in (-MARGIN, 0, MARGIN) for dz in (-MARGIN, 0, MARGIN)) and not any(a < x < c and b < z < d for a, b, c, d in walls)
            row += "." if good else "#"
        rows.append(row)
    return dict(cell=CELL, x=first, z=first, rows=rows)


SHAPES = {"Block": 0, "Wedge": 1, "Drum": 2, "Pipe": 3}


def boxes(p):
    """All that is solid: x, y, z, size x, y, z, yaw, shape (0 block, 1 wedge, 2 upright cylinder, 3 lying one)"""
    tidy = lambda v: int(v) if abs(v - round(v)) < 1e-6 else round(v, 2)
    return [[tidy(v) for v in (*s["at"], *s["size"], s["yaw"])] + [SHAPES[s["shape"]]] for s in p.solids if not s.get("ghost") and s["grid"]]


ABOUT = "Made by tools/blender/city_plan.py: change that and run it, not this file. Same form as Main.json, for a city: streets at `top`, water below. `ledges`: edges of the quays. `roofs`: flat places above the street (x0, z0, x1, z1, y). `streets`: where bots can walk. `boxes`: everything solid."


def write(layout, name="City", about=ABOUT):
    lines = [f'"about": {json.dumps(about)}']
    for key, value in layout.items():
        if isinstance(value, list) and value:
            body = ",\n".join("  " + json.dumps(v) for v in value)
            lines.append(f'"{key}": [\n{body}\n ]')
        elif key == "streets":
            rows = ",\n".join("   " + json.dumps(r) for r in value["rows"])
            lines.append(f'"streets": {{"cell": {value["cell"]}, "x": {value["x"]}, "z": {value["z"]}, "rows": [\n{rows}\n ]}}')
        else:
            lines.append(f'"{key}": {json.dumps(value)}')
    path = os.path.join(ROOT, f"src/shared/Layouts/{name}.json")
    with open(path, "w", encoding="utf8", newline="\n") as f:
        f.write("{\n " + ",\n ".join(lines) + "\n}\n")
    return path


if __name__ == "__main__":
    plan, layout = lay_out()
    path = write(layout)
    print(f"{os.path.relpath(path, ROOT)}: {os.path.getsize(path) // 1024} KB, {len(plan.solids)} solid parts, {len(plan.props)} pieces, {len(layout['hooks'])} hook points, {len(layout['roofs'])} roofs")
