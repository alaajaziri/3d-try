import shutil

root = r"C:\Users\FLASH\OneDrive\Documents\3d try"
p = root + r"\main.gd"
shutil.copy(p, p + ".before-scene-menu")

with open(p, encoding="utf-8", newline="") as f:
    s = f.read()
crlf = "\r\n" in s
s = s.replace("\r\n", "\n")


def swap(text, old, replacement):
    assert text.count(old) == 1, "expected exactly one match for: " + old[:60]
    return text.replace(old, replacement)


# 1. drop the old preview helpers (_menu_cloud, _build_menu_preview)
a = s.index("func _menu_cloud(")
b = s.index("func _build_menu() -> void:")
s = s[:a] + s[b:]

# 2. menu background: dark fade on the left instead of the sky gradient + clouds + preview
a = s.index("\t# Sky background with soft clouds.")
b = s.index("\t_build_menu_preview(menu)\n") + len("\t_build_menu_preview(menu)\n")
shade = '''\t# Dark fade on the left so the menu stays readable over the 3D arena.
\tvar shade := Gradient.new()
\tshade.colors = PackedColorArray([Color(0.02, 0.06, 0.2, 0.7), Color(0.02, 0.06, 0.2, 0.0)])
\tshade.offsets = PackedFloat32Array([0.0, 1.0])
\tvar shade_tex := GradientTexture2D.new()
\tshade_tex.gradient = shade
\tshade_tex.fill = GradientTexture2D.FILL_LINEAR
\tshade_tex.fill_from = Vector2(0.0, 0.5)
\tshade_tex.fill_to = Vector2(1.0, 0.5)
\tshade_tex.width = 256
\tshade_tex.height = 16
\tvar shade_rect := TextureRect.new()
\tshade_rect.texture = shade_tex
\tshade_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
\tshade_rect.stretch_mode = TextureRect.STRETCH_SCALE
\tshade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
\tmenu.add_child(shade_rect)
\tshade_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
\tshade_rect.set_anchor(SIDE_RIGHT, 0.6, true, false)
'''
s = s[:a] + shade + s[b:]

# 3. variables
s = swap(s, "var menu_preview_pivot: Node3D\n", "var menu_cam: Camera3D\nvar menu_orbit := 0.0\nvar scenery_built := false\n")

# 4. _process: orbit the menu camera around the arena
s = swap(
    s,
    "\tif menu_preview_pivot != null and menu != null and menu.is_visible_in_tree():\n\t\tmenu_preview_pivot.rotation.y += _delta * 0.3\n",
    "\tif menu_cam != null and is_instance_valid(menu_cam):\n"
    "\t\tif menu != null and menu.visible:\n"
    "\t\t\tmenu_orbit += _delta * 0.08\n"
    "\t\t\tmenu_cam.position = Vector3(sin(menu_orbit) * 80.0, 30.0, cos(menu_orbit) * 80.0)\n"
    "\t\t\tmenu_cam.look_at(Vector3(0.0, -2.0, 0.0))\n"
    "\t\t\tmenu_cam.translate_object_local(Vector3(-16.0, 0.0, 0.0))  # pushes the arena to the right of the menu\n"
    "\t\telse:\n"
    "\t\t\tmenu_cam.queue_free()  # game started: the player's camera takes over\n"
    "\t\t\tmenu_cam = null\n",
)

# 5. build the arena as soon as the game opens
s = swap(s, "func _ready() -> void:\n\t_build_menu()\n", "func _ready() -> void:\n\t_build_scenery()\n\t_build_menu()\n")
s = swap(
    s,
    "\t_build_environment()\n\t_build_pitch()\n\t_build_island()\n\t_build_barriers()\n\t_build_cloud_layer()\n",
    "\t_build_scenery()\n",
)
s = swap(s, "\tworld_built = false\n\tbusy = false\n\tmatch_active = false\n", "\tworld_built = false\n\tscenery_built = false\n\tmenu_cam = null\n\tbusy = false\n\tmatch_active = false\n")
s = swap(s, "\t_stop_world()\n\tNetwork.leave()", "\t_stop_world()\n\t_build_scenery()\n\tNetwork.leave()")

scenery = '''func _build_scenery() -> void:
\t# The arena (sky, pitch, island, barriers, clouds). It is built once, behind the
\t# menu, and reused when the match starts.
\tif scenery_built:
\t\treturn
\tscenery_built = true
\t_build_environment()
\t_build_pitch()
\t_build_island()
\t_build_barriers()
\t_build_cloud_layer()
\tmenu_cam = Camera3D.new()
\tmenu_cam.fov = 50.0
\t_add_world_node(menu_cam)
\tmenu_cam.current = true


'''
s = swap(s, "func _build_environment() -> void:", scenery + "func _build_environment() -> void:")

if crlf:
    s = s.replace("\n", "\r\n")
with open(p, "w", encoding="utf-8", newline="") as f:
    f.write(s)
print("done")
