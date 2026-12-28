// The mountain pools hang over the railway, and inland_water.gdshader draws only its upper side, so from
// below a pool was gone and its foam floated in the air (GitHub #30). This second pass draws the lower side,
// and only for an eye well below the surface: swimming in a canal looks as before.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_front, specular_disabled, shadows_disabled;
const float BELOW = 6.0; // metres

void vertex() {
	float level = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
	if (MAIN_CAM_INV_VIEW_MATRIX[3].y > level - BELOW) VERTEX = vec3(0.0);
}

void fragment() {
	ALBEDO = vec3(0.045, 0.375, 0.530); // SHOW_DEEP of inland_water.gdshader
	ROUGHNESS = 1.0;
	ALPHA = 0.92;
}
