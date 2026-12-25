"""Builds a cratered moon and renders it to ../../textures/moon.png.
Run: blender --background --python make_moon.py
"""
import bpy, os, math
import numpy as np
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, "..", "..", "textures", "moon.png"))
rng = np.random.default_rng(7)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=9, radius=1.0)
moon = bpy.context.object
moon.name = "Moon"
me = moon.data
n = len(me.vertices)
co = np.empty(n * 3, np.float32)
me.vertices.foreach_get("co", co)
p = co.reshape(-1, 3).astype(np.float64)
p /= np.linalg.norm(p, axis=1)[:, None]


def vnoise(q, seed):
    i = np.floor(q).astype(np.int64)
    f = q - i
    f = f * f * (3 - 2 * f)

    def h(dx, dy, dz):
        v = ((i[:, 0] + dx) * 374761393 + (i[:, 1] + dy) * 668265263
             + (i[:, 2] + dz) * 1274126177 + seed * 1442695041)
        v = (v ^ (v >> 13)) * 1103515245
        return ((v ^ (v >> 16)) & 0xFFFFFF) / float(0xFFFFFF)

    x00 = h(0, 0, 0) + (h(1, 0, 0) - h(0, 0, 0)) * f[:, 0]
    x10 = h(0, 1, 0) + (h(1, 1, 0) - h(0, 1, 0)) * f[:, 0]
    x01 = h(0, 0, 1) + (h(1, 0, 1) - h(0, 0, 1)) * f[:, 0]
    x11 = h(0, 1, 1) + (h(1, 1, 1) - h(0, 1, 1)) * f[:, 0]
    y0 = x00 + (x10 - x00) * f[:, 1]
    y1 = x01 + (x11 - x01) * f[:, 1]
    return y0 + (y1 - y0) * f[:, 2]


def fbm(freq, octaves, seed):
    total, amp, norm = 0.0, 1.0, 0.0
    for o in range(octaves):
        total = total + amp * vnoise(p * freq * 2 ** o, seed + o)
        norm += amp
        amp *= 0.55
    return total / norm


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def facing(x, z):
    """Direction on the near side (towards -Y) from disc coordinates."""
    return np.array([x, -math.sqrt(max(0.0, 1 - x * x - z * z)), z])


# dark seas, laid out loosely like the real near side
warp = fbm(3.5, 5, 11) - 0.5
mare = np.zeros(n)
for x, z, r in [(-0.34, 0.50, 0.34), (-0.60, 0.12, 0.36), (-0.45, -0.12, 0.22),
                (0.20, 0.45, 0.22), (0.40, 0.20, 0.23), (0.62, -0.05, 0.19),
                (0.70, 0.30, 0.11), (-0.20, -0.38, 0.20), (0.05, 0.22, 0.13)]:
    d = np.linalg.norm(p - facing(x, z), axis=1) + warp * 0.34
    mare = np.maximum(mare, smooth(r * 1.08, r * 0.72, d))

height = (fbm(2.2, 6, 1) - 0.5) * 0.018 + (fbm(18, 4, 5) - 0.5) * 0.0045
height -= mare * 0.006
albedo = 0.56 + (fbm(5, 6, 21) - 0.5) * 0.34 + (fbm(30, 3, 31) - 0.5) * 0.10
albedo = albedo * (1 - mare) + (0.20 + (fbm(9, 5, 41) - 0.5) * 0.20) * mare

# craters: many small, few large. Sorted by z so each only touches its own band.
order = np.argsort(p[:, 2])
zs = p[order, 2]


def band(c, reach):
    lo, hi = np.searchsorted(zs, [c[2] - reach, c[2] + reach])
    idx = order[lo:hi]
    d = np.linalg.norm(p[idx] - c, axis=1)
    keep = d < reach
    return idx[keep], d[keep]


rough = fbm(14, 4, 51) - 0.5
for count, rmin, rmax in [(26, 0.07, 0.17), (220, 0.030, 0.07),
                          (1300, 0.012, 0.030), (4200, 0.006, 0.012)]:
    for _ in range(count):
        c = rng.normal(size=3)
        c /= np.linalg.norm(c)
        r = rmin * (rmax / rmin) ** (rng.random() ** 2)
        idx, d = band(c, r * 2.2)
        if len(idx) == 0:
            continue
        t = d / r * (1 + rough[idx] * 0.75)
        age = rng.random()
        depth = r * (0.16 - 0.08 * age) * (1 - 0.6 * mare[idx])
        bowl = np.where(t < 1, np.maximum(t * t - 1, -0.72), 0)
        rim = 0.34 * np.exp(-((t - 1.03) / 0.22) ** 2)
        peak = 0.35 * np.exp(-(t / 0.18) ** 2) if r > 0.07 else 0
        height[idx] += depth * (bowl + rim + peak)
        fresh = max(0.0, 1 - age * 2.2)
        albedo[idx] += fresh * 0.11 * np.exp(-((t - 1.0) / 0.45) ** 2) - 0.025 * (t < 0.8)

# a few young craters with bright ray systems (the big southern one is the Tycho look)
for x, z, r, reach, strength in [(-0.10, -0.68, 0.055, 1.25, 0.34),
                                 (-0.33, 0.14, 0.062, 0.45, 0.30),
                                 (-0.66, 0.34, 0.030, 0.28, 0.34)]:
    c = facing(x, z)
    idx, d = band(c, reach)
    t = d / r
    height[idx] += r * 0.17 * (np.where(t < 1, np.maximum(t * t - 1, -0.7), 0)
                               + 0.4 * np.exp(-((t - 1.05) / 0.22) ** 2)
                               + 0.35 * np.exp(-(t / 0.18) ** 2))
    a = np.cross(c, [0.0, 0.0, 1.0])
    a /= np.linalg.norm(a)
    b = np.cross(c, a)
    ang = np.arctan2(p[idx] @ b, p[idx] @ a)
    rays = np.zeros(len(idx))
    for _ in range(22):
        a0 = rng.uniform(-math.pi, math.pi)
        w = rng.uniform(0.02, 0.07)
        length = rng.uniform(0.35, 1.0) * reach
        diff = np.angle(np.exp(1j * (ang - a0)))
        rays = np.maximum(rays, np.exp(-(diff / w) ** 2) * np.clip(1 - d / length, 0, 1))
    halo = np.exp(-((t - 1.1) / 0.9) ** 2)
    albedo[idx] += strength * np.maximum(0.75 * rays * np.clip((fbm(22, 4, 61)[idx] - 0.28) * 3.0, 0, 1.3) * (t > 1), 0.8 * halo)

albedo = np.clip(albedo, 0.08, 0.95)
me.vertices.foreach_set("co", (p * (1 + height)[:, None]).astype(np.float32).ravel())
me.polygons.foreach_set("use_smooth", np.ones(len(me.polygons), bool))
col = np.ones((n, 4), np.float32)
col[:, 0] = albedo
col[:, 1] = albedo * 0.99
col[:, 2] = albedo * 0.975
me.color_attributes.new("albedo", "FLOAT_COLOR", "POINT").data.foreach_set("color", col.ravel())
me.update()

mat = bpy.data.materials.new("MoonRock")
mat.use_nodes = True
nt = mat.node_tree
nt.nodes.clear()
attr = nt.nodes.new("ShaderNodeAttribute")
attr.attribute_name = "albedo"
diffuse = nt.nodes.new("ShaderNodeBsdfDiffuse")
fill = nt.nodes.new("ShaderNodeEmission")
fill.inputs["Strength"].default_value = 0.22
add = nt.nodes.new("ShaderNodeAddShader")
out = nt.nodes.new("ShaderNodeOutputMaterial")
nt.links.new(attr.outputs["Color"], diffuse.inputs["Color"])
nt.links.new(attr.outputs["Color"], fill.inputs["Color"])
nt.links.new(diffuse.outputs[0], add.inputs[0])
nt.links.new(fill.outputs[0], add.inputs[1])
nt.links.new(add.outputs[0], out.inputs["Surface"])
me.materials.append(mat)

cam = bpy.data.cameras.new("Cam")
cam.type = "ORTHO"
cam.ortho_scale = 2.04   # the sky shader uses this same number
cam_ob = bpy.data.objects.new("Cam", cam)
cam_ob.location = (0, -5, 0)
cam_ob.rotation_euler = (math.radians(90), 0, 0)
scene.collection.objects.link(cam_ob)
scene.camera = cam_ob

sun = bpy.data.lights.new("Sun", "SUN")
sun.energy = 3.3
sun.angle = math.radians(0.5)
sun_ob = bpy.data.objects.new("Sun", sun)
towards = Vector((-0.62, -0.72, 0.32)).normalized()
sun_ob.rotation_euler = towards.to_track_quat("Z", "Y").to_euler()
scene.collection.objects.link(sun_ob)

scene.render.engine = "CYCLES"
scene.cycles.samples = 64
try:
    prefs = bpy.context.preferences.addons["cycles"].preferences
    prefs.compute_device_type = "OPTIX"
    prefs.get_devices()
    for dev in prefs.devices:
        dev.use = dev.type == "OPTIX"
    scene.cycles.device = "GPU"
except Exception as e:
    print("GPU not used:", e)
scene.render.film_transparent = True
scene.view_settings.view_transform = "Standard"
scene.render.resolution_x = scene.render.resolution_y = 1024
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGBA"
scene.render.filepath = OUT
os.makedirs(os.path.dirname(OUT), exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "moon.blend"), compress=True)
bpy.ops.render.render(write_still=True)
print("MOON DONE", OUT)
