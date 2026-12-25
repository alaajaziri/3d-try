$root = 'C:\Users\FLASH\OneDrive\Documents\3d try'
Set-Location $root
# fix jersey cuffs and collar tilt
$py = 'tunnel_blender\make_locker_room.py'
$t = [IO.File]::ReadAllText("$root\$py")
$t = $t.Replace('box(s * 2.24, 1.70, z + dz * 0.37, 0.02, 0.035, 0.17,', 'box(s * 2.24, 1.76, z + dz * 0.47, 0.02, 0.035, 0.21,')
$t = $t.Replace('rot=("x", dz * 0.49))', 'rot=("x", -dz * 1.15))').Replace('rot=("x", dz * 0.52))', 'rot=("x", -dz * 0.52))')
[IO.File]::WriteAllText("$root\$py", $t)

# ready_room.gd
$src = [IO.File]::ReadAllText("$root\_backup_before_lockerroom\ready_room.gd").Replace("`r`n", "`n")
$a = $src.IndexOf('func _build_tunnel()'); $b = $src.IndexOf('func _text(')
$part = [IO.File]::ReadAllText("$root\tunnel_blender\ready_room_part.gd").Replace("`r`n", "`n")
$src = $src.Substring(0, $a) + $part + $src.Substring($b)
function Sub($old, $new) {
  if (-not $script:src.Contains($old)) { throw "missing: $old" }
  $script:src = $script:src.Replace($old, $new)
}
Sub "const COUNTDOWN := 3.0" "const ROOM_MODEL := preload(`"res://models/locker_room.glb`")`nconst GATE_MODEL := preload(`"res://models/locker_gate.glb`")`nconst DAY_NIGHT := preload(`"res://day_night.gd`")`nconst LOCKER_Z := [2.6, 0.6, -1.4]`nconst COUNTDOWN := 3.0"
Sub "var daylight: OmniLight3D" "var daylight: SpotLight3D`nvar shaft_material: ShaderMaterial"
Sub "func _solid(size: Vector3, pos: Vector3, color: Color) -> void:" "func _solid(size: Vector3, pos: Vector3) -> void:"
Sub "`t_mesh(body, size, Vector3.ZERO, color)`n" ""
Sub "0.8 if on else 0.05" "1.0 if on else 0.08"
Sub "t.tween_property(daylight, `"light_energy`", 3.5, 1.6)" "t.tween_property(daylight, `"light_energy`", 7.0, 1.6)`n`t`tt.tween_property(shaft_material, `"shader_parameter/strength`", 0.11, 1.6)"
[IO.File]::WriteAllText("$root\ready_room.gd", $src)
'patched'
