extends Node
# Sunset -> night. AUTO follows the match clock; N switches AUTO / SUNSET / NIGHT.

const NAMES := ["AUTO", "SUNSET", "NIGHT"]

var env: Environment
var sun: DirectionalLight3D
var sky_mat: ShaderMaterial
var mode := 0
var night := 0.0
var applied := -1.0


func _unhandled_key_input(event: InputEvent) -> void:
	if event.pressed and not event.echo and event.keycode == KEY_N:
		mode = (mode + 1) % 3
		var main := get_tree().current_scene
		if main.goal_banner != null:
			main._play_announcement("SKY: " + NAMES[mode])


func _process(delta: float) -> void:
	var main := get_tree().current_scene
	var target := 1.0 if mode == 2 else 0.0
	if mode == 0 and (main.match_active or main.match_over):
		# sunset at kick off, full night for the last part of the match
		var played: float = 1.0 - main.time_remaining / maxf(main.match_minutes * 60.0, 1.0)
		target = smoothstep(0.15, 0.85, played)
	night = move_toward(night, target, delta * 0.25)
	# the sky is only rebuilt when the value moved enough to be seen
	if absf(night - applied) > 0.005 or (night == target and night != applied) or applied < 0.0:
		_apply(main)


func _apply(main: Node) -> void:
	applied = night
	sky_mat.set_shader_parameter("night", night)
	sun.rotation_degrees = Vector3(-24, 70, 0).lerp(Vector3(-48, -40, 0), night)
	sun.light_color = Color(1.0, 0.72, 0.48).lerp(Color(0.60, 0.72, 1.0), night)
	sun.light_energy = lerpf(1.35, 0.65, night)
	env.ambient_light_color = Color(0.30, 0.38, 0.62)
	env.ambient_light_sky_contribution = lerpf(1.0, 0.25, night)
	env.ambient_light_energy = lerpf(0.75, 0.95, night)
	env.fog_light_color = Color(0.95, 0.55, 0.42).lerp(Color(0.07, 0.10, 0.22), night)
	for mat in main.cloud_mats:
		if not mat.has_meta("base"):
			mat.set_meta("base", [mat.albedo_color, mat.emission])
		var base: Array = mat.get_meta("base")
		mat.albedo_color = base[0].lerp(base[0] * Color(0.30, 0.38, 0.65), night)
		mat.emission = base[1].lerp(Color(0.10, 0.14, 0.30), night)
