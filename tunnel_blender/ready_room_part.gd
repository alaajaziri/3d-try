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
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		mesh.layers = 2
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
		var team := Color(0.25, 0.48, 1.0) if side < 0.0 else Color(1.0, 0.48, 0.12)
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


