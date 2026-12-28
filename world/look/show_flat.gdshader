shader_type spatial;
render_mode cull_back, specular_disabled;
// One flat painted colour in show light (v0.5.1): walls, kerbs, trims and railings of Cantertown's streets.
#include "res://world/look/show_light.gdshaderinc"
#include "res://world/seasons/season.gdshaderinc"
uniform vec4 paint : source_color = vec4(1.0);
uniform float gleam = 0.0;   // gold keeps some light of its own, so it stays yellow in shade
varying vec3 place;
varying vec3 up;

void vertex() {
	place = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	ALBEDO = season_snow_albedo(paint.rgb, season_snow_on(normalize(up), place));
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	EMISSION = paint.rgb * gleam * vec3(1.0, 0.86, 0.5) * mix(0.15, 1.0, sky_daylight);
}
