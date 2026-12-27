shader_type spatial;
render_mode cull_back, specular_disabled;
// As show_paint.gdshader, but seen from outside only: the leaf roof of Flustershy's cottage hangs over an open room.
#include "res://world/look/show_light.gdshaderinc"
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
