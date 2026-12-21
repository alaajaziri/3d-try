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
	float rr = min(radius, min(hs.x, hs.y));
	float d = sd_box(p, hs, rr);
	float shape = 1.0 - smoothstep(-0.75, 0.75, d);

	float ds = sd_box(p - vec2(0.0, shadow_dy), hs, rr);
	float sh = exp(-max(ds, 0.0) / (pad * 0.3)) * shadow_color.a * (1.0 - shape);

	vec2 px = SCREEN_PIXEL_SIZE * exp2(blur_lod) * 0.75;
	vec3 bg = textureLod(screen_tex, SCREEN_UV, blur_lod).rgb * 0.4;
	bg += textureLod(screen_tex, SCREEN_UV + vec2(px.x, px.y), blur_lod).rgb * 0.15;
	bg += textureLod(screen_tex, SCREEN_UV + vec2(-px.x, px.y), blur_lod).rgb * 0.15;
	bg += textureLod(screen_tex, SCREEN_UV + vec2(px.x, -px.y), blur_lod).rgb * 0.15;
	bg += textureLod(screen_tex, SCREEN_UV + vec2(-px.x, -px.y), blur_lod).rgb * 0.15;

	float vy = clamp((p.y + hs.y) / max(2.0 * hs.y, 1.0), 0.0, 1.0);
	vec4 t = mix(tint, tint_bottom, vy);
	vec3 col = mix(bg, t.rgb, t.a);

	float ring = smoothstep(-border_width - 0.75, -border_width + 0.5, d) * shape;
	col = mix(col, border_color.rgb, ring * border_color.a);
	col += vec3(0.07) * (1.0 - smoothstep(0.0, 0.35, vy)) * shape;

	float a = shape + sh;
	vec3 rgb = (col * shape + shadow_color.rgb * sh) / max(a, 0.0001);
	COLOR = vec4(rgb, clamp(a, 0.0, 1.0));
}
