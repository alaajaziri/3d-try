extends RefCounted
# "Sky Arena" glass UI toolkit: frosted panels, pill buttons, selector cards, scoreboard, stamina tab.
# Use it from other scripts with:  const GLASS := preload("res://glass_ui.gd")  ->  GLASS.GlassPanel.new()


class Pastel:
	const NAVY := Color(0.15, 0.18, 0.36)
	const MUTED := Color(0.42, 0.45, 0.62)
	const SOFT := Color(0.56, 0.58, 0.74)
	const BLUE := Color(0.33, 0.55, 0.92)
	const BLUE_DEEP := Color(0.2, 0.4, 0.78)
	const ORANGE := Color(0.96, 0.58, 0.28)
	const ORANGE_DEEP := Color(0.86, 0.43, 0.15)
	const MINT := Color(0.52, 0.93, 0.8)
	const TEAL := Color(0.35, 0.82, 0.8)
	const CORAL := Color(0.92, 0.36, 0.34)
	const AQUA := Color(0.68, 0.93, 0.96)
	const LILAC := Color(0.85, 0.79, 0.98)
	const GOLD := Color(1.0, 0.77, 0.3)

	static var _fonts := {}
	static var _frost_shader: Shader

	static func font(weight: int = 600, spacing: int = 0) -> Font:
		var key := weight * 100 + spacing
		if _fonts.has(key):
			return _fonts[key]
		var sys := SystemFont.new()
		sys.font_names = PackedStringArray(["Outfit", "Poppins", "Nunito", "Segoe UI Variable Display", "Segoe UI", "Arial"])
		sys.font_weight = weight
		var fv := FontVariation.new()
		fv.base_font = sys
		fv.spacing_glyph = spacing
		_fonts[key] = fv
		return fv

	static func frost_shader() -> Shader:
		if _frost_shader == null:
			_frost_shader = load("res://glass_frost.gdshader") as Shader
		return _frost_shader

	static func label(text: String, size: int, color: Color, weight: int = 600, spacing: int = 0, align: int = 0) -> Label:
		var l := Label.new()
		l.text = text
		l.horizontal_alignment = align
		l.add_theme_font_override("font", font(weight, spacing))
		l.add_theme_font_size_override("font_size", size)
		l.add_theme_color_override("font_color", color)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return l

	static func round_points(r: Rect2, radius: float, seg: int = 8) -> PackedVector2Array:
		var pts := PackedVector2Array()
		radius = minf(radius, minf(r.size.x, r.size.y) * 0.5)
		var centers: Array = [
			Vector2(r.end.x - radius, r.position.y + radius),
			Vector2(r.end.x - radius, r.end.y - radius),
			Vector2(r.position.x + radius, r.end.y - radius),
			Vector2(r.position.x + radius, r.position.y + radius)]
		var starts: Array = [-PI / 2.0, 0.0, PI / 2.0, PI]
		for k in range(4):
			for i in range(seg + 1):
				var a: float = float(starts[k]) + (PI / 2.0) * float(i) / float(seg)
				pts.append(centers[k] + Vector2(cos(a), sin(a)) * radius)
		return pts

	static func fill_round(ci: CanvasItem, r: Rect2, radius: float, c0: Color, c1: Color = Color(0, 0, 0, 0), gradient: bool = false, vertical: bool = false) -> void:
		var pts := round_points(r, radius)
		if not gradient:
			ci.draw_colored_polygon(pts, c0)
			return
		var cols := PackedColorArray()
		for p in pts:
			var t := (p.y - r.position.y) / maxf(r.size.y, 1.0) if vertical else (p.x - r.position.x) / maxf(r.size.x, 1.0)
			cols.append(c0.lerp(c1, clampf(t, 0.0, 1.0)))
		ci.draw_polygon(pts, cols)

	static func stroke_round(ci: CanvasItem, r: Rect2, radius: float, color: Color, width: float = 1.5) -> void:
		var pts := round_points(r, radius)
		pts.append(pts[0])
		ci.draw_polyline(pts, color, width, true)

	static func rounded_poly(pts: PackedVector2Array, radius: float) -> PackedVector2Array:
		# Rounds the corners of a simple polygon (outside corners first, then inside ones).
		var a := Geometry2D.offset_polygon(pts, -radius, Geometry2D.JOIN_ROUND)
		if a.is_empty():
			return pts
		var b := Geometry2D.offset_polygon(a[0], radius * 2.0, Geometry2D.JOIN_ROUND)
		if b.is_empty():
			return a[0]
		var c := Geometry2D.offset_polygon(b[0], -radius, Geometry2D.JOIN_ROUND)
		return c[0] if not c.is_empty() else b[0]

	static func draw_icon(ci: CanvasItem, kind: String, c: Vector2, s: float, col: Color, col2: Color = Color(1, 1, 1)) -> void:
		match kind:
			"ball":
				ci.draw_circle(c, s, col2)
				var pent := PackedVector2Array()
				for i in range(5):
					var a := -PI / 2.0 + TAU * float(i) / 5.0
					pent.append(c + Vector2(cos(a), sin(a)) * s * 0.42)
				ci.draw_colored_polygon(pent, col)
				for i in range(5):
					var a2 := -PI / 2.0 + TAU * float(i) / 5.0
					ci.draw_line(c + Vector2(cos(a2), sin(a2)) * s * 0.42, c + Vector2(cos(a2), sin(a2)) * s * 0.95, col, maxf(1.0, s * 0.09), true)
				ci.draw_arc(c, s, 0.0, TAU, 32, col, maxf(1.2, s * 0.1), true)
			"moon":
				var big_r := s
				var d := s * 0.5
				var r := s * 0.86
				var phi := -0.7
				var al := acos(clampf((big_r * big_r + d * d - r * r) / (2.0 * big_r * d), -1.0, 1.0))
				var be := acos(clampf((r * r + d * d - big_r * big_r) / (2.0 * r * d), -1.0, 1.0))
				var inner_c := c + Vector2(cos(phi), sin(phi)) * d
				var pts := PackedVector2Array()
				var n := 20
				for i in range(n + 1):
					var a3 := phi + al + (TAU - 2.0 * al) * float(i) / float(n)
					pts.append(c + Vector2(cos(a3), sin(a3)) * big_r)
				for i in range(n + 1):
					var a4 := phi + PI + be - 2.0 * be * float(i) / float(n)
					pts.append(inner_c + Vector2(cos(a4), sin(a4)) * r)
				ci.draw_colored_polygon(pts, col)
				var sp := c + Vector2(s * 0.95, -s * 0.8)
				ci.draw_line(sp + Vector2(-s * 0.28, 0), sp + Vector2(s * 0.28, 0), col, 1.6, true)
				ci.draw_line(sp + Vector2(0, -s * 0.28), sp + Vector2(0, s * 0.28), col, 1.6, true)
			"shield":
				var sh := PackedVector2Array([
					c + Vector2(-0.8, -0.85) * s, c + Vector2(0.8, -0.85) * s, c + Vector2(0.8, 0.1) * s,
					c + Vector2(0.0, 1.0) * s, c + Vector2(-0.8, 0.1) * s])
				ci.draw_colored_polygon(Pastel.rounded_poly(sh, s * 0.18), col)
				var inner := PackedVector2Array([
					c + Vector2(-0.4, -0.45) * s, c + Vector2(0.4, -0.45) * s, c + Vector2(0.4, 0.05) * s,
					c + Vector2(0.0, 0.55) * s, c + Vector2(-0.4, 0.05) * s])
				ci.draw_colored_polygon(inner, col2)
			"noshield":
				ci.draw_arc(c, s * 0.85, 0.0, TAU, 28, col, maxf(1.6, s * 0.14), true)
				ci.draw_line(c + Vector2(-0.6, 0.6) * s, c + Vector2(0.6, -0.6) * s, col, maxf(1.6, s * 0.14), true)
			"crown":
				var cr := PackedVector2Array([
					c + Vector2(-1.0, 0.6) * s, c + Vector2(-1.0, -0.45) * s, c + Vector2(-0.5, 0.1) * s,
					c + Vector2(0.0, -0.75) * s, c + Vector2(0.5, 0.1) * s, c + Vector2(1.0, -0.45) * s,
					c + Vector2(1.0, 0.6) * s])
				ci.draw_colored_polygon(cr, col)
			"bolt":
				var bo := PackedVector2Array([
					c + Vector2(0.2, -1.0) * s, c + Vector2(-0.6, 0.15) * s, c + Vector2(-0.05, 0.15) * s,
					c + Vector2(-0.2, 1.0) * s, c + Vector2(0.6, -0.2) * s, c + Vector2(0.05, -0.2) * s])
				ci.draw_colored_polygon(bo, col)


class Frost extends ColorRect:
	const SHADOW_PAD := 40.0

	func _init(p_radius: float = 28.0, tint: Color = Color(1, 1, 1, 0.4), tint2: Color = Color(0.93, 0.9, 1.0, 0.3), shadow_alpha: float = 0.28, blur: float = 3.0) -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		color = Color.WHITE
		var m := ShaderMaterial.new()
		m.shader = Pastel.frost_shader()
		m.set_shader_parameter("radius", p_radius)
		m.set_shader_parameter("pad", SHADOW_PAD)
		m.set_shader_parameter("blur_lod", blur)
		m.set_shader_parameter("tint", tint)
		m.set_shader_parameter("tint_bottom", tint2)
		m.set_shader_parameter("shadow_color", Color(0.45, 0.35, 0.7, shadow_alpha))
		material = m

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED and material != null:
			(material as ShaderMaterial).set_shader_parameter("rect_size", size)


class GlassPanel extends Control:
	# A frosted panel. Put your layout node into `body` (it has the padding built in).
	var body: MarginContainer
	var frost: Frost

	func _init(p_radius: float = 28.0, pad: int = 22, tint: Color = Color(1, 1, 1, 0.4), tint2: Color = Color(0.93, 0.9, 1.0, 0.3), shadow_alpha: float = 0.28) -> void:
		frost = Frost.new(p_radius, tint, tint2, shadow_alpha)
		add_child(frost)
		frost.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		frost.offset_left = -Frost.SHADOW_PAD
		frost.offset_top = -Frost.SHADOW_PAD
		frost.offset_right = Frost.SHADOW_PAD
		frost.offset_bottom = Frost.SHADOW_PAD
		body = MarginContainer.new()
		body.mouse_filter = Control.MOUSE_FILTER_PASS
		for side in ["left", "top", "right", "bottom"]:
			body.add_theme_constant_override("margin_" + side, pad)
		add_child(body)
		body.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		body.minimum_size_changed.connect(update_minimum_size)

	func set_pad(left: int, top: int, right: int, bottom: int) -> void:
		body.add_theme_constant_override("margin_left", left)
		body.add_theme_constant_override("margin_top", top)
		body.add_theme_constant_override("margin_right", right)
		body.add_theme_constant_override("margin_bottom", bottom)

	func _get_minimum_size() -> Vector2:
		return body.get_combined_minimum_size() if body != null else Vector2.ZERO


class PillButton extends Control:
	# kinds: primary (aqua -> lilac), mint, blue, orange, outline, text
	signal pressed
	var text := "":
		set(v):
			text = v
			queue_redraw()
	var kind := "outline"
	var icon := ""
	var font_size := 22
	var tracking := 1
	var text_color := Color(0, 0, 0, 0)   # alpha 0 = use the kind's own color
	var hovered := false
	var down := false
	var disabled := false:
		set(v):
			disabled = v
			mouse_default_cursor_shape = Control.CURSOR_ARROW if v else Control.CURSOR_POINTING_HAND
			queue_redraw()

	func _init(p_text: String = "", p_kind: String = "outline", p_size: int = 22, p_icon: String = "") -> void:
		text = p_text
		kind = p_kind
		font_size = p_size
		icon = p_icon
		custom_minimum_size = Vector2(0, roundf(float(p_size) * 2.2))
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		focus_mode = Control.FOCUS_NONE

	func _ready() -> void:
		mouse_entered.connect(func(): hovered = true; queue_redraw())
		mouse_exited.connect(func(): hovered = false; down = false; queue_redraw())

	func _gui_input(event: InputEvent) -> void:
		if disabled:
			return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				down = true
				queue_redraw()
			else:
				var was_down := down
				down = false
				queue_redraw()
				if was_down and Rect2(Vector2.ZERO, size).has_point(event.position):
					pressed.emit()
			accept_event()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		if down and not disabled:
			r = r.grow(-1.5)
		var rad := r.size.y * 0.5
		var fade := 0.45 if disabled else 1.0
		var c0 := Color(1, 1, 1, 0.0)
		var c1 := c0
		var tc := Pastel.NAVY
		var border := Color(1, 1, 1, 0.9)
		var glow := false
		match kind:
			"primary":
				c0 = Pastel.AQUA
				c1 = Pastel.LILAC
				glow = true
			"mint":
				c0 = Color(0.6, 0.95, 0.82)
				c1 = Color(0.45, 0.88, 0.8)
				tc = Color(0.06, 0.3, 0.27)
				glow = true
			"blue":
				c0 = Color(0.76, 0.92, 1.0)
				c1 = Color(0.8, 0.84, 1.0)
				tc = Pastel.BLUE_DEEP
				glow = true
			"orange":
				c0 = Color(1.0, 0.88, 0.76)
				c1 = Color(1.0, 0.82, 0.84)
				tc = Pastel.ORANGE_DEEP
				glow = true
			"outline":
				c0 = Color(1, 1, 1, 0.22)
				c1 = c0
			"text":
				border = Color(1, 1, 1, 0.0)
		if text_color.a > 0.0:
			tc = text_color
		if hovered and not disabled:
			c0 = c0.lerp(Color(1, 1, 1, maxf(c0.a, 0.5)), 0.28)
			c1 = c1.lerp(Color(1, 1, 1, maxf(c1.a, 0.5)), 0.28)
		c0.a *= fade
		c1.a *= fade
		tc.a *= fade
		border.a *= fade
		if glow:
			for i in range(4):
				var g := float(i) * 3.0
				Pastel.fill_round(self, Rect2(r.position + Vector2(0, 6.0), r.size).grow(g), rad + g, Color(c0.r * 0.85, c0.g * 0.85, c0.b * 0.95, 0.07 * fade))
		if c0.a > 0.0:
			Pastel.fill_round(self, r, rad, c0, c1, true)
			if glow:
				Pastel.fill_round(self, Rect2(r.position + Vector2(rad * 0.5, 2.0), Vector2(r.size.x - rad, r.size.y * 0.42)), rad * 0.6, Color(1, 1, 1, 0.22 * fade), Color(1, 1, 1, 0.0), true, true)
		if border.a > 0.0:
			Pastel.stroke_round(self, r, rad, border, 1.6)
		var f := Pastel.font(700, tracking)
		var ts := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var icon_w := 0.0
		if icon != "":
			icon_w = float(font_size) * 1.25 + 10.0
		var x0 := (r.size.x - ts.x - icon_w) * 0.5 + r.position.x
		var base := r.position.y + (r.size.y - (f.get_ascent(font_size) + f.get_descent(font_size))) * 0.5 + f.get_ascent(font_size)
		if icon != "":
			Pastel.draw_icon(self, icon, Vector2(x0 + float(font_size) * 0.6, r.position.y + r.size.y * 0.5), float(font_size) * 0.62, Color(tc.r, tc.g, tc.b, tc.a), Color(1, 1, 1, fade))
		draw_string(f, Vector2(x0 + icon_w, base), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, tc)


class Selector extends Control:
	# "<  value  >" card. The (hidden) OptionButton still holds the real choice.
	signal changed
	var caption := ""
	var option: OptionButton
	var hover_side := 0

	func _init(p_caption: String, p_option: OptionButton) -> void:
		caption = p_caption
		option = p_option
		custom_minimum_size = Vector2(0, 100)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		option.hide()
		add_child(option)

	func _ready() -> void:
		mouse_exited.connect(func(): hover_side = 0; queue_redraw())

	func step(dir: int) -> void:
		var idx := posmod(option.selected + dir, option.item_count)
		option.select(idx)
		option.item_selected.emit(idx)
		changed.emit()
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			var side := -1 if event.position.x < size.x * 0.5 else 1
			if side != hover_side:
				hover_side = side
				queue_redraw()
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			step(-1 if event.position.x < size.x * 0.5 else 1)
			accept_event()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var lift := 0.12 if hover_side != 0 else 0.0
		Pastel.fill_round(self, r, 24.0, Color(1, 1, 1, 0.62 + lift), Color(1, 1, 1, 0.42 + lift), true, true)
		Pastel.stroke_round(self, r, 24.0, Color(1, 1, 1, 0.95), 1.6)
		var cf := Pastel.font(600, 3)
		draw_string(cf, Vector2(0, size.y * 0.33), caption, HORIZONTAL_ALIGNMENT_CENTER, size.x, 15, Pastel.MUTED)
		var vf := Pastel.font(700, 0)
		draw_string(vf, Vector2(0, size.y * 0.72), option.get_item_text(option.selected), HORIZONTAL_ALIGNMENT_CENTER, size.x, 33, Pastel.NAVY)
		for side in [-1, 1]:
			var cx := 36.0 if side < 0 else size.x - 36.0
			var cy := size.y * 0.5
			var col := Pastel.NAVY if hover_side == side else Pastel.SOFT
			var dx := -6.0 * float(side)
			draw_polyline(PackedVector2Array([Vector2(cx - dx, cy - 11.0), Vector2(cx + dx, cy), Vector2(cx - dx, cy + 11.0)]), col, 2.8, true)


class ScoreBoard extends Control:
	# Trapezoid scoreboard (top centre). Exposes the four labels the match code updates.
	var blue_label: Label
	var orange_label: Label
	var clock_label: Label
	var rule_label: Label
	var outline := PackedVector2Array()
	var blue_tab := PackedVector2Array()
	var orange_tab := PackedVector2Array()
	const W := 664.0
	const H := 128.0

	func _init() -> void:
		custom_minimum_size = Vector2(W, H)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		outline = Pastel.rounded_poly(PackedVector2Array([
			Vector2(0, 0), Vector2(W, 0), Vector2(W - 30, 66), Vector2(W - 219, 66),
			Vector2(W - 239, 126), Vector2(239, 126), Vector2(219, 66), Vector2(30, 66)]), 12.0)
		blue_tab = Pastel.rounded_poly(PackedVector2Array([
			Vector2(34, 18), Vector2(248, 18), Vector2(234, 84), Vector2(34, 84)]), 12.0)
		orange_tab = Pastel.rounded_poly(PackedVector2Array([
			Vector2(W - 248, 18), Vector2(W - 34, 18), Vector2(W - 34, 84), Vector2(W - 234, 84)]), 12.0)
		blue_label = _text_label("0", 46, Pastel.BLUE_DEEP, Rect2(146, 18, 92, 66), 800)
		orange_label = _text_label("0", 46, Pastel.ORANGE_DEEP, Rect2(W - 238, 18, 92, 66), 800)
		_text_label("BLUE", 20, Pastel.BLUE, Rect2(40, 18, 110, 66), 700, 2)
		_text_label("ORANGE", 20, Pastel.ORANGE, Rect2(W - 150, 18, 110, 66), 700, 2)
		clock_label = _text_label("00:00", 44, Pastel.NAVY, Rect2(226, 20, W - 452, 58), 800)
		rule_label = _text_label("", 15, Pastel.MUTED, Rect2(226, 74, W - 452, 24), 600, 2)

	func _text_label(t: String, fs: int, col: Color, rect: Rect2, weight: int, spacing: int = 0) -> Label:
		var l := Pastel.label(t, fs, col, weight, spacing, HORIZONTAL_ALIGNMENT_CENTER)
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.position = rect.position
		l.size = rect.size
		add_child(l)
		return l

	func _draw() -> void:
		for i in range(4):
			var g := float(i) * 3.0
			var grown := Geometry2D.offset_polygon(outline, g, Geometry2D.JOIN_ROUND)
			if not grown.is_empty():
				draw_colored_polygon(grown[0], Color(0.45, 0.35, 0.7, 0.05))
		draw_colored_polygon(outline, Color(1, 1, 1, 0.78))
		var closed := outline.duplicate()
		closed.append(outline[0])
		draw_polyline(closed, Color.WHITE, 2.5, true)
		draw_colored_polygon(blue_tab, Color(0.7, 0.85, 1.0, 0.9))
		draw_colored_polygon(orange_tab, Color(1.0, 0.85, 0.74, 0.91))
		var bc := blue_tab.duplicate()
		bc.append(blue_tab[0])
		draw_polyline(bc, Color.WHITE, 1.9, true)
		var oc := orange_tab.duplicate()
		oc.append(orange_tab[0])
		draw_polyline(oc, Color.WHITE, 1.9, true)
		var mx := W * 0.5
		draw_line(Vector2(mx - 54, 112), Vector2(mx - 20, 112), Color(0.6, 0.62, 0.8, 0.55), 2.0, true)
		draw_line(Vector2(mx + 20, 112), Vector2(mx + 54, 112), Color(0.6, 0.62, 0.8, 0.55), 2.0, true)
		Pastel.draw_icon(self, "moon", Vector2(mx - 2, 112), 7.0, Color(0.6, 0.62, 0.82))


class StaminaTab extends Control:
	# Bottom-centre trapezoid with a labelled bar. `bar` and `fill` are what the player code updates.
	var bar: ProgressBar
	var fill: StyleBoxFlat
	var caption := ""
	var trapezoid := true
	var outline := PackedVector2Array()
	var icon := "bolt"

	func _init(p_caption: String, p_trapezoid: bool = true, p_width: float = 480.0, p_height: float = 58.0, p_icon: String = "bolt") -> void:
		caption = p_caption
		trapezoid = p_trapezoid
		icon = p_icon
		custom_minimum_size = Vector2(p_width, p_height)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar = ProgressBar.new()
		bar.show_percentage = false
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var back := StyleBoxFlat.new()
		back.bg_color = Color(1, 1, 1, 0.55)
		back.border_color = Color(1, 1, 1, 0.9)
		back.set_border_width_all(1)
		back.set_corner_radius_all(9)
		fill = StyleBoxFlat.new()
		fill.bg_color = Pastel.TEAL
		fill.set_corner_radius_all(9)
		bar.add_theme_stylebox_override("background", back)
		bar.add_theme_stylebox_override("fill", fill)
		add_child(bar)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			bar.position = Vector2(size.x * 0.30, size.y * 0.5 - (7.0 if trapezoid else 8.0) + (6.0 if trapezoid else 0.0))
			bar.size = Vector2(size.x * 0.52, 16.0)
			if trapezoid:
				outline = Pastel.rounded_poly(PackedVector2Array([
					Vector2(0, size.y + 24.0), Vector2(size.x, size.y + 24.0), Vector2(size.x - 40.0, 0), Vector2(40.0, 0)]), 14.0)

	func _draw() -> void:
		if trapezoid and not outline.is_empty():
			draw_colored_polygon(outline, Color(1, 1, 1, 0.58))
			var closed := outline.duplicate()
			closed.append(outline[0])
			draw_polyline(closed, Color(1, 1, 1, 0.95), 1.8, true)
		else:
			Pastel.fill_round(self, Rect2(Vector2.ZERO, size), size.y * 0.5, Color(1, 1, 1, 0.5))
			Pastel.stroke_round(self, Rect2(Vector2.ZERO, size), size.y * 0.5, Color(1, 1, 1, 0.9), 1.5)
		var f := Pastel.font(700, 2)
		var cy := size.y * 0.5 + (6.0 if trapezoid else 0.0)
		draw_string(f, Vector2(size.x * 0.10, cy + 5.0), caption, HORIZONTAL_ALIGNMENT_LEFT, size.x * 0.2, 15, Pastel.MUTED)
		Pastel.draw_icon(self, icon, Vector2(size.x * 0.90, cy), 9.0, Pastel.TEAL)


class IconRect extends Control:
	# A small drawn icon (ball, moon, shield, noshield, crown, bolt) that can sit in any layout.
	var kind := ""
	var color := Color.WHITE
	var color2 := Color(1, 1, 1)
	var radius := 12.0

	func _init(p_kind: String, p_size: float, p_color: Color, p_color2: Color = Color(1, 1, 1)) -> void:
		kind = p_kind
		color = p_color
		color2 = p_color2
		radius = p_size * 0.5
		custom_minimum_size = Vector2(p_size, p_size)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func _draw() -> void:
		Pastel.draw_icon(self, kind, size * 0.5, radius * 0.85, color, color2)
