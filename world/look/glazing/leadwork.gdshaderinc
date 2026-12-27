// One bit per vertex, independent of the active index LOD. A zero bit
// leaves the metal or joinery alone, even on the same decorative surface.
uniform sampler2D leadwork : filter_nearest, repeat_disable, hint_default_black;
uniform int leadwork_start = -1;
varying float pane_light;
float light_behind_bar(int id) {
	if (leadwork_start < 0) return 0.;
	int bit_at = leadwork_start + id;
	int texel = bit_at >> 3;
	float value = texelFetch(leadwork,ivec2(texel & 511,texel >> 9),0).r;
	return float((int(value*255.+.5) >> (bit_at & 7)) & 1);
}
