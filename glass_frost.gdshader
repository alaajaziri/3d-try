shader_type canvas_item;
// Frosted glass panel: blurs whatever is behind it, tints it, adds a bright rim and a soft shadow.
// The rect this is drawn on is `pad` pixels bigger than the panel on every side (room for the shadow).

uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform vec2 rect_size = vec2(200.0);
uniform float pad = 40.0;
uniform float radius = 28.0;
uniform float blur_lod = 3.0;
uniform vec4 tint = vec4(1.0, 1.0, 1.0, 0.4);
uniform vec4 tint_bottom = vec4(0.93, 0.9, 1.0, 0.3);
uniform vec4 border_color = vec4(1.0, 1.0, 1.0, 0.9);
uniform float border_width = 1.6;
uniform vec4 shadow_color = vec4(0.45, 0.35, 0.7, 0.28);
uniform float shadow_dy = 10.0;

float sd_box(vec2 p, vec2 half_size, float r) {
	vec2 q = abs(p) - half_size + vec2(r);
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 p = (UV - 0.5) * rect_size;
	vec2 hs = rect_size * 0.5 - vec2(pad);
	float rr = min(16.0, min(hs.x, hs.y));
	float face = 1.0 - smoothstep(-0.75, 0.75, sd_box(p, hs, rr));
	float lip = 1.0 - smoothstep(-0.75, 0.75, sd_box(p - vec2(0.0, 9.0), hs, rr));
	float ds = sd_box(p - vec2(0.0, 18.0), hs, rr);
	float shade = exp(-max(ds, 0.0) / (pad * 0.25)) * 0.22;
	vec3 base = mix(vec3(1.0, 0.94, 0.86), tint.rgb, tint.r + tint.g + tint.b > 2.95 ? 0.0 : 0.55);
	float vy = clamp((p.y + hs.y) / max(2.0 * hs.y, 1.0), 0.0, 1.0);
	base = mix(base, base * vec3(1.0, 0.92, 0.86), vy);
	float rim = smoothstep(-4.0, -3.0, sd_box(p, hs, rr)) * face;
	base = mix(base, vec3(1.0, 0.98, 0.93), rim);
	vec3 col = mix(vec3(0.42, 0.22, 0.34), vec3(0.70, 0.40, 0.50), lip);
	col = mix(col, base, face);
	COLOR = vec4(col, max(max(face, lip), shade));
}
