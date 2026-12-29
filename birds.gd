extends Node3D
# Now and then a small flock crosses the sky. Model made in Blender (bird_blender/make_bird.py).
# Decoration only: no collision, not synced between players.

const BIRD := preload("res://models/bird.glb")
const SIZE := 1.9
const MAX_BIRDS := 4
const MIN_BIRDS := 2
const FIRST_WAIT := 5.0               # seconds before the first flock
const WAIT := Vector2(30.0, 70.0)     # empty sky between two flocks (min, max seconds)
const RANGE := 130.0                  # a flock starts and ends this far from the middle
const SPEED := 9.0

var _birds: Array = []   # [node, left wing, right wing, phase, size]
var _rng := RandomNumberGenerator.new()
var _time := 0.0
var _wait := FIRST_WAIT
var _travel := 0.0
var _count := 0          # birds in the flock now crossing, 0 = none
var _start := Vector3.ZERO
var _dir := Vector3.FORWARD


func _ready() -> void:
	_rng.randomize()
	for i in MAX_BIRDS:
		var bird: Node3D = BIRD.instantiate()
		add_child(bird)
		for mesh in bird.find_children("*", "MeshInstance3D", true, false):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bird.visible = false
		_birds.append([bird, bird.find_child("WingL", true, false), bird.find_child("WingR", true, false),
				_rng.randf() * TAU, SIZE])


func _launch() -> void:
	_count = _rng.randi_range(MIN_BIRDS, MAX_BIRDS)
	_travel = 0.0
	var heading := _rng.randf() * TAU
	_dir = Vector3(cos(heading), 0.0, sin(heading))
	# pass to one side of the middle, above the stands and below the clouds
	var aside := _dir.cross(Vector3.UP) * _rng.randf_range(-30.0, 30.0)
	_start = -_dir * RANGE + aside + Vector3.UP * _rng.randf_range(15.0, 22.0)
	for bird in _birds:
		bird[4] = SIZE * _rng.randf_range(0.85, 1.15)


func _process(delta: float) -> void:
	_time += delta
	if _count == 0:
		_wait -= delta
		if _wait <= 0.0:
			_launch()
		return
	_travel += SPEED * delta
	var right := _dir.cross(Vector3.UP)
	var done := true
	for slot in MAX_BIRDS:
		var item: Array = _birds[slot]
		var bird: Node3D = item[0]
		# V formation: the leader in front, the others alternately left and right behind it
		var rank := ceili(slot / 2.0)
		var side := 0.0 if slot == 0 else (1.0 if slot % 2 == 1 else -1.0)
		var along := _travel - rank * 3.6
		var flying := slot < _count and along >= 0.0 and along <= RANGE * 2.0
		bird.visible = flying
		if slot < _count and along <= RANGE * 2.0:
			done = false
		if not flying:
			continue
		var phase: float = item[3]
		var pos := _start + _dir * along + right * side * rank * 2.6
		pos.y += sin(_time * 0.6 + phase) * 0.6
		# grow in and shrink out far away, so they never pop
		var grow := clampf(minf(along, RANGE * 2.0 - along) / 30.0, 0.001, 1.0)
		bird.transform = Transform3D(Basis.looking_at(_dir, Vector3.UP).scaled(Vector3.ONE * item[4] * grow), pos)
		# flap for a while, then glide
		var effort := smoothstep(-0.4, 0.2, sin(_time * 0.7 + phase * 2.0))
		var flap := lerpf(0.16, sin(_time * 9.0 + phase) * 0.65, effort)
		item[1].rotation.z = -flap
		item[2].rotation.z = flap
	if done:
		_count = 0
		_wait = _rng.randf_range(WAIT.x, WAIT.y)
