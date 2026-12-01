shader_type spatial;
render_mode unshaded;
// Scrolling ground outside the car: gravel ballast, sleepers and rails of the neighbouring track,
// grass beyond. Everything scrolls along Z to sell the train's speed. Goes dark in tunnels.

uniform float darkness : hint_range(0.0, 1.0) = 0.0;
uniform float speed = 16.0;
uniform float rail_center_x = 6.0;
// Colors are linear (they look much brighter on screen after sRGB output).
uniform vec4 gravel = vec4(0.075, 0.068, 0.06, 1.0);
uniform vec4 grass = vec4(0.035, 0.1, 0.025, 1.0);
uniform vec4 tunnel_floor = vec4(0.0015, 0.0015, 0.002, 1.0);

varying vec3 world_pos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float z = world_pos.z - TIME * speed;
	float x = world_pos.x;
	float n = hash(floor(vec2(x, z) * 6.0));
	vec3 col = gravel.rgb * (0.85 + 0.25 * n);
	float dx = abs(x - rail_center_x);
	float dx2 = abs(x + rail_center_x);
	float d = min(dx, dx2);
	if (d < 1.5 && fract(z / 0.75) < 0.38) {
		col = vec3(0.06, 0.035, 0.02) * (0.85 + 0.2 * n);
	}
	if (abs(d - 0.72) < 0.05) {
		col = vec3(0.35, 0.35, 0.38);
	}
	float edge = min(abs(x), 30.0);
	if (edge > 8.5) {
		col = mix(col, grass.rgb * (0.75 + 0.3 * hash(floor(vec2(x, z) * 1.5))), smoothstep(8.5, 9.5, edge));
	}
	vec3 tunnel = tunnel_floor.rgb * (0.7 + 0.6 * n);
	ALBEDO = mix(col, tunnel, darkness);
}
