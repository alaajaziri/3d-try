shader_type sky;
// Sunset to night sky. The moon and clouds are 3D objects built in main.gd.

uniform vec3 sun_dir = vec3(0.931, 0.139, 0.339);
uniform vec3 zenith_color : source_color = vec3(0.16, 0.17, 0.42);
uniform vec3 mid_color : source_color = vec3(0.72, 0.38, 0.55);
uniform vec3 horizon_color : source_color = vec3(1.0, 0.58, 0.32);
uniform vec3 below_color : source_color = vec3(0.38, 0.22, 0.29);
uniform vec3 sun_color : source_color = vec3(1.0, 0.72, 0.36);
uniform float night : hint_range(0.0, 1.0) = 0.0;   // 0 sunset, 1 night (set by day_night.gd)

float hash(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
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

	col = mix(mix(below_color, vec3(0.006, 0.008, 0.025), night), col, smoothstep(-0.12, 0.01, d.y));
	COLOR = col;
}
