extends Node3D
# Night-mode floodlights: drones (drone_blender/make_drone.py) that fly down when the sky
# turns to night, hover, and light the pitch and the stands. They climb away again by day.

const DRONE := preload("res://models/drone.glb")
const PITCH_LIGHT := Color(1.0, 0.93, 0.82)
const STAND_LIGHT := Color(1.0, 0.84, 0.58)

const PITCH_HEIGHT := 18.0
const STAND_HEIGHT := 15.0

# Centre of every stand island and the way it faces away from the pitch (matches crowd.gd).
const ISLANDS := [
	[Vector2(-32.6, -18), Vector2(-1, 0)], [Vector2(-32.6, 18), Vector2(-1, 0)],
	[Vector2(32.6, -18), Vector2(1, 0)], [Vector2(32.6, 18), Vector2(1, 0)],
	[Vector2(0, -43.1), Vector2(0, -1)], [Vector2(0, 43.1), Vector2(0, 1)],
	[Vector2(-26.6, -40.6), Vector2(-0.707, -0.707)], [Vector2(-26.6, 40.6), Vector2(-0.707, 0.707)],
	[Vector2(26.6, -40.6), Vector2(0.707, -0.707)], [Vector2(26.6, 40.6), Vector2(0.707, 0.707)],
]


func _spots() -> Array:
	# [hover position, point lit, cone angle, energy, light colour, visible beam]
	var spots := []
	for sx in [-1.0, 1.0]:      # four high floodlights over the pitch
		for sz in [-1.0, 1.0]:
			spots.append([Vector3(sx * 20.0, PITCH_HEIGHT, sz * 22.0), Vector3(sx * 8.0, 0.0, sz * 17.0), 55.0, 5.0, PITCH_LIGHT, true])
	for island in ISLANDS:      # one above each island, a little towards the pitch
		var centre: Vector2 = island[0]
		var hover: Vector2 = centre - island[1] * 5.0
		spots.append([Vector3(hover.x, STAND_HEIGHT, hover.y), Vector3(centre.x, 5.5, centre.y), 55.0, 9.0, STAND_LIGHT, true])
	return spots

const BEAM_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled;
uniform float strength = 0.0;
uniform float height = 10.0;
varying float h;
void vertex() {
	h = VERTEX.y / height + 0.5;   // 1 at the lamp, 0 at the far end
}
void fragment() {
	float edge = pow(abs(dot(normalize(NORMAL), normalize(VIEW))), 2.0);   // soft sides
	ALBEDO = vec3(1.0, 0.92, 0.78);
	ALPHA = strength * edge * h * h;
}
"""

var day_night: Node            # its `night` value runs from 0 (day) to 1 (night)
var _drones: Array = []        # [root, lamp, rotors, hover position, light energy]
var _beam_material: ShaderMaterial
var _time := 0.0


func _ready() -> void:
	var shader := Shader.new()
	shader.code = BEAM_SHADER
	_beam_material = ShaderMaterial.new()
	_beam_material.shader = shader
	for spot in _spots():
		_add_drone(spot[0], spot[1], spot[2], spot[3], spot[4], spot[5])
	_process(0.0)


func _add_drone(pos: Vector3, target: Vector3, angle: float, energy: float, color: Color, beam: bool) -> void:
	var root := Node3D.new()
	add_child(root)
	var model: Node3D = DRONE.instantiate()
	model.scale = Vector3.ONE * 0.9
	root.add_child(model)
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# the pivot's -Z points at the lit spot
	var pivot := Node3D.new()
	pivot.position = Vector3(0, -0.55, 0)
	pivot.basis = Basis.looking_at(target - pos, Vector3.UP)
	root.add_child(pivot)
	var lamp := SpotLight3D.new()
	lamp.light_color = color
	lamp.spot_range = 45.0
	lamp.spot_angle = angle
	lamp.spot_attenuation = 0.6
	lamp.spot_angle_attenuation = 1.4
	lamp.shadow_enabled = false    # this many shadow maps would cost too much
	pivot.add_child(lamp)

	if beam:
		var cone := CylinderMesh.new()
		cone.top_radius = 0.3
		cone.bottom_radius = 6.0 if target.y < 1.0 else 5.0
		cone.height = pos.distance_to(target) * 0.9
		cone.cap_top = false
		cone.cap_bottom = false
		var shaft := MeshInstance3D.new()
		shaft.mesh = cone
		shaft.material_override = _beam_material
		shaft.rotation.x = PI / 2.0
		shaft.position.z = -cone.height / 2.0
		shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pivot.add_child(shaft)
		_beam_material.set_shader_parameter("height", cone.height)

	var rotors := model.find_children("rotor_*", "MeshInstance3D", true, false)
	_drones.append([root, lamp, rotors, pos, energy])


func _process(delta: float) -> void:
	_time += delta
	var night: float = day_night.night
	visible = night > 0.01
	if not visible:
		return
	_beam_material.set_shader_parameter("strength", 0.11 * night)
	var climb := pow(1.0 - night, 2.0) * 16.0   # they arrive from above
	for i in _drones.size():
		var d: Array = _drones[i]
		var bob := sin(_time * 1.6 + i * 1.3) * 0.18
		d[0].position = d[3] + Vector3(0.0, climb + bob, 0.0)
		d[1].light_energy = d[4] * night
		for rotor in d[2]:
			rotor.rotate_y(delta * 38.0)
