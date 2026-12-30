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


DUEL_VIEWS = {"duel_overview": ((95, -120, 175), (0, 0, 104), 30), "duel_ground": ((62, -4, 109), (0, 2, 106), 24)}
FLAG_VIEWS = {"ctf_overview": ((60, -290, 260), (15, 0, 90), 27), "ctf_base": ((112, 34, 122), (166, -4, 104), 20)}


def arena_pictures(folder, views=None, samples=32):
    os.makedirs(folder, exist_ok=True)
    for name, (at, look, lens) in (views or ARENA_VIEWS).items():
        scene.camera(at, look, lens=lens, far=5000)
        scene.shoot(os.path.join(folder, name + ".jpg"), 1600, 900, samples, quality=84)
