extends Node3D
# Pre-match room, built beside the pitch with an open passage into the field.

signal portal_opened
signal portal_crossed

const ORIGIN := Vector3(25.0, 0.2, 0.0)   # keep in sync with ROOM_ORIGIN in soccer_player.gd
const ROOM_ROTATION_Y := PI / 2.0
const SCREEN_SIZE := Vector2(1.6, 2.4)
const SCREEN_POS := Vector3(0.0, 1.35, -3.96)
const PORTAL_LIFETIME := 2.0

var portal_open := false
var entered := false

var label: Label
var label_pill: Control
var area: Area3D
var closed_door: StaticBody3D
var light: OmniLight3D
var frame_mat: StandardMaterial3D
var room_shell: Node3D
var headless_server := false


func _ready() -> void:
	headless_server = DisplayServer.get_name() == "headless"
	position = ORIGIN
	rotation.y = ROOM_ROTATION_Y
	_build_room()
	_build_portal()
	_build_ui()
	call_deferred("_open_portal")


func _open_portal() -> void:
	portal_open = true
	if label != null:
		label.text = "WALK THROUGH TO THE FIELD"
	area.monitoring = true
	closed_door.queue_free()
	if light != null or frame_mat != null:
		var t := create_tween().set_parallel(true)
		if light != null:
			t.tween_property(light, "light_energy", 5.0, 1.5)
		if frame_mat != null:
			t.tween_property(frame_mat, "emission_energy_multiplier", 3.0, 1.5)
	portal_opened.emit()


func _on_body_entered(body: Node3D) -> void:
	if body.is_multiplayer_authority():
		_enter(body)


func _enter(body: Node3D) -> void:
	if entered or body == null:
		return
	entered = true
	if label_pill != null:
		label_pill.hide()
	area.set_deferred("monitoring", false)
	portal_crossed.emit()
	room_shell.hide()
	room_shell.queue_free()
	var t := create_tween()
	t.tween_interval(PORTAL_LIFETIME)
	t.tween_callback(queue_free)


# ---------------------------------------------------------------- building

func _mat(color: Color, emission: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.9
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	return m


func _solid(size: Vector3, pos: Vector3, color: Color) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	room_shell.add_child(body)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	if not headless_server:
		var mesh := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mesh.mesh = bm
		mesh.material_override = _mat(color)
		mesh.layers = 2
		body.add_child(mesh)


func _prop(size: Vector3, pos: Vector3, color: Color, emission: float = 0.0) -> void:
	if headless_server:
		return
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mesh.mesh = bm
	mesh.material_override = _mat(color, emission)
	mesh.position = pos
	mesh.layers = 2
	room_shell.add_child(mesh)


func _build_room() -> void:
	room_shell = Node3D.new()
	room_shell.name = "RoomShell"
	add_child(room_shell)
	var wall := Color(0.05, 0.06, 0.09)
	_solid(Vector3(8.4, 0.2, 8.4), Vector3(0, -0.1, 0), Color(0.09, 0.1, 0.14))      # floor
	_solid(Vector3(8.4, 0.2, 8.4), Vector3(0, 3.3, 0), wall)                          # ceiling
	_solid(Vector3(3.3, 3.2, 0.2), Vector3(-2.55, 1.6, -4.1), wall)                   # back wall sides
	_solid(Vector3(3.3, 3.2, 0.2), Vector3(2.55, 1.6, -4.1), wall)
	_solid(Vector3(1.8, 0.6, 0.2), Vector3(0, 2.9, -4.1), wall)                      # doorway header
	_solid(Vector3(8.4, 3.2, 0.2), Vector3(0, 1.6, 4.1), wall)                        # front wall
	_solid(Vector3(0.2, 3.2, 8.4), Vector3(-4.1, 1.6, 0), wall)                       # left wall
	_solid(Vector3(0.2, 3.2, 8.4), Vector3(4.1, 1.6, 0), Color(0.12, 0.14, 0.19))     # right wall
	# desk with an old CRT and a keyboard, recycle bin on the floor
	_solid(Vector3(2.4, 0.75, 1.2), Vector3(2.7, 0.375, -3.3), Color(0.1, 0.11, 0.15))
	_prop(Vector3(0.55, 0.45, 0.5), Vector3(2.9, 1.0, -3.5), Color(0.75, 0.77, 0.8))
	_prop(Vector3(0.42, 0.32, 0.02), Vector3(2.9, 1.0, -3.24), Color(0.5, 0.75, 1.0), 1.5)
	_prop(Vector3(0.5, 0.03, 0.18), Vector3(2.6, 0.77, -2.9), Color(0.8, 0.8, 0.78))
	_prop(Vector3(0.4, 0.45, 0.4), Vector3(-2.8, 0.225, -3.4), Color(0.2, 0.6, 0.35), 0.4)


func _build_portal() -> void:
	closed_door = StaticBody3D.new()
	closed_door.position = SCREEN_POS
	var door_shape := CollisionShape3D.new()
	var door_box := BoxShape3D.new()
	door_box.size = Vector3(SCREEN_SIZE.x, SCREEN_SIZE.y, 0.12)
	door_shape.shape = door_box
	closed_door.add_child(door_shape)
	add_child(closed_door)

	# glowing white frame
	if not headless_server:
		frame_mat = _mat(Color(0.85, 0.93, 1.0), 0.8)
	var t := 0.07
	var half := SCREEN_SIZE / 2.0
	var bars := [
		[Vector3(SCREEN_SIZE.x + t * 2.0, t, 0.06), Vector3(0, half.y + t / 2.0, 0)],
		[Vector3(SCREEN_SIZE.x + t * 2.0, t, 0.06), Vector3(0, -half.y - t / 2.0, 0)],
		[Vector3(t, SCREEN_SIZE.y, 0.06), Vector3(-half.x - t / 2.0, 0, 0)],
		[Vector3(t, SCREEN_SIZE.y, 0.06), Vector3(half.x + t / 2.0, 0, 0)],
	]
	if not headless_server:
		for b in bars:
			var bar := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = b[0]
			bar.mesh = bm
			bar.material_override = frame_mat
			bar.position = SCREEN_POS + b[1] + Vector3(0, 0, 0.02)
			bar.layers = 4
			add_child(bar)

	# blue-white light spilling onto the desk and the floor
	if not headless_server:
		light = OmniLight3D.new()
		light.light_color = Color(0.65, 0.82, 1.0)
		light.light_energy = 0.4
		light.omni_range = 7.0
		light.position = Vector3(0, 1.4, -2.8)
		add_child(light)

	# Detect the player after they pass through the side barrier.
	area = Area3D.new()
	area.monitoring = false
	area.collision_mask = 2
	area.position = Vector3(0, 1.2, -5.3)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.8, 2.4, 1.0)
	shape.shape = box
	area.add_child(shape)
	add_child(area)
	area.body_entered.connect(_on_body_entered)


func _build_ui() -> void:
	if headless_server:
		return
	var layer := CanvasLayer.new()
	layer.layer = 9
	add_child(layer)
	# The prompt sits on a dark pill so it stays readable over the bright room.
	label_pill = PanelContainer.new()
	label_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pill_style := StyleBoxFlat.new()
	pill_style.bg_color = Color(1, 1, 1, 0.72)
	pill_style.border_color = Color(1, 1, 1, 1.0)
	pill_style.set_border_width_all(2)
	pill_style.set_corner_radius_all(18)
	pill_style.content_margin_left = 34
	pill_style.content_margin_right = 34
	pill_style.content_margin_top = 12
	pill_style.content_margin_bottom = 12
	pill_style.shadow_size = 14
	pill_style.shadow_color = Color(0.45, 0.35, 0.7, 0.3)
	label_pill.add_theme_stylebox_override("panel", pill_style)
	layer.add_child(label_pill)
	label_pill.set_anchors_preset(Control.PRESET_CENTER_TOP)
	label_pill.grow_horizontal = Control.GROW_DIRECTION_BOTH
	label_pill.offset_top = 56
	label = Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 34)
	label.add_theme_color_override("font_color", Color(0.15, 0.18, 0.36))
	label.add_theme_color_override("font_outline_color", Color(1, 1, 1, 0.0))
	label.add_theme_constant_override("outline_size", 0)
	label_pill.add_child(label)
	label.text = "WALK THROUGH TO THE FIELD"
