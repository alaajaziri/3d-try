shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 grass_dark : source_color = vec3(0.035, 0.19, 0.025);
uniform vec3 grass_light : source_color = vec3(0.16, 0.43, 0.065);
uniform vec3 grass_dry : source_color = vec3(0.29, 0.40, 0.10);
uniform float pitch_length = 70.0;

float hash21(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1, 0)), f.x),
			mix(hash21(i + vec2(0, 1)), hash21(i + vec2(1, 1)), f.x), f.y);
}

varying vec2 v_world;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	// round the corners like the land under it
	if (length(max(abs(v_world) - vec2(21.05, 37.55), 0.0)) > 1.4) {
		discard;
	}
	float broad = noise2d(v_world * 0.12);
	float clumps = noise2d(v_world * 1.7);
	float grain = noise2d(v_world * vec2(14.0, 9.0));
	float detail = clamp(1.0 - fwidth(v_world.x) * 9.0, 0.0, 1.0);
	float mixv = broad * 0.35 + clumps * 0.35 + mix(0.5, grain, detail) * 0.30;
	vec3 col = mix(grass_dark, grass_light, mixv);
	col = mix(col, grass_dry, smoothstep(0.62, 0.9, noise2d(v_world * 0.21 + 17.0)) * 0.35);
	float stripe = mod(floor((v_world.y / pitch_length + 0.5) * 12.0), 2.0);
	col *= mix(0.80, 1.10, stripe);
	ALBEDO = col;
	ROUGHNESS = 1.0;
	SPECULAR = 0.1;
}
