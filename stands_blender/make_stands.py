# Builds the floating land pieces and the spectator stands, then exports them as GLB.
#   blender --background --python stands_blender/make_stands.py
# Coordinates below are Godot-style: (x, y up, z). For stands, +z points away from the pitch.
import bpy, bmesh, math, os, random

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "models")
TOP = -0.04
STEP_D, STEP_R, ROWS = 1.05, 0.6, 3   # keep in sync with crowd.gd

COLORS = {
    "grass": (0.30, 0.55, 0.16), "lip": (0.36, 0.60, 0.17), "dirt": (0.46, 0.34, 0.22),
    "rock": (0.50, 0.55, 0.64), "rock2": (0.40, 0.45, 0.57), "rock3": (0.30, 0.34, 0.46),
    "stone": (0.80, 0.77, 0.83), "stone2": (0.60, 0.58, 0.72), "wood": (0.68, 0.45, 0.27),
    "cream": (1.0, 0.94, 0.86), "blue": (0.27, 0.48, 0.90), "orange": (0.96, 0.54, 0.22),
    "ink": (0.22, 0.15, 0.27),
}


def lin(c):
    return tuple(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in c)


def material(name):
    m = bpy.data.materials.get(name)
    if m is None:
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        bsdf = m.node_tree.nodes["Principled BSDF"]
        bsdf.inputs["Base Color"].default_value = (*lin(COLORS[name]), 1.0)
        bsdf.inputs["Roughness"].default_value = 0.95
    return m


class Builder:
    def __init__(self):
        self.bm = bmesh.new()
        self.mats = []

    def slot(self, name):
        if name not in self.mats:
            self.mats.append(name)
        return self.mats.index(name)

    def solid(self, points, faces):
        """One closed solid. faces = list of (vertex indices, colour name)."""
        vs = [self.bm.verts.new((x, -z, y)) for x, y, z in points]
        made = []
        for idx, col in faces:
            f = self.bm.faces.new([vs[i] for i in idx])
            f.material_index = self.slot(col)
            made.append(f)
        bmesh.ops.recalc_face_normals(self.bm, faces=made)

    def box(self, x0, x1, y0, y1, z0, z1, col):
        p = [(x, y, z) for x in (x0, x1) for y in (y0, y1) for z in (z0, z1)]
        f = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
        self.solid(p, [(q, col) for q in f])

    def cone(self, x, y, z, radius, height, sides, col, rng):
        """height > 0 points up, height < 0 hangs down."""
        pts = []
        for i in range(sides):
            a = math.tau * i / sides
            r = radius * rng.uniform(0.75, 1.15)
            pts.append((x + math.cos(a) * r, y, z + math.sin(a) * r))
        pts.append((x + rng.uniform(-0.2, 0.2) * radius, y + height, z + rng.uniform(-0.2, 0.2) * radius))
        faces = [((i, (i + 1) % sides, sides), col) for i in range(sides)]
        faces.append((tuple(range(sides)), col))
        self.solid(pts, faces)

    def finish(self, name):
        me = bpy.data.meshes.new(name)
        self.bm.to_mesh(me)
        self.bm.free()
        for m in self.mats:
            me.materials.append(material(m))
        ob = bpy.data.objects.new(name, me)
        bpy.context.collection.objects.link(ob)
        return ob


def outline(x0, x1, z0, z1, radius, step=2.6):
    """Rounded rectangle with evenly spaced points, so the sides stay faceted."""
    pts = []
    corners = [(x1 - radius, z1 - radius, 0), (x0 + radius, z1 - radius, 1),
               (x0 + radius, z0 + radius, 2), (x1 - radius, z0 + radius, 3)]
    for n, (cx, cz, q) in enumerate(corners):
        for i in range(4):
            a = (q + i / 3.0) * math.pi / 2.0
            pts.append((cx + math.cos(a) * radius, cz + math.sin(a) * radius))
        nx, nz, nq = corners[(n + 1) % 4]
        a = nq * math.pi / 2.0
        sx, sz = pts[-1]
        ex, ez = nx + math.cos(a) * radius, nz + math.sin(a) * radius
        parts = max(1, int(math.hypot(ex - sx, ez - sz) / step))
        for i in range(1, parts):
            pts.append((sx + (ex - sx) * i / parts, sz + (ez - sz) * i / parts))
    return pts


def land(b, x0, x1, z0, z1, radius, depth, seed):
    """A chunk of earth: grass top, grass lip, dirt band and a jagged rock underside."""
    rng = random.Random(seed)
    top = outline(x0, x1, z0, z1, radius)
    n = len(top)
    cx, cz = (x0 + x1) / 2.0, (z0 + z1) / 2.0
    # (shrink in metres as a share of the half size, drop, wobble, colour of the band above)
    rings = [(1.0, 0.0, 0.0, None), (1.0, 0.28, 0.02, "lip"), (0.965, 0.9, 0.03, "dirt"),
             (0.80, depth * 0.34, 0.09, "rock"), (0.54, depth * 0.62, 0.15, "rock2"),
             (0.27, depth * 0.84, 0.2, "rock3")]
    pts, faces = [], []
    for r, (scale, drop, wobble, col) in enumerate(rings):
        for px, pz in top:
            w = 1.0 + rng.uniform(-wobble, wobble)
            y = TOP - drop
            if r >= 3:
                y += rng.uniform(-0.09, 0.09) * depth
            pts.append((cx + (px - cx) * scale * w, y, cz + (pz - cz) * scale * w))
        if r:
            for i in range(n):
                j = (i + 1) % n
                a, b2, c, d = (r - 1) * n + i, (r - 1) * n + j, r * n + i, r * n + j
                faces.append(((a, b2, c), col))
                faces.append(((b2, d, c), col))
    faces.append((tuple(range(n)), "grass"))
    tip = len(pts)
    pts.append((cx + rng.uniform(-1, 1), TOP - depth, cz + rng.uniform(-1, 1)))
    last = (len(rings) - 1) * n
    faces += [((last + i, last + (i + 1) % n, tip), "rock3") for i in range(n)]
    b.solid(pts, faces)
    # hanging rocks give long pieces more than one point
    hx, hz = (x1 - x0) / 2.0, (z1 - z0) / 2.0
    long_x = hx > hz
    for k in (-0.55, -0.2, 0.25, 0.6):
        px = cx + (k * hx if long_x else rng.uniform(-0.15, 0.15) * hx)
        pz = cz + (rng.uniform(-0.15, 0.15) * hz if long_x else k * hz)
        b.cone(px, TOP - depth * 0.38, pz, min(hx, hz) * rng.uniform(0.35, 0.55),
               -depth * rng.uniform(0.45, 0.8), 6, rng.choice(["rock2", "rock3"]), rng)


def stand(name, length, team, seed):
    rng = random.Random(seed)
    b = Builder()
    h = length / 2.0
    depth_z = ROWS * STEP_D
    land(b, -h - 0.9, h + 0.9, -0.7, depth_z + 0.9, 1.1, 6.0, seed)
    for k in range(ROWS):
        z, y1 = k * STEP_D, TOP + (k + 1) * STEP_R
        b.box(-h, h, TOP + k * STEP_R, y1, z, depth_z, "stone" if k % 2 == 0 else "stone2")
        b.box(-h, h, y1 - 0.06, y1 + 0.015, z - 0.07, z + 0.2, "wood")   # front plank of the step
    # team banner along the front, split by cream dividers
    panels = int(length / 2.2)
    w = length / panels
    for i in range(panels):
        x = -h + i * w
        b.box(x + 0.09, x + w - 0.09, TOP + 0.08, TOP + 0.47, -0.04, 0.01, team)
        b.box(x - 0.07, x + 0.07, TOP, TOP + 0.56, -0.08, 0.02, "cream")
    # back wall with a team-coloured cap
    back_top = TOP + ROWS * STEP_R + 0.7
    b.box(-h, h, TOP, back_top, depth_z, depth_z + 0.22, "stone2")
    b.box(-h - 0.05, h + 0.05, back_top, back_top + 0.16, depth_z - 0.05, depth_z + 0.27, team)
    # stepped end walls
    for side in (-1, 1):
        x0, x1 = sorted((side * h, side * (h + 0.22)))
        for k in range(ROWS):
            z, y1 = k * STEP_D, TOP + (k + 1) * STEP_R + 0.45
            b.box(x0, x1, TOP, y1, z, z + STEP_D, "stone2")
            b.box(x0 - 0.03, x1 + 0.03, y1, y1 + 0.1, z - 0.03, z + STEP_D, "cream")
    # flag poles behind the back wall
    flags = max(3, int(length / 7.0) + 1)
    for i in range(flags):
        x = -h + 0.6 + i * (length - 1.2) / (flags - 1)
        z = depth_z + 0.42
        b.box(x - 0.05, x + 0.05, TOP, 4.3, z - 0.05, z + 0.05, "ink")
        col = team if i % 2 == 0 else "cream"
        tri = [(x + 0.05, 4.25, z), (x + 0.05, 3.45, z), (x + 1.15, 3.85, z)]
        pts = [(px, py, pz + d) for d in (-0.02, 0.02) for px, py, pz in tri]
        sides = [(0, 1, 2), (3, 5, 4), (0, 3, 4, 1), (1, 4, 5, 2), (2, 5, 3, 0)]
        b.solid(pts, [(s, col) for s in sides])
    # small rocks on the grass at the ends and behind
    for side in (-1, 1):
        for _ in range(3):
            b.cone(side * (h + rng.uniform(0.45, 0.7)), TOP, rng.uniform(0.2, depth_z),
                   rng.uniform(0.15, 0.3), rng.uniform(0.2, 0.4), 5, "rock", rng)
    return b.finish(name)


def pitch_land():
    b = Builder()
    land(b, -22.5, 22.5, -39.0, 39.0, 1.4, 30.0, 7)
    return b.finish("pitch_land")


def tunnel_land():
    # the players' tunnel sticks out of the +X side and needs ground under it
    b = Builder()
    land(b, 22.3, 31.0, -3.7, 3.7, 0.8, 7.0, 11)
    return b.finish("tunnel_land")


bpy.ops.wm.read_factory_settings(use_empty=True)
os.makedirs(OUT, exist_ok=True)
objects = [pitch_land(), tunnel_land(),
           stand("stand_side_blue", 18.0, "blue", 21), stand("stand_side_orange", 18.0, "orange", 22),
           stand("stand_end_blue", 22.0, "blue", 23),
           stand("stand_corner_blue", 12.0, "blue", 25), stand("stand_end_orange", 22.0, "orange", 24),
           stand("stand_corner_orange", 12.0, "orange", 26)]
for ob in objects:
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, ob.name + ".glb"), export_format="GLB",
                              use_selection=True, export_yup=True)
    print("EXPORTED", ob.name, len(ob.data.polygons), "faces")
for i, ob in enumerate(objects):   # spread them out in the .blend so each is easy to edit
    ob.location.x = i * 60.0
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "stands.blend"))
