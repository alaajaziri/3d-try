# Builds the players' prepare room (locker room), exports GLBs and renders a cinematic preview.
#   blender --background --python tunnel_blender/make_locker_room.py -- [--render]
# Coordinates are Godot-style and local to ready_room.gd: x side, y up, z depth (gate at -3.6).
import bpy, bmesh, math, os, random, sys
from mathutils import Vector, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "models")
rng = random.Random(7)
GATE_Z = -3.6
LOCKERS = [2.6, 0.6, -1.4]

# name: (sRGB colour, roughness, metallic, emission)
M = {
    "floor": ((0.20, 0.14, 0.21), 0.38, 0.0, 0), "floor2": ((0.24, 0.17, 0.25), 0.42, 0.0, 0),
    "grout": ((0.09, 0.06, 0.10), 0.8, 0.0, 0), "turf": ((0.27, 0.45, 0.15), 0.95, 0.0, 0),
    "turf2": ((0.31, 0.51, 0.17), 0.95, 0.0, 0), "line": ((1.0, 0.94, 0.86), 0.6, 0.0, 0.25),
    "plaster": ((0.36, 0.22, 0.34), 0.85, 0.0, 0), "ceil": ((0.20, 0.13, 0.22), 0.9, 0.0, 0),
    "wood": ((0.55, 0.32, 0.20), 0.5, 0.0, 0), "wood2": ((0.40, 0.22, 0.15), 0.55, 0.0, 0),
    "wood3": ((0.70, 0.46, 0.27), 0.45, 0.0, 0), "cream": ((1.0, 0.93, 0.84), 0.6, 0.0, 0),
    "pink": ((0.71, 0.40, 0.53), 0.55, 0.0, 0), "ink": ((0.19, 0.12, 0.23), 0.5, 0.0, 0),
    "metal": ((0.62, 0.58, 0.68), 0.28, 0.9, 0), "gold": ((1.0, 0.76, 0.28), 0.25, 1.0, 0),
    "blue": ((0.24, 0.43, 0.90), 0.55, 0.0, 0), "orange": ((0.96, 0.49, 0.16), 0.55, 0.0, 0),
    "glow_w": ((1.0, 0.86, 0.62), 0.5, 0.0, 3.5), "glow_b": ((0.30, 0.55, 1.0), 0.5, 0.0, 3.0),
    "glow_o": ((1.0, 0.52, 0.14), 0.5, 0.0, 3.0),
}


def lin(c):
    return tuple(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in c)


def material(name):
    m = bpy.data.materials.get(name)
    if m is None:
        col, rough, metal, emit = M[name]
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        b = m.node_tree.nodes["Principled BSDF"]
        b.inputs["Base Color"].default_value = (*lin(col), 1)
        b.inputs["Roughness"].default_value = rough
        b.inputs["Metallic"].default_value = metal
        if emit:
            b.inputs["Emission Color"].default_value = (*lin(col), 1)
            b.inputs["Emission Strength"].default_value = emit
    return m


def B(x, y, z):   # Godot -> Blender
    return Vector((x, -z, y))


buckets = {}      # (group, material) -> bmesh


def add(tmp, mat, group="Room"):
    bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces)
    me = bpy.data.meshes.new("tmp")
    tmp.to_mesh(me)
    tmp.free()
    buckets.setdefault((group, mat), bmesh.new()).from_mesh(me)
    bpy.data.meshes.remove(me)


def box(x, y, z, sx, sy, sz, mat, bevel=0.015, group="Room", rot=None):
    """Centre + size in Godot axes; rot = (godot axis, radians)."""
    t = bmesh.new()
    bmesh.ops.create_cube(t, size=1)
    bmesh.ops.scale(t, vec=(sx, sz, sy), verts=t.verts)
    bv = min(bevel, min(sx, sy, sz) * 0.45)
    if bv > 0.002:
        bmesh.ops.bevel(t, geom=t.edges[:], offset=bv, segments=2, affect="EDGES", profile=0.5)
    if rot:
        axis = {"x": (1, 0, 0), "y": (0, 0, 1), "z": (0, -1, 0)}[rot[0]]
        bmesh.ops.rotate(t, verts=t.verts, matrix=Matrix.Rotation(rot[1], 3, axis))
    bmesh.ops.translate(t, verts=t.verts, vec=B(x, y, z))
    add(t, mat, group)


def cyl(x, y, z, r, length, mat, axis="y", sides=16, r2=None, group="Room"):
    t = bmesh.new()
    bmesh.ops.create_cone(t, cap_ends=True, segments=sides, radius1=r,
                          radius2=r if r2 is None else r2, depth=length)
    if axis == "x":
        bmesh.ops.rotate(t, verts=t.verts, matrix=Matrix.Rotation(math.pi / 2, 3, "Y"))
    elif axis == "z":
        bmesh.ops.rotate(t, verts=t.verts, matrix=Matrix.Rotation(math.pi / 2, 3, "X"))
    bmesh.ops.translate(t, verts=t.verts, vec=B(x, y, z))
    add(t, mat, group)


def sphere(x, y, z, r, mat, sub=3, squash=1.0, group="Room"):
    t = bmesh.new()
    bmesh.ops.create_icosphere(t, subdivisions=sub, radius=r)
    bmesh.ops.scale(t, vec=(1, 1, squash), verts=t.verts)
    bmesh.ops.translate(t, verts=t.verts, vec=B(x, y, z))
    add(t, mat, group)


def ball(x, y, z, r=0.13):
    sphere(x, y, z, r, "cream")
    p = (1 + 5 ** 0.5) / 2
    for a, b in [(-1, -p), (-1, p), (1, -p), (1, p)]:
        for v in [(a, b, 0), (0, a, b), (b, 0, a)]:
            n = Vector(v).normalized()
            t = bmesh.new()
            bmesh.ops.create_circle(t, cap_ends=True, segments=5, radius=r * 0.34)
            bmesh.ops.transform(t, verts=t.verts,
                                matrix=n.to_track_quat("Z", "Y").to_matrix().to_4x4())
            bmesh.ops.translate(t, verts=t.verts, vec=B(x, y, z) + n * r * 1.005)
            add(t, "ink")


def prism(points, x0, x1, mat, group="Room"):
    """Extrude a (z, y) outline along x."""
    t = bmesh.new()
    a = [t.verts.new(B(x0, y, z)) for z, y in points]
    b = [t.verts.new(B(x1, y, z)) for z, y in points]
    n = len(points)
    t.faces.new(a)
    t.faces.new(b)
    for i in range(n):
        t.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
    add(t, mat, group)


def flat(points, z, depth, mat, group="Room"):
    """Extrude an (x, y) outline along z."""
    t = bmesh.new()
    a = [t.verts.new(B(x, y, z)) for x, y in points]
    b = [t.verts.new(B(x, y, z + depth)) for x, y in points]
    n = len(points)
    t.faces.new(a)
    t.faces.new(b)
    for i in range(n):
        t.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
    add(t, mat, group)


def disc(x, y, z, r, mat, sides=40, depth=0.02):
    flat([(x + math.cos(math.tau * i / sides) * r, y + math.sin(math.tau * i / sides) * r)
          for i in range(sides)], z, depth, mat)


# ---------------------------------------------------------------- shell
def floor():
    box(0, -0.11, 0.65, 5.0, 0.18, 9.0, "grout", 0)
    for i in range(8):
        for j in range(15):
            x, z = -2.1 + i * 0.6, -3.54 + j * 0.6
            box(x, -0.024, z, 0.585, 0.028, 0.585, "floor" if (i + j) % 2 else "floor2", 0.008)
    for j in range(15):   # mown-grass runner
        box(0, -0.002, -3.54 + j * 0.6, 1.72, 0.022, 0.6, "turf" if j % 2 else "turf2", 0.003)
    for x in (-0.89, 0.89):
        box(x, 0.008, 0.66, 0.055, 0.018, 9.0, "line", 0.004)
    for r, mat, h in [(0.62, "line", 0.012), (0.56, "turf", 0.0135), (0.20, "line", 0.015)]:
        cyl(0, h, 1.6, r, 0.006, mat, sides=40)
    for i in range(5):
        a = math.tau * i / 5
        cyl(math.cos(a) * 0.14, 0.0185, 1.6 + math.sin(a) * 0.14, 0.04, 0.004, "ink", sides=5)


def walls():
    for s, team, glow in [(-1, "blue", "glow_b"), (1, "orange", "glow_o")]:
        box(s * 2.45, 1.7, 0.75, 0.1, 3.4, 8.9, "plaster", 0)
        for i in range(30):   # slatted wainscot
            box(s * 2.385, 0.5, -3.55 + i * 0.3, 0.04, 1.0, 0.27, "wood2", 0.012)
        box(s * 2.37, 1.04, 0.75, 0.07, 0.07, 8.8, "cream", 0.015)
        box(s * 2.375, 2.78, 0.75, 0.05, 0.16, 8.8, team, 0.008)
        box(s * 2.36, 2.90, 0.75, 0.03, 0.035, 8.8, glow, 0.005)
        box(s * 2.37, 0.04, 0.75, 0.08, 0.08, 8.8, "ink", 0.01)
    box(0, 1.7, 5.12, 5.0, 3.4, 0.1, "plaster", 0)
    for i in range(16):
        box(-2.25 + i * 0.3, 0.5, 5.05, 0.27, 1.0, 0.04, "wood2", 0.012)
    box(0, 1.04, 5.03, 4.8, 0.07, 0.07, "cream")


def ceiling():
    box(0, 3.47, 0.75, 5.0, 0.1, 8.9, "ceil", 0)
    for z in (3.74, 1.74, -0.26, -2.26):   # arched ribs
        box(0, 3.33, z, 4.1, 0.18, 0.24, "wood2", 0.035)
        for s in (-1, 1):
            box(s * 2.12, 3.13, z, 0.75, 0.16, 0.24, "wood2", 0.035, rot=("z", -s * 0.62))
            box(s * 2.34, 1.5, z, 0.13, 3.0, 0.22, "ink", 0.03)
            for y in (0.2, 2.4):
                cyl(s * 2.265, y, z, 0.025, 0.02, "gold", "x", 10)
        box(0, 3.22, z, 3.1, 0.05, 0.14, "ink", 0.012)   # lamp housing
    for x in (-1.25, 1.25):   # air ducts
        cyl(x, 3.3, 0.75, 0.11, 8.8, "metal", "z", 18)
        for i in range(9):
            cyl(x, 3.3, -3.0 + i * 0.95, 0.125, 0.045, "ink", "z", 18)
    for i in range(19):   # bunting across the room, two strings
        x = -1.8 + i * 0.2
        for z in (2.74, -1.26):
            y = 3.20 - 0.22 * (1 - (x / 1.9) ** 2)
            flat([(x - 0.075, y), (x + 0.075, y), (x, y - 0.17)], z, 0.008,
                 ("blue", "cream", "orange", "pink")[i % 4])
            box(x, y + 0.004, z, 0.21, 0.01, 0.01, "ink", 0, rot=("z", math.atan(0.116 * x)))


# ---------------------------------------------------------------- lockers
def jersey(s, z, team):
    half = [(0.0, 1.97), (0.10, 2.03), (0.26, 2.02), (0.52, 1.86), (0.43, 1.66), (0.30, 1.73),
            (0.31, 1.15)]
    pts = [(z + dz, y) for dz, y in half] + [(z - dz, y) for dz, y in reversed(half[1:])]
    prism(pts, s * 2.245, s * 2.295, team)
    for dz in (-1, 1):   # cuffs and collar
        box(s * 2.24, 1.76, z + dz * 0.47, 0.02, 0.035, 0.21, "cream", 0.004,
            rot=("x", -dz * 1.15))
        box(s * 2.24, 2.0, z + dz * 0.05, 0.02, 0.03, 0.13, "cream", 0.004, rot=("x", -dz * 0.52))
    box(s * 2.24, 1.19, z, 0.015, 0.045, 0.62, "cream", 0.004)
    box(s * 2.30, 2.09, z, 0.025, 0.03, 0.52, "wood3", 0.008)   # hanger
    cyl(s * 2.30, 2.15, z, 0.009, 0.11, "metal", sides=8)


def locker(s, z, team, glow):
    box(s * 2.35, 1.45, z, 0.04, 2.1, 1.52, "wood2", 0)
    for i in range(7):
        box(s * 2.325, 1.45, z - 0.63 + i * 0.21, 0.025, 2.06, 0.195, "wood", 0.007)
    for e in (-0.79, 0.79):   # rounded side panels
        box(s * 2.14, 1.32, z + e, 0.46, 2.56, 0.085, "wood3", 0.035)
        box(s * 1.905, 1.32, z + e, 0.025, 2.46, 0.035, team, 0.01)
    box(s * 2.13, 2.24, z, 0.46, 0.055, 1.52, "wood3")          # cubby shelf
    box(s * 2.11, 2.68, z, 0.55, 0.11, 1.70, "wood3", 0.04)     # crown
    box(s * 1.85, 2.68, z, 0.02, 0.055, 1.56, team, 0.006)
    box(s * 1.98, 2.612, z, 0.06, 0.025, 1.34, "glow_w", 0.006)
    jersey(s, z, team)
    # cubby: folded towels, bottle, ball
    for k, mat in enumerate(["cream", team, "cream"]):
        box(s * 2.13, 2.295 + k * 0.058, z - 0.45, 0.30, 0.055, 0.34, mat, 0.024)
    cyl(s * 2.09, 2.37, z - 0.02, 0.055, 0.21, team, sides=14)
    cyl(s * 2.09, 2.50, z - 0.02, 0.028, 0.05, "cream", sides=12)
    if z == 0.6:
        cyl(s * 2.1, 2.29, z + 0.43, 0.09, 0.05, "ink", sides=16)
        cyl(s * 2.1, 2.36, z + 0.43, 0.02, 0.10, "gold", sides=10)
        cyl(s * 2.1, 2.47, z + 0.43, 0.045, 0.13, "gold", sides=18, r2=0.11)
    else:
        ball(s * 2.12, 2.40, z + 0.43)
    # name plate
    box(s * 2.29, 1.02, z, 0.025, 0.12, 0.55, "cream", 0.01)
    box(s * 2.272, 1.02, z, 0.008, 0.035, 0.36, "ink", 0.003)
    # bench
    for i in range(3):
        box(s * (1.93 + i * 0.165), 0.50, z, 0.15, 0.06, 1.50, "wood3", 0.018)
    box(s * 2.06, 0.555, z, 0.34, 0.065, 0.95, team, 0.03)
    for e in (-0.6, 0.6):
        box(s * 1.98, 0.24, z + e, 0.07, 0.47, 0.07, "metal", 0.012)
        box(s * 2.15, 0.10, z + e, 0.34, 0.05, 0.05, "metal", 0.01)
    # boots under the bench
    for k in (-0.34, -0.12, 0.2, 0.42):
        bz = z + k + rng.uniform(-0.02, 0.02)
        mat = team if k < 0 else "ink"
        box(s * 2.12, 0.055, bz, 0.27, 0.07, 0.13, mat, 0.033)
        box(s * 2.19, 0.115, bz, 0.12, 0.09, 0.12, mat, 0.04)
        box(s * 2.12, 0.018, bz, 0.28, 0.022, 0.135, "cream", 0.008)


# ---------------------------------------------------------------- back of the room
def back_area():
    z = 5.02
    box(0, 2.05, z, 2.5, 1.55, 0.06, "wood3", 0.03)            # tactics board
    box(0, 2.05, z - 0.035, 2.34, 1.39, 0.02, "turf", 0)
    lz = z - 0.05
    for x, y, w, h in [(0, 2.69, 2.2, .025), (0, 1.41, 2.2, .025), (-1.1, 2.05, .025, 1.3),
                       (1.1, 2.05, .025, 1.3), (0, 2.05, .022, 1.3), (-0.82, 2.05, .02, .6),
                       (0.82, 2.05, .02, .6)]:
        box(x, y, lz, w, h, 0.008, "line", 0)
    for i in range(32):
        a = math.tau * i / 32
        box(math.cos(a) * .27, 2.05 + math.sin(a) * .27, lz, 0.056, 0.018, 0.008, "line", 0,
            rot=("z", a + math.pi / 2))
    for x, y in [(-.95, 2.05), (-.6, 2.4), (-.6, 1.7), (-.28, 2.05)]:
        cyl(x, y, lz - .01, .06, .035, "blue", "z")
        cyl(-x, y, lz - .01, .06, .035, "orange", "z")
    disc(0, 3.02, 5.0, 0.24, "gold", depth=0.05)                # clock
    disc(0, 3.02, 4.985, 0.20, "cream", depth=0.02)
    box(0, 3.08, 4.975, 0.022, 0.13, 0.01, "ink", 0)
    box(0.045, 3.02, 4.975, 0.11, 0.025, 0.01, "ink", 0)
    # ball rack (right)
    for x in (1.55, 2.2):
        for bz in (4.0, 4.9):
            cyl(x, 0.55, bz, 0.025, 1.1, "metal")
    for y in (0.22, 0.66, 1.08):
        for x in (1.62, 2.13):
            cyl(x, y, 4.45, 0.022, 0.94, "metal", "z", 10)
        if y < 1.0:
            for i in range(3):
                ball(1.875, y + 0.19, 4.15 + i * 0.31, 0.145)
    # drinks table and cooler (left)
    box(-1.85, 0.72, 4.45, 0.75, 0.07, 1.05, "wood3", 0.025)
    for x in (-2.15, -1.55):
        for bz in (4.0, 4.9):
            box(x, 0.35, bz, 0.06, 0.70, 0.06, "metal", 0.01)
    cyl(-1.9, 1.01, 4.72, 0.19, 0.50, "orange", sides=20)
    cyl(-1.9, 1.29, 4.72, 0.205, 0.07, "cream", sides=20)
    cyl(-1.69, 0.88, 4.72, 0.025, 0.07, "ink", "x", 8)
    for i in range(6):
        bx, bz = -2.05 + (i % 3) * 0.17, 4.1 + (i // 3) * 0.19
        cyl(bx, 0.87, bz, 0.045, 0.22, "blue" if i % 2 else "cream", sides=12)
        cyl(bx, 1.0, bz, 0.022, 0.045, "ink", sides=10)
    for x in (-1.6, 1.6):   # wall sconces
        box(x, 2.2, 5.04, 0.16, 0.5, 0.06, "gold", 0.02)
        box(x, 2.2, 5.0, 0.09, 0.40, 0.04, "glow_w", 0.015)


# ---------------------------------------------------------------- gate arch
def arch():
    for s, team, glow in [(-1, "blue", "glow_b"), (1, "orange", "glow_o")]:
        box(s * 1.98, 1.7, -3.6, 0.9, 3.4, 0.36, "plaster", 0.02)
        box(s * 1.55, 1.3, -3.48, 0.14, 2.62, 0.22, "cream", 0.04)
        box(s * 1.66, 1.3, -3.39, 0.045, 2.5, 0.03, glow, 0.008)
        for i in range(8):
            box(s * 1.55, 0.18 + i * 0.32, -3.362, 0.13, 0.085, 0.012, "ink", 0, rot=("z", s * 0.6))
        box(s * 2.05, 1.75, -3.40, 0.50, 1.50, 0.04, team, 0.015)         # team banner
        flat([(s * 2.05 - .25, 1.01), (s * 2.05 + .25, 1.01), (s * 2.05, .72)], -3.415, 0.03, team)
        cyl(s * 2.05, 2.53, -3.37, 0.022, 0.62, "gold", "x", 10)
        disc(s * 2.05, 1.95, -3.385, 0.17, "cream", depth=0.012)
        disc(s * 2.05, 1.95, -3.377, 0.07, "ink", 5, 0.012)
        sphere(s * 1.55, 2.82, -3.32, 0.10, glow, 2)
        cyl(s * 1.55, 2.70, -3.36, 0.11, 0.08, "ink")
    box(0, 3.0, -3.6, 3.1, 0.8, 0.36, "plaster", 0.02)
    box(0, 2.66, -3.45, 3.24, 0.13, 0.24, "cream", 0.04)
    box(0, 3.0, -3.40, 2.25, 0.46, 0.04, "pink", 0.02)           # sign board
    box(0, 3.01, -3.375, 2.15, 0.38, 0.025, "ink", 0.012)
    for i in range(14):
        sphere(-1.04 + i * 0.16, 3.265, -3.37, 0.024, "glow_w", 1)
    for s in (-1, 1):   # little floating islands beside the sign
        x = s * 1.34
        cyl(x, 3.02, -3.36, 0.13, 0.05, "turf2", sides=9)
        cyl(x, 2.90, -3.36, 0.015, 0.20, "wood2", sides=7, r2=0.125)


def gate():
    """Built around the gate body's centre (y = 1.3)."""
    for i in range(11):
        box(-1.35 + i * 0.27, 0, 0, 0.04, 2.56, 0.04, "metal", 0.012, "Gate")
    for y in (-1.22, -0.45, 0.45, 1.22):
        box(0, y, 0, 2.94, 0.085, 0.085, "pink", 0.025, "Gate")
    for x in (-1.45, 1.45):
        box(x, 0, 0, 0.09, 2.6, 0.09, "pink", 0.025, "Gate")
    cyl(0, 0, 0, 0.36, 0.09, "gold", "z", 32, group="Gate")
    cyl(0, 0, 0, 0.29, 0.11, "cream", "z", 32, group="Gate")
    cyl(0, 0, 0, 0.12, 0.13, "ink", "z", 5, group="Gate")


floor(); walls(); ceiling(); arch(); back_area(); gate()
for s, team, glow in [(-1, "blue", "glow_b"), (1, "orange", "glow_o")]:
    for z in LOCKERS:
        locker(s, z, team, glow)

bpy.ops.wm.read_factory_settings(use_empty=True)
made = {"Room": [], "Gate": []}
for (group, mat), bm in buckets.items():
    me = bpy.data.meshes.new(group + "_" + mat)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(material(mat))
    ob = bpy.data.objects.new(me.name, me)
    bpy.context.scene.collection.objects.link(ob)
    made[group].append(ob)


def export(group, file):
    bpy.ops.object.select_all(action="DESELECT")
    for ob in made[group]:
        ob.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, file), use_selection=True,
                              export_format="GLB", export_apply=True)


export("Room", "locker_room.glb")
export("Gate", "locker_gate.glb")
print("TRIANGLES", sum(len(p.vertices) - 2 for o in bpy.data.objects for p in o.data.polygons))

exec(open(os.path.join(HERE, "render_preview.py")).read())
