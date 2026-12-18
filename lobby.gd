extends Node
# Pre-match team select. The host owns the list of teams and sends it to everyone.

const MAX_PER_TEAM := 6
const BLUE := Color(0.35, 0.62, 1.0)
const ORANGE := Color(1.0, 0.6, 0.2)

var main: Node
var teams := {}       # peer id -> "" / "blue" / "orange"
var started := false

var layer: CanvasLayer
var extra_layer: CanvasLayer
var lists := {}
var join_buttons := {}
var hint: Label
var start_button: Button
var balance_button: Button
var change_button: Button
var cam: Camera3D


func _ready() -> void:
	main = get_parent()
	cam = Camera3D.new()
	add_child(cam)
	cam.look_at_from_position(Vector3(-30, 14, -38), Vector3(4, 0, 8))
	_build_ui()


func _build_ui() -> void:
	layer = CanvasLayer.new()
	layer.layer = 8
	layer.visible = false
	add_child(layer)
	var root := Control.new()
	root.theme = main._get_ui_theme()
	layer.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.02, 0.06, 0.5)
	root.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	root.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	center.add_child(box)

	box.add_child(_label("CHOOSE YOUR TEAM", 42, Color.WHITE))
	var info := _label(main.hud_info, 14, Color(0.75, 0.8, 0.88))
	info.name = "Info"
	box.add_child(info)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	box.add_child(row)
	_column(row, "blue", "BLUE", BLUE, "Join Blue")
	_column(row, "", "NO TEAM", Color(0.65, 0.7, 0.78), "Leave team")
	_column(row, "orange", "ORANGE", ORANGE, "Join Orange")

	hint = _label("", 16, Color(1.0, 0.82, 0.5))
	box.add_child(hint)
	var bottom := HBoxContainer.new()
	bottom.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom.add_theme_constant_override("separation", 12)
	box.add_child(bottom)
	balance_button = Button.new()
	balance_button.text = "Auto balance"
	balance_button.custom_minimum_size = Vector2(200, 54)
	balance_button.pressed.connect(auto_balance)
	bottom.add_child(balance_button)
	start_button = Button.new()
	start_button.text = "Start match"
	start_button.theme_type_variation = "PrimaryButton"
	start_button.custom_minimum_size = Vector2(260, 54)
	start_button.pressed.connect(start_match)
	bottom.add_child(start_button)

	extra_layer = CanvasLayer.new()
	extra_layer.layer = 7
	extra_layer.visible = false
	add_child(extra_layer)
	change_button = Button.new()
	change_button.theme = main._get_ui_theme()
	change_button.text = "Change teams"
	change_button.pressed.connect(back_to_lobby)
	extra_layer.add_child(change_button)
	change_button.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	change_button.offset_left = -110
	change_button.offset_right = 110
	change_button.offset_top = -184
	change_button.offset_bottom = -132


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _column(row: HBoxContainer, team: String, title: String, color: Color, button_text: String) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(290, 380)
	panel.add_theme_stylebox_override("panel", main._box_style(Color(color.r * 0.25, color.g * 0.25, color.b * 0.25, 0.9), color, 2, 18, 16, 16))
	row.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	col.add_child(_label(title, 26, color))
	var list := VBoxContainer.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	col.add_child(list)
	lists[team] = list
	var b := Button.new()
	b.text = button_text
	b.custom_minimum_size = Vector2(0, 48)
	b.pressed.connect(func(): request_team.rpc_id(1, team))
	col.add_child(b)
	join_buttons[team] = b


func host_opened() -> void:
	teams = {1: ""}
	started = false
	_push()


func add_peer(id: int) -> void:
	teams[id] = ""
	_push()


func remove_peer(id: int) -> void:
	teams.erase(id)
	_push()


func _push() -> void:
	if multiplayer.is_server():
		_sync.rpc(teams, started)


@rpc("authority", "call_local", "reliable")
func _sync(new_teams: Dictionary, is_started: bool) -> void:
	teams = new_teams
	started = is_started
	refresh()
	if main.players != null:
		for p in main.players.get_children():
			p.apply_team()


func refresh() -> void:
	var me := multiplayer.get_unique_id()
	if not teams.has(me):
		return
	var choosing: bool = not started or teams[me] == ""
	if choosing and not layer.visible:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif not choosing and layer.visible:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	layer.visible = choosing
	if main.hud_root != null:
		main.hud_root.visible = not choosing
	if choosing:
		cam.make_current()
	layer.find_child("Info", true, false).text = main.hud_info
	for team in lists:
		var list: VBoxContainer = lists[team]
		for c in list.get_children():
			list.remove_child(c)
			c.queue_free()
		var number := 0
		for id in teams:
			number += 1
			if teams[id] != team:
				continue
			var text: String = "Host" if id == 1 else "Player %d" % number
			if id == me:
				text += "  (you)"
			list.add_child(_label(text, 20, Color(1, 0.92, 0.45) if id == me else Color.WHITE))
		join_buttons[team].disabled = teams[me] == team or (team != "" and teams.values().count(team) >= MAX_PER_TEAM)
	var waiting: int = teams.values().count("")
	var host := multiplayer.is_server()
	start_button.visible = host and not started
	balance_button.visible = host and not started
	start_button.disabled = waiting > 0
	if started:
		hint.text = "The match has already started. Pick a team to jump in."
	elif waiting > 0:
		hint.text = "Waiting for %d player(s) to pick a team" % waiting
	elif host:
		hint.text = "Everyone is ready"
	else:
		hint.text = "Waiting for the host to start the match"


@rpc("any_peer", "call_local", "reliable")
func request_team(team: String) -> void:
	if not multiplayer.is_server() or team not in ["", "blue", "orange"]:
		return
	var id := multiplayer.get_remote_sender_id()
	if id == 0:
		id = 1
	if not teams.has(id) or (started and teams[id] != ""):
		return
	if team != "" and teams.values().count(team) >= MAX_PER_TEAM:
		return
	teams[id] = team
	_push()
	if started and team != "":
		main._add_player(id)


func auto_balance() -> void:
	if not multiplayer.is_server() or started:
		return
	var ids := teams.keys()
	ids.shuffle()
	for i in ids.size():
		teams[ids[i]] = "blue" if i % 2 == 0 else "orange"
	_push()


func start_match() -> void:
	if not multiplayer.is_server() or started or teams.values().has(""):
		return
	started = true
	_push()
	for id in teams:
		main._add_player(id)
	main._begin_prematch()


func back_to_lobby() -> void:
	if not multiplayer.is_server() or not main.match_over:
		return
	for p in main.players.get_children():
		p.queue_free()
	main._set_match_state.rpc(main.match_minutes, main.goal_limit, float(main.match_minutes * 60), 0, 0, false, false)
	started = false
	_push()


func kickoff() -> void:
	if multiplayer.is_server():
		_kickoff.rpc()


@rpc("authority", "call_local", "reliable")
func _kickoff() -> void:
	for p in main.players.get_children():
		if p.is_multiplayer_authority():
			p.to_kickoff()


func _process(_delta: float) -> void:
	extra_layer.visible = started and main.match_over and multiplayer.is_server() and not layer.visible
