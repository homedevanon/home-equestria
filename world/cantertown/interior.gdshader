shader_type spatial;
render_mode cull_disabled, ambient_light_disabled, diffuse_lambert, specular_schlick_ggx;
// Direct illumination comes from the fixtures and the window openings.
// The outdoor sky cubemap is inappropriate inside a furnished room.
#define INTERIOR_PASS
#include "res://world/cantertown/house_surface.gdshaderinc"

void light() {
	// Low tiers can run without directional shadow maps. Sunlight admitted
	// through a window has a finite range, even on that setting.
	if (!LIGHT_IS_DIRECTIONAL) {
		float n = max(dot(NORMAL, LIGHT), 0.);
		DIFFUSE_LIGHT += (n / PI) * ATTENUATION * LIGHT_COLOR;
		float gloss = max(0., dot(NORMAL, normalize(LIGHT + VIEW)));
		SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * (1.-ROUGHNESS) *
			smoothstep(.0,.32,n) * pow(gloss, mix(56., 14., ROUGHNESS)) * .15;
	}
}
