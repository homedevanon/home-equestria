shader_type spatial;
render_mode cull_disabled;
#include "res://world/seasons/season.gdshaderinc"
#include "res://world/cantertown/limestone.gdshaderinc"
#include "res://world/terrain/highlands/highlands.gdshaderinc"

varying vec3 at;
varying vec3 facing;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	facing = MODEL_NORMAL_MATRIX * NORMAL;
}
void fragment() {
	vec3 stone;
	vec3 n;
	float coverage;
	ct_limestone(at, normalize(facing), stone, n, coverage);
	vec3 cover = stone * vec3(.937,.94,1.016);
	ALBEDO = season_snow_albedo(cover,season_snow_on(n,at));
	highland_air(at,CAMERA_POSITION_WORLD,ALBEDO,EMISSION);
	NORMAL = mat3(VIEW_MATRIX) * n;
	ROUGHNESS = .854;
	SPECULAR = .18;
}
