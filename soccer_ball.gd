extends RigidBody3D
# The ball. Only the server (host) simulates the physics.
# Clients just copy the position the server sends every physics frame.

const BALL_MODEL := preload("res://models/ball.glb")  # made by ball_blender/make_ball.py
const START_POS := Vector3(0, 1, 0)
# bouncing on the grass
const GRAVITY_SCALE := 1.8    # the ball falls faster than real life, so it never looks like slow motion
const FASTER := 1.342        # square root of GRAVITY_SCALE: speeds up lofted balls so they fly the same path
const BOUNCE_SOFT := 0.82    # share of the speed kept after a gentle drop
const BOUNCE_HARD := 0.72    # share kept after a very hard landing (the grass soaks up more)
const BOUNCE_MIN := 0.9      # landing slower than this (m/s) does not bounce again
const BOUNCE_GRIP := 0.35    # how much the grass grabs the ball when it lands (turns slide into spin)
var _visual: Node3D = null   # what you see: follows the ball and squashes without touching the physics
var _model: Node3D = null
var _squash := 0.0
var _squash_time := 0.0
const SERVER_KICK_RANGE := 4.5  # a bit bigger than the client check, to allow for lag
const LAG_WINDOW := 0.3       # a player with a slow connection sees the ball this far in the past
const MAX_SPEED := 34.0
const RADIUS := 0.32
const PLAYER_RADIUS := 0.4
const BODY_TOUCH_RANGE := PLAYER_RADIUS + RADIUS + 0.08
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
const DRIBBLE_RANGE := 1.6     # control radius: a loose ball this close in front of you is yours
const DRIBBLE_DISTANCE := 1.35 # where the ball sits ahead of your feet
const DRIBBLE_GRIP := 8.0      # higher = stickier
const KEEP_RANGE := 2.4        # once it's yours, how far it can drift before you lose it
var _dribbler := ""            # player currently keeping the ball
var _no_dribble := 0.0         # pause after a kick or tackle so the ball can leave
const SPRINT_MIN := 11.0       # running faster than this counts as sprinting
const SPRINT_REACH := 1.65     # the ball must be this close (in front) to get a sprint touch
const SPRINT_PUSH := 4.0       # a touch is only this much faster than the runner, so you can catch up
const SPRINT_GAP := 1.0        # minimum time between sprint touches
var _sprint_touch_cd := 0.0    # ball-wide cooldown prevents chained sprint pushes from different players
const LIFT_SPEED := 6.2        # straight-up speed of the pop-up (middle click), always the same
const LIFT_RANGE := 2.6
var _lift_cd := 0.0
const LIFT_GUARD_MAX := 2.0   # safety limit if the ball never comes down
var _lifter := ""             # who popped it up: opponents can't touch it until it lands
var _lift_guard := 0.0
const TOUCH_LOCK := 0.4        # after a kick, lift or tackle only that player can touch the ball
var _locker := ""              # who touched it first ("" = free)
var _lock_left := 0.0
const TAKE_TIME := 0.9       # after a winning tackle: ball stuck to you, opponents pass through
const STEAL_TOUCH := 0.8     # another player this close to a held ball takes it over
const CLASH_WINDOW := 0.35   # two tackles this close together knock the ball loose
const VICTIM_BLOCK := 2.0    # the player who got tackled can't tackle for this long
var _last_holder := ""       # also remembers a sprinting carrier between his touches
var _last_holder_ms := 0
var _take_left := 0.0
var _take_dir := Vector3.ZERO
var _lob_air := false          # a lob is in the air: it loses speed on the first bounce
var _frame_cooldown := 0.0     # so a post doesn't ring twice in one touch
var _player_pos := {}
var _player_vel := {}
var _aim_vel := {}          # steadier velocity estimate, used by the bots to aim passes
var _aim_turn := {}         # how fast each player is turning (rad/s), so bots can lead a curved run
var _vel_hist := {}
var _ghost: Node3D = null   # bot that just kicked: its own body must not deflect the pass
var _ghost_left := 0.0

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

	if DisplayServer.get_name() != "headless":
		_build_visuals()
		add_child(preload("res://ball_roll_sound.gd").new())

	var phys := PhysicsMaterial.new()
	phys.bounce = 0.55
	phys.friction = 0.6
	physics_material_override = phys
	mass = 0.45
	gravity_scale = GRAVITY_SCALE
	linear_damp = 0.08
	angular_damp = 0.5
	continuous_cd = true
	# the server listens for the ball touching the goal frame (post / crossbar sounds)
	contact_monitor = true
	max_contacts_reported = 4
	body_entered.connect(_on_body_entered)
	# layer 3 = ball; collide with layer 1 (world) and layer 2 (player bodies)
	collision_layer = 4
	collision_mask = 3

	position = START_POS
	if not multiplayer.is_server():
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		freeze = true


func _build_visuals() -> void:
	_visual = Node3D.new()
	_visual.top_level = true   # so the squash stays upright while the ball spins
	_model = BALL_MODEL.instantiate()
	_visual.add_child(_model)
	add_child(_visual)


func _process(delta: float) -> void:
	if _visual == null:
		return
	_squash_time += delta
	# a quick flatten, then a small wobble back to round
	var s := _squash * exp(-14.0 * _squash_time) * cos(30.0 * _squash_time)
	var pos := global_position
	if pos.y < RADIUS + 0.25:
		pos.y -= RADIUS * s   # keep the bottom on the grass
	_visual.global_transform = Transform3D(Basis.from_scale(Vector3(1.0 + s * 0.5, 1.0 - s, 1.0 + s * 0.5)), pos)
	_model.basis = global_transform.basis.orthonormalized()


func squash(strength: float) -> void:
	_squash = clampf(strength * 0.32, 0.0, 0.26)
	_squash_time = 0.0


# upward speed after landing at "impact" m/s (also used by the bots to predict the ball)
func bounce_speed(impact: float) -> float:
	if impact < BOUNCE_MIN * FASTER:
		return 0.0
	return impact * lerpf(BOUNCE_SOFT, BOUNCE_HARD, clampf((impact / FASTER - 3.0) / 11.0, 0.0, 1.0))


# host only: the ground bounce. Done here so it is the same every time.
func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if not multiplayer.is_server():
		return
	var v := state.linear_velocity
	var t := state.transform
	var impact := -v.y
	if impact < BOUNCE_MIN * FASTER or t.origin.y > RADIUS + impact * state.step + 0.02 or t.origin.y < RADIUS - 0.25:
		return
	var up := bounce_speed(impact)
	var flat := Vector3(v.x, 0.0, v.z)
	# the grass grabs the bottom of the ball: sliding turns into spin, spin kicks the ball on
	var slip := flat + state.angular_velocity.cross(Vector3.DOWN * RADIUS)
	slip.y = 0.0
	var change := (-slip * 0.4).limit_length(BOUNCE_GRIP * (impact + up))
	flat += change
	state.angular_velocity += Vector3.DOWN.cross(change) * (1.5 / RADIUS)
	# a lob lands: it loses forward pace on the first bounce but still pops up, so you can run onto it
	if _lob_air:
		flat *= 0.5
		up *= 0.9
		_lob_air = false
		state.angular_velocity = Vector3.UP.cross(flat) / RADIUS
	state.linear_velocity = Vector3(flat.x, up, flat.z)
	t.origin.y = RADIUS
	state.transform = t
	_last_vel = state.linear_velocity
	if _sound_cooldown <= 0.0:
		_sound_cooldown = 0.12
		_play_sound.rpc("bounce", clampf(impact / (12.0 * FASTER), 0.12, 1.0))


func _physics_process(_delta: float) -> void:
	if multiplayer.is_server():
		if _locker != "":
			_lock_left -= _delta
			if _lock_left <= 0.0:
				_locker = ""
		_history.append(global_position)
		while _history.size() > int(Engine.physics_ticks_per_second * LAG_WINDOW):
			_history.pop_front()
		_roll_and_touch(_delta)
		_sound_cooldown -= _delta
		_frame_cooldown -= _delta
		_lift_cd -= _delta
		if _ghost != null:
			_ghost_left -= _delta
			if _ghost_left <= 0.0:
				_end_ghost()
		var impact := (linear_velocity - _last_vel).length()
		if impact > 3.5 and _sound_cooldown <= 0.0:
			_sound_cooldown = 0.15
			_play_sound.rpc("bounce", clampf(impact / 15.0, 0.2, 1.0))
		_last_vel = linear_velocity
		if global_position.y < -10.0 or global_position.length() > 150.0:
			reset_ball()
		if _lifter != "":
			_lift_guard -= _delta
			var landed := global_position.y < RADIUS + 0.15 and linear_velocity.y <= 0.5 and _lift_guard < LIFT_GUARD_MAX - 0.3
			if landed or _lift_guard <= 0.0:
				_lifter = ""
		# while someone controls the ball, player bodies can't knock it away
		collision_mask = 1 if _dribbler != "" else 3
		_sync_state.rpc(global_position, Quaternion(global_transform.basis), _dribbler, _lifter, linear_velocity, _locker)
	else:
		_client_move(_delta)


# ---- client side: hide the network delay ----
var _target_vel := Vector3.ZERO
var _snap_age := 0.0      # time since the last server update
var _lead := 0.0          # how far ahead of the server we draw after our own kick
var _pred_left := 0.0     # > 0: showing our own kick before the server answers
var _pred_time := 0.0
var _pred_vel := Vector3.ZERO
var _pred_dir := Vector3.ZERO
var _sim := Vector3.ZERO   # where this PC thinks the ball is
var _fix := Vector3.ZERO   # correction still being smoothed out
var _mode := -1
var _kick_ms := 0
var _feet_vel := Vector3.ZERO   # my dribble, simulated on this PC
var _feet_run := Vector3.ZERO
var _mute_echo_until := 0
var _history: Array[Vector3] = []   # host: where the ball was during the last LAG_WINDOW
var _pred_spin := 0.0
var _pred_turn := 0.0     # steering left, same limits as the server
var _pred_lift := 0.0
var _pred_delay := 0.0    # how long the server took to confirm our kick (0 = not yet)


# called on the kicker's own PC: move the ball and play the sound right away
func predict_kick(direction: Vector3, power: float, curve: float = 0.0) -> void:
	if multiplayer.is_server() or direction.length() < 0.001:
		return
	var pace := clampf(power, 0.0, MAX_SPEED)
	_pred_dir = direction.normalized()
	# same sums as _apply_kick, so the guess matches what the server will do
	var incoming := _target_vel
	var along := incoming.dot(_pred_dir)
	if along < 0.0:
		incoming -= _pred_dir * along
	var me := _local_player()
	var runner := Vector3.ZERO if me == null else Vector3(me.velocity.x, 0.0, me.velocity.z)
	_pred_vel = (_pred_dir * pace + incoming * 0.25 + runner * 0.3).limit_length(MAX_SPEED) * _loft_boost(_pred_dir)
	_sim = global_position
	_fix = Vector3.ZERO
	_kick_ms = Time.get_ticks_msec()
	_pred_left = 0.5   # give up if the server never confirms
	_pred_spin = clampf(curve, -1.0, 1.0) * CURVE_STRENGTH
	_pred_turn = MAX_TURN
	_pred_lift = MAX_LIFT * FASTER
	_pred_delay = 0.0
	_pred_time = 0.0
	_lead = 0.0
	_play_sound("shot" if pace >= 22.0 else "kick", clampf(pace / 26.0, 0.4, 1.2))
	_mute_echo_until = Time.get_ticks_msec() + 1000   # don't play it twice


# kicker's own PC: bend our predicted shot right away (same sums as request_steer)
func predict_steer(mouse: Vector2) -> void:
	if multiplayer.is_server():
		return
	if _pred_left <= 0.0:
		return   # not guessing any more: the server's path shows the steering
	var turn := clampf(mouse.x * STEER_TURN, -_pred_turn, _pred_turn)
	_pred_turn -= absf(turn)
	_pred_vel = _pred_vel.rotated(Vector3.UP, -turn)
	if global_position.y > RADIUS + 0.15:
		var lift := clampf(-mouse.y * STEER_LIFT * FASTER, -_pred_lift, _pred_lift)
		_pred_lift -= absf(lift)
		_pred_vel.y += lift


# Where the ball is drawn = where this PC thinks it is (_sim) + what is left of the last
# correction (_fix). So switching between our guess and the server never makes it jump.
func _client_move(delta: float) -> void:
	_snap_age += delta
	var rot := Quaternion(global_transform.basis)
	var feet = null if _pred_left > 0.0 else _feet_goal()
	var mode := 1 if _pred_left > 0.0 else (2 if feet != null else 0)
	var switched := mode != _mode
	_mode = mode
	if mode == 1:
		_pred_left -= delta
		_pred_time += delta
		if _pred_left <= 0.0 and _pred_delay > 0.0:
			_lead = minf(_pred_delay, 0.25)
		if absf(_sim.x + _pred_vel.x * delta) > 21.6:
			_pred_vel.x *= -0.6   # the side wall, which goes high above the fence
		if _pred_spin != 0.0 and Vector2(_pred_vel.x, _pred_vel.z).length() >= 3.0:
			var grip := 0.55 if _sim.y < RADIUS + 0.08 else FASTER
			_pred_vel = _pred_vel.rotated(Vector3.UP, -_pred_spin * grip * delta)
			_pred_spin *= exp(-CURVE_FADE * delta)
		_pred_vel.y -= 9.8 * GRAVITY_SCALE * delta
		_pred_vel *= 1.0 - (linear_damp + 0.1) * delta
		if _sim.y < RADIUS + 0.08:
			var flat := Vector3(_pred_vel.x, 0.0, _pred_vel.z).move_toward(Vector3.ZERO, ROLL_FRICTION * delta)
			_pred_vel = Vector3(flat.x, _pred_vel.y, flat.z)
		_sim += _pred_vel * delta
		if _sim.y < RADIUS:
			_sim.y = RADIUS
			_pred_vel.y = bounce_speed(absf(_pred_vel.y))
		_sim = _inside_pitch(_sim)
	elif mode == 2:
		_lead = 0.0
		# the same push as _dribble on the host, so it has the same weight, but it uses
		# where my player is now, so the network adds nothing
		var me := _local_player()
		var run := Vector3(me.velocity.x, 0.0, me.velocity.z).limit_length(20.0)
		if switched:
			_sim = global_position
			_feet_vel = Vector3(_target_vel.x, 0.0, _target_vel.z)
			_feet_run = run
		_feet_run = _feet_run.lerp(run, 1.0 - pow(0.65, delta * 60.0))
		var pull: Vector3 = feet - _sim
		pull.y = 0.0
		_feet_vel = _feet_vel.lerp(_feet_run + pull * 8.0, 1.0 - exp(-DRIBBLE_GRIP * delta))
		_sim += _feet_vel * delta
		_sim.y = lerpf(_sim.y, feet.y, 1.0 - exp(-12.0 * delta))
		_sim = _inside_pitch(_sim)
	else:
		var t := minf(_snap_age, 0.1) + _lead
		_lead = move_toward(_lead, 0.0, delta * 0.25)
		var goal := _target_pos + _target_vel * t
		if _target_pos.y > RADIUS + 0.1:
			goal.y -= 4.9 * GRAVITY_SCALE * t * t
		goal.y = maxf(goal.y, minf(_target_pos.y, RADIUS))
		goal = _inside_pitch(goal)
		_sim = goal if switched or _sim.distance_to(goal) > 12.0 else _sim.lerp(goal, 0.4)
		rot = rot.slerp(_target_rot, 0.4)
	# a kickoff reset is a real jump, everything else glides
	var reset := _target_pos.distance_to(START_POS) < 1.0 and _target_vel.length() < 8.0 and mode == 0
	if reset:
		_fix = Vector3.ZERO
	elif switched and mode != 1:
		_fix = global_position - _sim
	_fix *= exp(-9.0 * delta)
	var pos := _sim + _fix
	var moved := Vector3(pos.x - global_position.x, 0.0, pos.z - global_position.z)
	if mode != 0 and moved.length() > 0.001:
		rot = Quaternion(Vector3.UP.cross(moved).normalized(), moved.length() / RADIUS) * rot
	global_transform = Transform3D(Basis(rot.normalized()), pos)


func _end_prediction() -> void:
	_pred_left = 0.0
	_lead = minf(_pred_delay, 0.25)


func _local_player() -> CharacterBody3D:
	return get_node_or_null("../Players/" + str(multiplayer.get_unique_id())) as CharacterBody3D


# while I keep the ball, it is drawn in front of my own player so it follows with no delay
func _feet_goal():
	if _dribbler != str(multiplayer.get_unique_id()):
		return null
	var me := _local_player()
	if me == null or me.global_position.distance_to(_target_pos) > 4.0:
		return null
	if Vector2(me.velocity.x, me.velocity.z).length() > SPRINT_MIN:
		return null   # sprinting: the server lets the ball run ahead
	var ahead := clampf(float(me.ball_distance), 0.3, DRIBBLE_DISTANCE)
	var goal := me.global_position - me.global_transform.basis.z * ahead
	goal.y = _target_pos.y
	return _inside_pitch(goal)

func _inside_pitch(p: Vector3) -> Vector3:
	return Vector3(clampf(p.x, -21.6, 21.6), p.y, clampf(p.z, -37.5, 37.5))


func _roll_and_touch(delta: float) -> void:
	_sprint_touch_cd = maxf(_sprint_touch_cd - delta, 0.0)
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
			var grip := 0.55 if global_position.y < RADIUS + 0.08 else FASTER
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
			if measured.length() > 40.0:
				measured = Vector3.ZERO   # teleported (kickoff), not running
			var pv: Vector3 = _player_vel.get(p.name, Vector3.ZERO)
			pv = pv.lerp(measured.limit_length(20.0), 1.0 - pow(0.65, delta * 60.0))
			_player_pos[p.name] = pos
			_player_vel[p.name] = pv
			var av: Vector3 = _aim_vel.get(p.name, Vector3.ZERO)
			av = av.lerp(measured.limit_length(16.0), 1.0 - pow(0.86, delta * 60.0))
			_aim_vel[p.name] = av
			_track_turn(str(p.name), av, delta)
			var off := global_position - pos
			var height := off.y
			off.y = 0.0
			var reach := BODY_TOUCH_RANGE
			# your own body doesn't bump the ball you're keeping, so turns don't knock it away
			var keeping := str(p.name) == _dribbler and pv.length() <= 11.0
			var protected := _dribbler != "" and str(p.name) != _dribbler
			if not keeping and not protected and p != _ghost and not locked_for(str(p.name)) and height > -0.2 and height < 2.0 and off.length() < reach and off.length() > 0.01:
				var normal := off.normalized()
				var closing := (pv - v).dot(normal)
				if closing > 0.0:
					v += normal * closing * 1.0
					_spin = 0.0
					if str(p.name) != str(_steer_owner):
						_steer_owner = 0  # someone else touched it
					sleeping = false
		v = _dribble(v, players, delta)
	linear_velocity = v.limit_length(MAX_SPEED * FASTER)


# Keeps a slow, low ball just ahead of the closest player. Sprinting turns it off,
# so running fast means heavier, looser touches.
func _dribble(v: Vector3, players: Node, delta: float) -> Vector3:
	_no_dribble -= delta
	if _take_left > 0.0:
		_take_left -= delta
		var taker := players.get_node_or_null(NodePath(_dribbler)) as Node3D if _dribbler != "" else null
		if taker != null and global_position.distance_to(taker.global_position) < 4.0:
			var pull := taker.global_position + _take_dir * 1.1 - global_position
			pull.y = 0.0
			var carry: Vector3 = _player_vel.get(taker.name, Vector3.ZERO) + pull * 12.0
			carry = carry.limit_length(24.0)
			angular_velocity = Vector3.UP.cross(carry) / RADIUS
			_spin = 0.0
			sleeping = false
			return Vector3(carry.x, v.y, carry.z)
		_take_left = 0.0
	if _no_dribble > 0.0 or global_position.y > 0.8:
		_dribbler = ""
		return v
	# anyone else who touches a held ball becomes the one controlling it
	var stolen := false
	if _dribbler != "" and players.has_node(NodePath(_dribbler)):
		var touch_dist := STEAL_TOUCH
		var toucher := ""
		for p: Node3D in players.get_children():
			var who := str(p.name)
			if who == _dribbler or locked_for(who) or lift_blocks(who):
				continue
			var gap := global_position - p.global_position
			if gap.y > -0.2 and gap.y < 1.0 and Vector2(gap.x, gap.z).length() < touch_dist:
				touch_dist = Vector2(gap.x, gap.z).length()
				toucher = who
		if toucher != "":
			_dribbler = toucher
			_lock_to(toucher)   # short protection so it doesn't flip back and forth
			_sprint_touch_cd = 0.0
			_steer_owner = 0
			stolen = true
	var best: Node3D = null
	var best_dist := 100.0
	# while the holder has it, nobody else can take it just by walking up
	var held := _dribbler != "" and players.has_node(NodePath(_dribbler))
	for p: Node3D in players.get_children():
		if locked_for(str(p.name)) or (held and str(p.name) != _dribbler):
			continue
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
	# sprinting: loose touches. Only when the ball is really at your feet, only a bit faster
	# than you run, and never twice in a row, so you can always run onto it again.
	if pv.length() > SPRINT_MIN:
		_dribbler = ""
		if _sprint_touch_cd > 0.0 or best_dist > SPRINT_REACH:
			return v
		if (flat - pv).length() > 14.0:
			return v  # a hard shot, too fast to touch
		var run_dir := pv.normalized()
		var touch_speed := minf(pv.length() + SPRINT_PUSH, 19.0)
		_sprint_touch_cd = SPRINT_GAP
		_last_holder = str(best.name)
		_last_holder_ms = Time.get_ticks_msec()
		_spin = 0.0
		_steer_owner = 0
		sleeping = false
		angular_velocity = Vector3.UP.cross(run_dir) * touch_speed / RADIUS  # rolling
		return Vector3(run_dir.x * touch_speed, v.y, run_dir.z * touch_speed)
	# too fast to trap (a pass or shot); the current dribbler gets more slack
	if not stolen and (flat - pv).length() > (16.0 if str(best.name) == _dribbler else 10.0):
		_dribbler = ""
		return v
	_dribbler = str(best.name)
	_last_holder = _dribbler
	_last_holder_ms = Time.get_ticks_msec()
	_lob_air = false
	# each player chooses how far ahead the ball sits (looking down pulls it in)
	var ahead := clampf(float(best.ball_distance), 0.3, DRIBBLE_DISTANCE)
	var target := best.global_position + facing * ahead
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


# kicks that leave the ground get extra speed to make up for the stronger gravity
func _loft_boost(dir: Vector3) -> float:
	return lerpf(1.0, FASTER, clampf((dir.y - 0.04) / 0.1, 0.0, 1.0))


# where a kick by this player would go, up to the first landing or wall. Same sums as _apply_kick.
func predict_path(player: CharacterBody3D, direction: Vector3, power: float, curve: float) -> Dictionary:
	var dir := direction.normalized()
	var incoming := linear_velocity if multiplayer.is_server() else _target_vel
	var along := incoming.dot(dir)
	if along < 0.0:
		incoming -= dir * along
	var runner := Vector3(player.velocity.x, 0.0, player.velocity.z)
	if multiplayer.is_server():
		runner = _player_vel.get(player.name, Vector3.ZERO)
	var v := (dir * clampf(power, 0.0, MAX_SPEED) + incoming * 0.25 + runner * 0.3).limit_length(MAX_SPEED)
	v *= _loft_boost(dir)
	var spin := clampf(curve, -1.0, 1.0) * CURVE_STRENGTH
	var damp: float = linear_damp + float(ProjectSettings.get_setting("physics/3d/default_linear_damp", 0.1))
	var step := 1.0 / Engine.physics_ticks_per_second
	var p := global_position
	var points := PackedVector3Array([p])
	var space := get_world_3d().direct_space_state
	for i in 360:
		if spin != 0.0 and Vector2(v.x, v.z).length() >= 3.0:
			v = v.rotated(Vector3.UP, -spin * FASTER * step)
			spin *= exp(-CURVE_FADE * step)
		v.y -= 9.8 * GRAVITY_SCALE * step
		v *= 1.0 - damp * step
		var next := p + v * step
		var query := PhysicsRayQueryParameters3D.create(p, next, 1)
		var hit := space.intersect_ray(query)
		if v.y < 0.0 and next.y <= RADIUS:
			points.append(p.lerp(next, clampf((p.y - RADIUS) / maxf(p.y - next.y, 0.001), 0.0, 1.0)))
			return {"points": points, "lands": true}
		if not hit.is_empty():
			points.append(hit["position"])
			break
		p = next
		if i % 3 == 2:
			points.append(p)
	return {"points": points, "lands": false}


# true if this player may kick the ball: it is loose, or it is theirs
func can_play(player_name: String) -> bool:
	if locked_for(player_name) or lift_blocks(player_name):
		return false
	return _dribbler == "" or _dribbler == player_name


# true while another player's touch is still protected
func locked_for(player_name: String) -> bool:
	return _locker != "" and _locker != player_name


func _lock_to(player_name: String) -> void:
	_locker = player_name
	_lock_left = TOUCH_LOCK


# true if an opponent lifted the ball and it has not landed yet
func lift_blocks(player_name: String) -> bool:
	if _lifter == "" or player_name == _lifter:
		return false
	var lifter := get_node_or_null("../Players/" + _lifter)
	var other := get_node_or_null("../Players/" + player_name)
	return lifter != null and other != null and lifter.team_name() != other.team_name()


# any player -> server: "I slid into the ball, give it to me"
@rpc("any_peer", "call_local", "reliable")
func request_tackle(direction: Vector3) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	var player := get_node_or_null("../Players/%d" % sender) as Node3D
	_apply_tackle(player, direction)


# host only: an AI player's slide
func bot_tackle(player: Node3D, direction: Vector3) -> void:
	if multiplayer.is_server():
		_apply_tackle(player, direction)


func _apply_tackle(player: Node3D, direction: Vector3) -> void:
	if player == null or not _was_near(player, 3.2):
		return
	# a second player tackles right after the first: nobody wins, the ball flies off
	if _take_left > TAKE_TIME - CLASH_WINDOW and _dribbler != "" and _dribbler != str(player.name):
		_clash(Vector3(direction.x, 0.0, direction.z).normalized())
		return
	if locked_for(str(player.name)) or lift_blocks(str(player.name)):
		return
	_lifter = ""
	direction.y = 0.0
	if direction.length() < 0.001:
		return
	sleeping = false
	var victim := _dribbler
	if victim == "" and Time.get_ticks_msec() - _last_holder_ms < 1000:
		victim = _last_holder
	if victim != "" and victim != str(player.name):
		var loser := get_node_or_null("../Players/" + victim)
		if loser != null and loser.team_name() != player.team_name():
			_block_tackle.rpc(victim)
	_last_holder = str(player.name)
	_last_holder_ms = Time.get_ticks_msec()
	_take_dir = direction.normalized()
	_take_left = TAKE_TIME
	_lock_to(str(player.name))
	_lock_left = TAKE_TIME
	_no_dribble = 0.0
	_dribbler = str(player.name)
	_lob_air = false
	_end_ghost()
	collision_mask = 1   # no player body can bounce the ball now
	linear_velocity = _take_dir * 9.0
	_pass_through.rpc(str(player.name))
	_steer_owner = 0
	_spin = 0.0
	angular_velocity = Vector3.ZERO
	_last_vel = linear_velocity
	_sound_cooldown = 0.2
	_play_sound.rpc("kick", 0.6)


# host only: both tacklers hit it, send it where their slides add up
func _clash(second_dir: Vector3) -> void:
	var out := _take_dir + second_dir
	if out.length() < 0.5:   # head-on: it squirts out to one side
		out = _take_dir.cross(Vector3.UP) * (1.0 if randf() < 0.5 else -1.0)
	out = out.normalized()
	_take_left = 0.0
	_dribbler = ""
	_locker = ""
	_no_dribble = 0.5   # stays loose for a moment
	_steer_owner = 0
	_spin = 0.0
	sleeping = false
	linear_velocity = out * 10.0 + Vector3.UP * 3.5
	angular_velocity = Vector3.UP.cross(out) * 10.0 / RADIUS
	_last_vel = linear_velocity
	_sound_cooldown = 0.2
	_play_sound.rpc("kick", 0.8)


# server -> everyone: whoever controls that player (person or bot) has to wait
@rpc("authority", "call_local", "reliable")
func _block_tackle(victim_name: String) -> void:
	var victim := get_node_or_null("../Players/" + victim_name)
	if victim != null:
		victim.slow_left = VICTIM_BLOCK
		victim.slide_cooldown = maxf(victim.slide_cooldown, VICTIM_BLOCK)
		victim._bot_slide_cd = maxf(victim._bot_slide_cd, VICTIM_BLOCK)


# server -> everyone: the tackler slips through opponents for a moment
@rpc("authority", "call_local", "reliable")
func _pass_through(tackler_name: String) -> void:
	_set_pass_through(tackler_name, true)
	get_tree().create_timer(TAKE_TIME).timeout.connect(_set_pass_through.bind(tackler_name, false))


func _set_pass_through(tackler_name: String, on: bool) -> void:
	var tackler := get_node_or_null("../Players/" + tackler_name) as PhysicsBody3D
	if tackler == null:
		return
	for other in get_node("../Players").get_children():
		if other == tackler or other.team_name() == tackler.team_name():
			continue
		if on:
			tackler.add_collision_exception_with(other)
			other.add_collision_exception_with(tackler)
		else:
			tackler.remove_collision_exception_with(other)
			other.remove_collision_exception_with(tackler)


# server -> everyone: where the ball is
@rpc("authority", "call_remote", "unreliable_ordered")
func _sync_state(pos: Vector3, rot: Quaternion, holder: String = "", lifter: String = "", vel: Vector3 = Vector3.ZERO, locker: String = "") -> void:
	_locker = locker
	# someone else got the ball first: drop the kick we were showing early
	if _pred_left > 0.0 and locked_for(str(multiplayer.get_unique_id())):
		_pred_left = 0.0
		_mute_echo_until = 0
	_dribbler = holder
	_lifter = lifter
	_target_pos = pos
	_target_rot = rot
	var old_vel := _target_vel
	_target_vel = vel
	_snap_age = 0.0
	# the server has applied our kick (faster than any dribble): follow it again,
	# drawn ahead by the delay so the ball doesn't jump backwards
	if _pred_left > 0.0:
		if _pred_delay == 0.0:
			# our kick has arrived (soft ones too): the speed changed towards where we aimed
			if vel.length() > 4.0 and (vel - old_vel).length() > 3.0 and vel.normalized().dot(_pred_dir) > 0.8:
				_pred_delay = maxf(_pred_time, 0.01)
				# keep one unbroken path while the shot can still be steered
				_pred_left = maxf(STEER_TIME - _pred_time, 0.05)
		elif holder != "" or Vector2(vel.x, vel.z).normalized().dot(Vector2(_pred_vel.x, _pred_vel.z).normalized()) < 0.3:
			_end_prediction()   # caught, blocked or bounced on the server

@rpc("authority", "call_local", "unreliable")
func _play_sound(sound: String, strength: float) -> void:
	# our own kick was already played by predict_kick()
	if not multiplayer.is_server() and multiplayer.get_remote_sender_id() == 1 and sound in ["kick", "shot"] and Time.get_ticks_msec() < _mute_echo_until:
		_mute_echo_until = 0
		return
	if sound == "bounce":
		squash(strength)
	elif sound == "kick" or sound == "shot":
		squash(strength * 0.6)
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
	_apply_kick(player, sender, direction, power, curve)


# host only: an AI player kicks the ball (same physics as a human kick, but nobody steers it)
func bot_kick(player: Node3D, direction: Vector3, power: float, curve: float = 0.0, exact: bool = false) -> void:
	if multiplayer.is_server():
		_apply_kick(player, 0, direction, power, curve, exact)


# in range now, or (for people, not bots) where the ball was a moment ago on their screen
func _was_near(player: Node3D, reach: float) -> bool:
	var p := player.global_position
	if p.distance_to(global_position) <= reach:
		return true
	if player.is_bot:
		return false
	for past in _history:
		if p.distance_to(past) <= reach:
			return true
	return false


func _apply_kick(player: Node3D, sender: int, direction: Vector3, power: float, curve: float, exact: bool = false) -> void:
	if player == null or not can_play(str(player.name)):
		return
	if not _was_near(player, SERVER_KICK_RANGE):
		return
	if direction.length() < 0.001:
		return
	# The shot sets the ball's speed (so every shot is predictable and punchy). A ball coming
	# at you never weakens the shot, and a running player adds a little extra pace.
	var dir := direction.normalized()
	var incoming := linear_velocity
	var along := incoming.dot(dir)
	if along < 0.0:
		incoming -= dir * along
	var runner: Vector3 = _player_vel.get(player.name, Vector3.ZERO)
	var pace := clampf(power, 0.0, MAX_SPEED)
	linear_velocity = (dir * pace + incoming * 0.25 + runner * 0.3).limit_length(MAX_SPEED)
	if exact:
		linear_velocity = dir * pace   # bot passes and shots go exactly where aimed
	linear_velocity *= _loft_boost(dir)
	_ignore_body(player)   # a ball kept close must not bounce off the kicker
	sleeping = false
	var flat_dir := Vector3(dir.x, 0.0, dir.z).normalized()
	# the ball visibly spins away from the foot, and curls the way you bend it
	angular_velocity = Vector3.UP.cross(flat_dir) * pace / RADIUS * 0.6 + Vector3.UP * curve * 8.0
	_spin = clampf(curve, -1.0, 1.0) * CURVE_STRENGTH
	_lob_air = dir.y > 0.5
	_last_vel = linear_velocity
	_take_left = 0.0
	_last_holder = ""
	_no_dribble = 0.45
	_lifter = ""
	_dribbler = ""
	_steer_owner = sender
	_lock_to(str(player.name))
	_steer_left = STEER_TIME
	_turn_left = MAX_TURN
	_lift_left = MAX_LIFT * FASTER
	_sound_cooldown = 0.2
	player.show_kick.rpc(pace / 24.0, direction.y > 0.45)
	_play_sound.rpc("shot" if pace >= 22.0 else "kick", clampf(pace / 26.0, 0.4, 1.2))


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
		var lift := clampf(-mouse.y * STEER_LIFT * FASTER, -_lift_left, _lift_left)
		_lift_left -= absf(lift)
		v.y += lift
	linear_velocity = v.limit_length(MAX_SPEED * FASTER)
	_last_vel = linear_velocity


# any player -> server: "pop the ball straight up" (middle click).
# The ball always leaves at the same upward speed, and sideways it only moves with you,
# so it never gets pushed forward and never depends on how fast it was rolling.
@rpc("any_peer", "call_local", "reliable")
func request_lift() -> void:
	if not multiplayer.is_server() or _lift_cd > 0.0:
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	var player := get_node_or_null("../Players/%d" % sender) as Node3D
	if player == null or not can_play(str(player.name)):
		return
	var off := global_position - player.global_position
	var height := off.y
	off.y = 0.0
	if not _was_near(player, LIFT_RANGE) or height > 1.2:
		return
	var runner: Vector3 = _player_vel.get(player.name, Vector3.ZERO)
	runner.y = 0.0
	sleeping = false
	# from right at the feet, drift it out in front so it doesn't rise through your body
	var out := -player.global_transform.basis.z * maxf(0.9 - off.length(), 0.0) * 1.6
	linear_velocity = Vector3(runner.x * 0.9 + out.x, LIFT_SPEED * FASTER, runner.z * 0.9 + out.z)
	_ignore_body(player)
	# spin that matches the run, so the grass doesn't drag the ball away when it lands
	var drift := Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	angular_velocity = Vector3.UP.cross(drift) / RADIUS + Vector3(randf_range(-1.0, 1.0), randf_range(-3.0, 3.0), randf_range(-1.0, 1.0))
	_take_left = 0.0
	_last_holder = ""
	_no_dribble = 0.6
	_dribbler = ""
	_spin = 0.0
	_steer_owner = 0
	_lob_air = false
	_lift_cd = 0.3
	_lock_to(str(player.name))
	_lifter = str(player.name)
	_lift_guard = LIFT_GUARD_MAX
	_last_vel = linear_velocity
	_sound_cooldown = 0.2
	_play_sound.rpc("kick", 0.45)


# the ball touched the goal frame: ring the post or the crossbar
func _on_body_entered(body: Node) -> void:
	if not multiplayer.is_server() or _frame_cooldown > 0.0 or not body.is_in_group("goal_frame"):
		return
	var hit := maxf((linear_velocity - _last_vel).length(), _last_vel.length() * 0.6)
	if hit < 2.5:
		return
	_frame_cooldown = 0.12
	_sound_cooldown = 0.2  # so the plain bounce sound doesn't play on top
	_play_sound.rpc(str(body.get_meta("frame", "post")), clampf(hit / 16.0, 0.35, 1.0))


func _ignore_body(player: Node3D) -> void:
	_end_ghost()
	_ghost = player
	_ghost_left = 0.35
	add_collision_exception_with(player)


func _end_ghost() -> void:
	if is_instance_valid(_ghost):
		remove_collision_exception_with(_ghost)
	_ghost = null


# turn rate over the last quarter second; very sharp changes of direction are not a "curve"
func _track_turn(player_name: String, vel: Vector3, delta: float) -> void:
	var history: Array = _vel_hist.get(player_name, [])
	history.append(vel)
	if history.size() > 16:
		history.pop_front()
	_vel_hist[player_name] = history
	var turn := 0.0
	var old: Vector3 = history[0]
	if history.size() == 16 and old.length() > 3.0 and vel.length() > 3.0:
		turn = old.signed_angle_to(vel, Vector3.UP) / (15.0 * delta)
		if absf(turn) < 0.15 or absf(turn) > 2.5:
			turn = 0.0
	_aim_turn[player_name] = lerpf(float(_aim_turn.get(player_name, 0.0)), turn, 0.2)


func reset_ball() -> void:
	_history.clear()
	_end_ghost()
	_take_left = 0.0
	_last_holder = ""
	_locker = ""
	_lifter = ""
	_steer_owner = 0
	_lob_air = false
	_dribbler = ""
	_sprint_touch_cd = 0.0
	_spin = 0.0
	_last_vel = Vector3.ZERO
	_sound_cooldown = 0.3
	var rid := get_rid()
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis.IDENTITY, START_POS))
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
