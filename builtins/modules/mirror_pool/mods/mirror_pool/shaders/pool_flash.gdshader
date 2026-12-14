// A flash of the mirror pool's magic (mirror_pool.gd flash): a glare facing the camera, brightest in the
// middle, over whoever goes in or comes out at that moment; it hides the moment she is gone or there.
shader_type spatial;
render_mode unshaded, blend_add, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 colour : source_color = vec3(0.75, 0.95, 1.0);
uniform float strength = 1.0;

void vertex() {
	// Turned to face the camera, keeping the node's scale.
	float size = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * size, INV_VIEW_MATRIX[1] * size, INV_VIEW_MATRIX[2] * size, MODEL_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	float from_middle = length(UV - 0.5) * 2.0;
	float glare = pow(clamp(1.0 - from_middle, 0.0, 1.0), 2.2);
	ALBEDO = colour * glare * strength * 2.5;
}
