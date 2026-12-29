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
const BALL_GRAVITY := 9.8 * 1.8   # same as GRAVITY_SCALE in soccer_ball.gd
const PASS_MAX_POWER := 24.0
const TRAP_SPEED := 7.5        # wanted ball speed relative to the receiver (dribble code needs < 10)
const TRAP_LIMIT := 9.4        # ball-minus-receiver speed that can still be controlled (game limit 10)
const TURN_HORIZON := 1.1       # seconds a curved run is expected to keep curving
const LOB_UP := 0.8
const BOT_REACH_SPEED := 7.6
# Measured in this game: metres travelled and speed of a ground pass, every 0.25 s
const ROLL := {
	10.0: [[2.2,7.9],[4.1,6.9],[5.7,6.0],[7.1,5.2],[8.3,4.5],[9.3,3.8],[10.2,3.1],[10.9,2.5],[11.4,2.0],[11.8,1.4],[12.1,1.0],[12.3,0.5]],
	13.0: [[3.0,10.7],[5.4,9.2],[7.6,8.2],[9.5,7.2],[11.2,6.3],[12.7,5.5],[13.9,4.7],[15.0,4.0],[15.9,3.3],[16.7,2.7],[17.3,2.1],[17.7,1.6]],
	16.0: [[3.7,13.6],[6.8,11.6],[9.5,10.4],[12.0,9.2],[14.1,8.2],[16.0,7.2],[17.7,6.3],[19.2,5.5],[20.4,4.7],[21.5,4.0],[22.4,3.3],[23.2,2.7]],
	19.0: [[4.5,16.5],[8.3,13.9],[11.6,12.5],[14.5,11.2],[17.2,10.0],[19.5,8.9],[21.6,7.9],[23.5,7.0],[25.1,6.1],[26.5,5.3],[27.7,4.5],[28.8,3.8]],
	22.0: [[5.5,19.4],[10.0,16.6],[13.8,14.7],[17.3,13.3],[20.4,11.9],[23.3,10.7],[25.8,9.5],[28.0,8.5],[30.0,7.5],[31.7,6.5],[33.3,5.7],[34.6,4.9]],
	24.0: [[6.3,21.4],[11.2,18.5],[15.5,16.2],[19.3,14.6],[22.8,13.2],[25.9,11.8],[28.7,10.6],[31.2,9.5],[33.4,8.4],[35.4,7.4],[37.1,6.5],[38.6,5.6]],
}
# lob with LOB_UP: [distance to the landing spot, power, flight time]
const LOBS := [[4.0,7.0,0.8],[8.6,10.0,1.1],[13.9,13.0,1.55],[19.5,16.0,1.9],[28.0,19.0,2.35],[36.0,22.0,2.65],[42.5,24.0,2.85]]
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
const ROLE_HOLD_DIST := 7.0    # ball this close: don't rotate to another role
const COMMIT_DIST := 5.0       # ball this close and I'm nearest: go and get it
const HOLD_TIME := 1.0         # how long the bot sticks with it
var _role_hold := 0.0
var _commit := 0.0
var _has_role := false
var _arrive := true        # slow down near the target (formation), not when going for the ball
var _target := Vector3.ZERO
var _face := Vector3.ZERO
var _separate_foes := true
var _standing := false


static func request_pass_to(team_name: String, receiver_name: String) -> void:
	_pass_requests[team_name] = [receiver_name, Time.get_ticks_msec() + 4000]


func update(delta: float) -> void:
	_kick_cd -= delta
	_recover -= delta
	_think_left -= delta
	_role_hold -= delta
	_commit -= delta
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
	# the ball is near me: keep playing my role for a moment instead of rotating
	if _flat(me.global_position).distance_to(_flat(ball.global_position)) < ROLE_HOLD_DIST:
		_role_hold = HOLD_TIME
	if _role_hold <= 0.0 or not _has_role:
		role = plan["roles"].get(str(me.name), "midfielder")
		lane = plan["lanes"].get(str(me.name), -1.0)
		_has_role = true
	else:
		_roles_prev[str(me.name)] = role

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
	# who gets there first counts, not who is closest right now
	var my_time := _reach_time(ball, me)
	var mate_time := 99.0
	for m in mates:
		if not m.is_bot:
			# a human only "has" the ball if he is near it or really heading for it
			var to_ball := ball_flat - _flat(m.global_position)
			var closing := _flat(ball._aim_vel.get(m.name, Vector3.ZERO)).dot(to_ball.normalized())
			if to_ball.length() > 4.0 and closing < 3.0:
				continue
		mate_time = minf(mate_time, _reach_time(ball, m))
	_chasing = i_receive or (can_chase and my_time - (0.25 if _chasing else 0.0) <= mate_time)
	# nearest to a close ball: commit to it, don't run off to a formation spot
	var may_commit := _recover <= 0.0 and (i_receive or not receiver_live)
	if may_commit and d_me < COMMIT_DIST and d_me <= d_mate + 0.3:
		_commit = HOLD_TIME
	if may_commit and _commit > 0.0 and d_me < ROLE_HOLD_DIST and d_me <= d_mate + 2.0:
		_chasing = true
	# never take the ball off a team mate's feet, and leave him the pass that is meant for him
	var holder: String = ball._dribbler
	if holder != "" and holder != str(me.name):
		for m in mates:
			if str(m.name) == holder:
				_chasing = false
	if receiver_live and not i_receive:
		for m in mates:
			if str(m.name) == str(rec[0]) and not m.is_bot and d_me > 1.5:
				_chasing = false

	_face = Vector3.ZERO
	_separate_foes = not _chasing
	if _chasing and d_me <= HAVE_BALL and ball_pos.y < 1.6 and ball.can_play(str(me.name)):
		_with_ball(ball, a, my_pos, ball_pos, mates, foes)
		return
	_hold = 0.0
	var want_sprint_was := want_sprint
	want_sprint = false
	if _chasing:
		_arrive = false
		_target = _intercept(ball, my_pos)
		var run := my_pos.distance_to(_target)
		want_sprint = me.stamina > 12.0 and (run > 7.0 or (run > 2.5 and d_foe < d_me + 4.0))
		if d_me < 4.0:
			_face = ball_flat - my_pos   # look at the ball to trap it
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
	# 2 v 2: when we have the ball, my only team mate needs help up front
	var supporting := mates.size() == 1 and not foe_ball and (team_ball or receiver_live or ours + 2.0 < d_foe)
	if supporting:
		var kept := role
		role = "forward"   # only for picking the spot, my real role stays
		_target = _formation_spot(a, ball_flat, ball_t, true, false, mates, foes)
		role = kept
		if my_pos.distance_to(ball_flat) < 24.0:
			_face = ball_flat - my_pos   # ready for the pass
		want_sprint = my_pos.distance_to(_target) > (4.0 if want_sprint_was else 7.0)
		return
	_target = _formation_spot(a, ball_flat, ball_t, team_ball, foe_ball, mates, foes)
	var defending := false
	if foe_ball or (not team_ball and ball_t < 30.0):
		var own_goal := Vector3(0.0, 0.0, -a * HALF_L)
		if role == "defender" and ball_t < 30.0:
			# last man: stand between the ball and my goal, like a keeper coming out
			var out := ball_flat - own_goal
			_target = _clamp_pitch(own_goal + out.normalized() * clampf(out.length() * 0.45, 2.5, 9.0))
			defending = true
		elif role != "forward":
			var mark := _mark_target(a, ball_flat, mates, foes)
			if mark != null:
				# goal side of him and a bit towards the ball, to cut out the pass
				var fp := _flat(mark.global_position) + _flat(ball._aim_vel.get(mark.name, Vector3.ZERO)) * 0.35
				_target = _clamp_pitch(fp + (own_goal - fp).normalized() * 1.7 + (ball_flat - fp).normalized() * 0.8)
				defending = true
	var to_spot := my_pos.distance_to(_target)
	if defending or (to_spot < 4.0 and d_me < 24.0):
		_face = ball_flat - my_pos   # watch the ball
	if defending:
		want_sprint = to_spot > (4.0 if want_sprint_was else 7.0)
	else:
		want_sprint = to_spot > (7.0 if want_sprint_was else 13.0)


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
			if candidate.distance_to(_target) < 3.5:
				score += 1.5   # keep the spot I am already going to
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
					if request_distance >= 4.0 and request_distance <= 40.0:
						_pass_to(ball, my_pos, mate, foes)
						return
		var aim := _goal_aim(a, foes)
		var in_range := goal_dist < SHOOT_RANGE
		var lane_ok := not _lane_blocked(my_pos, aim, foes, 1.4)
		var pressured := foe_dist < 4.0
		var mate: Node = _best_pass(ball, my_pos, a, mates, foes, pressured)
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
	_kick(ball, dir, up, power, true)


func _pass_to(ball, my_pos: Vector3, mate: Node, foes: Array) -> void:
	var from := _flat(ball.global_position)
	var plan := _pass_plan(ball, from, mate, false)
	var risky := _pass_margin(ball, from, plan["target"], foes) < 0.0
	if risky or from.distance_to(plan["target"]) >= LOB_PASS_DISTANCE:
		plan = _pass_plan(ball, from, mate, true)
	var now := Time.get_ticks_msec()
	_last_pass[team] = [str(me.name), now + 3000]
	_receiver[team] = [str(mate.name), now + 2500]   # he goes and gets it, other bots stay clear
	if _requested_receiver() == str(mate.name):
		_pass_requests.erase(team)
	_kick(ball, (plan["target"] - from).normalized(), plan["up"], plan["power"], true)


# Where the receiver will be when the ball gets there, and how hard to hit it.
func _pass_plan(ball, from: Vector3, mate: Node, lob: bool) -> Dictionary:
	var mp := _flat(mate.global_position)
	var vel := _flat(ball._aim_vel.get(mate.name, Vector3.ZERO))
	if vel.length() < 1.0:
		vel = Vector3.ZERO   # standing: play it to the feet
	var turn := float(ball._aim_turn.get(mate.name, 0.0))
	var t := from.distance_to(mp) / 13.0
	var target := mp
	var power := 12.0
	for _i in range(10):
		target = _clamp_ball(_predict(mp, vel, turn, t))
		var heading := vel.rotated(Vector3.UP, turn * minf(t, TURN_HORIZON))
		var d := from.distance_to(target)
		var time := 0.0
		if lob:
			# land a little short so it rolls onto his feet
			var spot := _lob_for(maxf(d - 2.5, 4.0))
			power = spot[0]
			time = spot[1] + 0.5
		else:
			var line := (target - from).normalized()
			var away := heading.dot(line)
			var side := (heading - line * away).length()
			# the receiver can only trap a ball that is not too fast compared with him
			var max_arrive := away + sqrt(maxf(TRAP_LIMIT * TRAP_LIMIT - side * side, 1.0))
			var arrive := clampf(minf(TRAP_SPEED + away * 0.8, max_arrive), 2.0, 13.0)
			var roll := _ground_for(d, arrive)
			power = roll[0]
			time = roll[1]
		t = lerpf(t, minf(time, 3.0), 0.6)
	return {"target": target, "power": power, "up": LOB_UP if lob else 0.03}


# where a player will be in "t" seconds if he keeps his speed and keeps curving for a moment
func _predict(pos: Vector3, vel: Vector3, turn: float, t: float) -> Vector3:
	var v := vel
	var left := t
	var elapsed := 0.0
	while left > 0.0:
		var step := minf(left, 0.1)
		if elapsed < TURN_HORIZON:
			v = v.rotated(Vector3.UP, turn * step)
		pos += v * step
		left -= step
		elapsed += step
	return pos


# [time, speed] of a ground pass of this power after "distance" metres
func _roll_at(power: float, distance: float) -> Array:
	var keys := ROLL.keys()
	var i := 0
	while i < keys.size() - 2 and power > float(keys[i + 1]):
		i += 1
	var w := (power - float(keys[i])) / (float(keys[i + 1]) - float(keys[i]))
	var last_d := 0.0
	var last_v := power
	for n in 12:
		var d := lerpf(ROLL[keys[i]][n][0], ROLL[keys[i + 1]][n][0], w)
		var v := lerpf(ROLL[keys[i]][n][1], ROLL[keys[i + 1]][n][1], w)
		if d >= distance:
			var k := (distance - last_d) / maxf(d - last_d, 0.01)
			return [(n + k) * 0.25, lerpf(last_v, v, k)]
		last_d = d
		last_v = v
	return [3.5, 0.0]


# [power, time] so that the ball reaches "distance" metres at "arrive" m/s
func _ground_for(distance: float, arrive: float) -> Array:
	var low := 9.0
	var high := PASS_MAX_POWER
	for _i in range(12):
		var mid := (low + high) * 0.5
		if float(_roll_at(mid, distance)[1]) < arrive:
			low = mid
		else:
			high = mid
	return [high, _roll_at(high, distance)[0]]


# [power, flight time] of a lob that lands "distance" metres away
func _lob_for(distance: float) -> Array:
	for i in range(1, LOBS.size()):
		if distance <= float(LOBS[i][0]) or i == LOBS.size() - 1:
			var a: Array = LOBS[i - 1]
			var b: Array = LOBS[i]
			var k := clampf((distance - a[0]) / (b[0] - a[0]), 0.0, 1.0)
			return [lerpf(a[1], b[1], k), lerpf(a[2], b[2], k) / 1.342]
	return [16.0, 1.9]


# how much room a ground pass has: below 0, an opponent can step into it
func _pass_margin(ball, from: Vector3, to: Vector3, foes: Array) -> float:
	var margin := 99.0
	var total := from.distance_to(to)
	for k in range(1, 9):
		var point := from.lerp(to, k / 8.0)
		var t: float = _roll_at(16.0, total * k / 8.0)[0]
		for f in foes:
			var fp := _flat(f.global_position) + _flat(ball._aim_vel.get(f.name, Vector3.ZERO)) * minf(t, 0.4)
			margin = minf(margin, fp.distance_to(point) - 1.1 - 4.5 * maxf(t - 0.3, 0.0))
	return margin


# The opponent without the ball that I should pick up: the closest to my goal that no
# team mate is nearer to. The same man is kept by the same bot because the nearest one takes him.
func _mark_target(a: float, ball_flat: Vector3, mates: Array, foes: Array) -> Node3D:
	var my_pos := _flat(me.global_position)
	var best: Node3D = null
	var best_score := 45.0
	for f in foes:
		var fp := _flat(f.global_position)
		var t := _t_of(fp, a)
		if fp.distance_to(ball_flat) < 3.0 or t > 42.0:
			continue
		var mine := my_pos.distance_to(fp)
		var taken := false
		for m in mates:
			if m.is_bot and _flat(m.global_position).distance_to(fp) < mine - 1.0:
				taken = true
		var score := t + mine * 0.8
		if not taken and score < best_score:
			best = f
			best_score = score
	return best


# seconds until this player can meet the ball
func _reach_time(ball, player: Node3D) -> float:
	var pos := _flat(player.global_position)
	var run := BOT_REACH_SPEED if player.is_bot else 9.0
	var spot := _intercept(ball, pos, run)
	return pos.distance_to(spot) / run + maxf(_flat(ball.global_position).distance_to(spot) - 1.0, 0.0) * 0.02


# the first place on the ball's path that I can get to in time
func _intercept(ball, my_pos: Vector3, run_speed := 0.0) -> Vector3:
	if run_speed <= 0.0:
		run_speed = 9.5 if me.stamina > 30.0 else BOT_REACH_SPEED
	var p: Vector3 = ball.global_position
	var v: Vector3 = ball.linear_velocity
	var t := 0.0
	while t < 2.5:
		# a moment to turn and get going before the legs are at full speed
		if p.y < 1.4 and my_pos.distance_to(_flat(p)) <= run_speed * maxf(t - 0.12, 0.0) + 1.0:
			break
		t += 0.1
		var flat := _flat(v)
		if p.y <= 0.4:
			flat = flat.move_toward(Vector3.ZERO, (1.9 + 0.27 * flat.length()) * 0.1)
		v = Vector3(flat.x, v.y - BALL_GRAVITY * 0.1, flat.z)
		p += v * 0.1
		if p.y < 0.32:
			p.y = 0.32
			v.y = ball.bounce_speed(-v.y)
	return _clamp_ball(_flat(p))


func _requested_receiver() -> String:
	var request: Array = _pass_requests.get(team, [])
	if request.size() != 2:
		return ""
	if Time.get_ticks_msec() >= int(request[1]):
		_pass_requests.erase(team)
		return ""
	return str(request[0])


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


func _kick(ball, flat_dir: Vector3, up: float, power: float, exact := false) -> void:
	flat_dir.y = 0.0
	flat_dir = flat_dir.normalized()
	var dir := (flat_dir + Vector3.UP * up).normalized()
	ball.bot_kick(me, dir, power, 0.0, exact)
	me.rotation.y = atan2(-flat_dir.x, -flat_dir.z)
	_kick_cd = 0.7
	_recover = 0.9
	_hold = 0.0


# The best team mate to pass to, judged where he WILL be when the ball arrives.
func _best_pass(ball, my_pos: Vector3, a: float, mates: Array, foes: Array, pressured: bool) -> Node:
	var my_t := _t_of(my_pos, a)
	var goal := Vector3(0.0, 0.0, a * HALF_L)
	var from := _flat(ball.global_position)
	var now := Time.get_ticks_msec()
	var lp: Array = _last_pass.get(team, [])
	var best: Node = null
	var best_score := -999.0
	for m in mates:
		var mp: Vector3 = _pass_plan(ball, from, m, false)["target"]
		var d := from.distance_to(mp)
		if d < 5.0 or d > 32.0:
			continue
		var gain := _t_of(mp, a) - my_t
		var open := _nearest_dist(foes, mp)
		if not pressured and (gain < -3.0 or open < 2.5):
			continue   # no back passes or passes to a marked player unless I'm in trouble
		var score := gain * 0.5 + minf(open, 9.0) * 1.3 - d * 0.12
		score += clampf(_pass_margin(ball, from, mp, foes), -5.0, 3.0)
		var mate_goal := mp.distance_to(goal)
		if mate_goal < SHOOT_RANGE:
			score += 5.0 + (SHOOT_RANGE - mate_goal) * 0.2
		if gain < 0.0:
			score -= 6.0
		if not m.is_bot:
			score += 2.5   # play with the human
		# someone already running forward into space is worth feeding
		score += clampf(ball._aim_vel.get(m.name, Vector3.ZERO).z * a, 0.0, 12.0) * clampf(open / 8.0, 0.0, 1.0) * 0.35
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
	# try five points across the goal and take the one with the most room around its path
	var from := _flat(me.global_position)
	var best_x := 0.0
	var best_room := -1.0
	for x in [-2.9, -1.5, 0.0, 1.5, 2.9]:
		var seg := Vector3(x, 0.0, a * HALF_L) - from
		var room := 6.0 + absf(x) * 0.25   # corners are a little better
		for f in foes:
			var fp := _flat(f.global_position)
			var k := clampf((fp - from).dot(seg) / maxf(seg.length_squared(), 0.01), 0.0, 1.0)
			if k > 0.08:
				room = minf(room, fp.distance_to(from + seg * k) + absf(x) * 0.25)
		if room > best_room:
			best_room = room
			best_x = x
	return Vector3(best_x + randf_range(-0.3, 0.3), 0.0, a * (HALF_L + 0.6))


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
	var previous := move_dir
	# once standing, only set off again when the spot has really moved (no shuffling)
	if _arrive and _standing and dist < 1.1:
		move_dir = Vector3.ZERO
	elif dist < 0.35:
		move_dir = Vector3.ZERO
		_standing = true
	else:
		_standing = false
		move_dir = to / dist
		if _arrive:
			move_dir *= clampf(dist / 2.5, 0.25, 1.0)
		# run around a player in the way instead of into him
		var right := move_dir.normalized().cross(Vector3.UP)
		for p in me.get_parent().get_children():
			if p == me or p.is_queued_for_deletion() or (not _separate_foes and p.team_name() != team):
				continue
			var ahead := _flat(p.global_position) - my_pos
			var gap := ahead.length()
			if gap > 0.05 and gap < minf(3.5, dist) and ahead.dot(to) / (gap * dist) > 0.75:
				var s := -signf(right.dot(ahead))
				move_dir += right * (s if s != 0.0 else 1.0) * (1.0 - gap / 3.5) * 0.9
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
	move_dir = previous.lerp(move_dir.limit_length(1.0), 1.0 - exp(-14.0 * delta))   # no twitching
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
	return Vector3(clampf(v.x, -21.1, 21.1), 0.0, clampf(v.z, -HALF_L + 0.1, HALF_L - 0.1))


func _nearest_dist(list: Array, from: Vector3) -> float:
	var best := 999.0
	for p in list:
		if is_instance_valid(p):
			best = minf(best, _flat(p.global_position).distance_to(from))
	return best
