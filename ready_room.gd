extends Node3D
# Pre-match "get ready" room, built in code and placed far away from the pitch.
# Phase 1: countdown (10 s) while the portal is dim and locked.
# Phase 2: the portal opens. Walk into it (or get pulled in after OPEN_GRACE seconds).

signal countdown_finished

const ORIGIN := Vector3(300.0, 0.0, 0.0)   # keep in sync with ROOM_ORIGIN in soccer_player.gd
const OPEN_GRACE := 5.0
const SCREEN_SIZE := Vector2(1.6, 2.4)
const SCREEN_POS := Vector3(0.0, 1.35, -3.96)
const BLISS_SHADER := preload("res://portal_bliss.gdshader")

var countdown := 10.0
var grace := OPEN_GRACE
var portal_open := false
var entered := false

var label: Label
var fade: ColorRect
var area: Area3D
var light: OmniLight3D
var screen_mat: ShaderMaterial
var frame_mat: StandardMaterial3D


func _ready() -> void:
	position = ORIGIN
	_build_room()
	_build_portal()
	_build_ui()


func _process(delta: float) -> void:
	if entered:
		return
	if not portal_open:
		countdown = maxf(countdown - delta, 0.0)
		label.text = "PORTAL OPENS IN %d" % ceili(countdown)
		if countdown <= 0.0:
			_open_portal()
		return
	grace -= delta
	if grace <= 0.0:
		_enter(_local_player())


func _open_portal() -> void:
	portal_open = true
	label.text = "STEP INTO THE PORTAL"
	area.monitoring = true
	var t := create_tween().set_parallel(true)
	t.tween_property(light, "light_energy", 5.0, 1.5)
	t.tween_property(frame_mat, "emission_energy_multiplier", 3.0, 1.5)
	t.tween_method(func(v: float) -> void: screen_mat.set_shader_parameter("glow", v), 0.3, 1.0, 1.5)
	countdown_finished.emit()


func _on_body_entered(body: Node3D) -> void:
	if body.has_method("to_kickoff") and body.is_multiplayer_authority():
		_enter(body)


func _local_player() -> Node3D:
	var players = get_parent().get("players")
	if players != null:
		for p in players.get_children():
			if p.is_multiplayer_authority():
				return p
	return null


func _enter(body: Node3D) -> void:
	if entered or body == null:
		return
	entered = true
	label.hide()
	var t := create_tween()
	t.tween_property(fade, "color:a", 1.0, 0.35)
	t.tween_callback(func() -> void:
		if is_instance_valid(body):
			body.to_kickoff()
	)
	t.tween_property(fade, "color:a", 0.0, 0.6)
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
	add_child(body)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mesh.mesh = bm
	mesh.material_override = _mat(color)
	body.add_child(mesh)


func _prop(size: Vector3, pos: Vector3, color: Color, emission: float = 0.0) -> void:
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mesh.mesh = bm
	mesh.material_override = _mat(color, emission)
	mesh.position = pos
	add_child(mesh)


func _build_room() -> void:
	var wall := Color(0.05, 0.06, 0.09)
	_solid(Vector3(8.4, 0.2, 8.4), Vector3(0, -0.1, 0), Color(0.09, 0.1, 0.14))      # floor
	_solid(Vector3(8.4, 0.2, 8.4), Vector3(0, 3.3, 0), wall)                          # ceiling
	_solid(Vector3(8.4, 3.2, 0.2), Vector3(0, 1.6, -4.1), wall)                       # back wall (portal)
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
	screen_mat = ShaderMaterial.new()
	screen_mat.shader = BLISS_SHADER
	screen_mat.set_shader_parameter("glow", 0.3)
	var screen := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = SCREEN_SIZE
	screen.mesh = quad
	screen.material_override = screen_mat
	screen.position = SCREEN_POS
	add_child(screen)

	# glowing white frame
	frame_mat = _mat(Color(0.85, 0.93, 1.0), 0.8)
	var t := 0.07
	var half := SCREEN_SIZE / 2.0
	var bars := [
		[Vector3(SCREEN_SIZE.x + t * 2.0, t, 0.06), Vector3(0, half.y + t / 2.0, 0)],
		[Vector3(SCREEN_SIZE.x + t * 2.0, t, 0.06), Vector3(0, -half.y - t / 2.0, 0)],
		[Vector3(t, SCREEN_SIZE.y, 0.06), Vector3(-half.x - t / 2.0, 0, 0)],
		[Vector3(t, SCREEN_SIZE.y, 0.06), Vector3(half.x + t / 2.0, 0, 0)],
	]
	for b in bars:
		var bar := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = b[0]
		bar.mesh = bm
		bar.material_override = frame_mat
		bar.position = SCREEN_POS + b[1] + Vector3(0, 0, 0.02)
		add_child(bar)

	# blue-white light spilling onto the desk and the floor
	light = OmniLight3D.new()
	light.light_color = Color(0.65, 0.82, 1.0)
	light.light_energy = 0.4
	light.omni_range = 7.0
	light.position = Vector3(0, 1.4, -2.8)
	add_child(light)

	# trigger in front of the screen, locked until the countdown ends
	area = Area3D.new()
	area.monitoring = false
	area.position = Vector3(0, 1.2, -3.4)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.8, 2.4, 1.0)
	shape.shape = box
	area.add_child(shape)
	add_child(area)
	area.body_entered.connect(_on_body_entered)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 9
	add_child(layer)
	label = Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 44)
	label.add_theme_color_override("font_color", Color(0.93, 0.97, 1.0))
	label.add_theme_color_override("font_outline_color", Color(0.02, 0.05, 0.15))
	label.add_theme_constant_override("outline_size", 10)
	layer.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	label.offset_top = 60
	label.offset_bottom = 130
	label.text = "PORTAL OPENS IN %d" % ceili(countdown)

	var fade_layer := CanvasLayer.new()
	fade_layer.layer = 20
	add_child(fade_layer)
	fade = ColorRect.new()
	fade.color = Color(0.85, 0.93, 1.0, 0.0)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade_layer.add_child(fade)
	fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
