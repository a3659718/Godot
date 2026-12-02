shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, shadows_disabled;
// Billboard health bar: one quad, the filled part is drawn up to `ratio`.

uniform float ratio : hint_range(0.0, 1.0) = 1.0;
uniform vec4 fill_color : source_color = vec4(0.35, 0.95, 0.4, 1.0);

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	vec3 c = mix(vec3(0.08, 0.08, 0.1), fill_color.rgb, step(UV.x, ratio));
	if (UV.x < 0.03 || UV.x > 0.97 || UV.y < 0.15 || UV.y > 0.85) {
		c = vec3(0.0);
	}
	ALBEDO = c;
}
