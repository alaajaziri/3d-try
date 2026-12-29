import bpy, bmesh, math, os
from mathutils import Vector

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "models", "bird.glb")
bpy.ops.wm.read_factory_settings(use_empty=True)

def mat(name, col):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*col, 1)
    b.inputs["Roughness"].default_value = 0.9
    b.inputs["Emission Color"].default_value = (*col, 1)
    b.inputs["Emission Strength"].default_value = 0.12   # stays readable against the sky
    m.use_backface_culling = False
    return m

cream = mat("cream", (0.95, 0.82, 0.68))
plum = mat("plum", (0.23, 0.10, 0.22))
coral = mat("coral", (0.95, 0.25, 0.06))
peach = mat("peach", (0.95, 0.42, 0.22))

def link(name, mesh, loc=(0, 0, 0)):
    o = bpy.data.objects.new(name, mesh)
    o.location = loc
    bpy.context.collection.objects.link(o)
    return o

def blob(name, scale, loc, m):
    # faceted low-poly ball, flat shaded like the islands and clouds
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=1, radius=1.0)
    bmesh.ops.scale(bm, vec=scale, verts=bm.verts)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(m)
    return link(name, mesh, loc)

def poly(name, verts, faces, mats, indices, loc=(0, 0, 0)):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    for m in mats:
        mesh.materials.append(m)
    for p, i in zip(mesh.polygons, indices):
        p.material_index = i
    return link(name, mesh, loc)

# the bird faces +Y here, which is -Z (forward) in Godot
body = [blob("Body", (0.17, 0.38, 0.15), (0, 0, 0), cream),
        blob("Head", (0.12, 0.13, 0.12), (0, 0.38, 0.08), cream)]
for side in (-1, 1):
    body.append(blob("Eye", (0.025, 0.025, 0.025), (side * 0.095, 0.44, 0.11), plum))
body.append(poly("Beak", [(-0.05, 0.48, 0.09), (0.05, 0.48, 0.09), (0, 0.48, 0.03), (0, 0.66, 0.05)],
                 [(0, 1, 3), (1, 2, 3), (2, 0, 3)], [coral], [0, 0, 0]))
body.append(poly("Tail", [(0, -0.28, 0.02), (-0.2, -0.66, 0.05), (0, -0.56, 0.05), (0.2, -0.66, 0.05)],
                 [(0, 1, 2), (0, 2, 3)], [peach], [0, 0]))
bpy.ops.object.select_all(action="DESELECT")
for o in body:
    o.select_set(True)
bpy.context.view_layer.objects.active = body[0]
bpy.ops.object.join()
body[0].name = "Body"

# wings are separate objects with their origin at the shoulder, so the game can flap them
for name, s in (("WingL", -1), ("WingR", 1)):
    v = [(0, 0.17, 0), (0, -0.16, 0), (s * 0.45, 0.14, 0.03), (s * 0.43, -0.17, 0.02),
         (s * 0.92, -0.08, 0.02), (s * 0.66, -0.22, 0.01)]
    poly(name, v, [(0, 2, 3, 1), (2, 4, 5, 3)], [cream, peach], [0, 1], (s * 0.11, 0.02, 0.04))

bpy.ops.export_scene.gltf(filepath=OUT)
print("DONE")
