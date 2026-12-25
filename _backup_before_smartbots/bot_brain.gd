extends Node
# AI brain for one bot player. It only runs on the host.
# A few times per second it looks at the ball, the team mates and the opponents and picks:
# shoot, pass, clear, dribble, chase the ball or run to its place in the formation.
# soccer_player.gd reads move_dir / want_sprint every frame and moves the body.
#
# Team shape: the team always wants one defender / midfielders / forward (see SHAPES).
# Humans are counted as part of the team: whatever slot a human is standing in is "covered",
# and the bots take the slots that are left. So if you go and attack, a bot drops back to
# cover your place, and if you stay back to defend, a bot goes forward.

const HALF_L := 35.0            # half the pitch length (PITCH_L / 2 in main.gd)
const SIDE_LIMIT := 17.5        # bots keep this far from the side walls
const GOAL_HALF := 4.0
const THINK_TIME := 0.12        # reaction time of a bot
const HAVE_BALL := 2.1          # ball this close = at my feet: dribble, pass or shoot
const SHOOT_RANGE := 23.0
const PASS_TARGET_SPEED := 11.5
const PASS_ROLL_FRICTION := 2.2
const LOB_PASS_DISTANCE := 24.0
const LOB_CLEARANCE_HEIGHT := 2.3
const BALL_GRAVITY := 9.8
const PASS_MAX_POWER := 24.0
# where each role normally stands, in metres from the own goal line
const SLOT_T := {"defender": 13.0, "midfielder": 32.0, "forward": 52.0}
const SHAPES := {
	1: ["midfielder"],
	2: ["defender", "forward"],
	3: ["defender", "midfielder", "forward"],
	4: ["defender", "midfielder", "forward", "midfielder"],
	5: ["defender", "defender", "midfielder", "midfielder", "forward"],
	6: ["defender", "defender", "midfielder", "midfielder", "forward", "forward"],
}

# shared by all bots (one plan per team, so the bots never disagree about who plays where)
static var _plans := {}        # team -> {time, count, roles, lanes}
static var _human_t := {}      # smoothed upfield position of every human
static var _roles_prev := {}   # player name -> last role (stops the roles from flip-flopping)
static var _receiver := {}     # team -> [bot name, until msec]: the bot a pass is meant for
static var _last_pass := {}    # team -> [passer name, until msec]: no ping-pong back to him
static var _pass_requests := {} # team -> [player name, expiry time]

var me: CharacterBody3D
var role := "midfielder"
var lane := -1.0               # which side of the pitch this bot prefers (-1 / +1)
var team := "blue"
var move_dir := Vector3.ZERO
var want_sprint := false

var _think_left := 0.0
var _kick_cd := 0.0        # time before this bot may kick again
var _recover := 0.0        # after a kick: go back to position instead of chasing the ball
var _hold := 0.0           # how long this bot has been dribbling
var _stuck_pos := Vector3.ZERO
var _stuck_time := 0.0
var _chasing := false
var _arrive := true        # slow down near the target (formation), not when going for the ball
var _target := Vector3.ZERO
var _face := Vector3.ZERO
var _separate_foes := true


static func request_pass_to(team_name: String, receiver_name: String) -> void:
	_pass_requests[team_name] = [receiver_name, Time.get_ticks_msec() + 4000]


func update(delta: float) -> void:
	_kick_cd -= delta
	_recover -= delta
	_think_left -= delta
	if _think_left <= 0.0:
		_think_left = THINK_TIME + randf() * 0.05
		_think()
	_steer(delta)


func stop() -> void:
	move_dir = Vector3.ZERO
	want_sprint = false
	_target = _flat(me.global_position)
	_hold = 0.0


func _think() -> void:
	var ball = me.get_node_or_null("../../Ball")
	if ball == null:
		stop()
		return
	team = me.team_name()
	if team == "":
		team = "blue"
	var a := 1.0 if team == "blue" else -1.0   # blue attacks +Z, orange attacks -Z
	var my_pos := _flat(me.global_position)
	var ball_pos: Vector3 = ball.global_position
	var ball_flat := _flat(ball_pos)
	var ball_vel := _flat(ball.linear_velocity)

	var mates: Array = []
	var foes: Array = []
	for p in me.get_parent().get_children():
		if p == me or p.is_queued_for_deletion():
			continue
		var t: String = p.team_name()
		if t == team:
			mates.append(p)
		elif t != "":
			foes.append(p)

	# who plays where: humans keep the slot they stand in, bots cover the rest
	var members := mates.duplicate()
	members.append(me)
	var plan := _plan_for(a, members)
	role = plan["roles"].get(str(me.name), "midfielder")
	lane = plan["lanes"].get(str(me.name), -1.0)

	var d_me := my_pos.distance_to(ball_flat)
	var d_mate := _nearest_dist(mates, ball_flat)
	var d_foe := _nearest_dist(foes, ball_flat)
	var ours := minf(d_me, d_mate)
	var team_ball := ours < 3.0 and ours < d_foe - 0.3
	var foe_ball := d_foe < 3.0 and d_foe < ours - 0.3
	var ball_t := _t_of(ball_flat, a)

	# a pass was just played to a bot: he takes the ball, the others stay out of his way
	var now := Time.get_ticks_msec()
	var rec: Array = _receiver.get(team, [])
	var receiver_live := rec.size() == 2 and now < int(rec[1])
	var i_receive := receiver_live and str(rec[0]) == str(me.name)

	# the closest player of the team goes for the ball (a small bonus stops two bots swapping all the time)
	var can_chase := _recover <= 0.0
	if role == "defender" and ball_t > 46.0 and d_me > 7.0:
		can_chase = false
	elif role == "forward" and ball_t < 18.0 and d_me > 9.0:
		can_chase = false
	if receiver_live and not i_receive and d_me > 3.0:
		can_chase = false
	_chasing = i_receive or (can_chase and d_me - (1.5 if _chasing else 0.0) <= d_mate)

	_face = Vector3.ZERO
	_separate_foes = not _chasing
	if _chasing and d_me <= HAVE_BALL and ball_pos.y < 1.6 and ball.can_play(str(me.name)):
		_with_ball(ball, a, my_pos, ball_pos, mates, foes)
		return
	_hold = 0.0
	want_sprint = false
	if _chasing:
		_arrive = false
		_target = _clamp_ball(ball_flat + ball_vel * clampf(d_me / 12.0, 0.0, 0.7))
		want_sprint = d_me > 8.0
		return
	_arrive = true
	# a hard shot is coming at my goal: get on its path to block it
	if role != "forward" and ball_vel.length() > 8.0 and ball_vel.z * a < -5.0 and ball_t < 40.0:
		var dir := ball_vel.normalized()
		var along := clampf((my_pos - ball_flat).dot(dir), 0.0, 45.0)
		_target = _clamp_pitch(ball_flat + dir * along)
		_arrive = false
		want_sprint = true
		return
	_target = _formation_spot(a, ball_flat, ball_t, team_ball, foe_ball, mates, foes)
	var to_spot := my_pos.distance_to(_target)
	if to_spot < 4.0 and d_me < 20.0:
		_face = ball_flat - my_pos   # in place: watch the ball
	want_sprint = to_spot > 14.0


# ---------------------------------------------------------------- team plan

# Gives every member of the team a role. Humans are matched first (to the slot they stand in),
# then the bots are matched to the slots that are still free. Recomputed every 0.4 s.
func _plan_for(a: float, members: Array) -> Dictionary:
	var now := Time.get_ticks_msec()
	var cached: Dictionary = _plans.get(team, {})
	if not cached.is_empty() and now - int(cached["time"]) < 400 and int(cached["count"]) == members.size():
		return cached
	var free: Array = SHAPES[clampi(members.size(), 1, 6)].duplicate()
	var roles := {}
	var humans: Array = []
	var bots: Array = []
	for m in members:
		if m.is_bot:
			bots.append(m)
		else:
			humans.append(m)
			# smoothed, so a short sprint upfield does not reshuffle the whole team
			var key := str(m.name)
			var t := _t_of(_flat(m.global_position), a)
			_human_t[key] = lerpf(float(_human_t.get(key, t)), t, 0.3)
	humans.sort_custom(func(x, y): return float(_human_t[str(x.name)]) < float(_human_t[str(y.name)]))
	for h in humans:
		var key := str(h.name)
		if free.is_empty():
			roles[key] = "midfielder"
			continue
		var ht: float = _human_t[key]
		var best_i := 0
		var best_d := 1e9
		for i in free.size():
			var d := absf(float(SLOT_T[free[i]]) - ht)
			if d < best_d:
				best_d = d
				best_i = i
		# stay in the old slot unless he is clearly somewhere else now
		var prev_i := free.find(str(_roles_prev.get(key, "")))
		if prev_i >= 0 and absf(float(SLOT_T[free[prev_i]]) - ht) <= best_d + 7.0:
			best_i = prev_i
		roles[key] = free[best_i]
		free.remove_at(best_i)
	# bots: keep the order they already have, so the same bot keeps the same job
	bots.sort_custom(Callable(self, "_bot_before").bind(a))
	free.sort_custom(func(x, y): return float(SLOT_T[x]) < float(SLOT_T[y]))
	for i in bots.size():
		roles[str(bots[i].name)] = free[i] if i < free.size() else "midfielder"
	for k in roles:
		_roles_prev[k] = roles[k]
	# which side each bot plays on (bots in the same role take opposite sides, a human counts too)
	var lanes := {}
	var seen := {}
	var named := bots.duplicate()
	named.sort_custom(func(x, y): return str(x.name) < str(y.name))
	for b in named:
		var r: String = roles[str(b.name)]
		var idx: int = seen.get(r, 0)
		seen[r] = idx + 1
		var ln := -1.0 if idx % 2 == 0 else 1.0
		for h in humans:
			if roles.get(str(h.name), "") == r:
				var hx: float = h.global_position.x
				ln = -signf(hx) if hx != 0.0 else 1.0
				if idx % 2 == 1:
					ln = -ln
				break
		lanes[str(b.name)] = ln
	var plan := {"time": now, "count": members.size(), "roles": roles, "lanes": lanes}
	_plans[team] = plan
	return plan


func _bot_before(x, y, a: float) -> bool:
	var kx := _bot_key(x, a)
	var ky := _bot_key(y, a)
	if kx != ky:
		return kx < ky
	return str(x.name) < str(y.name)


func _bot_key(bot, a: float) -> float:
	var prev := str(_roles_prev.get(str(bot.name), ""))
	if SLOT_T.has(prev):
		return float(SLOT_T[prev])
	return _t_of(_flat(bot.global_position), a)


# Where this bot should stand when it is not the one going for the ball.
func _formation_spot(a: float, ball_flat: Vector3, ball_t: float, team_ball: bool, foe_ball: bool, mates: Array, foes: Array) -> Vector3:
	var progress := clampf(ball_t / (HALF_L * 2.0), 0.0, 1.0)
	var x := 0.0
	var t := 0.0
	match role:
		"defender":
			t = lerpf(9.0, 26.0, progress)
			x = clampf(ball_flat.x * 0.45 + lane * 5.0, -SIDE_LIMIT, SIDE_LIMIT)
			if foe_ball:
				t = minf(t, maxf(ball_t - 5.0, 8.0))   # stay goal side of the attacker
		"forward":
			t = lerpf(34.0, 58.0, progress)
			if team_ball:
				t = maxf(t, ball_t + 7.0)   # run ahead so the carrier has a pass
			x = clampf(-ball_flat.x * 0.35 + lane * 7.0, -SIDE_LIMIT, SIDE_LIMIT)
		_:
			t = lerpf(20.0, 44.0, progress)
			if team_ball:
				t = maxf(t, ball_t + 4.0)
			x = clampf(ball_flat.x * 0.5 + lane * 8.0, -SIDE_LIMIT, SIDE_LIMIT)
	var anchor := Vector3(x, 0.0, (clampf(t, 6.0, HALF_L * 2.0 - 8.0) - HALF_L) * a)
	return _best_support_position(anchor, ball_flat, ball_t, a, team_ball, foe_ball, mates, foes)


func _best_support_position(anchor: Vector3, ball_flat: Vector3, ball_t: float, a: float, team_ball: bool, foe_ball: bool, mates: Array, foes: Array) -> Vector3:
	var best := anchor
	var best_score := -INF
	var ideal_ball_distance := 15.0 if role == "defender" else 10.0 if role == "forward" else 12.0
	for lateral in [-6.0, 0.0, 6.0]:
		for depth in [-5.0, 0.0, 5.0]:
			var candidate := _clamp_pitch(anchor + Vector3(lateral, 0.0, depth * a))
			var opponent_space := minf(_nearest_dist(foes, candidate), 12.0)
			var teammate_space := minf(_nearest_dist(mates, candidate), 12.0)
			var ball_distance := candidate.distance_to(ball_flat)
			var score := opponent_space * 0.75 + teammate_space * 0.28
			score -= candidate.distance_to(anchor) * 0.55
			score -= absf(ball_distance - ideal_ball_distance) * 0.22
			if ball_distance < 6.0:
				score -= 3.0
			var candidate_t := _t_of(candidate, a)
			if team_ball and role == "forward" and candidate_t < ball_t + 4.0:
				score -= 4.5
			if foe_ball and role == "defender" and candidate_t > ball_t - 3.0:
				score -= 4.5
			if _lane_blocked(ball_flat, candidate, foes, 1.8):
				score -= 3.0
			else:
				score += 1.0
			if score > best_score:
				best = candidate
				best_score = score
	return best


# ---------------------------------------------------------------- with the ball

# The ball is at my feet: shoot if I can, pass if I'm pressed or a mate is better placed, else dribble.
func _with_ball(ball, a: float, my_pos: Vector3, ball_pos: Vector3, mates: Array, foes: Array) -> void:
	_arrive = false
	want_sprint = false
	_hold += THINK_TIME
	if str(_receiver.get(team, [""])[0]) == str(me.name):
		_receiver.erase(team)   # the pass arrived
	var goal := Vector3(0.0, 0.0, a * HALF_L)
	var goal_dist := my_pos.distance_to(goal)
	var foe_dist := _nearest_dist(foes, my_pos)
	var my_t := _t_of(my_pos, a)
	# stuck with the ball (a wall, a crowd of players)? every second check we got somewhere, else boot it upfield
	if _hold <= THINK_TIME * 1.5:
		_stuck_pos = my_pos
		_stuck_time = 0.0
	_stuck_time += THINK_TIME
	if _stuck_time >= 1.0:
		var moved := my_pos.distance_to(_stuck_pos)
		_stuck_pos = my_pos
		_stuck_time = 0.0
		if moved < 1.5 and _kick_cd <= 0.0 and ball_pos.y < 2.0:
			var out := Vector3(clampf(-my_pos.x, -6.0, 6.0), 0.0, my_pos.z + a * 20.0) - my_pos
			_kick(ball, out.normalized(), 0.3, 20.0)
			return
	if _kick_cd <= 0.0 and ball_pos.y < 2.0:
		var requested_receiver := _requested_receiver()
		if requested_receiver != "":
			for mate in mates:
				if str(mate.name) == requested_receiver:
					var request_distance := _flat(mate.global_position).distance_to(my_pos)
					if request_distance >= 5.0 and request_distance <= 32.0:
						_pass_to(ball, my_pos, mate, foes)
						return
		var aim := _goal_aim(a, foes)
		var in_range := goal_dist < SHOOT_RANGE
		var lane_ok := not _lane_blocked(my_pos, aim, foes, 1.4)
		var pressured := foe_dist < 4.0
		var mate: Node = _best_pass(my_pos, a, mates, foes, pressured)
		# 1) a clear shot: take it
		if in_range and (lane_ok or goal_dist < 8.0):
			_shoot(ball, my_pos, aim, goal_dist)
			return
		# 2) the shot is blocked but a team mate is free: give it to him
		if in_range and mate != null:
			_pass_to(ball, my_pos, mate, foes)
			return
		# 3) nothing else and an opponent is on me: shoot anyway
		if in_range and (goal_dist < 11.0 or foe_dist < 2.5):
			_shoot(ball, my_pos, aim, goal_dist)
			return
		# 4) a team mate is in a better spot (he could shoot, or I'm under pressure, or I've held it long enough)
		if mate != null:
			var mate_goal := _flat(mate.global_position).distance_to(goal)
			var mate_can_shoot := mate_goal < SHOOT_RANGE - 3.0 and goal_dist > SHOOT_RANGE
			if pressured or _hold > 1.4 or mate_can_shoot:
				_pass_to(ball, my_pos, mate, foes)
				return
		if pressured and foe_dist < 2.6 and my_t < 16.0:
			_clear(ball, my_pos, a, foes)
			return
	_target = _clamp_pitch(my_pos + _dribble_dir(my_pos, a, foes) * 8.0)


func _shoot(ball, my_pos: Vector3, aim: Vector3, goal_dist: float) -> void:
	var dir := (aim - my_pos).normalized()
	dir = dir.rotated(Vector3.UP, randf_range(-0.05, 0.05))   # not a perfect shot every time
	var up := 0.12 + goal_dist * 0.005
	var power := lerpf(24.0, 31.0, clampf((goal_dist - 6.0) / 16.0, 0.0, 1.0))
	_kick(ball, dir, up, power)


func _pass_to(ball, my_pos: Vector3, mate: Node, foes: Array) -> void:
	var mp := _flat(mate.global_position)
	# The host estimates horizontal velocity from replicated positions for every player.
	var mate_vel: Vector3 = ball._player_vel.get(mate.name, Vector3.ZERO)
	var d := my_pos.distance_to(mp)
	var lead := mp
	var pace := _ground_pass_power(d)
	var lead_time := 0.0
	for _i in range(2):
		pace = _ground_pass_power(d)
		lead_time = minf(_ground_pass_travel_time(d, pace) * 0.9, 2.0)
		lead = _lead_pass_target(mp, mate_vel, lead_time)
		d = my_pos.distance_to(lead)
	var up := 0.03
	var use_lob := _should_lob_pass(d, _lane_blocked(my_pos, lead, foes, 1.7))
	if use_lob:
		for _i in range(2):
			up = clampf(LOB_CLEARANCE_HEIGHT * 4.0 / maxf(d, 1.0), 0.65, 1.15)
			pace = _lob_pass_power(d, up)
			var flight_time := 2.0 * pace * up / (sqrt(1.0 + up * up) * BALL_GRAVITY)
			lead_time = minf(flight_time * 0.9, 2.5)
			lead = _lead_pass_target(mp, mate_vel, lead_time)
			d = my_pos.distance_to(lead)
		up = clampf(LOB_CLEARANCE_HEIGHT * 4.0 / maxf(d, 1.0), 0.65, 1.15)
		pace = _lob_pass_power(d, up)
	else:
		pace = _ground_pass_power(d)
	var now := Time.get_ticks_msec()
	_last_pass[team] = [str(me.name), now + 3000]
	if mate.is_bot:
		_receiver[team] = [str(mate.name), now + 2500]   # he goes and gets it
	if _requested_receiver() == str(mate.name):
		_pass_requests.erase(team)
	_kick(ball, (lead - my_pos).normalized(), up, pace)


func _requested_receiver() -> String:
	var request: Array = _pass_requests.get(team, [])
	if request.size() != 2:
		return ""
	if Time.get_ticks_msec() >= int(request[1]):
		_pass_requests.erase(team)
		return ""
	return str(request[0])


func _ground_pass_power(distance: float) -> float:
	var arrival_speed_squared := PASS_TARGET_SPEED * PASS_TARGET_SPEED
	return clampf(sqrt(arrival_speed_squared + 2.0 * PASS_ROLL_FRICTION * distance), 9.0, PASS_MAX_POWER)


func _ground_pass_travel_time(distance: float, pace: float) -> float:
	return maxf((pace - PASS_TARGET_SPEED) / PASS_ROLL_FRICTION, 0.0)


func _lead_pass_target(receiver_pos: Vector3, receiver_velocity: Vector3, travel_time: float) -> Vector3:
	return _clamp_ball(receiver_pos + _flat(receiver_velocity) * travel_time)


func _lob_pass_power(distance: float, up: float) -> float:
	var speed_squared := distance * BALL_GRAVITY * (1.0 + up * up) / (2.0 * up)
	return clampf(sqrt(maxf(speed_squared, 0.0)) * 1.05, 8.0, PASS_MAX_POWER)


func _should_lob_pass(distance: float, ground_lane_blocked: bool) -> bool:
	return distance >= LOB_PASS_DISTANCE or ground_lane_blocked


func _clear(ball, my_pos: Vector3, a: float, foes: Array) -> void:
	# boot it upfield towards the wing that is away from the nearest opponent
	var side := 1.0
	for f in foes:
		if _flat(f.global_position).distance_to(my_pos) < 5.0:
			side = -signf(f.global_position.x - my_pos.x)
			if side == 0.0:
				side = 1.0
			break
	var tgt := _clamp_pitch(Vector3(clampf(my_pos.x + side * 10.0, -13.0, 13.0), 0.0, my_pos.z + a * 24.0))
	_kick(ball, (tgt - my_pos).normalized(), 0.45, 22.0)


func _kick(ball, flat_dir: Vector3, up: float, power: float) -> void:
	flat_dir.y = 0.0
	flat_dir = flat_dir.normalized()
	var dir := (flat_dir + Vector3.UP * up).normalized()
	ball.bot_kick(me, dir, power, 0.0)
	me.rotation.y = atan2(-flat_dir.x, -flat_dir.z)
	_kick_cd = 0.7
	_recover = 0.9
	_hold = 0.0


# The best team mate to pass to. Good = open (no opponent close), a clear lane, further upfield,
# and best of all a spot from where he can shoot. Not back to the one who just passed to me.
func _best_pass(my_pos: Vector3, a: float, mates: Array, foes: Array, pressured: bool) -> Node:
	var my_t := _t_of(my_pos, a)
	var goal := Vector3(0.0, 0.0, a * HALF_L)
	var now := Time.get_ticks_msec()
	var lp: Array = _last_pass.get(team, [])
	var best: Node = null
	var best_score := -999.0
	for m in mates:
		var mp := _flat(m.global_position)
		var d := my_pos.distance_to(mp)
		if d < 5.0 or d > 32.0:
			continue
		var gain := _t_of(mp, a) - my_t
		var open := _nearest_dist(foes, mp)
		if not pressured and (gain < 0.0 or open < 2.5):
			continue   # no back passes or passes to a marked player unless I'm in trouble
		var ground_lane_blocked := _lane_blocked(my_pos, mp, foes, 1.7)
		var score := gain * 0.5 + minf(open, 9.0) * 1.3 - d * 0.12
		if ground_lane_blocked:
			score -= 2.0
		var mate_goal := mp.distance_to(goal)
		if mate_goal < SHOOT_RANGE:
			score += 5.0 + (SHOOT_RANGE - mate_goal) * 0.2
		if gain < 0.0:
			score -= 6.0
		if lp.size() == 2 and now < int(lp[1]) and str(m.name) == str(lp[0]):
			score -= 8.0
		if score > best_score:
			best_score = score
			best = m
	if best_score < (-100.0 if pressured else 3.0):
		return null
	return best


# A corner of the goal, on the side away from the opponent standing nearest to the goal.
func _goal_aim(a: float, foes: Array) -> Vector3:
	var keeper_x := 0.0
	var best := 9.0
	for f in foes:
		var fp := _flat(f.global_position)
		var d := absf(fp.z - a * HALF_L)
		if d < best:
			best = d
			keeper_x = fp.x
	var side := -1.0 if keeper_x >= 0.0 else 1.0
	return Vector3(side * (GOAL_HALF - 1.1) + randf_range(-0.5, 0.5), 0.0, a * (HALF_L + 0.6))


# Run at the goal, bending round opponents that are in the way.
func _dribble_dir(my_pos: Vector3, a: float, foes: Array) -> Vector3:
	var want := (Vector3(0.0, 0.0, a * HALF_L) - my_pos).normalized()
	var steer := want
	var right := want.cross(Vector3.UP)
	for f in foes:
		var to := _flat(f.global_position) - my_pos
		var d := to.length()
		if d < 4.5 and d > 0.01 and to.normalized().dot(want) > 0.2:
			var s := -signf(right.dot(to))
			if s == 0.0:
				s = 1.0
			steer += right * s * (4.5 - d) / 4.5 * 1.6
	return steer.normalized()


func _lane_blocked(from: Vector3, to: Vector3, foes: Array, radius: float) -> bool:
	var seg := to - from
	var len2 := seg.length_squared()
	if len2 < 0.01:
		return false
	for f in foes:
		var fp := _flat(f.global_position)
		var k := clampf((fp - from).dot(seg) / len2, 0.0, 1.0)
		if k < 0.08:
			continue
		if fp.distance_to(from + seg * k) < radius:
			return true
	return false


func _steer(delta: float) -> void:
	var my_pos := _flat(me.global_position)
	var to := _target - my_pos
	var dist := to.length()
	if dist < 0.35:
		move_dir = Vector3.ZERO
	else:
		move_dir = to / dist
		if _arrive:
			move_dir *= clampf(dist / 2.5, 0.0, 1.0)
	# don't stand on top of other players (the one chasing the ball may close in on opponents)
	for p in me.get_parent().get_children():
		if p == me or p.is_queued_for_deletion():
			continue
		if not _separate_foes and p.team_name() != team:
			continue
		var off := my_pos - _flat(p.global_position)
		var d := off.length()
		if d < 2.2 and d > 0.01:
			move_dir += off / d * (2.2 - d) / 2.2 * 0.9
	move_dir = move_dir.limit_length(1.0)
	var face := _face
	if face.length() < 0.1:
		face = move_dir
	if face.length() > 0.1:
		me.rotation.y = lerp_angle(me.rotation.y, atan2(-face.x, -face.z), 1.0 - exp(-14.0 * delta))


func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


# how far upfield a point is: 0 = my own goal line, 70 = the opponent's goal line
func _t_of(pos: Vector3, a: float) -> float:
	return pos.z * a + HALF_L


func _clamp_pitch(v: Vector3) -> Vector3:
	return Vector3(clampf(v.x, -SIDE_LIMIT, SIDE_LIMIT), 0.0, clampf(v.z, -HALF_L + 3.0, HALF_L - 3.0))


# going for the ball: it can be right against a wall, so allow (almost) the whole pitch
func _clamp_ball(v: Vector3) -> Vector3:
	return Vector3(clampf(v.x, -20.2, 20.2), 0.0, clampf(v.z, -HALF_L + 0.8, HALF_L - 0.8))


func _nearest_dist(list: Array, from: Vector3) -> float:
	var best := 999.0
	for p in list:
		if is_instance_valid(p):
			best = minf(best, _flat(p.global_position).distance_to(from))
	return best
