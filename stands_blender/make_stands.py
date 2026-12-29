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
    "shade": (0.25, 0.30, 0.14), "soil": (0.50, 0.30, 0.24), "clay": (0.80, 0.47, 0.36),
    "sand": (0.91, 0.66, 0.48), "ledge": (0.97, 0.79, 0.62), "mauve": (0.62, 0.42, 0.58),
    "ledge2": (0.76, 0.56, 0.70), "plum": (0.43, 0.28, 0.48), "deep": (0.28, 0.19, 0.37),
    "leaf": (0.33, 0.62, 0.22), "leaf2": (0.22, 0.46, 0.20), "blossom": (1.0, 0.64, 0.68),
    "blossom2": (0.96, 0.49, 0.58), "amber": (1.0, 0.70, 0.30), "amber2": (0.94, 0.52, 0.24),
    "crystal": (0.45, 0.95, 0.92), "crystal2": (1.0, 0.55, 0.45),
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
        glow = 0.9 if name.startswith("crystal") else 0.07   # a little, so shaded rock keeps its colour
        bsdf.inputs["Emission Color"].default_value = (*lin(COLORS[name]), 1.0)
        bsdf.inputs["Emission Strength"].default_value = glow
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


def rock(b, x, y, z, r, col, rng, squash=0.8):
    """A faceted boulder."""
    t = (1 + 5 ** 0.5) / 2
    base = [(-1, t, 0), (1, t, 0), (-1, -t, 0), (1, -t, 0), (0, -1, t), (0, 1, t),
            (0, -1, -t), (0, 1, -t), (t, 0, -1), (t, 0, 1), (-t, 0, -1), (-t, 0, 1)]
    tris = [(0,11,5),(0,5,1),(0,1,7),(0,7,10),(0,10,11),(1,5,9),(5,11,4),(11,10,2),(10,7,6),(7,1,8),
            (3,9,4),(3,4,2),(3,2,6),(3,6,8),(3,8,9),(4,9,5),(2,4,11),(6,2,10),(8,6,7),(9,8,1)]
    pts = []
    for px, py, pz in base:
        k = r / 1.9 * rng.uniform(0.7, 1.25)
        pts.append((x + px * k, y + py * k * squash, z + pz * k))
    b.solid(pts, [(f, col) for f in tris])


def bush(b, x, z, r, rng, col="leaf"):
    rock(b, x, TOP + r * 0.6, z, r, col, rng, 0.85)
    rock(b, x + r * 0.7, TOP + r * 0.4, z + rng.uniform(-0.3, 0.3) * r, r * 0.65, "leaf2", rng)
    rock(b, x - r * 0.65, TOP + r * 0.35, z + rng.uniform(-0.3, 0.3) * r, r * 0.55, "lip", rng)


def tree(b, x, z, height, rng, col="blossom"):
    w = height * 0.055
    b.box(x - w, x + w, TOP, TOP + height * 0.62, z - w, z + w, "wood")
    r = height * 0.27
    rock(b, x, TOP + height * 0.74, z, r, col, rng, 0.9)
    rock(b, x + r * 0.75, TOP + height * 0.62, z + r * 0.2, r * 0.68, col + "2", rng)
    rock(b, x - r * 0.7, TOP + height * 0.66, z - r * 0.25, r * 0.6, col + "2", rng)


def vine(b, x, y, z, length, rng):
    """A hanging creeper: thin stem with a few leaves."""
    w = 0.045
    b.box(x - w, x + w, y - length, y, z - w, z + w, "leaf2")
    for i in range(int(length / 0.45) + 1):
        rock(b, x + rng.uniform(-0.14, 0.14), y - 0.35 - i * 0.45, z + rng.uniform(-0.14, 0.14),
             rng.uniform(0.12, 0.2), rng.choice(["leaf", "lip"]), rng, 0.6)


def spike(b, x, y, z, radius, length, sides, col, rng):
    """A two-stage stalactite hanging from y."""
    pts = []
    lean_x, lean_z = rng.uniform(-0.25, 0.25) * radius, rng.uniform(-0.25, 0.25) * radius
    for scale, drop in ((1.0, 0.0), (0.62, 0.45)):
        for i in range(sides):
            a = math.tau * i / sides + drop
            r = radius * scale * rng.uniform(0.75, 1.2)
            pts.append((x + lean_x * drop + math.cos(a) * r, y - length * drop, z + lean_z * drop + math.sin(a) * r))
    pts.append((x + lean_x, y - length, z + lean_z))
    faces = [(tuple(range(sides)), col)]
    for i in range(sides):
        j = (i + 1) % sides
        faces.append(((i, j, sides + j, sides + i), col))
        faces.append(((sides + i, sides + j, sides * 2), col))
    b.solid(pts, faces)


def land(b, x0, x1, z0, z1, radius, depth, seed, trim=True):
    """A floating island: flat grass top, drooping turf, ledges of layered rock, spikes,
    creepers, crystals and a few loose boulders. Nothing rises above the top."""
    rng = random.Random(seed)
    cx, cz = (x0 + x1) / 2.0, (z0 + z1) / 2.0
    hx, hz = (x1 - x0) / 2.0, (z1 - z0) / 2.0
    small = min(hx, hz)
    top = outline(x0, x1, z0, z1, radius, max(0.9, min(2.4, (hx + hz) / 14.0)))
    n = len(top)
    ridge = [rng.uniform(0.86, 1.14) for _ in range(n)]   # same all the way down, so ridges form

    def ring(scale, drop, wobble, push=0.0, rough=0.0):
        out = []
        for i, (px, pz) in enumerate(top):
            dx, dz = px - cx, pz - cz
            d = math.hypot(dx, dz) or 1.0
            k = scale * (1.0 + (ridge[i] - 1.0) * min(1.0, wobble * 8.0)) * (1.0 + rng.uniform(-wobble, wobble) * 0.5)
            out.append((cx + dx * k + dx / d * push, TOP - drop - rng.uniform(0.0, rough), cz + dz * k + dz / d * push))
        return out

    rings = [ring(1.0, 0.0, 0.0)]
    cols = []
    def add(col, points):
        rings.append(points)
        cols.append(col)

    add("grass", ring(1.0, 0.14, 0.0, push=0.22))
    drips = ring(1.0, 0.42, 0.0, push=0.16)
    for i in range(n):   # turf hangs down in uneven tongues
        if i % 2 == 0:
            drips[i] = (drips[i][0], drips[i][1] - rng.uniform(0.15, min(0.9, depth * 0.11)), drips[i][2])
    add("lip", drips)
    add("shade", ring(0.985, 0.5, 0.01, push=-0.15))
    add("soil", ring(0.97, min(1.5, depth * 0.17), 0.04, rough=0.2))
    layers = [("clay", "ledge", 0.93, 0.27), ("sand", "ledge", 0.80, 0.42),
              ("mauve", "ledge2", 0.66, 0.59), ("plum", "ledge2", 0.47, 0.74)]
    at = 0.97
    for col, ledge, scale, drop in layers:
        d = depth * drop
        add(col, ring((at + scale) / 2.0 + 0.03, d, 0.07, rough=depth * 0.025))   # wall
        add(ledge, ring(scale - 0.06, d + depth * 0.012, 0.07, rough=depth * 0.012))   # step in
        at = scale - 0.06
    add("deep", ring(0.22, depth * 0.87, 0.18, rough=depth * 0.04))

    pts = [p for r in rings for p in r]
    faces = [(tuple(range(n)), "grass")]
    for r in range(1, len(rings)):
        col = cols[r - 1]
        for i in range(n):
            j = (i + 1) % n
            a, b2, c, d = (r - 1) * n + i, (r - 1) * n + j, r * n + i, r * n + j
            faces += [((a, b2, d), col), ((a, d, c), col)] if (i + r) % 2 else [((a, b2, c), col), ((b2, d, c), col)]
    tip = len(pts)
    pts.append((cx + rng.uniform(-1, 1), TOP - depth, cz + rng.uniform(-1, 1)))
    last = (len(rings) - 1) * n
    faces += [((last + i, last + (i + 1) % n, tip), "deep") for i in range(n)]
    b.solid(pts, faces)

    def spot(share):
        a, r = rng.uniform(0, math.tau), math.sqrt(rng.uniform(0.02, 1.0)) * share
        return cx + math.cos(a) * r * hx, cz + math.sin(a) * r * hz

    # stalactites, biggest in the middle
    for _ in range(int(7 + (hx + hz) / 5.0)):
        px, pz = spot(0.62)
        inward = 1.0 - math.hypot((px - cx) / hx, (pz - cz) / hz)
        spike(b, px, TOP - depth * (0.22 + 0.42 * inward), pz, small * rng.uniform(0.12, 0.3),
              depth * rng.uniform(0.28, 0.5), 6, rng.choice(["mauve", "plum", "plum", "deep"]), rng)
    # crystals glowing under the rock
    for _ in range(int(3 + (hx + hz) / 16.0)):
        px, pz = spot(0.7)
        col = rng.choice(["crystal", "crystal2"])
        y = TOP - depth * rng.uniform(0.5, 0.68)
        size = min(1.3, small * 0.13)
        for dx, s in ((0.0, 1.0), (size * 1.1, 0.6), (-size, 0.5)):
            spike(b, px + dx, y, pz + dx * 0.4, size * s * 0.6, depth * 0.2 * s + 0.6, 5, col, rng)
    # creepers over the edge
    if trim:
        for i in range(n):
            if rng.random() < (0.22 if n > 60 else 0.3):
                px, _, pz = rings[1][i]
                vine(b, px, TOP - 0.35, pz, rng.uniform(0.5, min(2.6, depth * 0.3)), rng)
    # loose boulders drifting beside and below
    for _ in range(int(4 + (hx + hz) / 12.0)):
        a = rng.uniform(0, math.tau)
        px, pz = cx + math.cos(a) * hx * 0.98, cz + math.sin(a) * hz * 0.98
        rock(b, px, TOP - depth * rng.uniform(0.45, 0.85), pz, rng.uniform(0.25, min(1.5, small * 0.22)),
             rng.choice(["sand", "mauve", "clay"]), rng)


def stand(name, length, team, seed):
    rng = random.Random(seed)
    b = Builder()
    h = length / 2.0
    depth_z = ROWS * STEP_D
    land(b, -h - 0.9, h + 0.9, -0.7, depth_z + 2.4, 1.1, 7.5, seed)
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
    # blossom and autumn trees behind the back wall
    crown = "blossom" if team == "blue" else "amber"
    count = max(2, int(length / 5.0))
    for i in range(count):
        x = -h + 0.8 + i * (length - 1.6) / (count - 1) + rng.uniform(-0.6, 0.6)
        tree(b, x, depth_z + 1.55, rng.uniform(3.3, 4.4), rng, crown)
        bush(b, x + rng.uniform(1.2, 2.0) * (1 if x < 0 else -1), depth_z + 1.4, rng.uniform(0.3, 0.45), rng)
    for side in (-1, 1):
        bush(b, side * (h + 0.55), 0.1, 0.3, rng)
        for _ in range(2):
            rock(b, side * (h + rng.uniform(0.4, 0.65)), TOP + 0.12, rng.uniform(0.8, depth_z),
                 rng.uniform(0.18, 0.3), "ledge2", rng)
    return b.finish(name)


def pitch_land():
    b = Builder()
    land(b, -22.5, 22.5, -39.0, 39.0, 1.4, 30.0, 7)
    return b.finish("pitch_land")


def tunnel_land():
    # the players' tunnel sticks out of the +X side and needs ground under it
    b = Builder()
    land(b, 22.3, 31.0, -3.7, 3.7, 0.8, 7.0, 11, trim=False)
    return b.finish("tunnel_land")


def islet(name, seed):
    """Small drifting island; the game scales it to the sizes in ISLETS (main.gd)."""
    rng = random.Random(seed)
    b = Builder()
    land(b, -5.0, 5.0, -4.5, 4.5, 3.0, 8.0, seed)
    crown = ["blossom", "amber", "blossom"][seed % 3]
    for i in range(1 + seed % 3):
        tree(b, -2.2 + i * 2.1 + rng.uniform(-0.4, 0.4), rng.uniform(-1.8, 1.8), rng.uniform(2.8, 4.6), rng, crown)
    for _ in range(5):
        bush(b, rng.uniform(-3.4, 3.4), rng.uniform(-3.0, 3.0), rng.uniform(0.3, 0.6), rng)
    for _ in range(4):
        rock(b, rng.uniform(-3.5, 3.5), TOP + 0.2, rng.uniform(-3.0, 3.0), rng.uniform(0.25, 0.6), "ledge2", rng)
    return b.finish(name)


bpy.ops.wm.read_factory_settings(use_empty=True)
os.makedirs(OUT, exist_ok=True)
objects = [pitch_land(), tunnel_land(),
           stand("stand_side_blue", 18.0, "blue", 21), stand("stand_side_orange", 18.0, "orange", 22),
           stand("stand_end_blue", 22.0, "blue", 23),
           stand("stand_corner_blue", 12.0, "blue", 25), stand("stand_end_orange", 22.0, "orange", 24),
           stand("stand_corner_orange", 12.0, "orange", 26),
           islet("islet_a", 41), islet("islet_b", 42), islet("islet_c", 43)]
for ob in objects:
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, ob.name + ".glb"), export_format="GLB",
                              use_selection=True, export_yup=True)
    print("EXPORTED", ob.name, len(ob.data.polygons), "faces")
for i, ob in enumerate(objects):   # spread them out in the .blend so each is easy to edit
    ob.location.x = i * 60.0
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "stands.blend"))
