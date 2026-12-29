extends CanvasLayer
const PASTEL := preload("res://glass_ui.gd").Pastel
# Warns about close opponents you can't see: an arrow on the left, right or bottom (behind).
# Bigger = closer.

const RANGE := 14.0          # opponents closer than this (metres) get an arrow
const BEHIND_ANGLE := 135.0  # further round than this (degrees) counts as directly behind

var player: CharacterBody3D
var _canvas := Control.new()


func _ready() -> void:
	layer = 0
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	_canvas.draw.connect(_draw_arrows)


func _process(_delta: float) -> void:
	_canvas.queue_redraw()


func _draw_arrows() -> void:
	if player._settings_open or not player._match_is_active() or player._in_prematch():
		return
	var size := _canvas.size
	var center := size * 0.5
	var radius := minf(size.x, size.y) * 0.34
	var camera: Camera3D = player.camera
	var to_view: Transform3D = camera.global_transform.affine_inverse()
	# the closest hidden opponent on each side
	var closest := {}
	for p in player.get_parent().get_children():
		var team: String = p.team_name()
		if p == player or team == "" or team == player.team_name():
			continue
		var dist: float = player.global_position.distance_to(p.global_position)
		if dist > RANGE or _can_see(camera, p):
			continue
		var local: Vector3 = to_view * (p.global_position + Vector3.UP)
		var angle := rad_to_deg(atan2(local.x, -local.z))   # 0 = ahead, + = right
		var from := "BEHIND" if absf(angle) > BEHIND_ANGLE else ("RIGHT" if angle > 0.0 else "LEFT")
		if not closest.has(from) or dist < float(closest[from]):
			closest[from] = dist
	for from in closest:
		_draw_arrow(center, radius, from, closest[from])


# true if any part of him (knees, chest or head) is on my screen
func _can_see(camera: Camera3D, enemy: Node3D) -> bool:
	for h in [0.4, 1.0, 1.6]:
		if camera.is_position_in_frustum(enemy.global_position + Vector3.UP * h):
			return true
	return false


func _draw_arrow(center: Vector2, radius: float, from: String, dist: float) -> void:
	# grows as he gets closer: 16 px far away, 42 px right next to you
	var near := clampf(1.0 - (dist - 1.5) / (RANGE - 1.5), 0.0, 1.0)
	var s := lerpf(16.0, 42.0, near)
	var out: Vector2 = {"LEFT": Vector2.LEFT, "RIGHT": Vector2.RIGHT, "BEHIND": Vector2.DOWN}[from]
	var side := out.orthogonal()
	var base := center + out * radius
	# chunky rounded arrow, like the game's toy buttons: lip, cream rim, red face
	var shape := PackedVector2Array([base + out * s, base + side * s * 0.85 - out * s * 0.25,
		base + out * s * 0.08, base - side * s * 0.85 - out * s * 0.25])
	var face := PASTEL.rounded_poly(shape, s * 0.16)
	var lip := Transform2D(0.0, Vector2(0.0, 3.0 + s * 0.08)) * face
	_canvas.draw_colored_polygon(lip, PASTEL.LIP)
	_canvas.draw_colored_polygon(face, PASTEL.CORAL)
	var rim := face.duplicate()
	rim.append(rim[0])
	_canvas.draw_polyline(rim, PASTEL.CREAM, 2.0 + s * 0.06, true)
	# side and distance on a little cream pill, clear of the arrow
	var font_size := int(lerpf(13.0, 18.0, near))
	var at := base + (Vector2(0.0, -s * 0.25 - 22.0) if from == "BEHIND" else Vector2(0.0, s * 0.85 + 22.0))
	var pill := Rect2(at - Vector2(62.0, 13.0), Vector2(124.0, 26.0))
	PASTEL.fill_round(_canvas, Rect2(pill.position + Vector2(0.0, 3.0), pill.size), 13.0, PASTEL.LIP)
	PASTEL.fill_round(_canvas, pill, 13.0, PASTEL.CREAM)
	_canvas.draw_string(PASTEL.font(700), at + Vector2(-62.0, font_size * 0.36), "%s %dm" % [from, roundi(dist)],
		HORIZONTAL_ALIGNMENT_CENTER, 124.0, font_size, PASTEL.NAVY)
