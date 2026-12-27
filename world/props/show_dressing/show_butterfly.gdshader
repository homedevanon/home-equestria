shader_type spatial;
render_mode cull_disabled, specular_disabled, shadows_disabled;
// Butterflies of the show dressing: wings fold about the body, the path is a slow loop round the flowers.
// INSTANCE_CUSTOM = own rhythm 0..1, colour (0 pink, 1 lilac, 2 yellow, 3 white), size 0..1, radius of the loop.
#include "res://world/look/show_light.gdshaderinc"
uniform float clock = 0.0;
varying vec3 paint;

vec3 path(float t, float own, float r) {
	return vec3(sin(t * 0.61 + own * 20.0) * r + sin(t * 1.43 + own * 7.0) * r * 0.35,
		0.55 + 0.30 * sin(t * 0.87 + own * 11.0) + 0.05 * sin(t * 5.1 + own * 31.0),
		cos(t * 0.53 + own * 13.0) * r + sin(t * 1.17 + own * 3.0) * r * 0.35);
}

void vertex() {
	float own = INSTANCE_CUSTOM.x;
	float t = clock + own * 60.0;
	vec3 here = path(t, own, INSTANCE_CUSTOM.w);
	vec3 ahead = path(t + 0.12, own, INSTANCE_CUSTOM.w) - here;
	// Quick beats, then a glide.
	float glide = smoothstep(0.55, 0.9, sin(t * 0.9 + own * 9.0));
	float fold = mix(0.55 + 0.75 * sin(t * 17.0 + own * 50.0), 0.35 + 0.1 * sin(t * 4.0), glide);
	vec3 v = VERTEX;
	float side = abs(v.x);
	if (side > 0.003) { v.y += side * sin(fold); v.x = sign(v.x) * side * cos(fold); }
	float a = atan(ahead.x, ahead.z);
	float c = cos(a); float s = sin(a);
	v = vec3(v.x * c + v.z * s, v.y, v.z * c - v.x * s) * INSTANCE_CUSTOM.z;
	VERTEX = v + here;
	NORMAL = vec3(0.0, 1.0, 0.0);
	paint = COLOR.rgb;
	int colour = int(INSTANCE_CUSTOM.y + 0.5);
	float pink = smoothstep(0.12, 0.25, COLOR.r - COLOR.g) * step(0.5, COLOR.r);
	if (colour > 0 && pink > 0.0) {
		float deep = 1.0 - smoothstep(0.14, 0.24, COLOR.g);   // linear green: light wing .26, dark rim .11
		vec3 light_ = colour == 1 ? vec3(0.52, 0.36, 0.86) : (colour == 2 ? vec3(0.95, 0.74, 0.16) : vec3(0.93, 0.92, 0.88));
		vec3 dark_ = colour == 1 ? vec3(0.32, 0.17, 0.62) : (colour == 2 ? vec3(0.86, 0.44, 0.05) : vec3(0.60, 0.62, 0.78));
		paint = mix(paint, mix(light_, dark_, deep), pink);
	}
}

void fragment() {
	ALBEDO = paint;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}
