"""blender -b --factory-startup -P tools/blender/build_all.py -- [--only weapons,arena] [--renders] [--blend]

Builds every model and writes build/assets (meshes.bin, meshes.json, weapons.json, arena.json) for tools/bake.luau.
--blend also saves assets/blender/*.blend, --renders makes assets/previews. In an open Blender, run it with
exec(compile(open(path).read(), path, "exec"), {"__file__": path, "ARGS": ["--blend"]}).
"""
import json, os, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True
import importlib
import kit, scene, weapons, pieces, arena, previews
for module in (kit, scene, weapons, pieces, arena, previews):
    importlib.reload(module)  # an open Blender remembers the last version

args = globals().get("ARGS", sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
only = args[args.index("--only") + 1].split(",") if "--only" in args else ["weapons", "arena"]
ROOT = os.path.dirname(os.path.dirname(HERE))
OUT = os.path.join(ROOT, "build", "assets")


def write(name, meshes, data):
    """<name>.bin holds the packed meshes one after another, <name>.json says where, and everything else"""
    os.makedirs(OUT, exist_ok=True)
    blob, table = b"", {}
    for key, m in meshes.items():
        raw, info = kit.pack(m)
        table[key] = dict(info, at=len(blob), length=len(raw))
        blob += raw
    open(os.path.join(OUT, name + ".bin"), "wb").write(blob)
    json.dump(dict(data, meshes=table), open(os.path.join(OUT, name + ".json"), "w"), default=float)


t0 = time.time()
if "weapons" in only:
    W = weapons.build()
    write("weapons", {m.name: m for w in W.values() for m in w["parts"].values()},
          dict(weapons={n: dict(looks=w["looks"], base=w["base"], tip=w["tip"], left=w.get("left")) for n, w in W.items()}, neon=list(weapons.NEON)))
    for n, w in W.items():
        print(f"{n:12s} {sum(m.tris for m in w['parts'].values()):5d} triangles  " + "  ".join(f"{k} {m.tris}" for k, m in w["parts"].items()))
    if "--blend" in args:
        previews.weapon_scene(W)
        scene.save(os.path.join(ROOT, "assets/blender/weapons.blend"))
    if "--renders" in args:
        previews.weapon_pictures(W, os.path.join(ROOT, "assets/previews"))
if "arena" in only:
    A = arena.build("Main")
    D = arena.build("Duel", A.meshes)
    F = arena.build_flags(A.meshes)
    write("arena", A.meshes, dict(arenas={n: dict(parts=a.parts, groups=a.groups) for n, a in (("Arena", A), ("DuelArena", D), ("FlagIslands", F))}))
    print("arena", arena.count(A))
    print("duel arena", arena.count(D))
    print("flag islands (arena)", arena.count(F))
    if "--blend" in args or "--renders" in args:
        previews.arena_scene(A)
    if "--blend" in args:
        scene.save(os.path.join(ROOT, "assets/blender/arena.blend"))
    if "--renders" in args:
        previews.arena_pictures(os.path.join(ROOT, "assets/previews"))
        previews.arena_scene(D)
        previews.arena_pictures(os.path.join(ROOT, "assets/previews"), previews.DUEL_VIEWS)
        previews.arena_scene(A, F)
        previews.arena_pictures(os.path.join(ROOT, "assets/previews"), previews.FLAG_VIEWS)
print(f"done in {time.time() - t0:.0f} s")
