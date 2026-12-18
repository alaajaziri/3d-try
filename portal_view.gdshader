shader_type spatial;
render_mode unshaded;
// Portal surface: shows what a second camera (rendered into a SubViewport) sees.
// The portal starts closed and reveals the live second-camera view when opened.

uniform sampler2D view_tex : source_color, filter_linear;
uniform float openness : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec3 closed_color = vec3(0.015, 0.025, 0.06);
	ALBEDO = mix(closed_color, texture(view_tex, UV).rgb, openness);
}
