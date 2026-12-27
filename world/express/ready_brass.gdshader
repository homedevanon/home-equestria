shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, fog_disabled, shadows_disabled;

// Catch a warm reflection on the existing metal. A single, slow sweep,
// local to the post, with no new light, geometry or distant emitter.
uniform bool post = false;
varying vec3 local;

void vertex() {
	local = VERTEX;
}

void fragment() {
	float face = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0., 1.);
	float edge = (1. - face) * (1. - face);
	float band = post ? smoothstep(0.66, 1.07, local.y) * (1. - smoothstep(1.35, 1.5, local.y)) : 1.;
	float sweep = sin(2.9 * TIME - 6.2 * local.y - 4.8 * local.z - 5.4 * local.x);
	float light = (0.07 + 0.17 * edge + 0.26 * smoothstep(0.65, 1., sweep)) * band;
	ALBEDO = vec3(1., 0.58, 0.14);
	ALPHA = light * (1. - smoothstep(2.8, 5.5, length(VERTEX)));
}
