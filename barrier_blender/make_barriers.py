import bpy, math, os

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "models")

def mat(name, col, rough=0.5, metal=0.0, glow=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*col, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if glow:
        b.inputs["Emission Color"].default_value = (*col, 1)
        b.inputs["Emission Strength"].default_value = glow
    return m

def done(m):
    o = bpy.context.object
    o.data.materials.clear()
    o.data.materials.append(m)
    return o

def box(size, pos, m):
    bpy.ops.mesh.primitive_cube_add(size=1, location=pos)
    bpy.context.object.scale = size
    return done(m)

def ball(r, pos, m):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=r, location=pos, segments=12, ring_count=8)
    return done(m)

def ring(r, thick, pos, m):
    bpy.ops.mesh.primitive_torus_add(major_radius=r, minor_radius=thick, major_segments=20,
                                     minor_segments=6, location=pos, rotation=(math.pi / 2, 0, 0))
    return done(m)

def export(name):
    bpy.ops.object.select_all(action="SELECT")
    bpy.context.view_layer.objects.active = bpy.context.selected_objects[0]
    bpy.ops.object.join()
    bpy.context.object.name = name
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, name + ".glb"), use_selection=True)

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)

# Wrought iron railing, 3 m between post centres, about 1.85 m tall
reset()
iron = mat("iron", (0.025, 0.028, 0.035), 0.45, 0.8)
brass = mat("brass", (0.75, 0.48, 0.12), 0.3, 0.9, 0.15)
for x in (-1.5, 1.5):
    box((0.14, 0.14, 1.66), (x, 0, 0.83), iron)
    box((0.22, 0.22, 0.1), (x, 0, 0.05), iron)
    box((0.19, 0.19, 0.06), (x, 0, 1.68), brass)
    ball(0.085, (x, 0, 1.78), brass)
for z in (0.14, 1.22, 1.52):
    box((2.9, 0.055, 0.05), (0, 0, z), iron)
for i in range(13):
    box((0.035, 0.035, 1.08), (-1.26 + i * 0.21, 0, 0.68), iron)
for i in range(7):
    x = -1.29 + i * 0.43
    ring(0.142, 0.019, (x, 0, 1.37), iron)
    ball(0.036, (x, 0, 1.37), brass)
export("barrier_iron")

# Corner flags
for team, col in (("blue", (0.03, 0.22, 0.85)), ("orange", (0.9, 0.22, 0.02))):
    reset()
    pole = mat("pole", (0.9, 0.9, 0.92), 0.3, 0.4)
    flag = mat("flag_" + team, col, 0.7, 0.0, 0.5)
    base = mat("base", (0.02, 0.02, 0.06), 0.5)
    for r, depth, z, m in ((0.025, 1.5, 0.75, pole), (0.11, 0.05, 0.025, base)):
        bpy.ops.mesh.primitive_cylinder_add(vertices=12, radius=r, depth=depth, location=(0, 0, z))
        done(m)
    mesh = bpy.data.meshes.new("cloth")
    pts = [(0.02 + i * 0.1, math.sin(i * 1.5) * 0.035, z) for i in range(5) for z in (1.48 - i * 0.03, 1.16 + i * 0.03)]
    mesh.from_pydata(pts, [], [(i * 2, i * 2 + 1, i * 2 + 3, i * 2 + 2) for i in range(4)])
    cloth = bpy.data.objects.new("cloth", mesh)
    bpy.context.collection.objects.link(cloth)
    mesh.materials.append(flag)
    flag.use_backface_culling = False
    export("corner_flag_" + team)

print("DONE")
