extends Node3D
# Aiming line for the lob: coral dashes along the predicted path and a ring where it lands.
# Only you can see it.

const DASH := 0.5    # length of a dash (metres)
const GAP := 0.4
const WIDTH := 0.13
const COLOR := Color(0.95, 0.16, 0.05)

var _mesh := ImmediateMesh.new()
var _ring: MeshInstance3D


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY   # the points are world positions
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = true
	var line := MeshInstance3D.new()
	line.mesh = _mesh
	line.material_override = mat
	line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(line)
	var torus := TorusMesh.new()
	torus.inner_radius = 0.7
	torus.outer_radius = 1.0
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.albedo_color = COLOR
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA   # drawn after the pitch
	ring_mat.render_priority = 2
	ring_mat.no_depth_test = true   # never hidden by the grass or players
	_ring = MeshInstance3D.new()
	_ring.mesh = torus
	_ring.material_override = ring_mat
	_ring.scale.y = 0.6
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring)
	hide()


func show_path(points: PackedVector3Array, lands: bool) -> void:
	_mesh.clear_surfaces()
	var cam := get_viewport().get_camera_3d()
	if cam == null or points.size() < 2:
		hide()
		return
	show()
	_ring.visible = lands
	_ring.global_position = Vector3(points[-1].x, 0.08, points[-1].z)
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var travelled := 0.0
	for i in points.size() - 1:
		var a := points[i]
		var b := points[i + 1]
		var length := a.distance_to(b)
		var done := 0.0
		while done < length - 0.001:
			var phase := fmod(travelled, DASH + GAP)
			var drawing := phase < DASH - 0.001
			var step := minf((DASH if drawing else DASH + GAP) - phase, length - done)
			step = maxf(step, 0.002)
			if drawing and travelled > 0.6:   # start a little ahead of the ball
				_quad(a.lerp(b, done / length), a.lerp(b, minf((done + step) / length, 1.0)), cam.global_position)
			done += step
			travelled += step
	_mesh.surface_add_vertex(Vector3.ZERO)   # an empty triangle, so the surface is never empty
	_mesh.surface_add_vertex(Vector3.ZERO)
	_mesh.surface_add_vertex(Vector3.ZERO)
	_mesh.surface_end()


func _quad(a: Vector3, b: Vector3, eye: Vector3) -> void:
	var side := (b - a).cross(eye - a)
	side = side.normalized() * WIDTH if side.length() > 0.0001 else Vector3.RIGHT * WIDTH
	for p: Vector3 in [a + side, a - side, b + side, b + side, a - side, b - side]:
		_mesh.surface_set_color(COLOR)
		_mesh.surface_add_vertex(p)
