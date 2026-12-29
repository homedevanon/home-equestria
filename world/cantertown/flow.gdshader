shader_type spatial;
render_mode cull_disabled;
#include "res://world/cloudsdale/rainbow.gdshaderinc"
#include "res://world/water/water_surface.gdshaderinc"

uniform vec4 water_tint : source_color;
uniform bool curtain;
uniform bool foam;
uniform bool directional;
varying vec3 at;
void vertex() {
	at = VERTEX;
}
float wave_seed(vec2 cell) {
	vec3 v = fract(vec3(cell.xyx) * vec3(0.1015, 0.1032, 0.0974));
	v += dot(v, v.yzx + 33.33);
	return fract((v.x + v.y) * v.z);
}
float wave(vec2 st) {
	vec2 cell = floor(st);
	vec2 u = fract(st);
	u = u * u * (3.0 - 2.0 * u);
	return mix(mix(wave_seed(cell), wave_seed(cell + vec2(1., 0.)), u.x),
		mix(wave_seed(cell + vec2(0., 1.)), wave_seed(cell + 1.), u.x), u.y);
}
void fragment() {
	vec2 p = curtain ? UV * vec2(18.7, .56) + vec2(.033, 1.55) * TIME :
		at.xz * vec2(.69, 1.82) - vec2(.131, .342) * TIME;
	float r = wave(p) * .64 + .26 * wave(p * 3.21 - vec2(.17, .51) * TIME) + .1 * wave(p * 8.8);
	if (directional) {
		// Blend two phases offset by half a cycle so flow follows the bend
		// without stretching the texture the longer the study stays open.
		float a = fract(TIME * .17);
		float b = fract(a + .5);
		vec2 bed = at.xz * vec2(.97, 1.53);
		vec2 drift = UV * vec2(.97, 1.53) * 4.83;
		p = bed - a * drift;
		vec2 q = bed - b * drift;
		r = mix(.7 * wave(p) + .3 * wave(p * 3.21), .7 * wave(q) + .3 * wave(q * 3.21), abs(2. * a - 1.));
	}
	vec2 span = fwidth(p);
	r = mix(r, .503, smoothstep(.1, 2.2, max(span.x, span.y)));
	// Half the shared water colour, so a fall and the pool under it are one water.
	vec3 color = mix(water_tint.rgb, WATER_SHALLOW * 1.3, .5) * (.52 + 1.06 * r);
	float froth = curtain ? smoothstep(.38, .83, r) : smoothstep(.695, .9, r);
	ALBEDO = mix(color, vec3(.74, .89, .97), froth * (foam ? 1. : .59));
	EMISSION = ALBEDO * (foam ? .23 : .056) * mix(.15, 1., rb_day());
	ROUGHNESS = curtain ? .51 : .28;
	SPECULAR = .45;
	METALLIC = .062;
	NORMAL = normalize(NORMAL + vec3(.064 * sin(27. * r), .077 * cos(12. * r), 0.));
	if (!curtain) {
		vec3 rip = ripple_plain(at.xz, TIME) * ripple_near(length(fwidth(at.xz)));
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * vec3(-rip.x, 0., -rip.y));
	}
}

