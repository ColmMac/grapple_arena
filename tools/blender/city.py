"""Puts Blackwater and Hollowmere together: the solid parts and pieces of city_plan.py and park_plan.py as the parts tools/bake.luau turns into
assets/roblox/CityArena.rbxm and ParkArena.rbxm. Walls, floors and roofs are plain parts with Roblox's own materials: they are what one stands on and what
one sees, so the hook always lands where it looks. The meshes on them only dress them.
"""
import json, math, os, random
from mathutils import Matrix, Vector
from kit import *
import city_pieces, park_pieces
from arena import Arena, cframe, spot, from_axes, UPRIGHT

TURN = lambda yaw: Matrix.Rotation(math.radians(yaw), 4, "Z")
MODELS = {"PAD": "#1b8ca8", "VENT": "#d05a20", "LAMP": "#ff9f45"}
ANCHORS = {"smoke", "searchlight", "mist"}  # places for effects of the client: no shape


# What tells the maps apart. key: of their meshes; lift, boat: what the movers look like
LOOKS = {
    "City": dict(pieces=city_pieces, water="#101c22", far=city_pieces.skyline, tones=("#8894a0", "#a87838"), lift=lambda w, d: city_pieces.lift(), boat=city_pieces.ferry, paint=("#6a6258", "#5e666c")),
    "Park": dict(pieces=park_pieces, water="#0e1f22", far=park_pieces.hills, tones=("#6a8088", "#b88040"), lift=park_pieces.carriage, boat=park_pieces.swan_boat, paint=("#ffffff", "#ffffff")),
}


class City(Arena):
    def __init__(self, layout, meshes, kind="City"):
        self.kind, self.look = kind, LOOKS[kind]
        self.layout, self.meshes, self.parts, self.groups, self.shown = layout, meshes, [], {}, []

    def mesh(self, name, shape, **how):
        key = f"{self.kind}/{name}"
        if key not in self.meshes:
            self.meshes[key] = finish(shape() if callable(shape) else shape, key, **{"ao": 0, **how})
        return key


def key_of(piece, args):
    text = "_".join(str(a) for a in args)
    return "".join(c if c.isalnum() else "_" for c in f"{piece}_{text}" if c != ".") if args else piece


def build(plan, layout, meshes, kind="City"):
    A = City(layout, meshes, kind)
    pieces = A.look["pieces"]
    for path in ("Static", "Collision", "Core", "Bridges", "High", "Pads", "Movers", "Vents", "Spawns"):
        A.group(path)
    block = finish(bx_unit(), "Block", ao=0)
    drum = finish(lathe([(0.5, -0.5), (0.5, 0.5)], 20) + flat(ngon(20, 0.5), 0.5) + flat(ngon(20, 0.5), -0.5, up=False), "Drum", ao=0)
    wedge = finish(Shape([(-0.5, -0.5, -0.5), (0.5, -0.5, -0.5), (0.5, 0.5, -0.5), (-0.5, 0.5, -0.5), (0.5, -0.5, 0.5), (-0.5, -0.5, 0.5)], [(0, 3, 2, 1), (0, 1, 4, 5), (3, 5, 4, 2), (1, 2, 4), (0, 5, 3)], "#ffffff", 1), "Wedge", ao=0)
    for s in plan.solids:
        x, y, z = s["at"]
        sx, sy, sz = s["size"]
        at = Matrix.Translation((x, -z, y)) @ TURN(s["yaw"]) @ Matrix.Rotation(math.radians(-s.get("tilt", 0)), 4, "Y")
        if s["shape"] == "Tri":
            corner(A, s, wedge)
            continue
        frame = at @ Matrix.Rotation(math.radians(-90), 4, "Y") if s["shape"] == "Drum" else at
        ghost = s.get("ghost") or not s["grid"]
        A.parts.append(dict(path=f"Collision/{s['group']}", name=s["name"], cls="WedgePart" if s["shape"] == "Wedge" else "Part", shape="Cylinder" if s["shape"] in ("Drum", "Pipe") else "Block", cf=cframe(frame),
                            size=[sx, sy, sz], color=s["colour"], material=s["material"], transparency=1 if s.get("hidden") else 0, reflectance=s["shine"], shadow=s["shadow"] and not s.get("hidden"),
                            collide=not ghost, touch=False, query=not ghost, primary=False, attributes={}))
        if s.get("hidden"):
            continue
        if s["shape"] == "Drum":
            A.shown.append((drum, s["material"], s["colour"], at @ Matrix.Diagonal((sy, sz, sx, 1))))
        elif s["shape"] == "Pipe":
            A.shown.append((drum, s["material"], s["colour"], frame @ Matrix.Rotation(math.radians(90), 4, "Y") @ Matrix.Diagonal((sz, sy, sx, 1))))
        else:
            A.shown.append((wedge if s["shape"] == "Wedge" else block, s["material"], s["colour"], at @ Matrix.Diagonal((sx, sz, sy, 1))))
    for q in plan.props:
        x, y, z = q["at"]
        at = Matrix.Translation((x, -z, y)) @ TURN(q["yaw"]) @ Matrix.Rotation(math.radians(-q["tilt"]), 4, "Y") @ Matrix.Diagonal((q["scale"][0], q["scale"][2], q["scale"][1], 1))
        path, more = f"Static/{q['group']}", dict(Life=q["tag"]) if q["tag"] else {}
        if q["piece"] in ANCHORS:
            anchor(A, path, q["name"], q["at"], q["colour"], q["light"], more)
            continue
        key = A.mesh(key_of(q["piece"], q["args"]), lambda: getattr(pieces, q["piece"])(*q["args"]))
        # thin things cost more as shadows than they show
        A.put(path, q["name"], key, at, q["colour"], q["look"], q["shadow"] and q["group"] not in ("Details", "Facades"), q["light"])
        A.parts[-1]["attributes"].update(more)
    for k, l in enumerate(plan.lamps()):
        anchor(A, "Static/Lights", f"Light{k + 1}", l["at"], l["colour"], dict(color=l["colour"], range=l["range"], brightness=l["brightness"]), {})
    A.parts.append(dict(path="Static/Water", name="Water", cls="Part", shape="Block", cf=cframe(Matrix.Translation((0, 0, 59.5))), size=[2000, 1, 2000], color=A.look["water"], material="Glass", transparency=0, reflectance=0.12,
                        shadow=False, collide=False, touch=False, query=False, primary=False, attributes={}))
    A.shown.append((block, "Water", A.look["water"], Matrix.Translation((0, 0, 59.5)) @ Matrix.Diagonal((2000, 2000, 1, 1))))
    for k in range(3):
        houses, lights = A.look["far"](k)
        at = Matrix.Translation((0, 0, 58)) @ TURN(120 * k)
        A.put("Static/Skyline", f"Skyline{k + 1}", A.mesh(f"Skyline{k + 1}", houses), at, A.look["tones"][0], "Plaster", False)
        A.put("Static/Skyline", f"SkylineLights{k + 1}", A.mesh(f"SkylineLights{k + 1}", lights), at, A.look["tones"][1], "Neon", False)
    moving(A, layout)
    for s in layout["spawns"]:
        x, y, z = s["position"]
        away = Vector((x, 0, z)).normalized()
        right = Vector((0, 1, 0)).cross(away)
        A.solid("Spawns", s["name"], from_axes((x, y, z), right, (0, 1, 0), away), (4, 1, 4), "#ffffff", collide=False, query=False)
    for part in A.parts:
        stand = part["attributes"].get("StandIn")
        if stand:
            part["attributes"]["StandIn"] = stand.replace("Arena/", kind + "/")
    return A


def corner(A, s, wedge):
    """Three-cornered ground: a wedge on its side. Its size along x and z has a sign: that is where the corner's sides go"""
    x, y, z = s["at"]
    dx, high, dz = s["size"]
    e1, e2 = (math.copysign(1, dx), 0), (0, math.copysign(1, dz))
    A.triangle(f"Collision/{s['group']}", s["name"], (x - dx / 2, z - dz / 2), e1, abs(dx), e2, abs(dz), y + high / 2, high, s["colour"], material=s["material"])
    part = A.parts[-1]
    part.update(transparency=0)
    c = part["cf"]
    m = Matrix(((c[3], c[4], c[5], c[0]), (c[6], c[7], c[8], c[1]), (c[9], c[10], c[11], c[2]), (0, 0, 0, 1)))
    turn = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))  # from the game's axes to Blender's
    A.shown.append((wedge, s["material"], s["colour"], turn @ m @ turn.inverted() @ Matrix.Diagonal((part["size"][0], part["size"][2], part["size"][1], 1))))


def bx_unit():
    return city_pieces.bx(0, 0, -0.5, 1, 1, 1)


def anchor(A, path, name, at, colour, light, attributes):
    A.parts.append(dict(path=path, name=name, cls="Part", shape="Block", cf=cframe(Matrix.Translation((at[0], -at[2], at[1]))), size=[1, 1, 1], color=colour, material="SmoothPlastic", transparency=1, reflectance=0,
                        shadow=False, collide=False, touch=False, query=False, primary=False, light=light, attributes=attributes))


def moving(A, L):
    """The models the game itself moves or switches: their names are those of the islands (docs/ARCHITECTURE.md)"""
    pieces, key, look = A.look["pieces"], A.kind, A.look
    for name, shape in (("Platform", pieces.platform), ("PlatformGlow", pieces.platform_glow), ("Pad", pieces.pad), ("PadGlow", pieces.pad_glow), ("Vent", pieces.vent), ("VentGlow", pieces.vent_glow)):
        A.mesh(name, shape)
    for h in L["elevated"]:
        path, m = f"High/{h['name']}", spot(h["position"])
        A.group(path, "Model")
        A.octagon_boxes(path, "Hit", h["position"], h["apothem"], h["thickness"], "#5a4c3c", "Platform", True, cframe(m))
        A.put(path, "Top", f"{key}/Platform", m)
        A.put(path, "Glow", f"{key}/PlatformGlow", m, MODELS["LAMP"], "Neon", False)
    where = {h["name"]: h["position"] for h in L["elevated"]}
    for q in L["pads"]:
        path, pos, to = f"Pads/{q['name']}", q["position"], where[q["target"]]
        A.group(path, "Model", Target=q["target"])
        turn = math.degrees(math.atan2(to[2] - pos[2], to[0] - pos[0]))
        A.solid(path, "Hit", *UPRIGHT(pos, q["radius"], 1.0), "#4a5056", shape="Cylinder", primary=True, touch=True, pivot=cframe(spot(pos)), stand="Pad")
        A.put(path, "Base", f"{key}/Pad", spot(pos, turn), "#5a6268", "Metal", False)
        A.put(path, "Glow", f"{key}/PadGlow", spot(pos, turn), MODELS["PAD"], "Neon", False)
    for q in L["vents"]:
        path, pos = f"Vents/{q['name']}", q["position"]
        A.group(path, "Model")
        A.solid(path, "Hit", *UPRIGHT(pos, q["radius"], 1.0), "#4a4440", shape="Cylinder", primary=True, touch=True, pivot=cframe(spot(pos)), stand="Vent")
        A.put(path, "Crust", f"{key}/Vent", spot(pos), "#4a4f54", "Metal", False)
        A.put(path, "Glow", f"{key}/VentGlow", spot(pos), MODELS["VENT"], "Neon", False, light=dict(color=MODELS["VENT"], range=12, brightness=0.8))
    for q in L["movers"]:
        path, pos, size = f"Movers/{q['name']}", q["from"], q["size"]
        A.group(path, "Model")
        m, boat = spot(pos), size[1] > 3
        name = f"Ferry_{size[0]}_{size[2]}" if boat else "Lift"
        A.mesh(name, lambda: look["boat" if boat else "lift"](size[0], size[2]))
        glow = A.mesh(f"FerryGlow_{size[0]}_{size[2]}", lambda: pieces.ferry_glow(size[0], size[2]))
        A.solid(path, "Hit", from_axes((pos[0], pos[1] - size[1] / 2, pos[2]), (1, 0, 0), (0, 1, 0), (0, 0, 1)), size, "#4a5056", primary=True, pivot=cframe(m), stand=name)
        A.put(path, "Body", f"{key}/{name}", m, look["paint"][0 if boat else 1], "Metal")
        A.put(path, "Glow", glow, m, MODELS["LAMP"], "Neon", False)
