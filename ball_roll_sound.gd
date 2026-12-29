extends AudioStreamPlayer3D
# Rustle of the ball rolling on grass.
# Play a crossfaded, seamless loop while the ball is moving on the grass.
# Added as a child of the ball; louder and higher the faster it rolls.

const ROLL_DB := -17.0        # volume at full speed
const MIN_SPEED := 0.5       # slower than this is silent (m/s)
const FULL_SPEED := 14.0     # speed that gives full volume
const GROUND_Y := 0.45       # ball centre below this counts as on the grass
const FADE_IN_RATE := 2.5    # full fade-in takes about 0.4 seconds
const FADE_OUT_RATE := 1.5   # full fade-out takes about 0.7 seconds

var _last_pos := Vector3.ZERO
var _speed := 0.0
var _level := 0.0


func _ready() -> void:
	var wav: AudioStreamWAV = load("res://sounds/ball_roll_loop.wav").duplicate()
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_end = int(wav.get_length() * wav.mix_rate)
	stream = wav
	unit_size = 12.0
	_last_pos = get_parent().global_position


# speed is measured from movement, so it works for the host and for joined players
func _physics_process(delta: float) -> void:
	var pos: Vector3 = get_parent().global_position
	var moved := Vector2(pos.x - _last_pos.x, pos.z - _last_pos.z).length()
	_last_pos = pos
	if moved > 2.0:   # the ball was reset, not rolled
		moved = 0.0
		_speed = 0.0
	_speed = lerpf(_speed, moved / delta, 1.0 - exp(-12.0 * delta))
	var target := 0.0
	if pos.y < GROUND_Y:
		target = clampf(inverse_lerp(MIN_SPEED, FULL_SPEED, _speed), 0.0, 1.0)
	_level = move_toward(_level, target, delta * (FADE_IN_RATE if target > _level else FADE_OUT_RATE))
	if _level <= 0.001:
		stop()
		return
	volume_db = ROLL_DB + linear_to_db(sqrt(_level))
	pitch_scale = lerpf(0.8, 1.2, _level)
	if not playing:
		play()
