extends Node3D
# Main scene: menu (Host / Join) + builds the pitch, the ball and spawns the players.

const PLAYER_SCENE := preload("res://soccer_player.tscn")
const BALL_SCENE := preload("res://soccer_ball.tscn")
const BARRIER_SCENE := preload("res://models/barrier_iron.glb")
const FLAG_BLUE := preload("res://models/corner_flag_blue.glb")
const FLAG_ORANGE := preload("res://models/corner_flag_orange.glb")
const SIDE_PANELS := 23   # odd, so the middle one is the tunnel opening
const END_PANELS := 6
const BOT_BRAIN_SCRIPT := preload("res://bot_brain.gd")
const GLASS := preload("res://glass_ui.gd")

const PITCH_W := 42.0   # size on X
const PITCH_L := 70.0  # size on Z
const GRASS_HALF := Vector2(22.45, 38.95)   # grass runs to the edge of the land (pitch_land.glb)
const FENCE_OUT := 0.9   # railing distance outside the white lines; the invisible walls follow it
const MARK := PITCH_L / 100.0  # scales the boxes, circle and spots with the pitch
# Goal: the visible posts, bar and net use exactly the same sizes as their collision shapes.
const GOAL_HALF := 4.0      # distance from the middle to the centre of each post
const GOAL_H := 2.5         # height of the crossbar centre
const GOAL_R := 0.11        # radius of posts and crossbar
const GOAL_DEPTH := 3.0     # how far the net goes behind the goal line
const GOAL_BACK_H := 1.9    # height of the net at the back (the roof slopes down to it)
var _goal_net_mat: ShaderMaterial
const SFX_SCRIPT := preload("res://sfx.gd")
const CURSOR := preload("res://cursor.gd")
const DAY_NIGHT := preload("res://day_night.gd")
const READY_ROOM_SCRIPT := preload("res://ready_room.gd")
const CROWD_SCRIPT := preload("res://crowd.gd")
const BALL_LOCATOR := preload("res://ball_locator.gd")
const DRONES := preload("res://drones.gd")
const BIRDS := preload("res://birds.gd")
const PITCH_LAND := preload("res://models/pitch_land.glb")
const ISLET_SCENES: Array[PackedScene] = [   # made by stands_blender/make_stands.py
	preload("res://models/islet_a.glb"), preload("res://models/islet_b.glb"), preload("res://models/islet_c.glb")]
const GRASS_TUFTS := 72000                   # more = thicker grass, but slower
const CLOUD_WIND := Vector3(3.0, 0.0, 0.8)  # cloud speed in meters per second
const CLOUD_WRAP := 165.0
const TERRAIN_CLOUD_COUNT := 14
const TERRAIN_CLOUD_GAP := 7.0       # gap kept between a cloud's bounds and the terrain
const TERRAIN_CLOUD_SPEED := 0.012   # how fast the cloud ring turns around the island (radians/s)
const MOON_DISTANCE := 900.0
const MOON_RADIUS := 250.0
const MOON_ROTATION_SPEED := 0.05  # radians per second, one turn in about 2 minutes
const DEDICATED_RESTART_DELAY := 10.0
# Small floating rocks: [position, half width, half length, depth, seed]. Shared by the
# island builder and the cloud code so the clouds always know where the rocks are.
const ISLETS: Array = [
	[Vector3(-60.0, -5.0, -30.0), 5.0, 4.0, 7.0, 31],
	[Vector3(62.0, -2.0, 22.0), 4.0, 5.5, 8.0, 32],
	[Vector3(-42.0, -10.0, 62.0), 3.5, 3.0, 6.0, 33],
	[Vector3(46.0, -8.0, -64.0), 6.0, 4.5, 9.0, 34],
	[Vector3(72.0, -14.0, -4.0), 2.8, 2.5, 5.0, 35],
]

const UI_PANEL := Color(1.0, 1.0, 1.0, 0.5)
const UI_ACCENT := Color(0.89, 0.45, 0.28)
const UI_TEXT := Color(0.29, 0.16, 0.28)
const UI_MUTED := Color(0.54, 0.36, 0.46)
const UI_BLUE := Color(0.33, 0.55, 0.92)
const UI_ORANGE := Color(0.96, 0.58, 0.28)

const CONTROL_HINTS: Array = [
	["WASD", "Move"], ["SHIFT", "Sprint"],
	["SPACE", "Jump"], ["E", "Slide tackle"],
	["LMB", "Pass / shoot (hold)"], ["RMB", "Lob (hold to aim)"],
	["MMB", "Pop up"], ["X / C", "Curve left / right"],
	["R", "Request a pass"], ["+ / -", "Bots (host)"],
	["M", "Mute"], ["ESC", "Settings"],
	["F11", "Fullscreen"], ["H", "Hide this panel"],
]

var menu: Control
var menu_cam: Camera3D
var moon_model: MeshInstance3D
var menu_orbit := 0.0
var scenery_built := false
var ip_edit: LineEdit
var code_edit: LineEdit
var name_edit: LineEdit
var status: Label
var hud: Label
var goal_banner: Label
var replay_button: Control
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
var terrain_cloud_ring: Node3D
var terrain_clouds: Array[Node3D] = []
var terrain_cloud_time := 0.0
var crowd: Node3D
var ui_theme: Theme
var info_panel: Control        # the controls list (H shows / hides it)
var controls_header: Label
var clock_warning := false     # true while the clock is shown in red (last 30 seconds)
var score_blue_label: Label
var score_orange_label: Label
var clock_label: Label
var goal_rule_label: Label
var world_nodes: Array[Node] = []
var world_built := false
var busy := false
var prematch := false          # true while everybody waits in the ready room
var ready_room: Node3D
var portal_barriers: Array[Node] = []
var bot_adjustment := 0
var cloud_mats: Array[StandardMaterial3D] = []
var end_cursor := false
var is_dedicated_server := false
var dedicated_restart_elapsed := 0.0
var join_started_ms := 0   # when the last Join was pressed, for connection diagnostics


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	is_dedicated_server = DisplayServer.get_name() == "headless" or OS.get_cmdline_user_args().has("--server")
	if is_dedicated_server:
		_start_dedicated_server()
		return
	CURSOR.apply(get_tree())
	_build_scenery()
	_build_menu()
	_build_perf_pill()


func get_player_model_instance() -> Node3D:
	# load() uses the imported scene, so this also works in the exported .exe
	var scene := load("res://cartoon_skeleton.glb") as PackedScene
	if scene == null:
		push_error("Could not load player skeleton model.")
		return null
	return scene.instantiate() as Node3D


func _process(_delta: float) -> void:
	_update_perf_pill(_delta)
	_update_end_cursor()
	_update_clouds(_delta)
	_update_terrain_clouds(_delta)
	if moon_model != null and is_instance_valid(moon_model):
		moon_model.rotate_y(_delta * MOON_ROTATION_SPEED)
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
	if multiplayer.multiplayer_peer != null and multiplayer.is_server() and match_active:
		time_remaining = maxf(0.0, time_remaining - _delta)
		clock_sync_elapsed += _delta
		if clock_sync_elapsed >= 1.0:
			clock_sync_elapsed = 0.0
			_sync_clock.rpc(time_remaining)
		if time_remaining <= 0.0:
			_finish_by_score()
	if is_dedicated_server and multiplayer.is_server() and match_over:
		dedicated_restart_elapsed += _delta
		if dedicated_restart_elapsed >= DEDICATED_RESTART_DELAY:
			_begin_match()
	if hud != null and players != null:
		var goal_text := "No goal limit" if goal_limit == 0 else "First to %d" % goal_limit
		var round_state := "MATCH OVER" if match_over else goal_text
		hud.text = "PLAYERS  %d" % players.get_child_count()
		if score_blue_label != null:
			score_blue_label.text = str(blue_score)
			score_orange_label.text = str(orange_score)
			clock_label.text = _format_clock(time_remaining)
			goal_rule_label.text = round_state
			var low_time := match_active and not match_over and time_remaining <= 30.0
			if low_time != clock_warning:
				clock_warning = low_time
				clock_label.add_theme_color_override("font_color", Color(1.0, 0.4, 0.34) if low_time else UI_TEXT)


# The end screen needs a visible mouse; give it back to the game on the next match.
func _update_end_cursor() -> void:
	var over := match_over and hud != null
	if over == end_cursor:
		return
	end_cursor = over
	if over:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	if players == null or lobby == null or lobby.layer.visible:
		return
	for p in players.get_children():
		if not p.is_bot and p.is_multiplayer_authority() and not p._settings_open:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_H and info_panel != null:
		info_panel.visible = not info_panel.visible
		if controls_header != null:
			controls_header.text = "CONTROLS" if info_panel.visible else "H  -  SHOW CONTROLS"
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F11:
		var is_fullscreen := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		if is_fullscreen:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	# + / - change the number of bots: host only (the host may be a remote player on the Render server)
	if event is InputEventKey and event.pressed and not event.echo and multiplayer.multiplayer_peer != null and lobby != null and lobby.local_is_host() and match_active and not match_over:
		if event.keycode == KEY_PLUS or event.keycode == KEY_KP_ADD or (event.keycode == KEY_EQUAL and event.shift_pressed):
			lobby.request_bots.rpc_id(1, 1)
		elif event.keycode == KEY_MINUS or event.keycode == KEY_KP_SUBTRACT:
			lobby.request_bots.rpc_id(1, -1)


# ---------------------------------------------------------------- menu

func _get_ui_theme() -> Theme:
	if ui_theme == null:
		ui_theme = _make_ui_theme()
	return ui_theme


func _box_style(bg: Color, border: Color = Color(0, 0, 0, 0), border_w: int = 0, radius: int = 12, pad_h: int = 12, pad_v: int = 12, shadow: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	if shadow > 0:
		sb.shadow_size = shadow
		sb.shadow_color = Color(0, 0, 0, 0.35)
		sb.shadow_offset = Vector2(0, 2)
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	return sb


func _make_ui_theme() -> Theme:
	# Pastel "sky glass" look shared by every screen (buttons, inputs, sliders, popups).
	var t := Theme.new()
	t.default_font = GLASS.Pastel.font(600, 0)
	t.default_font_size = 18
	t.set_color("font_color", "Label", UI_TEXT)

	var no_border := Color(0, 0, 0, 0)
	var normal := _box_style(Color(1, 1, 1, 0.5), Color(1, 1, 1, 0.9), 1, 22, 22, 10)
	var hover := _box_style(Color(1, 1, 1, 0.78), Color(1, 1, 1, 1.0), 1, 22, 22, 10)
	var pressed := _box_style(Color(0.88, 0.84, 1.0, 0.85), Color(1, 1, 1, 1.0), 1, 22, 22, 10)
	var disabled := _box_style(Color(1, 1, 1, 0.22), Color(1, 1, 1, 0.4), 1, 22, 22, 10)
	for type_name in ["Button", "OptionButton"]:
		t.set_stylebox("normal", type_name, normal)
		t.set_stylebox("hover", type_name, hover)
		t.set_stylebox("pressed", type_name, pressed)
		t.set_stylebox("disabled", type_name, disabled)
		t.set_stylebox("focus", type_name, StyleBoxEmpty.new())
		t.set_color("font_color", type_name, UI_TEXT)
		t.set_color("font_hover_color", type_name, UI_TEXT)
		t.set_color("font_pressed_color", type_name, UI_TEXT)
		t.set_color("font_focus_color", type_name, UI_TEXT)
		t.set_color("font_disabled_color", type_name, Color(UI_MUTED, 0.6))
		t.set_font_size("font_size", type_name, 18)

	t.set_type_variation("PrimaryButton", "Button")
	t.set_stylebox("normal", "PrimaryButton", _box_style(Color(1.0, 0.72, 0.30), Color(1, 1, 1, 0.9), 1, 22, 22, 12))
	t.set_stylebox("hover", "PrimaryButton", _box_style(Color(1.0, 0.80, 0.45), Color(1, 1, 1, 1.0), 1, 22, 22, 12))
	t.set_stylebox("pressed", "PrimaryButton", _box_style(Color(0.90, 0.60, 0.22), Color(1, 1, 1, 1.0), 1, 22, 22, 12))
	t.set_color("font_color", "PrimaryButton", UI_TEXT)
	t.set_color("font_hover_color", "PrimaryButton", UI_TEXT)
	t.set_color("font_pressed_color", "PrimaryButton", UI_TEXT)
	t.set_color("font_focus_color", "PrimaryButton", UI_TEXT)

	t.set_stylebox("panel", "PopupMenu", _box_style(Color(0.97, 0.95, 1.0, 0.97), Color(1, 1, 1, 1.0), 1, 16, 8, 8, 14))
	t.set_stylebox("hover", "PopupMenu", _box_style(Color(0.84, 0.8, 1.0, 0.7), no_border, 0, 10, 6, 4))
	t.set_color("font_color", "PopupMenu", UI_TEXT)
	t.set_color("font_hover_color", "PopupMenu", UI_TEXT)
	t.set_constant("v_separation", "PopupMenu", 8)

	t.set_stylebox("normal", "LineEdit", _box_style(Color(1, 1, 1, 0.55), Color(1, 1, 1, 0.9), 1, 18, 16, 10))
	t.set_stylebox("focus", "LineEdit", _box_style(Color(1, 1, 1, 0.75), UI_ACCENT, 2, 18, 16, 10))
	t.set_color("font_color", "LineEdit", UI_TEXT)
	t.set_color("font_placeholder_color", "LineEdit", Color(UI_MUTED, 0.7))
	t.set_color("caret_color", "LineEdit", UI_ACCENT)
	t.set_font_size("font_size", "LineEdit", 18)

	# Sliders (settings menu): soft track, teal filled part, lilac round grabber.
	t.set_stylebox("slider", "HSlider", _box_style(Color(0.4, 0.4, 0.7, 0.2), no_border, 0, 4, 0, 3))
	t.set_stylebox("grabber_area", "HSlider", _box_style(UI_ACCENT, no_border, 0, 4, 0, 3))
	t.set_stylebox("grabber_area_highlight", "HSlider", _box_style(Color(1.0, 0.66, 0.34), no_border, 0, 4, 0, 3))
	t.set_icon("grabber", "HSlider", _dot_texture(22, Color(0.70, 0.40, 0.50)))
	t.set_icon("grabber_highlight", "HSlider", _dot_texture(22, Color(0.89, 0.45, 0.28)))
	t.set_icon("grabber_disabled", "HSlider", _dot_texture(22, Color(0.7, 0.72, 0.8)))
	return t


func _dot_texture(diameter: int, color: Color) -> ImageTexture:
	# A small anti-aliased circle, used as the slider handle.
	var img := Image.create(diameter, diameter, false, Image.FORMAT_RGBA8)
	var centre := (diameter - 1) * 0.5
	var radius := diameter * 0.5
	for y in diameter:
		for x in diameter:
			var alpha := clampf(radius - Vector2(x - centre, y - centre).length(), 0.0, 1.0)
			img.set_pixel(x, y, Color(color.r, color.g, color.b, alpha))
	return ImageTexture.create_from_image(img)


func _keycap(text: String) -> Control:
	var cap := PanelContainer.new()
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cap.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cap.add_theme_stylebox_override("panel", _box_style(Color(1, 1, 1, 0.55), Color(0.55, 0.57, 0.78, 0.4), 1, 6, 8, 1))
	cap.add_child(GLASS.Pastel.label(text, 12, UI_TEXT, 700, 0, HORIZONTAL_ALIGNMENT_CENTER))
	return cap


func _build_controls_grid() -> GridContainer:
	var grid := GridContainer.new()
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 6)
	for hint in CONTROL_HINTS:
		grid.add_child(_keycap(hint[0]))
		var action := GLASS.Pastel.label(hint[1], 14, UI_TEXT, 500)
		action.custom_minimum_size = Vector2(112, 0)
		grid.add_child(action)
	return grid


func _section_label(text: String) -> Label:
	return GLASS.Pastel.label(text, 15, UI_TEXT, 700, 2)


func _hud_label(text: String, font_size: int, color: Color) -> Label:
	return GLASS.Pastel.label(text, font_size, color, 700, 0, HORIZONTAL_ALIGNMENT_CENTER)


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

func _build_island() -> void:
	# Just enough land for the pitch, plus a few small floating rocks.
	# The stands float on their own pieces of land (see crowd.gd).
	for scene in [PITCH_LAND]:
		var land: Node3D = scene.instantiate()
		for mesh in land.find_children("*", "MeshInstance3D", true, false):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_add_world_node(land)

	for f in ISLETS:
		var islet: Node3D = ISLET_SCENES[int(f[4]) % ISLET_SCENES.size()].instantiate()
		islet.position = f[0]
		islet.rotation.y = float(f[4]) * 0.7
		islet.scale = Vector3(float(f[1]) / 5.0, float(f[3]) / 8.0, float(f[2]) / 4.5)
		for mesh in islet.find_children("*", "MeshInstance3D", true, false):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_add_world_node(islet)


func _build_crowd() -> void:
	# Stepped stands and a low-poly crowd around the pitch (all the work is in crowd.gd).
	crowd = CROWD_SCRIPT.new()
	crowd.name = "Crowd"
	crowd.call("setup", PITCH_W, PITCH_L)
	_add_world_node(crowd)


# ---------------------------------------------------------------- menu (sky style)

const MENU_WHITE := Color(1, 1, 1)
const MENU_INK := Color(0.15, 0.18, 0.36)

var perf_label: Label
var perf_timer := 0.0


func _make_menu_theme() -> Theme:
	return _get_ui_theme()   # the menu shares the pastel theme with every other screen


func _menu_rule() -> ColorRect:
	var line := ColorRect.new()
	line.color = Color(1, 1, 1, 0.75)
	line.custom_minimum_size = Vector2(0, 2)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line


func _menu_caption(text: String) -> Label:
	return GLASS.Pastel.label(text, 13, GLASS.Pastel.MUTED, 600, 2)


func _build_perf_pill() -> void:
	# Small frosted tab in the top-left corner: FPS, frame time and the graphics API.
	var layer := CanvasLayer.new()
	layer.layer = 40
	add_child(layer)
	var pill := GLASS.GlassPanel.new(16.0, 10, Color(1, 1, 1, 0.5), Color(1, 1, 1, 0.4), 0.15)
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.set_pad(32, 26, 18, 10)
	layer.add_child(pill)
	pill.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	pill.offset_left = -296
	pill.offset_top = 12
	pill.offset_right = -16
	pill.offset_bottom = 68
	perf_label = GLASS.Pastel.label("", 15, GLASS.Pastel.NAVY, 600)
	pill.body.add_child(perf_label)
	_update_perf_pill(0.0)


func _update_perf_pill(delta: float) -> void:
	if perf_label == null:
		return
	perf_timer -= delta
	if perf_timer > 0.0:
		return
	perf_timer = 0.25
	var fps := Engine.get_frames_per_second()
	var api := _render_api()
	perf_label.text = "%d FPS   •   %.1f ms   •   %s" % [fps, 1000.0 / maxf(float(fps), 1.0), api]


func _render_api() -> String:
	# Forward+ / Mobile run on a RenderingDevice (Vulkan or D3D12), Compatibility runs on OpenGL.
	if RenderingServer.get_rendering_device() == null:
		return "OPENGL"
	return str(ProjectSettings.get_setting("rendering/rendering_device/driver.windows", "vulkan")).to_upper()


func _build_menu() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)

	menu = Control.new()
	menu.theme = _make_menu_theme()
	menu.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(menu)
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# Test arena, top right (under the FPS tab): straight onto the pitch, alone and offline
	var test_btn := GLASS.PillButton.new("TEST ARENA", "mint", 20, "ball")
	menu.add_child(test_btn)
	test_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	test_btn.offset_left = -256
	test_btn.offset_right = -16
	test_btn.offset_top = 80
	test_btn.offset_bottom = 136
	test_btn.pressed.connect(_on_test_pressed)

	# Title, top centre
	var title_box := VBoxContainer.new()
	title_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_box.add_theme_constant_override("separation", 4)
	menu.add_child(title_box)
	title_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	title_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	title_box.offset_top = 36
	title_box.add_child(GLASS.IconRect.new("ball", 34.0, Color(0.46, 0.46, 0.72), Color(1, 1, 1, 0.95)))
	var title := GLASS.Pastel.label("SKY ARENA", 76, Color(1.0, 0.94, 0.86), 800, 6, HORIZONTAL_ALIGNMENT_CENTER)
	title.add_theme_color_override("font_shadow_color", Color(0.42, 0.22, 0.34))
	title.add_theme_color_override("font_outline_color", Color(0.42, 0.22, 0.34))
	title.add_theme_constant_override("outline_size", 12)
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.add_theme_constant_override("shadow_offset_y", 8)
	title_box.add_child(title)

	# Settings panel, left
	var panel := GLASS.GlassPanel.new(34.0, 26)
	menu.add_child(panel)
	panel.position = Vector2(74, 150)
	var column := VBoxContainer.new()
	column.custom_minimum_size = Vector2(368, 0)
	column.add_theme_constant_override("separation", 14)
	panel.body.add_child(column)

	time_limit_option = OptionButton.new()
	for minutes in [5, 10, 15, 20, 30, 45]:
		time_limit_option.add_item("%d MIN" % minutes, minutes)
	time_limit_option.select(1)
	column.add_child(GLASS.Selector.new("MATCH LENGTH", time_limit_option))

	goal_limit_option = OptionButton.new()
	goal_limit_option.add_item("NO LIMIT", 0)
	goal_limit_option.add_item("FIRST TO 3", 3)
	goal_limit_option.add_item("FIRST TO 5", 5)
	goal_limit_option.add_item("FIRST TO 10", 10)
	goal_limit_option.select(2)
	column.add_child(GLASS.Selector.new("GOAL LIMIT", goal_limit_option))

	var fps_option := OptionButton.new()
	fps_option.add_item("VSYNC", 1)   # id 1 = follow the monitor
	for fps in [30, 60, 75, 120, 144, 240]:
		fps_option.add_item("%d FPS" % fps, fps)
	fps_option.add_item("UNLIMITED", 0)
	var saved := ConfigFile.new()
	saved.load(SETTINGS_PATH)  # missing file on first run is fine
	var choice := int(saved.get_value("video", "fps_limit", 1))
	fps_option.select(maxi(fps_option.get_item_index(choice), 0))
	_apply_fps_limit(fps_option.get_selected_id())
	fps_option.item_selected.connect(func(index: int): _on_fps_selected(fps_option.get_item_id(index)))
	column.add_child(GLASS.Selector.new("FPS LIMIT", fps_option))

	column.add_child(_menu_rule())

	# Player name card: this is the name shown above your player and in the lobby
	var name_card := PanelContainer.new()
	name_card.add_theme_stylebox_override("panel", _box_style(Color(1, 1, 1, 0.6), Color(1, 1, 1, 0.95), 1, 24, 22, 12))
	column.add_child(name_card)
	var name_col := VBoxContainer.new()
	name_col.add_theme_constant_override("separation", 0)
	name_card.add_child(name_col)
	name_col.add_child(_menu_caption("YOUR NAME"))
	name_edit = LineEdit.new()
	name_edit.text = Network.player_name
	name_edit.placeholder_text = "Type your name"
	name_edit.max_length = Network.NAME_MAX_LENGTH
	name_edit.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	name_edit.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	name_edit.add_theme_font_size_override("font_size", 24)
	name_edit.add_theme_font_override("font", GLASS.Pastel.font(700, 0))
	name_edit.focus_exited.connect(_commit_name)
	name_edit.text_submitted.connect(func(_text: String): _commit_name())
	name_col.add_child(name_edit)

	# Host IP card with a small JOIN pill
	var ip_card := PanelContainer.new()
	ip_card.add_theme_stylebox_override("panel", _box_style(Color(1, 1, 1, 0.6), Color(1, 1, 1, 0.95), 1, 24, 22, 12))
	column.add_child(ip_card)
	var ip_row := HBoxContainer.new()
	ip_row.add_theme_constant_override("separation", 10)
	ip_card.add_child(ip_row)
	var ip_col := VBoxContainer.new()
	ip_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ip_col.add_theme_constant_override("separation", 0)
	ip_row.add_child(ip_col)
	ip_col.add_child(_menu_caption("HOST IP"))
	ip_edit = LineEdit.new()
	ip_edit.text = Network.DEFAULT_SERVER_URL
	ip_edit.placeholder_text = "IP address or wss://server"
	ip_edit.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	ip_edit.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	ip_edit.add_theme_font_size_override("font_size", 24)
	ip_edit.add_theme_font_override("font", GLASS.Pastel.font(700, 0))
	ip_edit.text_submitted.connect(func(_text: String): _on_join_pressed())  # Enter = Join
	ip_col.add_child(ip_edit)
	var join_btn := GLASS.PillButton.new("JOIN", "outline", 15)
	join_btn.custom_minimum_size = Vector2(92, 40)
	join_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	join_btn.pressed.connect(_on_join_pressed)
	ip_row.add_child(join_btn)

	var host_btn := GLASS.PillButton.new("HOST GAME", "primary", 28, "ball")
	host_btn.custom_minimum_size = Vector2(0, 74)
	host_btn.tooltip_text = "Host a match on your LAN / VPN"
	host_btn.pressed.connect(_on_host_pressed.bind(false))
	column.add_child(host_btn)
	var render_btn := GLASS.PillButton.new("RENDER SERVER", "mint", 20)
	render_btn.custom_minimum_size = Vector2(0, 56)
	render_btn.tooltip_text = "Join the online server"
	render_btn.pressed.connect(func():
		ip_edit.text = Network.DEFAULT_SERVER_URL
		_on_join_pressed())
	column.add_child(render_btn)

	# play directly with friends (WebRTC): one hosts, the others type the room code
	var online_row := HBoxContainer.new()
	online_row.add_theme_constant_override("separation", 10)
	column.add_child(online_row)
	var online_btn := GLASS.PillButton.new("HOST ONLINE", "primary", 18)
	online_btn.custom_minimum_size = Vector2(170, 52)
	online_btn.pressed.connect(_on_online_host_pressed)
	online_row.add_child(online_btn)
	code_edit = LineEdit.new()
	code_edit.placeholder_text = "CODE"
	code_edit.max_length = 5
	code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_edit.text_submitted.connect(func(_text: String): _on_online_join_pressed())
	online_row.add_child(code_edit)
	var code_btn := GLASS.PillButton.new("JOIN", "outline", 15)
	code_btn.custom_minimum_size = Vector2(80, 52)
	code_btn.pressed.connect(_on_online_join_pressed)
	online_row.add_child(code_btn)
	P2P.ready_to_start.connect(_on_p2p_ready)
	P2P.failed.connect(_on_p2p_failed)

	var quit_btn := GLASS.PillButton.new("QUIT", "text", 18)
	quit_btn.text_color = GLASS.Pastel.CORAL
	quit_btn.custom_minimum_size = Vector2(0, 36)
	quit_btn.pressed.connect(func(): get_tree().quit())
	column.add_child(quit_btn)
	var fullscreen_hint := GLASS.Pastel.label("F11  •  Fullscreen", 14, GLASS.Pastel.MUTED, 500, 0, HORIZONTAL_ALIGNMENT_CENTER)
	column.add_child(fullscreen_hint)

	# Connection / error messages, under the panel
	status = GLASS.Pastel.label("", 16, GLASS.Pastel.CORAL, 600)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.add_theme_color_override("font_outline_color", Color(1, 1, 1, 0.85))
	status.add_theme_constant_override("outline_size", 5)
	menu.add_child(status)
	status.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	status.grow_vertical = Control.GROW_DIRECTION_BEGIN
	status.offset_left = 74
	status.offset_right = 494
	status.offset_top = -80
	status.offset_bottom = -24


func _build_hud() -> void:
	var ui := _get_ui_theme()
	var hud_layer := CanvasLayer.new()
	hud_layer.layer = 5

	# arrow / marker / ground ring that show where the ball is (added first: drawn under the HUD)
	hud_layer.add_child(BALL_LOCATOR.new())

	# Scoreboard, top centre
	var board := GLASS.ScoreBoard.new()
	hud_layer.add_child(board)
	board.set_anchors_preset(Control.PRESET_CENTER_TOP)
	board.pivot_offset = Vector2(GLASS.ScoreBoard.W * 0.5, GLASS.ScoreBoard.H * 0.5)
	board.scale = Vector2(0.9, 0.9)
	board.offset_left = -GLASS.ScoreBoard.W * 0.5
	board.offset_right = GLASS.ScoreBoard.W * 0.5
	board.offset_top = 8.0
	board.offset_bottom = GLASS.ScoreBoard.H + 8.0
	score_blue_label = board.blue_label
	score_orange_label = board.orange_label
	clock_label = board.clock_label
	goal_rule_label = board.rule_label
	clock_warning = false

	# Controls card, bottom left. H hides the controls list.
	var margin := MarginContainer.new()
	margin.theme = ui
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	hud_layer.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var info := GLASS.GlassPanel.new(24.0, 20, Color(1, 1, 1, 0.42), Color(0.96, 0.98, 0.92, 0.32), 0.16)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	info.size_flags_vertical = Control.SIZE_SHRINK_END
	margin.add_child(info)
	var info_box := VBoxContainer.new()
	info_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_box.add_theme_constant_override("separation", 8)
	info.body.add_child(info_box)
	controls_header = _section_label("CONTROLS")
	info_box.add_child(controls_header)
	var rule := ColorRect.new()
	rule.color = Color(1, 1, 1, 0.7)
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_box.add_child(rule)
	var controls := _build_controls_grid()
	info_box.add_child(controls)
	hud = GLASS.Pastel.label("", 13, GLASS.Pastel.MUTED, 600, 2)
	info_box.add_child(hud)
	info_panel = controls

	# crosshair
	var dot := Panel.new()
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dot.add_theme_stylebox_override("panel", _box_style(Color(1, 1, 1, 0.9), Color(0.15, 0.18, 0.36, 0.35), 1, 4, 0, 0))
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
	goal_banner.add_theme_font_override("font", GLASS.Pastel.font(800, 2))
	goal_banner.add_theme_font_size_override("font_size", 58)
	goal_banner.add_theme_color_override("font_color", Color(1.0, 0.92, 0.55))
	goal_banner.add_theme_color_override("font_outline_color", Color(0.35, 0.27, 0.6, 0.9))
	goal_banner.add_theme_constant_override("outline_size", 12)
	goal_banner.hide()
	hud_layer.add_child(goal_banner)

	replay_button = GLASS.PillButton.new("PLAY AGAIN", "mint", 24)
	hud_layer.add_child(replay_button)
	replay_button.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	replay_button.grow_horizontal = Control.GROW_DIRECTION_BOTH
	replay_button.offset_left = -140
	replay_button.offset_right = 140
	replay_button.offset_top = -170
	replay_button.offset_bottom = -100
	replay_button.pressed.connect(_on_replay_pressed)
	replay_button.hide()
	hud_root = hud_layer
	_add_world_node(hud_layer)


func _commit_name() -> void:
	if name_edit != null:
		Network.player_name = name_edit.text
	Network.commit_player_name()
	if name_edit != null:
		name_edit.text = Network.player_name


func _on_join_pressed() -> void:
	if world_built or busy:
		return
	_commit_name()
	var ip := ip_edit.text.strip_edges()
	if ip.is_empty():
		status.text = "Type the host's IP address first."
		return
	join_started_ms = Time.get_ticks_msec()
	print("[net] Joining %s (%s)" % [ip, "WebSocket" if Network.is_websocket_address(ip) else "ENet"])
	var err: int = Network.join_server(ip)
	if err != OK:
		status.text = "Could not start the connection (error %d: %s)." % [err, error_string(err)]
		push_warning("[net] " + status.text)
		return
	status.text = "Connecting to %s ..." % ip
	hud_info = "Connected to %s" % ip if Network.is_websocket_address(ip) else "Connected to %s:%d" % [ip, Network.DEFAULT_PORT]
	# The world is built right away (under the menu) so the spawner exists
	# before the host sends us the players.
	_start_world()


func _on_host_pressed(use_upnp: bool) -> void:
	if world_built or busy:
		return
	busy = true
	_commit_name()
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


# ---------------------------------------------------------------- online, player to player

func _on_online_host_pressed() -> void:
	if world_built or busy:
		return
	busy = true
	_commit_name()
	match_minutes = time_limit_option.get_selected_id()
	goal_limit = goal_limit_option.get_selected_id()
	status.text = "Creating a room... (the first time can take a minute)"
	P2P.host()


func _on_online_join_pressed() -> void:
	if world_built or busy:
		return
	if code_edit.text.strip_edges().length() != 5:
		status.text = "Type the 5 character room code."
		return
	busy = true
	_commit_name()
	join_started_ms = Time.get_ticks_msec()
	status.text = "Looking for the room..."
	P2P.join(code_edit.text)


func _on_p2p_ready(code: String) -> void:
	busy = false
	if P2P.hosting:
		DisplayServer.clipboard_set(code)
		hud_info = "ROOM CODE: %s  (copied)" % code
		_start_world()
		menu.hide()
		lobby.host_opened()
	else:
		hud_info = "Room %s" % code
		status.text = "Connecting to the host..."
		_start_world()


func _on_p2p_failed(message: String) -> void:
	busy = false
	if world_built:
		_return_to_menu.call_deferred(message)
	else:
		status.text = message


# ---------------------------------------------------------------- test arena

func _on_test_pressed() -> void:
	if world_built or busy:
		return
	_commit_name()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()   # you are the host, nobody can join
	match_minutes = 60
	goal_limit = 0
	hud_info = "TEST ARENA"
	_start_world()
	menu.hide()
	lobby.host_opened()
	lobby.teams[1] = "blue"
	lobby.started = true
	bot_adjustment = 1 - TEAM_SIZE * 2   # cancels the automatic team filling: start with no bots
	lobby._push()
	_add_player(1)
	_begin_match()
	_build_test_panel()


func _build_test_panel() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 30   # above the Esc settings menu, so the buttons stay clickable
	_add_world_node(layer)
	var box := VBoxContainer.new()
	box.theme = _make_menu_theme()
	box.add_theme_constant_override("separation", 8)
	layer.add_child(box)
	box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	box.offset_left = -216
	box.offset_right = -16
	box.offset_top = 80
	for item in [["+ BOT", _adjust_bots.bind(1)], ["- BOT", _adjust_bots.bind(-1)], ["EXIT TEST", _return_to_menu.bind("")]]:
		var button := GLASS.PillButton.new(item[0], "mint", 18)
		button.custom_minimum_size = Vector2(200, 46)
		button.pressed.connect(item[1], CONNECT_DEFERRED)
		box.add_child(button)
	box.add_child(GLASS.Pastel.label("Esc to click, or keys + / -", 13, Color.WHITE, 600, 4, HORIZONTAL_ALIGNMENT_CENTER))


# ---------------------------------------------------------------- network events

func _on_peer_connected(id: int) -> void:
	if multiplayer.is_server():
		_send_match_state(id)
		lobby.add_peer(id)


func _send_match_state(peer_id: int) -> void:
	_set_match_state.rpc_id(peer_id, match_minutes, goal_limit, time_remaining, blue_score, orange_score, match_active, match_over)
	if prematch:   # joined during the countdown: give them the locker room too
		_start_prematch.rpc_id(peer_id)


func _begin_prematch() -> void:
	# Server only: everybody waits in the ready room, the match starts when the tunnel gate opens.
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


# server only: end the match and put everything back to how a fresh server looks
func stop_match() -> void:
	if not multiplayer.is_server():
		return
	match_generation += 1   # cancels a pending kick-off after a goal
	bot_adjustment = 0
	goal_locked = false
	dedicated_restart_elapsed = 0.0
	clock_sync_elapsed = 0.0
	for p in players.get_children():
		p.queue_free()
	_clear_ready_room.rpc()
	_set_match_state.rpc(match_minutes, goal_limit, float(match_minutes * 60), 0, 0, false, false)
	var ball := get_node_or_null("Ball")
	if ball != null:
		ball.call_deferred("reset_ball")


@rpc("authority", "call_local", "reliable")
func _clear_ready_room() -> void:
	prematch = false
	if is_instance_valid(ready_room):
		ready_room.queue_free()
	ready_room = null
	for barrier in portal_barriers:
		if is_instance_valid(barrier):
			barrier.queue_free()   # reopen the tunnels for the next match
	portal_barriers.clear()


func _on_portal_crossed() -> void:
	# The ball is already held in by the tunnel blocker; this only restores the fence.
	for x_sign in [-1.0, 1.0]:
		_add_barrier(Vector3(x_sign * (PITCH_W / 2.0 + FENCE_OUT), 0.0, 0.0), PI / 2.0, (PITCH_L + 2.0 * FENCE_OUT) / SIDE_PANELS)
		portal_barriers.append(world_nodes.back())


func _begin_match(from_prematch: bool = false) -> void:
	match_generation += 1
	dedicated_restart_elapsed = 0.0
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


@rpc("any_peer", "call_remote", "reliable")
func request_bot_pass() -> void:
	if not multiplayer.is_server() or not match_active or match_over or players == null:
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	var requester := players.get_node_or_null(str(sender)) as Node3D
	if requester == null or bool(requester.get("is_bot")):
		return
	var team := str(requester.call("team_name"))
	if team not in ["blue", "orange"]:
		return
	for player in players.get_children():
		if bool(player.get("is_bot")) and str(player.call("team_name")) == team:
			BOT_BRAIN_SCRIPT.request_pass_to(team, str(sender))
			return


func _on_peer_disconnected(id: int) -> void:
	if multiplayer.is_server() and players != null:
		var p := players.get_node_or_null(str(id))
		if p != null:
			p.queue_free()
		if lobby != null:
			lobby.remove_peer(id)


func _on_connected_to_server() -> void:
	print("[net] Connected after %d ms as peer %d" % [Time.get_ticks_msec() - join_started_ms, multiplayer.get_unique_id()])
	menu.hide()
	if lobby != null:
		lobby.send_name()
		lobby.refresh()


func _on_connection_failed() -> void:
	var address := ip_edit.text.strip_edges()
	var seconds := (Time.get_ticks_msec() - join_started_ms) / 1000.0
	push_warning("[net] Connection to %s failed after %.1f s" % [address, seconds])
	if Network.is_websocket_address(address):
		_return_to_menu.call_deferred("Connection failed after %.1f s (limit %d s). Check the secure WebSocket URL and that the server is running." % [seconds, int(Network.WEBSOCKET_HANDSHAKE_TIMEOUT)])
	else:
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
	if not is_dedicated_server:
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

	if not is_dedicated_server:
		_build_hud()
	lobby = LOBBY_SCRIPT.new()
	lobby.name = "Lobby"
	_add_world_node(lobby)


func _start_dedicated_server() -> void:
	var port := 10000
	var port_text := OS.get_environment("PORT")
	if not port_text.is_empty():
		if not port_text.is_valid_int():
			push_error("PORT must be an integer between 1 and 65535.")
			get_tree().quit(1)
			return
		port = int(port_text)
	if port < 1 or port > 65535:
		push_error("PORT must be an integer between 1 and 65535.")
		get_tree().quit(1)
		return

	# headless has no vsync: without a cap it spins the CPU and floods clients with updates
	Engine.max_fps = 30
	Engine.physics_ticks_per_second = 30   # small server CPU: half the work and messages
	var err := Network.create_websocket_server(port, "0.0.0.0")
	if err != OK:
		push_error("Could not start the WebSocket server on port %d (error %d)." % [port, err])
		get_tree().quit(1)
		return

	hud_info = "HOSTING - WebSocket"
	_start_world()
	lobby.host_opened()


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
	controls_header = null
	score_blue_label = null
	score_orange_label = null
	clock_label = null
	goal_rule_label = null
	cloud_items.clear()
	cloud_mats.clear()
	goal_banner = null
	replay_button = null
	lobby = null
	hud_root = null
	world_built = false
	scenery_built = false
	terrain_clouds.clear()
	terrain_cloud_ring = null
	crowd = null
	menu_cam = null
	moon_model = null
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


const TEAM_SIZE := 4   # players per team, empty spots are filled with AI bots
const MAX_TEAM_PLAYERS := TEAM_SIZE + 2
const MAX_BOTS := MAX_TEAM_PLAYERS * 2


func balance_bots() -> void:
	# Host only: every team is filled up to TEAM_SIZE with AI players named bot_<team>_<number>.
	if not multiplayer.is_server() or players == null or lobby == null or not lobby.started:
		return
	var teams := ["blue", "orange"]
	var humans_by_team := {}
	var wanted_by_team := {}
	var base_bot_count := 0
	for team in teams:
		var humans: int = lobby.teams.values().count(team)
		var wanted := maxi(0, TEAM_SIZE - humans)
		humans_by_team[team] = humans
		wanted_by_team[team] = wanted
		base_bot_count += wanted

	var human_count: int = humans_by_team["blue"] + humans_by_team["orange"]
	var adjusted_bot_count := clampi(base_bot_count + bot_adjustment, 0, MAX_BOTS - human_count)
	var adjustment_left := adjusted_bot_count - base_bot_count
	while adjustment_left > 0:
		var selected_team := ""
		for team in teams:
			if humans_by_team[team] + wanted_by_team[team] >= MAX_TEAM_PLAYERS:
				continue
			if selected_team == "" or humans_by_team[team] + wanted_by_team[team] < humans_by_team[selected_team] + wanted_by_team[selected_team]:
				selected_team = team
		if selected_team == "":
			break
		wanted_by_team[selected_team] += 1
		adjustment_left -= 1
	while adjustment_left < 0:
		var selected_team := ""
		for team in teams:
			if wanted_by_team[team] > 0 and (selected_team == "" or humans_by_team[team] + wanted_by_team[team] > humans_by_team[selected_team] + wanted_by_team[selected_team]):
				selected_team = team
		if selected_team == "":
			break
		wanted_by_team[selected_team] -= 1
		adjustment_left += 1

	for team in teams:
		var wanted: int = wanted_by_team[team]
		var bots: Array = []
		for p in players.get_children():
			if str(p.name).begins_with("bot_%s_" % team) and not p.is_queued_for_deletion():
				bots.append(p)
		while bots.size() > wanted:
			var extra: Node = bots.pop_back()
			extra.queue_free()
		var number := 1
		while bots.size() < wanted:
			var bot_name := "bot_%s_%d" % [team, number]
			number += 1
			if players.has_node(bot_name):
				continue
			var bot := PLAYER_SCENE.instantiate()
			bot.name = bot_name
			players.add_child(bot, true)
			bots.append(bot)


func _adjust_bots(amount: int) -> void:
	if not multiplayer.is_server() or not match_active or match_over or players == null or lobby == null or not lobby.started:
		return
	var current_bot_count := 0
	for player in players.get_children():
		if str(player.name).begins_with("bot_") and not player.is_queued_for_deletion():
			current_bot_count += 1
	var human_count: int = lobby.teams.values().count("blue") + lobby.teams.values().count("orange")
	if amount > 0 and current_bot_count >= MAX_BOTS - human_count:
		return
	if amount < 0 and current_bot_count == 0:
		return
	bot_adjustment += amount
	balance_bots()


func _build_scenery() -> void:
	# The arena (sky, pitch, island, barriers, clouds). It is built once, behind the
	# menu, and reused when the match starts.
	if scenery_built:
		return
	scenery_built = true
	if is_dedicated_server:
		_build_pitch()
		return
	_build_environment()
	_build_pitch()
	_build_island()
	_build_barriers()
	_build_cloud_layer()
	_build_terrain_clouds()
	_build_crowd()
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

	var moon_material := ShaderMaterial.new()
	moon_material.shader = load("res://moon_surface.gdshader") as Shader
	moon_material.set_shader_parameter("night", 1.0 if DAY_NIGHT.is_night else 0.0)
	# the real Blender moon (made by moon_blender/export_glb.py)
	var moon_scene := (load("res://models/moon.glb") as PackedScene).instantiate()
	moon_model = MeshInstance3D.new()
	moon_model.name = "RotatingMoon"
	moon_model.mesh = (moon_scene.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
	moon_scene.free()
	moon_model.material_override = moon_material
	moon_model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	moon_model.scale = Vector3.ONE * MOON_RADIUS
	moon_model.position = Vector3(-0.66, 0.27, 0.72).normalized() * MOON_DISTANCE
	_add_world_node(moon_model)
	# turn the near side (+Z) towards the pitch
	moon_model.look_at(Vector3.ZERO, Vector3.UP, true)
	# the light stays put while the moon turns under it
	var to_viewer := -moon_model.position.normalized()
	var right := Vector3.UP.cross(to_viewer).normalized()
	var up := to_viewer.cross(right)
	moon_material.set_shader_parameter("light_dir", (right * -0.62 + up * 0.32 + to_viewer * 0.72).normalized())

	var day_night := DAY_NIGHT.new()
	day_night.env = env
	day_night.sun = sun
	day_night.sky_mat = sky_material
	day_night.moon_mat = moon_material
	_add_world_node(day_night)
	var drones := DRONES.new()   # floodlights for the night sky
	drones.day_night = day_night
	_add_world_node(drones)
	if not is_dedicated_server:
		_add_world_node(BIRDS.new())


func _build_cloud_layer() -> void:
	cloud_layer = Node3D.new()
	cloud_items.clear()
	cloud_layer.name = "PuffyClouds"
	_add_world_node(cloud_layer)

	var cloud_material := StandardMaterial3D.new()
	cloud_material.albedo_color = Color(1.0, 0.72, 0.66)
	cloud_material.emission_enabled = true
	cloud_material.emission = Color(0.85, 0.38, 0.38)
	cloud_mats.append(cloud_material)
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


# ---------------------------------------------------------------- clouds around the terrain

func _box_distance(p: Vector3, center: Vector3, half: Vector3) -> float:
	# Signed distance from a point to an axis-aligned box (negative = inside).
	var q := (p - center).abs() - half
	var outside := Vector3(maxf(q.x, 0.0), maxf(q.y, 0.0), maxf(q.z, 0.0)).length()
	return outside + minf(maxf(q.x, maxf(q.y, q.z)), 0.0)


func _terrain_distance(p: Vector3) -> float:
	# Generous distance from a point to everything solid: the island, pitch walls,
	# goals and ready room (one big box, y from -34 to 22) plus the floating rocks.
	# Positive = outside the terrain.
	var island_half := Vector3(PITCH_W / 2.0 + 18.0, 28.0, PITCH_L / 2.0 + 13.5)
	var d := _box_distance(p, Vector3(0.0, -6.0, 0.0), island_half)
	for f in ISLETS:
		var rock_center: Vector3 = f[0] + Vector3(0.0, -float(f[3]) * 0.5, 0.0)
		var rock_radius := Vector2(maxf(float(f[1]), float(f[2])) * 1.1, float(f[3]) * 0.5).length()
		d = minf(d, p.distance_to(rock_center) - rock_radius)
	return d


func _terrain_orbit_is_clear(radius: float, y: float, bound: float) -> bool:
	# True when a cloud with this bounding radius can circle the whole terrain at this
	# radius and height without ever coming near it.
	for i in range(120):
		var a := TAU * float(i) / 120.0
		var p := Vector3(cos(a) * radius, y, sin(a) * radius)
		if _terrain_distance(p) < bound + TERRAIN_CLOUD_GAP:
			return false
	return true


func _build_terrain_clouds() -> void:
	# Cloud banks that slowly circle the island at pitch height and below it. A cloud is
	# only placed where its whole orbit stays clear of the island, the floating rocks and
	# the ready room, and no two clouds overlap, so nothing ever clips through the terrain.
	terrain_cloud_ring = Node3D.new()
	terrain_cloud_ring.name = "TerrainClouds"
	_add_world_node(terrain_cloud_ring)
	terrain_clouds.clear()

	var lit_material := StandardMaterial3D.new()
	lit_material.albedo_color = Color(1.0, 0.78, 0.72)
	lit_material.emission_enabled = true
	lit_material.emission = Color(0.9, 0.45, 0.42)
	cloud_mats.append(lit_material)
	lit_material.emission_energy_multiplier = 0.4
	lit_material.disable_fog = true
	lit_material.roughness = 0.94
	var shade_material := StandardMaterial3D.new()   # the banks below the island sit in shade
	shade_material.albedo_color = Color(0.74, 0.5, 0.64)
	shade_material.emission_enabled = true
	shade_material.emission = Color(0.55, 0.28, 0.42)
	cloud_mats.append(shade_material)
	shade_material.emission_energy_multiplier = 0.3
	shade_material.disable_fog = true
	shade_material.roughness = 0.96
	var puff_mesh := SphereMesh.new()
	puff_mesh.radius = 1.0
	puff_mesh.height = 2.0
	puff_mesh.radial_segments = 14
	puff_mesh.rings = 8

	var rng := RandomNumberGenerator.new()
	rng.seed = 55117
	var placed: Array[Vector4] = []   # x, y, z = centre, w = bounding radius
	var tries := 0
	while terrain_clouds.size() < TERRAIN_CLOUD_COUNT and tries < 800:
		tries += 1
		var width := rng.randf_range(16.0, 34.0)
		var height := width * rng.randf_range(0.26, 0.38)
		var depth := width * rng.randf_range(0.5, 0.65)
		var bound := width * 0.75   # radius of a sphere that wraps the whole cloud
		var orbit := rng.randf_range(55.0, 120.0)
		var y := rng.randf_range(-26.0, 12.0)
		var angle := rng.randf() * TAU
		if not _terrain_orbit_is_clear(orbit, y, bound):
			continue
		var centre := Vector3(cos(angle) * orbit, y, sin(angle) * orbit)
		var crowded := false
		for other in placed:
			if centre.distance_to(Vector3(other.x, other.y, other.z)) < (bound + other.w) * 0.8:
				crowded = true
				break
		if crowded:
			continue
		placed.append(Vector4(centre.x, centre.y, centre.z, bound))

		var puff_count := 7
		var formation := MultiMesh.new()
		formation.transform_format = MultiMesh.TRANSFORM_3D
		formation.mesh = puff_mesh
		formation.instance_count = puff_count
		for i in range(puff_count):
			var t := float(i) / float(puff_count - 1)
			var arch := 1.0 - absf(t - 0.5) * 2.0   # biggest puffs in the middle
			var r := lerpf(0.55, 1.0, arch) * rng.randf_range(0.9, 1.1)
			var puff_size := Vector3(width * 0.21 * r, height * 0.5 * r, depth * 0.3 * r)
			var puff_pos := Vector3(
				(t - 0.5) * width * 0.9 + rng.randf_range(-0.04, 0.04) * width,
				puff_size.y * 0.35 + height * 0.18 * arch,
				rng.randf_range(-0.18, 0.18) * depth)
			formation.set_instance_transform(i, Transform3D(Basis.from_scale(puff_size), puff_pos))
		formation.custom_aabb = AABB(Vector3(-width * 0.8, -height * 0.6, -depth * 0.7), Vector3(width * 1.6, height * 1.7, depth * 1.4))

		var cloud := MultiMeshInstance3D.new()
		cloud.multimesh = formation
		cloud.material_override = lit_material if y > -10.0 else shade_material
		cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cloud.position = centre
		cloud.rotation.y = -(angle + PI / 2.0) + rng.randf_range(-0.35, 0.35)   # long side follows the orbit
		cloud.set_meta("base_y", y)
		cloud.set_meta("phase", rng.randf() * TAU)
		terrain_cloud_ring.add_child(cloud)
		terrain_clouds.append(cloud)


func _update_terrain_clouds(delta: float) -> void:
	# The whole ring turns together (so clouds never run into each other) and every
	# cloud bobs a little. The bob is far smaller than TERRAIN_CLOUD_GAP.
	if terrain_clouds.is_empty() or not is_instance_valid(terrain_cloud_ring):
		return
	terrain_cloud_time += delta
	terrain_cloud_ring.rotation.y += delta * TERRAIN_CLOUD_SPEED
	for cloud in terrain_clouds:
		if is_instance_valid(cloud):
			cloud.position.y = float(cloud.get_meta("base_y")) + sin(terrain_cloud_time * 0.25 + float(cloud.get_meta("phase"))) * 1.2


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

	var half_w := GRASS_HALF.x - 0.2
	var half_l := GRASS_HALF.y - 0.2
	var transforms: Array[Transform3D] = []
	var attempts := 0
	while transforms.size() < GRASS_TUFTS and attempts < GRASS_TUFTS * 2:
		attempts += 1
		var p := Vector2(rng.randf_range(-half_w, half_w), rng.randf_range(-half_l, half_l))
		if _near_marking(p) or (p.abs() - (GRASS_HALF - Vector2(1.4, 1.4))).max(Vector2.ZERO).length() > 1.25:
			continue
		var blade_basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(1.0, rng.randf_range(0.7, 1.25), 1.0))
		transforms.append(Transform3D(blade_basis, Vector3(p.x, 0.0, p.y)))

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = tuft
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
	mm.custom_aabb = AABB(Vector3(-GRASS_HALF.x, -0.1, -GRASS_HALF.y), Vector3(GRASS_HALF.x * 2.0, 0.8, GRASS_HALF.y * 2.0))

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
	if absf(p.y) < m and absf(p.x) < hw:
		return true
	var d := p.length()
	if d < 0.45 or absf(d - (9.15 * MARK)) < m:
		return true
	var corner := Vector2(absf(p.x) - hw, absf(p.y) - hl).length()
	if absf(corner - 1.0) < m:
		return true
	var dz := hl - absf(p.y)
	if dz >= 0.0 and dz < (16.5 * MARK) + m and absf(p.x) < (20.15 * MARK) + m:
		if absf(absf(p.x) - (20.15 * MARK)) < m or absf(dz - (16.5 * MARK)) < m:
			return true
	if dz >= 0.0 and dz < (5.5 * MARK) + m and absf(p.x) < (9.16 * MARK) + m:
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
	_add_box(Vector3(0, -0.5, 0), Vector3(PITCH_W + 2.4, 1.0, PITCH_L + 2.4), grass, false, true)
	if not is_dedicated_server:
		var grass_surface := MeshInstance3D.new()
		grass_surface.name = "GrassSurface"
		var grass_plane := PlaneMesh.new()
		grass_plane.size = GRASS_HALF * 2.0
		grass_surface.mesh = grass_plane
		grass_surface.position.y = 0.008
		var grass_material := ShaderMaterial.new()
		grass_material.shader = load("res://grass.gdshader") as Shader
		grass_surface.material_override = grass_material
		_add_world_node(grass_surface)
		_build_grass_blades()
		_build_pitch_atmosphere()
		_add_pitch_markings(hw, hl)

	# invisible walls around the pitch
	# Leave a goal opening, then close it with a deep, tall net pocket so the ball
	# cannot roll out of the playable field after a shot.
	# End walls start exactly at the goal posts, so the ball hits a post, the bar or a wall,
	# never an invisible gap. Above the goal opening a wall keeps the ball in play too.
	var wall_x0 := GOAL_HALF + GOAL_R
	var wall_w := hw + FENCE_OUT + 1.4 - wall_x0
	for end_sign in [-1.0, 1.0]:
		var end_z: float = end_sign * (hl + GOAL_R + 0.75)   # above the goal
		var fence_z: float = end_sign * (hl + FENCE_OUT - 0.1 + 0.75)
		for side in [-1.0, 1.0]:
			_add_box(Vector3(side * (wall_x0 + wall_w / 2.0), wall_h / 2.0, fence_z), Vector3(wall_w, wall_h, 1.5), white, false, true)
		var over_h := wall_h - (GOAL_H + GOAL_R)
		_add_box(Vector3(0, GOAL_H + GOAL_R + over_h / 2.0, end_z), Vector3(wall_x0 * 2.0, over_h, 1.5), white, false, true)
	# both touch lines have a gap in the middle for a team tunnel
	var portal_gap_width := 3.0
	var side_wall_length := PITCH_L + 2.0
	var side_segment_length := (side_wall_length - portal_gap_width) / 2.0
	var side_segment_offset := (side_wall_length + portal_gap_width) / 4.0
	for x_sign in [-1.0, 1.0]:
		var side_wall_x: float = x_sign * (hw + FENCE_OUT - 0.1 + 0.75)
		_add_box(Vector3(side_wall_x, wall_h / 2.0, -side_segment_offset), Vector3(1.5, wall_h, side_segment_length), white, false, true)
		_add_box(Vector3(side_wall_x, wall_h / 2.0, side_segment_offset), Vector3(1.5, wall_h, side_segment_length), white, false, true)
		_add_box(Vector3(side_wall_x, (2.6 + wall_h) / 2.0, 0), Vector3(1.5, wall_h - 2.6, portal_gap_width), white, false, true)

	_add_goal(-1)
	_add_goal(1)
	_add_goal_sensor(-1)
	_add_goal_sensor(1)


func _build_pitch_atmosphere() -> void:
	var motes := CPUParticles3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.018, 0.018)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(1.0, 0.9, 0.74, 0.2)
	quad.material = material
	motes.mesh = quad
	motes.amount = 100
	motes.lifetime = 14.0
	motes.preprocess = 6.0
	motes.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	motes.emission_box_extents = Vector3(PITCH_W * 0.47, 2.8, PITCH_L * 0.47)
	motes.position = Vector3(0.0, 4.0, 0.0)
	motes.gravity = Vector3(0.0, -0.002, 0.0)
	motes.spread = 180.0
	motes.initial_velocity_min = 0.01
	motes.initial_velocity_max = 0.045
	motes.visibility_aabb = AABB(Vector3(-22.0, -3.0, -37.0), Vector3(44.0, 10.0, 74.0))
	_add_world_node(motes)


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


func _net_material() -> ShaderMaterial:
	if _goal_net_mat == null:
		_goal_net_mat = ShaderMaterial.new()
		_goal_net_mat.shader = load("res://goal_net.gdshader") as Shader
	return _goal_net_mat


# One goal at the +Z (end_sign 1) or -Z (end_sign -1) end of the pitch. Everything you see
# (posts, bar, net) has a collision shape with exactly the same size and position.
func _add_goal(end_sign: int) -> void:
	var s := float(end_sign)
	var line_z := s * PITCH_L / 2.0
	var inner_x := GOAL_HALF - GOAL_R     # the net hangs from the inner side of the posts
	var frame_h := GOAL_H + GOAL_R
	var front_h := GOAL_H - GOAL_R        # roof height right behind the crossbar
	var metal: Material
	var net: Material
	if not is_dedicated_server:
		var metal_material := StandardMaterial3D.new()
		metal_material.albedo_color = Color(0.97, 0.97, 0.97)
		metal_material.metallic = 0.3
		metal_material.roughness = 0.35
		metal = metal_material
		net = _net_material()

	# posts and crossbar
	for x in [-GOAL_HALF, GOAL_HALF]:
		_add_goal_pipe(Vector3(x, frame_h / 2.0, line_z), frame_h, false, "post", metal)
	_add_goal_pipe(Vector3(0, GOAL_H, line_z), GOAL_HALF * 2.0, true, "bar", metal)

	# back net (its collision starts exactly at the visible net and goes outwards)
	var back_z := line_z + s * GOAL_DEPTH
	if not is_dedicated_server:
		_add_net_panel(Vector3(0, GOAL_BACK_H / 2.0, back_z), Vector3(inner_x * 2.0, GOAL_BACK_H, 0.02), Basis.IDENTITY, net)
	_add_box(Vector3(0, (GOAL_BACK_H + 0.15) / 2.0, back_z + s * 0.25), Vector3(inner_x * 2.0 + 1.0, GOAL_BACK_H + 0.15, 0.5), Color.WHITE, false, true)

	# ground inside the net, so a slow ball does not roll off the pitch into nothing
	_add_box(Vector3(0, -0.5, line_z + s * (GOAL_DEPTH + 0.5) / 2.0), Vector3(inner_x * 2.0 + 1.0, 1.0, GOAL_DEPTH + 0.5), Color.WHITE, false, true)

	# roof: slopes down from the crossbar to the back, so a ball that lands on it rolls off
	var slope := (front_h - GOAL_BACK_H) / GOAL_DEPTH
	var angle := atan(slope)
	var roof_basis := Basis(Vector3.RIGHT, s * angle)
	var roof_mid := Vector3(0, front_h - slope * GOAL_DEPTH / 2.0, line_z + s * GOAL_DEPTH / 2.0)
	if not is_dedicated_server:
		_add_net_panel(roof_mid, Vector3(inner_x * 2.0, 0.02, GOAL_DEPTH / cos(angle)), roof_basis, net)
	var slab_mid := Vector3(0, front_h - slope * (GOAL_DEPTH + 0.5) / 2.0, line_z + s * (GOAL_DEPTH + 0.5) / 2.0)
	_add_goal_slab(slab_mid + (roof_basis * Vector3.UP) * 0.075, Vector3(inner_x * 2.0 + 1.0, 0.15, (GOAL_DEPTH + 0.5) / cos(angle)), roof_basis)

	# side nets
	_add_net_side(-inner_x, line_z, s, -1.0, net)
	_add_net_side(inner_x, line_z, s, 1.0, net)


func _add_goal_pipe(center: Vector3, length: float, horizontal: bool, kind: String, material: Material) -> void:
	var body := StaticBody3D.new()
	body.position = center
	if horizontal:
		body.rotation.z = PI / 2.0
	body.add_to_group("goal_frame")   # the ball listens for this to play the post / bar sound
	body.set_meta("frame", kind)
	var shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = GOAL_R
	cyl.height = length
	shape.shape = cyl
	body.add_child(shape)
	if not is_dedicated_server:
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = GOAL_R
		cm.bottom_radius = GOAL_R
		cm.height = length
		cm.radial_segments = 16
		mi.mesh = cm
		mi.material_override = material
		body.add_child(mi)
	_add_world_node(body)


func _add_net_panel(center: Vector3, size: Vector3, basis: Basis, material: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.transform = Transform3D(basis, center)
	_add_world_node(mi)


func _add_goal_slab(center: Vector3, size: Vector3, basis: Basis) -> void:
	var body := StaticBody3D.new()
	body.transform = Transform3D(basis, center)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	_add_world_node(body)


# Side net: a trapezoid (tall at the front, low at the back). The collision is the same
# trapezoid, thickened outwards, so the ball touches exactly what you see.
func _add_net_side(x: float, line_z: float, s: float, side: float, material: Material) -> void:
	var front_h := GOAL_H - GOAL_R
	var slope := (front_h - GOAL_BACK_H) / GOAL_DEPTH
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
		Vector3(0, 0, 0), Vector3(0, 0, s * GOAL_DEPTH),
		Vector3(0, GOAL_BACK_H, s * GOAL_DEPTH), Vector3(0, front_h, 0)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if not is_dedicated_server:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Vector3(x, 0, line_z)
		_add_world_node(mi)

	var z0 := s * GOAL_R                      # starts right behind the post, no step
	var z1 := s * (GOAL_DEPTH + 0.5)
	var h0 := front_h - slope * GOAL_R
	var h1 := front_h - slope * (GOAL_DEPTH + 0.5)
	var pts := PackedVector3Array()
	for px in [0.0, side * 0.5]:
		pts.append(Vector3(px, 0, z0))
		pts.append(Vector3(px, 0, z1))
		pts.append(Vector3(px, h1, z1))
		pts.append(Vector3(px, h0, z0))
	var convex := ConvexPolygonShape3D.new()
	convex.points = pts
	var shape := CollisionShape3D.new()
	shape.shape = convex
	var body := StaticBody3D.new()
	body.position = Vector3(x, 0, line_z)
	body.add_child(shape)
	_add_world_node(body)


func _build_barriers() -> void:
	# The boards are visual edging; invisible box colliders in _build_pitch keep
	# players and ball in play (the tunnel gap is closed by the ready room blocker).
	if not is_dedicated_server:
		_build_pitch_props()
	# one straight, closed line: corner to corner on the sides, post to corner on the ends
	var x := PITCH_W / 2.0 + FENCE_OUT
	var z := PITCH_L / 2.0 + FENCE_OUT
	var side_length := 2.0 * z / SIDE_PANELS
	for i in range(SIDE_PANELS):
		if i == SIDE_PANELS / 2:
			continue   # the tunnel: filled once everybody has walked out
		var pz := -z + side_length * (i + 0.5)
		_add_barrier(Vector3(-x, 0.0, pz), PI / 2.0, side_length)
		_add_barrier(Vector3(x, 0.0, pz), PI / 2.0, side_length)
	var post := GOAL_HALF + GOAL_R
	var end_length := (x - post) / END_PANELS
	for i in range(END_PANELS):
		var px := post + end_length * (i + 0.5)
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				_add_barrier(Vector3(sx * px, 0.0, sz * z), 0.0, end_length)


func _add_barrier(pos: Vector3, yaw: float, length: float) -> void:
	var barrier: Node3D = BARRIER_SCENE.instantiate()
	barrier.position = pos
	barrier.rotation.y = yaw
	barrier.scale.x = length / 3.0   # the model is 3 m from post to post
	_add_world_node(barrier)


# Corner flags. They sit outside the invisible walls, so they need no collision.
func _build_pitch_props() -> void:
	for sz in [-1.0, 1.0]:
		var flag_scene: PackedScene = FLAG_BLUE if sz < 0.0 else FLAG_ORANGE
		for sx in [-1.0, 1.0]:
			var flag: Node3D = flag_scene.instantiate()
			flag.position = Vector3(sx * PITCH_W / 2.0, 0.0, sz * PITCH_L / 2.0)   # on the white corner
			flag.rotation.y = atan2(sz, sx)   # cloth faces the pitch
			flag.scale = Vector3.ONE * 1.25
			_add_world_node(flag)


func _disable_scene_collisions(node: Node) -> void:
	if node is CollisionObject3D:
		node.collision_layer = 0
		node.collision_mask = 0
	for child in node.get_children():
		_disable_scene_collisions(child)


func _add_goal_sensor(end_sign: int) -> void:
	# Counts a goal when the whole ball is over the line, between the posts and under the bar.
	var s := float(end_sign)
	var z0 := PITCH_L / 2.0 + 0.62
	var z1 := PITCH_L / 2.0 + GOAL_DEPTH - 0.1
	var sensor_h := GOAL_H - GOAL_R - 0.1
	var sensor := Area3D.new()
	sensor.name = "GoalSensorHome" if end_sign < 0 else "GoalSensorAway"
	sensor.position = Vector3(0, sensor_h / 2.0, s * (z0 + z1) / 2.0)
	sensor.collision_layer = 0
	sensor.collision_mask = 4
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3((GOAL_HALF - GOAL_R) * 2.0 - 0.2, sensor_h, z1 - z0)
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
	var blue_scored := blue > blue_score
	var orange_scored := orange > orange_score
	blue_score = blue
	orange_score = orange
	if blue_scored:
		_pop_label(score_blue_label)
	if orange_scored:
		_pop_label(score_orange_label)
	var fx := get_node_or_null("Fx")
	if fx != null:
		fx.goal(announcement.contains("BLUE"))
	_play_announcement(announcement)


func _pop_label(label: Label) -> void:
	# Quick "bump" so a changed score catches the eye.
	if label == null or not is_instance_valid(label):
		return
	label.pivot_offset = label.size * 0.5
	label.scale = Vector2(1.45, 1.45)
	var tw := create_tween()
	tw.tween_property(label, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _play_announcement(message: String) -> void:
	if is_instance_valid(crowd) and (message.begins_with("GOAL") or message.contains("WINS")):
		crowd.call("cheer")
	var sfx := get_node_or_null("Sfx")
	if sfx != null:
		sfx.play("goal" if message.begins_with("GOAL") else "whistle")
	if goal_banner == null:
		return
	if announcement_tween != null and announcement_tween.is_running():
		announcement_tween.kill()
	goal_banner.text = message
	var banner_color := Color(1.0, 0.88, 0.25)
	if message.contains("BLUE"):
		banner_color = UI_BLUE.lightened(0.3)
	elif message.contains("ORANGE"):
		banner_color = UI_ORANGE.lightened(0.15)
	goal_banner.add_theme_color_override("font_color", banner_color)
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
