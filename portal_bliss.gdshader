shader_type spatial;
render_mode unshaded, cull_disabled;
// Procedural "Bliss" hills for the portal: blue sky, soft clouds, green rolling hill.
// glow = 0.3 while the portal is locked, tweened to 1.0 when it opens.

uniform float glow : hint_range(0.0, 1.5) = 0.3;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += a * vnoise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return v;
}

void fragment() {
	vec2 uv = UV; // y grows downwards
	float hill = 0.50 + 0.07 * sin(uv.x * 3.2 + 0.6) + 0.025 * sin(uv.x * 7.0);
	vec3 col;
	if (uv.y < hill) {
		float k = uv.y / hill;
		col = mix(vec3(0.10, 0.38, 0.88), vec3(0.50, 0.76, 0.98), pow(k, 1.4));
		float c = fbm(vec2(uv.x * 3.0 + TIME * 0.015, uv.y * 7.0));
		float cloud = smoothstep(0.52, 0.78, c) * smoothstep(0.0, 0.15, uv.y);
		col = mix(col, vec3(1.0), cloud * 0.95);
	} else {
		float k = (uv.y - hill) / (1.0 - hill);
		col = mix(vec3(0.42, 0.70, 0.14), vec3(0.18, 0.42, 0.04), pow(k, 0.7));
		float g = fbm(vec2(uv.x * 14.0, uv.y * 30.0));
		col *= 0.88 + 0.25 * g;
	}
	ALBEDO = col * (0.55 + 0.75 * glow);
}
