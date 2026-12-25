extends Node
# Procedural animation for the cartoon skeleton (the model has bones but no animation clips).
# Angles are in degrees, in MODEL space (model faces +Z, its left is +X):
#   x: negative swings a limb forward, positive backward / leans the torso forward
#   z: positive raises the left arm sideways, negative the right one
# Motion is measured from the player's position, so remote players and bots animate too.

const KICK_TIME := 0.45
const FEET := ["Joint_LeftToeBase", "Joint_RightToeBase", "Joint_LeftFoot", "Joint_RightFoot"]

var body: Node3D               # the player; null in the render test
var model: Node3D
var skel: Skeleton3D
var _to_model: Transform3D     # skeleton space -> model space
var _bones := {}
var _foot_rest := 0.0

var phase := 0.0
var time := 0.0
var run := 0.0
var sprint := 0.0
var air := 0.0
var rise := 0.0
var strafe := 0.0
var slide_left := 0.0
var slide_total := 0.65
var slide_blend := 0.0
var kick_t := -1.0
var kick_power := 1.0
var kick_loft := false
var _last_pos := Vector3.ZERO
var _vel := Vector3.ZERO


func setup(player_model: Node3D, player: Node3D) -> void:
	model = player_model
	body = player
	skel = model.find_children("*", "Skeleton3D", true, false)[0]
	var t := Transform3D.IDENTITY
	var n: Node = skel
	while n != model:
		t = (n as Node3D).transform * t
		n = n.get_parent()
	_to_model = t
	for i in skel.get_bone_count():
		var p := skel.get_bone_parent(i)
		var parent_basis := skel.get_bone_global_rest(p).basis if p >= 0 else Basis.IDENTITY
		_bones[skel.get_bone_name(i)] = {
			"i": i,
			"rest": skel.get_bone_rest(i).basis.get_rotation_quaternion(),
			"pos": skel.get_bone_rest(i).origin,
			"to_parent": (_to_model.basis * parent_basis).orthonormalized().inverse(),
		}
	_foot_rest = _lowest_foot()
	if body != null:
		_last_pos = body.global_position


func kick(power: float, lofted: bool) -> void:
	kick_t = 0.0
	kick_power = clampf(power, 0.35, 1.0)
	kick_loft = lofted


func slide(duration: float) -> void:
	slide_total = duration
	slide_left = duration


func _process(delta: float) -> void:
	if body == null or delta <= 0.0 or not body.is_inside_tree():
		return
	var moved := body.global_position - _last_pos
	_last_pos = body.global_position
	if moved.length() > 3.0:      # teleport (kickoff, ready room), not running
		moved = Vector3.ZERO
		_vel = Vector3.ZERO
	_vel = _vel.lerp(moved / delta, 1.0 - exp(-14.0 * delta))
	var local := body.global_transform.basis.inverse() * _vel
	var speed := Vector2(local.x, local.z).length()
	time += delta
	var k := 1.0 - exp(-10.0 * delta)
	run = lerpf(run, clampf((speed - 0.4) / 4.0, 0.0, 1.0), k)
	sprint = lerpf(sprint, clampf((speed - 8.5) / 4.0, 0.0, 1.0), k)
	var grounded := _grounded()
	air = lerpf(air, 0.0 if grounded else 1.0, 1.0 - exp(-14.0 * delta))
	rise = lerpf(rise, clampf(_vel.y / 7.0, -1.0, 1.0), k)
	# player forward is -Z. Turn the hips toward where we run; when backpedalling play the cycle in reverse.
	var way := 1.0
	var turn := 0.0
	if speed > 0.5:
		turn = atan2(-local.x, -local.z)
		if absf(turn) > deg_to_rad(100.0):
			turn = wrapf(turn + PI, -PI, PI)
			way = -1.0
	strafe = lerpf(strafe, clampf(rad_to_deg(turn), -55.0, 55.0), k)
	phase = fposmod(phase + way * delta * TAU * (1.3 + minf(speed, 16.0) * 0.12), TAU)
	slide_left = maxf(slide_left - delta, 0.0)
	slide_blend = move_toward(slide_blend, 1.0 if slide_left > 0.12 else 0.0, delta * 8.0)
	if kick_t >= 0.0:
		kick_t += delta / KICK_TIME
		if kick_t >= 1.0:
			kick_t = -1.0
	pose()


func _grounded() -> bool:
	var from := body.global_position + Vector3.UP * 0.3
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 0.55, 1)
	q.exclude = [(body as CollisionObject3D).get_rid()]
	return not body.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func pose() -> void:
	var p := _idle_pose()
	_mix(p, _run_pose(), run)
	_mix(p, _air_pose(), air)
	_mix(p, _slide_pose(), slide_blend)
	if kick_t >= 0.0:
		var w := smoothstep(0.0, 0.08, kick_t) * (1.0 - smoothstep(0.6, 1.0, kick_t))
		_mix(p, _kick_pose(), w * (1.0 - slide_blend))
	for bone in _bones:
		var b: Dictionary = _bones[bone]
		var e: Vector3 = p.get(bone, Vector3.ZERO) * (PI / 180.0)
		var to_parent: Basis = b["to_parent"]
		var q := Quaternion(to_parent * Vector3.UP, e.y) * Quaternion(to_parent * Vector3.BACK, e.z) * Quaternion(to_parent * Vector3.RIGHT, e.x)
		skel.set_bone_pose_rotation(b["i"], q.normalized() * b["rest"])
	# keep the lowest foot on the ground, plus a little bounce while running
	var hips: Dictionary = _bones["Joint_Hips"]
	skel.set_bone_pose_position(hips["i"], hips["pos"])
	var lift := (_foot_rest - _lowest_foot()) * (1.0 - air)
	lift += absf(sin(phase)) * lerpf(0.035, 0.07, sprint) * run * (1.0 - air) * (1.0 - slide_blend)
	lift += sin(time * 2.4) * 0.006 * (1.0 - run)
	var up := _to_model.affine_inverse().basis * Vector3(0.0, lift, 0.0)
	skel.set_bone_pose_position(hips["i"], hips["pos"] + up)


func _lowest_foot() -> float:
	var low := INF
	for n in FEET:
		low = minf(low, (_to_model * skel.get_bone_global_pose(_bones[n]["i"]).origin).y)
	return low


func _mix(into: Dictionary, other: Dictionary, w: float) -> void:
	if w <= 0.001:
		return
	for bone in other:
		into[bone] = (into.get(bone, Vector3.ZERO) as Vector3).lerp(other[bone], w)


func _idle_pose() -> Dictionary:
	var s := sin(time * 2.4)
	var slow := sin(time * 0.9)
	return {
		"Joint_Spine": Vector3(3.0 + s * 1.5, 0, 0),
		"Joint_Neck": Vector3(-s * 1.5, 0, 0),
		"Joint_Head": Vector3(0, slow * 14.0, slow * 3.0),
		"Joint_LeftArm": Vector3(-2.0, 0, 13.0 + s * 2.5),
		"Joint_RightArm": Vector3(-2.0, 0, -13.0 - s * 2.5),
		"Joint_LeftForeArm": Vector3(-14.0, 0, 0),
		"Joint_RightForeArm": Vector3(-14.0, 0, 0),
		"Joint_LeftUpLeg": Vector3(-4.0, 0, 3.0),
		"Joint_RightUpLeg": Vector3(-4.0, 0, -3.0),
		"Joint_LeftLeg": Vector3(8.0, 0, 0),
		"Joint_RightLeg": Vector3(8.0, 0, 0),
		"Joint_LeftFoot": Vector3(-4.0, 0, 0),
		"Joint_RightFoot": Vector3(-4.0, 0, 0),
	}


func _run_pose() -> Dictionary:
	var s := sin(phase)
	var c := cos(phase)
	var leg := lerpf(46.0, 62.0, sprint)
	var arm := lerpf(48.0, 70.0, sprint)
	var lean := lerpf(12.0, 22.0, sprint)
	return {
		"Joint_Hips": Vector3(0, strafe + s * 7.0, 0),
		"Joint_Spine": Vector3(lean, -strafe * 0.5 - s * 9.0, 0),
		"Joint_Spine1": Vector3(0, -strafe * 0.5 - s * 7.0, 0),
		"Joint_Neck": Vector3(-lean * 0.5, s * 4.0, 0),
		"Joint_Head": Vector3(-lean * 0.3 + absf(c) * 3.0, s * 3.0, 0),
		"Joint_LeftUpLeg": Vector3(-s * leg - 8.0, 0, 0),
		"Joint_RightUpLeg": Vector3(s * leg - 8.0, 0, 0),
		# the knee folds while that leg swings forward
		"Joint_LeftLeg": Vector3(14.0 + maxf(c, 0.0) * lerpf(75.0, 105.0, sprint), 0, 0),
		"Joint_RightLeg": Vector3(14.0 + maxf(-c, 0.0) * lerpf(75.0, 105.0, sprint), 0, 0),
		"Joint_LeftFoot": Vector3(maxf(-s, 0.0) * 20.0 - 6.0, 0, 0),
		"Joint_RightFoot": Vector3(maxf(s, 0.0) * 20.0 - 6.0, 0, 0),
		"Joint_LeftArm": Vector3(s * arm, 0, 14.0),
		"Joint_RightArm": Vector3(-s * arm, 0, -14.0),
		"Joint_LeftForeArm": Vector3(-65.0 + s * 18.0, 0, 0),
		"Joint_RightForeArm": Vector3(-65.0 - s * 18.0, 0, 0),
	}


func _air_pose() -> Dictionary:
	var u := clampf(rise * 0.5 + 0.5, 0.0, 1.0)     # 1 going up, 0 falling
	return {
		"Joint_Hips": Vector3.ZERO,
		"Joint_Spine": Vector3(lerpf(12.0, 4.0, u), 0, 0),
		"Joint_Head": Vector3(lerpf(10.0, -10.0, u), 0, 0),
		"Joint_LeftUpLeg": Vector3(lerpf(-28.0, -80.0, u), 0, 10.0),
		"Joint_LeftLeg": Vector3(lerpf(30.0, 110.0, u), 0, 0),
		"Joint_RightUpLeg": Vector3(lerpf(-12.0, 25.0, u), 0, -10.0),
		"Joint_RightLeg": Vector3(lerpf(20.0, 55.0, u), 0, 0),
		"Joint_LeftArm": Vector3(-20.0, 0, lerpf(85.0, 148.0, u)),
		"Joint_RightArm": Vector3(-20.0, 0, -lerpf(85.0, 148.0, u)),
		"Joint_LeftForeArm": Vector3(-30.0, 0, 0),
		"Joint_RightForeArm": Vector3(-30.0, 0, 0),
	}


# feet-first slide tackle. soccer_player.gd already tips the whole body back by 65 degrees.
func _slide_pose() -> Dictionary:
	return {
		"Joint_Hips": Vector3.ZERO,
		"Joint_Spine": Vector3(14.0, 0, 0),
		"Joint_Spine1": Vector3(8.0, 0, 0),
		"Joint_Neck": Vector3(18.0, 0, 0),
		"Joint_Head": Vector3(16.0, 0, 0),
		"Joint_RightUpLeg": Vector3(-18.0, 0, -4.0),
		"Joint_RightLeg": Vector3(4.0, 0, 0),
		"Joint_RightFoot": Vector3(-15.0, 0, 0),
		"Joint_LeftUpLeg": Vector3(-55.0, 0, 16.0),
		"Joint_LeftLeg": Vector3(105.0, 0, 0),
		"Joint_LeftArm": Vector3(40.0, 0, 62.0),
		"Joint_RightArm": Vector3(25.0, 0, -80.0),
		"Joint_LeftForeArm": Vector3(-20.0, 0, 0),
		"Joint_RightForeArm": Vector3(-35.0, 0, 0),
	}


# right foot: short wind-up, whip through the ball, follow through
func _kick_pose() -> Dictionary:
	var hip: float
	var knee: float
	if kick_t < 0.2:
		var a := smoothstep(0.0, 0.2, kick_t)
		hip = lerpf(0.0, 55.0, a)
		knee = lerpf(10.0, 100.0, a)
	else:
		var a := smoothstep(0.2, 0.55, kick_t)
		hip = lerpf(55.0, -105.0 if kick_loft else -85.0, a)
		knee = lerpf(100.0, 6.0, smoothstep(0.2, 0.42, kick_t))
	var swing := smoothstep(0.15, 0.55, kick_t)
	var g := kick_power
	return {
		"Joint_Hips": Vector3(0, lerpf(-14.0, 18.0, swing) * g, 0),
		"Joint_Spine": Vector3(lerpf(14.0, -12.0 if kick_loft else 2.0, swing), lerpf(10.0, -16.0, swing) * g, 0),
		"Joint_Head": Vector3(12.0, 0, 0),
		"Joint_RightUpLeg": Vector3(hip * g, 0, -4.0),
		"Joint_RightLeg": Vector3(knee * g, 0, 0),
		"Joint_RightFoot": Vector3(18.0, 0, 0),
		"Joint_LeftUpLeg": Vector3(-10.0, 0, 4.0),
		"Joint_LeftLeg": Vector3(22.0, 0, 0),
		"Joint_LeftFoot": Vector3(-10.0, 0, 0),
		"Joint_LeftArm": Vector3(lerpf(20.0, -55.0, swing), 0, 55.0 * g),
		"Joint_RightArm": Vector3(lerpf(-40.0, 45.0, swing), 0, -45.0 * g),
		"Joint_LeftForeArm": Vector3(-30.0, 0, 0),
		"Joint_RightForeArm": Vector3(-30.0, 0, 0),
	}
