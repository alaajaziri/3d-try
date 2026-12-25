"""Exports the Blender moon as a real 3D model for the game: ../models/moon.glb
Run: blender --background --python export_glb.py
Same craters as detailed/make_moon.py, one subdivision lower so the game stays fast.
"""
import os

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "detailed", "make_moon.py")
OUT = os.path.normpath(os.path.join(HERE, "..", "models", "moon.glb"))

with open(SCRIPT, "r", encoding="utf-8") as source:
    code = source.read()
code = code.split("cam = bpy.data.cameras.new")[0]  # model only, no camera or render
code = code.replace("subdivisions=9", "subdivisions=8")
env = {"__file__": SCRIPT, "__name__": "moon_model"}
exec(compile(code, SCRIPT, "exec"), env)

bpy = env["bpy"]
me = env["me"]
me.color_attributes.active_color_index = 0
me.color_attributes.render_color_index = 0
os.makedirs(os.path.dirname(OUT), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_materials="NONE",
                          export_vertex_color="ACTIVE", export_normals=True,
                          export_texcoords=False, export_yup=True)
print("MOON EXPORTED", OUT, len(me.vertices), "vertices")
