// Matching thresholds for the terrain, nearby blades and wildflowers.
// A sheltered patch of soil can survive on a ledge. A steep wall is stone.
float highland_outcrop(float height, float up) {
	return smoothstep(125., 285., height) * smoothstep(.065, .19, 1. - up);
}

float highland_outside_canter(vec2 xz) {
	return smoothstep(1320., 1570., length(xz - vec2(863., -2890.)));
}

float highland_turf(vec3 p, float up) {
	if (p.y <= 125.) return 1.;
	// Mount Canter has its own meadow survey and high gardens.
	float alpine = p.y > 390. ? highland_outside_canter(p.xz) * smoothstep(390., 571., p.y) : 0.;
	return 1. - max(alpine, highland_outcrop(p.y, up));
}
