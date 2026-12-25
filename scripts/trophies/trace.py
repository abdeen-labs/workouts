# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
# Copyright Abdeen Industries.
"""Turns a posed statue into what the drawing starts from: where it is, which way each point faces, how deep it lies and which part it is.

No light, no material and no rendering: `paint.py` draws everything the picture shows.
"""
import sys
from kit import *

SIZE = 1920
FLOOR, TOP, WIDE = .232, .975, .95           # where the statue stands on the picture, how high and how wide it may get


def begin():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    s.cycles.device = "CPU"
    s.cycles.samples = 1
    s.cycles.use_denoising = False
    s.cycles.pixel_filter_type = "BOX"
    s.cycles.filter_width = .01
    s.cycles.max_bounces = 0
    s.render.film_transparent = True
    s.render.resolution_x = s.render.resolution_y = SIZE
    s.render.image_settings.file_format = "OPEN_EXR"
    s.render.image_settings.color_depth = "32"
    s.view_settings.view_transform = "Raw"
    return s


def guide(what, camera):
    m = bpy.data.materials.new(what)
    m.use_nodes = True
    t = m.node_tree
    t.nodes.clear()
    out, e = t.nodes.new("ShaderNodeOutputMaterial"), t.nodes.new("ShaderNodeEmission")
    t.links.new(e.outputs[0], out.inputs[0])
    if what == "normal":
        g, v = t.nodes.new("ShaderNodeNewGeometry"), t.nodes.new("ShaderNodeVectorTransform")
        v.vector_type, v.convert_from, v.convert_to = "NORMAL", "WORLD", "CAMERA"
        a = t.nodes.new("ShaderNodeVectorMath")
        a.operation = "MULTIPLY_ADD"
        a.inputs[1].default_value = (.5, .5, -.5)         # Blender's camera looks along +z here
        a.inputs[2].default_value = (.5, .5, .5)
        t.links.new(g.outputs["Normal"], v.inputs[0])
        t.links.new(v.outputs[0], a.inputs[0])
        t.links.new(a.outputs[0], e.inputs[0])
    else:
        c, d = t.nodes.new("ShaderNodeCombineColor"), t.nodes.new("ShaderNodeCameraData")
        i = t.nodes.new("ShaderNodeObjectInfo")
        t.links.new(d.outputs["View Z Depth"], c.inputs[0])
        t.links.new(i.outputs["Object Index"], c.inputs[1])
        t.links.new(c.outputs[0], e.inputs[0])
    return m


def trace(parts, path, turn_=0, rise=6, top=TOP, wide=WIDE, floor=FLOOR, shift=0.):
    """`parts` are (object, number). `turn_` turns the statue to its left, `rise` lifts the eye."""
    s = bpy.context.scene
    eye = Matrix.Rotation(math.radians(turn_), 4, "Z") @ Matrix.Rotation(math.radians(90 - rise), 4, "X")
    back = np.array(eye.inverted().to_3x3())
    pts = []
    for o, i in parts:
        o.pass_index = i
        v = np.empty(len(o.data.vertices) * 3)
        o.data.vertices.foreach_get("co", v)
        pts.append(v.reshape(-1, 3) @ back.T)
        o.data.shade_smooth()
        if i >= 2:
            modify(o, "EDGE_SPLIT", split_angle=math.radians(38))
            o.data.shade_smooth()
    p = np.concatenate(pts)
    lo, hi = p.min(0), p.max(0)
    scale = max((hi[0] - lo[0]) / wide, (hi[1] - lo[1]) / (top - floor))
    cam = bpy.data.cameras.new("eye")
    cam.type, cam.ortho_scale, cam.clip_end = "ORTHO", scale, 100
    o = bpy.data.objects.new("eye", cam)
    bpy.context.collection.objects.link(o)
    center = Vector(((lo[0] + hi[0]) / 2 - shift * scale, lo[1] + (.5 - floor) * scale, hi[2] + 5))
    o.matrix_world = Matrix.Translation(eye.to_3x3() @ center) @ eye
    s.camera = o
    out = []
    for what in ("normal", "depth"):
        m = guide(what, o)
        for obj, _ in parts:
            obj.data.materials.clear()
            obj.data.materials.append(m)
        s.render.filepath = str(path) + f"-{what}.exr"
        bpy.ops.render.render(write_still=True)
        img = bpy.data.images.load(s.render.filepath)
        a = np.empty(SIZE * SIZE * 4, "f4")
        img.pixels.foreach_get(a)
        out.append(a.reshape(SIZE, SIZE, 4)[::-1])
        Path(s.render.filepath).unlink()
    n, d = out
    mask = d[..., 3] > .5
    np.savez_compressed(path, normal=np.where(mask[..., None], n[..., :3] * 2 - 1, 0).astype("f2"), depth=np.where(mask, d[..., 0] / scale, 0).astype("f4"),
                        part=np.where(mask, np.round(d[..., 1]), 0).astype("u1"), scale=scale)
    print(path.name, "scale", round(scale, 2))
