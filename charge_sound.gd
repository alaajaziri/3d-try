extends Node
# Sound for the shot power bar: starts when you hold kick, stops when you let go.
# Only the local player has this node, so only you hear it.
# Laser charge (Freesound community, via Pixabay), fitted by _patch/make_laser_charge.py.

const SOUND := "res://sounds/charge_laser.wav"
const VOLUME_DB := -22.0     # lower = quieter

var player: CharacterBody3D
var _audio := AudioStreamPlayer.new()
var _was_charging := false


func _ready() -> void:
	_audio.stream = load(SOUND)
	_audio.volume_db = VOLUME_DB
	add_child(_audio)


func _process(_delta: float) -> void:
	if player.charging and not _was_charging:
		_audio.volume_db = VOLUME_DB
		_audio.play()
	if not player.charging or player.charge >= 1.0:
		_audio.stop()      # released, or the bar is full
	else:
		# quick fade over the last 10% so it does not click
		_audio.volume_db = VOLUME_DB + linear_to_db(clampf((1.0 - player.charge) / 0.1, 0.01, 1.0))
	_was_charging = player.charging
