shader_type spatial;
render_mode cull_disabled, diffuse_burley;

#include "res://world/interiors/horseville/house_lean.gdshaderinc"
uniform vec4 glass : source_color = vec4(0.53,0.81,0.97,0.245);

void vertex() {
	fit_gable(VERTEX,NORMAL);
}

void fragment() {
	ALBEDO = glass.rgb;
	// Keep the street tint while making the bed and the view through the
	// next pane legible up close. VERTEX is in view space in fragment().
	float tint = smoothstep(1.4, 13.0, length(VERTEX));
	ALPHA = glass.a * mix(0.10, 1.0, tint);
	ROUGHNESS = 0.29;
	SPECULAR = 0.26;
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
}
