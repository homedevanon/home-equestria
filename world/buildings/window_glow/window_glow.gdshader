shader_type spatial;
// Far-house window glow cards (window_glow.gd). One flat cartoon pane per window, drawn only
// past begin_distance from its house: nearer, the authored lining shows the real room.
// By day a soft sky-to-warm pane; at night lit only while its household has a lamp on
// (world/life/house_lamps.gd, dev 2026-10-17; INSTANCE_CUSTOM.w >= 1), dark otherwise. Time of day comes from the sky's interior_light global
// (world/sky_controller.gd), the same value the room shaders read.
render_mode unshaded, cull_back, shadows_disabled, depth_prepass_alpha;

global uniform vec4 interior_light;
// The card is whole at begin_distance + fade_width. Coming closer, the room behind it first draws
// at 54 m (mare_home_lining.gd LINING_RANGE less its margin): the card must not thin out before.
uniform float begin_distance = 46.0;
uniform float fade_width = 4.0;
uniform vec3 day_sky : source_color = vec3(0.66, 0.80, 0.92);
uniform vec3 day_warm : source_color = vec3(0.90, 0.80, 0.64);
uniform vec3 night_dark : source_color = vec3(0.10, 0.12, 0.20);

varying float v_fade;
varying float v_day;
varying float v_lit;
varying float v_shade;

#include "res://world/buildings/window_glow/lamp_glass.gdshaderinc"

void vertex() {
	// INSTANCE_CUSTOM: xyz = the house's world centre, w = its seed in [0, 1), +1 while lit.
	float dist = distance(CAMERA_POSITION_WORLD, INSTANCE_CUSTOM.xyz);
	v_fade = clamp((dist - begin_distance) / fade_width, 0.0, 1.0);
	// Collapse near cards: no fragments at all while the lining is the view.
	if (dist < begin_distance || INSTANCE_CUSTOM.w < 0.0) {
		VERTEX = vec3(0.0);
	}
	float luma = dot(interior_light.rgb, vec3(0.2126, 0.7152, 0.0722));
	v_day = smoothstep(0.12, 0.35, luma);
	float seed = fract(INSTANCE_CUSTOM.w);
	v_lit = step(1.0, INSTANCE_CUSTOM.w);
	v_shade = lamp_shade(seed, float(INSTANCE_ID), TIME);
}

void fragment() {
	// Match NearGlow's continuous hand-off. The fully closed part writes
	// its depth before the other transparent panes are drawn.
	ALPHA = v_fade;
	// Fade contrast when a projected pane spans only a few pixels.
	vec2 footprint = fwidth(UV);
	float detail = 1.0 - smoothstep(.09,.76, max(footprint.x, footprint.y));
	vec2 p = UV * 2.0 - 1.0;
	float soft = 1.0 - 0.28 * smoothstep(0.2, 1.0, length(p * vec2(0.9, 1.0)));
	vec3 day = mix(day_sky, day_warm, smoothstep(0.15, 0.95, UV.y)) * 0.62;
	vec3 night = mix(night_dark * (0.6 * soft), mix(vec3(.245, .098, .031), lamplit_glass(UV) * (1.22 * v_shade), detail), v_lit);
	ALBEDO = mix(night, day * soft, v_day);
}
