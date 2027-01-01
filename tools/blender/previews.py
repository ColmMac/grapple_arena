"""Pictures for the documentation, and the scenes saved as .blend files."""
import math, os
from mathutils import Matrix, Vector
import kit, scene
from weapons import NEON

# Camera positions in Blender's axes; the lens matches Roblox's 70 degree field of view where the game itself would look
ARENA_VIEWS = {
    "arena": ((-168, -178, 150), (0, 4, 98), 27),
    "arena_play": ((-13, 40, 113), (10, -30, 101), 17),
}


def weapon_scene(W):
    """All four side by side, blades up"""
    scene.clear()
    scene.HAZE = False
    for i, (name, w) in enumerate(W.items()):
        lo, hi = w["bounds"]
        for part, m in w["parts"].items():
            scene.put(m, "Neon" if part in NEON else "SmoothPlastic", w["looks"][part], Matrix.Translation((0, i * 5.0 - 7.5, 0)))
    studio()


def studio():
    scene.world("#a9b8ea", "#cdbfe0", 0.72, "#7d74a8")
    scene.sun((-0.62, 0.42, -0.66), 3.3, (1, 0.9, 0.76))
    scene.sun((-0.4, -0.75, 0.25), 1.1, (0.55, 0.62, 1), shadow=False)


def weapon_pictures(W, folder, size=512, samples=48):
    os.makedirs(folder, exist_ok=True)
    for name, w in W.items():
        scene.clear()
        scene.HAZE = False
        lo, hi = w["bounds"]
        mid = Vector(((lo + hi) / 2).tolist())
        tall = float(hi[2] - lo[2])
        lean = Matrix.Rotation(math.radians(-38), 4, "X") @ Matrix.Rotation(math.radians(-24), 4, "Z") @ Matrix.Translation(-mid)
        places = [lean]
        if name == "DualDaggers":  # crossed
            places = [Matrix.Translation((0.35, 0.42, 0)) @ lean, Matrix.Translation((-0.35, -0.42, 0)) @ Matrix.Scale(-1, 4, (0, 1, 0)) @ lean]
        for at in places:
            for part, m in w["parts"].items():
                scene.put(m, "Neon" if part in NEON else "SmoothPlastic", w["looks"][part], at)
        studio()
        scene.camera((30, 0, 2.0), (0, 0, 0), ortho=tall * (0.94 if name != "DualDaggers" else 1.12))
        scene.shoot(os.path.join(folder, name + ".png"), size, size, samples, clear_film=True)


def arena_scene(A, flags=None):
    """flags: the islands of capture the flag, on top of the arena"""
    scene.clear()
    scene.HAZE = True
    gone = set()
    if flags:
        away = flags.layout["without"]
        gone = {(round(q["position"][0]), round(-q["position"][2])) for kind, names in away.items() for q in A.layout[kind] if q["name"] in names}
    for m, look, colour, at in A.shown + (flags.shown if flags else []):
        if (round(at.translation.x), round(at.translation.y)) not in gone:
            scene.put(m, look, colour, at)
    # the floating hook points, which the server makes: src/server/HookPoints.luau
    gem = kit.finish(kit.gem(1.7, 3.4, 6, "#ffffff", 0.5, 0.0), "HookGem", ao=0)
    for q in A.layout["hooks"] + (flags.layout["hooks"] if flags else []):
        x, y, z = q["position"]
        scene.put(gem, "Neon", "#ffc454", Matrix.Translation((x, -z, y - 1.7)))
        if not q.get("bare"):
            rock = A.meshes["Arena/Islet2"]
            scene.put(rock, "SmoothPlastic", "#ffffff", Matrix.Translation((x, -z, y + 1.2 - float(rock.lo[2]))))
    scene.sky()


# Blackwater at night, lit roughly as MapConfig says
CITY_VIEWS = {"city": ((-150, -196, 206), (0, 0, 150), 26), "city_alley": ((23, 131.5, 106), (80, 131, 121), 17), "city_square": ((-10, -96, 108), (6, 0, 150), 17), "city_roofs": ((62, 118, 178), (-60, 40, 165), 20),
              "city_site": ((-70, 104, 172), (-150, 30, 160), 20), "city_town": ((-20, 150, 152), (90, 112, 120), 20), "city_docks": ((-30, -120, 122), (60, -200, 130), 20)}


# Hollowmere: its own light is brighter and greener
PARK_VIEWS = {"park": ((-190, -230, 200), (6, 10, 140), 26), "park_plaza": ((8, -104, 107), (0, 0, 165), 17), "park_coaster": ((-60, 72, 112), (30, 150, 146), 19), "park_works": ((92, 30, 150), (170, -30, 118), 18),
              "park_midway": ((-6, -190, 108), (30, -120, 124), 18), "park_house": ((-108, 24, 108), (-160, 74, 124), 18), "park_wheel": ((-46, 12, 214), (60, -100, 140), 17), "park_lake": ((-58, -58, 122), (-120, -130, 122), 18)}

# the small maps of duels
DUEL_CITY_VIEWS = {"duel_city": ((118, -138, 196), (0, 2, 112), 26), "duel_city_ground": ((84, 4, 107), (0, -2, 116), 18)}
DUEL_PARK_VIEWS = {"duel_park": ((118, -140, 176), (0, 2, 120), 26), "duel_park_ground": ((91, -4, 108), (0, 0, 118), 18)}


def city_scene(A, clear=False):
    """clear: a brighter night with little fog, for a small picture that has to be readable"""
    scene.clear()
    scene.HAZE = False
    park = A.kind == "Park"
    for m, look, colour, at in A.shown:
        scene.put(m, look, colour, at)
    glass = kit.finish(kit.gem(1.4, 2.8, 6, "#ffffff", 0.5, 0.0), "HookGem", ao=0)
    for q in A.layout["hooks"]:
        x, y, z = q["position"]
        scene.put(glass, "Neon", "#ffc454", Matrix.Translation((x, -z, y - 1.4)))
    for q in A.parts:
        if q.get("light"):
            scene.lamp((q["cf"][0], -q["cf"][2], q["cf"][1]), q["light"]["color"], (16000 if clear else 5000) * q["light"]["brightness"] * (q["light"]["range"] / 34) ** 2)
    scene.world("#1c3238" if park else "#26303f", "#4c7478" if park else "#5a6878", 1.0 if clear else 0.8 if park else 0.55, "#141a20")
    scene.sun((-0.5, 0.35, -0.8), 3.4 if clear else 1.3 if park else 0.7, (0.62, 0.84, 0.94) if park else (0.62, 0.74, 1.0), 4)
    scene.fog(0.0005 if clear else 0.0011, "#6f9a9c" if park else "#7f92a6")


# The cards of the map vote: from the air, close enough to recognise at the size of a stamp (cards.py)
CARD_VIEWS = {"Islands": ((-128, -153, 160), (6, 2, 88), 29), "City": ((118, -172, 196), (-4, 14, 156), 23), "Park": ((26, -160, 138), (0, 0, 170), 21),
              "Duel": ((88, -112, 172), (0, 0, 100), 27), "DuelCity": ((150, -66, 168), (4, 0, 122), 30), "DuelPark": ((112, -130, 150), (2, 0, 134), 31)}

DUEL_VIEWS = {"duel_overview": ((95, -120, 175), (0, 0, 104), 30), "duel_ground": ((62, -4, 109), (0, 2, 106), 24)}
FLAG_VIEWS = {"ctf_overview": ((60, -290, 260), (15, 0, 90), 27), "ctf_base": ((112, 34, 122), (166, -4, 104), 20)}


def arena_pictures(folder, views=None, samples=32):
    os.makedirs(folder, exist_ok=True)
    for name, (at, look, lens) in (views or ARENA_VIEWS).items():
        scene.camera(at, look, lens=lens, far=5000)
        scene.shoot(os.path.join(folder, name + ".jpg"), 1600, 900, samples, quality=84)
