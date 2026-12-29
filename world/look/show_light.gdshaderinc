// Show light (v0.5.1): one tone in the sun, one in shade, with a soft edge that still follows the form (dev 27 Dec: "crisp and
// 3D instead of flat"). Realism Style (show_look 0) is the engine's own falloff. A surface that includes this file must not have
// a light() of its own. Lamps keep a softer falloff, so evenings stay round. SHOW_GLOSS, defined before the include, adds a sheen.
#include "res://world/look/look_switch.gdshaderinc"
void light() {
	float facing = dot(NORMAL, LIGHT);
	float lit = clamp(facing, 0.0, 1.0);
	float tone = LIGHT_IS_DIRECTIONAL ? mix(lit, smoothstep(0.03, 0.22, facing), 0.5) : clamp(facing * 0.65 + 0.35, 0.0, 1.0);
	DIFFUSE_LIGHT += mix(lit, tone, show_look) * ATTENUATION * LIGHT_COLOR / PI;
#ifdef SHOW_GLOSS
	vec3 middle = VIEW + LIGHT;
	middle = dot(middle, middle) > 0.0 ? normalize(middle) : NORMAL;   // light exactly behind the view
	float a = max(ROUGHNESS * ROUGHNESS, 0.03);
	float nh = clamp(dot(NORMAL, middle), 0.0, 1.0);
	float lh = clamp(dot(LIGHT, middle), 0.0, 1.0);
	float d = nh * nh * (a * a - 1.0) + 1.0;
	SPECULAR_LIGHT += 0.08 * SHOW_GLOSS * a * a / (PI * d * d) * 0.25 / max(lh * lh, 0.1) * lit * ATTENUATION * LIGHT_COLOR * SPECULAR_AMOUNT;
#endif
}
