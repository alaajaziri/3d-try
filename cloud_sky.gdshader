shader_type sky;
// Sunset sky: gradient + sun glow. The clouds are the 3D ones built in main.gd.

uniform vec3 sun_dir = vec3(0.931, 0.139, 0.339);
uniform vec3 zenith_color : source_color = vec3(0.16, 0.17, 0.42);
uniform vec3 mid_color : source_color = vec3(0.72, 0.38, 0.55);
uniform vec3 horizon_color : source_color = vec3(1.0, 0.58, 0.32);
uniform vec3 below_color : source_color = vec3(0.38, 0.22, 0.29);
uniform vec3 sun_color : source_color = vec3(1.0, 0.72, 0.36);

void sky() {
	vec3 d = normalize(EYEDIR);
	float h = max(d.y, 0.0);
	vec3 col = mix(horizon_color, mid_color, smoothstep(0.0, 0.28, h));
	col = mix(col, zenith_color, smoothstep(0.2, 0.75, h));
	float s = max(dot(d, normalize(sun_dir)), 0.0);
	col += sun_color * (pow(s, 6.0) * 0.45 + pow(s, 60.0) * 0.6);
	col = mix(col, vec3(1.0, 0.9, 0.62) * 1.6, smoothstep(0.9985, 0.9992, s));
	col = mix(below_color, col, smoothstep(-0.12, 0.01, d.y));
	COLOR = col;
}
