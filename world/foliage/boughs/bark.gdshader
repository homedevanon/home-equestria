shader_type spatial;
render_mode diffuse_burley, specular_disabled;

#include "res://world/seasons/season.gdshaderinc"
// The original wrapping bark texture runs lengthwise through the new forks.
// The green vertex channel measures how much snow the limb can carry.
uniform sampler2D bark : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
varying vec3 sky_normal;
varying float local_snow;
varying vec3 grain;
void vertex() {
	sky_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	local_snow = season_snow_cover * season_climate((MODEL_MATRIX * vec4(VERTEX, 1.)).xz, 0);
	grain = COLOR.rgb;
}
void fragment() {
	vec3 wood = texture(bark, UV).rgb;
	float rough = clamp(wood.r - wood.g, 0., 1.);
	float flush = smoothstep(.09, .72, grain.b);
	wood *= mix(vec3(1.), vec3(.81,.685,.69), flush);
	vec3 n = normalize(sky_normal);
	float ledge = smoothstep(.15, .91, n.y + (rough - .18) * .32);
	float shoulder = max(grain.g, .55 * (1. - smoothstep(.071, .10, grain.b)));
	float pile = smoothstep(.225,.48, ledge * shoulder * sqrt(clamp(local_snow * 1.33, 0., 1.)));
	ALBEDO = mix(wood * grain.r,vec3(.77,.861,.99),pile);
	ROUGHNESS = .96;
}
