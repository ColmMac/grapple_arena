"""Modelling kit: small shapes that know their colours, and the step that turns them into game meshes.

Everything is modelled in Blender's axes (z up) at 1 unit = 1 stud. Roblox (x, y, z) = Blender (x, z, -y), which is a
plain turn, so nothing is mirrored and faces keep their winding.

A Shape is a bag of flat faces with one colour each. Colours are display (sRGB) values from 0 to 1, because that is what
Roblox multiplies. finish() turns a Shape into triangles with smooth normals over the bevels, soft shading in the
corners (ambient occlusion) and an optional gradient.
"""
import math, random, struct
import bmesh
import numpy as np
from mathutils import Matrix, Vector, noise
from mathutils.bvhtree import BVHTree
from mathutils.geometry import tessellate_polygon

TAU = math.tau


def rgb(h):
    if isinstance(h, str):
        return np.array([int(h[i:i + 2], 16) / 255 for i in (1, 3, 5)])
    return np.array(h, float)


def mix(a, b, k):
    return rgb(a) * (1 - k) + rgb(b) * k


def unit(a):
    return a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-12)


class Shape:
    """V: points, F: faces (tuples of indices), C: a colour per face, K: per face, the sharpest angle still drawn smooth"""

    def __init__(self, V=(), F=(), C=None, K=50.0):
        self.V = np.array(V, float).reshape(-1, 3)
        self.F = [tuple(f) for f in F]
        n = len(self.F)
        self.C = np.ones((n, 3)) if C is None else np.array(C, float) if np.ndim(C) == 2 else np.tile(rgb(C), (n, 1))
        self.K = np.full(n, float(K)) if np.ndim(K) == 0 else np.array(K, float)

    def __add__(self, other):
        s = Shape()
        s.V = np.concatenate([self.V, other.V])
        k = len(self.V)
        s.F = self.F + [tuple(i + k for i in f) for f in other.F]
        s.C, s.K = np.concatenate([self.C, other.C]), np.concatenate([self.K, other.K])
        return s

    def copy(self):
        return Shape(self.V.copy(), list(self.F), self.C.copy(), self.K.copy())

    def at(self, x=0, y=0, z=0):
        s = self.copy()
        s.V = s.V + np.array([x, y, z], float)
        return s

    def scaled(self, x, y=None, z=None):
        s = self.copy()
        k = np.array([x, x if y is None else y, x if z is None else z], float)
        s.V = s.V * k
        if np.prod(k) < 0:
            s.F = [f[::-1] for f in s.F]
        return s

    def turned(self, axis, degrees):
        return self.by(Matrix.Rotation(math.radians(degrees), 4, axis))

    def by(self, m):
        s = self.copy()
        m = np.array(m)
        s.V = s.V @ m[:3, :3].T + m[:3, 3]
        return s

    def mirrored(self, axis):
        return self.scaled(*[-1 if a == axis else 1 for a in "XYZ"])

    def coloured(self, c):
        s = self.copy()
        s.C = np.tile(rgb(c), (len(s.F), 1))
        return s

    def facts(self):
        """Middle, direction and area of every face"""
        mid, nor, area = np.zeros((len(self.F), 3)), np.zeros((len(self.F), 3)), np.zeros(len(self.F))
        for i, f in enumerate(self.F):
            p = self.V[list(f)]
            mid[i] = p.mean(0)
            q = np.roll(p, -1, 0)
            n = 0.5 * np.cross(p - mid[i], q - mid[i]).sum(0)
            area[i] = np.linalg.norm(n)
            nor[i] = n / max(area[i], 1e-12)
        return mid, nor, area

    def paint(self, fn):
        """fn(middles, directions, colours) -> colours"""
        s = self.copy()
        mid, nor, _ = s.facts()
        s.C = np.clip(fn(mid, nor, s.C), 0, 1)
        return s

    def volume(self):
        v = 0.0
        for f in self.F:
            p = self.V[list(f)]
            for i in range(1, len(f) - 1):
                v += np.dot(p[0], np.cross(p[i], p[i + 1]))
        return v / 6

    def bounds(self):
        return self.V.min(0), self.V.max(0)


def join(shapes):
    out = Shape()
    shapes = [s for s in shapes if len(s.F)]
    if not shapes:
        return out
    offsets = np.cumsum([0] + [len(s.V) for s in shapes])
    out.V = np.concatenate([s.V for s in shapes])
    out.F = [tuple(i + int(o) for i in f) for s, o in zip(shapes, offsets) for f in s.F]
    out.C = np.concatenate([s.C for s in shapes])
    out.K = np.concatenate([s.K for s in shapes])
    return out


def from_bm(bm, colour, edge=1.0, smooth=50.0):
    """edge: how much brighter the bevels are, as if their paint had worn off"""
    bm.verts.index_update()
    bm.normal_update()
    layer = bm.faces.layers.int.get("bevel")
    c = rgb(colour)
    hi = np.clip(c * edge + (0.04 if edge > 1 else 0), 0, 1)
    s = Shape([v.co for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces], None, smooth)
    s.C = np.array([hi if layer and f[layer] else c for f in bm.faces]).reshape(-1, 3)
    bm.free()
    if s.volume() < 0:
        s.F = [f[::-1] for f in s.F]
    return s


def bevel(bm, width, segments=1, edges=None, angle=20):
    layer = bm.faces.layers.int.new("bevel")
    if width <= 0:
        return
    if edges is None:
        edges = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0) > math.radians(angle)]
    made = bmesh.ops.bevel(bm, geom=edges, offset=width, offset_type="OFFSET", segments=segments, profile=0.5, affect="EDGES", clamp_overlap=True)
    for f in made["faces"]:
        f[layer] = 1


def box(size, colour, width=0.1, edge=1.15, segments=1, taper=(1, 1), smooth=50.0):
    """A bevelled block around the origin. taper: size of the top compared with the bottom"""
    bm = bmesh.new()
    x, y, z = (k / 2 for k in size)
    v = [bm.verts.new((a * x * (taper[0] if c > 0 else 1), b * y * (taper[1] if c > 0 else 1), c * z)) for c in (-1, 1) for b in (-1, 1) for a in (-1, 1)]
    for f in ((0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)):
        bm.faces.new([v[i] for i in f])
    bevel(bm, width, segments)
    return from_bm(bm, colour, edge, smooth)


def ccw(points):
    p = [tuple(q) for q in points]
    area = sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(p, p[1:] + p[:1]))
    return p if area > 0 else p[::-1]


def inset(points, d):
    """The outline moved inwards by d (outwards if negative). Points must run counter-clockwise."""
    P = np.array(points, float)
    a, b = P - np.roll(P, 1, 0), np.roll(P, -1, 0) - P
    a, b = unit(a), unit(b)
    na, nb = np.stack([-a[:, 1], a[:, 0]], 1), np.stack([-b[:, 1], b[:, 0]], 1)
    m = na + nb
    k = np.maximum((m * na).sum(1), 0.35)
    return P + m / k[:, None] * d


def _boundary(points, q):
    """Distance from q to the outline"""
    A = np.array(points, float)
    B = np.roll(A, -1, 0)
    d = B - A
    t = np.clip(((q - A) * d).sum(1) / np.maximum((d * d).sum(1), 1e-12), 0, 1)
    return np.linalg.norm(A + d * t[:, None] - q, axis=1).min()


def shrink(points, distances):
    """inset() for several distances that never folds over itself: a corner stops where it meets the middle of the
    shape. Returns, per distance, the outline and how far each corner really went."""
    P = np.array(points, float)
    way = inset(P, 1.0) - P
    far = max(distances)
    most = np.full(len(P), far)
    for i in range(len(P)):
        if _boundary(P, P[i] + way[i] * far) < far * 0.97:
            lo, hi = 0.0, far
            for _ in range(24):
                m = (lo + hi) / 2
                if _boundary(P, P[i] + way[i] * m) >= m * 0.97:
                    lo = m
                else:
                    hi = m
            most[i] = lo
    out, along = [], np.roll(P, -1, 0) - P
    for d in distances:
        k = np.minimum(most, d)
        Q = P + way * k[:, None]
        for _ in range(4):  # a side that has shrunk past nothing would fold over: close it to a point
            back = ((np.roll(Q, -1, 0) - Q) * along).sum(1) < 1e-9
            for i in np.nonzero(back)[0]:
                j = (i + 1) % len(P)
                Q[i] = Q[j] = (Q[i] + Q[j]) / 2
                k[i] = k[j] = (k[i] + k[j]) / 2
            if not back.any():
                break
        out.append((Q, k))
    return out


def flat(points, z=0.0, colour="#ffffff", up=True):
    """A flat face from an outline, cut into triangles only later"""
    n = len(points)
    order = range(n) if up else range(n - 1, -1, -1)
    return Shape([(p[0], p[1], z) for p in points], [tuple(order)], colour)


def prism(points, z0, z1, colour, width=0.1, edge=1.15, segments=1, bottom=True, smooth=50.0, top=1.0):
    """An outline (any simple polygon) made solid between two heights, with bevelled edges. top scales the upper outline."""
    pts = ccw(points)
    cx, cy = np.mean(pts, 0)
    bm = bmesh.new()
    lo = [bm.verts.new((x, y, z0)) for x, y in pts]
    hi = [bm.verts.new((cx + (x - cx) * top, cy + (y - cy) * top, z1)) for x, y in pts]
    n = len(pts)
    bm.faces.new(hi)
    base = bm.faces.new(lo[::-1])
    for i in range(n):
        bm.faces.new((lo[i], lo[(i + 1) % n], hi[(i + 1) % n], hi[i]))
    bm.normal_update()
    edges = [e for e in bm.edges if bottom or not all(v in lo for v in e.verts)]
    bevel(bm, width, segments, [e for e in edges if e.calc_face_angle(0) > math.radians(20)])
    if not bottom:
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.normal.z < -0.99], context="FACES")
    s = from_bm(bm, colour, edge, smooth)
    return s


def tile(points, z, depth, colour, width=0.12, edge=1.12):
    """A paving stone: flat top at z, bevelled rim, sides going down. No bottom: it is never seen."""
    pts = ccw(points)
    n = len(pts)
    inner = inset(pts, width)
    V = [(*p, z) for p in inner] + [(*p, z - width * 0.8) for p in pts] + [(*p, z - depth) for p in pts]
    F, C = [tuple(range(n))], [rgb(colour)]
    hi = np.clip(rgb(colour) * edge + 0.02, 0, 1)
    for i in range(n):
        j = (i + 1) % n
        F.append((i, n + i, n + j, j)); C.append(hi)
        F.append((n + i, 2 * n + i, 2 * n + j, n + j)); C.append(rgb(colour) * 0.8)
    return Shape(V, F, C, 50)


def lathe(profile, n, colour="#ffffff", phase=0.0, smooth=50.0, arc=TAU):
    """Turned shape. profile: (radius, z[, colour]) from bottom to top; the colour is that of the band above the point."""
    rings, V, F, C = [], [], [], []
    for p in profile:
        r, z = p[0], p[1]
        if r < 1e-6:
            rings.append([len(V)]); V.append((0, 0, z))
        else:
            rings.append(list(range(len(V), len(V) + n)))
            V += [(r * math.cos(phase + TAU * k / n), r * math.sin(phase + TAU * k / n), z) for k in range(n)]
    for i in range(len(profile) - 1):
        a, b = rings[i], rings[i + 1]
        c = rgb(profile[i][2]) if len(profile[i]) > 2 and profile[i][2] is not None else rgb(colour)
        for k in range(n):
            j = (k + 1) % n
            if len(a) == 1 and len(b) == 1:
                break
            if len(a) == 1:
                F.append((a[0], b[j], b[k]))
            elif len(b) == 1:
                F.append((a[k], a[j], b[0]))
            else:
                F.append((a[k], a[j], b[j], b[k]))
            C.append(c)
    s = Shape(V, F, np.array(C).reshape(-1, 3), smooth)
    if s.volume() < 0:
        s.F = [f[::-1] for f in s.F]
    return s


def tube(path, radius, n, colour, cap=True, up=(0, 0, 1), squash=1.0, smooth=60.0):
    """A pipe along points. radius: a number or one per point"""
    P = np.array(path, float)
    R = np.full(len(P), radius) if np.ndim(radius) == 0 else np.array(radius, float)
    T = unit(np.gradient(P, axis=0))
    side = np.cross(T[0], up)
    if np.linalg.norm(side) < 1e-3:
        side = np.cross(T[0], (1, 0, 0))
    side = side / np.linalg.norm(side)
    V, F = [], []
    for i, (p, t) in enumerate(zip(P, T)):
        side = side - t * np.dot(side, t)
        side /= np.linalg.norm(side)
        other = np.cross(t, side)
        for k in range(n):
            a = TAU * k / n
            V.append(p + (side * math.cos(a) + other * math.sin(a) * squash) * R[i])
    for i in range(len(P) - 1):
        for k in range(n):
            j = (k + 1) % n
            F.append((i * n + k, i * n + j, (i + 1) * n + j, (i + 1) * n + k))
    if cap:
        F.append(tuple(range(n))[::-1])
        F.append(tuple((len(P) - 1) * n + k for k in range(n)))
    s = Shape(V, F, colour, smooth)
    if cap and s.volume() < 0:
        s.F = [f[::-1] for f in s.F]
    return s


def hull(points, colour, width=0.0, edge=1.18, merge=9.0, smooth=50.0, segments=1):
    """Chiselled rock: the skin around some points, nearly flat neighbours merged, edges bevelled"""
    bm = bmesh.new()
    for p in points:
        bm.verts.new(p)
    r = bmesh.ops.convex_hull(bm, input=bm.verts)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(merge), verts=bm.verts, edges=bm.edges)
    bm.normal_update()
    bevel(bm, width, segments, angle=max(merge, 12))
    return from_bm(bm, colour, edge, smooth)


def blob(colour, level=2, smooth=180.0):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=level, radius=1.0)
    return from_bm(bm, colour, 1.0, smooth)


def gem(r, h, n, colour, waist=0.35, table=0.55, phase=0.0):
    """Cut stone standing on its point: girdle at `waist` of the height, flat table on top. Always drawn faceted."""
    s = lathe([(0, 0), (r, h * waist), (r * table, h), (0, h)], n, colour, phase, smooth=1)
    return s


def crystal(r, h, n, colour, tip=0.3, lean=0.0, phase=0.0, base=0.82, deep=None):
    """Upright crystal, faceted; `deep` colours its foot"""
    c, d = rgb(colour), rgb(deep or colour)
    s = lathe([(r * base, 0), (r, h * (1 - tip) * 0.55), (r * 0.94, h * (1 - tip)), (0, h)], n, c, phase, smooth=1)
    s.V[-1] += (r * 0.35, 0, 0)
    s.F.append(tuple(range(n))[::-1])
    s.C, s.K = np.concatenate([s.C, d[None]]), np.append(s.K, 1)
    k = np.clip(np.array([s.V[list(f)][:, 2].mean() for f in s.F]) / h, 0, 1)[:, None]
    _, nor, _ = s.facts()
    s.C = np.clip((d * (1 - k) + c * k) * (0.9 + 0.22 * nor[:, :1] * 0.6 + 0.16 * nor[:, 1:2]), 0, 1)
    return s.turned("Y", lean) if lean else s


def slab(outline, rings, holes=(), hole_rings=(), colour="#ffffff", bevel_colour=None, cap=True, rim_colour=None, smooth=25.0):
    """A blade: an outline in the (y, z) plane with thickness along x.
    rings: (inset from the outline, half thickness), from the edge inwards. The last ring is closed by a flat face
    (cap) or by an inner wall. holes: outlines cut out of the flat face; hole_rings: (distance outside the hole, half
    thickness), from the flat face towards the hole."""
    out = ccw(outline)
    n = len(out)
    V, F, C = [], [], []
    c0, c1 = rgb(colour), rgb(bevel_colour if bevel_colour is not None else colour)
    c2 = rgb(rim_colour) if rim_colour is not None else c1

    def ring(pts, t):
        a = len(V)
        t = np.broadcast_to(t, len(pts))
        V.extend((x, p[0], p[1]) for p, x in zip(pts, t))
        V.extend((-x, p[0], p[1]) for p, x in zip(pts, t))
        return a, a + len(pts)

    def strip(a, b, n, colour):  # between two rings, a outside b
        for i in range(n):
            j = (i + 1) % n
            F.append((a[0] + i, a[0] + j, b[0] + j, b[0] + i)); C.append(colour)
            F.append((b[1] + i, b[1] + j, a[1] + j, a[1] + i)); C.append(colour)

    def wall(r, n, colour, flip=False):  # joins the front and back of one ring
        for i in range(n):
            j = (i + 1) % n
            f = (r[1] + i, r[1] + j, r[0] + j, r[0] + i)
            F.append(f[::-1] if flip else f)
            C.append(colour)

    steps, half = [d for d, _ in rings], [t for _, t in rings]
    made = [ring(pts, np.interp(went, steps, half)) for pts, went in shrink(out, steps)]
    wall(made[0], n, c2)
    for a, b in zip(made, made[1:]):
        strip(a, b, n, c1)
    last = made[-1]
    if not cap:
        wall(last, n, c0, True)
    else:
        loops = [[Vector((0, *V[last[0] + i][1:])) for i in range(n)]]
        ids = [(last[0] + i, last[1] + i) for i in range(n)]
        for h in holes:
            h = ccw(h)
            m = len(h)
            hr = [ring(inset(h, -d) if d else h, t) for d, t in hole_rings]
            wall(hr[-1], m, c2 * 0.8, True)
            for a, b in zip(hr, hr[1:]):
                strip(a, b, m, c1)
            loops.append([Vector((0, *V[hr[0][0] + i][1:])) for i in range(m)])
            ids += [(hr[0][0] + i, hr[0][1] + i) for i in range(m)]
        flatpts = [p for loop in loops for p in loop]
        for t in tessellate_polygon(loops):
            a, b, c = (flatpts[i] for i in t)
            if (b - a).cross(c - a).x < 0:
                t = t[::-1]
            F.append(tuple(ids[i][0] for i in t)); C.append(c0)
            F.append(tuple(ids[i][1] for i in t[::-1])); C.append(c0)
    return Shape(V, F, np.array(C), smooth)


def ngon(n, r, phase=0.0, cx=0.0, cy=0.0):
    return [(cx + r * math.cos(phase + TAU * k / n), cy + r * math.sin(phase + TAU * k / n)) for k in range(n)]


def octagon(apothem):
    """Flat sides facing 0, 45, 90... degrees"""
    return ngon(8, apothem / math.cos(TAU / 16), TAU / 16)


def smooth_path(points, per=6, closed=False):
    """Catmull-Rom curve through the points"""
    P = np.array(points, float)
    n = len(P)
    out = []
    for i in range(n if closed else n - 1):
        g = lambda k: P[k % n] if closed else P[min(max(k, 0), n - 1)]
        a, b, c, d = g(i - 1), g(i), g(i + 1), g(i + 2)
        for s in range(per):
            t = s / per
            out.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
    if not closed:
        out.append(P[-1])
    return np.array(out)


# From shapes to game meshes --------------------------------------------------------------------------------------------
class Mesh:
    """Finished triangles: P points, N directions, C colours per point, T corners. Still in Blender's axes."""

    def __init__(self, name, P, N, C, T):
        self.name, self.P, self.N, self.C, self.T = name, P, N, C, T
        self.lo, self.hi = P.min(0), P.max(0)

    @property
    def tris(self):
        return len(self.T)

    def average(self):
        a = np.linalg.norm(np.cross(self.P[self.T[:, 1]] - self.P[self.T[:, 0]], self.P[self.T[:, 2]] - self.P[self.T[:, 0]]), axis=1)
        return (self.C[self.T].mean(1) * a[:, None]).sum(0) / max(a.sum(), 1e-9)


def _triangles(V, f, n):
    if len(f) == 3:
        return [f]
    p = V[list(f)]
    if len(f) == 4:
        # cut the way that bends least, and never outside a hollow quad
        def ok(a, b, c):
            return np.dot(np.cross(p[b] - p[a], p[c] - p[a]), n) > 1e-12
        one = ok(0, 1, 2) and ok(0, 2, 3)
        two = ok(1, 2, 3) and ok(1, 3, 0)
        if one and (not two or np.linalg.norm(p[0] - p[2]) <= np.linalg.norm(p[1] - p[3])):
            return [(f[0], f[1], f[2]), (f[0], f[2], f[3])]
        if two:
            return [(f[1], f[2], f[3]), (f[1], f[3], f[0])]
        return [(f[0], f[1], f[2]), (f[0], f[2], f[3])]
    out = []
    for t in tessellate_polygon([[Vector(q) for q in p]]):
        a, b, c = (p[i] for i in t)
        if np.dot(np.cross(b - a, c - a), n) < 0:
            t = t[::-1]
        out.append(tuple(f[i] for i in t))
    return out


def finish(shape, name, ao=0.55, reach=None, tint="#4a3f7a", grade=None, rays=20, soften=None, floor=None):
    """ao: strength of the shading in the corners, reach: how far away something still darkens (studs), tint: the
    colour shadows lean to, grade(P, N) -> multiplier per corner, soften(P, N) -> other directions for the light,
    floor: height below which rays count as blocked"""
    V, F = shape.V, shape.F
    _, nor, area = shape.facts()
    around = [[] for _ in range(len(V))]
    for i, f in enumerate(F):
        if area[i] > 1e-9:
            for v in f:
                around[v].append(i)
    cosK = np.cos(np.radians(shape.K))
    corner = {}
    for v, faces in enumerate(around):
        if not faces:
            continue
        N = nor[faces]
        D = N @ N.T
        limit = np.maximum(cosK[faces][:, None], cosK[faces][None, :])
        same = D >= limit - 1e-6
        # neighbours of neighbours count as one group, so that a rounded edge stays smooth all the way
        group = list(range(len(faces)))
        for a in range(len(faces)):
            for b in range(a + 1, len(faces)):
                if same[a, b] and group[a] != group[b]:
                    old, new = group[b], group[a]
                    group = [new if g == old else g for g in group]
        w = area[faces]
        for g in set(group):
            idx = [k for k in range(len(faces)) if group[k] == g]
            n = (N[idx] * w[idx][:, None]).sum(0)
            n = n / max(np.linalg.norm(n), 1e-9)
            for k in idx:
                # a group that wraps round too far must not light a face from behind
                corner[(v, faces[k])] = n if np.dot(n, N[k]) > 0.25 else N[k]
    P, NN, C, T, seen = [], [], [], [], {}
    for i, f in enumerate(F):
        if area[i] <= 1e-9:
            continue
        for t in _triangles(V, f, nor[i]):
            tri = []
            for v in t:
                n = corner[(v, i)]
                key = (v, tuple(np.round(n, 3)), tuple(np.round(shape.C[i], 3)))
                if key not in seen:
                    seen[key] = len(P)
                    P.append(V[v]); NN.append(n); C.append(shape.C[i])
                tri.append(seen[key])
            if len(set(tri)) == 3:
                T.append(tri)
    P, NN, C, T = np.array(P), np.array(NN), np.array(C), np.array(T)
    if grade is not None:
        C = C * grade(P, NN)
    if ao > 0:
        size = np.linalg.norm(P.max(0) - P.min(0))
        dark = occlusion(P, NN, T, reach or size * 0.12, rays, floor)
        k = (dark * ao)[:, None]
        C = C * (1 - k) + C * rgb(tint) * k * 0.9
    if soften is not None:
        NN = unit(soften(P, NN))
    return Mesh(name, P, NN, np.clip(C, 0, 1), T)


def occlusion(P, N, T, reach, rays, floor=None):
    """How much of the sky each corner cannot see, 0 to 1"""
    tree = BVHTree.FromPolygons([Vector(p) for p in P], [tuple(int(i) for i in t) for t in T])
    golden = math.pi * (3 - math.sqrt(5))
    dirs = []
    for i in range(rays):
        z = math.sqrt((i + 0.5) / rays)
        r = math.sqrt(1 - z * z)
        dirs.append((r * math.cos(i * golden), r * math.sin(i * golden), z))
    out, memo = np.zeros(len(P)), {}
    for i, (p, n) in enumerate(zip(P, N)):
        key = (*np.round(p, 3), *np.round(n, 2))
        if key in memo:
            out[i] = memo[key]
            continue
        n = Vector(n)
        a = n.orthogonal().normalized()
        b = n.cross(a)
        start = Vector(p) + n * (reach * 0.012 + 1e-3)
        blocked = 0.0
        for x, y, z in dirs:
            d = a * x + b * y + n * z
            hit = tree.ray_cast(start, d, reach)
            if hit[0] is not None and hit[1].dot(d) < 0:
                blocked += 1 - (hit[3] / reach) ** 2
            elif floor is not None and start.z + d.z * reach < floor:
                blocked += 0.6
        out[i] = memo[key] = blocked / rays
    return out


def to_roblox(a):
    a = np.asarray(a)
    return np.stack([a[..., 0], a[..., 2], -a[..., 1]], -1)


def pack(m):
    """Compact form read by MeshStore.luau. Little endian:
    u32 points, u32 triangles, u32 colours, f32x3 middle, f32x3 size, then u16x3 per point (share of the size),
    i8x3 per point (direction), u16x3 per triangle, u8x3 per colour, and per point a u8 (u16 with over 256 colours)."""
    P, N = to_roblox(m.P), to_roblox(m.N)
    lo, hi = P.min(0), P.max(0)
    size = np.maximum(hi - lo, 1e-3)
    q = np.round((P - lo) / size * 65535).astype("<u2")
    levels = 63 if m.tris > 300 else 255
    table, index = np.unique(np.round(m.C * levels).astype(int), axis=0, return_inverse=True)
    table = np.round(table * 255 / levels).astype("u1")
    assert len(P) < 60000 and m.tris < 20000, f"{m.name}: {m.tris} triangles, {len(P)} points is more than Roblox takes"
    raw = struct.pack("<3I6f", len(P), m.tris, len(table), *((lo + hi) / 2), *size)
    raw += q.tobytes() + np.round(unit(N) * 127).astype("i1").tobytes() + m.T.astype("<u2").tobytes()
    raw += table.tobytes() + index.ravel().astype("u1" if len(table) <= 256 else "<u2").tobytes()
    return raw, dict(tris=m.tris, points=len(P), centre=[float(x) for x in (lo + hi) / 2], size=[float(x) for x in size])


def hexed(c):
    return "#" + "".join(f"{int(round(float(np.clip(x, 0, 1)) * 255)):02x}" for x in c)


def wobble(p, scale=1.0, seed=0.0):
    """Smooth noise from -1 to 1"""
    return noise.noise(Vector((p[0] * scale + seed * 17.3, p[1] * scale - seed * 9.1, (p[2] if len(p) > 2 else 0) * scale + seed * 4.7)))
