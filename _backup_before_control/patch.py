import os
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
out = {}

def sub(f, old, new):
    if f not in out:
        raw = open(f, "rb").read().decode("utf-8")
        out[f] = [raw.replace("\r\n", "\n"), "\r\n" in raw]
    assert out[f][0].count(old) == 1, (f, old)
    out[f][0] = out[f][0].replace(old, new)

B = "soccer_ball.gd"
sub(B, "const DRIBBLE_RANGE := BODY_TOUCH_RANGE # possession starts only at player-ball contact",
       "const DRIBBLE_RANGE := 1.6     # control radius: a loose ball this close in front of you is yours")
sub(B, "_sync_state.rpc(global_position, Quaternion(global_transform.basis))",
       "# while someone controls the ball, player bodies can't knock it away\n\t\tcollision_mask = 1 if _dribbler != \"\" else 3\n\t\t_sync_state.rpc(global_position, Quaternion(global_transform.basis), _dribbler)")
sub(B, "func _sync_state(pos: Vector3, rot: Quaternion) -> void:\n",
       "func _sync_state(pos: Vector3, rot: Quaternion, holder: String) -> void:\n\t_dribbler = holder\n")
sub(B, "if not keeping and height > -0.2",
       "var protected := _dribbler != \"\" and str(p.name) != _dribbler\n\t\t\tif not keeping and not protected and height > -0.2")
sub(B, "\tfor p: Node3D in players.get_children():\n\t\tvar off := global_position - p.global_position\n",
       "\t# while the holder has it, nobody else can take it just by walking up\n\tvar held := _dribbler != \"\" and players.has_node(NodePath(_dribbler))\n\tfor p: Node3D in players.get_children():\n\t\tif held and str(p.name) != _dribbler:\n\t\t\tcontinue\n\t\tvar off := global_position - p.global_position\n")
sub(B, "# any player -> server: \"I slid into the ball, give it to me\"",
       "# true if this player may kick the ball: it is loose, or it is theirs\nfunc can_play(player_name: String) -> bool:\n\treturn _dribbler == \"\" or _dribbler == player_name\n\n\n# any player -> server: \"I slid into the ball, give it to me\"")
sub(B, "if player == null or player.global_position.distance_to(global_position) > 3.2:\n\t\treturn\n\tdirection.y",
       "_apply_tackle(player, direction)\n\n\n# host only: an AI player's slide\nfunc bot_tackle(player: Node3D, direction: Vector3) -> void:\n\tif multiplayer.is_server():\n\t\t_apply_tackle(player, direction)\n\n\nfunc _apply_tackle(player: Node3D, direction: Vector3) -> void:\n\tif player == null or player.global_position.distance_to(global_position) > 3.2:\n\t\treturn\n\tdirection.y")
sub(B, "\t_no_dribble = 0.35\n", "\t_no_dribble = 0.35\n\t_dribbler = \"\"\n")
sub(B, "\tif player == null:\n\t\treturn\n\tif player.global_position.distance_to(global_position) > SERVER_KICK_RANGE:",
       "\tif player == null or not can_play(str(player.name)):\n\t\treturn\n\tif player.global_position.distance_to(global_position) > SERVER_KICK_RANGE:")
sub(B, "\tif player == null:\n\t\treturn\n\tvar off := global_position - player.global_position",
       "\tif player == null or not can_play(str(player.name)):\n\t\treturn\n\tvar off := global_position - player.global_position")

P = "soccer_player.gd"
sub(P, "const DEFAULT_VOLUME := 1.0\n", "const DEFAULT_VOLUME := 1.0\nconst DEFAULT_FOV := 80.0\n")
sub(P, "var _volume_value: Label\n", "var _volume_value: Label\nvar _fov_value: Label\nvar base_fov := DEFAULT_FOV\nvar _bot_slide_cd := 0.0\n")
sub(P, "\t\t_load_local_settings()\n", "\t\t_load_local_settings()\n\t\tcamera.fov = base_fov\n")
sub(P, "\tvar volume := clampf(float(config.get_value(\"audio\"",
       "\tbase_fov = clampf(float(config.get_value(\"video\", \"fov\", DEFAULT_FOV)), 60.0, 110.0)\n\tvar volume := clampf(float(config.get_value(\"audio\"")
sub(P, "\tvar error := config.save(SETTINGS_PATH)", "\tconfig.set_value(\"video\", \"fov\", base_fov)\n\tvar error := config.save(SETTINGS_PATH)")
sub(P, "\tvar resume := Button.new()\n", """	var fov_row := HBoxContainer.new()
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
""")
sub(P, "func _open_settings_menu() -> void:", """func _on_fov_changed(value: float) -> void:
	base_fov = value
	camera.fov = value
	_fov_value.text = "%d" % roundi(value)
	_save_local_settings()


func _open_settings_menu() -> void:""")
sub(P, "var fov_target := 87.0 if sprinting else 80.0", "var fov_target := base_fov + (7.0 if sprinting else 0.0)")
sub(P, "if ball == null or ball.global_position.distance_to(global_position) > KICK_RANGE:\n\t\treturn\n\tball.request_lift",
       "if ball == null or ball.global_position.distance_to(global_position) > KICK_RANGE or not ball.can_play(str(name)):\n\t\treturn\n\tball.request_lift")
sub(P, "\tif ball.global_position.distance_to(global_position) > KICK_RANGE:\n\t\treturn false\n",
       "\tif ball.global_position.distance_to(global_position) > KICK_RANGE or not ball.can_play(str(name)):\n\t\treturn false\n")
sub(P, "\tif sprinting:\n\t\tstamina -= SPRINT_COST * delta\n\t\tregen_delay = 0.8\n\telse:\n\t\tregen_delay -= delta",
       "\t_bot_slide_cd -= delta\n\tif playing:\n\t\t_bot_try_slide()\n\tif sprinting:\n\t\tstamina -= SPRINT_COST * delta\n\t\tregen_delay = 0.8\n\telse:\n\t\tregen_delay -= delta")
sub(P, "\tvelocity.z = lerpf(velocity.z, dir.z * target_speed, blend)\n\tmove_and_slide()",
       """	velocity.z = lerpf(velocity.z, dir.z * target_speed, blend)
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
	if ball.can_play(str(name)):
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
	if off.length() < 1.9 and height < 1.3 and off.dot(slide_dir) > -0.3:
		slide_hit = true
		ball.bot_tackle(self, slide_dir)""")

sub("bot_brain.gd", "if _chasing and d_me <= HAVE_BALL and ball_pos.y < 1.6:",
    "if _chasing and d_me <= HAVE_BALL and ball_pos.y < 1.6 and ball.can_play(str(me.name)):")

for f, (text, crlf) in out.items():
    open(f, "wb").write((text.replace("\n", "\r\n") if crlf else text).encode("utf-8"))
print("patched", list(out))
