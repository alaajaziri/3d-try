shader_type spatial;
render_mode unshaded;
// Portal surface: shows what a second camera (rendered into a SubViewport) sees.
// The quad is drawn in screen space, so the view lines up perfectly with the real world around it.

uniform sampler2D view_tex : source_color, filter_linear;
uniform float brightness : hint_range(0.0, 2.0) = 1.0;

void fragment() {
	ALBEDO = texture(view_tex, SCREEN_UV).rgb * brightness;
}
