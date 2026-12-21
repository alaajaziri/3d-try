shader_type spatial;
render_mode unshaded, cull_disabled;
// Diamond net pattern drawn from the mesh's own coordinates, so every flat panel
// (back, sides, roof) gets the same cell size without needing UVs.

uniform vec4 net_color : source_color = vec4(0.96, 0.98, 1.0, 1.0);
uniform float cell = 0.2;

varying vec3 lp;
varying vec3 ln;

void vertex() {
	lp = VERTEX;
	ln = NORMAL;
}

void fragment() {
	vec3 an = abs(ln);
	vec2 uv;
	if (an.z > 0.5) {
		uv = lp.xy;
	} else if (an.y > 0.5) {
		uv = lp.xz;
	} else {
		uv = lp.zy;
	}
	vec2 d = vec2(uv.x + uv.y, uv.x - uv.y);
	vec2 g = abs(fract(d / cell) - 0.5) * 2.0;
	float line = smoothstep(0.80, 0.95, max(g.x, g.y));
	ALBEDO = net_color.rgb;
	ALPHA = clamp(line * 0.8 + 0.04, 0.0, 1.0);
}
