shader_type sky;
// Sunset to night sky with a big moon. The clouds are the 3D ones built in main.gd.

uniform vec3 sun_dir = vec3(0.931, 0.139, 0.339);
uniform vec3 zenith_color : source_color = vec3(0.16, 0.17, 0.42);
uniform vec3 mid_color : source_color = vec3(0.72, 0.38, 0.55);
uniform vec3 horizon_color : source_color = vec3(1.0, 0.58, 0.32);
uniform vec3 below_color : source_color = vec3(0.38, 0.22, 0.29);
uniform vec3 sun_color : source_color = vec3(1.0, 0.72, 0.36);
uniform sampler2D moon_tex : source_color, filter_linear_mipmap, repeat_disable; // rendered by moon_blender/make_moon.py
uniform float night : hint_range(0.0, 1.0) = 0.0;   // 0 sunset, 1 night (set by day_night.gd)

float hash(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y);
	float b = mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y);
	return mix(a, b, f.z);
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float h = max(d.y, 0.0);
	vec3 horizon = mix(horizon_color, vec3(0.012, 0.022, 0.075), night);
	vec3 col = mix(horizon, mix(mid_color, vec3(0.006, 0.010, 0.045), night), smoothstep(0.0, 0.28, h));
	col = mix(col, mix(zenith_color, vec3(0.001, 0.002, 0.014), night), smoothstep(0.2, 0.75, h));

	// the sun sinks and fades out
	float s = max(dot(d, normalize(mix(sun_dir, vec3(0.93, -0.25, 0.339), night))), 0.0);
	col += sun_color * (pow(s, 6.0) * 0.45 + pow(s, 60.0) * 0.6) * (1.0 - night);
	col = mix(col, vec3(1.0, 0.9, 0.62) * 1.6, smoothstep(0.9985, 0.9992, s) * (1.0 - night));

	// stars
	vec3 cell = floor(d * 220.0);
	float star = step(0.9965, hash(cell)) * smoothstep(0.45, 0.1, length(fract(d * 220.0) - 0.5));
	col += vec3(0.8, 0.85, 1.0) * star * smoothstep(0.35, 0.9, night) * smoothstep(0.02, 0.2, d.y);

	// big moon: low, pale and peach at sunset; high, bright and cold at night
	vec3 m = normalize(mix(vec3(-0.66, 0.27, 0.72), vec3(-0.52, 0.48, 0.72), night));
	vec3 right = normalize(cross(m, vec3(0.0, 1.0, 0.0)));
	vec3 up = cross(right, m);
	float size = mix(0.15, 0.125, night);
	vec2 uv = vec2(dot(d, right), dot(d, up)) / size;
	float front = step(0.0, dot(d, m));
	float r = length(uv);
	float disc = smoothstep(1.0, 0.975, r) * front;
	// 2.04 is the camera width in make_moon.py. textureLod: the sky has no usable screen derivatives at the disc edge
	float lod = max(log2(float(textureSize(moon_tex, 0).x) / 320.0), 0.0);
	vec4 tex = textureLod(moon_tex, vec2(uv.x, -uv.y) / 2.04 + 0.5, lod);
	disc = tex.a * front;
	vec3 tint = mix(vec3(1.0, 0.76, 0.66), vec3(0.84, 0.90, 1.0), night);
	// a little extra contrast so the seas and rays survive the glow and tone mapping
	vec3 surface = pow(tex.rgb, vec3(1.6)) * 1.35 * tint;
	col += mix(vec3(0.35, 0.18, 0.16), vec3(0.14, 0.20, 0.42), night) * exp(-max(r - 1.0, 0.0) * 2.4) * front * (1.0 - disc);
	col = mix(col, surface * mix(1.0, 1.02, night), disc * mix(0.62, 1.0, night));

	col = mix(mix(below_color, vec3(0.006, 0.008, 0.025), night), col, smoothstep(-0.12, 0.01, d.y));
	COLOR = col;
}
