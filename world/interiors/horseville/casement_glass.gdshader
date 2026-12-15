shader_type spatial;
render_mode cull_disabled, diffuse_burley;

#include "res://world/interiors/horseville/house_lean.gdshaderinc"
uniform vec4 glass : source_color = vec4(0.53,0.81,0.97,0.245);

void vertex() {
	fit_gable(VERTEX,NORMAL);
}

void fragment() {
	ALBEDO = glass.rgb;
	ALPHA = glass.a;
	ROUGHNESS = 0.29;
	SPECULAR = 0.26;
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
}
