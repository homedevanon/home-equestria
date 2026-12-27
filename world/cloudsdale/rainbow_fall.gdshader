shader_type spatial;
// One tube for every rainbow fall. It is opaque: the sky's clouds and the city's banks march to the
// depth of solid things, and would be drawn over water that writes none.
render_mode world_vertex_coords, cull_back, specular_schlick_ggx, shadows_disabled;

#include "res://world/cloudsdale/rainbow.gdshaderinc"
#include "res://world/cloudsdale/rainbow_air.gdshaderinc"

// The instance: origin at the lip, X along the lip, -Z outward, Y up, all of length 1.
// Custom: width at the lip, width further down, how far it leaps, metres to the landing.
// Colour: the part of the way after which a thin one is all mist (0: it reaches the ground), metres the wind bends it.
varying flat vec4 form;
varying flat float seed;
varying flat float ends;
varying vec3 place;		// across 0 to 1, metres fallen, metres still to fall

const float GRAVITY = 9.8;
const vec3 WIND = vec3(0.92, 0.0, -0.39);

float fallen_for(float metres) {
	// Free fall for the first 70 m, then as fast as the air lets it.
	return metres < 70.0 ? sqrt(2.0 * max(metres, 0.0) / GRAVITY) : 3.78 + (metres - 70.0) / 37.0;
}

void vertex() {
	form = INSTANCE_CUSTOM;
	ends = COLOR.r;
	vec3 lip = MODEL_MATRIX[3].xyz;
	vec3 along = normalize(MODEL_MATRIX[0].xyz);
	vec3 outward = -normalize(MODEL_MATRIX[2].xyz);
	// VERTEX is in the world already, the place on the unit strand comes from the UV.
	vec2 unit = vec2(cos(UV.x * TAU), sin(UV.x * TAU));
	seed = fract(dot(lip.xz, vec2(0.0137, 0.0211)));
	// UV.y runs from -1 (inside the cloud) over 0 (the lip) to 1 (the landing).
	float drop = form.w;
	float back = max(-UV.y, 0.0);
	float d = max(UV.y, 0.0) * drop;
	float open = smoothstep(0.0, min(65.0, drop * 0.8), d);
	float wide = mix(form.x, form.y, open);
	wide *= 1.0 + open * (0.13 * sin(d * 0.021 + seed * 41.0) + 0.08 * sin(d * 0.067 + seed * 17.0));
	wide *= 1.0 + 0.32 * smoothstep(max(drop - 26.0, drop * 0.6), drop, d) + 0.10 * back;
	// Never thinner than two and a half pixels, so a far thread is a line and not a row of dots.
	float eye = distance(CAMERA_POSITION_WORLD, vec3(lip.x, lip.y - d, lip.z));
	float pixel = 2.0 * eye / max(abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y, 1.0);
	float thin = ends > 0.0 ? 1.0 - smoothstep(ends * 0.45, ends, UV.y) : 1.0;
	// From the town a fall is a rainbow and not a grey thread: it stays wide enough for its colours, up to three times its width.
	wide = max(wide, min(pixel * 12.0, wide * 3.0) * smoothstep(500.0, 1100.0, eye));
	wide = max(wide, pixel * 2.5) * thin;
	float deep = wide * mix(0.12, 0.34, open);
	float leap = form.z * (1.0 - exp(-d / max(form.z * 1.6, 1.0))) - back * 1.4;
	float drift = open * 0.03 * wide * sin(d * 0.013 + seed * 29.0 - TIME * 0.21);
	float way = clamp(UV.y, 0.0, 1.0);
	float bend = COLOR.g * (ends > 0.0 ? pow(way, 1.4) * 2.0 : sin(way * PI) * (1.0 - 0.35 * way));
	vec3 round_ = along * unit.x * 0.5 * wide + outward * unit.y * 0.5 * deep;
	vec2 turn = vec2(unit.x * deep, unit.y * wide);
	place = vec3(0.5 + 0.5 * unit.x, UV.y < 0.0 ? UV.y * 4.0 : d, drop - d);
	NORMAL = normalize(along * turn.x + outward * turn.y);
	VERTEX = lip + round_ + outward * leap + along * drift + WIND * bend + vec3(0.0, -d - 0.08 - back * 2.2, 0.0);
}

void fragment() {
	float d = max(place.y, 0.0);
	float wide = mix(form.x, form.y, smoothstep(0.0, 65.0, d));
	float travel = fallen_for(d) + min(place.y, 0.0) * 0.3;
	float churn = 0.16 + 0.42 * smoothstep(120.0, 0.0, place.z) * smoothstep(0.0, 20.0, d) + 0.08 * exp(-d * 0.25);
	// All froth in the last metres, and where a thin one comes apart in the air.
	float foot = min(form.w * 0.14, 8.0);
	churn += 0.9 * smoothstep(foot, foot * 0.12, place.z);
	if (ends > 0.0) churn += 0.8 * smoothstep(ends * 0.35, ends * 0.95, d / form.w);
	vec4 water = rb_run(place.x, wide, travel, churn, seed, TIME);
	float eye = length(VERTEX);
	// Close by, the sides come apart in threads.
	if (eye < 260.0 && d > 2.0) {
		float side = abs(place.x - 0.5) * 2.0;
		float tear = rb_wave(vec2(place.x * wide * 1.9 + seed * 7.0, (travel - TIME) * 1.9));
		if (tear < smoothstep(0.70, 1.02, side) * 0.85 * smoothstep(260.0, 180.0, eye)) discard;
	}
	float day = rb_day();
	ALBEDO = water.rgb;
	EMISSION = water.rgb * mix(0.16, 0.24, day);
	ROUGHNESS = 0.42;
	SPECULAR = 0.35;
	// Light comes through falling water, so the side away from the sun is not black.
	BACKLIGHT = water.rgb * 0.45;
	FOG = rb_air(eye);
}
