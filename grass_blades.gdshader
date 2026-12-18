shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;

// Dense short blades on top of the turf. They take their color from the same
// noise as grass.gdshader, so they blend into the ground instead of spiking out.

uniform vec3 grass_dark : source_color = vec3(0.035, 0.19, 0.025);
uniform vec3 grass_light : source_color = vec3(0.16, 0.43, 0.065);
uniform vec3 grass_dry : source_color = vec3(0.29, 0.40, 0.10);
uniform float pitch_length = 70.0;
uniform float wind_strength = 0.035;
uniform float wind_speed = 1.6;

varying float v_height;
varying vec2 v_world;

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

void vertex() {
	v_height = UV.y;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	vec3 origin = MODEL_MATRIX[3].xyz;
	float gust = sin(TIME * wind_speed + origin.x * 0.35 + origin.z * 0.22) * 0.6
			+ sin(TIME * wind_speed * 1.9 + origin.x * 0.9 - origin.z * 0.7) * 0.25;
	float bend = UV.y * UV.y;
	VERTEX.x += gust * wind_strength * bend;
	VERTEX.z += gust * wind_strength * 0.4 * bend;
}

void fragment() {
	float mixv = noise2d(v_world * 0.12) * 0.35 + noise2d(v_world * 1.7) * 0.35 + 0.15;
	vec3 col = mix(grass_dark, grass_light, mixv);
	col = mix(col, grass_dry, smoothstep(0.62, 0.9, noise2d(v_world * 0.21 + 17.0)) * 0.35);
	float stripe = mod(floor((v_world.y / pitch_length + 0.5) * 12.0), 2.0);
	col *= mix(0.80, 1.10, stripe);
	ALBEDO = col * mix(0.78, 1.28, v_height);
	// light both sides like the ground, so back faces don't go dark
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	ROUGHNESS = 1.0;
}
