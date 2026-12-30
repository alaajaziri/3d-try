extends CharacterBody3D
# One soccer player. The node name is the peer id of the player who controls it.
# Position and rotation are synced by the "Sync" MultiplayerSynchronizer (see soccer_player.tscn).

const KICK_RANGE := 3.5
const BOT_BRAIN := preload("res://bot_brain.gd")
const GLASS := preload("res://glass_ui.gd")
const SKELETON_ANIM := preload("res://skeleton_anim.gd")
const SHIRT := preload("res://shirt.gd")
const BOT_SPEED := 7.6          # AI players are a little slower than a human
const BOT_SPRINT_SPEED := 12.2
const SETTINGS_PATH := "user://player_settings.cfg"
const DEFAULT_SENSITIVITY := 0.2
const DEFAULT_VOLUME := 1.0
const DEFAULT_FOV := 80.0

@export var speed := 8.1
@export var sprint_speed := 13.5
@export var accel := 10.0
@export var gravity := 30.0
@export var jump_velocity := 10.0
@export var sensitivity := DEFAULT_SENSITIVITY

const MAX_STAMINA := 100.0
const SPRINT_COST := 22.0     # per second
const STAMINA_REGEN := 16.0   # per second
const JUMP_COST := 10.0
const SLIDE_COST := 25.0
const SLIDE_TIME := 0.65
const SLIDE_SPEED := 17.0
const STEER_TIME := 1.2       # how long after a kick the mouse can steer the ball

# dribbling: look down to pull the ball closer
const BALL_FAR := 1.35        # looking ahead: the farthest the ball sits
const BALL_NEAR := 0.35       # looking right down: the closest
const LOOK_START := 10.0      # degrees below straight ahead where it starts coming in
const LOOK_FULL := 65.0       # degrees below straight ahead where it is closest
var ball_distance := BALL_FAR # synced to the host, which moves the ball (see soccer_player.tscn)

var steer_button := ""        # kick button still held: "lmb", "rmb" or none
var steer_left := 0.0
var steer_mouse := Vector2.ZERO

const LOB_UP := 0.78          # how steep the lob is
const AIM_LINE := preload("res://aim_line.gd")
const CHARGE_TIME := 0.75     # seconds of holding F for full power
const COYOTE_TIME := 0.12     # can still jump just after leaving the ground
const JUMP_BUFFER := 0.12     # jump pressed just before landing still counts
var charging := false
var lob_aiming := false        # right button held: the aiming line is showing
var aim_line: Node3D
var charge := 0.0
var charge_bar: ProgressBar
var charge_tab: Control
var charge_fill: StyleBoxFlat
var punch := 0.0              # camera kick after a shot, fades out by itself
var kick_window := 0.0        # time left to steer your last shot
var coyote_left := 0.0
var jump_buffer_left := 0.0

var head: Node3D
var camera: Camera3D
var visual: Node3D
var body_mat: StandardMaterial3D
var player_model: Node3D
var animator: Node
var shirt: MeshInstance3D
var stamina := MAX_STAMINA
var exhausted := false
var regen_delay := 0.0
var slide_left := 0.0
var slide_cooldown := 0.0
const TACKLED_SPEED := 0.75   # share of normal speed right after being tackled
var slow_left := 0.0
var slide_dir := Vector3.ZERO
var slide_hit := false
var in_tunnel := false         # a bot still walking out of the ready room
var is_bot := false             # AI player, named bot_<team>_<number>, driven by the host
var bot_brain: Node
var name_tag: Label3D           # floating name above the player (not shown for yourself)
var stamina_bar: ProgressBar
var stamina_tab: Control
var stamina_fill: StyleBoxFlat
var pass_request_panel: PanelContainer
var pass_request_tween: Tween
var _pass_request_cooldown_until := -1
var _settings_open := false
var _settings_overlay: Control
var _sensitivity_value: Label
var _volume_value: Label
var _fov_value: Label
var base_fov := DEFAULT_FOV
var _bot_slide_cd := 0.0
var _master_bus := 0


# ---- smooth movement of the players controlled by someone else ----
const NET_DELAY := 0.1     # they are drawn this far in the past, between two updates
var net_position: Vector3:
	get: return position
	set(value): _net_pos = value
var net_rotation: Vector3:
	get: return rotation
	set(value): _net_rot = value
var _net_pos := Vector3.ZERO
var _net_rot := Vector3.ZERO
var _net_snaps: Array = []   # [time, position, rotation]
var _net_arrival := 0.0
var _net_interval := 0.033


func _on_net_update() -> void:
	if multiplayer.is_server():   # the host moves the ball, so it uses the newest position
		position = _net_pos
		rotation = _net_rot
		return
	var now := Time.get_ticks_usec() / 1000000.0
	var stamp := now
	if not _net_snaps.is_empty():
		_net_interval = lerpf(_net_interval, minf(now - _net_arrival, 0.1), 0.05)
		# updates arrive in bunches: space them out evenly again
		stamp = clampf(float(_net_snaps.back()[0]) + _net_interval, now - 0.08, now + 0.03)
	_net_arrival = now
	_net_snaps.append([stamp, _net_pos, _net_rot])
	if _net_snaps.size() > 30:
		_net_snaps.pop_front()


func _smooth_remote() -> void:
	if _net_snaps.is_empty():
		return
	var t := Time.get_ticks_usec() / 1000000.0 - NET_DELAY
	while _net_snaps.size() > 1 and float(_net_snaps[1][0]) <= t:
		_net_snaps.pop_front()
	var a: Array = _net_snaps[0]
	var b: Array = _net_snaps[1] if _net_snaps.size() > 1 else a
	var k := clampf((t - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.001), 0.0, 1.0)
	var from: Vector3 = a[1]
	var to: Vector3 = b[1]
	position = to if from.distance_to(to) > 4.0 else from.lerp(to, k)   # a respawn jumps
	var r0: Vector3 = a[2]
	var r1: Vector3 = b[2]
	rotation = Vector3(lerp_angle(r0.x, r1.x, k), lerp_angle(r0.y, r1.y, k), lerp_angle(r0.z, r1.z, k))


func _enter_tree() -> void:
	# Only the peer whose id is the node name controls this player.
	# The synchronizer is a child, so it must share the player's authority too.
	is_bot = str(name).begins_with("bot_")
	if is_bot:
		set_multiplayer_authority(1, true)   # the host drives every bot
	else:
		set_multiplayer_authority(str(name).to_int(), true)


func _ready() -> void:
	var id := str(name).to_int()
	_build_body(id)
	if _in_prematch():
		_place_in_room()
	else:
		_place_at_kickoff()
	apply_team()
	apply_name()
	if not is_multiplayer_authority():
		$Sync.synchronized.connect(_on_net_update)
	if is_bot:
		if multiplayer.is_server():
			bot_brain = BOT_BRAIN.new()
			bot_brain.me = self
			add_child(bot_brain)
	elif is_multiplayer_authority():
		camera.current = true
		_load_local_settings()
		camera.fov = base_fov
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_build_stamina_bar()
		_build_settings_menu()
		aim_line = AIM_LINE.new()
		add_child(aim_line)
		var charge_sound = load("res://charge_sound.gd").new()
		charge_sound.player = self
		add_child(charge_sound)
		var sprint_fx = load("res://sprint_fx.gd").new()
		sprint_fx.player = self
		add_child(sprint_fx)
		var indicator = load("res://enemy_indicator.gd").new()
		indicator.player = self
		add_child(indicator)


func _update_ball_distance() -> void:
	var down := -rad_to_deg(head.rotation.x)   # how far below straight ahead I am looking
	var k := clampf((down - LOOK_START) / (LOOK_FULL - LOOK_START), 0.0, 1.0)
	ball_distance = lerpf(BALL_FAR, BALL_NEAR, k)


func _start_steer(button: String) -> void:
	steer_button = button
	steer_left = STEER_TIME
	steer_mouse = Vector2.ZERO


func _stop_steer() -> void:
	steer_button = ""
	steer_mouse = Vector2.ZERO


# sends the mouse movement to the server while the kick button stays held
func _update_steer(delta: float) -> void:
	if steer_button == "":
		return
	steer_left -= delta
	var ball = get_node_or_null("../../Ball")
	if ball == null or steer_left <= 0.0 or not Input.is_action_pressed(steer_button):
		_stop_steer()
		return
	if steer_mouse != Vector2.ZERO:
		ball.predict_steer(steer_mouse)
		ball.request_steer.rpc_id(1, steer_mouse)
		steer_mouse = Vector2.ZERO


func _teams() -> Dictionary:
	var lobby := get_node_or_null("../../Lobby")
	return lobby.teams if lobby != null else {}


# bots carry their team in their name: bot_blue_2
func team_name() -> String:
	if is_bot:
		return str(name).get_slice("_", 1)
	return _teams().get(str(name).to_int(), "")


func apply_team() -> void:
	var tint := Color.WHITE
	match team_name():
		"blue":
			tint = Color(0.38, 0.64, 1.0)
		"orange":
			tint = Color(1.0, 0.58, 0.28)
	if body_mat != null:
		body_mat.albedo_color = tint
	# the bones keep their own colour, the shirt shows the team (no team yet = no shirt)
	if shirt != null:
		shirt.visible = team_name() != ""
		SHIRT.paint(shirt, tint)


func display_name() -> String:
	if is_bot:
		return "Bot %s" % str(name).get_slice("_", 2)
	var lobby := get_node_or_null("../../Lobby")
	if lobby == null:
		return "Player"
	return lobby.name_of(str(name).to_int())


# Updates the floating name: team colour, gold with [HOST] for the host.
func apply_name() -> void:
	if name_tag == null:
		return
	var text := display_name()
	var tint := Color(1, 1, 1)
	match team_name():
		"blue":
			tint = Color(0.62, 0.78, 1.0)
		"orange":
			tint = Color(1.0, 0.78, 0.55)
	if not is_bot:
		var lobby := get_node_or_null("../../Lobby")
		if lobby != null and lobby.host_id == str(name).to_int():
			text = "[HOST] " + text
			tint = Color(1.0, 0.86, 0.35)
	name_tag.text = text
	name_tag.modulate = tint


func _place_at_kickoff() -> void:
	in_tunnel = false
	var id := str(name).to_int()
	var teams := _teams()
	var team: String = team_name() if is_bot else teams.get(id, "blue")
	var mates := []
	for other in teams:
		if teams[other] == team:
			mates.append(other)
	mates.sort()
	var xs := [0.0, -6.0, 6.0, -12.0, 12.0, -17.0]
	# humans take the first spots of their team, bots the spots after them
	var slot: int = mates.size() + int(str(name).get_slice("_", 2)) - 1 if is_bot else mates.find(id)
	var x: float = xs[clampi(slot, 0, 5)]
	var blue := team != "orange"
	# blue defends -Z and faces +Z, orange is the mirror
	position = Vector3(x, 0.2, -12.0 if blue else 12.0)
	rotation.y = PI if blue else 0.0


func to_kickoff() -> void:
	_place_at_kickoff()
	_stop_steer()
	_cancel_charge()
	velocity = Vector3.ZERO
	slide_left = 0.0
	stamina = MAX_STAMINA
	exhausted = false


const ROOM_ORIGIN := Vector3(25.0, 0.2, 0.0)   # keep in sync with ORIGIN in ready_room.gd
const ROOM_ROTATION_Y := PI / 2.0


func _in_prematch() -> bool:
	var session := get_tree().current_scene
	return session != null and bool(session.get("prematch"))


# Ready rooms: each team spawns in its own room, facing its gate.
func _place_in_room() -> void:
	var id := str(name).to_int()
	var teams := _teams()
	var team: String = team_name() if is_bot else teams.get(id, "blue")
	var side := 1.0 if team == "orange" else -1.0
	var room_offset: Vector3
	if is_bot:
		# bots line both walls, the aisle stays clear
		var row := int(str(name).get_slice("_", 2)) - 1
		var wall := 1.0 if row % 2 == 0 else -1.0
		room_offset = Vector3(wall * 1.35, 0.2, 1.2 - floorf(row / 2.0) * 0.85)
		in_tunnel = true
	else:
		var mates := []
		for other in teams:
			if teams[other] == team:
				mates.append(other)
		mates.sort()
		var idx := maxi(mates.find(id), 0) % 6
		room_offset = Vector3(-0.9 + float(idx % 3) * 0.9, 0.2, 2.8 + floorf(idx / 3.0) * 0.7)
	var origin := Vector3(ROOM_ORIGIN.x * side, ROOM_ORIGIN.y, ROOM_ORIGIN.z)
	position = origin + Basis(Vector3.UP, side * ROOM_ROTATION_Y) * room_offset
	rotation.y = side * ROOM_ROTATION_Y


func to_room() -> void:
	_place_in_room()
	_stop_steer()
	_cancel_charge()
	velocity = Vector3.ZERO
	slide_left = 0.0


func _build_stamina_bar() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 6
	add_child(layer)

	# Stamina: frosted trapezoid tab, bottom centre
	stamina_tab = GLASS.StaminaTab.new("STAMINA", true, 480.0, 58.0, "bolt")
	layer.add_child(stamina_tab)
	stamina_tab.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	stamina_tab.grow_horizontal = Control.GROW_DIRECTION_BOTH
	stamina_tab.offset_left = -240
	stamina_tab.offset_right = 240
	stamina_tab.offset_top = -82
	stamina_tab.offset_bottom = -24
	stamina_bar = stamina_tab.bar
	stamina_fill = stamina_tab.fill
	stamina_bar.max_value = MAX_STAMINA
	stamina_bar.value = stamina

	# shot power bar, only visible while left click is held
	charge_tab = GLASS.StaminaTab.new("POWER", false, 330.0, 40.0, "bolt")
	charge_tab.visible = false
	layer.add_child(charge_tab)
	charge_tab.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	charge_tab.grow_horizontal = Control.GROW_DIRECTION_BOTH
	charge_tab.offset_left = -165
	charge_tab.offset_right = 165
	charge_tab.offset_top = -132
	charge_tab.offset_bottom = -92
	charge_bar = charge_tab.bar
	charge_fill = charge_tab.fill
	charge_bar.max_value = 1.0
	charge_bar.step = 0.01

	pass_request_panel = PanelContainer.new()
	pass_request_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pass_request_panel.add_theme_stylebox_override("panel", _pass_request_style())
	layer.add_child(pass_request_panel)
	var request_row := HBoxContainer.new()
	request_row.add_theme_constant_override("separation", 12)
	pass_request_panel.add_child(request_row)
	var keycap := PanelContainer.new()
	keycap.add_theme_stylebox_override("panel", _pass_request_key_style())
	request_row.add_child(keycap)
	keycap.add_child(GLASS.Pastel.label("R", 20, Color(0.06, 0.3, 0.27), 800, 0, HORIZONTAL_ALIGNMENT_CENTER))
	var request_copy := VBoxContainer.new()
	request_copy.add_theme_constant_override("separation", 0)
	request_row.add_child(request_copy)
	request_copy.add_child(GLASS.Pastel.label("PASS REQUESTED", 16, GLASS.Pastel.NAVY, 700, 1))
	request_copy.add_child(GLASS.Pastel.label("TEAMMATES, I'M OPEN", 12, GLASS.Pastel.MUTED, 600, 1))
	pass_request_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	pass_request_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pass_request_panel.offset_left = -140
	pass_request_panel.offset_right = 140
	pass_request_panel.offset_top = -176
	pass_request_panel.offset_bottom = -118
	pass_request_panel.pivot_offset = Vector2(140, 29)  # grow from the middle
	pass_request_panel.hide()


func _ui_theme() -> Theme:
	# Shares the main menu / lobby theme so every screen looks the same.
	var main := get_node_or_null("../..")
	if main != null and main.has_method("_get_ui_theme"):
		return main._get_ui_theme()
	return null


func _load_local_settings() -> void:
	_master_bus = AudioServer.get_bus_index("Master")
	if _master_bus < 0:
		push_error("The Master audio bus is missing; volume settings cannot be applied.")
		return
	var config := ConfigFile.new()
	var error := config.load(SETTINGS_PATH)
	if error != OK and error != ERR_FILE_NOT_FOUND:
		push_error("Could not load player settings: %s" % error_string(error))
	sensitivity = clampf(float(config.get_value("controls", "sensitivity", DEFAULT_SENSITIVITY)), 0.05, 1.0)
	base_fov = clampf(float(config.get_value("video", "fov", DEFAULT_FOV)), 60.0, 110.0)
	var volume := clampf(float(config.get_value("audio", "volume", DEFAULT_VOLUME)), 0.0, 1.0)
	_set_master_volume(volume)


func _save_local_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("controls", "sensitivity", sensitivity)
	config.set_value("audio", "volume", db_to_linear(AudioServer.get_bus_volume_db(_master_bus)))
	config.set_value("video", "fov", base_fov)
	var error := config.save(SETTINGS_PATH)
	if error != OK:
		push_error("Could not save player settings: %s" % error_string(error))


func _set_master_volume(volume: float) -> void:
	if _master_bus < 0:
		return
	AudioServer.set_bus_mute(_master_bus, false)
	AudioServer.set_bus_volume_db(_master_bus, linear_to_db(maxf(volume, 0.0001)))


func _build_settings_menu() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)

	var overlay := Control.new()
	overlay.theme = _ui_theme()   # same buttons / sliders / fonts as the main menu
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(overlay)

	var shade := ColorRect.new()
	shade.color = Color(0.32, 0.27, 0.52, 0.38)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(shade)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_PASS
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)

	var panel := GLASS.GlassPanel.new(32.0, 30, Color(1, 1, 1, 0.55), Color(0.93, 0.9, 1.0, 0.45), 0.3)
	panel.custom_minimum_size = Vector2(500, 340)
	center.add_child(panel)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 14)
	panel.body.add_child(content)

	var title := Label.new()
	title.text = "QUICK SETTINGS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 25)
	title.add_theme_color_override("font_color", Color(0.15, 0.18, 0.36))
	content.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Local settings only - the match keeps running"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 13)
	subtitle.add_theme_color_override("font_color", Color(0.42, 0.45, 0.62))
	content.add_child(subtitle)

	var sensitivity_row := HBoxContainer.new()
	content.add_child(sensitivity_row)
	var sensitivity_label := Label.new()
	sensitivity_label.text = "Mouse sensitivity"
	sensitivity_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sensitivity_row.add_child(sensitivity_label)
	_sensitivity_value = Label.new()
	_sensitivity_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	sensitivity_row.add_child(_sensitivity_value)

	var sensitivity_slider := HSlider.new()
	sensitivity_slider.min_value = 0.05
	sensitivity_slider.max_value = 1.0
	sensitivity_slider.step = 0.01
	sensitivity_slider.value = sensitivity
	sensitivity_slider.custom_minimum_size.x = 400
	sensitivity_slider.value_changed.connect(_on_sensitivity_changed)
	content.add_child(sensitivity_slider)
	_update_sensitivity_label(sensitivity)

	var volume_row := HBoxContainer.new()
	content.add_child(volume_row)
	var volume_label := Label.new()
	volume_label.text = "Master volume"
	volume_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	volume_row.add_child(volume_label)
	_volume_value = Label.new()
	_volume_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	volume_row.add_child(_volume_value)

	var volume_slider := HSlider.new()
	volume_slider.min_value = 0.0
	volume_slider.max_value = 100.0
	volume_slider.step = 1.0
	volume_slider.value = db_to_linear(AudioServer.get_bus_volume_db(_master_bus)) * 100.0
	volume_slider.custom_minimum_size.x = 400
	volume_slider.value_changed.connect(_on_volume_changed)
	content.add_child(volume_slider)
	_update_volume_label(volume_slider.value)

	var fov_row := HBoxContainer.new()
	content.add_child(fov_row)
	var fov_label := Label.new()
	fov_label.text = "Field of view"
	fov_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fov_row.add_child(fov_label)
	_fov_value = Label.new()
	_fov_value.text = "%d" % roundi(base_fov)
	fov_row.add_child(_fov_value)

	var fov_slider := HSlider.new()
	fov_slider.min_value = 60.0
	fov_slider.max_value = 110.0
	fov_slider.step = 1.0
	fov_slider.value = base_fov
	fov_slider.custom_minimum_size.x = 400
	fov_slider.value_changed.connect(_on_fov_changed)
	content.add_child(fov_slider)

	var resume := Button.new()
	resume.text = "RESUME  [ESC]"
	resume.theme_type_variation = "PrimaryButton"
	resume.custom_minimum_size.y = 48
	resume.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	resume.pressed.connect(_close_settings_menu)
	content.add_child(resume)

	var quit := Button.new()
	quit.text = "QUIT GAME"
	quit.custom_minimum_size.y = 40
	quit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	quit.pressed.connect(func(): get_tree().quit())
	content.add_child(quit)

	_settings_overlay = overlay
	_settings_overlay.hide()


func _update_sensitivity_label(value: float) -> void:
	if _sensitivity_value != null:
		_sensitivity_value.text = "%.2f deg/px" % value


func _on_sensitivity_changed(value: float) -> void:
	sensitivity = value
	_update_sensitivity_label(value)
	_save_local_settings()


func _update_volume_label(value: float) -> void:
	if _volume_value != null:
		_volume_value.text = "%d%%" % roundi(value)


func _on_volume_changed(value: float) -> void:
	_set_master_volume(value / 100.0)
	_update_volume_label(value)
	_save_local_settings()


func _on_fov_changed(value: float) -> void:
	base_fov = value
	camera.fov = value
	_fov_value.text = "%d" % roundi(value)
	_save_local_settings()


func _open_settings_menu() -> void:
	_settings_open = true
	_settings_overlay.show()
	_stop_steer()
	_cancel_charge()
	velocity = Vector3.ZERO
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _close_settings_menu() -> void:
	_settings_open = false
	_settings_overlay.hide()
	if not get_tree().current_scene.match_over:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _pass_request_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1.0, 0.94, 0.86)
	style.border_color = Color(0.70, 0.40, 0.50)
	style.set_border_width_all(2)
	style.set_corner_radius_all(18)
	style.set_content_margin_all(10)
	return style


func _pass_request_key_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1.0, 0.72, 0.30)
	style.set_corner_radius_all(9)
	style.set_content_margin_all(6)
	return style


func _show_pass_request() -> void:
	var now := Time.get_ticks_msec()
	if now < _pass_request_cooldown_until:
		return
	var session := get_tree().current_scene
	if session == null or not bool(session.get("match_active")):
		return
	_pass_request_cooldown_until = now + 1000
	var main := get_node_or_null("../..")
	if main == null:
		return
	if multiplayer.is_server():
		main.request_bot_pass()
	else:
		main.request_bot_pass.rpc_id(1)
	if pass_request_tween != null and pass_request_tween.is_running():
		pass_request_tween.kill()
	pass_request_panel.show()
	pass_request_panel.modulate.a = 1.0
	pass_request_panel.scale = Vector2(0.92, 0.92)
	pass_request_tween = create_tween()
	pass_request_tween.tween_property(pass_request_panel, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pass_request_tween.tween_interval(1.25)
	pass_request_tween.tween_property(pass_request_panel, "modulate:a", 0.0, 0.25)
	pass_request_tween.tween_callback(pass_request_panel.hide)


func _cancel_charge() -> void:
	lob_aiming = false
	charging = false
	charge = 0.0
	if charge_bar != null:
		charge_tab.visible = false


func _release_charge() -> void:
	var p := charge
	_cancel_charge()
	# a tap is a soft pass, a full charge is a rocket (slightly lifted so it can dip under the bar)
	if _kick(lerpf(0.04, 0.2, p), lerpf(17.0, 31.0, p)):
		punch = maxf(punch, 0.2 + p * 0.8)


# right click: a proper chip. Same steep angle every time, the further up you look, the further it flies.
func _lob() -> void:
	if _kick(LOB_UP, _lob_power()):
		punch = maxf(punch, 0.3)


func _lob_power() -> float:
	var aim := clampf((head.rotation.x + deg_to_rad(10.0)) / deg_to_rad(40.0), 0.0, 1.0)
	return lerpf(12.0, 19.5, aim)


func _kick_direction(up_amount: float) -> Vector3:
	var forward := -global_transform.basis.z
	forward.y = 0.0
	return (forward.normalized() + Vector3.UP * up_amount).normalized()


func _kick_curve() -> float:
	var curve := 0.0
	if Input.is_physical_key_pressed(KEY_X):
		curve -= 1.0
	if Input.is_physical_key_pressed(KEY_C):
		curve += 1.0
	return curve


# the aiming line, redrawn every frame while the lob button is held
func _process(_delta: float) -> void:
	if not is_multiplayer_authority() and not multiplayer.is_server():
		_smooth_remote()
	if aim_line == null:
		return
	var ball = get_node_or_null("../../Ball")
	if not lob_aiming or ball == null or not _match_is_active() or ball.global_position.distance_to(global_position) > KICK_RANGE or not ball.can_play(str(name)):
		aim_line.hide()
		return
	var path: Dictionary = ball.predict_path(self, _kick_direction(LOB_UP), _lob_power(), _kick_curve())
	aim_line.show_path(path["points"], path["lands"])


# middle click: pop the ball straight up, it only moves with you (the server decides the details)
func _lift() -> void:
	if not _match_is_active():
		return
	var ball = get_node_or_null("../../Ball")
	if ball == null or ball.global_position.distance_to(global_position) > KICK_RANGE or not ball.can_play(str(name)):
		return
	ball.request_lift.rpc_id(1)


# starts steering if your own recent shot is still in the air
func _try_steer(button: String) -> bool:
	var ball = get_node_or_null("../../Ball")
	if ball == null or kick_window <= 0.0 or ball.global_position.y < 0.5:
		return false
	if ball.global_position.distance_to(global_position) < 1.8:
		return false
	_start_steer(button)
	steer_left = kick_window
	return true


func _start_slide() -> void:
	if slide_left > 0.0 or slide_cooldown > 0.0 or not is_on_floor() or stamina < SLIDE_COST:
		return
	stamina -= SLIDE_COST
	regen_delay = 0.8
	slide_left = SLIDE_TIME
	slide_cooldown = 1.4
	slide_hit = false
	slide_dir = -global_transform.basis.z
	slide_dir.y = 0.0
	slide_dir = slide_dir.normalized()
	_show_slide.rpc()


@rpc("authority", "call_local", "reliable")
func _show_slide() -> void:
	if animator != null:
		animator.slide(SLIDE_TIME)
	var sfx := get_node_or_null("../../Sfx")
	if sfx != null:
		sfx.play_at("slide", global_position, 0.6)
	var fx := get_node_or_null("../../Fx")
	if fx != null:
		fx.slide(self)
	var tween := create_tween()
	tween.tween_property(visual, "rotation:x", deg_to_rad(65.0), 0.12)
	tween.tween_interval(SLIDE_TIME - 0.3)
	tween.tween_property(visual, "rotation:x", 0.0, 0.18)


# sent by the server (soccer_ball.gd) when this player really kicks the ball, humans and bots
@rpc("any_peer", "call_local", "reliable")
func show_kick(power: float, lofted: bool) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if sender != 0 and sender != 1:
		return
	if animator != null:
		animator.kick(power, lofted)


# true when the ball touches the body or the outstretched legs of the slide
func _slide_touches(off: Vector3, ball_radius: float) -> bool:
	var along := clampf(off.dot(slide_dir), 0.0, 1.1)
	return (off - slide_dir * along).length() < ball_radius + 0.4


func _try_steal() -> void:
	if slide_hit:
		return
	var ball = get_node_or_null("../../Ball")
	if ball == null:
		return
	var off: Vector3 = ball.global_position - global_position
	var height := off.y
	off.y = 0.0
	if height < 1.0 and _slide_touches(off, ball.RADIUS):
		slide_hit = true
		ball.request_tackle.rpc_id(1, slide_dir)


func _build_body(id: int) -> void:
	# layer 2 = player bodies: collide with the world (1) and with other players and bots (2)
	collision_mask = 3
	# don't get carried along when standing on someone
	platform_floor_layers = 1
	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.8
	collision.shape = capsule
	collision.position.y = 0.9
	add_child(collision)

	# What other players see (hidden for the local player, the camera is inside it).
	visual = Node3D.new()
	visual.visible = is_bot or not is_multiplayer_authority()
	add_child(visual)

	if DisplayServer.get_name() != "headless":
		var main := get_node_or_null("../..")
		if main != null and main.has_method("get_player_model_instance"):
			player_model = main.get_player_model_instance() as Node3D
		if player_model != null:
			player_model.name = "CartoonSkeleton"
			player_model.scale = Vector3.ONE * 0.6
			player_model.rotation.y = PI   # the model faces +Z, the game runs toward -Z
			visual.add_child(player_model)
			animator = SKELETON_ANIM.new()
			add_child(animator)
			animator.setup(player_model, self)
			shirt = SHIRT.dress(player_model)
		else:
			push_error("Player skeleton model is unavailable; using the capsule fallback.")
			var body := MeshInstance3D.new()
			var capsule_mesh := CapsuleMesh.new()
			capsule_mesh.radius = 0.4
			capsule_mesh.height = 1.8
			body.mesh = capsule_mesh
			body.position.y = 0.9
			body_mat = StandardMaterial3D.new()
			body_mat.albedo_color = Color.from_hsv(float(absi(id) % 360) / 360.0, 0.75, 0.95)
			body.material_override = body_mat
			visual.add_child(body)

			var nose := MeshInstance3D.new()
			var nose_mesh := BoxMesh.new()
			nose_mesh.size = Vector3(0.3, 0.2, 0.5)
			nose.mesh = nose_mesh
			nose.position = Vector3(0, 1.5, -0.45)
			var nose_mat := StandardMaterial3D.new()
			nose_mat.albedo_color = Color(0.1, 0.1, 0.1)
			nose.material_override = nose_mat
			visual.add_child(nose)

		# Name above the head. fixed_size keeps it the same size on screen at any distance;
		# make pixel_size bigger / smaller to resize it. It is under "visual", so it is hidden
		# for your own player.
		name_tag = Label3D.new()
		name_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		name_tag.fixed_size = true
		name_tag.pixel_size = 0.00068
		name_tag.font_size = 64
		name_tag.outline_size = 16
		name_tag.outline_modulate = Color(0.08, 0.1, 0.25, 0.9)
		name_tag.position = Vector3(0.0, 2.3, 0.0)
		visual.add_child(name_tag)

	head = Node3D.new()
	head.name = "Head"
	head.position.y = 1.6
	add_child(head)
	camera = Camera3D.new()
	camera.fov = 80.0
	head.add_child(camera)


func _physics_process(delta: float) -> void:
	if not is_multiplayer_authority():
		return
	slow_left -= delta
	if is_bot:
		_bot_physics(delta)
		return
	if _settings_open:
		velocity = Vector3.ZERO
		move_and_slide()
		return
	# no stamina bar behind the end-of-match buttons
	if stamina_tab != null:
		stamina_tab.visible = _match_is_active()
	if not _match_is_active():
		_stop_steer()
		_cancel_charge()
		velocity = Vector3.ZERO
		return
	_update_steer(delta)
	_update_ball_distance()
	kick_window -= delta
	if charging:
		charge = minf(charge + delta / CHARGE_TIME, 1.0)
		charge_bar.value = charge
		# green -> yellow -> red as the shot gets stronger
		charge_fill.bg_color = Color(0.35, 0.82, 0.8).lerp(Color(1.0, 0.8, 0.38), minf(charge * 2.0, 1.0)).lerp(Color(0.95, 0.42, 0.4), clampf(charge * 2.0 - 1.0, 0.0, 1.0))

	var input_dir := Vector2(Input.get_axis("q", "d"), Input.get_axis("z", "s")).limit_length(1.0)
	var direction := global_transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)
	slide_cooldown -= delta
	regen_delay -= delta

	coyote_left = COYOTE_TIME if is_on_floor() else coyote_left - delta
	jump_buffer_left -= delta
	if Input.is_action_just_pressed("jump"):
		jump_buffer_left = JUMP_BUFFER
	if not is_on_floor():
		# fall a bit faster than we rise, so jumps feel less floaty
		velocity.y -= gravity * (1.35 if velocity.y < 0.0 else 1.0) * delta
	# jumping also cancels the second half of a slide
	if jump_buffer_left > 0.0 and coyote_left > 0.0 and slide_left <= SLIDE_TIME * 0.5 and stamina >= JUMP_COST:
		velocity.y = jump_velocity
		stamina -= JUMP_COST
		regen_delay = 0.8
		slide_left = 0.0
		jump_buffer_left = 0.0
		coyote_left = 0.0

	var sprinting := Input.is_action_pressed("sprint") and not exhausted and input_dir != Vector2.ZERO and slide_left <= 0.0
	if sprinting:
		stamina -= SPRINT_COST * delta
		regen_delay = 0.8
	elif regen_delay <= 0.0:
		stamina += STAMINA_REGEN * delta
	stamina = clampf(stamina, 0.0, MAX_STAMINA)
	if stamina <= 0.0:
		exhausted = true
	elif stamina >= 25.0:
		exhausted = false

	if slide_left > 0.0:
		slide_left -= delta
		var t := clampf(slide_left / SLIDE_TIME, 0.0, 1.0)
		velocity.x = slide_dir.x * lerpf(4.0, SLIDE_SPEED, t)
		velocity.z = slide_dir.z * lerpf(4.0, SLIDE_SPEED, t)
		_try_steal()
	else:
		var target_speed := sprint_speed if sprinting else speed
		if slow_left > 0.0:
			target_speed *= TACKLED_SPEED
		var rate := accel if input_dir != Vector2.ZERO else accel * 1.4
		if input_dir != Vector2.ZERO and Vector2(velocity.x, velocity.z).dot(Vector2(direction.x, direction.z)) < 0.0:
			rate = accel * 1.8  # plant the foot and turn back quickly
		if not is_on_floor():
			rate = accel * 0.3  # less control in the air
		var blend := 1.0 - exp(-rate * delta)
		velocity.x = lerpf(velocity.x, direction.x * target_speed, blend)
		velocity.z = lerpf(velocity.z, direction.z * target_speed, blend)
	move_and_slide()

	head.position.y = lerpf(head.position.y, 0.75 if slide_left > 0.0 else 1.6, 1.0 - exp(-12.0 * delta))
	# the view pulls in while you charge a shot, then punches out when you let go
	var fov_target := base_fov + (7.0 if sprinting else 0.0)
	if charging:
		fov_target -= 5.0 * charge
	fov_target += punch * 6.0
	camera.fov = lerpf(camera.fov, fov_target, 1.0 - exp(-(16.0 if punch > 0.05 else 6.0) * delta))
	punch = move_toward(punch, 0.0, delta * 3.5)
	if stamina_bar != null:
		stamina_bar.value = stamina
		var stamina_ratio := stamina / MAX_STAMINA
		if exhausted:
			stamina_fill.bg_color = Color(0.95, 0.45, 0.42)
		elif stamina_ratio < 0.3:
			stamina_fill.bg_color = Color(1.0, 0.78, 0.38)   # getting low
		else:
			stamina_fill.bg_color = Color(0.35, 0.82, 0.8)
		# fade the bar out while it is full so it does not clutter the screen
		var stamina_full := stamina_ratio >= 0.995 and not exhausted
		stamina_tab.modulate.a = lerpf(stamina_tab.modulate.a, 0.55 if stamina_full else 1.0, 1.0 - exp(-6.0 * delta))


func _unhandled_input(event: InputEvent) -> void:
	if not is_multiplayer_authority() or is_bot:
		return

	if event.is_action_pressed("ui_cancel") and not (event is InputEventKey and event.echo):
		if _settings_open:
			_close_settings_menu()
		else:
			_open_settings_menu()
		get_viewport().set_input_as_handled()
		return
	if _settings_open:
		return

	if event is InputEventMouseMotion:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			# kick still held after the shot: the mouse steers the ball, not the camera
			if steer_button != "":
				steer_mouse += event.relative
				return
			rotate_y(-deg_to_rad(event.relative.x * sensitivity))
			var pitch := head.rotation.x - deg_to_rad(event.relative.y * sensitivity)
			head.rotation.x = clampf(pitch, deg_to_rad(-80.0), deg_to_rad(85.0))
		return

	# first click after Esc just gives the mouse back to the game
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not get_tree().current_scene.match_over:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	if not _match_is_active():
		return

	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_E:
		_start_slide()
		return

	# left click: hold to charge, release to shoot.
	# While your shot is in the air, press and hold again to steer it.
	if event.is_action_pressed("lmb"):
		if not _try_steer("lmb"):
			lob_aiming = false   # left click while aiming cancels the lob
			charging = true
			charge = 0.0
			charge_bar.value = 0.0
			charge_tab.visible = true
	elif charging and event.is_action_released("lmb"):
		_release_charge()
	elif event.is_action_pressed("rmb"):
		if not _try_steer("rmb"):
			_cancel_charge()
			lob_aiming = true    # hold to aim, let go to lob
	elif lob_aiming and event.is_action_released("rmb"):
		lob_aiming = false
		_lob()
	elif steer_button != "" and event.is_action_released(steer_button):
		_stop_steer()
	elif event.is_action_pressed("scroll_up"):
		_lift()               # pop the ball straight up (middle click)
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
		_show_pass_request()


func _kick(up_amount: float, power: float) -> bool:
	if not _match_is_active():
		return false
	var ball = get_node_or_null("../../Ball")
	if ball == null:
		return false
	if ball.global_position.distance_to(global_position) > KICK_RANGE or not ball.can_play(str(name)):
		return false
	var dir := _kick_direction(up_amount)
	# The server decides: it checks the distance and moves the ball.
	var curve := _kick_curve()
	ball.predict_kick(dir, power, curve)   # shows the shot now instead of after the round trip
	ball.request_kick.rpc_id(1, dir, power, curve)
	kick_window = STEER_TIME
	return true


func _match_is_active() -> bool:
	# Movement is also allowed while waiting in the ready room.
	var session := get_tree().current_scene
	return session != null and (bool(session.get("match_active")) or bool(session.get("prematch")))


# ---------------------------------------------------------------- AI players

func _bot_physics(delta: float) -> void:
	# Runs on the host only. bot_brain.gd decides where to go, this moves the body.
	var session := get_tree().current_scene
	var playing: bool = session != null and bool(session.get("match_active")) and not bool(session.get("goal_locked"))
	var dir := Vector3.ZERO
	var sprinting := false
	var room_side := 1.0 if is_bot and team_name() == "orange" else -1.0
	if in_tunnel and global_position.x * room_side < 19.5:
		in_tunnel = false
	if in_tunnel and playing:
		# head for the middle of the gate, then out onto the pitch
		dir = Vector3(-room_side, 0.0, clampf(-global_position.z * 1.5, -1.5, 1.5)).normalized()
		rotation.y = atan2(-dir.x, -dir.z)
	elif bot_brain != null:
		if playing:
			bot_brain.update(delta)
			dir = bot_brain.move_dir
			sprinting = bot_brain.want_sprint and not exhausted and dir.length() > 0.2
		else:
			bot_brain.stop()
	_bot_slide_cd -= delta
	if playing and not in_tunnel:
		_bot_try_slide()
	if sprinting:
		stamina -= SPRINT_COST * delta
		regen_delay = 0.8
	else:
		regen_delay -= delta
		if regen_delay <= 0.0:
			stamina += STAMINA_REGEN * delta
	stamina = clampf(stamina, 0.0, MAX_STAMINA)
	if stamina <= 0.0:
		exhausted = true
	elif stamina >= 25.0:
		exhausted = false
	if not is_on_floor():
		velocity.y -= gravity * delta
	var target_speed := BOT_SPRINT_SPEED if sprinting else BOT_SPEED
	if slow_left > 0.0:
		target_speed *= TACKLED_SPEED
	# plant the foot to turn back, and brake harder than accelerating (same as a human player)
	var rate := accel
	if Vector2(velocity.x, velocity.z).dot(Vector2(dir.x, dir.z)) < 0.0:
		rate = accel * 1.8
	elif dir.length() < 0.2:
		rate = accel * 1.4
	var blend := 1.0 - exp(-rate * delta)
	velocity.x = lerpf(velocity.x, dir.x * target_speed, blend)
	velocity.z = lerpf(velocity.z, dir.z * target_speed, blend)
	if slide_left > 0.0:
		slide_left -= delta
		var t := clampf(slide_left / SLIDE_TIME, 0.0, 1.0)
		velocity.x = slide_dir.x * lerpf(4.0, SLIDE_SPEED, t)
		velocity.z = slide_dir.z * lerpf(4.0, SLIDE_SPEED, t)
		_bot_slide_hit()
	move_and_slide()


# bots slide when an opponent controls the ball close by
func _bot_try_slide() -> void:
	var ball = get_node_or_null("../../Ball")
	if ball == null or slide_left > 0.0 or _bot_slide_cd > 0.0 or stamina < SLIDE_COST or not is_on_floor():
		return
	if ball.can_play(str(name)) or ball.lift_blocks(str(name)) or ball._dribbler == "":
		return
	var holder := get_parent().get_node_or_null(NodePath(ball._dribbler))
	if holder == null or holder.team_name() == team_name():
		return
	var off: Vector3 = ball.global_position - global_position
	off.y = 0.0
	if off.length() > 3.2 or off.length() < 0.01:
		return
	stamina -= SLIDE_COST
	regen_delay = 0.8
	slide_left = SLIDE_TIME
	slide_hit = false
	slide_dir = off.normalized()
	rotation.y = atan2(-slide_dir.x, -slide_dir.z)
	_bot_slide_cd = randf_range(2.0, 3.5)   # not every time, so you can dodge them
	_show_slide.rpc()


func _bot_slide_hit() -> void:
	var ball = get_node_or_null("../../Ball")
	if ball == null or slide_hit:
		return
	var off: Vector3 = ball.global_position - global_position
	var height := off.y
	off.y = 0.0
	if height < 1.0 and _slide_touches(off, ball.RADIUS):
		slide_hit = true
		ball.bot_tackle(self, slide_dir)
