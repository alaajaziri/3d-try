import bpy, math, os, itertools
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(os.path.dirname(HERE), "models", "ball.glb")
R = 0.32  # same as RADIUS in soccer_ball.gd
bpy.ops.wm.read_factory_settings(use_empty=True)

def lin(c):  # sRGB -> linear
    return tuple((x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4) for x in c)

def mat(name, srgb, glow=0.10):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    col = (*lin(srgb), 1)
    b.inputs["Base Color"].default_value = col
    b.inputs["Roughness"].default_value = 0.65
    b.inputs["Emission Color"].default_value = col
    b.inputs["Emission Strength"].default_value = glow  # stays readable far away and at night
    return m

cream = mat("cream", (1.0, 0.95, 0.86))
plum = mat("plum", (0.30, 0.17, 0.34))
coral = mat("coral", (1.0, 0.47, 0.30), 0.22)
seam = mat("seam", (0.55, 0.36, 0.50))
MATS = [cream, plum, coral, seam]

# truncated icosahedron: the classic 12 pentagons + 20 hexagons
p = (1 + 5 ** 0.5) / 2
ico = []
for a, b in itertools.product((-1, 1), (-p, p)):
    ico += [Vector((0, a, b)), Vector((a, b, 0)), Vector((b, 0, a))]
edge = min((ico[0] - v).length for v in ico[1:])
near = {i: [j for j in range(12) if abs((ico[i] - ico[j]).length - edge) < 1e-4] for i in range(12)}
cut = lambda i, j: ico[i].lerp(ico[j], 1 / 3)

def ordered(points):
    c = sum(points, Vector()) / len(points)
    n = c.normalized()
    u = (points[0] - c).normalized()
    w = n.cross(u)
    return sorted(points, key=lambda q: math.atan2((q - c).dot(w), (q - c).dot(u)))

panels = [(True, ordered([cut(i, j) for j in near[i]])) for i in range(12)]
for i, j, k in itertools.combinations(range(12), 3):
    if j in near[i] and k in near[i] and k in near[j]:
        panels.append((False, ordered([cut(i, j), cut(j, i), cut(j, k), cut(k, j), cut(k, i), cut(i, k)])))

verts, faces, indices = [], [], []
def ring(points):
    start = len(verts)
    verts.extend(points)
    return list(range(start, len(verts)))

def bridge(a, b, m):
    for i in range(len(a)):
        j = (i + 1) % len(a)
        faces.append((a[i], a[j], b[j], b[i])); indices.append(m)

for pent, pts in panels:
    c = sum(pts, Vector()) / len(pts)
    loop = []
    for i, q in enumerate(pts):  # corner + edge midpoint, so the edges curve with the ball
        loop += [q, q.lerp(pts[(i + 1) % len(pts)], 0.5)]
    def at(shrink, radius):
        return ring([c.lerp(q, shrink).normalized() * R * radius for q in loop])
    groove = at(1.00, 0.955)  # bottom of the stitched seam
    lip = at(0.93, 0.988)     # rounded shoulder of the panel
    top = at(0.80, 1.000)
    mid = at(0.42, 1.000)
    bridge(groove, lip, 3)
    bridge(lip, top, 2 if pent else 0)  # coral trim around the dark panels
    bridge(top, mid, 1 if pent else 0)
    centre = len(verts)
    verts.append(c.normalized() * R)
    for i in range(len(mid)):
        faces.append((mid[i], mid[(i + 1) % len(mid)], centre)); indices.append(1 if pent else 0)

mesh = bpy.data.meshes.new("Ball")
mesh.from_pydata(verts, [], faces)
for m in MATS:
    mesh.materials.append(m)
for poly, i in zip(mesh.polygons, indices):
    poly.material_index = i
    poly.use_smooth = False  # faceted, like the islands, clouds and birds
mesh.validate()
mesh.update()
ball = bpy.data.objects.new("Ball", mesh)
bpy.context.collection.objects.link(ball)
os.makedirs(os.path.dirname(OUT), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=OUT)

# preview render
sc = bpy.context.scene
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
sc.collection.objects.link(cam)
cam.location = (0.75, -1.15, 0.55)
cam.rotation_euler = (-cam.location).to_track_quat("-Z", "Y").to_euler()
cam.data.lens = 70
sc.camera = cam
sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
sun.data.energy = 2.2
sun.rotation_euler = (math.radians(40), math.radians(25), 0)
sc.collection.objects.link(sun)
sc.world = bpy.data.worlds.new("w")
sc.world.use_nodes = True
bg = sc.world.node_tree.nodes["Background"]
bg.inputs["Color"].default_value = (*lin((0.93, 0.74, 0.80)), 1)
bg.inputs["Strength"].default_value = 0.55
sc.view_settings.view_transform = "Standard"
sc.render.resolution_x = sc.render.resolution_y = 700
sc.render.filepath = os.path.join(HERE, "preview.png")
bpy.ops.render.render(write_still=True)
print("DONE", len(faces), "faces")
