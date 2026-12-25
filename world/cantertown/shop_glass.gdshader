shader_type spatial;
render_mode cull_disabled, shadows_disabled, depth_draw_never, specular_schlick_ggx;

// The leadwork is in the frame. Keep the interior legible at eye level
// and allow grazing angles to pick up the colour of the sky.
void fragment() {
	float edge = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 3.0);
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	ALBEDO = mix(vec3(0.19, 0.58, 0.72), vec3(0.73, 0.8, 0.98), edge);
	ROUGHNESS = 0.22;
	SPECULAR = 0.44;
	ALPHA = 0.095 + 0.31 * edge;
}
