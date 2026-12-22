extends Control
# Helps you find the ball. Local only: nothing is sent over the network.
#  - ball off screen: arrow at the screen edge, with the distance
#  - ball far away: small marker above it
#  - ball in the air: ring on the ground right under it

const COLOR := Color(1.0, 0.86, 0.25)
const OUTLINE := Color(0.08, 0.1, 0.25, 0.95)
const FAR_DISTANCE := 9.0   # metres before the marker above the ball appears
const AIR_HEIGHT := 0.9     # ball height before the ground ring appears
const SIDE := 70.0          # gap between the arrow and the screen edges
const TOP := 130.0          # stays under the scoreboard
const BOTTOM := 200.0       # stays above the stamina / power bars

var _ring: MeshInstance3D
var _show := false
var _off_screen := false
var _point := Vector2.ZERO
var _dir := Vector2.DOWN
var _distance := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var torus := TorusMesh.new()
	torus.inner_radius = 0.42
	torus.outer_radius = 0.56
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = COLOR
	_ring = MeshInstance3D.new()
	_ring.mesh = torus
	_ring.material_override = mat
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.visible = false
	add_child(_ring)


func _process(_delta: float) -> void:
	var main := get_tree().current_scene
	var ball: Node3D = main.get_node_or_null("Ball") if main != null else null
	var cam := get_viewport().get_camera_3d()
	_show = ball != null and cam != null and main.match_active and not main.match_over
	if not _show:
		_ring.visible = false
		queue_redraw()
		return

	var pos := ball.global_position
	_distance = cam.global_position.distance_to(pos)
	_update_ring(ball, pos)

	var above := pos + Vector3.UP * 0.75
	var screen := cam.unproject_position(above)
	_off_screen = cam.is_position_behind(pos) or not Rect2(Vector2.ZERO, size).has_point(cam.unproject_position(pos))
	if _off_screen:
		# direction to the ball as seen from the camera
		var local := cam.global_transform.affine_inverse() * pos
		_dir = Vector2(local.x, -local.y).normalized()
		if _dir == Vector2.ZERO:
			_dir = Vector2.DOWN
		var centre := size * 0.5
		var limit_x := centre.x - SIDE
		var limit_y := centre.y - (TOP if _dir.y < 0.0 else BOTTOM)
		var reach := minf(limit_x / maxf(absf(_dir.x), 0.001), limit_y / maxf(absf(_dir.y), 0.001))
		_point = centre + _dir * reach
	else:
		_point = screen
	queue_redraw()


func _update_ring(ball: Node3D, pos: Vector3) -> void:
	# look straight down for the ground (layer 1 = world)
	var query := PhysicsRayQueryParameters3D.create(pos, pos + Vector3.DOWN * 60.0, 1)
	var hit := ball.get_world_3d().direct_space_state.intersect_ray(query)
	_ring.visible = not hit.is_empty() and pos.y - hit.position.y > AIR_HEIGHT
	if _ring.visible:
		var height: float = pos.y - hit.position.y
		_ring.global_position = hit.position + Vector3.UP * 0.06
		# bigger ring = higher ball, it shrinks as the ball comes down
		var grow := clampf(1.0 + height * 0.12, 1.0, 2.2)
		_ring.scale = Vector3(grow, 1.0, grow)


func _draw() -> void:
	if not _show:
		return
	if _off_screen:
		var side := _dir.orthogonal()
		_triangle(_point + _dir * 26.0, _point - _dir * 10.0 + side * 18.0, _point - _dir * 10.0 - side * 18.0)
		_label(_point - _dir * 34.0, "%d m" % roundi(_distance))
	elif _distance > FAR_DISTANCE:
		_triangle(_point, _point + Vector2(-11, -16), _point + Vector2(11, -16))
		_label(_point + Vector2(0, -28), "%d m" % roundi(_distance))


func _triangle(a: Vector2, b: Vector2, c: Vector2) -> void:
	draw_colored_polygon(PackedVector2Array([a, b, c]), COLOR)
	draw_polyline(PackedVector2Array([a, b, c, a]), OUTLINE, 3.0, true)


func _label(centre: Vector2, text: String) -> void:
	var font := ThemeDB.fallback_font
	var at := centre + Vector2(-40, 6)
	draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_CENTER, 80, 18, 6, OUTLINE)
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_CENTER, 80, 18, COLOR)
