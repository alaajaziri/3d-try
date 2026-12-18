extends RefCounted
# Custom-drawn menu widgets: square frames, thin lines, corner marks.

static func make_font(weight: int = 500, spacing: int = 2) -> Font:
	var sys := SystemFont.new()
	sys.font_names = PackedStringArray(["Bahnschrift", "Agency FB", "Segoe UI", "Arial"])
	sys.font_weight = weight
	var fv := FontVariation.new()
	fv.base_font = sys
	fv.spacing_glyph = spacing
	return fv


class ArrowBox extends Control:
	signal pressed
	signal hover_changed
	var direction := 1
	var hovered := false
	var active := false

	func _init(p_direction: int = 1) -> void:
		direction = p_direction
		custom_minimum_size = Vector2(64, 64)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _ready() -> void:
		mouse_entered.connect(_set_hover.bind(true))
		mouse_exited.connect(_set_hover.bind(false))

	func _set_hover(value: bool) -> void:
		hovered = value
		hover_changed.emit()
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			pressed.emit()
			accept_event()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var c := size * 0.5
		var dir := float(direction)
		var col := Color.WHITE
		if active:
			r = r.grow(5.0)
			draw_rect(r, Color(1, 1, 1, 0.97))
			draw_rect(r.grow(-8.0), Color(0.08, 0.25, 0.7, 1.0), false, 3.0)
			col = Color(0.04, 0.1, 0.3)
		else:
			draw_rect(r, Color(1, 1, 1, 0.3), false, 3.0)
			draw_rect(r.grow(-9.0), Color(1, 1, 1, 0.3), false, 3.0)
		var pts := PackedVector2Array([
			c + Vector2(-dir * 6.0, -13.0),
			c + Vector2(dir * 7.0, 0.0),
			c + Vector2(-dir * 6.0, 13.0)])
		draw_polyline(pts, col, 5.0)


class Selector extends Control:
	signal changed
	var title := ""
	var items: Array = []
	var ids: Array = []
	var index := 0
	var font: Font
	var left_box: ArrowBox
	var right_box: ArrowBox

	func _init(p_title: String, p_items: Array, p_ids: Array, p_index: int, p_font: Font) -> void:
		title = p_title
		items = p_items
		ids = p_ids
		index = p_index
		font = p_font
		custom_minimum_size = Vector2(480, 104)

	func _ready() -> void:
		left_box = ArrowBox.new(-1)
		right_box = ArrowBox.new(1)
		add_child(left_box)
		add_child(right_box)
		left_box.pressed.connect(_step.bind(-1))
		right_box.pressed.connect(_step.bind(1))
		left_box.hover_changed.connect(_refresh_active)
		right_box.hover_changed.connect(_refresh_active)
		_layout()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			_layout()

	func _layout() -> void:
		if left_box == null:
			return
		left_box.position = Vector2(4, 12)
		left_box.size = Vector2(64, 64)
		right_box.position = Vector2(size.x - 68, 12)
		right_box.size = Vector2(64, 64)

	func _refresh_active() -> void:
		var any := left_box.hovered or right_box.hovered
		left_box.active = any
		right_box.active = any
		left_box.queue_redraw()
		right_box.queue_redraw()

	func _step(amount: int) -> void:
		index = posmod(index + amount, items.size())
		changed.emit()
		queue_redraw()

	func get_selected_id() -> int:
		return int(ids[index])

	func select(i: int) -> void:
		index = clampi(i, 0, items.size() - 1)
		queue_redraw()

	func _draw() -> void:
		var f: Font = font if font != null else ThemeDB.fallback_font
		draw_string(f, Vector2(0, 34), title, HORIZONTAL_ALIGNMENT_CENTER, size.x, 15, Color(1, 1, 1, 0.55))
		draw_string(f, Vector2(0, 66), str(items[index]), HORIZONTAL_ALIGNMENT_CENTER, size.x, 30, Color.WHITE)
		var ly := size.y - 8.0
		draw_line(Vector2(0, ly), Vector2(size.x, ly), Color(1, 1, 1, 0.9), 2.0)
		draw_rect(Rect2(-2, ly - 4, 8, 8), Color.WHITE)
		draw_rect(Rect2(size.x - 6, ly - 4, 8, 8), Color.WHITE)


class FancyButton extends Control:
	signal pressed
	var text := ""
	var primary := false
	var font: Font
	var font_size := 24
	var hovered := false

	func _init(p_text: String, p_primary: bool, p_font: Font) -> void:
		text = p_text
		primary = p_primary
		font = p_font
		custom_minimum_size = Vector2(480, 58)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _ready() -> void:
		mouse_entered.connect(_set_hover.bind(true))
		mouse_exited.connect(_set_hover.bind(false))

	func _set_hover(value: bool) -> void:
		hovered = value
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			pressed.emit()
			accept_event()

	func _draw() -> void:
		var f: Font = font if font != null else ThemeDB.fallback_font
		var r := Rect2(Vector2.ZERO, size)
		var fill := 0.0
		if primary:
			fill = 0.2
		if hovered:
			fill += 0.16
		if fill > 0.0:
			draw_rect(r, Color(1, 1, 1, fill))
		draw_rect(r.grow(-1.0), Color(1, 1, 1, 0.9), false, 2.0)
		draw_rect(r.grow(-7.0), Color(1, 1, 1, 0.5), false, 1.5)
		draw_rect(Rect2(-2, -2, 10, 10), Color.WHITE)
		draw_rect(Rect2(size.x - 8, size.y - 8, 10, 10), Color.WHITE)
		draw_string(f, Vector2(0, size.y * 0.5 + 9.0), text, HORIZONTAL_ALIGNMENT_CENTER, size.x, font_size, Color.WHITE)


class TitleBar extends Control:
	var text := ""
	var font: Font

	func _init(p_text: String, p_font: Font) -> void:
		text = p_text
		font = p_font
		custom_minimum_size = Vector2(480, 44)

	func _draw() -> void:
		var f: Font = font if font != null else ThemeDB.fallback_font
		var ts := 22
		var tw := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, ts).x
		var x0 := 36.0
		var pad := 24.0
		var x1 := x0 + tw + pad * 2.0
		var cy := size.y * 0.5
		var h := 34.0
		var pts := PackedVector2Array([
			Vector2(x0 + 10.0, cy - h * 0.5), Vector2(x1 - 10.0, cy - h * 0.5),
			Vector2(x1, cy), Vector2(x1 - 10.0, cy + h * 0.5),
			Vector2(x0 + 10.0, cy + h * 0.5), Vector2(x0, cy)])
		draw_line(Vector2(0, cy), Vector2(x0, cy), Color(1, 1, 1, 0.9), 2.0)
		draw_line(Vector2(x1, cy), Vector2(size.x, cy), Color(1, 1, 1, 0.9), 2.0)
		draw_rect(Rect2(size.x - 4, cy - 4, 8, 8), Color.WHITE)
		draw_rect(Rect2(-2, cy - 4, 8, 8), Color.WHITE)
		draw_colored_polygon(pts, Color(0.02, 0.05, 0.14, 1.0))
		var outline := pts.duplicate()
		outline.append(pts[0])
		draw_polyline(outline, Color.WHITE, 2.0)
		draw_string(f, Vector2(x0 + pad, cy + 8.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, ts, Color.WHITE)


class Rule extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(480, 14)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var ly := size.y * 0.5
		draw_line(Vector2(0, ly), Vector2(size.x, ly), Color(1, 1, 1, 0.9), 2.0)
		draw_rect(Rect2(-2, ly - 4, 8, 8), Color.WHITE)
		draw_rect(Rect2(size.x - 6, ly - 4, 8, 8), Color.WHITE)
