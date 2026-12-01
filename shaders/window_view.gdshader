shader_type spatial;
render_mode unshaded, cull_disabled;
// Fake "view out of the window" for a train moving at speed.
// Daylight: sky gradient, rolling hills and fast-passing poles. Tunnel: black with streaking lamps.

uniform float darkness : hint_range(0.0, 1.0) = 0.0;
uniform float scroll_speed = 0.55;
uniform vec4 sky_top : source_color = vec4(0.42, 0.66, 0.95, 1.0);
uniform vec4 sky_bottom : source_color = vec4(0.86, 0.93, 1.0, 1.0);
uniform vec4 hill_color : source_color = vec4(0.32, 0.55, 0.3, 1.0);
uniform vec4 tunnel_color : source_color = vec4(0.015, 0.015, 0.02, 1.0);
uniform vec4 lamp_color : source_color = vec4(1.0, 0.62, 0.25, 1.0);
uniform float offset = 0.0;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float h = 1.0 - UV.y;                 // 0 = bottom of the window, 1 = top
	// Continuous panorama across all windows; scenery drifts toward +Z (train heads to -Z).
	float x = (world_pos.z - TIME * scroll_speed * 16.0) * 0.07 + offset;
	vec3 sky = mix(sky_bottom.rgb, sky_top.rgb, h);
	float far_hill = 0.42 + 0.07 * sin(x * 3.1) + 0.04 * sin(x * 7.3 + 1.7);
	float near_hill = 0.26 + 0.05 * sin(x * 9.0 + 0.5) + 0.03 * sin(x * 23.0);
	vec3 day = sky;
	day = mix(day, hill_color.rgb * 0.75 + vec3(0.1, 0.12, 0.15), step(h, far_hill));
	day = mix(day, hill_color.rgb * (0.85 + 0.15 * sin(x * 60.0)), step(h, near_hill));
	float pole = step(0.965, fract(x * 1.7));
	day = mix(day, vec3(0.12, 0.12, 0.13), pole);
	float wire = step(abs(h - 0.82 + 0.03 * sin(fract(x * 1.7) * 3.14159)), 0.006);
	day = mix(day, vec3(0.15), wire * (1.0 - pole));

	float lamp = smoothstep(0.86, 1.0, fract(x * 2.3)) * smoothstep(0.3, 0.45, h) * smoothstep(0.75, 0.6, h);
	vec3 tunnel = tunnel_color.rgb + lamp_color.rgb * lamp * 2.2;
	ALBEDO = mix(day, tunnel, darkness);
}
