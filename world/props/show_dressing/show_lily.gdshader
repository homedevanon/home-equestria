shader_type spatial;
render_mode cull_disabled, specular_disabled;
// Lily pads of the show dressing: each group rocks a little on the river. show_dressing.gd hides them in winter and on ice.
#include "res://world/look/show_light.gdshaderinc"

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float phase = root.x * 1.7 + root.z * 2.3;
	// The group tilts about its own middle, so near and far pads rise in turn.
	VERTEX.y += sin(TIME * 0.80 + phase) * VERTEX.x * 0.022 + sin(TIME * 0.63 + phase * 1.6) * VERTEX.z * 0.026 + sin(TIME * 0.95 + phase * 0.7) * 0.006;
	VERTEX.x += sin(TIME * 0.31 + phase) * 0.035;
	VERTEX.z += sin(TIME * 0.27 + phase * 1.3) * 0.035;
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	vec3 up = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	NORMAL = normalize(mix(NORMAL, up, 0.7));
}
