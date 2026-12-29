extends Node3D
# Visual effects: grass on slides, trail on fast shots, camera shake, confetti on goals.
# Purely cosmetic and runs on every player's machine.

const TRAIL_MIN_SPEED := 13.0   # a kick must reach this ball speed (m/s) to leave a trail
const TRAIL_STOP_SPEED := 6.0   # the trail stops growing when the ball gets this slow
const TRAIL_MAX_FLIGHT := 2.5   # longest time one shot keeps adding to the trail (seconds)
const TRAIL_TIME := 2.0         # how long each bit of trail stays: bigger = longer trail
const TRAIL_WIDTH := 0.22       # half width at the ball (metres)
const TRAIL_COLOR := Color(1.0, 0.03, 0.02)
const SHAKE_POWER := 0.11       # set to 0 to turn camera shake off
const CONFETTI_AMOUNT := 450

var shake := 0.0
var trail: MeshInstance3D
var trail_mesh := ImmediateMesh.new()
var points: Array = []          # [position, time]
var clock := 0.0
var last_pos := Vector3.ZERO
var speed := 0.0
var shot_age := -1.0            # seconds since the last kick, -1 = no trail growing
var shot_fast := false          # the kick got fast enough to count as a shot
var sliders: Array = []         # [player, emitter, time left]
var last_cam: Camera3D


func _ready() -> void:
	trail = MeshInstance3D.new()
	trail.mesh = trail_mesh
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	trail.material_override = mat
	add_child(trail)


func _particles(size: Vector2, amount: int, life: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	var quad := QuadMesh.new()
	quad.size = size
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	quad.material = mat
	p.mesh = quad
	p.amount = amount
	p.lifetime = life
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.particle_flag_rotate_y = true
	p.angle_min = -180.0
	p.angle_max = 180.0
	p.angular_velocity_min = -540.0
	p.angular_velocity_max = 540.0
	return p


func _colors(list: Array) -> Gradient:
	var g := Gradient.new()
	g.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	var offsets := PackedFloat32Array()
	for i in list.size():
		offsets.append(float(i) / list.size())
	g.offsets = offsets
	g.colors = PackedColorArray(list)
	return g


func slide(player: Node3D) -> void:
	var p := _particles(Vector2(0.09, 0.26), 260, 0.85)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.4
	p.direction = Vector3.UP
	p.spread = 55.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 5.5
	p.gravity = Vector3(0, -13, 0)
	p.color_initial_ramp = _colors([Color(0.16, 0.43, 0.07), Color(0.3, 0.58, 0.1), Color(0.09, 0.28, 0.04), Color(0.36, 0.25, 0.12)])
	add_child(p)
	p.global_position = player.global_position
	p.emitting = true
	sliders.append([player, p, 0.6])
	_add_shake(0.35, player.global_position)


func hit(sound: String, pos: Vector3, strength: float) -> void:
	if sound == "kick" or sound == "shot":
		# a new kick starts a new trail right at the foot
		points.clear()
		points.append([pos, clock])
		shot_age = 0.0
		shot_fast = false
	if (sound == "kick" or sound == "shot") and strength > 0.75:
		_add_shake(strength * 0.85, pos)
	elif sound == "post" or sound == "bar":
		_add_shake(strength * 0.55, pos)
	elif sound == "bounce" and strength > 0.55:
		_add_shake(strength * 0.7, pos)


func goal(blue_scored: bool) -> void:
	var team := Color(0.2, 0.5, 1.0) if blue_scored else Color(1.0, 0.48, 0.05)
	var z := 32.0 if blue_scored else -32.0
	for x in [-5.0, 5.0]:
		var p := _particles(Vector2(0.16, 0.26), int(CONFETTI_AMOUNT / 2.0), 3.6)
		p.one_shot = true
		p.explosiveness = 0.93
		p.direction = Vector3(-signf(x) * 0.35, 1.0, -signf(z) * 0.35)
		p.spread = 38.0
		p.initial_velocity_min = 8.0
		p.initial_velocity_max = 19.0
		p.gravity = Vector3(0, -7.5, 0)
		p.damping_min = 1.5
		p.damping_max = 4.0
		p.color_initial_ramp = _colors([team, team.lightened(0.45), Color.WHITE, Color(1.0, 0.85, 0.15), team])
		add_child(p)
		p.global_position = Vector3(x, 1.0, z)
		p.emitting = true
		get_tree().create_timer(5.0).timeout.connect(func():
			if is_instance_valid(p):
				p.queue_free())
	shake = maxf(shake, 0.9)


func _add_shake(amount: float, pos: Vector3) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var near := clampf(1.0 - cam.global_position.distance_to(pos) / 35.0, 0.0, 1.0)
	shake = maxf(shake, amount * near)


func _process(delta: float) -> void:
	clock += delta
	for s in sliders.duplicate():
		var p: CPUParticles3D = s[1]
		s[2] -= delta
		if is_instance_valid(s[0]) and s[2] > 0.0:
			p.global_position = s[0].global_position + Vector3.UP * 0.1
		else:
			p.emitting = false
		if s[2] < -1.0:
			p.queue_free()
			sliders.erase(s)

	var cam := get_viewport().get_camera_3d()
	if cam != last_cam:
		if is_instance_valid(last_cam):
			last_cam.h_offset = 0.0
			last_cam.v_offset = 0.0
		last_cam = cam
	if cam != null:
		var k := shake * shake * SHAKE_POWER
		k += float(cam.get_meta("sprint_shake", 0.0))
		cam.h_offset = randf_range(-k, k)
		cam.v_offset = randf_range(-k, k)
	shake = move_toward(shake, 0.0, delta * 3.2)

	var ball := get_node_or_null("../Ball") as Node3D
	trail_mesh.clear_surfaces()
	if ball == null or cam == null or delta <= 0.0:
		return
	var pos := ball.global_position
	var moved := pos.distance_to(last_pos)
	last_pos = pos
	if moved > 6.0:   # the ball was reset, don't draw a line across the pitch
		points.clear()
		speed = 0.0
		shot_age = -1.0
		return
	speed = lerpf(speed, moved / delta, 1.0 - exp(-10.0 * delta))
	if shot_age >= 0.0:
		shot_age += delta
		shot_fast = shot_fast or speed > TRAIL_MIN_SPEED
		if not shot_fast and shot_age > 0.4:
			points.clear()   # a soft touch or short pass: no trail
			shot_age = -1.0
		elif shot_age > TRAIL_MAX_FLIGHT or (shot_fast and speed < TRAIL_STOP_SPEED):
			shot_age = -1.0   # shot is over: what is drawn fades away
		elif points.is_empty() or points[-1][0].distance_to(pos) > 0.05:
			points.append([pos, clock])
	while not points.is_empty() and clock - points[0][1] > TRAIL_TIME:
		points.pop_front()
	if not shot_fast or points.size() < 2 or points[0][0].distance_to(points[-1][0]) < 0.05:
		return
	trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in points.size():
		var a: Vector3 = points[maxi(i - 1, 0)][0]
		var b: Vector3 = points[mini(i + 1, points.size() - 1)][0]
		var side := (b - a).cross(cam.global_position - points[i][0])
		side = side.normalized() if side.length() > 0.0001 else Vector3.UP
		var life: float = 1.0 - (clock - points[i][1]) / TRAIL_TIME
		var c := TRAIL_COLOR
		c.a = 0.95 * sqrt(life)   # the tail stays easy to see, so the curl shows
		var width := TRAIL_WIDTH * (0.35 + 0.65 * life)
		trail_mesh.surface_set_color(c)
		trail_mesh.surface_add_vertex(points[i][0] + side * width)
		trail_mesh.surface_set_color(c)
		trail_mesh.surface_add_vertex(points[i][0] - side * width)
	trail_mesh.surface_end()
