import io, sys, os

base = r"C:\Users\FLASH\OneDrive\Documents\3d try"
path = os.path.join(base, "main.gd")
with io.open(path, "r", encoding="utf-8", newline="") as f:
    s = f.read()
assert "\r\n" not in s

ui_code = io.open(os.path.join(base, "_patch", "ui.txt"), "r", encoding="utf-8", newline="").read()
world_code = io.open(os.path.join(base, "_patch", "world.txt"), "r", encoding="utf-8", newline="").read()


def replace_once(text, old, new, label):
    n = text.count(old)
    if n != 1:
        print("FAIL", label, "count =", n)
        sys.exit(1)
    return text.replace(old, new)


# 1. constants
s = replace_once(s, "const PITCH_L := 100.0  # size on Z\n",
    "const PITCH_L := 100.0  # size on Z\n"
    "\n"
    "const GRASS_TUFTS := 80000                  # more = thicker grass, but slower\n"
    "const CLOUD_WIND := Vector3(3.0, 0.0, 0.8)  # cloud speed in meters per second\n"
    "const CLOUD_WRAP := 165.0\n"
    "\n"
    "const UI_PANEL := Color(0.09, 0.12, 0.18, 0.93)\n"
    "const UI_ACCENT := Color(0.18, 0.78, 0.42)\n"
    "const UI_TEXT := Color(0.93, 0.96, 0.98)\n"
    "const UI_MUTED := Color(0.62, 0.69, 0.78)\n"
    "const UI_BLUE := Color(0.35, 0.62, 1.0)\n"
    "const UI_ORANGE := Color(1.0, 0.6, 0.2)\n", "consts")

# 2. controls text
s = replace_once(s, 'F11: fullscreen"', 'F11: fullscreen | H: hide this panel"', "controls")

# 3. member variables
s = replace_once(s, "var cloud_layer: Node3D\n",
    "var cloud_layer: Node3D\n"
    "var cloud_items: Array[Node3D] = []\n"
    "var cloud_time := 0.0\n"
    "var ui_theme: Theme\n"
    "var info_panel: Control\n"
    "var score_blue_label: Label\n"
    "var score_orange_label: Label\n"
    "var clock_label: Label\n"
    "var goal_rule_label: Label\n", "vars")

# 4. _process: move the clouds
s = replace_once(s, "func _process(_delta: float) -> void:\n",
    "func _process(_delta: float) -> void:\n\t_update_clouds(_delta)\n", "process")

# 5. HUD text + scoreboard update
old_hud = 'hud.text = "%s\\nBLUE  %d  -  %d  ORANGE\\nTime: %s   |   %s\\nPlayers: %d\\n\\n%s" % [hud_info, blue_score, orange_score, _format_clock(time_remaining), round_state, players.get_child_count(), CONTROLS_TEXT]'
new_hud = ('hud.text = "%s\\nPlayers: %d\\n\\n%s" % [hud_info, players.get_child_count(), CONTROLS_TEXT]\n'
    "\t\tif score_blue_label != null:\n"
    "\t\t\tscore_blue_label.text = str(blue_score)\n"
    "\t\t\tscore_orange_label.text = str(orange_score)\n"
    "\t\t\tclock_label.text = _format_clock(time_remaining)\n"
    "\t\t\tgoal_rule_label.text = round_state")
s = replace_once(s, old_hud, new_hud, "hud text")

# 6. H key hides the info panel
s = replace_once(s, "func _unhandled_input(event: InputEvent) -> void:\n",
    "func _unhandled_input(event: InputEvent) -> void:\n"
    "\tif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_H and info_panel != null:\n"
    "\t\tinfo_panel.visible = not info_panel.visible\n", "H key")

# 7. new menu + theme + HUD builder
a = s.index("func _build_menu() -> void:\n")
b = s.index("func _on_join_pressed() -> void:\n")
s = s[:a] + ui_code + s[b:]

# 8. HUD block in _start_world
a = s.index("\thud = Label.new()\n")
end_marker = "\t_add_world_node(hud_layer)\n"
b = s.index(end_marker, a) + len(end_marker)
s = s[:a] + "\t_build_hud()\n" + s[b:]

# 9. _stop_world cleanup
s = replace_once(s, "\thud = null\n",
    "\thud = null\n"
    "\tinfo_panel = null\n"
    "\tscore_blue_label = null\n"
    "\tscore_orange_label = null\n"
    "\tclock_label = null\n"
    "\tgoal_rule_label = null\n"
    "\tcloud_items.clear()\n", "stop world")

# 10. sky radiance (cheap, because the sky shader now animates)
s = replace_once(s, "\tsky.sky_material = sky_material\n",
    "\tsky.sky_material = sky_material\n"
    "\tsky.radiance_size = Sky.RADIANCE_SIZE_32\n", "sky")

# 11. clouds register themselves so they can drift
s = replace_once(s, "\tcloud_layer = Node3D.new()\n",
    "\tcloud_layer = Node3D.new()\n\tcloud_items.clear()\n", "cloud layer")
s = replace_once(s, "\t\tcloud_layer.add_child(cloud)\n",
    "\t\tcloud_layer.add_child(cloud)\n"
    '\t\tcloud.set_meta("base_pos", cloud.position)\n'
    "\t\tcloud_items.append(cloud)\n", "cloud add")

# 12. grass + cloud helper functions
s = replace_once(s, "func _build_pitch() -> void:\n", world_code + "func _build_pitch() -> void:\n", "world code")

# 13. build the grass blades after the turf surface
s = replace_once(s, "\t_add_world_node(grass_surface)\n",
    "\t_add_world_node(grass_surface)\n\t_build_grass_blades()\n", "grass call")

# 14. halfway line was running along the whole pitch; it must cross it
s = replace_once(s, "_add_pitch_line(Vector3(0, y, 0), Vector3(thickness, 0.02, PITCH_L), line_material)",
    "_add_pitch_line(Vector3(0, y, 0), Vector3(PITCH_W, 0.02, thickness), line_material)", "halfway")

with io.open(path, "w", encoding="utf-8", newline="") as f:
    f.write(s)
print("OK", len(s))
