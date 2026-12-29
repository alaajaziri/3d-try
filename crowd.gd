extends Node3D
# Low-poly crowd: four stands around the pitch, each on its own floating chunk of land.
# The land and stands are modelled in Blender (stands_blender/make_stands.py). Every
# spectator is one MultiMesh; they sway in a vertex shader and jump when cheer() is called.

const SIDE_GAP := 10.0      # from the touch line to the front of the side stands
const END_GAP := 6.5        # from the goal line to the front of the end stands (clear of the nets)
const SIDE_LENGTH := 18.0
const SIDE_CENTER := 18.0   # distance of each side stand from the halfway line
const END_LENGTH := 22.0
const CORNER_LENGTH := 12.0
const CORNER_GAP := Vector2(4.5, 4.5)   # front of the corner stands, out from the pitch corner
const HEIGHT := 5.0          # how high the stand islands float above the pitch
const ROWS := 3             # ROWS, STEP_DEPTH and STEP_RISE match make_stands.py
const STEP_DEPTH := 1.05    # how far each row steps back
const STEP_RISE := 0.6      # how high each row steps up
const SPACING := 0.95       # distance between spectators along a row
const FLOOR_Y := -0.04      # top of the land
const SEED := 4242

const STAND_SIDE_BLUE := preload("res://models/stand_side_blue.glb")
const STAND_SIDE_ORANGE := preload("res://models/stand_side_orange.glb")
const STAND_END_BLUE := preload("res://models/stand_end_blue.glb")
const STAND_END_ORANGE := preload("res://models/stand_end_orange.glb")

const STAND_CORNER_BLUE := preload("res://models/stand_corner_blue.glb")
const STAND_CORNER_ORANGE := preload("res://models/stand_corner_orange.glb")

const BLUE := Color(0.35, 0.62, 1.0)      # same as the blue team in the HUD
const ORANGE := Color(1.0, 0.6, 0.2)      # same as the orange team in the HUD
const NEUTRALS: Array[Color] = [
	Color(0.96, 0.90, 0.80), Color(0.96, 0.56, 0.66), Color(0.62, 0.45, 0.82),
	Color(0.98, 0.84, 0.45), Color(0.90, 0.92, 0.96), Color(0.30, 0.34, 0.50),
]

var _hw := 21.0
var _hl := 35.0
var _stands: Array = []           # [transform, length] of every stand
var _sv := PackedVector3Array()   # spectator mesh
var _sn := PackedVector3Array()
var _su := PackedVector2Array()
var _crowd_material: ShaderMaterial
var _cheer_tween: Tween
var _cheer_amount := 0.0


func setup(pitch_w: float, pitch_l: float) -> void:
	_hw = pitch_w / 2.0
	_hl = pitch_l / 2.0
	_build_stands()
	_build_spectators()


func cheer(seconds: float = 4.2) -> void:
	# Everybody jumps and throws their arms up, then settles down again.
	if _crowd_material == null or not is_inside_tree():
		return
	if _cheer_tween != null and _cheer_tween.is_valid():
		_cheer_tween.kill()
	_cheer_tween = create_tween()
	_cheer_tween.tween_method(_set_cheer, _cheer_amount, 1.0, 0.25)
	_cheer_tween.tween_interval(seconds * 0.6)
	_cheer_tween.tween_method(_set_cheer, 1.0, 0.0, seconds * 0.4)


func _set_cheer(value: float) -> void:
	_cheer_amount = value
	_crowd_material.set_shader_parameter("cheer", value)


func _tint(c: Color, f: float) -> Color:
	return Color(clampf(c.r * f, 0.0, 1.0), clampf(c.g * f, 0.0, 1.0), clampf(c.b * f, 0.0, 1.0))


# ---------------------------------------------------------------- stands

func _add_stand(scene: PackedScene, length: float, pos: Vector3, yaw: float) -> void:
	# A stand's local +Z points away from the pitch.
	var stand: Node3D = scene.instantiate()
	stand.position = pos
	stand.rotation.y = yaw
	add_child(stand)
	for mesh in stand.find_children("*", "MeshInstance3D", true, false):
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_stands.append([Transform3D(Basis(Vector3.UP, yaw), pos), length])


func _build_stands() -> void:
	# Blue defends the -Z goal and orange the +Z one. The side stands leave room for the tunnel.
	_stands.clear()
	var x := _hw + SIDE_GAP
	var z := _hl + END_GAP
	for side in [-1.0, 1.0]:
		_add_stand(STAND_SIDE_BLUE, SIDE_LENGTH, Vector3(side * x, HEIGHT, -SIDE_CENTER), side * PI / 2.0)
		_add_stand(STAND_SIDE_ORANGE, SIDE_LENGTH, Vector3(side * x, HEIGHT, SIDE_CENTER), side * PI / 2.0)
	_add_stand(STAND_END_BLUE, END_LENGTH, Vector3(0.0, HEIGHT, -z), PI)
	_add_stand(STAND_END_ORANGE, END_LENGTH, Vector3(0.0, HEIGHT, z), 0.0)
	# corner islands, turned 45 degrees to face the pitch
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var scene := STAND_CORNER_BLUE if sz < 0.0 else STAND_CORNER_ORANGE
			var pos := Vector3(sx * (_hw + CORNER_GAP.x), HEIGHT, sz * (_hl + CORNER_GAP.y))
			_add_stand(scene, CORNER_LENGTH, pos, atan2(sx, sz))


# ---------------------------------------------------------------- spectator model

func _stri(a: Vector3, b: Vector3, c: Vector3, centre: Vector3, part: float) -> void:
	# `part` tells the shader what to colour this triangle as (see the shader below).
	var n := (c - a).cross(b - a)
	if n.length_squared() < 0.0000001:
		return
	if n.dot((a + b + c) / 3.0 - centre) < 0.0:
		var tmp := b
		b = c
		c = tmp
		n = -n
	n = n.normalized()
	for p in [a, b, c]:
		_sv.append(p)
		_sn.append(n)
		_su.append(Vector2(part, 0.0))


func _sprism(y0: float, y1: float, r0: float, r1: float, sides: int, part: float) -> void:
	var centre := Vector3(0.0, (y0 + y1) * 0.5, 0.0)
	var bot := Vector3(0.0, y0, 0.0)
	var top := Vector3(0.0, y1, 0.0)
	for i in range(sides):
		var a0 := TAU * float(i) / float(sides)
		var a1 := TAU * float(i + 1) / float(sides)
		var b0 := Vector3(cos(a0) * r0, y0, sin(a0) * r0)
		var b1 := Vector3(cos(a1) * r0, y0, sin(a1) * r0)
		var t0 := Vector3(cos(a0) * r1, y1, sin(a0) * r1)
		var t1 := Vector3(cos(a1) * r1, y1, sin(a1) * r1)
		_stri(b0, b1, t1, centre, part)
		_stri(b0, t1, t0, centre, part)
		_stri(top, t0, t1, centre, part)
		_stri(bot, b0, b1, centre, part)


func _sbox(centre: Vector3, size: Vector3, part: float) -> void:
	var h := size * 0.5
	var c: Array[Vector3] = []
	for i in range(8):
		c.append(centre + Vector3(h.x if (i & 1) != 0 else -h.x, h.y if (i & 2) != 0 else -h.y, h.z if (i & 4) != 0 else -h.z))
	for f in [[0, 1, 3, 2], [4, 5, 7, 6], [0, 1, 5, 4], [2, 3, 7, 6], [0, 2, 6, 4], [1, 3, 7, 5]]:
		_stri(c[f[0]], c[f[1]], c[f[2]], centre, part)
		_stri(c[f[0]], c[f[2]], c[f[3]], centre, part)


func _ssphere(centre: Vector3, r: float, seg: int, rings: int, part: float, hair_part: float) -> void:
	var grid: Array = []
	for j in range(rings + 1):
		var theta := PI * float(j) / float(rings)
		var row: Array[Vector3] = []
		for i in range(seg):
			var phi := TAU * float(i) / float(seg)
			row.append(centre + Vector3(sin(theta) * cos(phi) * r, cos(theta) * r, sin(theta) * sin(phi) * r))
		grid.append(row)
	for j in range(rings):
		for i in range(seg):
			var i2 := (i + 1) % seg
			var a: Vector3 = grid[j][i]
			var b: Vector3 = grid[j][i2]
			var c: Vector3 = grid[j + 1][i]
			var d: Vector3 = grid[j + 1][i2]
			var tris: Array = [[a, c, d], [a, d, b]]
			for t in tris:
				var mid: Vector3 = (t[0] + t[1] + t[2]) / 3.0
				var p := hair_part if mid.y > centre.y + r * 0.3 else part
				_stri(t[0], t[1], t[2], centre, p)


func _make_spectator_mesh() -> ArrayMesh:
	# Part ids: 0 trousers, 1 shirt, 2 head, 3 hair, 4/5 right/left sleeve, 6/7 right/left hand.
	_sv.clear()
	_sn.clear()
	_su.clear()
	_sprism(0.0, 0.46, 0.17, 0.20, 6, 0.0)
	_sprism(0.44, 1.0, 0.21, 0.28, 6, 1.0)
	_ssphere(Vector3(0.0, 1.21, 0.0), 0.21, 6, 4, 2.0, 3.0)
	for side in [1.0, -1.0]:
		var sleeve := 4.0 if side > 0.0 else 5.0
		_sbox(Vector3(side * 0.34, 0.74, 0.0), Vector3(0.11, 0.46, 0.11), sleeve)
		_sbox(Vector3(side * 0.34, 0.47, 0.0), Vector3(0.10, 0.11, 0.10), sleeve + 2.0)
	var white := PackedColorArray()
	white.resize(_sv.size())
	white.fill(Color.WHITE)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _sv
	arrays[Mesh.ARRAY_NORMAL] = _sn
	arrays[Mesh.ARRAY_TEX_UV] = _su
	arrays[Mesh.ARRAY_COLOR] = white
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# ---------------------------------------------------------------- spectators

func _build_spectators() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 1
	var transforms: Array[Transform3D] = []
	var shirts: Array[Color] = []
	var looks: Array[Color] = []   # per-spectator random numbers: skin, phase, energy, hair
	for stand in _stands:
		var xf: Transform3D = stand[0]
		var half: float = float(stand[1]) / 2.0 - 0.45
		for k in range(ROWS):
			var x := -half + SPACING * 0.5 * float(k % 2)   # odd rows are shifted half a step
			while x <= half:
				var local := Vector3(x + rng.randf_range(-0.1, 0.1), FLOOR_Y + float(k + 1) * STEP_RISE,
						(float(k) + 0.55) * STEP_DEPTH + rng.randf_range(-0.08, 0.08))
				x += SPACING
				if rng.randf() < 0.07:
					continue   # an empty seat
				var pos := xf * local
				# face the nearest bit of pitch, with a little head-turning
				var look := Vector3(clampf(pos.x, -_hw, _hw) - pos.x, 0.0, clampf(pos.z, -_hl, _hl) - pos.z)
				look = look.normalized().rotated(Vector3.UP, rng.randf_range(-0.3, 0.3))
				var orient := Basis.looking_at(look, Vector3.UP).scaled(Vector3.ONE * rng.randf_range(0.92, 1.08))
				transforms.append(Transform3D(orient, pos))
				shirts.append(_tint(_pick_shirt(pos, rng), rng.randf_range(0.88, 1.08)))
				looks.append(Color(rng.randf(), rng.randf(), rng.randf_range(0.5, 1.3), rng.randf()))

	var shader := Shader.new()
	shader.code = SPECTATOR_SHADER
	_crowd_material = ShaderMaterial.new()
	_crowd_material.shader = shader
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = _make_spectator_mesh()
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_color(i, shirts[i])
		mm.set_instance_custom_data(i, looks[i])
	mm.custom_aabb = AABB(Vector3(-_hw - 16.0, -1.0, -_hl - 16.0), Vector3(_hw * 2.0 + 32.0, HEIGHT + 8.0, _hl * 2.0 + 32.0))
	var crowd := MultiMeshInstance3D.new()
	crowd.name = "Spectators"
	crowd.multimesh = mm
	crowd.material_override = _crowd_material
	crowd.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(crowd)


func _pick_shirt(pos: Vector3, rng: RandomNumberGenerator) -> Color:
	# Blue defends the -Z goal and orange the +Z one, so each team's fans fill their own end.
	if rng.randf() < 0.72:
		return BLUE if pos.z + rng.randf_range(-12.0, 12.0) < 0.0 else ORANGE
	return NEUTRALS[rng.randi() % NEUTRALS.size()]


const SPECTATOR_SHADER := """
shader_type spatial;
render_mode cull_back;

uniform float cheer = 0.0;   // 0 = sitting pretty, 1 = going wild (set by crowd.gd)

varying vec3 v_albedo;

vec3 srgb(vec3 c) {
	return pow(c, vec3(2.2));
}

vec3 rot_z(vec3 v, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec3(v.x * c - v.y * s, v.x * s + v.y * c, v.z);
}

void vertex() {
	float part = UV.x;
	float phase = INSTANCE_CUSTOM.y * 6.2831853;
	float energy = INSTANCE_CUSTOM.z;
	vec3 v = VERTEX;
	vec3 n = NORMAL;

	// sleeves and hands hang from the shoulder and swing up when the crowd cheers
	bool right_arm = (part > 3.5 && part < 4.5) || (part > 5.5 && part < 6.5);
	bool left_arm = (part > 4.5 && part < 5.5) || part > 6.5;
	if (right_arm || left_arm) {
		float side = right_arm ? 1.0 : -1.0;
		float idle = 0.12 * sin(TIME * 1.7 + phase);
		float wave = 2.4 + 0.5 * sin(TIME * 11.0 + phase * 3.0);
		float angle = side * mix(idle, wave, cheer);
		vec3 shoulder = vec3(side * 0.34, 0.96, 0.0);
		v = shoulder + rot_z(v - shoulder, angle);
		n = rot_z(n, angle);
	}

	// a small idle bob for everyone, big bounces while cheering
	v.y += 0.025 * (0.5 + 0.5 * sin(TIME * 2.4 + phase));
	// little hops all the time (each fan on their own beat), big jumps on a goal
	float hop = max(0.0, sin(TIME * 5.0 + phase * 3.0));
	v.y += (1.0 - cheer) * 0.22 * energy * hop;
	v.y += cheer * (0.35 + 0.45 * energy) * abs(sin(TIME * 7.5 + phase * 2.0));

	VERTEX = v;
	NORMAL = n;

	// colours: shirt comes from the instance colour, skin and hair from the random numbers
	float h = INSTANCE_CUSTOM.w;
	vec3 shirt = srgb(COLOR.rgb);
	vec3 skin = srgb(mix(vec3(0.97, 0.79, 0.64), vec3(0.45, 0.29, 0.20), INSTANCE_CUSTOM.x));
	vec3 hair = srgb(mix(mix(vec3(0.10, 0.07, 0.05), vec3(0.42, 0.26, 0.13), smoothstep(0.0, 0.5, h)), vec3(0.90, 0.74, 0.40), smoothstep(0.6, 1.0, h)));
	vec3 trousers = srgb(vec3(0.20, 0.22, 0.34));
	vec3 c = shirt;
	if (part < 0.5) {
		c = trousers;
	} else if (part < 1.5) {
		c = shirt;
	} else if (part < 2.5) {
		c = skin;
	} else if (part < 3.5) {
		c = hair;
	} else if (part < 5.5) {
		c = shirt;
	} else {
		c = skin;
	}
	v_albedo = c;
}

void fragment() {
	ALBEDO = v_albedo;
	ROUGHNESS = 0.9;
	SPECULAR = 0.2;
}
"""
