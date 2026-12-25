# Cinematic Cycles preview of the prepare room (run by make_locker_room.py).
scene = bpy.context.scene
for ob in made["Gate"]:
    ob.location = B(0, 3.55, GATE_Z - 0.12)   # rolled up for the shot


def text(body, pos, size, yaw, mat="cream"):
    cu = bpy.data.curves.new("t", "FONT")
    cu.body, cu.size, cu.align_x, cu.align_y = body, size, "CENTER", "CENTER"
    cu.extrude = 0.004
    ob = bpy.data.objects.new("text", cu)
    scene.collection.objects.link(ob)
    ob.location = B(*pos)
    ob.rotation_euler = (math.pi / 2, 0, yaw)
    cu.materials.append(material(mat))


text("SKY ARENA", (0, 3.01, -3.35), 0.27, 0)
n = 1
for s in (-1, 1):
    for z in LOCKERS:
        text(str(n), (s * 2.23, 1.58, z), 0.36, -s * math.pi / 2)
        n += 1


def area(pos, target, color, power, size):
    l = bpy.data.lights.new("a", "AREA")
    l.color, l.energy, l.size = color, power, size
    ob = bpy.data.objects.new("a", l)
    scene.collection.objects.link(ob)
    ob.location = B(*pos)
    ob.rotation_euler = (B(*target) - B(*pos)).to_track_quat("-Z", "Y").to_euler()


area((0, 3.0, -6.0), (0, 0.5, 0.0), (1.0, 0.62, 0.34), 420, 1.6)     # sunset through the gate
for z in (3.0, 1.0, -1.0, -2.9):
    area((0, 3.12, z), (0, 0, z), (1.0, 0.80, 0.60), 16, 0.5)
for z in LOCKERS:
    area((-1.75, 2.55, z), (-2.4, 1.0, z), (1.0, 0.82, 0.60), 7, 0.25)
    area((1.75, 2.55, z), (2.4, 1.0, z), (1.0, 0.82, 0.60), 7, 0.25)
area((-1.9, 0.4, 3.6), (0, 1.0, 1.0), (0.2, 0.4, 1.0), 14, 0.6)
area((1.9, 0.4, 3.6), (0, 1.0, 1.0), (1.0, 0.4, 0.1), 14, 0.6)
area((0, 3.0, 4.4), (0, 1.5, 5.1), (0.65, 0.5, 1.0), 18, 0.8)

# pitch seen through the gate
box_me = bpy.ops.mesh.primitive_plane_add(size=40, location=B(0, -0.03, GATE_Z - 20.2))
bpy.context.object.data.materials.append(material("turf"))

world = bpy.data.worlds.new("w")
scene.world = world
world.use_nodes = True
bg = world.node_tree.nodes["Background"]
bg.inputs["Color"].default_value = (*lin((0.98, 0.66, 0.50)), 1)
bg.inputs["Strength"].default_value = 0.9

# light haze so the gate light forms shafts
bpy.ops.mesh.primitive_cube_add(size=1, location=B(0, 1.7, 0.6))
haze = bpy.context.object
haze.scale = (4.7, 8.6, 3.35)
hm = bpy.data.materials.new("haze")
hm.use_nodes = True
nt = hm.node_tree
nt.nodes.remove(nt.nodes["Principled BSDF"])
vol = nt.nodes.new("ShaderNodeVolumePrincipled")
vol.inputs["Density"].default_value = 0.028
vol.inputs["Anisotropy"].default_value = 0.55
nt.links.new(vol.outputs["Volume"], nt.nodes["Material Output"].inputs["Volume"])
haze.data.materials.append(hm)

cam = bpy.data.cameras.new("cam")
cam.lens = 19
cam.dof.use_dof = True
cam.dof.focus_distance = 5.0
cam.dof.aperture_fstop = 2.8
co = bpy.data.objects.new("cam", cam)
scene.collection.objects.link(co)
scene.camera = co


def aim(pos, target, lens):
    co.location = B(*pos)
    co.rotation_euler = (B(*target) - B(*pos)).to_track_quat("-Z", "Y").to_euler()
    cam.lens = lens
    cam.dof.focus_distance = (B(*target) - B(*pos)).length * 0.7


scene.render.engine = "CYCLES"
prefs = bpy.context.preferences.addons["cycles"].preferences
for kind in ("OPTIX", "CUDA", "HIP", "ONEAPI"):
    try:
        prefs.compute_device_type = kind
        prefs.get_devices()
        if any(d.type == kind for d in prefs.devices):
            for d in prefs.devices:
                d.use = d.type == kind
            scene.cycles.device = "GPU"
            print("GPU", kind)
            break
    except TypeError:
        pass
scene.cycles.samples = 160
scene.cycles.use_denoising = True
scene.render.resolution_x, scene.render.resolution_y = 1920, 1080
scene.view_settings.view_transform = "AgX"
try:
    scene.view_settings.look = "AgX - Medium High Contrast"
except TypeError:
    pass

aim((0.35, 1.65, 4.0), (-0.1, 1.45, -2.0), 19)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "locker_room.blend"))
if "--render" in sys.argv:
    for name, pos, target, lens in [("render_main", (0.35, 1.65, 4.0), (-0.1, 1.45, -2.0), 19),
                                    ("render_locker", (0.5, 1.6, 2.4), (-2.3, 1.25, 0.2), 26),
                                    ("render_back", (-0.2, 1.8, 0.0), (0.0, 1.5, 5.0), 21)]:
        aim(pos, target, lens)
        scene.render.filepath = os.path.join(HERE, name + ".png")
        bpy.ops.render.render(write_still=True)
        print("RENDERED", name)
