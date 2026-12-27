shader_type spatial;
render_mode cull_disabled, specular_disabled; // both sides: cloth roofs, curtains and awnings are thin sheets
// Painted model of the show look (v0.5.1): colour comes from the vertices, one lit tone and one shade tone.
global uniform vec4 interior_light;
uniform float pane_rolloff = 0.0;
uniform float glow = 0.0; // lamps and lit panes: 1 at night, a little by day
#include "res://world/look/show_light.gdshaderinc"
#include "res://world/look/glazing/leadwork.gdshaderinc"
void vertex() {
	pane_light = light_behind_bar(VERTEX_ID);
}
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	float day = smoothstep(0.105, 0.345, dot(interior_light.rgb, vec3(0.21, 0.715, 0.075)));
	EMISSION = COLOR.rgb * glow * mix(1.4, 0.1, day);
	float ppm = abs(PROJECTION_MATRIX[1][1]) * .5 * VIEWPORT_SIZE.y / max(.01,-VERTEX.z);
	float small = 1.-smoothstep(3.,21.,ppm);
	float bar = pane_light * small;
	ALBEDO = mix(ALBEDO,vec3(.67,.37,.53),bar*.57);
	EMISSION = EMISSION * (1.-pane_rolloff*small) + vec3(.73,.39,.64) * bar * (1.-day);
}
