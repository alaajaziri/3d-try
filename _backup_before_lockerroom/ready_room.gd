extends Node3D
# Players' tunnel: a 3 second countdown, the shutter rolls up, everybody walks out.

signal portal_opened   # the gate opened: the server starts the match
signal portal_crossed  # the local player reached the pitch

const ORIGIN := Vector3(25.0, 0.2, 0.0)   # keep in sync with ROOM_ORIGIN in soccer_player.gd
const LAND := preload("res://models/tunnel_land.glb")
const COUNTDOWN := 3.0
const GATE_Z := -3.6
const LAMPS := [3.6, 1.6, -0.4, -2.4]
const INK := Color(0.29, 0.16, 0.28)
const CREAM := Color(1.0, 0.94, 0.86)

var time_left := COUNTDOWN
var opened := false
var crossed := false
var open_time := 0.0
var headless := false
var shell: Node3D
var gate: AnimatableBody3D
var daylight: OmniLight3D
var lamps: Array[OmniLight3D] = []
var ui: CanvasLayer
var number: Label
var caption: Label


func _ready() -> void:
	headless = DisplayServer.get_name() == "headless"
	position = ORIGIN
	rotation.y = PI / 2.0
	_build_tunnel()
	if not headless:
		var land: Node3D = LAND.instantiate()
		land.transform = transform.affine_inverse()   # modelled in world space; sinks with the tunnel
		add_child(land)
	_build_blocker()
	if not headless:
		_build_ui()


func _process(delta: float) -> void:
	if opened:
		_wait_for_everyone(delta)
		return
	time_left -= delta
	if not headless:
		number.text = str(maxi(ceili(time_left), 1))
		var main := get_tree().current_scene
		if main.hud_root != null:
			main.hud_root.visible = false
		for i in lamps.size():
			var on := COUNTDOWN - time_left > COUNTDOWN * (0.1 + i * 0.18)
			lamps[i].light_energy = move_toward(lamps[i].light_energy, 0.8 if on else 0.05, delta * 6.0)
	if time_left <= 0.0:
		_open_gate()


func _open_gate() -> void:
	opened = true
	var t := create_tween().set_parallel(true)
	t.tween_property(gate, "position:y", 4.4, 2.0).set_trans(Tween.TRANS_SINE)
	if not headless:
		var main := get_tree().current_scene
		t.tween_property(daylight, "light_energy", 3.5, 1.6)
		number.text = ""
		caption.text = "WALK OUT"
		caption.offset_top = -170   # above the stamina bar
		if main.hud_root != null:
			main.hud_root.visible = true
		if main.crowd != null:
			main.crowd.cheer(5.0)
		for bar in ui.get_children():
			if bar is ColorRect:
				t.tween_property(bar, "modulate:a", 0.0, 1.0)
		t.tween_property(caption, "modulate:a", 0.0, 1.0).set_delay(3.0)
	portal_opened.emit()


# The gate stays open until every player and bot is out (15 s at most).
func _wait_for_everyone(delta: float) -> void:
	if crossed:
		return
	open_time += delta
	var main := get_tree().current_scene
	if open_time < 2.5 or main.players == null:
		return
	var inside := []
	for p in main.players.get_children():
		if p.global_position.x > main.PITCH_W / 2.0 - 0.5:
			inside.append(p)
	if not inside.is_empty() and open_time < 15.0:
		return
	for p in inside:
		if p.is_multiplayer_authority():
			p.to_kickoff()
	crossed = true
	if not headless:
		portal_crossed.emit()
	# the shutter drops, then the tunnel sinks away
	var t := create_tween()
	t.tween_property(gate, "position:y", 1.3, 0.8)
	t.tween_property(self, "position:y", ORIGIN.y - 6.0, 2.5).set_delay(1.0).set_trans(Tween.TRANS_SINE)
	t.tween_callback(queue_free)


# Keeps the ball on the pitch while the wall is open; players pass through it.
func _build_blocker() -> void:
	var main := get_tree().current_scene
	var old := main.get_node_or_null("TunnelBlocker")
	if old != null:
		old.free()
	var body := StaticBody3D.new()
	body.name = "TunnelBlocker"
	body.position = Vector3(main.PITCH_W / 2.0 + 0.5, 1.3, 0.0)
	_add_shape(body, Vector3(1.5, 2.6, 3.0))
	main._add_world_node(body)
	if main.players != null:
		for p in main.players.get_children():
			body.add_collision_exception_with(p)


func _add_shape(body: Node3D, size: Vector3) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)


func _mesh(parent: Node3D, size: Vector3, pos: Vector3, color: Color, glow: float = 0.0) -> void:
	if headless:
		return
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mesh.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.85
	if glow > 0.0:
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = glow
	mesh.material_override = mat
	mesh.position = pos
	mesh.layers = 2
	parent.add_child(mesh)


func _solid(size: Vector3, pos: Vector3, color: Color) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	shell.add_child(body)
	_add_shape(body, size)
	_mesh(body, size, Vector3.ZERO, color)


func _sign(text: String, pos: Vector3, yaw: float, size: int, pixel: float) -> void:
	if headless:
		return
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = pixel
	l.modulate = CREAM
	l.outline_modulate = INK
	l.position = pos
	l.rotation.y = yaw
	l.layers = 2
	shell.add_child(l)


func _build_tunnel() -> void:
	shell = Node3D.new()
	add_child(shell)
	var wall := Color(0.10, 0.06, 0.10)
	var steel := Color(0.20, 0.13, 0.19)
	var wood := Color(0.30, 0.16, 0.10)
	_solid(Vector3(5.2, 0.2, 9.6), Vector3(0, -0.1, 0.5), Color(0.07, 0.05, 0.07))   # floor
	_solid(Vector3(5.2, 0.2, 8.9), Vector3(0, 3.5, 0.75), wall)                        # roof
	_mesh(shell, Vector3(1.8, 0.02, 9.0), Vector3(0, 0.01, 0.6), Color(0.16, 0.24, 0.07))   # runner
	for x in [-0.86, 0.86]:
		_mesh(shell, Vector3(0.05, 0.02, 9.0), Vector3(x, 0.025, 0.6), CREAM, 0.3)
	for z in LAMPS:   # steel ribs
		_mesh(shell, Vector3(4.8, 0.2, 0.22), Vector3(0, 3.3, z + 0.14), steel)
		for x in [-2.33, 2.33]:
			_mesh(shell, Vector3(0.16, 3.4, 0.22), Vector3(x, 1.7, z + 0.14), steel)
	var number_on_shirt := 1
	for side in [-1.0, 1.0]:
		_solid(Vector3(0.3, 3.4, 8.9), Vector3(side * 2.55, 1.7, 0.75), wall)
		_solid(Vector3(0.9, 3.4, 0.4), Vector3(side * 1.95, 1.7, GATE_Z), steel)     # gate posts
		var team := Color(0.10, 0.22, 0.55) if side < 0.0 else Color(0.72, 0.27, 0.05)
		for z in [2.6, 0.6, -1.4]:
			_mesh(shell, Vector3(0.06, 2.3, 1.5), Vector3(side * 2.37, 1.35, z), wood)          # locker back
			for edge in [-0.78, 0.78]:
				_mesh(shell, Vector3(0.45, 2.3, 0.06), Vector3(side * 2.18, 1.35, z + edge), wood)
			_mesh(shell, Vector3(0.5, 0.07, 1.6), Vector3(side * 2.15, 2.52, z), wood)          # shelf
			_mesh(shell, Vector3(0.04, 0.04, 1.3), Vector3(side * 1.95, 2.46, z), CREAM, 1.5)    # locker light
			_mesh(shell, Vector3(0.06, 0.85, 0.6), Vector3(side * 2.29, 1.6, z), team, 0.25)    # shirt
			for arm in [-0.4, 0.4]:
				_mesh(shell, Vector3(0.06, 0.28, 0.24), Vector3(side * 2.29, 1.88, z + arm), team, 0.25)
			_sign(str(number_on_shirt), Vector3(side * 2.25, 1.6, z), -side * PI / 2.0, 96, 0.004)
			_mesh(shell, Vector3(0.5, 0.1, 1.45), Vector3(side * 2.1, 0.5, z), Color(0.42, 0.22, 0.12))   # seat
			_mesh(shell, Vector3(0.08, 0.45, 1.3), Vector3(side * 1.92, 0.23, z), steel)
			number_on_shirt += 1
	_sign("SKY ARENA", Vector3(0, 3.0, GATE_Z + 0.23), 0.0, 90, 0.005)
	_solid(Vector3(5.4, 3.4, 0.3), Vector3(0, 1.7, 5.2), wall)                         # back
	_solid(Vector3(3.0, 0.8, 0.4), Vector3(0, 3.0, GATE_Z), steel)                     # lintel

	gate = AnimatableBody3D.new()
	gate.position = Vector3(0, 1.3, GATE_Z)
	gate.sync_to_physics = false
	add_child(gate)
	_add_shape(gate, Vector3(3.0, 2.6, 0.2))
	for i in 13:
		_mesh(gate, Vector3(0.06, 2.6, 0.06), Vector3(-1.44 + i * 0.24, 0, 0), Color(0.45, 0.30, 0.36))
	for y in [-1.2, 0.0, 1.2]:
		_mesh(gate, Vector3(3.0, 0.1, 0.1), Vector3(0, y, 0), Color(0.45, 0.30, 0.36))

	if not headless:
		for z in LAMPS:
			_mesh(shell, Vector3(3.0, 0.04, 0.08), Vector3(0, 3.18, z + 0.14), Color(1.0, 0.78, 0.5), 1.6)
			var lamp := OmniLight3D.new()
			lamp.position = Vector3(0, 3.0, z)
			lamp.light_color = Color(1.0, 0.82, 0.62)
			lamp.light_energy = 0.15
			lamp.omni_range = 3.2
			shell.add_child(lamp)
			lamps.append(lamp)
		daylight = OmniLight3D.new()
		daylight.position = Vector3(0, 2.0, GATE_Z - 0.8)
		daylight.light_color = Color(1.0, 0.9, 0.75)
		daylight.light_energy = 0.0
		daylight.omni_range = 9.0
		add_child(daylight)


func _text(size: int, top: float) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", CREAM)
	l.add_theme_color_override("font_outline_color", INK)
	l.add_theme_constant_override("outline_size", 14)
	ui.add_child(l)
	l.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	l.offset_top = top
	return l


func _build_ui() -> void:
	ui = CanvasLayer.new()
	ui.layer = 9
	add_child(ui)
	for bottom in [false, true]:   # cinema bars
		var bar := ColorRect.new()
		bar.color = Color.BLACK
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ui.add_child(bar)
		bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE if bottom else Control.PRESET_TOP_WIDE)
		if bottom:
			bar.offset_top = -110
		else:
			bar.offset_bottom = 110
	caption = _text(24, 0)
	caption.text = "KICK OFF IN"
	number = _text(64, 0)
	for l in [caption, number]:
		l.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	caption.offset_top = -108
	number.offset_top = -82
