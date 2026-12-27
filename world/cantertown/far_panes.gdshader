shader_type spatial;
render_mode cull_disabled, depth_draw_never, shadows_disabled, specular_disabled;

// Only the merged Middle and Horizon panes. A full-strength opaque sample
// made a fraction of a pixel of candlelight blink as the eye moved.
// The bake keeps the original quad area, normal, pigment and centre.
global uniform vec4 interior_light;
#include "res://world/look/show_light.gdshaderinc"
varying vec2 offset_px;
varying flat float radius_px;
varying flat float spread_px;
varying flat vec3 enamel;
varying flat vec3 glow;

void vertex() {
	vec3 center = vec3(UV, UV2.x);
	vec2 corner = vec2((UV2.y == 1.0 || UV2.y == 2.0) ? 1.0 : -1.0, UV2.y >= 2.0 ? 1.0 : -1.0);
	vec3 at = (MODELVIEW_MATRIX * vec4(center, 1.0)).xyz;
	vec4 clip = PROJECTION_MATRIX * vec4(at, 1.0);
	float facing = abs(dot(normalize(mat3(MODELVIEW_MATRIX) * NORMAL), normalize(at)));
	float half_side = length(VERTEX - center) * .70710678;
	float scale = .5 * VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1]) / max(clip.w, .1);
	// An equal-area screen square before filtering.
	radius_px = half_side * scale * sqrt(facing);
	// Sub-pixel panes are small bright sources. Reconstruct their flux
	// over a broader footprint, retaining the tight edge of a large pane.
	spread_px = mix(2.20, 1., smoothstep(.45, 1.8, radius_px));
	offset_px = corner * (radius_px + spread_px);
	clip.xy += offset_px * (2. * clip.w) / VIEWPORT_SIZE;
	POSITION = clip;

	float night = 1. - smoothstep(.12,.35,dot(interior_light.rgb,vec3(.2126,.7152,.0722)));
	enamel = pow(max(COLOR.rgb,vec3(0.)),vec3(2.2));
	if (COLOR.a > .753) {
		enamel = mix(enamel,vec3(.168,.686,.811)*(.78+.7*dot(enamel,vec3(.2126,.7152,.0722))),.74*smoothstep(.03,.22,enamel.b-enamel.r));
		float course = smoothstep(.17,.91,fract((center.y-.088)*.342));
		glow = mix(enamel * .296, mix(vec3(2.11,.37,.091),vec3(4.53,1.78,.404),course), night);
	} else if (COLOR.a > .54) {
		glow = vec3(2.1,.88,.257)*night + .34*enamel;
	} else {
		glow = enamel * vec3(1.66,1.19,.981) * (.21+.64*night) + vec3(.28,.173,.09)*night;
	}
}

// Integral of the unit tent. The difference integrates coverage over the pane.
vec2 tent(vec2 p) {
	vec2 u = clamp(p, vec2(-1.), vec2(1.));
	return .5 + u * (1. - .5*abs(u));
}

void fragment() {
	vec2 weights = tent((offset_px + radius_px) / spread_px) - tent((offset_px - radius_px) / spread_px);
	ALPHA = weights.x * weights.y;
	if (dot(NORMAL, VIEW) < 0.) NORMAL = -NORMAL;
	ALBEDO = enamel;
	EMISSION = glow;
	ROUGHNESS = 1.;
}
