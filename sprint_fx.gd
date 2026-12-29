extends CanvasLayer
# Speed lines and a small camera vibration while you sprint.
# The shake itself is applied in fx.gd, which already moves the camera.

const SHAKE := 0.012         # vibration strength, 0 turns it off
const LINES := 56             # speed line particles alive at once
const BLUR := 0.09           # motion blur at the screen edges, 0 turns it off
const BLUR_SHADER := """
shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform float strength = 0.0;

void fragment() {
	vec2 dir = SCREEN_UV - vec2(0.5);
	// sharp in the middle, smeared towards the edges
	float k = strength * smoothstep(0.15, 0.65, length(dir));
	vec3 sum = vec3(0.0);
	for (int i = 0; i < 12; i++) {
		sum += texture(screen, SCREEN_UV - dir * k * (float(i) / 11.0)).rgb;
	}
	COLOR = vec4(sum / 12.0, 1.0);
}
"""

const WIND_DB := -29.0        # wind volume, lower = quieter
const WIND_FADE_IN := 0.8     # seconds to reach full wind
const WIND_FADE_OUT := 1.0    # seconds to die away

var player: CharacterBody3D
var _wind := AudioStreamPlayer.new()
var _lines := CPUParticles3D.new()
var _blur := ColorRect.new()
var _move_dir := Vector3.FORWARD   # where I am running, seen from my camera
var _amount := 0.0           # 0 = not sprinting, 1 = full effect
var _wind_level := 0.0       # 0 = silent, 1 = full wind


func _ready() -> void:
	layer = -1   # over the 3D view, under all the UI so the HUD stays sharp
	var shader := Shader.new()
	shader.code = BLUR_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = shader
	_blur.material = mat
	_blur.set_anchors_preset(Control.PRESET_FULL_RECT)
	_blur.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_blur.visible = false
	add_child(_blur)
	_build_lines()
	var wind: AudioStreamWAV = load("res://sounds/wind_run.wav").duplicate()
	wind.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wind.loop_end = int(wind.get_length() * wind.mix_rate)
	_wind.stream = wind
	add_child(_wind)


func _process(delta: float) -> void:
	var flat_speed := Vector2(player.velocity.x, player.velocity.z).length()
	var sprinting: bool = Input.is_action_pressed("sprint") and flat_speed > 9.0 \
		and player.slide_left <= 0.0 and not player._settings_open and player._match_is_active()
	_amount = move_toward(_amount, 1.0 if sprinting else 0.0, delta * (5.0 if sprinting else 7.0))
	# vibrate only with feet on the ground
	player.camera.set_meta("sprint_shake", SHAKE * _amount if player.is_on_floor() else 0.0)
	_blur.visible = _amount > 0.01 and BLUR > 0.0
	_blur.material.set_shader_parameter("strength", BLUR * _amount)
	_aim_lines(delta)
	_lines.emitting = _amount > 0.3
	_play_wind(delta, sprinting)


# fades in and out on its own, slower than the visual effect; only you hear it
func _play_wind(delta: float, sprinting: bool) -> void:
	var fade_time := WIND_FADE_IN if sprinting else WIND_FADE_OUT
	_wind_level = move_toward(_wind_level, 1.0 if sprinting else 0.0, delta / fade_time)
	if _wind_level <= 0.0:
		_wind.stop()
		return
	# squared, so the start and the tail of the fade are gentle
	_wind.volume_db = WIND_DB + linear_to_db(_wind_level * _wind_level)
	if not _wind.playing:
		_wind.play()


# the streaks come from where I am running to and rush past me
func _aim_lines(delta: float) -> void:
	var run := Vector3(player.velocity.x, 0.0, player.velocity.z)
	if run.length() < 1.0:
		return
	var target: Vector3 = (player.camera.global_transform.basis.inverse() * run).normalized()
	var next := _move_dir.lerp(target, 1.0 - exp(-12.0 * delta))
	_move_dir = next.normalized() if next.length() > 0.1 else target
	var up := Vector3.RIGHT if absf(_move_dir.y) > 0.95 else Vector3.UP
	_lines.transform = Transform3D(Basis.looking_at(_move_dir, up), _move_dir * 7.0)


# Particles fixed to MY camera. This node only exists for the local player, so nobody else sees them.
func _build_lines() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.no_depth_test = true
	var streak := BoxMesh.new()
	streak.size = Vector3(0.014, 0.014, 0.9)   # long and thin, pointing the way it flies
	streak.material = mat
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.3, 1.0])
	fade.colors = PackedColorArray([Color(1.0, 0.94, 0.86, 0.0), Color(1.0, 0.94, 0.86, 0.45), Color(1.0, 0.94, 0.86, 0.0)])
	_lines.mesh = streak
	_lines.color_ramp = fade
	_lines.amount = LINES
	_lines.lifetime = 0.22
	_lines.randomness = 1.0
	_lines.local_coords = true
	_lines.emitting = false
	# a ring around the view, so the middle of the screen stays clear
	_lines.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	_lines.emission_ring_axis = Vector3(0.0, 0.0, 1.0)
	_lines.emission_ring_radius = 6.5
	_lines.emission_ring_inner_radius = 3.4
	_lines.emission_ring_height = 1.5
	_lines.direction = Vector3(0.0, 0.0, 1.0)   # rushing towards the camera
	_lines.spread = 0.0
	_lines.gravity = Vector3.ZERO
	_lines.initial_velocity_min = 20.0
	_lines.initial_velocity_max = 28.0
	_lines.position = Vector3(0.0, 0.0, -7.0)   # straight ahead until _aim_lines turns it
	_lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	player.camera.add_child(_lines)
