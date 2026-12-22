extends Node
# Pre-match team select. The host owns the list of teams and sends it to everyone.

const GLASS := preload("res://glass_ui.gd")
const DAY_NIGHT := preload("res://day_night.gd")
const MAX_PER_TEAM := 4   # 4 per team, empty spots are filled with AI players
const BLUE := Color(0.33, 0.55, 0.92)
const ORANGE := Color(0.96, 0.58, 0.28)
const NEUTRAL := Color(0.56, 0.58, 0.74)

var main: Node
# On the dedicated (Render) server the match no longer starts by itself when the first
# player picks a team: the host presses START MATCH. Set to true for the old behaviour.
const DEDICATED_AUTOSTART := false

var teams := {}       # peer id -> "" / "blue" / "orange"
var names := {}       # peer id -> display name
var host_id := 0      # peer id of the host (0 = nobody yet)
var join_order: Array[int] = []   # oldest first, the next host is taken from here
var started := false

var layer: CanvasLayer
var extra_layer: CanvasLayer
var lists := {}
var join_buttons := {}
var column_counts := {}   # team -> Label showing "1 / 4"
var hint: Label
var sky_buttons: Array = []   # [DAY, NIGHT]
var start_button: Control
var balance_button: Control
var change_button: Control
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
	# a faint lavender veil so the glass cards read well over the arena
	var veil := ColorRect.new()
	veil.color = Color(0.42, 0.22, 0.34, 0.16)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(veil)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	root.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	center.add_child(box)

	box.add_child(GLASS.IconRect.new("ball", 40.0, GLASS.Pastel.NAVY))
	var heading := GLASS.Pastel.label("CHOOSE YOUR TEAM", 46, Color.WHITE, 800, 1, HORIZONTAL_ALIGNMENT_CENTER)
	heading.add_theme_color_override("font_shadow_color", Color(0.42, 0.22, 0.34, 0.45))
	heading.add_theme_constant_override("shadow_offset_y", 3)
	heading.add_theme_color_override("font_outline_color", GLASS.Pastel.NAVY)
	heading.add_theme_constant_override("outline_size", 10)
	box.add_child(heading)
	var info := GLASS.Pastel.label(_info_text(), 15, Color(1, 1, 1, 0.9), 600, 2, HORIZONTAL_ALIGNMENT_CENTER)
	info.name = "Info"
	info.add_theme_color_override("font_shadow_color", Color(0.42, 0.22, 0.34, 0.4))
	info.add_theme_constant_override("shadow_offset_y", 2)
	box.add_child(info)
	box.add_child(Control.new())   # a little breathing room above the cards

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(row)
	_column(row, "blue", "BLUE TEAM", BLUE, "JOIN BLUE")
	_column(row, "", "NO TEAM", NEUTRAL, "LEAVE TEAM")
	_column(row, "orange", "ORANGE TEAM", ORANGE, "JOIN ORANGE")

	hint = GLASS.Pastel.label("", 15, Color(1, 1, 1, 0.92), 600, 0, HORIZONTAL_ALIGNMENT_CENTER)
	hint.add_theme_color_override("font_shadow_color", Color(0.42, 0.22, 0.34, 0.45))
	hint.add_theme_constant_override("shadow_offset_y", 2)
	hint.add_theme_color_override("font_outline_color", GLASS.Pastel.NAVY)
	hint.add_theme_constant_override("outline_size", 6)
	box.add_child(hint)
	var sky_row := HBoxContainer.new()
	sky_row.alignment = BoxContainer.ALIGNMENT_CENTER
	sky_row.add_theme_constant_override("separation", 12)
	box.add_child(sky_row)
	for night_choice in [false, true]:
		var choice := GLASS.PillButton.new("NIGHT" if night_choice else "DAY", "outline", 17)
		choice.custom_minimum_size = Vector2(160, 50)
		choice.pressed.connect(func(): DAY_NIGHT.is_night = night_choice)
		sky_row.add_child(choice)
		sky_buttons.append(choice)
	var bottom := HBoxContainer.new()
	bottom.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom.add_theme_constant_override("separation", 16)
	box.add_child(bottom)
	balance_button = GLASS.PillButton.new("AUTO BALANCE", "outline", 17)
	balance_button.custom_minimum_size = Vector2(230, 54)
	balance_button.pressed.connect(func(): request_balance.rpc_id(1))
	bottom.add_child(balance_button)
	start_button = GLASS.PillButton.new("START MATCH", "mint", 19)
	start_button.custom_minimum_size = Vector2(250, 58)
	start_button.pressed.connect(func(): request_start.rpc_id(1))
	bottom.add_child(start_button)

	extra_layer = CanvasLayer.new()
	extra_layer.layer = 7
	extra_layer.visible = false
	add_child(extra_layer)
	change_button = GLASS.PillButton.new("CHANGE TEAMS", "outline", 17)
	change_button.pressed.connect(back_to_lobby)
	extra_layer.add_child(change_button)
	change_button.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	change_button.offset_left = -120
	change_button.offset_right = 120
	change_button.offset_top = -250   # above PLAY AGAIN, not on top of it
	change_button.offset_bottom = -194


func _info_text() -> String:
	# "HOSTING  •  192.168.1.125" for the host, "Connected to ..." for everybody else.
	var text: String = main.hud_info
	if not text.begins_with("HOSTING"):
		return text.replace("\n", "  •  ")
	var pieces := PackedStringArray()
	var first := true
	for line in text.split("\n"):
		if first:
			first = false
			continue
		pieces.append(line.trim_prefix("LAN / VPN IPs: "))
	if pieces.is_empty():
		return "HOSTING"
	return "HOSTING  •  " + "  •  ".join(pieces)


func _deep(team: String) -> Color:
	if team == "blue":
		return GLASS.Pastel.BLUE_DEEP
	if team == "orange":
		return GLASS.Pastel.ORANGE_DEEP
	return GLASS.Pastel.MUTED


func _column(row: HBoxContainer, team: String, title: String, color: Color, button_text: String) -> void:
	var tint := Color(1, 1, 1, 0.45)
	var tint2 := Color(0.93, 0.9, 1.0, 0.32)
	var kind := "outline"
	if team == "blue":
		tint = Color(0.72, 0.84, 1.0, 0.5)
		tint2 = Color(0.8, 0.84, 1.0, 0.38)
		kind = "blue"
	elif team == "orange":
		tint = Color(1.0, 0.86, 0.76, 0.5)
		tint2 = Color(1.0, 0.84, 0.84, 0.38)
		kind = "orange"
	var panel := GLASS.GlassPanel.new(28.0, 20, tint, tint2)
	panel.custom_minimum_size = Vector2(298, 400)
	row.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	panel.body.add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	col.add_child(head)
	head.add_child(GLASS.IconRect.new("shield" if team != "" else "noshield", 24.0, color, Color(1, 1, 1, 0.9)))
	var name_label := GLASS.Pastel.label(title, 21, _deep(team), 800, 1)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_label)
	if team != "":
		var count := GLASS.Pastel.label("0 / %d" % MAX_PER_TEAM, 19, _deep(team), 600)
		head.add_child(count)
		column_counts[team] = count
	var title_rule := ColorRect.new()
	title_rule.color = Color(1, 1, 1, 0.75)
	title_rule.custom_minimum_size = Vector2(0, 1.5)
	title_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(title_rule)

	var list := VBoxContainer.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	col.add_child(list)
	lists[team] = list

	var b := GLASS.PillButton.new(button_text, kind, 17)
	b.custom_minimum_size = Vector2(0, 52)
	b.pressed.connect(func(): request_team.rpc_id(1, team))
	col.add_child(b)
	join_buttons[team] = b


func _player_chip(text: String, accent: Color, is_me: bool, is_open_slot: bool = false, is_host: bool = false) -> Control:
	var chip := PanelContainer.new()
	var bg := Color(1, 1, 1, 0.85) if is_me else Color(1, 1, 1, 0.55)
	var border := Color(1, 1, 1, 1.0) if is_me else Color(1, 1, 1, 0.8)
	if is_open_slot:
		bg = Color(1, 1, 1, 0.34)
		border = Color(1, 1, 1, 0.5)
	chip.add_theme_stylebox_override("panel", main._box_style(bg, border, 1, 14, 14, 10))
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	chip.add_child(line)
	var dot := Panel.new()
	dot.custom_minimum_size = Vector2(9, 9)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var dot_color := accent
	if is_open_slot:
		dot_color = Color(0.6, 0.62, 0.74, 0.55)
	dot.add_theme_stylebox_override("panel", main._box_style(dot_color, Color(0, 0, 0, 0), 0, 5, 0, 0))
	line.add_child(dot)
	var name_color := GLASS.Pastel.NAVY
	if is_open_slot:
		name_color = GLASS.Pastel.SOFT
	var name_label := GLASS.Pastel.label(text, 17, name_color, 500 if is_open_slot else 600)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(name_label)
	if is_host:
		line.add_child(GLASS.IconRect.new("crown", 18.0, GLASS.Pastel.GOLD))
	return chip


func host_opened() -> void:
	# Pressing HOST GAME: you are peer 1 and the host. On the dedicated server nobody is
	# the host until the first player connects.
	teams = {} if main.is_dedicated_server else {1: ""}
	names = {} if main.is_dedicated_server else {1: Network.player_name}
	join_order.clear()
	if not main.is_dedicated_server:
		join_order.append(1)
	host_id = 0 if main.is_dedicated_server else 1
	started = false
	_push()


func add_peer(id: int) -> void:
	teams[id] = ""
	if not join_order.has(id):
		join_order.append(id)
	if host_id == 0:
		host_id = id   # first player in becomes the host
	_push()


func remove_peer(id: int) -> void:
	teams.erase(id)
	names.erase(id)
	join_order.erase(id)
	if host_id == id:
		host_id = join_order[0] if not join_order.is_empty() else 0   # next oldest player
		# online server: the match ends with its host, the next one starts from scratch
		if main.is_dedicated_server:
			started = false
			for other in teams:
				teams[other] = ""
			main.stop_match()
	_push()
	main.balance_bots()


func _push() -> void:
	if multiplayer.is_server():
		_sync.rpc(teams, started, names, host_id)


@rpc("authority", "call_local", "reliable")
func _sync(new_teams: Dictionary, is_started: bool, new_names: Dictionary, new_host_id: int) -> void:
	teams = new_teams
	started = is_started
	names = new_names
	host_id = new_host_id
	refresh()
	if main.players != null:
		for p in main.players.get_children():
			p.apply_team()
			p.apply_name()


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
	layer.find_child("Info", true, false).text = _info_text()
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
			var text: String = names.get(id, "Player %d" % number)
			if id == me:
				text += " (you)"
			var accent: Color = BLUE if team == "blue" else (ORANGE if team == "orange" else NEUTRAL)
			list.add_child(_player_chip(text, accent, id == me, false, id == host_id))
		if team != "":
			var taken: int = teams.values().count(team)
			var team_color: Color = BLUE if team == "blue" else ORANGE
			column_counts[team].text = "%d / %d" % [taken, MAX_PER_TEAM]
			for _slot in range(taken, MAX_PER_TEAM):
				list.add_child(_player_chip("Open slot (AI)", team_color, false, true))
		elif list.get_child_count() == 0:
			var waiting_label := GLASS.Pastel.label("Waiting for players...", 16, GLASS.Pastel.SOFT, 500, 0, HORIZONTAL_ALIGNMENT_CENTER)
			waiting_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
			waiting_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			list.add_child(waiting_label)
		join_buttons[team].disabled = teams[me] == team or (team != "" and teams.values().count(team) >= MAX_PER_TEAM)
	var waiting: int = teams.values().count("")
	var host_here := local_is_host()
	var dedicated := not teams.has(1)   # on a dedicated server peer 1 is not a player
	start_button.visible = host_here and not started
	balance_button.visible = host_here and not started
	# on a dedicated server players who are still choosing do not block the start
	start_button.disabled = (teams[me] == "") if dedicated else (waiting > 0)
	if started:
		hint.text = "The match has already started. Pick a team to jump in."
	elif host_here and dedicated and teams[me] == "":
		hint.text = "You are the host. Pick a team, then press START MATCH"
	elif waiting > 0 and not dedicated:
		hint.text = "Waiting for %d player(s) to pick a team" % waiting
	elif host_here:
		hint.text = "Empty slots will be filled with AI players"
	else:
		hint.text = "Waiting for %s (host) to start the match" % name_of(host_id)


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
		main.balance_bots()
	elif DEDICATED_AUTOSTART and main.is_dedicated_server and team != "":
		_start_dedicated_match()


# ---- names and host ----------------------------------------------------------------
# The host is the first player to enter the server (peer 1 when you press HOST GAME).
# If the host leaves, the player who has been in the longest becomes the new host.

func name_of(id: int) -> String:
	return String(names.get(id, "Player"))


func local_is_host() -> bool:
	return host_id != 0 and multiplayer.multiplayer_peer != null and multiplayer.get_unique_id() == host_id


func _sender_is_host() -> bool:
	if not multiplayer.is_server():
		return false
	var id := multiplayer.get_remote_sender_id()
	if id == 0:
		id = 1
	return id == host_id


func send_name() -> void:
	# Clients tell the server their name right after connecting.
	if multiplayer.multiplayer_peer != null and not multiplayer.is_server():
		register_name.rpc_id(1, Network.player_name)


@rpc("any_peer", "call_remote", "reliable")
func register_name(raw_name: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if id == 0:
		return
	names[id] = _unique_name(id, Network.sanitize_name(raw_name))
	_push()


func _unique_name(id: int, wanted: String) -> String:
	var base := wanted if wanted != "" else "Player"
	var candidate := base
	var n := 2
	while _name_taken(id, candidate):
		var suffix := " %d" % n
		candidate = base.substr(0, Network.NAME_MAX_LENGTH - suffix.length()).strip_edges() + suffix
		n += 1
	return candidate


func _name_taken(id: int, candidate: String) -> bool:
	for other in names:
		if other != id and String(names[other]).to_lower() == candidate.to_lower():
			return true
	return false


@rpc("any_peer", "call_local", "reliable")
func request_start() -> void:
	if not _sender_is_host():
		return
	if main.is_dedicated_server:
		if teams.get(host_id, "") != "":
			_start_dedicated_match()
	else:
		start_match()


@rpc("any_peer", "call_local", "reliable")
func request_balance() -> void:
	if _sender_is_host():
		auto_balance()


@rpc("any_peer", "call_local", "reliable")
func request_bots(amount: int) -> void:
	if _sender_is_host():
		main._adjust_bots(clampi(amount, -1, 1))


func _start_dedicated_match() -> void:
	if not multiplayer.is_server() or started or not main.is_dedicated_server:
		return
	started = true
	main.bot_adjustment = 0
	_push()
	for id in teams:
		if teams[id] != "":
			main._add_player(id)
	main.balance_bots()
	main._begin_prematch()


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
	main.bot_adjustment = 0
	_push()
	for id in teams:
		main._add_player(id)
	main.balance_bots()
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
	# the chosen sky is the highlighted one
	for i in sky_buttons.size():
		var kind := "primary" if int(DAY_NIGHT.is_night) == i else "outline"
		if sky_buttons[i].kind != kind:
			sky_buttons[i].kind = kind
			sky_buttons[i].queue_redraw()
	extra_layer.visible = started and main.match_over and multiplayer.is_server() and not layer.visible
