# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
# Copyright Abdeen Industries.
"""Shapes in Blender: the athlete as a solid, equipment, and the plinth they all stand on."""
import bpy, bmesh, math
import numpy as np
from mathutils import Matrix, Vector
from pathlib import Path
from figure import *

BODY = Body(Path(__file__).parent / "body.npz")


def to_blender(p):
    p = np.asarray(p, float)
    return np.stack([p[..., 0], -p[..., 2], p[..., 1]], -1) * .1


def add(name, v, f):
    m = bpy.data.meshes.new(name)
    m.from_pydata(to_blender(v).tolist(), [], [list(map(int, q)) for q in f])
    m.update()
    o = bpy.data.objects.new(name, m)
    bpy.context.collection.objects.link(o)
    return o


def apply(o):
    """The object with its modifiers worked in."""
    bpy.context.view_layer.update()
    m = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    o.modifiers.clear()
    o.data = m
    return o


def modify(o, kind, **settings):
    m = o.modifiers.new(kind, kind)
    for k, v in settings.items():
        setattr(m, k, v)
    return apply(o)


def join(objects):
    objects = [o for o in objects if o]
    bm = bmesh.new()
    for o in objects:
        m = o.data.copy()
        m.transform(o.matrix_world)
        bm.from_mesh(m)
    m = bpy.data.meshes.new("joined")
    bm.to_mesh(m)
    for o in objects:
        bpy.data.objects.remove(o)
    o = bpy.data.objects.new("joined", m)
    bpy.context.collection.objects.link(o)
    return o


# MARK: The athlete

def head_shape():
    """A head without a face. Rows: height over the neck joint, half width, back, front."""
    from scipy.interpolate import CubicSpline
    rows = np.array([[-.50, .02, .62, .68], [-.46, .40, .30, .98], [-.32, .62, .02, 1.17], [-.10, .76, -.22, 1.25], [.18, .85, -.50, 1.29],
                     [.48, .90, -.70, 1.30], [.80, .91, -.80, 1.27], [1.11, .87, -.78, 1.14], [1.40, .73, -.58, .90], [1.61, .46, -.22, .56], [1.68, .02, .12, .18]])
    h, w, b, f = CubicSpline(np.arange(len(rows)), rows)(np.linspace(0, len(rows) - 1, 60)).T
    a = np.linspace(0, 2 * np.pi, 72, endpoint=False)
    v = np.stack([w[:, None] * np.cos(a), h[:, None] + 0 * a, (b + f)[:, None] / 2 + (f - b)[:, None] / 2 * np.sin(a)], -1).reshape(-1, 3)
    n, k = 72, len(h)
    q = [[i * n + j, (i + 1) * n + j, (i + 1) * n + (j + 1) % n, i * n + (j + 1) % n] for i in range(k - 1) for j in range(n)]
    q += [list(range(n)), list(range((k - 1) * n, k * n))[::-1]]
    return v, q


def bulge(p, j, side, short=.88, thick=1.28, peak=1.22):
    """A flexed arm the way it is drawn: a short, thick forearm and a peak on the upper arm."""
    weight = lambda *names: BODY.W[:, [i for i, n in enumerate(BODY.names) if n in names or (names[0] == "hand" and n.startswith(side + "Hand"))]].sum(1)[:, None]
    fore, hand, upper = weight(side + "ForeArm", side + "ForeArm2"), weight("hand"), weight(side + "Arm")

    def around(a, b, wide, long=1.):
        u, L = unit(b - a), np.linalg.norm(b - a)
        along = (p - a) @ u
        out = p - a - along[:, None] * u
        return a + (along * long)[:, None] * u + out * wide(along / L)[:, None]

    e, w = j["elbow"], j["wrist"]
    a = around(e, w, lambda x: 1 + (thick - 1) * step(0, .35, x), short)
    b = e + (w - e) * short + (p - w)
    c = around(j["shoulder"], e, lambda x: 1 + (peak - 1) * np.sin(np.pi * np.clip(x, 0, 1)) ** 2)
    j["wrist"] = e + (w - e) * short
    return p + fore * (a - p) + hand * (b - p) + upper * (c - p)


def fist(wrist, along, out, size=1.):
    """A closed hand is a block with round corners. Fingers are too small to draw."""
    along = unit(along)
    out = unit(out - out @ along * along)
    axes = np.stack([along, np.cross(out, along), out], 1)
    return box(np.asarray(wrist) + along * .86 * size + out * .20 * size, np.array([1.16, 1.12, .98]) * size, axes, bevel=.30 * size, segments=4)


def mitten(wrist, along, out):
    """An open hand, flat, with its fingers together."""
    along = unit(along)
    out = unit(out - out @ along * along)
    axes = np.stack([along, np.cross(out, along), out], 1)
    return box(np.asarray(wrist) + along * .80 + out * .04, (1.85, 1.0, .52), axes, bevel=.24, segments=4)


def ball(at, radii, bend=(0, 0, 0)):
    """An egg, for figures that are modeled by hand."""
    a, b = np.linspace(0, np.pi, 28), np.linspace(0, 2 * np.pi, 48, endpoint=False)
    v = np.stack([np.sin(a)[:, None] * np.cos(b), np.cos(a)[:, None] + 0 * b, np.sin(a)[:, None] * np.sin(b)], -1).reshape(-1, 3)
    v[:48, 0::2] = v[-48:, 0::2] = 0
    v = v * radii @ euler(*bend).T + np.asarray(at, float)
    return add("ball", v, [[i * 48 + j, i * 48 + (j + 1) % 48, (i + 1) * 48 + (j + 1) % 48, (i + 1) * 48 + j] for i in range(27) for j in range(48)])


def clay(parts, soft=10, size=.0062):
    """Presses shapes into one, and rubs the seams smooth."""
    return modify(modify(join(parts), "REMESH", mode="VOXEL", voxel_size=size), "SMOOTH", factor=.5, iterations=soft)


def athlete(chisel=.8, size=.0062, head=True, flex=(), **how):
    p, (R, t), joints, bones = pose(BODY, **how)
    for s in flex:
        p = bulge(p, joints[s], SIDES[s])
    for s, hand in how.get("hands", {}).items():                # what the blocks below stand for
        if hand.fingers is not None and hand.palm is not None:
            w = joints[s]["wrist"]
            its = BODY.W[:, [i for i, n in enumerate(BODY.names) if n.startswith(SIDES[s] + "Hand")]].sum(1)[:, None]
            p = p + its * (w + (p - w) * .45 - p)
    # Muscles stand out more than they would in life, so that they can still be seen in a small picture.
    keep = BODY.v[:, 1] < 15.32
    hands = BODY.W[:, [i for i, n in enumerate(BODY.names) if "Hand" in n]].sum(1)
    feet = BODY.W[:, [i for i, n in enumerate(BODY.names) if "Foot" in n or "Toe" in n]].sum(1)
    soft = np.clip(1 - 1.5 * hands - 1.5 * feet, 0, 1) * step(15.2, 14.6, BODY.v[:, 1])
    soft = soft * (1 - .85 * BODY.cloth)
    for n, much in ((220, .55), (44, .5)):
        p = p + (chisel * much * soft)[:, None] * (p - BODY.smooth(p, n))
    f = BODY.f[keep[BODY.f].all(1)]
    # Close the neck.
    e = np.sort(np.r_[f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 3]], f[:, [3, 0]]], 1)
    _, first, count = np.unique(e, axis=0, return_index=True, return_counts=True)
    m = len(f)
    edges = np.r_[f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 3]], f[:, [3, 0]]][first[count == 1]]
    ring = edges[BODY.v[edges].min(1)[:, 1] > 14.5]
    top = len(p)
    p = np.r_[p, [p[np.unique(ring)].mean(0)]]
    f = [list(q) for q in f] + [[b, a, top] for a, b in ring]
    used = np.unique(np.concatenate([np.array(q) for q in f]))
    index = np.full(len(p), -1)
    index[used] = np.arange(len(used))
    parts = [add("body", p[used], [index[q] for q in f])]
    if head:
        v, q = head_shape()
        v = v * [1.02, 1.02, 1.02] + BODY.J["Head"][0] + [0, .20, .02]
        parts.append(add("head", v @ R.T + t, q))
    for s, hand in how.get("hands", {}).items():
        if hand.fingers is not None and hand.palm is not None:
            block = [joints[s]["wrist"], np.asarray(hand.fingers, float), np.asarray(hand.palm, float)]
            parts.append(fist(*block, 1.15 if s in flex else 1.) if hand.curl >= .9 else mitten(*block))
    o = join(parts)
    o = modify(o, "REMESH", mode="VOXEL", voxel_size=size)
    # Swollen and shrunk again, which closes what is too narrow to draw: the gaps between fingers and the folds of the armpits.
    o = modify(o, "SMOOTH", factor=.5, iterations=4)
    o = modify(o, "DISPLACE", strength=.010, mid_level=0)
    o = modify(o, "REMESH", mode="VOXEL", voxel_size=size)
    o = modify(o, "SMOOTH", factor=.5, iterations=4)
    o = modify(o, "DISPLACE", strength=-.0092, mid_level=0)
    o = modify(o, "SMOOTH", factor=.5, iterations=6)
    return o, joints, bones


# MARK: Equipment. Positions are in the figure's decimeters.

def lathe(profile, center, axis, n=72):
    """Turn (along, radius) pairs around an axis."""
    B = basis(axis, X if abs(unit(axis)[0]) < .8 else Y)
    a = np.linspace(0, 2 * np.pi, n, endpoint=False)
    profile = [(profile[0][0], .0005), *profile, (profile[-1][0], .0005)]
    v = np.array([[x, r * np.cos(t), r * np.sin(t)] for x, r in profile for t in a]) @ B.T + np.asarray(center, float)
    k = len(profile)
    q = [[i * n + j, (i + 1) * n + j, (i + 1) * n + (j + 1) % n, i * n + (j + 1) % n] for i in range(k - 1) for j in range(n)]
    o = add("lathe", v, q)
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=.0002)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(o.data)
    return o


def rod(a, b, r, n=40):
    a, b = np.asarray(a, float), np.asarray(b, float)
    L = np.linalg.norm(b - a)
    c = min(r * .35, L * .2)
    return lathe([(0, r - c), (c, r), (L - c, r), (L, r - c)], a, b - a, n)


def tube(points, r, closed=False, n=24, samples=12):
    """A bent rod through points."""
    from scipy.interpolate import CubicSpline
    P = np.asarray(points, float)
    if closed:
        P = np.r_[P, P[:1]]
    t = np.r_[0, np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))]
    c = CubicSpline(t, P, bc_type="periodic" if closed else "natural")
    s = np.linspace(0, t[-1], samples * len(P), endpoint=not closed)
    p, d = c(s), unit(c(s, 1))
    side = unit(np.cross(d[0], [.31, .52, .79]))
    v = []
    a = np.linspace(0, 2 * np.pi, n, endpoint=False)
    rr = np.broadcast_to(r, len(s)) if np.ndim(r) < 1 else np.interp(s, np.linspace(0, t[-1], len(r)), r)
    for i in range(len(s)):
        side = unit(side - side @ d[i] * d[i])
        other = np.cross(d[i], side)
        v.append(p[i] + rr[i] * (np.cos(a)[:, None] * side + np.sin(a)[:, None] * other))
    k = len(s)
    q = [[i % k * n + j, (i + 1) % k * n + j, (i + 1) % k * n + (j + 1) % n, i % k * n + (j + 1) % n] for i in range(k if closed else k - 1) for j in range(n)]
    if not closed:
        q += [list(range(n))[::-1], list(range((k - 1) * n, k * n))]
    return add("tube", np.concatenate(v), q)


def box(center, size, axes=None, bevel=.08, segments=3):
    s = np.asarray(size, float) / 2
    v = np.array([[x, y, z] for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)]) * s
    if axes is not None:
        v = v @ np.asarray(axes).T
    o = add("box", v + np.asarray(center, float), [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]])
    return modify(o, "BEVEL", width=bevel * .1, segments=segments, limit_method="NONE") if bevel else o


def plate(center, axis, r, thick):
    """A weight plate: a rim, a sunken face and a hub."""
    t, rim = thick / 2, r * .16
    half = [(t * .45, r * .30), (t * .45, r - rim), (t, r - rim * .78), (t, r - rim * .12), (t * .8, r)]
    hub = [(t * .95, 0.001), (t * .95, r * .24)]
    side = hub + half
    return lathe([(-x, y) for x, y in side[1:]] + [(x, y) for x, y in side[:0:-1]], center, axis, 96)


def barbell(center, axis=X, half=6.2, grip=3.9, r=.15, plates=((2.15, .52), (2.15, .52)), sleeve=.25):
    """`plates` are (radius, thickness) from the inside out."""
    axis = unit(axis)
    c = np.asarray(center, float)
    parts = [rod(c - axis * half, c + axis * half, r)]
    for s in (1, -1):
        parts.append(rod(c + s * axis * (grip - .3), c + s * axis * grip, sleeve * 1.75))
        parts.append(rod(c + s * axis * grip, c + s * axis * half, sleeve))
        x = grip + .05
        for R, t in plates:
            parts.append(plate(c + s * axis * (x + t / 2), axis, R, t))
            x += t + .05
        parts.append(rod(c + s * axis * x, c + s * axis * (x + .22), sleeve * 1.6))
    return parts


def dumbbell(center, axis, size=1., hexagon=True):
    axis = unit(axis)
    c = np.asarray(center, float)
    parts = [rod(c - axis * .75 * size, c + axis * .75 * size, .16)]
    for s in (1, -1):
        a = .62 * size
        prof = [(0, .55), (.12, .74), (.62, .74), (.78, .52)]
        parts.append(lathe([(x * size, y * size) for x, y in prof], c + s * axis * a, s * axis, 6 if hexagon else 64))
    return parts


def kettlebell(center, up=Y, side=X, size=1.):
    """`center` is the middle of the ball."""
    up, side = unit(up), unit(side)
    c = np.asarray(center, float)
    from scipy.interpolate import CubicSpline
    t = np.linspace(0, 1, 9)
    r = CubicSpline(t, [.62, .86, 1.0, 1.075, 1.09, 1.04, .92, .72, .46])(np.linspace(0, 1, 40))
    prof = [(-.95, .55), *zip(np.linspace(-.90, .95, 40), r)]
    parts = [lathe([(x * size, y * size) for x, y in prof], c, up, 72)]
    pts = [(-.52, .62), (-.70, 1.10), (-.66, 1.55), (-.36, 1.84), (0, 1.90), (.36, 1.84), (.66, 1.55), (.70, 1.10), (.52, .62)]
    parts.append(tube([c + size * (x * side + y * up) for x, y in pts], .20 * size))
    return parts
