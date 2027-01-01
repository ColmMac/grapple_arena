"""Pictures of the maps for the cards of the map vote.   tools/cards.sh runs this and then tools/bake_cards.luau

--render [Id,...]  takes them again (all, or only these) and writes assets/cards/<Id>.jpg
Then every picture in assets/cards, wherever it came from (a screenshot from Studio is just as good), is cropped, brought to
SIZE and packed into build/assets/cards/<Id>.bin. The format is that of a JPEG without its last step, which zstd does better:
blocks of 8 x 8, colour at half size. src/shared/Util/Photo.luau unpacks it.
"""
import os, struct, sys
import numpy as np
import bpy
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True
ROOT = os.path.dirname(os.path.dirname(HERE))
PICTURES, OUT = os.path.join(ROOT, "assets", "cards"), os.path.join(ROOT, "build", "assets", "cards")
SIZE = (576, 544)  # both must divide by 16
QUALITY = 88

LUMA = """16 11 10 16 24 40 51 61 12 12 14 19 26 58 60 55 14 13 16 24 40 57 69 56 14 17 22 29 51 87 80 62
18 22 37 56 68 109 103 77 24 35 55 64 81 104 113 92 49 64 78 87 103 121 120 101 72 92 95 98 112 100 103 99"""
CHROMA = """17 18 24 47 99 99 99 99 18 21 26 66 99 99 99 99 24 26 56 99 99 99 99 99 47 66 99 99 99 99 99 99
99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99 99"""


def steps(table):
    base = np.array([int(n) for n in table.split()], float)
    return np.clip(np.floor((base * (200 - 2 * QUALITY) + 50) / 100), 1, 255)


def read(path):
    """rows from the top, red green blue from 0 to 255"""
    image = bpy.data.images.load(path)
    w, h = image.size
    pixels = np.empty(w * h * image.channels, np.float32)
    image.pixels.foreach_get(pixels)
    return pixels.reshape(h, w, image.channels)[::-1, :, :3].astype(float) * 255


def fit(p):
    """The largest part of the right shape from the middle, then averaged down to SIZE"""
    w, h = SIZE
    high, wide = p.shape[:2]
    share = min(wide / w, high / h)
    cw, ch = int(round(w * share)), int(round(h * share))
    x, y = (wide - cw) // 2, (high - ch) // 2
    p = p[y:y + ch, x:x + cw]
    for axis, size in ((0, h), (1, w)):
        have = p.shape[axis]
        if have != size:
            fine = max(1, int(np.ceil(have / size)))  # samples for each new pixel
            at = (np.arange(size * fine) + 0.5) * have / (size * fine) - 0.5
            low = np.clip(np.floor(at).astype(int), 0, have - 1)
            top, part = np.minimum(low + 1, have - 1), np.clip(at - low, 0, 1)
            part = part.reshape((-1, 1, 1) if axis == 0 else (1, -1, 1))
            p = np.take(p, low, axis) * (1 - part) + np.take(p, top, axis) * part
            p = p.reshape((size, fine) + p.shape[1:]).mean(1) if axis == 0 else p.reshape(p.shape[0], size, fine, 3).mean(2)
    return p


def pack(p):
    w, h = SIZE
    r, g, b = p[..., 0], p[..., 1], p[..., 2]
    planes = [0.299 * r + 0.587 * g + 0.114 * b - 128, -0.168736 * r - 0.331264 * g + 0.5 * b, 0.5 * r - 0.418688 * g - 0.081312 * b]
    planes[1:] = [c.reshape(h // 2, 2, w // 2, 2).mean((1, 3)) for c in planes[1:]]
    k = np.arange(8)
    wave = np.cos((2 * k[None, :] + 1) * k[:, None] * np.pi / 16) * np.where(k == 0, np.sqrt(1 / 8), 0.5)[:, None]
    tables = [steps(LUMA), steps(CHROMA)]
    out = struct.pack("<HH", w, h) + b"".join(t.astype(np.uint8).tobytes() for t in tables)
    for i, plane in enumerate(planes):
        high, wide = plane.shape
        blocks = plane.reshape(high // 8, 8, wide // 8, 8).transpose(0, 2, 1, 3).reshape(-1, 8, 8)
        values = np.rint((wave @ blocks @ wave.T).reshape(-1, 64) / tables[min(i, 1)])
        out += values[:, 0].astype("<i2").tobytes()  # all the averages, then all the values of one frequency after another
        out += np.clip(values[:, 1:], -127, 127).astype(np.int8).T.tobytes()
    return out


def render(names):
    import arena, city, city_plan, duel_plan, park_pieces, park_plan, previews, scene
    for name in names:
        if name == "City":
            plan, layout = city_plan.lay_out()
            previews.city_scene(city.build(plan, layout, {}), clear=True)
        elif name == "Park":
            plan, layout = park_plan.lay_out()
            park_pieces.LEGS[:] = plan.legs
            previews.city_scene(city.build(plan, layout, {}, "Park"), clear=True)
        elif name in duel_plan.PLANS:
            plan, layout = duel_plan.PLANS[name]()
            previews.city_scene(city.build(plan, layout, {}, name[4:]), clear=True)
        else:
            built = arena.build("Main")
            previews.arena_scene(arena.build("Duel", built.meshes) if name == "Duel" else built)  # which borrows shapes of the big one
        at, look, lens = previews.CARD_VIEWS[name]
        scene.camera(at, look, lens=lens, far=5000)
        scene.shoot(os.path.join(PICTURES, name + ".jpg"), SIZE[0] * 2, SIZE[1] * 2, 32, quality=92)


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    os.makedirs(PICTURES, exist_ok=True)
    os.makedirs(OUT, exist_ok=True)
    if "--render" in args:
        after = args[args.index("--render") + 1:]
        render(after[0].split(",") if after else list(previews.CARD_VIEWS))
    seen = {}
    for file in sorted(os.listdir(PICTURES)):
        name, kind = os.path.splitext(file)
        if kind.lower() in (".jpg", ".jpeg", ".png"):
            assert name not in seen, f"two pictures for {name}: {seen[name]} and {file}; take one away"
            seen[name] = file
            raw = pack(fit(read(os.path.join(PICTURES, file))))
            open(os.path.join(OUT, name + ".bin"), "wb").write(raw)
            print("card", file, len(raw) // 1024, "KB before packing")
