extends Node3D
# Players' tunnel: a 3 second countdown, the shutter rolls up, everybody walks out.

signal portal_opened   # the gate opened: the server starts the match
signal portal_crossed  # the local player reached the pitch

const ORIGIN := Vector3(25.0, 0.2, 0.0)   # keep in sync with ROOM_ORIGIN in soccer_player.gd
const LAND := preload("res://models/tunnel_land.glb")
const ROOM_MODEL := preload("res://models/locker_room.glb")
const GATE_MODEL := preload("res://models/locker_gate.glb")
const DAY_NIGHT := preload("res://day_night.gd")
const LOCKER_Z := [2.6, 0.6, -1.4]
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
var team_side := 1.0      # +1 orange room (+X), -1 blue room (-X)
var twin: Node3D          # the blue room, driven by the orange one
var gate: AnimatableBody3D
var blocker: StaticBody3D   # closes the tunnel gap in the side wall
var daylight: SpotLight3D
var shaft_material: ShaderMaterial
var lamps: Array[OmniLight3D] = []
var ui: CanvasLayer
var number: Label
var caption: Label


func _ready() -> void:
	headless = DisplayServer.get_name() == "headless"
	position = Vector3(ORIGIN.x * team_side, ORIGIN.y, ORIGIN.z)
	rotation.y = team_side * PI / 2.0
	_build_tunnel()
	if not headless:
		var land: Node3D = LAND.instantiate()
		# modelled in world space for +X, turned half a circle for -X; sinks with the tunnel
		land.transform = transform.affine_inverse() * Transform3D(Basis(Vector3.UP, 0.0 if team_side > 0.0 else PI))
		add_child(land)
	_build_blocker()
	if team_side < 0.0:
		set_process(false)
		return
	twin = get_script().new()
	twin.team_side = -1.0
	get_tree().current_scene._add_world_node(twin)
	if not headless:
		_build_ui()


func _exit_tree() -> void:
	if is_instance_valid(twin):
		twin.queue_free()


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
			for room in [self, twin]:
				room.lamps[i].light_energy = move_toward(room.lamps[i].light_energy, 1.0 if on else 0.08, delta * 6.0)
	if time_left <= 0.0:
		_open_gate()


func _open_gate() -> void:
	opened = true
	# players who joined during the countdown may walk out too
	var players: Node = get_tree().current_scene.players
	if players != null:
		for room in [self, twin]:
			for p in players.get_children():
				room.blocker.add_collision_exception_with(p)
	var t := create_tween().set_parallel(true)
	for room in [self, twin]:
		t.tween_property(room.gate, "position:y", 4.4, 2.0).set_trans(Tween.TRANS_SINE)
	if not headless:
		var main := get_tree().current_scene
		for room in [self, twin]:
			t.tween_property(room.daylight, "light_energy", 7.0, 1.6)
			t.tween_property(room.shaft_material, "shader_parameter/strength", 0.11, 1.6)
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
		if absf(p.global_position.x) > main.PITCH_W / 2.0 - 0.5 and absf(p.global_position.z) < 3.0:
			inside.append(p)
	if not inside.is_empty() and open_time < 15.0:
		return
	for p in inside:
		if p.is_multiplayer_authority():
			p.to_kickoff()
	crossed = true
	# Everybody is out: the tunnel gap becomes solid for players too.
	for room in [self, twin]:
		for p in main.players.get_children():
			room.blocker.remove_collision_exception_with(p)
	if not headless:
		portal_crossed.emit()
	# the shutters drop, then both tunnels sink away
	var t := create_tween().set_parallel(true)
	for room in [self, twin]:
		t.tween_property(room.gate, "position:y", 1.3, 0.8)
		t.tween_property(room, "position:y", ORIGIN.y - 6.0, 2.5).set_delay(1.0).set_trans(Tween.TRANS_SINE)
	t.chain().tween_callback(queue_free)


# Keeps the ball on the pitch while the wall is open; players pass through it.
func _build_blocker() -> void:
	var main := get_tree().current_scene
	var blocker_name := "TunnelBlocker" if team_side > 0.0 else "TunnelBlockerBlue"
	var old := main.get_node_or_null(blocker_name)
	if old != null:
		old.free()
	var body := StaticBody3D.new()
	body.name = blocker_name
	body.position = Vector3(team_side * (main.PITCH_W / 2.0 + main.FENCE_OUT - 0.1 + 0.75), 1.3, 0.0)
	_add_shape(body, Vector3(1.5, 2.6, 3.0))
	main._add_world_node(body)
	blocker = body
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


func _solid(size: Vector3, pos: Vector3) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	shell.add_child(body)
	_add_shape(body, size)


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
	# collision only: the visible room is modelled in tunnel_blender/make_locker_room.py
	_solid(Vector3(5.2, 0.2, 9.6), Vector3(0, -0.1, 0.5))    # floor
	_solid(Vector3(5.2, 0.2, 8.9), Vector3(0, 3.5, 0.75))     # roof
	for side in [-1.0, 1.0]:
		_solid(Vector3(0.3, 3.4, 8.9), Vector3(side * 2.55, 1.7, 0.75))
		_solid(Vector3(0.9, 3.4, 0.4), Vector3(side * 1.95, 1.7, GATE_Z))    # gate posts
	_solid(Vector3(5.4, 3.4, 0.3), Vector3(0, 1.7, 5.2))      # back
	_solid(Vector3(3.0, 0.8, 0.4), Vector3(0, 3.0, GATE_Z))   # lintel

	gate = AnimatableBody3D.new()
	gate.position = Vector3(0, 1.3, GATE_Z)
	gate.sync_to_physics = false
	add_child(gate)
	_add_shape(gate, Vector3(3.0, 2.6, 0.2))

	if headless:
		return
	_model(shell, ROOM_MODEL)
	_model(gate, GATE_MODEL)
	var number_on_shirt := 1
	for side in [-1.0, 1.0]:
		for z in LOCKER_Z:
			_sign(str(number_on_shirt), Vector3(side * 2.225, 1.58, z), -side * PI / 2.0, 96, 0.004)
			number_on_shirt += 1
	_sign("SKY ARENA", Vector3(0, 3.01, GATE_Z + 0.25), 0.0, 84, 0.0045)
	_build_lights()


func _model(parent: Node3D, scene: PackedScene) -> void:
	var model: Node3D = scene.instantiate()
	var meshes := model.find_children("*", "MeshInstance3D", true, false)
	var mats := {}
	for mesh in meshes:
		mesh.layers = 2
		for i in mesh.mesh.get_surface_count():
			var mat: Material = mesh.mesh.surface_get_material(i)
			if mat != null:
				mats[mat.resource_name] = mat
	# one team colour per room
	var swap := {"blue": "orange", "glow_b": "glow_o"} if team_side > 0.0 else {"orange": "blue", "glow_o": "glow_b"}
	for mesh in meshes:
		for i in mesh.mesh.get_surface_count():
			var mat: Material = mesh.mesh.surface_get_material(i)
			if mat != null and swap.has(mat.resource_name) and mats.has(swap[mat.resource_name]):
				mesh.set_surface_override_material(i, mats[swap[mat.resource_name]])
	parent.add_child(model)


func _omni(pos: Vector3, color: Color, energy: float, reach: float) -> OmniLight3D:
	var light := OmniLight3D.new()
	light.position = pos
	light.light_color = color
	light.light_energy = energy
	light.omni_range = reach
	shell.add_child(light)
	return light


func _spot(pos: Vector3, target: Vector3, color: Color, energy: float, reach: float, angle: float) -> SpotLight3D:
	var light := SpotLight3D.new()
	light.position = pos
	light.basis = Basis.looking_at(target - pos)
	light.light_color = color
	light.light_energy = energy
	light.spot_range = reach
	light.spot_angle = angle
	light.spot_angle_attenuation = 1.4
	shell.add_child(light)
	return light


func _build_lights() -> void:
	var night: bool = DAY_NIGHT.is_night
	var sunset := Color(0.55, 0.68, 1.0) if night else Color(1.0, 0.64, 0.36)
	# dim plum ambient instead of the open sky, plus soft floor reflections
	var probe := ReflectionProbe.new()
	probe.position = Vector3(0, 1.7, 0.75)
	probe.size = Vector3(5.0, 3.7, 9.2)
	probe.interior = true
	probe.box_projection = true
	probe.ambient_mode = ReflectionProbe.AMBIENT_COLOR
	probe.ambient_color = Color(0.36, 0.25, 0.44)
	probe.ambient_color_energy = 0.55
	shell.add_child(probe)

	for z in LAMPS:   # ceiling lamps: they switch on one by one
		_mesh(shell, Vector3(2.9, 0.03, 0.07), Vector3(0, 3.18, z + 0.14), Color(1.0, 0.8, 0.55), 2.2)
		lamps.append(_omni(Vector3(0, 2.9, z + 0.14), Color(1.0, 0.82, 0.62), 0.15, 3.4))
	for side in [-1.0, 1.0]:
		var team := Color(1.0, 0.48, 0.12) if team_side > 0.0 else Color(0.25, 0.48, 1.0)
		for z in LOCKER_Z:
			var s := _spot(Vector3(side * 1.6, 2.75, z), Vector3(side * 2.35, 1.1, z), Color(1.0, 0.84, 0.64), 1.6, 3.2, 42.0)
			s.shadow_enabled = z == 0.6
		_omni(Vector3(side * 1.8, 0.45, 3.6), team, 0.9, 2.6)        # low team rim light
		_omni(Vector3(side * 1.7, 2.4, GATE_Z + 0.5), team, 0.7, 2.4)
		_omni(Vector3(side * 1.6, 2.2, 4.75), Color(1.0, 0.8, 0.55), 0.5, 1.8)   # sconces
	_omni(Vector3(0, 3.0, 4.2), Color(0.65, 0.5, 1.0), 0.8, 2.8)     # tactics board

	# key light pouring in through the gate
	daylight = _spot(Vector3(0, 3.3, GATE_Z - 2.6), Vector3(0, 0.3, 0.6), sunset, 2.5, 13.0, 36.0)
	daylight.shadow_enabled = true
	daylight.shadow_blur = 1.5
	_build_shafts(sunset)
	_build_dust()


# Fake volumetric beams: soft additive sheets slanting in from the gate.
func _build_shafts(color: Color) -> void:
	var shader := Shader.new()
	shader.code = """shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 tint : source_color;
uniform float strength = 0.0;
void fragment() {
	float across = pow(sin(UV.x * PI), 2.0);
	float along = smoothstep(0.0, 0.15, UV.y) * pow(1.0 - UV.y, 1.5);
	float near_fade = smoothstep(0.5, 2.5, -VERTEX.z);
	ALBEDO = tint.rgb;
	ALPHA = across * along * near_fade * strength;
}"""
	shaft_material = ShaderMaterial.new()
	shaft_material.shader = shader
	shaft_material.set_shader_parameter("tint", color)
	shaft_material.set_shader_parameter("strength", 0.05)
	for i in 5:
		var sheet := MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2(0.35 + 0.12 * (i % 3), 6.0)
		sheet.mesh = quad
		sheet.material_override = shaft_material
		# UV.y runs from the gate (top of the quad) down into the room
		var from := Vector3(-1.1 + i * 0.55, 2.55, GATE_Z - 0.1)
		var to := Vector3(from.x * 1.25, 0.0, GATE_Z + 5.0)
		var down := (to - from).normalized()
		var across := Vector3.RIGHT
		sheet.transform = Transform3D(Basis(across, -down, across.cross(-down).normalized()), from + down * 3.0)
		sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sheet.layers = 2
		shell.add_child(sheet)


func _build_dust() -> void:
	var dust := CPUParticles3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.012, 0.012)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.86, 0.62, 0.45)
	quad.material = mat
	dust.mesh = quad
	dust.amount = 140
	dust.lifetime = 8.0
	dust.preprocess = 8.0
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	dust.emission_box_extents = Vector3(1.6, 1.2, 3.0)
	dust.position = Vector3(0, 1.6, -0.5)
	dust.gravity = Vector3(0, -0.006, 0)
	dust.spread = 180.0
	dust.initial_velocity_min = 0.01
	dust.initial_velocity_max = 0.06
	dust.layers = 2
	shell.add_child(dust)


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
