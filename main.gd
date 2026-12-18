extends Node3D
# Main scene: menu (Host / Join) + builds the pitch, the ball and spawns the players.

const PLAYER_SCENE := preload("res://soccer_player.tscn")
const BALL_SCENE := preload("res://soccer_ball.tscn")
const BARRIER_SCENE := preload("res://metal_barrier__game_ready__4k.glb")

const PITCH_W := 42.0   # size on X
const PITCH_L := 70.0  # size on Z
const MARK := PITCH_L / 100.0  # scales the boxes, circle and spots with the pitch
const SFX_SCRIPT := preload("res://sfx.gd")
const READY_ROOM_SCRIPT := preload("res://ready_room.gd")
const GRASS_TUFTS := 60000                   # more = thicker grass, but slower
const CLOUD_WIND := Vector3(3.0, 0.0, 0.8)  # cloud speed in meters per second
const CLOUD_WRAP := 165.0

const UI_PANEL := Color(0.09, 0.12, 0.18, 0.93)
const UI_ACCENT := Color(0.18, 0.78, 0.42)
const UI_TEXT := Color(0.93, 0.96, 0.98)
const UI_MUTED := Color(0.62, 0.69, 0.78)
const UI_BLUE := Color(0.35, 0.62, 1.0)
const UI_ORANGE := Color(1.0, 0.6, 0.2)

const CONTROLS_TEXT := "WASD move | Shift sprint | Space jump | E slide tackle\nLeft click: pass | Right click: lob | Middle click: pop up\nHold X / C while kicking: curve left / right\nR: reset ball | M: mute | Esc: free mouse | F11: fullscreen | H: hide this panel"

var menu: Control
var menu_cam: Camera3D
var menu_orbit := 0.0
var scenery_built := false
var ip_edit: LineEdit
var status: Label
var hud: Label
var goal_banner: Label
var replay_button: Button
var lobby: Node
var hud_root: CanvasLayer
const LOBBY_SCRIPT := preload("res://lobby.gd")
var time_limit_option: OptionButton
var goal_limit_option: OptionButton
var hud_info := ""
var blue_score := 0
var orange_score := 0
var match_minutes := 10
var goal_limit := 5
var time_remaining := 0.0
var clock_sync_elapsed := 0.0
var match_active := false
var match_over := false
var goal_locked := false
var match_generation := 0
var announcement_tween: Tween
var players: Node3D
var local_player: Node3D
var cloud_layer: Node3D
var cloud_items: Array[Node3D] = []
var cloud_time := 0.0
var ui_theme: Theme
var info_panel: Control
var score_blue_label: Label
var score_orange_label: Label
var clock_label: Label
var goal_rule_label: Label
var world_nodes: Array[Node] = []
var world_built := false
var busy := false
var prematch := false          # true while everybody waits in the ready room
var ready_room: Node3D


func _ready() -> void:
	_build_scenery()
	_build_menu()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func _process(_delta: float) -> void:
	_update_clouds(_delta)
	if menu_cam != null and is_instance_valid(menu_cam):
		if menu != null and menu.visible:
			menu_orbit += _delta * 0.08
			menu_cam.position = Vector3(sin(menu_orbit) * 80.0, 30.0, cos(menu_orbit) * 80.0)
			menu_cam.look_at(Vector3(0.0, -2.0, 0.0))
			menu_cam.translate_object_local(Vector3(-16.0, 0.0, 0.0))  # pushes the arena to the right of the menu
		else:
			menu_cam.queue_free()  # game started: the player's camera takes over
			menu_cam = null
	if is_instance_valid(local_player) and is_instance_valid(cloud_layer):
		cloud_layer.global_position = Vector3(local_player.global_position.x, 0.0, local_player.global_position.z)
	if multiplayer.is_server() and match_active:
		time_remaining = maxf(0.0, time_remaining - _delta)
		clock_sync_elapsed += _delta
		if clock_sync_elapsed >= 1.0:
			clock_sync_elapsed = 0.0
			_sync_clock.rpc(time_remaining)
		if time_remaining <= 0.0:
			_finish_by_score()
	if hud != null and players != null:
		var goal_text := "No goal limit" if goal_limit == 0 else "First to %d" % goal_limit
		var round_state := "MATCH OVER" if match_over else goal_text
		hud.text = "%s\nPlayers: %d\n\n%s" % [hud_info, players.get_child_count(), CONTROLS_TEXT]
		if score_blue_label != null:
			score_blue_label.text = str(blue_score)
			score_orange_label.text = str(orange_score)
			clock_label.text = _format_clock(time_remaining)
			goal_rule_label.text = round_state


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_H and info_panel != null:
		info_panel.visible = not info_panel.visible
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F11:
		var is_fullscreen := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		if is_fullscreen:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


# ---------------------------------------------------------------- menu

func _get_ui_theme() -> Theme:
	if ui_theme == null:
		ui_theme = _make_ui_theme()
	return ui_theme


func _box_style(bg: Color, border: Color = Color(0, 0, 0, 0), border_w: int = 0, radius: int = 12, pad_h: int = 12, pad_v: int = 12) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	return sb


func _make_ui_theme() -> Theme:
	var t := Theme.new()
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Segoe UI", "Helvetica Neue", "Arial"])
	font.font_weight = 600
	t.default_font = font
	t.default_font_size = 18
	t.set_color("font_color", "Label", UI_TEXT)

	var normal := _box_style(Color(0.13, 0.17, 0.25), Color(1, 1, 1, 0.10), 1, 12, 18, 10)
	var hover := _box_style(Color(0.17, 0.24, 0.34), UI_ACCENT, 1, 12, 18, 10)
	var pressed := _box_style(Color(0.09, 0.13, 0.19), UI_ACCENT, 1, 12, 18, 10)
	var disabled := _box_style(Color(0.1, 0.12, 0.16, 0.6), Color(1, 1, 1, 0.05), 1, 12, 18, 10)
	for type_name in ["Button", "OptionButton"]:
		t.set_stylebox("normal", type_name, normal)
		t.set_stylebox("hover", type_name, hover)
		t.set_stylebox("pressed", type_name, pressed)
		t.set_stylebox("disabled", type_name, disabled)
		t.set_stylebox("focus", type_name, StyleBoxEmpty.new())
		t.set_color("font_color", type_name, UI_TEXT)
		t.set_color("font_hover_color", type_name, Color.WHITE)
		t.set_color("font_pressed_color", type_name, Color.WHITE)
		t.set_color("font_focus_color", type_name, UI_TEXT)
		t.set_font_size("font_size", type_name, 18)

	t.set_type_variation("PrimaryButton", "Button")
	t.set_stylebox("normal", "PrimaryButton", _box_style(UI_ACCENT, Color(0, 0, 0, 0), 0, 12, 18, 12))
	t.set_stylebox("hover", "PrimaryButton", _box_style(Color(0.3, 0.88, 0.54), Color(0, 0, 0, 0), 0, 12, 18, 12))
	t.set_stylebox("pressed", "PrimaryButton", _box_style(Color(0.12, 0.6, 0.32), Color(0, 0, 0, 0), 0, 12, 18, 12))
	t.set_color("font_color", "PrimaryButton", Color(0.03, 0.1, 0.05))
	t.set_color("font_hover_color", "PrimaryButton", Color(0.03, 0.1, 0.05))
	t.set_color("font_pressed_color", "PrimaryButton", Color(0.9, 1.0, 0.92))
	t.set_color("font_focus_color", "PrimaryButton", Color(0.03, 0.1, 0.05))

	t.set_stylebox("panel", "PopupMenu", _box_style(Color(0.08, 0.11, 0.17, 0.98), Color(1, 1, 1, 0.12), 1, 10, 6, 6))
	t.set_stylebox("hover", "PopupMenu", _box_style(Color(0.18, 0.46, 0.3, 0.9), Color(0, 0, 0, 0), 0, 6, 6, 4))
	t.set_color("font_color", "PopupMenu", UI_TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_constant("v_separation", "PopupMenu", 8)

	t.set_stylebox("normal", "LineEdit", _box_style(Color(0.06, 0.08, 0.13), Color(1, 1, 1, 0.12), 1, 10, 14, 10))
	t.set_stylebox("focus", "LineEdit", _box_style(Color(0.06, 0.08, 0.13), UI_ACCENT, 2, 10, 14, 10))
	t.set_color("font_color", "LineEdit", UI_TEXT)
	t.set_color("font_placeholder_color", "LineEdit", Color(0.5, 0.56, 0.65))
	t.set_color("caret_color", "LineEdit", UI_ACCENT)
	t.set_font_size("font_size", "LineEdit", 18)
	return t


func _section_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", UI_MUTED)
	return l


func _hud_label(text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.5))
	l.add_theme_constant_override("outline_size", 3)
	return l


func _spacer(height: float) -> Control:
	var s := Control.new()
	s.custom_minimum_size = Vector2(0, height)
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return s


const SETTINGS_PATH := "user://settings.cfg"


func _apply_fps_limit(limit: int) -> void:
	var vsync := limit == 1
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0 if vsync else limit


func _on_fps_selected(limit: int) -> void:
	_apply_fps_limit(limit)
	var config := ConfigFile.new()
	config.load(SETTINGS_PATH)
	config.set_value("video", "fps_limit", limit)
	config.save(SETTINGS_PATH)


# ---------------------------------------------------------------- floating island

func _island_ring_point(angle: float, half_w: float, half_l: float) -> Vector2:
	# Squarish rounded-rectangle outline, so the island follows the pitch shape.
	var c := cos(angle)
	var s := sin(angle)
	return Vector2(signf(c) * sqrt(absf(c)) * half_w, signf(s) * sqrt(absf(s)) * half_l)


func _island_face_color(ring: int, rng: RandomNumberGenerator) -> Color:
	var base: Color
	if ring == 0:
		base = Color(0.34, 0.58, 0.16)   # grassy lip
	elif ring == 1:
		base = Color(0.46, 0.34, 0.22)   # dirt band
	else:
		var k := clampf(float(ring - 2) / 3.0, 0.0, 1.0)
		base = Color(0.50, 0.55, 0.64).lerp(Color(0.30, 0.34, 0.46), k)   # rock, darker towards the tip
	var v := rng.randf_range(-0.05, 0.05)
	return Color(clampf(base.r + v, 0.0, 1.0), clampf(base.g + v, 0.0, 1.0), clampf(base.b + v, 0.0, 1.0))


func _island_tri(verts: Array, norms: Array, cols: Array, p0: Vector3, p1: Vector3, p2: Vector3, outward: Vector3, color: Color) -> void:
	# Flat-shaded triangle: its own normal, wound so the outside faces out.
	var out_dir := outward
	if out_dir == Vector3.ZERO:
		var cen := (p0 + p1 + p2) / 3.0
		out_dir = Vector3(cen.x, 0.0, cen.z)
	var n := (p2 - p0).cross(p1 - p0)
	if n.dot(out_dir) < 0.0:
		var tmp := p1
		p1 = p2
		p2 = tmp
		n = -n
	n = n.normalized()
	for p in [p0, p1, p2]:
		verts.append(p)
		norms.append(n)
		cols.append(color)


func _make_island_mesh(half_w: float, half_l: float, depth: float, rng_seed: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	var sides := 32
	var scales: Array[float] = [1.0, 0.97, 0.82, 0.62, 0.42, 0.22]
	var drops: Array[float] = [0.0, 0.05, 0.2, 0.42, 0.68, 0.87]
	var rings: Array = []
	for r in range(scales.size()):
		var ring: Array = []
		for i in range(sides):
			var angle := TAU * float(i) / float(sides)
			var p := _island_ring_point(angle, half_w, half_l) * scales[r]
			var wobble := 1.0
			var y := -0.04 - depth * drops[r]
			if r >= 1:
				wobble = 1.0 + rng.randf_range(-0.06, 0.06)
			if r >= 2:
				y += rng.randf_range(-0.03, 0.03) * depth
			ring.append(Vector3(p.x * wobble, y, p.y * wobble))
		rings.append(ring)

	var verts: Array = []
	var norms: Array = []
	var cols: Array = []
	var center_top := Vector3(0.0, -0.04, 0.0)
	var ring_count := rings.size()
	for i in range(sides):
		var j := (i + 1) % sides
		# flat top, hidden under the pitch and visible around it
		_island_tri(verts, norms, cols, center_top, rings[0][i], rings[0][j], Vector3.UP, Color(0.30, 0.55, 0.16))
		for r in range(ring_count - 1):
			var a: Vector3 = rings[r][i]
			var b: Vector3 = rings[r][j]
			var c: Vector3 = rings[r + 1][i]
			var d: Vector3 = rings[r + 1][j]
			_island_tri(verts, norms, cols, a, b, c, Vector3.ZERO, _island_face_color(r, rng))
			_island_tri(verts, norms, cols, b, d, c, Vector3.ZERO, _island_face_color(r, rng))
	var tip := Vector3(rng.randf_range(-0.8, 0.8), -depth, rng.randf_range(-0.8, 0.8))
	for i in range(sides):
		var j := (i + 1) % sides
		_island_tri(verts, norms, cols, rings[ring_count - 1][i], rings[ring_count - 1][j], tip, Vector3.ZERO, _island_face_color(ring_count - 1, rng))

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(verts)
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array(norms)
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray(cols)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _island_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.95
	return m


func _build_island() -> void:
	# A chunk of earth hanging under the pitch, plus a few small floating rocks.
	var mat := _island_material()
	var island := MeshInstance3D.new()
	island.name = "FloatingIsland"
	island.mesh = _make_island_mesh(PITCH_W / 2.0 + 7.0, PITCH_L / 2.0 + 8.0, 34.0, 7)
	island.material_override = mat
	island.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add_world_node(island)

	var floaters := [
		[Vector3(-60.0, -5.0, -30.0), 5.0, 4.0, 7.0, 31],
		[Vector3(62.0, -2.0, 22.0), 4.0, 5.5, 8.0, 32],
		[Vector3(-42.0, -10.0, 62.0), 3.5, 3.0, 6.0, 33],
		[Vector3(46.0, -8.0, -64.0), 6.0, 4.5, 9.0, 34],
		[Vector3(72.0, -14.0, -4.0), 2.8, 2.5, 5.0, 35],
	]
	for f in floaters:
		var islet := MeshInstance3D.new()
		islet.mesh = _make_island_mesh(float(f[1]), float(f[2]), float(f[3]), int(f[4]))
		islet.material_override = mat
		islet.position = f[0]
		islet.rotation.y = float(f[4]) * 0.7
		islet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_add_world_node(islet)


# ---------------------------------------------------------------- menu (sky style)

const MENU_WHITE := Color(1, 1, 1)
const MENU_INK := Color(0.08, 0.17, 0.5)


func _make_menu_theme() -> Theme:
	var t := Theme.new()
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Bahnschrift", "Agency FB", "Segoe UI", "Arial"])
	font.font_weight = 600
	t.default_font = font
	t.default_font_size = 22
	t.set_color("font_color", "Label", MENU_WHITE)

	var normal := _box_style(Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.85), 2, 0, 14, 6)
	var hover := _box_style(Color(1, 1, 1, 0.96), MENU_WHITE, 2, 0, 14, 6)
	var pressed := _box_style(Color(0.8, 0.9, 1.0, 1.0), MENU_WHITE, 2, 0, 14, 6)
	t.set_stylebox("normal", "Button", normal)
	t.set_stylebox("hover", "Button", hover)
	t.set_stylebox("pressed", "Button", pressed)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", MENU_WHITE)
	t.set_color("font_hover_color", "Button", MENU_INK)
	t.set_color("font_pressed_color", "Button", MENU_INK)
	t.set_color("font_focus_color", "Button", MENU_WHITE)
	t.set_font_size("font_size", "Button", 22)

	t.set_stylebox("normal", "LineEdit", _box_style(Color(0.0, 0.05, 0.25, 0.28), Color(1, 1, 1, 0.6), 2, 0, 14, 8))
	t.set_stylebox("focus", "LineEdit", _box_style(Color(0.0, 0.05, 0.25, 0.4), MENU_WHITE, 2, 0, 14, 8))
	t.set_color("font_color", "LineEdit", MENU_WHITE)
	t.set_color("font_placeholder_color", "LineEdit", Color(1, 1, 1, 0.5))
	t.set_color("caret_color", "LineEdit", MENU_WHITE)
	t.set_font_size("font_size", "LineEdit", 22)
	return t


func _menu_line() -> ColorRect:
	var line := ColorRect.new()
	line.color = Color(1, 1, 1, 0.8)
	line.custom_minimum_size = Vector2(0, 2)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line


func _menu_caption(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", Color(1, 1, 1, 0.65))
	return l


func _menu_button(text: String, font_size: int, min_size: Vector2) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", font_size)
	return b


func _menu_selector(caption: String, option: OptionButton) -> Control:
	# "<  value  >" row. The hidden OptionButton still holds the real choice.
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.custom_minimum_size = Vector2(0, 54)
	option.hide()
	row.add_child(option)
	var left := _menu_button("‹", 34, Vector2(52, 52))
	row.add_child(left)
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_theme_constant_override("separation", -2)
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cap := _menu_caption(caption)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mid.add_child(cap)
	var value := Label.new()
	value.text = option.get_item_text(option.selected)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.add_theme_font_size_override("font_size", 26)
	mid.add_child(value)
	row.add_child(mid)
	var right := _menu_button("›", 34, Vector2(52, 52))
	row.add_child(right)
	var step := func(dir: int) -> void:
		var idx := posmod(option.selected + dir, option.item_count)
		option.select(idx)
		value.text = option.get_item_text(idx)
		option.item_selected.emit(idx)
	left.pressed.connect(step.bind(-1))
	right.pressed.connect(step.bind(1))
	return row


func _build_menu() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)

	menu = Control.new()
	menu.theme = _make_menu_theme()
	layer.add_child(menu)
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# Dark fade on the left so the menu stays readable over the 3D arena.
	var shade := Gradient.new()
	shade.colors = PackedColorArray([Color(0.02, 0.06, 0.2, 0.7), Color(0.02, 0.06, 0.2, 0.0)])
	shade.offsets = PackedFloat32Array([0.0, 1.0])
	var shade_tex := GradientTexture2D.new()
	shade_tex.gradient = shade
	shade_tex.fill = GradientTexture2D.FILL_LINEAR
	shade_tex.fill_from = Vector2(0.0, 0.5)
	shade_tex.fill_to = Vector2(1.0, 0.5)
	shade_tex.width = 256
	shade_tex.height = 16
	var shade_rect := TextureRect.new()
	shade_rect.texture = shade_tex
	shade_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade_rect.stretch_mode = TextureRect.STRETCH_SCALE
	shade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu.add_child(shade_rect)
	shade_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade_rect.set_anchor(SIDE_RIGHT, 0.6, true, false)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 70)
	margin.add_theme_constant_override("margin_top", 34)
	margin.add_theme_constant_override("margin_right", 70)
	margin.add_theme_constant_override("margin_bottom", 24)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var column := VBoxContainer.new()
	column.custom_minimum_size = Vector2(520, 0)
	column.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	column.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)

	# Title: line - black tag - line
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 0)
	title_row.custom_minimum_size = Vector2(0, 44)
	column.add_child(title_row)
	var line_left := _menu_line()
	line_left.custom_minimum_size = Vector2(30, 2)
	line_left.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(line_left)
	var tag := PanelContainer.new()
	tag.add_theme_stylebox_override("panel", _box_style(Color(0, 0, 0, 1), Color(0, 0, 0, 0), 0, 8, 24, 4))
	var title := Label.new()
	title.text = "3D SOCCER"
	title.add_theme_font_size_override("font_size", 26)
	tag.add_child(title)
	title_row.add_child(tag)
	var line_right := _menu_line()
	line_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line_right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(line_right)

	time_limit_option = OptionButton.new()
	for minutes in [5, 10, 15, 20, 30, 45]:
		time_limit_option.add_item("%d MINUTES" % minutes, minutes)
	time_limit_option.select(1)
	column.add_child(_menu_selector("MATCH LENGTH", time_limit_option))
	column.add_child(_menu_line())

	goal_limit_option = OptionButton.new()
	goal_limit_option.add_item("NO GOAL LIMIT", 0)
	goal_limit_option.add_item("FIRST TO 3", 3)
	goal_limit_option.add_item("FIRST TO 5", 5)
	goal_limit_option.add_item("FIRST TO 10", 10)
	goal_limit_option.select(2)
	column.add_child(_menu_selector("GOAL LIMIT", goal_limit_option))
	column.add_child(_menu_line())

	var fps_option := OptionButton.new()
	fps_option.add_item("VSYNC (SCREEN)", 1)   # id 1 = follow the monitor
	for fps in [30, 60, 75, 120, 144, 240]:
		fps_option.add_item("%d FPS" % fps, fps)
	fps_option.add_item("UNLIMITED", 0)
	var saved := ConfigFile.new()
	saved.load(SETTINGS_PATH)  # missing file on first run is fine
	var choice := int(saved.get_value("video", "fps_limit", 1))
	fps_option.select(maxi(fps_option.get_item_index(choice), 0))
	_apply_fps_limit(fps_option.get_selected_id())
	fps_option.item_selected.connect(func(index: int): _on_fps_selected(fps_option.get_item_id(index)))
	column.add_child(_menu_selector("FPS LIMIT", fps_option))
	column.add_child(_menu_line())

	column.add_child(_menu_caption("HOST IP ADDRESS"))
	var ip_row := HBoxContainer.new()
	ip_row.add_theme_constant_override("separation", 10)
	column.add_child(ip_row)
	ip_edit = LineEdit.new()
	ip_edit.text = "127.0.0.1"
	ip_edit.placeholder_text = "Host IP address"
	ip_edit.custom_minimum_size = Vector2(0, 48)
	ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ip_row.add_child(ip_edit)
	var join_btn := _menu_button("JOIN", 22, Vector2(150, 48))
	join_btn.pressed.connect(_on_join_pressed)
	ip_row.add_child(join_btn)

	column.add_child(_spacer(6))
	var host_btn := _menu_button("HOST GAME  (LAN / VPN)", 30, Vector2(0, 62))
	host_btn.pressed.connect(_on_host_pressed.bind(false))
	column.add_child(host_btn)
	var upnp_btn := _menu_button("HOST + OPEN ROUTER PORT (UPNP)", 18, Vector2(0, 44))
	upnp_btn.pressed.connect(_on_host_pressed.bind(true))
	column.add_child(upnp_btn)

	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.add_theme_font_size_override("font_size", 15)
	status.add_theme_color_override("font_color", Color(1.0, 0.92, 0.6))
	status.add_theme_color_override("font_outline_color", Color(0.04, 0.1, 0.4, 0.8))
	status.add_theme_constant_override("outline_size", 4)
	column.add_child(status)


func _team_block(title: String, color: Color) -> Array:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.custom_minimum_size = Vector2(176, 0)
	panel.add_theme_stylebox_override("panel", _box_style(Color(color.r * 0.55, color.g * 0.55, color.b * 0.55, 0.88), color, 2, 14, 16, 4))
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	panel.add_child(row)
	var name_label := _hud_label(title, 17, Color.WHITE)
	var score := _hud_label("0", 42, Color.WHITE)
	score.custom_minimum_size = Vector2(42, 0)
	if title == "BLUE":
		row.add_child(name_label)
		row.add_child(score)
	else:
		row.add_child(score)
		row.add_child(name_label)
	return [panel, score]


func _build_hud() -> void:
	var ui := _get_ui_theme()
	var hud_layer := CanvasLayer.new()
	hud_layer.layer = 5

	var margin := MarginContainer.new()
	margin.theme = ui
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	hud_layer.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# Scoreboard, top centre
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	row.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_theme_constant_override("separation", 6)
	margin.add_child(row)

	var blue := _team_block("BLUE", UI_BLUE)
	row.add_child(blue[0])
	score_blue_label = blue[1]

	var clock_panel := PanelContainer.new()
	clock_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clock_panel.custom_minimum_size = Vector2(150, 0)
	clock_panel.add_theme_stylebox_override("panel", _box_style(Color(0.04, 0.05, 0.09, 0.88), Color(1, 1, 1, 0.16), 1, 14, 12, 6))
	var middle := VBoxContainer.new()
	middle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	middle.alignment = BoxContainer.ALIGNMENT_CENTER
	middle.add_theme_constant_override("separation", -4)
	clock_label = _hud_label("00:00", 32, UI_TEXT)
	goal_rule_label = _hud_label("", 12, UI_MUTED)
	middle.add_child(clock_label)
	middle.add_child(goal_rule_label)
	clock_panel.add_child(middle)
	row.add_child(clock_panel)

	var orange := _team_block("ORANGE", UI_ORANGE)
	row.add_child(orange[0])
	score_orange_label = orange[1]

	# Info + controls, bottom left. H hides it.
	var info := PanelContainer.new()
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	info.size_flags_vertical = Control.SIZE_SHRINK_END
	info.add_theme_stylebox_override("panel", _box_style(Color(0.04, 0.05, 0.09, 0.62), Color(1, 1, 1, 0.10), 1, 12, 14, 10))
	hud = Label.new()
	hud.add_theme_font_size_override("font_size", 12)
	hud.add_theme_color_override("font_color", UI_TEXT)
	info.add_child(hud)
	margin.add_child(info)
	info_panel = info

	# crosshair
	var dot := Panel.new()
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dot.add_theme_stylebox_override("panel", _box_style(Color(1, 1, 1, 0.8), Color(0, 0, 0, 0.5), 1, 4, 0, 0))
	hud_layer.add_child(dot)
	dot.set_anchors_preset(Control.PRESET_CENTER)
	dot.offset_left = -3
	dot.offset_right = 3
	dot.offset_top = -3
	dot.offset_bottom = 3

	goal_banner = Label.new()
	goal_banner.theme = ui
	goal_banner.set_anchors_preset(Control.PRESET_CENTER)
	goal_banner.position = Vector2(-340, -190)
	goal_banner.size = Vector2(680, 150)
	goal_banner.pivot_offset = Vector2(340, 75)
	goal_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	goal_banner.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	goal_banner.add_theme_font_size_override("font_size", 58)
	goal_banner.add_theme_color_override("font_color", Color(1.0, 0.88, 0.25))
	goal_banner.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.08))
	goal_banner.add_theme_constant_override("outline_size", 12)
	goal_banner.hide()
	hud_layer.add_child(goal_banner)

	replay_button = Button.new()
	replay_button.theme = ui
	replay_button.theme_type_variation = "PrimaryButton"
	replay_button.text = "Play again"
	replay_button.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	replay_button.position = Vector2(-110, -120)
	replay_button.size = Vector2(220, 54)
	replay_button.pressed.connect(_on_replay_pressed)
	replay_button.hide()
	hud_layer.add_child(replay_button)
	hud_root = hud_layer
	_add_world_node(hud_layer)


func _on_join_pressed() -> void:
	if world_built or busy:
		return
	var ip := ip_edit.text.strip_edges()
	if ip.is_empty():
		status.text = "Type the host's IP address first."
		return
	var err: int = Network.join_server(ip)
	if err != OK:
		status.text = "Could not start the connection (error %d)." % err
		return
	status.text = "Connecting to %s ..." % ip
	hud_info = "Connected to %s:%d" % [ip, Network.DEFAULT_PORT]
	# The world is built right away (under the menu) so the spawner exists
	# before the host sends us the players.
	_start_world()


func _on_host_pressed(use_upnp: bool) -> void:
	if world_built or busy:
		return
	busy = true
	match_minutes = time_limit_option.get_selected_id()
	goal_limit = goal_limit_option.get_selected_id()
	var public_ip := ""
	if use_upnp:
		status.text = "Asking the router to open port %d ..." % Network.DEFAULT_PORT
		await get_tree().process_frame
		await get_tree().process_frame
		public_ip = Network.open_port_upnp()
	var err: int = Network.create_server()
	if err != OK:
		busy = false
		status.text = "Could not start the server (error %d). Is the port used by another game window?" % err
		return
	var lines := PackedStringArray()
	lines.append("HOSTING - port %d (UDP)" % Network.DEFAULT_PORT)
	var ips := Network.get_local_ips()
	if not ips.is_empty():
		lines.append("LAN / VPN IPs: " + ", ".join(ips))
	if use_upnp:
		if public_ip != "":
			lines.append("Public IP: " + public_ip)
		else:
			lines.append("UPnP failed: forward UDP port %d on your router, or use a VPN." % Network.DEFAULT_PORT)
	hud_info = "\n".join(lines)
	_start_world()
	menu.hide()
	lobby.host_opened()
	busy = false


# ---------------------------------------------------------------- network events

func _on_peer_connected(id: int) -> void:
	if multiplayer.is_server():
		_send_match_state(id)
		lobby.add_peer(id)


func _send_match_state(peer_id: int) -> void:
	_set_match_state.rpc_id(peer_id, match_minutes, goal_limit, time_remaining, blue_score, orange_score, match_active, match_over)


func _begin_prematch() -> void:
	# Server only: everybody waits in the ready room, the match starts when the portal opens.
	match_generation += 1
	blue_score = 0
	orange_score = 0
	time_remaining = float(match_minutes * 60)
	clock_sync_elapsed = 0.0
	goal_locked = false
	match_active = false
	match_over = false
	_set_match_state.rpc(match_minutes, goal_limit, time_remaining, blue_score, orange_score, false, false)
	_start_prematch.rpc()


@rpc("authority", "call_local", "reliable")
func _start_prematch() -> void:
	prematch = true
	if is_instance_valid(ready_room):
		ready_room.queue_free()
	ready_room = READY_ROOM_SCRIPT.new()
	ready_room.name = "ReadyRoom"
	ready_room.portal_opened.connect(_on_portal_opened)
	ready_room.portal_crossed.connect(_on_portal_crossed)
	_add_world_node(ready_room)
	if players != null:
		for p in players.get_children():
			if p.is_multiplayer_authority():
				p.to_room()


func _on_portal_opened() -> void:
	# The portal opens immediately, so the match clock starts with it.
	if multiplayer.is_server():
		_begin_match(true)


func _on_portal_crossed() -> void:
	_add_box(
		Vector3(PITCH_W / 2.0 + 0.5, 1.3, 0.0),
		Vector3(1.5, 2.6, 2.2),
		Color.WHITE,
		false,
		true
	)
	_add_barrier(Vector3(PITCH_W / 2.0 + 0.35, 0.0, 0.0), PI / 2.0)


func _begin_match(from_prematch: bool = false) -> void:
	match_generation += 1
	blue_score = 0
	orange_score = 0
	time_remaining = float(match_minutes * 60)
	clock_sync_elapsed = 0.0
	goal_locked = false
	match_active = true
	match_over = false
	if replay_button != null:
		replay_button.hide()
	_set_match_state.rpc(match_minutes, goal_limit, time_remaining, blue_score, orange_score, match_active, match_over)
	var ball := get_node_or_null("Ball")
	if ball != null:
		ball.call_deferred("reset_ball")
	if lobby != null and not from_prematch:
		lobby.kickoff()
	_play_announcement("KICK OFF!")


@rpc("authority", "call_local", "reliable")
func _set_match_state(minutes: int, goals: int, remaining: float, blue: int, orange: int, active: bool, over: bool) -> void:
	if active and not match_active and not multiplayer.is_server():
		var sfx := get_node_or_null("Sfx")
		if sfx != null:
			sfx.play("whistle")
	if active:
		prematch = false   # the portal is open, late joiners spawn straight on the pitch
	match_minutes = minutes
	goal_limit = goals
	time_remaining = remaining
	blue_score = blue
	orange_score = orange
	match_active = active
	match_over = over
	if replay_button != null:
		replay_button.visible = match_over


@rpc("authority", "call_remote", "unreliable_ordered")
func _sync_clock(remaining: float) -> void:
	time_remaining = remaining


func _format_clock(seconds_left: float) -> String:
	var total_seconds := maxi(0, int(ceil(seconds_left)))
	return "%02d:%02d" % [int(total_seconds / 60), total_seconds % 60]


func _finish_by_score() -> void:
	if blue_score > orange_score:
		_finish_match("TIME UP! BLUE WINS")
	elif orange_score > blue_score:
		_finish_match("TIME UP! ORANGE WINS")
	else:
		_finish_match("TIME UP! DRAW")


func _finish_match(message: String) -> void:
	if match_over:
		return
	match_active = false
	match_over = true
	_end_match.rpc(message)


@rpc("authority", "call_local", "reliable")
func _end_match(message: String) -> void:
	match_active = false
	match_over = true
	if replay_button != null:
		replay_button.show()
	_play_announcement(message)


func _on_replay_pressed() -> void:
	if multiplayer.is_server():
		_begin_match()
	else:
		_request_replay.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _request_replay() -> void:
	if multiplayer.is_server() and match_over:
		_begin_match()


func _on_peer_disconnected(id: int) -> void:
	if multiplayer.is_server() and players != null:
		var p := players.get_node_or_null(str(id))
		if p != null:
			p.queue_free()
		if lobby != null:
			lobby.remove_peer(id)


func _on_connected_to_server() -> void:
	menu.hide()
	if lobby != null:
		lobby.refresh()


func _on_connection_failed() -> void:
	_return_to_menu.call_deferred("Connection failed. Check the IP, that the host is running, and the firewall / port forwarding (UDP %d)." % Network.DEFAULT_PORT)


func _on_server_disconnected() -> void:
	_return_to_menu.call_deferred("Disconnected from the host.")


func _return_to_menu(message: String) -> void:
	_stop_world()
	_build_scenery()
	Network.leave()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	menu.show()
	status.text = message


# ---------------------------------------------------------------- world

func _start_world() -> void:
	world_built = true
	blue_score = 0
	orange_score = 0
	time_remaining = float(match_minutes * 60)
	match_active = false
	match_over = false
	goal_locked = false
	_build_scenery()
	var sfx := SFX_SCRIPT.new()
	sfx.name = "Sfx"
	_add_world_node(sfx)
	var fx: Node3D = load("res://fx.gd").new()
	fx.name = "Fx"
	_add_world_node(fx)

	players = Node3D.new()
	players.name = "Players"
	_add_world_node(players)

	var spawner := MultiplayerSpawner.new()
	spawner.name = "Spawner"
	spawner.spawn_path = NodePath("../Players")
	spawner.add_spawnable_scene("res://soccer_player.tscn")
	_add_world_node(spawner)

	var ball := BALL_SCENE.instantiate()
	ball.name = "Ball"
	_add_world_node(ball)

	_build_hud()
	lobby = LOBBY_SCRIPT.new()
	lobby.name = "Lobby"
	_add_world_node(lobby)


func _stop_world() -> void:
	for n in world_nodes:
		if is_instance_valid(n):
			n.queue_free()
	world_nodes.clear()
	players = null
	local_player = null
	cloud_layer = null
	hud = null
	info_panel = null
	score_blue_label = null
	score_orange_label = null
	clock_label = null
	goal_rule_label = null
	cloud_items.clear()
	goal_banner = null
	replay_button = null
	lobby = null
	hud_root = null
	world_built = false
	scenery_built = false
	menu_cam = null
	busy = false
	match_active = false
	prematch = false
	ready_room = null


func _add_world_node(n: Node) -> void:
	add_child(n)
	world_nodes.append(n)


func _add_player(id: int) -> void:
	if players == null or players.has_node(str(id)):
		return
	var p := PLAYER_SCENE.instantiate()
	p.name = str(id)  # the node name is the peer id (the player script reads it)
	players.add_child(p, true)
	if p.is_multiplayer_authority():
		local_player = p


func _build_scenery() -> void:
	# The arena (sky, pitch, island, barriers, clouds). It is built once, behind the
	# menu, and reused when the match starts.
	if scenery_built:
		return
	scenery_built = true
	_build_environment()
	_build_pitch()
	_build_island()
	_build_barriers()
	_build_cloud_layer()
	menu_cam = Camera3D.new()
	menu_cam.fov = 50.0
	_add_world_node(menu_cam)
	menu_cam.current = true


func _build_environment() -> void:
	var env := Environment.new()
	var sky_material := ShaderMaterial.new()
	sky_material.shader = load("res://cloud_sky.gdshader") as Shader
	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.75
	env.fog_enabled = true
	env.fog_light_color = Color(0.95, 0.55, 0.42)
	env.fog_density = 0.0035
	env.fog_sky_affect = 0.0
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	_add_world_node(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-24, 70, 0)
	sun.shadow_enabled = true
	sun.light_energy = 1.35
	sun.light_color = Color(1.0, 0.72, 0.48)
	sun.directional_shadow_max_distance = 110.0
	_add_world_node(sun)


func _build_cloud_layer() -> void:
	cloud_layer = Node3D.new()
	cloud_items.clear()
	cloud_layer.name = "PuffyClouds"
	_add_world_node(cloud_layer)

	var cloud_material := StandardMaterial3D.new()
	cloud_material.albedo_color = Color(1.0, 0.72, 0.66)
	cloud_material.emission_enabled = true
	cloud_material.emission = Color(0.85, 0.38, 0.38)
	cloud_material.emission_energy_multiplier = 0.35
	cloud_material.disable_fog = true
	cloud_material.roughness = 0.94
	var cloud_sphere := SphereMesh.new()
	cloud_sphere.radius = 1.0
	cloud_sphere.height = 2.0
	cloud_sphere.radial_segments = 14
	cloud_sphere.rings = 8

	var rng := RandomNumberGenerator.new()
	rng.seed = 730241
	for i in range(16):
		var angle := TAU * float(i) / 16.0 + rng.randf_range(-0.09, 0.09)
		var distance := rng.randf_range(68.0, 142.0)
		var width := 26.0 * distance / 90.0
		var height := 10.0 * distance / 90.0
		var depth := 16.0 * distance / 90.0
		var formation := MultiMesh.new()
		formation.transform_format = MultiMesh.TRANSFORM_3D
		formation.mesh = cloud_sphere
		formation.instance_count = 8
		var puff_positions := [
			Vector3(0, 0, 0),
			Vector3(-width * 0.30, -height * 0.08, 0),
			Vector3(width * 0.30, -height * 0.06, 0),
			Vector3(-width * 0.15, height * 0.25, 0),
			Vector3(width * 0.12, height * 0.31, 0),
			Vector3(-width * 0.48, -height * 0.20, depth * 0.06),
			Vector3(width * 0.48, -height * 0.18, -depth * 0.04),
			Vector3(0, height * 0.16, -depth * 0.12),
		]
		var puff_scales := [
			Vector3(width * 0.34, height * 0.52, depth * 0.43),
			Vector3(width * 0.30, height * 0.45, depth * 0.40),
			Vector3(width * 0.31, height * 0.47, depth * 0.41),
			Vector3(width * 0.25, height * 0.49, depth * 0.38),
			Vector3(width * 0.26, height * 0.52, depth * 0.40),
			Vector3(width * 0.24, height * 0.39, depth * 0.35),
			Vector3(width * 0.25, height * 0.40, depth * 0.36),
			Vector3(width * 0.28, height * 0.45, depth * 0.40),
		]
		for puff_index in range(8):
			var puff_position: Vector3 = puff_positions[puff_index]
			var puff_scale: Vector3 = puff_scales[puff_index]
			formation.set_instance_transform(puff_index, Transform3D(Basis.from_scale(puff_scale), puff_position))
		formation.custom_aabb = AABB(Vector3(-width, -height * 1.5, -depth), Vector3(width * 2.0, height * 3.0, depth * 2.0))

		var cloud := MultiMeshInstance3D.new()
		cloud.multimesh = formation
		cloud.material_override = cloud_material
		cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cloud.position = Vector3(cos(angle) * distance, rng.randf_range(26.0, 57.0), sin(angle) * distance)
		cloud.rotation.y = rng.randf_range(0.0, TAU)
		cloud_layer.add_child(cloud)
		cloud.set_meta("base_pos", cloud.position)
		cloud_items.append(cloud)


func _build_grass_blades() -> void:
	# Thousands of small swaying tufts on top of the flat turf shader.
	# They skip the white lines so the markings stay clean.
	var blade_height := 0.095
	var rng := RandomNumberGenerator.new()
	rng.seed = 424242

	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	for b in range(12):
		var yaw := TAU * float(b) / 12.0 + rng.randf_range(-0.5, 0.5)
		var side := Vector3(cos(yaw), 0.0, sin(yaw)) * 0.011
		var lean := Vector3(-sin(yaw), 0.0, cos(yaw)) * rng.randf_range(0.015, 0.045)
		var off := Vector3(rng.randf_range(-0.19, 0.19), 0.0, rng.randf_range(-0.19, 0.19))
		var h := blade_height * rng.randf_range(0.7, 1.0)
		var mid := off + lean * 0.3 + Vector3(0.0, h * 0.55, 0.0)
		var p := [off - side, off + side, mid - side * 0.65, mid + side * 0.65, off + lean + Vector3(0.0, h, 0.0)]
		var t := [Vector2(0, 0), Vector2(1, 0), Vector2(0, 0.55), Vector2(1, 0.55), Vector2(0.5, 1)]
		for i in [0, 1, 2, 1, 3, 2, 2, 3, 4]:
			verts.append(p[i])
			uvs.append(t[i])
			norms.append(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var tuft := ArrayMesh.new()
	tuft.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var half_w := PITCH_W / 2.0 - 0.25
	var half_l := PITCH_L / 2.0 - 0.25
	var transforms: Array[Transform3D] = []
	var attempts := 0
	while transforms.size() < GRASS_TUFTS and attempts < GRASS_TUFTS * 2:
		attempts += 1
		var p := Vector2(rng.randf_range(-half_w, half_w), rng.randf_range(-half_l, half_l))
		if _near_marking(p):
			continue
		var blade_basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(1.0, rng.randf_range(0.7, 1.25), 1.0))
		transforms.append(Transform3D(blade_basis, Vector3(p.x, 0.0, p.y)))

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = tuft
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
	mm.custom_aabb = AABB(Vector3(-PITCH_W / 2.0, -0.1, -PITCH_L / 2.0), Vector3(PITCH_W, 0.8, PITCH_L))

	var material := ShaderMaterial.new()
	material.shader = load("res://grass_blades.gdshader") as Shader
	var blades := MultiMeshInstance3D.new()
	blades.name = "GrassBlades"
	blades.multimesh = mm
	blades.material_override = material
	blades.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add_world_node(blades)


func _near_marking(p: Vector2) -> bool:
	# True when a point on the pitch is on (or right next to) a white line.
	var hw := PITCH_W / 2.0
	var hl := PITCH_L / 2.0
	var m := 0.34
	if absf(absf(p.x) - hw) < m or absf(absf(p.y) - hl) < m:
		return true
	if absf(p.y) < m:
		return true
	var d := p.length()
	if d < 0.45 or absf(d - (9.15 * MARK)) < m:
		return true
	var corner := Vector2(absf(p.x) - hw, absf(p.y) - hl).length()
	if absf(corner - 1.0) < m:
		return true
	var dz := hl - absf(p.y)
	if dz < (16.5 * MARK) + m and absf(p.x) < (20.15 * MARK) + m:
		if absf(absf(p.x) - (20.15 * MARK)) < m or absf(dz - (16.5 * MARK)) < m:
			return true
	if dz < (5.5 * MARK) + m and absf(p.x) < (9.16 * MARK) + m:
		if absf(absf(p.x) - (9.16 * MARK)) < m or absf(dz - (5.5 * MARK)) < m:
			return true
	var spot := Vector2(0.0, signf(p.y) * (hl - (11.0 * MARK)))
	var ds := p.distance_to(spot)
	if ds < 0.45:
		return true
	if absf(ds - (9.15 * MARK)) < m and dz > (16.5 * MARK) - m:
		return true
	return false


func _update_clouds(delta: float) -> void:
	# Every cloud has its own life: it grows in, drifts with the wind,
	# shrinks away, then regenerates at a new spot in the sky.
	if cloud_items.is_empty():
		return
	cloud_time += delta
	var span := CLOUD_WRAP * 2.0
	for cloud in cloud_items:
		if not is_instance_valid(cloud):
			continue
		if not cloud.has_meta("life"):
			cloud.set_meta("life", randf_range(25.0, 50.0))
			cloud.set_meta("age", randf() * float(cloud.get_meta("life")))
		var life: float = cloud.get_meta("life")
		var age: float = float(cloud.get_meta("age")) + delta
		if age >= life:
			# Regenerate (it is invisible at this moment, so no popping).
			life = randf_range(25.0, 50.0)
			age = 0.0
			var spawn := Vector3(randf_range(-140.0, 140.0), randf_range(26.0, 57.0), randf_range(-140.0, 140.0))
			cloud.set_meta("base_pos", spawn - CLOUD_WIND * cloud_time)
			cloud.set_meta("life", life)
			cloud.rotation.y = randf() * TAU
		cloud.set_meta("age", age)
		var base: Vector3 = cloud.get_meta("base_pos")
		var drifted := base + CLOUD_WIND * cloud_time
		var x := fposmod(drifted.x + CLOUD_WRAP, span) - CLOUD_WRAP
		var z := fposmod(drifted.z + CLOUD_WRAP, span) - CLOUD_WRAP
		cloud.position = Vector3(x, base.y, z)
		var edge := minf(CLOUD_WRAP - absf(x), CLOUD_WRAP - absf(z))
		var grow := smoothstep(0.0, 6.0, age) * (1.0 - smoothstep(life - 7.0, life, age))
		cloud.scale = Vector3.ONE * maxf(grow * clampf(edge / 30.0, 0.0, 1.0), 0.001)

func _build_pitch() -> void:
	var grass := Color(0.12, 0.4, 0.1)
	var white := Color(0.95, 0.95, 0.95)
	var hw := PITCH_W / 2.0
	var hl := PITCH_L / 2.0
	var wall_h := 20.0

	# A simple collision floor with a separate shaded grass surface.
	_add_box(Vector3(0, -0.5, 0), Vector3(PITCH_W, 1.0, PITCH_L), grass, false, true)
	var grass_surface := MeshInstance3D.new()
	grass_surface.name = "GrassSurface"
	var grass_plane := PlaneMesh.new()
	grass_plane.size = Vector2(PITCH_W, PITCH_L)
	grass_surface.mesh = grass_plane
	grass_surface.position.y = 0.008
	var grass_material := ShaderMaterial.new()
	grass_material.shader = load("res://grass.gdshader") as Shader
	grass_surface.material_override = grass_material
	_add_world_node(grass_surface)
	_build_grass_blades()
	_add_pitch_markings(hw, hl)

	# invisible walls around the pitch
	# Leave a goal opening, then close it with a deep, tall net pocket so the ball
	# cannot roll out of the playable field after a shot.
	for end_z in [-hl - 0.5, hl + 0.5]:
		_add_box(Vector3(-hw / 2.0 - 2.0, wall_h / 2.0, end_z), Vector3(hw - 3.0, wall_h, 1.5), white, false, true)
		_add_box(Vector3(hw / 2.0 + 2.0, wall_h / 2.0, end_z), Vector3(hw - 3.0, wall_h, 1.5), white, false, true)
	_add_box(Vector3(-hw - 0.5, wall_h / 2.0, 0), Vector3(1.5, wall_h, PITCH_L + 2.0), white, false, true)
	var portal_gap_width := 2.2
	var side_wall_length := PITCH_L + 2.0
	var side_segment_length := (side_wall_length - portal_gap_width) / 2.0
	var side_segment_offset := (side_wall_length + portal_gap_width) / 4.0
	var side_wall_x := hw + 0.5
	_add_box(Vector3(side_wall_x, wall_h / 2.0, -side_segment_offset), Vector3(1.5, wall_h, side_segment_length), white, false, true)
	_add_box(Vector3(side_wall_x, wall_h / 2.0, side_segment_offset), Vector3(1.5, wall_h, side_segment_length), white, false, true)
	_add_box(Vector3(side_wall_x, (2.6 + wall_h) / 2.0, 0), Vector3(1.5, wall_h - 2.6, portal_gap_width), white, false, true)

	_add_goal(-hl + 0.5)
	_add_goal(hl - 0.5)
	_add_goal_sensor(-1, -hl - 2.7)
	_add_goal_sensor(1, hl + 2.7)


func _add_pitch_markings(hw: float, hl: float) -> void:
	var line_material := StandardMaterial3D.new()
	line_material.albedo_color = Color(0.96, 0.98, 0.91)
	line_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var y := 0.025
	var thickness := 0.16

	# Touchlines, goal lines, halfway line, and the halfway circle.
	_add_pitch_line(Vector3(0, y, 0), Vector3(PITCH_W, 0.02, thickness), line_material)
	_add_pitch_line(Vector3(-hw, y, 0), Vector3(thickness, 0.02, PITCH_L), line_material)
	_add_pitch_line(Vector3(hw, y, 0), Vector3(thickness, 0.02, PITCH_L), line_material)
	_add_pitch_line(Vector3(0, y, -hl), Vector3(PITCH_W, 0.02, thickness), line_material)
	_add_pitch_line(Vector3(0, y, hl), Vector3(PITCH_W, 0.02, thickness), line_material)
	_add_pitch_arc(Vector3(0, y, 0), (9.15 * MARK), 0.0, TAU, thickness, 96, line_material)
	_add_pitch_dot(Vector3(0, y, 0), line_material)

	# Penalty boxes, six-yard boxes, penalty spots, and the D arcs.
	for end_sign in [-1.0, 1.0]:
		var goal_z: float = end_sign * hl
		var box_inner_z: float = goal_z - end_sign * (16.5 * MARK)
		var box_center_z: float = (goal_z + box_inner_z) * 0.5
		var box_depth := absf(goal_z - box_inner_z)
		_add_pitch_line(Vector3(0, y, box_inner_z), Vector3((40.3 * MARK), 0.02, thickness), line_material)
		for side in [-1.0, 1.0]:
			_add_pitch_line(Vector3(side * (20.15 * MARK), y, box_center_z), Vector3(thickness, 0.02, box_depth), line_material)

		var goal_area_inner_z: float = goal_z - end_sign * (5.5 * MARK)
		var goal_area_center_z: float = (goal_z + goal_area_inner_z) * 0.5
		var goal_area_depth := absf(goal_z - goal_area_inner_z)
		_add_pitch_line(Vector3(0, y, goal_area_inner_z), Vector3((18.32 * MARK), 0.02, thickness), line_material)
		for side in [-1.0, 1.0]:
			_add_pitch_line(Vector3(side * (9.16 * MARK), y, goal_area_center_z), Vector3(thickness, 0.02, goal_area_depth), line_material)

		var spot_z: float = goal_z - end_sign * (11.0 * MARK)
		_add_pitch_dot(Vector3(0, y, spot_z), line_material)
		if end_sign > 0.0:
			_add_pitch_arc(Vector3(0, y, spot_z), (9.15 * MARK), deg_to_rad(217.0), deg_to_rad(323.0), thickness, 36, line_material)
		else:
			_add_pitch_arc(Vector3(0, y, spot_z), (9.15 * MARK), deg_to_rad(37.0), deg_to_rad(143.0), thickness, 36, line_material)

	# Quarter-circle corner marks, entirely inside the touchlines.
	_add_pitch_arc(Vector3(-hw, y, -hl), 1.0, 0.0, PI / 2.0, thickness, 12, line_material)
	_add_pitch_arc(Vector3(hw, y, -hl), 1.0, PI / 2.0, PI, thickness, 12, line_material)
	_add_pitch_arc(Vector3(hw, y, hl), 1.0, PI, PI * 1.5, thickness, 12, line_material)
	_add_pitch_arc(Vector3(-hw, y, hl), 1.0, PI * 1.5, TAU, thickness, 12, line_material)


func _add_pitch_line(center: Vector3, size: Vector3, material: Material) -> void:
	var mesh_instance := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh_instance.mesh = box
	mesh_instance.position = center
	mesh_instance.material_override = material
	_add_world_node(mesh_instance)


func _add_pitch_dot(center: Vector3, material: Material) -> void:
	var dot := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 0.22
	cylinder.bottom_radius = 0.22
	cylinder.height = 0.018
	dot.mesh = cylinder
	dot.position = center
	dot.material_override = material
	_add_world_node(dot)


func _add_pitch_arc(center: Vector3, radius: float, start_angle: float, end_angle: float, line_width: float, segments: int, material: Material) -> void:
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	var inner_radius := radius - line_width * 0.5
	var outer_radius := radius + line_width * 0.5
	for i in range(segments + 1):
		var angle := lerpf(start_angle, end_angle, float(i) / float(segments))
		var direction := Vector2(cos(angle), sin(angle))
		vertices.append(center + Vector3(direction.x * inner_radius, 0.0, direction.y * inner_radius))
		vertices.append(center + Vector3(direction.x * outer_radius, 0.0, direction.y * outer_radius))
	for i in range(segments):
		var a := i * 2
		var b := a + 1
		var c := a + 2
		var d := a + 3
		indices.append_array(PackedInt32Array([a, c, b, b, c, d]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var arc_mesh := ArrayMesh.new()
	arc_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var arc := MeshInstance3D.new()
	arc.mesh = arc_mesh
	arc.material_override = material
	_add_world_node(arc)


func _add_goal(z: float) -> void:
	var white := Color(1, 1, 1)
	var half_gap := 4.0
	_add_box(Vector3(-half_gap, 1.25, z), Vector3(0.3, 2.5, 0.3), white, true, true)
	_add_box(Vector3(half_gap, 1.25, z), Vector3(0.3, 2.5, 0.3), white, true, true)
	_add_box(Vector3(0, 2.5, z), Vector3(half_gap * 2.0 + 0.3, 0.3, 0.3), white, true, true)
	# Back and side net boundaries keep a scored ball from escaping the pitch.
	var back_z := z + (-4.0 if z < 0.0 else 4.0)
	_add_box(Vector3(0, 6.0, back_z), Vector3(8.0, 12.0, 0.5), white, false, true)
	_add_box(Vector3(-4.0, 6.0, (z + back_z) / 2.0), Vector3(0.5, 12.0, 4.0), white, false, true)
	_add_box(Vector3(4.0, 6.0, (z + back_z) / 2.0), Vector3(0.5, 12.0, 4.0), white, false, true)


func _build_barriers() -> void:
	# The playable version uses the simple generated pitch. The metal rails are
	# visual edging; invisible box colliders in _build_pitch keep the ball in play.
	var barrier_scene := BARRIER_SCENE
	if barrier_scene == null:
		return
	var segment_length := 3.0
	var side_count := int(PITCH_L / segment_length)
	for i in range(side_count):
		var z := -((side_count - 1) * segment_length) / 2.0 + i * segment_length
		_add_barrier(Vector3(-PITCH_W / 2.0 - 0.35, 0.0, z), PI / 2.0)
		if not is_zero_approx(z):
			_add_barrier(Vector3(PITCH_W / 2.0 + 0.35, 0.0, z), PI / 2.0)
	var end_count := int((PITCH_W - 8.0) / segment_length / 2.0)
	for i in range(end_count):
		var x := -PITCH_W / 2.0 + segment_length / 2.0 + i * segment_length
		_add_barrier(Vector3(x, 0.0, -PITCH_L / 2.0 - 0.35), 0.0)
		_add_barrier(Vector3(-x, 0.0, -PITCH_L / 2.0 - 0.35), 0.0)
		_add_barrier(Vector3(x, 0.0, PITCH_L / 2.0 + 0.35), 0.0)
		_add_barrier(Vector3(-x, 0.0, PITCH_L / 2.0 + 0.35), 0.0)


func _add_barrier(pos: Vector3, yaw: float) -> void:
	var barrier := BARRIER_SCENE.instantiate()
	barrier.position = pos
	barrier.rotation.y = yaw
	_add_world_node(barrier)


func _disable_scene_collisions(node: Node) -> void:
	if node is CollisionObject3D:
		node.collision_layer = 0
		node.collision_mask = 0
	for child in node.get_children():
		_disable_scene_collisions(child)


func _add_goal_sensor(end_sign: int, z: float) -> void:
	var sensor := Area3D.new()
	sensor.name = "GoalSensorHome" if end_sign < 0 else "GoalSensorAway"
	sensor.position = Vector3(0, 1.5, z)
	sensor.collision_layer = 0
	sensor.collision_mask = 4
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(7.5, 3.0, 2.0)
	shape.shape = box
	sensor.add_child(shape)
	sensor.body_entered.connect(_on_goal_body_entered.bind(end_sign))
	_add_world_node(sensor)


func _on_goal_body_entered(body: Node3D, end_sign: int) -> void:
	if not multiplayer.is_server() or not match_active or goal_locked or body.name != "Ball":
		return
	goal_locked = true
	var scored_match := match_generation
	var announcement := "GOAL! BLUE SCORES"
	if end_sign < 0:
		orange_score += 1
		announcement = "GOAL! ORANGE SCORES"
	else:
		blue_score += 1
	_set_score.rpc(blue_score, orange_score, announcement)
	if goal_limit > 0 and (blue_score >= goal_limit or orange_score >= goal_limit):
		if blue_score > orange_score:
			_finish_match("BLUE WINS!")
		else:
			_finish_match("ORANGE WINS!")
	await get_tree().create_timer(1.0).timeout
	if is_instance_valid(body) and world_built and match_active and scored_match == match_generation:
		body.call("reset_ball")
		lobby.kickoff()
	goal_locked = false


@rpc("authority", "call_local", "reliable")
func _set_score(blue: int, orange: int, announcement: String) -> void:
	blue_score = blue
	orange_score = orange
	var fx := get_node_or_null("Fx")
	if fx != null:
		fx.goal(announcement.contains("BLUE"))
	_play_announcement(announcement)


func _play_announcement(message: String) -> void:
	var sfx := get_node_or_null("Sfx")
	if sfx != null:
		sfx.play("goal" if message.begins_with("GOAL") else "whistle")
	if goal_banner == null:
		return
	if announcement_tween != null and announcement_tween.is_running():
		announcement_tween.kill()
	goal_banner.text = message
	goal_banner.show()
	goal_banner.modulate.a = 0.0
	goal_banner.scale = Vector2(0.72, 0.72)
	announcement_tween = create_tween()
	announcement_tween.tween_property(goal_banner, "modulate:a", 1.0, 0.2)
	announcement_tween.parallel().tween_property(goal_banner, "scale", Vector2.ONE, 0.25)
	announcement_tween.tween_interval(1.8)
	if not match_over:
		announcement_tween.tween_property(goal_banner, "modulate:a", 0.0, 0.35)
		announcement_tween.tween_callback(goal_banner.hide)


func _add_box(pos: Vector3, size: Vector3, color: Color, show_mesh: bool, solid: bool) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	if solid:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		body.add_child(shape)
	if show_mesh:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mi.material_override = mat
		body.add_child(mi)
	_add_world_node(body)
