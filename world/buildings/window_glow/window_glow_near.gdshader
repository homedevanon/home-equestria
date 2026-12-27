shader_type spatial;
// Warm light in the windows of a lit house seen from close by (window_glow.gd NearGlow).
// Look 2026-11-10: within begin_distance the far cards are off and the real room shows through
// the glass. Its lamps light the room, but through blue glass at night the window stays dim
// while the house throws light pools on the snow (measured on a shot from 10 m). This layer
// adds the lamp's glow over the room, on the same cards: the room stays visible, the window
// reads as lit. It adds light only (no sorting, no depth written), fades out where the far card
// takes over and again right at the glass, where the player looks into the real room.
render_mode unshaded, blend_add, cull_back, shadows_disabled, depth_draw_never;

global uniform vec4 interior_light;
// The card is whole at begin_distance + fade_width. Coming closer, the room behind it first draws
// at 54 m (mare_home_lining.gd LINING_RANGE less its margin): the card must not thin out before.
uniform float begin_distance = 46.0;
uniform float fade_width = 4.0;
uniform float strength = 1.26;
// Metres from the house centre: no glow at the first, full at the second.
uniform vec2 close_fade = vec2(5.0, 11.0);

varying float v_glow;

#include "res://world/buildings/window_glow/lamp_glass.gdshaderinc"

void vertex() {
	// INSTANCE_CUSTOM: xyz = the house's world centre, w = its seed in [0, 1), +1 while lit.
	float dist = distance(CAMERA_POSITION_WORLD, INSTANCE_CUSTOM.xyz);
	float luma = dot(interior_light.rgb, vec3(0.2126, 0.7152, 0.0722));
	float night = 1.0 - smoothstep(0.12, 0.35, luma);
	float seed = fract(INSTANCE_CUSTOM.w);
	float lit = step(1.0, INSTANCE_CUSTOM.w);
	float near = smoothstep(close_fade.x, close_fade.y, dist) * (1.0 - clamp((dist - begin_distance) / fade_width, 0.0, 1.0));
	float from_pane = distance(CAMERA_POSITION_WORLD, MODEL_MATRIX[3].xyz);
	// Measure from the pane, including on a deep wing or upstairs. A player
	// approaching the window should see the lit room before the lamp card.
	float outside = smoothstep(5.5, 13.0, from_pane);
	v_glow = lit * night * near * outside * lamp_shade(seed, float(INSTANCE_ID), TIME);
	if (v_glow <= 0.001) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	// Match the far card's footprint at hand-off, also on oblique
	// panes. The close-range clear glass and sash remain independent.
	vec2 footprint = fwidth(UV);
	float detail = 1.0 - smoothstep(.09,.76, max(footprint.x,footprint.y));
	ALBEDO = mix(vec3(.245,.098,.031),lamplit_glass(UV),detail) * (strength * v_glow);
}
