shader_type spatial;
render_mode cull_disabled, specular_disabled;
// Small things of the show dressing (v0.5.1): colour from the vertices, one lit tone and one shade tone.
// Greens turn with the season's ground, snow whitens the tops and presses plants down.
#include "res://world/seasons/season.gdshaderinc"
#include "res://world/look/show_light.gdshaderinc"

// How far a plant is lit like the ground it grows from: 1 = as the lawn, 0 = by its own shape.
uniform float lift = 0.8;
// Movement of a tip one metre up, in metres.
uniform float sway = 0.0;
// How much of its height snow takes away.
uniform float press = 0.8;
// Whether greens turn with the season (goods on a cart do not).
uniform float turns = 1.0;

varying float snow_here;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	if (sway > 0.0) {
		float reach = sway * max(VERTEX.y, 0.0);
		float phase = root.x * 0.35 + root.z * 0.27 + VERTEX.x * 0.8;
		VERTEX.x += sin(TIME * 1.3 + phase) * reach;
		VERTEX.z += sin(TIME * 0.9 + phase * 1.4) * reach * 0.6;
	}
	snow_here = 0.0;
	if (season_snow_cover > 0.001) {
		vec3 facing = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
		snow_here = season_snow_on(mix(facing, vec3(0.0, 1.0, 0.0), press), root);
		VERTEX.y *= 1.0 - press * snow_here;
	}
}

void fragment() {
	ALBEDO = COLOR.rgb;
	if (turns > 0.0 && season_ground.a > 0.001) {
		vec3 luma = vec3(0.2126, 0.7152, 0.0722);
		vec3 chroma = ALBEDO / max(max(ALBEDO.r, max(ALBEDO.g, ALBEDO.b)), 0.0001);
		float green = smoothstep(0.0, 0.12, chroma.g - chroma.r) * smoothstep(0.0, 0.14, chroma.g - chroma.b);
		vec3 turned = season_ground.rgb * mix(dot(ALBEDO, luma) / max(dot(season_ground.rgb, luma), 0.00001), 0.8, 0.3);
		ALBEDO = mix(ALBEDO, turned, clamp(season_ground.a * green * turns, 0.0, 1.0));
	}
	ALBEDO = season_snow_albedo(ALBEDO, snow_here * 0.9);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	vec3 up = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	NORMAL = normalize(mix(NORMAL, up, lift));
}
