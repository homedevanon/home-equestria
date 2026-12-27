shader_type spatial;
render_mode cull_disabled, ambient_light_disabled, diffuse_lambert, specular_disabled;
// Direct illumination comes from the fixtures and the window openings.
// The outdoor sky cubemap is inappropriate inside a furnished room.
#define INTERIOR_PASS
#include "res://world/cantertown/house_surface.gdshaderinc"

// Show look (v0.5.1): most of the light is the even fill in the shared paint; lamps and windows only add soft pools.
void light() {
	if (!LIGHT_IS_DIRECTIONAL) {
		float n = clamp(dot(NORMAL, LIGHT) * .7 + .3, 0., 1.);
		DIFFUSE_LIGHT += (n / PI) * ATTENUATION * LIGHT_COLOR * mix(.24, .82, night);
	}
}
