extends Node
# Day (the sunset look) or night. Picked on the team screen, switched in game with the button or N.

const GLASS := preload("res://glass_ui.gd")

static var is_night := false   # kept between matches

var env: Environment
var sun: DirectionalLight3D
var sky_mat: ShaderMaterial
var moon_mat: ShaderMaterial
var night := 0.0
var applied := -1.0
var layer: CanvasLayer
var button: Control


func _ready() -> void:
	night = 1.0 if is_night else 0.0
	layer = CanvasLayer.new()
	layer.layer = 21   # above the Esc settings screen, so it can be clicked there
	layer.visible = false
	add_child(layer)
	button = GLASS.PillButton.new("", "outline", 17)
	button.pressed.connect(toggle)
	layer.add_child(button)
	button.position = Vector2(24, 24)
	button.size = Vector2(230, 52)


func toggle() -> void:
	is_night = not is_night


func _unhandled_key_input(event: InputEvent) -> void:
	if event.pressed and not event.echo and event.keycode == KEY_N:
		toggle()


func _process(delta: float) -> void:
	var main := get_tree().current_scene
	# the team screen has its own two buttons, this one is for the match
	layer.visible = main.lobby != null and not main.lobby.layer.visible
	var label := "SKY: NIGHT  (N)" if is_night else "SKY: DAY  (N)"
	if button.text != label:
		button.text = label
	var target := 1.0 if is_night else 0.0
	night = move_toward(night, target, delta * 0.8)
	# the sky is only rebuilt when the value moved enough to be seen
	if absf(night - applied) > 0.01 or (night == target and night != applied) or applied < 0.0:
		_apply(main)


func _apply(main: Node) -> void:
	applied = night
	sky_mat.set_shader_parameter("night", night)
	moon_mat.set_shader_parameter("night", night)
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
