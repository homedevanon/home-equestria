shader_type spatial;
render_mode cull_disabled, ambient_light_disabled, diffuse_lambert, specular_disabled;
// Dressing of Cantertown's public rooms (v0.5.1): curtains, sweets, hats and the like. The colour comes from the vertices;
// the light is the even fill of interior.gdshader (SHOW_ROOM_DAY and SHOW_ROOM_NIGHT there), lamps add soft pools.
global uniform vec4 interior_light;
uniform float glow = 0.0; // lamps: a little by day, bright at night
instance uniform float daylight_fill = 0.2;
varying float night;
const vec3 ROOM_DAY = vec3(.845, .800, .765);
const vec3 ROOM_NIGHT = vec3(.229, .198, .278);
void vertex() {
	night = 1.0 - smoothstep(.12, .35, dot(interior_light.rgb, vec3(.2126, .7152, .0722)));
}
void fragment() {
	vec3 rgb = COLOR.rgb;
	if (dot(NORMAL, VIEW) < 0.) NORMAL = -NORMAL;
	ALBEDO = rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	float up = (INV_VIEW_MATRIX * vec4(NORMAL, 0.)).y;
	EMISSION = rgb * mix(ROOM_DAY * (.90 + .32 * daylight_fill), ROOM_NIGHT, night) * (.90 + .10 * up);
	EMISSION += rgb * glow * mix(.22, 1.5, night);
}
void light() {
	if (!LIGHT_IS_DIRECTIONAL) {
		float n = clamp(dot(NORMAL, LIGHT) * .7 + .3, 0., 1.);
		DIFFUSE_LIGHT += (n / PI) * ATTENUATION * LIGHT_COLOR * mix(.24, .82, night);
	}
}
