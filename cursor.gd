extends RefCounted
# Custom "Sky Arena" mouse pointer, drawn in code (no image file needed).

const SHAPE := [Vector2(3, 3), Vector2(3, 33), Vector2(11, 26), Vector2(17, 39),
	Vector2(24, 36), Vector2(18, 23), Vector2(29, 23)]


static func apply(tree: SceneTree) -> void:
	var arrow := _draw(Color(1.0, 0.97, 0.92), Color(1.0, 0.66, 0.40))
	var hand := _draw(Color(0.85, 1.0, 0.93), Color(0.20, 0.82, 0.62))
	Input.set_custom_mouse_cursor(arrow, Input.CURSOR_ARROW, Vector2(3, 3))
	Input.set_custom_mouse_cursor(hand, Input.CURSOR_POINTING_HAND, Vector2(3, 3))
	# every button gets the green pointer
	tree.node_added.connect(func(node: Node) -> void:
		if node is BaseButton:
			node.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND)


static func _draw(top: Color, bottom: Color) -> Image:
	var poly := PackedVector2Array(SHAPE)
	var img := Image.create(36, 46, false, Image.FORMAT_RGBA8)
	var ink := Color(0.16, 0.09, 0.18)
	for y in 46:
		for x in 36:
			var sum := Color(0, 0, 0, 0)
			var alpha := 0.0
			for sy in 3:   # 3x3 samples per pixel for smooth edges
				for sx in 3:
					var p := Vector2(x + (sx + 0.5) / 3.0, y + (sy + 0.5) / 3.0)
					var c := Color(0, 0, 0, 0)
					if Geometry2D.is_point_in_polygon(p, poly):
						c = top.lerp(bottom, clampf((p.y - 3.0) / 34.0, 0.0, 1.0))
						if _edge(p) < 2.2:
							c = ink
					elif _edge(p) < 1.0:
						c = ink
					elif Geometry2D.is_point_in_polygon(p - Vector2(2, 3), poly):
						c = Color(0, 0, 0, 0.3)   # soft drop shadow
					sum += Color(c.r * c.a, c.g * c.a, c.b * c.a, 0)
					alpha += c.a
			if alpha > 0.0:
				img.set_pixel(x, y, Color(sum.r / alpha, sum.g / alpha, sum.b / alpha, alpha / 9.0))
	return img


static func _edge(p: Vector2) -> float:
	var best := 1000.0
	for i in SHAPE.size():
		var q := Geometry2D.get_closest_point_to_segment(p, SHAPE[i], SHAPE[(i + 1) % SHAPE.size()])
		best = minf(best, p.distance_to(q))
	return best
