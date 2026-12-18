extends RigidBody3D
# The ball. Only the server (host) simulates the physics.
# Clients just copy the position the server sends every physics frame.

const START_POS := Vector3(0, 1, 0)
const SERVER_KICK_RANGE := 4.5  # a bit bigger than the client check, to allow for lag
const MAX_SPEED := 28.0
const RADIUS := 0.32
const PLAYER_RADIUS := 0.4
const ROLL_FRICTION := 2.2  # how fast a rolling ball slows down on the grass (m/s^2)
const CURVE_STRENGTH := 1.0  # how hard the ball bends (radians per second)
const CURVE_FADE := 0.7      # how fast the spin wears off
var _spin := 0.0             # > 0 bends right, < 0 bends left
# steering after a kick: how strong per mouse pixel, and the most one kick can take
const STEER_TURN := 0.0008   # radians sideways
const STEER_LIFT := 0.005    # m/s up or down, only while in the air
const STEER_TIME := 1.2
const MAX_TURN := 0.7
const MAX_LIFT := 4.0
var _steer_owner := 0        # peer id allowed to steer, 0 = nobody
var _steer_left := 0.0
var _turn_left := 0.0
var _lift_left := 0.0
const DRIBBLE_RANGE := 1.7     # how close the ball must be, in front of you
const DRIBBLE_DISTANCE := 0.95 # where the ball sits ahead of your feet
const DRIBBLE_GRIP := 8.0      # higher = stickier
const KEEP_RANGE := 2.4        # once it's yours, how far it can drift before you lose it
var _dribbler := ""            # player currently keeping the ball
var _no_dribble := 0.0         # pause after a kick or tackle so the ball can leave
const SPRINT_TOUCH := 17.5     # speed of the push ahead when you sprint with the ball
var _knocked := {}             # players who must stop sprinting before controlling again
var _player_pos := {}
var _player_vel := {}

var _target_pos := START_POS
var _target_rot := Quaternion.IDENTITY
var _last_vel := Vector3.ZERO
var _sound_cooldown := 0.0


func _ready() -> void:
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = RADIUS
	shape.shape = sphere
	add_child(shape)

	var mesh := MeshInstance3D.new()
	var sphere_mesh := SphereMesh.new()
	sphere_mesh.radius = RADIUS
	sphere_mesh.height = RADIUS * 2.0
	mesh.mesh = sphere_mesh
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(1, 1, 1)
	mesh.material_override = white
	add_child(mesh)

	# dark patches so you can see the ball spin
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.1, 0.1, 0.1)
	for d in [Vector3.UP, Vector3.DOWN, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		var patch := MeshInstance3D.new()
		var patch_mesh := SphereMesh.new()
		patch_mesh.radius = RADIUS * 0.32
		patch_mesh.height = RADIUS * 0.64
		patch.mesh = patch_mesh
		patch.material_override = dark
		patch.position = d * RADIUS * 0.8
		mesh.add_child(patch)

	var phys := PhysicsMaterial.new()
	phys.bounce = 0.55
	phys.friction = 0.6
	physics_material_override = phys
	mass = 0.45
	linear_damp = 0.08
	angular_damp = 0.5
	continuous_cd = true
	# layer 3 = ball, it only collides with layer 1 (floor, walls, goal posts)
	collision_layer = 4
	collision_mask = 1

	position = START_POS
	if not multiplayer.is_server():
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		freeze = true


func _physics_process(_delta: float) -> void:
	if multiplayer.is_server():
		_roll_and_touch(_delta)
		_sound_cooldown -= _delta
		var impact := (linear_velocity - _last_vel).length()
		if impact > 3.5 and _sound_cooldown <= 0.0:
			_sound_cooldown = 0.15
			_play_sound.rpc("bounce", clampf(impact / 15.0, 0.2, 1.0))
		_last_vel = linear_velocity
		if global_position.y < -10.0 or global_position.length() > 150.0:
			reset_ball()
		_sync_state.rpc(global_position, Quaternion(global_transform.basis))
	else:
		var new_pos := global_position.lerp(_target_pos, 0.4)
		var new_rot := Quaternion(global_transform.basis).slerp(_target_rot, 0.4)
		global_transform = Transform3D(Basis(new_rot), new_pos)


func _roll_and_touch(delta: float) -> void:
	var v := linear_velocity
	if _steer_owner != 0:
		_steer_left -= delta
		var bumped := Vector2(v.x - _last_vel.x, v.z - _last_vel.z).length() > 4.0
		if bumped or _steer_left <= 0.0:
			_steer_owner = 0
	if _spin != 0.0:
		var flat_speed := Vector2(v.x, v.z).length()
		var hit_something := Vector2(v.x - _last_vel.x, v.z - _last_vel.z).length() > 4.0
		if hit_something or flat_speed < 3.0 or absf(_spin) < 0.03:
			_spin = 0.0
		else:
			var grip := 0.55 if global_position.y < RADIUS + 0.08 else 1.0
			v = v.rotated(Vector3.UP, -_spin * grip * delta)
			_spin *= exp(-CURVE_FADE * delta)
	if global_position.y < RADIUS + 0.08 and absf(v.y) < 1.0:
		var flat := Vector3(v.x, 0.0, v.z).move_toward(Vector3.ZERO, ROLL_FRICTION * delta)
		v.x = flat.x
		v.z = flat.z
	# players push the ball with their body, which is what makes dribbling work
	var players := get_node_or_null("../Players")
	if players != null:
		for p: Node3D in players.get_children():
			var pos := p.global_position
			var last: Vector3 = _player_pos.get(p.name, pos)
			var measured := (pos - last) / delta
			measured.y = 0.0
			var pv: Vector3 = _player_vel.get(p.name, Vector3.ZERO)
			pv = pv.lerp(measured.limit_length(20.0), 0.35)
			_player_pos[p.name] = pos
			_player_vel[p.name] = pv
			if pv.length() < 10.0:
				_knocked.erase(p.name)  # stopped sprinting, can control again
			var off := global_position - pos
			var height := off.y
			off.y = 0.0
			var reach := PLAYER_RADIUS + RADIUS + 0.08
			# your own body doesn't bump the ball you're keeping, so turns don't knock it away
			var keeping := str(p.name) == _dribbler and pv.length() <= 11.0
			if not keeping and height > -0.2 and height < 2.0 and off.length() < reach and off.length() > 0.01:
				var normal := off.normalized()
				var closing := (pv - v).dot(normal)
				if closing > 0.0:
					v += normal * closing * 1.2
					_spin = 0.0
					if str(p.name) != str(_steer_owner):
						_steer_owner = 0  # someone else touched it
					sleeping = false
		v = _dribble(v, players, delta)
	linear_velocity = v.limit_length(MAX_SPEED)


# Keeps a slow, low ball just ahead of the closest player. Sprinting turns it off,
# so running fast means heavier, looser touches.
func _dribble(v: Vector3, players: Node, delta: float) -> Vector3:
	_no_dribble -= delta
	if _no_dribble > 0.0 or global_position.y > 0.8:
		_dribbler = ""
		return v
	var best: Node3D = null
	var best_dist := 100.0
	for p: Node3D in players.get_children():
		var off := global_position - p.global_position
		var height := off.y
		off.y = 0.0
		var forward := -p.global_transform.basis.z
		# winning the ball needs it in front of you, keeping it works from any side
		var mine := str(p.name) == _dribbler
		var reach := KEEP_RANGE if mine else DRIBBLE_RANGE
		var facing_it := mine or off.normalized().dot(forward) > 0.3
		if height > -0.2 and height < 1.0 and off.length() < reach and off.length() < best_dist and facing_it:
			best = p
			best_dist = off.length()
	if best == null:
		_dribbler = ""
		return v
	var pv: Vector3 = _player_vel.get(best.name, Vector3.ZERO)
	var flat := Vector3(v.x, 0.0, v.z)
	var facing := -best.global_transform.basis.z
	# sprinting: one push ahead, then no control until the player slows down
	if _knocked.has(best.name):
		return v
	if pv.length() > 11.0:
		if flat.length() > 17.0:
			return v  # a hard shot, too fast to touch
		_knocked[best.name] = true
		_dribbler = ""
		_spin = 0.0
		_steer_owner = 0
		sleeping = false
		angular_velocity = Vector3.UP.cross(facing) * SPRINT_TOUCH / RADIUS  # rolling
		return Vector3(facing.x * SPRINT_TOUCH, v.y, facing.z * SPRINT_TOUCH)
	# too fast to trap (a pass or shot); the current dribbler gets more slack
	if (flat - pv).length() > (14.0 if str(best.name) == _dribbler else 8.0):
		_dribbler = ""
		return v
	_dribbler = str(best.name)
	var target := best.global_position + facing * DRIBBLE_DISTANCE
	var pull := target - global_position
	pull.y = 0.0
	flat = flat.lerp(pv + pull * 8.0, 1.0 - exp(-DRIBBLE_GRIP * delta))
	# roll with the movement, otherwise grass friction drags the ball off your feet
	angular_velocity = Vector3.UP.cross(flat) / RADIUS
	_spin = 0.0
	if str(best.name) != str(_steer_owner):
		_steer_owner = 0
	sleeping = false
	return Vector3(flat.x, v.y, flat.z)


# any player -> server: "I slid into the ball, give it to me"
@rpc("any_peer", "call_local", "reliable")
func request_tackle(direction: Vector3) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	var player := get_node_or_null("../Players/%d" % sender) as Node3D
	if player == null or player.global_position.distance_to(global_position) > 3.2:
		return
	direction.y = 0.0
	if direction.length() < 0.001:
		return
	sleeping = false
	linear_velocity = direction.normalized() * 9.0
	_no_dribble = 0.35
	_steer_owner = 0
	_spin = 0.0
	angular_velocity = Vector3.ZERO
	_last_vel = linear_velocity
	_sound_cooldown = 0.2
	_play_sound.rpc("kick", 0.6)


# server -> everyone: where the ball is
@rpc("authority", "call_remote", "unreliable_ordered")
func _sync_state(pos: Vector3, rot: Quaternion) -> void:
	_target_pos = pos
	_target_rot = rot


@rpc("authority", "call_local", "unreliable")
func _play_sound(sound: String, strength: float) -> void:
	var sfx := get_node_or_null("../Sfx")
	if sfx != null:
		sfx.play_at(sound, global_position, strength)
	var fx := get_node_or_null("../Fx")
	if fx != null:
		fx.hit(sound, global_position, strength)


# any player -> server: "I kick the ball this way"
@rpc("any_peer", "call_local", "reliable")
func request_kick(direction: Vector3, power: float, curve: float = 0.0) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1  # the host kicked locally
	var player := get_node_or_null("../Players/%d" % sender) as Node3D
	if player == null:
		return
	if player.global_position.distance_to(global_position) > SERVER_KICK_RANGE:
		return
	if direction.length() < 0.001:
		return
	# Add a controlled kick impulse so consecutive touches preserve momentum,
	# while keeping extreme speeds from making collisions feel unpredictable.
	linear_velocity = (linear_velocity + direction.normalized() * clampf(power, 0.0, MAX_SPEED)).limit_length(MAX_SPEED)
	_spin = clampf(curve, -1.0, 1.0) * CURVE_STRENGTH
	_last_vel = linear_velocity
	_no_dribble = 0.45
	_steer_owner = sender
	_steer_left = STEER_TIME
	_turn_left = MAX_TURN
	_lift_left = MAX_LIFT
	_sound_cooldown = 0.2
	_play_sound.rpc("kick", clampf(power / 20.0, 0.4, 1.0))


# kicker -> server: "I am still holding kick and moved the mouse"
@rpc("any_peer", "call_local", "reliable")
func request_steer(mouse: Vector2) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	if sender != _steer_owner:
		return
	var v := linear_velocity
	# mouse right bends right
	var turn := clampf(mouse.x * STEER_TURN, -_turn_left, _turn_left)
	_turn_left -= absf(turn)
	v = v.rotated(Vector3.UP, -turn)
	# mouse up lifts, mouse down dips
	if global_position.y > RADIUS + 0.15:
		var lift := clampf(-mouse.y * STEER_LIFT, -_lift_left, _lift_left)
		_lift_left -= absf(lift)
		v.y += lift
	linear_velocity = v.limit_length(MAX_SPEED)
	_last_vel = linear_velocity


@rpc("any_peer", "call_local", "reliable")
func request_reset() -> void:
	if multiplayer.is_server():
		reset_ball()


func reset_ball() -> void:
	_steer_owner = 0
	_spin = 0.0
	_last_vel = Vector3.ZERO
	_sound_cooldown = 0.3
	var rid := get_rid()
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis.IDENTITY, START_POS))
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
