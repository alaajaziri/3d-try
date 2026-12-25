shader_type spatial;
render_mode unshaded, cull_back, fog_disabled;

// The moon is a real 3D model: craters are in the mesh, rock shade in the vertex colors.
uniform float night : hint_range(0.0, 1.0) = 0.0;
uniform vec3 light_dir = vec3(0.0, 0.0, 1.0); // world space, set in main.gd

// how much of the sky lies over the moon (0 = none, 1 = invisible)
uniform float haze_day : hint_range(0.0, 1.0) = 0.42;
uniform float haze_night : hint_range(0.0, 1.0) = 0.12;

// same colors as cloud_sky.gdshader, keep the two files in step
uniform vec3 sun_dir = vec3(0.931, 0.139, 0.339);
uniform vec3 zenith_color : source_color = vec3(0.16, 0.17, 0.42);
uniform vec3 mid_color : source_color = vec3(0.72, 0.38, 0.55);
uniform vec3 horizon_color : source_color = vec3(1.0, 0.58, 0.32);
uniform vec3 sun_color : source_color = vec3(1.0, 0.72, 0.36);

varying vec3 world_normal;
varying vec3 world_pos;

void vertex() {
	world_normal = MODEL_NORMAL_MATRIX * NORMAL;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec3 sky_color(vec3 d) {
	float h = max(d.y, 0.0);
	vec3 horizon = mix(horizon_color, vec3(0.012, 0.022, 0.075), night);
	vec3 col = mix(horizon, mix(mid_color, vec3(0.006, 0.010, 0.045), night), smoothstep(0.0, 0.28, h));
	col = mix(col, mix(zenith_color, vec3(0.001, 0.002, 0.014), night), smoothstep(0.2, 0.75, h));
	float s = max(dot(d, normalize(mix(sun_dir, vec3(0.93, -0.25, 0.339), night))), 0.0);
	return col + sun_color * (pow(s, 6.0) * 0.45 + pow(s, 60.0) * 0.6) * (1.0 - night);
}

void fragment() {
	// same sun and fill light as the Blender render
	float sun = max(dot(normalize(world_normal), light_dir), 0.0);
	vec3 rock = COLOR.rgb * (1.05 * sun + 0.22);
	vec3 tint = mix(vec3(1.0, 0.76, 0.66), vec3(0.84, 0.90, 1.0), night);
	vec3 surface = pow(rock, vec3(1.3)) * 1.22 * tint;

	vec3 view = normalize(world_pos - CAMERA_POSITION_WORLD);
	vec3 sky = sky_color(view);
	// thicker air towards the horizon, and a soft edge all round
	float low = smoothstep(0.42, 0.04, view.y);
	float haze = mix(mix(haze_day, haze_night, night), 1.0, low * mix(0.55, 0.35, night));
	float facing = max(dot(normalize(world_pos - MODEL_MATRIX[3].xyz), -view), 0.0);
	float edge = smoothstep(0.0, 0.45, facing);
	ALBEDO = mix(sky, mix(surface, sky, haze), edge);
}