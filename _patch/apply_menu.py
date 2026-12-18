import shutil

root = r"C:\Users\FLASH\OneDrive\Documents\3d try"
p = root + r"\main.gd"
shutil.copy(p, p + ".before-menu")

with open(p, encoding="utf-8", newline="") as f:
    s = f.read()
crlf = "\r\n" in s
s = s.replace("\r\n", "\n")

with open(root + r"\_patch\new_menu.txt", encoding="utf-8", newline="") as f:
    new = f.read().replace("\r\n", "\n").rstrip("\n")

a = s.index("func _build_menu() -> void:")
b = s.index("func _team_block(")
s = s[:a] + new + "\n\n\n" + s[b:]


def swap(text, old, replacement):
    assert text.count(old) == 1, "expected exactly one match for: " + old
    return text.replace(old, replacement)


s = swap(s, "var menu: Control\n", "var menu: Control\nvar menu_preview_pivot: Node3D\n")
s = swap(
    s,
    "func _process(_delta: float) -> void:\n\t_update_clouds(_delta)\n",
    "func _process(_delta: float) -> void:\n\t_update_clouds(_delta)\n"
    "\tif menu_preview_pivot != null and menu != null and menu.is_visible_in_tree():\n"
    "\t\tmenu_preview_pivot.rotation.y += _delta * 0.3\n",
)
s = swap(s, "\t_build_pitch()\n\t_build_barriers()\n", "\t_build_pitch()\n\t_build_island()\n\t_build_barriers()\n")

if crlf:
    s = s.replace("\n", "\r\n")
with open(p, "w", encoding="utf-8", newline="") as f:
    f.write(s)
print("done, crlf =", crlf)
