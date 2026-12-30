"""Turns finished meshes into Blender objects and takes pictures of them, lit roughly like the game."""
import math, os
import bpy
import numpy as np
from mathutils import Matrix, Vector
from kit import rgb


HAZE = False  # fade into the horizon with distance, as Roblox's Atmosphere does


def lin(c):
    c = np.asarray(c, float)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def clear():
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob)
    for kind in (bpy.data.meshes, bpy.data.materials, bpy.data.lights, bpy.data.cameras, bpy.data.worlds):
        for block in list(kind):
            kind.remove(block)
    for c in list(bpy.data.collections):
        bpy.data.collections.remove(c)


def material(look, glow=0.95):
    """look: SmoothPlastic, Plaster, Neon or Metal. The colour is the mesh's own times the object's."""
    m = bpy.data.materials.get(look)
    if m:
        return m
    m = bpy.data.materials.new(look)
    m.use_nodes = True
    n, link = m.node_tree.nodes, m.node_tree.links
    b = n["Principled BSDF"]
    col, ob, mul = n.new("ShaderNodeVertexColor"), n.new("ShaderNodeObjectInfo"), n.new("ShaderNodeMix")
    col.layer_name = "Col"
    mul.data_type, mul.blend_type = "RGBA", "MULTIPLY"
    mul.inputs[0].default_value = 1
    link.new(col.outputs[0], mul.inputs[6]); link.new(ob.outputs["Color"], mul.inputs[7])
    link.new(mul.outputs[2], b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = {"Metal": 0.35, "Plaster": 1.0, "Asphalt": 0.3, "Glass": 0.08, "Water": 0.12}.get(look, 0.55)
    b.inputs["Specular IOR Level"].default_value = 0.05 if look == "Plaster" else 0.35
    if look == "Neon":  # as in Roblox: its own colour in any light, and a little bloom
        link.remove(b.inputs["Base Color"].links[0])
        b.inputs["Base Color"].default_value = (0, 0, 0, 1)
        b.inputs["Specular IOR Level"].default_value = 0
        link.new(mul.outputs[2], b.inputs["Emission Color"])
        b.inputs["Emission Strength"].default_value = glow
    if HAZE:
        far, less, power, air, blend = n.new("ShaderNodeCameraData"), n.new("ShaderNodeMath"), n.new("ShaderNodeMath"), n.new("ShaderNodeEmission"), n.new("ShaderNodeMixShader")
        less.operation, power.operation = "MULTIPLY", "SMOOTH_MIN"
        less.inputs[1].default_value = 1 / 1700
        power.inputs[1].default_value, power.inputs[2].default_value = 0.72, 0.2
        air.inputs[0].default_value = (*lin(rgb("#e3bccb")), 1)
        link.new(far.outputs["View Distance"], less.inputs[0]); link.new(less.outputs[0], power.inputs[0]); link.new(power.outputs[0], blend.inputs[0])
        link.new(b.outputs[0], blend.inputs[1]); link.new(air.outputs[0], blend.inputs[2])
        link.new(blend.outputs[0], n["Material Output"].inputs[0])
    m.use_backface_culling = True  # Roblox does not draw the backs of faces either
    return m


def mesh(m):
    """Blender mesh of a kit.Mesh, with the same normals and colours as in the game"""
    me = bpy.data.meshes.get(m.name)
    if me:
        return me
    me = bpy.data.meshes.new(m.name)
    me.from_pydata(m.P.tolist(), [], m.T.tolist())
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    me.normals_split_custom_set_from_vertices(m.N.tolist())
    layer = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    layer.data.foreach_set("color", np.concatenate([lin(m.C), np.ones((len(m.C), 1))], 1).ravel())
    return me


def put(m, look="SmoothPlastic", colour="#ffffff", at=None, name=None, into=None, alpha=1):
    me = mesh(m)
    if not me.materials:
        me.materials.append(material(look))
    ob = bpy.data.objects.new(name or m.name, me)
    ob.color = (*lin(rgb(colour)), alpha)
    if at is not None:
        ob.matrix_world = at
    (into or bpy.context.scene.collection).objects.link(ob)
    return ob


def sun(direction, energy, colour, angle=2.0, shadow=True):
    d = bpy.data.lights.new("Sun", "SUN")
    d.energy, d.color, d.angle, d.use_shadow = energy, colour, math.radians(angle), shadow
    ob = bpy.data.objects.new("Sun", d)
    ob.rotation_euler = Vector(direction).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.collection.objects.link(ob)
    return ob


def world(top, horizon, strength=1.0, ground=None):
    w = bpy.data.worlds.new("World")
    bpy.context.scene.world = w
    w.use_nodes = True
    n, link = w.node_tree.nodes, w.node_tree.links
    bg = n["Background"]
    bg.inputs[1].default_value = strength
    geo, sep, ramp = n.new("ShaderNodeNewGeometry"), n.new("ShaderNodeSeparateXYZ"), n.new("ShaderNodeValToRGB")
    maths = n.new("ShaderNodeMath"); maths.operation = "MULTIPLY_ADD"; maths.inputs[1].default_value = -0.5; maths.inputs[2].default_value = 0.5
    link.new(geo.outputs["Incoming"], sep.inputs[0]); link.new(sep.outputs[2], maths.inputs[0]); link.new(maths.outputs[0], ramp.inputs[0]); link.new(ramp.outputs[0], bg.inputs[0])
    e = ramp.color_ramp.elements
    e[0].position, e[0].color = 0.40, (*lin(rgb(ground or horizon)), 1)
    e[1].position, e[1].color = 0.95, (*lin(rgb(top)), 1)
    mid = e.new(0.52); mid.color = (*lin(rgb(horizon)), 1)
    return w


def sky():
    """Late afternoon: a warm low sun, a blue-violet sky that fills the shadows"""
    world("#6f8fdc", "#f0c3b4", 0.78, "#a08cc4")
    sun((-0.72, -0.42, -0.55), 3.6, (1.0, 0.83, 0.62), 1.5)


def lamp(at, colour, energy):
    d = bpy.data.lights.new("Lamp", "POINT")
    d.energy, d.color, d.shadow_soft_size = energy, lin(rgb(colour)), 0.6
    ob = bpy.data.objects.new("Lamp", d)
    ob.location = at
    bpy.context.scene.collection.objects.link(ob)
    return ob


def fog(density, colour):
    """Fades every material into the air with distance: cheaper than a real volume"""
    for m in bpy.data.materials:
        n, link = m.node_tree.nodes, m.node_tree.links
        end = n["Material Output"].inputs[0]
        far, less, air, blend = n.new("ShaderNodeCameraData"), n.new("ShaderNodeMath"), n.new("ShaderNodeEmission"), n.new("ShaderNodeMixShader")
        less.operation, less.use_clamp = "MULTIPLY", True
        less.inputs[1].default_value = density
        air.inputs[0].default_value = (*lin(rgb(colour)) * 0.45, 1)
        link.new(far.outputs["View Distance"], less.inputs[0]); link.new(less.outputs[0], blend.inputs[0])
        link.new(end.links[0].from_socket, blend.inputs[1]); link.new(air.outputs[0], blend.inputs[2]); link.new(blend.outputs[0], end)


def camera(at, look, lens=50, ortho=None, far=6000):
    c = bpy.data.cameras.new("Camera")
    c.lens, c.clip_end, c.clip_start = lens, far, 0.05
    if ortho:
        c.type, c.ortho_scale = "ORTHO", ortho
    ob = bpy.data.objects.new("Camera", c)
    ob.location = at
    ob.rotation_euler = (Vector(look) - Vector(at)).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.collection.objects.link(ob)
    bpy.context.scene.camera = ob
    return ob


def shoot(path, width, height, samples=24, clear_film=False, quality=None):
    """Cycles on the processor: slower than EEVEE, but EEVEE hangs on some integrated graphics chips"""
    import addon_utils
    addon_utils.enable("cycles")
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    c = sc.cycles
    c.device, c.samples, c.use_denoising, c.use_adaptive_sampling = "CPU", samples, True, True
    c.max_bounces, c.diffuse_bounces, c.glossy_bounces, c.transparent_max_bounces = 3, 2, 1, 4
    c.caustics_reflective = c.caustics_refractive = False
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    sc.render.resolution_x, sc.render.resolution_y, sc.render.resolution_percentage = width, height, 100
    sc.render.film_transparent = clear_film
    s = sc.render.image_settings
    if path.endswith(".jpg"):
        s.file_format, s.quality = "JPEG", quality or 88
    else:
        s.file_format, s.color_mode, s.compression = "PNG", "RGBA" if clear_film else "RGB", 95
    sc.render.filepath = os.path.abspath(path)
    bpy.ops.render.render(write_still=True)
    return path


def save(path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(path), compress=True, copy=True)
