extends Node
# Sounds are generated in code, except the grass footstep and ball bounce (mp3). M = mute.

const RATE := 22050
var streams := {}
var steps := {}
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	rng.seed = 7
	streams["kick"] = _make(0.22, func(t): return sin(TAU * (65.0 * t + 4.0 * (1.0 - exp(-t * 30.0)))) * exp(-t * 18.0) + rng.randf_range(-0.5, 0.5) * exp(-t * 90.0))
	streams["bounce"] = preload("res://zapsplat_sport_football_soccer_ball_single_hard_bounce_short_grass_006_101821.mp3")
	# footsteps: a random version each step (never the same twice in a row), with small pitch and volume changes
	var step := AudioStreamRandomizer.new()
	for i in range(1, 5):
		step.add_stream(-1, load("res://sounds/step%d.mp3" % i))
	step.random_pitch = 1.1
	step.random_volume_offset_db = 2.5
	streams["step"] = step
	streams["slide"] = _make(0.3, func(t): return sin(TAU * (110.0 * t - 100.0 * t * t)) * minf(t * 80.0, 1.0) * exp(-t * 12.0) * 0.4)
	streams["whistle"] = _make(0.8, func(t): return sin(TAU * 2350.0 * t + 2.5 * sin(TAU * 28.0 * t)) * 0.3 * minf(t * 40.0, 1.0) * minf((0.8 - t) * 12.0, 1.0))
	# hard shot: deep thump + sharp crack
	streams["shot"] = _make(0.4, func(t): return sin(TAU * (48.0 * t + 6.0 * (1.0 - exp(-t * 25.0)))) * exp(-t * 11.0) + sin(TAU * 190.0 * t) * exp(-t * 40.0) * 0.5 + rng.randf_range(-1.0, 1.0) * exp(-t * 70.0) * 0.7)
	# ball hits a goal post: short, bright metal "ping"
	streams["post"] = _make(0.9, func(t): return (sin(TAU * 820.0 * t) + 0.7 * sin(TAU * 1330.0 * t) + 0.5 * sin(TAU * 2260.0 * t) + 0.3 * sin(TAU * 3180.0 * t)) * exp(-t * 7.0) * 0.26 + rng.randf_range(-1.0, 1.0) * exp(-t * 120.0) * 0.4)
	# ball hits the crossbar: lower, longer "tang"
	streams["bar"] = _make(1.1, func(t): return (sin(TAU * 560.0 * t) + 0.8 * sin(TAU * 905.0 * t) + 0.5 * sin(TAU * 1710.0 * t) + 0.35 * sin(TAU * 2480.0 * t)) * exp(-t * 5.5) * 0.26 + rng.randf_range(-1.0, 1.0) * exp(-t * 110.0) * 0.45)
	streams["goal"] = _make(2.6, func(t): return rng.randf_range(-1.0, 1.0) * 0.35 * minf(t * 6.0, 1.0) * exp(-t * 1.2) + (sin(TAU * 523.0 * t) + sin(TAU * 659.0 * t) + sin(TAU * 784.0 * t)) * 0.12 * exp(-t * 2.0))

	# pitched-down, darker version of the "correct answer" chime (tunetank.com)
	streams["goal_deep"] = preload("res://sounds/goal_deep.wav")

	# real recordings (Mixkit) replace the generated sounds; delete a file to get the old one back
	for n in ["kick", "shot", "post", "bar", "whistle", "goal"]:
		var path := "res://sounds/%s.mp3" % n
		if ResourceLoader.exists(path):
			streams[n] = load(path)

func _make(length: float, f: Callable) -> AudioStreamWAV:
	var n := int(length * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		data.encode_s16(i * 2, int(clampf(f.call(float(i) / RATE), -1.0, 1.0) * 32767.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.data = data
	return s


func play(sound: String, volume_db := -8.0) -> void:
	# a goal also gets the deep, dark chime on top of the cheer
	if sound == "goal":
		play("goal_deep", -11.0)
	var p := AudioStreamPlayer.new()
	p.stream = streams[sound]
	p.volume_db = volume_db
	p.finished.connect(p.queue_free)
	add_child(p)
	p.play()


func play_at(sound: String, pos: Vector3, strength: float) -> void:
	var p := AudioStreamPlayer3D.new()
	p.stream = streams[sound]
	p.unit_size = 12.0
	p.volume_db = linear_to_db(strength) + (3.0 if sound == "bounce" else 0.0)
	p.pitch_scale = rng.randf_range(0.9, 1.1)
	# shots: louder with more power. max_db must change too, because close to the camera
	# Godot caps the volume at max_db and every shot would sound the same
	if sound == "kick" or sound == "shot":
		var power := clampf(inverse_lerp(17.0 / 26.0, 31.0 / 26.0, strength), 0.0, 1.0)
		p.max_db = lerpf(-6.0, 5.0, power)   # full power = 5 dB (was 3)
		p.volume_db = p.max_db - 3.0
	p.finished.connect(p.queue_free)
	add_child(p)
	p.global_position = pos
	p.play()


func _process(_delta: float) -> void:
	var players := get_node_or_null("../Players")
	if players == null:
		return
	var alive := {}
	for player in players.get_children():
		var pos: Vector3 = player.global_position
		var s: Array = steps.get(player.name, [pos, 0.0])
		var moved: float = Vector2(pos.x - s[0].x, pos.z - s[0].z).length()
		if moved < 2.0 and pos.y < 0.3:
			s[1] += moved
		if s[1] > 3.8:
			s[1] = 0.0
			if player.is_multiplayer_authority() and not player.is_bot:
				play("step", linear_to_db(0.05))  # only your own steps are heard
		s[0] = pos
		alive[player.name] = s
	steps = alive


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_M:
		AudioServer.set_bus_mute(0, not AudioServer.is_bus_mute(0))


func _exit_tree() -> void:
	AudioServer.set_bus_mute(0, false)
