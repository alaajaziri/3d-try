extends CharacterBody3D
# One soccer player. The node name is the peer id of the player who controls it.
# Position and rotation are synced by the "Sync" MultiplayerSynchronizer (see soccer_player.tscn).

const KICK_RANGE := 3.5

@export var speed := 9.0
@export var sprint_speed := 15.0
@export var accel := 10.0
@export var gravity := 30.0
@export var jump_velocity := 10.0
@export var sensitivity := 0.2

const MAX_STAMINA := 100.0
const SPRINT_COST := 22.0     # per second
const STAMINA_REGEN := 16.0   # per second
const JUMP_COST := 10.0
const SLIDE_COST := 25.0
const SLIDE_TIME := 0.65
const SLIDE_SPEED := 17.0
const STEER_TIME := 1.2       # how long after a kick the mouse can steer the ball

var steer_button := ""        # kick button still held: "lmb", "rmb" or none
var steer_left := 0.0
var steer_mouse := Vector2.ZERO

const CHARGE_TIME := 0.9      # seconds of holding F for full power
const COYOTE_TIME := 0.12     # can still jump just after leaving the ground
const JUMP_BUFFER := 0.12     # jump pressed just before landing still counts
var charging := false
var charge := 0.0
var charge_bar: ProgressBar
var kick_window := 0.0        # time left to steer your last shot
var coyote_left := 0.0
var jump_buffer_left := 0.0

var head: Node3D
var camera: Camera3D
var visual: Node3D
var body_mat: StandardMaterial3D
var stamina := MAX_STAMINA
var exhausted := false
var regen_delay := 0.0
var slide_left := 0.0
var slide_cooldown := 0.0
var slide_dir := Vector3.ZERO
var slide_hit := false
var stamina_bar: ProgressBar
var stamina_fill: StyleBoxFlat


func _enter_tree() -> void:
	# Only the peer whose id is the node name controls this player.
	# The synchronizer is a child, so it must share the player's authority too.
	set_multiplayer_authority(str(name).to_int(), true)


func _ready() -> void:
	var id := str(name).to_int()
	_build_body(id)
	if _in_prematch():
		_place_in_room()
	else:
		_place_at_kickoff()
	apply_team()
	if is_multiplayer_authority():
		camera.current = true
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_build_stamina_bar()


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
		ball.request_steer.rpc_id(1, steer_mouse)
		steer_mouse = Vector2.ZERO


func _teams() -> Dictionary:
	var lobby := get_node_or_null("../../Lobby")
	return lobby.teams if lobby != null else {}


func apply_team() -> void:
	match _teams().get(str(name).to_int(), ""):
		"blue":
			body_mat.albedo_color = Color(0.15, 0.42, 1.0)
		"orange":
			body_mat.albedo_color = Color(1.0, 0.45, 0.05)


func _place_at_kickoff() -> void:
	var id := str(name).to_int()
	var teams := _teams()
	var team: String = teams.get(id, "blue")
	var mates := []
	for other in teams:
		if teams[other] == team:
			mates.append(other)
	mates.sort()
	var xs := [0.0, -6.0, 6.0, -12.0, 12.0, -17.0]
	var x: float = xs[clampi(mates.find(id), 0, 5)]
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


# Ready room: everybody spawns facing the portal (-Z), in rows of 6.
func _place_in_room() -> void:
	var ids := _teams().keys()
	ids.sort()
	var idx := maxi(ids.find(str(name).to_int()), 0)
	var room_offset := Vector3(-0.4 + float(idx % 2) * 0.8, 0.2, 2.6 - floorf(idx / 2.0) * 1.2)
	position = ROOM_ORIGIN + Basis(Vector3.UP, ROOM_ROTATION_Y) * room_offset
	rotation.y = ROOM_ROTATION_Y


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
	stamina_bar = ProgressBar.new()
	stamina_bar.show_percentage = false
	stamina_bar.max_value = MAX_STAMINA
	stamina_bar.value = stamina
	stamina_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0, 0, 0, 0.55)
	back.set_corner_radius_all(7)
	stamina_fill = StyleBoxFlat.new()
	stamina_fill.set_corner_radius_all(7)
	stamina_bar.add_theme_stylebox_override("background", back)
	stamina_bar.add_theme_stylebox_override("fill", stamina_fill)
	layer.add_child(stamina_bar)
	stamina_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	stamina_bar.offset_left = -150
	stamina_bar.offset_right = 150
	stamina_bar.offset_top = -42
	stamina_bar.offset_bottom = -26

	# shot power bar, only visible while left click is held
	charge_bar = ProgressBar.new()
	charge_bar.show_percentage = false
	charge_bar.max_value = 1.0
	charge_bar.step = 0.01
	charge_bar.visible = false
	charge_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var charge_fill := StyleBoxFlat.new()
	charge_fill.bg_color = Color(1.0, 0.8, 0.1)
	charge_fill.set_corner_radius_all(7)
	charge_bar.add_theme_stylebox_override("background", back)
	charge_bar.add_theme_stylebox_override("fill", charge_fill)
	layer.add_child(charge_bar)
	charge_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	charge_bar.offset_left = -100
	charge_bar.offset_right = 100
	charge_bar.offset_top = -66
	charge_bar.offset_bottom = -52


func _cancel_charge() -> void:
	charging = false
	charge = 0.0
	if charge_bar != null:
		charge_bar.visible = false


func _release_charge() -> void:
	var p := charge
	_cancel_charge()
	_kick(lerpf(0.05, 0.3, p), lerpf(18.0, 28.0, p))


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


func _try_steal() -> void:
	if slide_hit:
		return
	var ball = get_node_or_null("../../Ball")
	if ball == null:
		return
	var off: Vector3 = ball.global_position - global_position
	var height := off.y
	off.y = 0.0
	if off.length() < 1.9 and height < 1.3 and off.dot(slide_dir) > -0.3:
		slide_hit = true
		ball.request_tackle.rpc_id(1, slide_dir)


func _build_body(id: int) -> void:
	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.8
	collision.shape = capsule
	collision.position.y = 0.9
	add_child(collision)

	# What other players see (hidden for the local player, the camera is inside it).
	visual = Node3D.new()
	visual.visible = not is_multiplayer_authority()
	add_child(visual)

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

	# small "nose" so you can see which way a player faces
	var nose := MeshInstance3D.new()
	var nose_mesh := BoxMesh.new()
	nose_mesh.size = Vector3(0.3, 0.2, 0.5)
	nose.mesh = nose_mesh
	nose.position = Vector3(0, 1.5, -0.45)
	var nose_mat := StandardMaterial3D.new()
	nose_mat.albedo_color = Color(0.1, 0.1, 0.1)
	nose.material_override = nose_mat
	visual.add_child(nose)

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
	if not _match_is_active():
		_stop_steer()
		_cancel_charge()
		velocity = Vector3.ZERO
		return
	_update_steer(delta)
	kick_window -= delta
	if charging:
		charge = minf(charge + delta / CHARGE_TIME, 1.0)
		charge_bar.value = charge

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
	camera.fov = lerpf(camera.fov, 87.0 if sprinting else 80.0, 1.0 - exp(-6.0 * delta))
	if stamina_bar != null:
		stamina_bar.value = stamina
		stamina_fill.bg_color = Color(0.9, 0.25, 0.2) if exhausted else Color(0.18, 0.78, 0.42)


func _unhandled_input(event: InputEvent) -> void:
	if not is_multiplayer_authority():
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

	if event.is_action_pressed("ui_cancel"):
		_stop_steer()
		_cancel_charge()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return

	# first click after Esc just gives the mouse back to the game
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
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
			charging = true
			charge = 0.0
			charge_bar.value = 0.0
			charge_bar.visible = true
	elif charging and event.is_action_released("lmb"):
		_release_charge()
	elif event.is_action_pressed("rmb"):
		if not _try_steer("rmb"):
			_kick(0.45, 16.0)     # lob
	elif steer_button != "" and event.is_action_released(steer_button):
		_stop_steer()
	elif event.is_action_pressed("scroll_up"):
		_kick(2.0, 9.0)       # pop the ball up (middle click)
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
		var ball = get_node_or_null("../../Ball")
		if ball != null:
			ball.request_reset.rpc_id(1)


func _kick(up_amount: float, power: float) -> bool:
	if not _match_is_active():
		return false
	var ball = get_node_or_null("../../Ball")
	if ball == null:
		return false
	if ball.global_position.distance_to(global_position) > KICK_RANGE:
		return false
	var forward := -global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var dir := (forward + Vector3.UP * up_amount).normalized()
	# The server decides: it checks the distance and moves the ball.
	var curve := 0.0
	if Input.is_physical_key_pressed(KEY_X):
		curve -= 1.0
	if Input.is_physical_key_pressed(KEY_C):
		curve += 1.0
	ball.request_kick.rpc_id(1, dir, power, curve)
	kick_window = STEER_TIME
	return true


func _match_is_active() -> bool:
	# Movement is also allowed while waiting in the ready room.
	var session := get_tree().current_scene
	return session != null and (bool(session.get("match_active")) or bool(session.get("prematch")))
