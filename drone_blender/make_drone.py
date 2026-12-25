# Builds the floodlight drone and exports models/drone.glb.
#   blender --background --python drone_blender/make_drone.py
# Blender axes: Z is up. The lamp hangs underneath. Rotors are separate so the game can spin them.
import bpy, math, os
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))


def mat(name, color, rough=0.5, metal=0.0, glow=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if glow:
        b.inputs["Emission Color"].default_value = (*color, 1)
        b.inputs["Emission Strength"].default_value = glow
    return m


def done(name, m, scale=None, bevel=0.0):
    ob = bpy.context.object
    ob.name = name
    if scale:
        ob.scale = scale
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel:
        mod = ob.modifiers.new("bevel", "BEVEL")
        mod.width, mod.segments = bevel, 1
        bpy.ops.object.modifier_apply(modifier=mod.name)
    ob.data.materials.append(m)
    return ob


def cyl(name, loc, r, depth, m, verts=12):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=depth, location=loc)
    return done(name, m)


def box(name, loc, size, m, rz=0.0, bevel=0.0):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=(0, 0, rz))
    return done(name, m, size, bevel)


def join(name, parts):
    bpy.ops.object.select_all(action="DESELECT")
    for p in parts:
        p.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    parts[0].name = name
    return parts[0]


bpy.ops.wm.read_factory_settings(use_empty=True)
shell = mat("shell", (0.85, 0.80, 0.90), 0.45)
dark = mat("dark", (0.03, 0.02, 0.05), 0.4, 0.5)
accent = mat("accent", (0.90, 0.26, 0.05), 0.5)
lamp = mat("lamp", (1.0, 0.86, 0.62), 0.3, 0.0, 6.0)
led = mat("led", (0.1, 0.55, 1.0), 0.3, 0.0, 5.0)

body = [box("body", (0, 0, 0), (0.95, 0.95, 0.34), shell, 0, 0.14),
        box("top", (0, 0, 0.21), (0.55, 0.55, 0.14), accent, 0, 0.06),
        cyl("yoke", (0, 0, -0.24), 0.14, 0.16, dark),
        cyl("housing", (0, 0, -0.42), 0.42, 0.24, dark, 16),
        cyl("lens", (0, 0, -0.55), 0.34, 0.05, lamp, 16)]
for i in range(4):
    a = math.pi / 4 + i * math.pi / 2
    hub = Vector((math.cos(a), math.sin(a), 0)) * 1.15
    body.append(box("arm", hub * 0.65, (0.85, 0.13, 0.09), dark, a))
    body.append(cyl("motor", hub + Vector((0, 0, 0.04)), 0.13, 0.24, shell))
    body.append(box("tip", hub + Vector((0, 0, -0.12)), (0.09, 0.09, 0.05), led, a))
    bpy.ops.mesh.primitive_torus_add(major_radius=0.56, minor_radius=0.04, major_segments=20,
                                     minor_segments=6, location=hub + Vector((0, 0, 0.14)))
    body.append(done("guard", accent))
    blade = [box("blade", hub + Vector((0, 0, 0.19)), (1.0, 0.11, 0.015), dark),
             cyl("cap", hub + Vector((0, 0, 0.2)), 0.07, 0.07, shell, 8)]
    join("rotor_%d" % i, blade)
    bpy.context.scene.cursor.location = hub + Vector((0, 0, 0.19))
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
for side in (-0.34, 0.34):   # landing skids
    body.append(box("skid", (0, side, -0.6), (0.9, 0.07, 0.07), dark))
    for x in (-0.28, 0.28):
        body.append(box("leg", (x, side, -0.38), (0.06, 0.06, 0.42), dark))
join("drone_body", body)

bpy.ops.export_scene.gltf(filepath=os.path.join(HERE, "..", "models", "drone.glb"),
                          export_format="GLB", export_yup=True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "drone.blend"))
print("EXPORTED drone")
