shader_type spatial;
render_mode cull_disabled, specular_disabled;
// Older painted rooms in the show look (v0.5.1): the dark baked shade is lifted, dark brown wood becomes golden,
// wall panels cream, boards underfoot green where the show has them. One lit tone and one shade tone.
#include "res://world/look/show_light.gdshaderinc"
uniform sampler2D art : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform vec4 tint : source_color = vec4(1.0);
uniform vec3 uv_scale = vec3(1.0);
uniform float panels = 0.0; // reddish brown wall panels -> cream
uniform float meadow = 0.0; // boards that face up -> green
uniform float stone = 0.0;
uniform float rug = 0.0; // brown and orange weave -> coral
uniform float soft = 0.0; // furniture: a spot baked black takes the colour of its surroundings
uniform float gentle = 0.0; // only what is dark changes
uniform float cutout = 0.0; // the picture's own holes (rugs, leaves)
uniform float painted = 0.0; // 1: colour comes from the vertices as sRGB, 2: as linear
varying float up;
void vertex() {
	UV = UV * uv_scale.xy;
	up = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz).y;
}
float hue_of(vec3 p, float high, float d) {
	if (d < 0.0001) return 0.0;
	if (high == p.r) return 60.0 * mod((p.g - p.b) / d, 6.0);
	if (high == p.g) return 60.0 * ((p.b - p.r) / d + 2.0);
	return 60.0 * ((p.r - p.g) / d + 4.0);
}
// The plastered fields of the cottage's wall picture (cottage_interior_walls_1), without the shelf and the post
// that are packed into them.
bool in_box(vec2 uv, vec4 box) {
	return all(greaterThan(uv, box.xy)) && all(lessThan(uv, box.zw));
}
bool in_panel(vec2 at) {
	vec2 uv = fract(at);
	return in_box(uv, vec4(0.7155, 0.0770, 0.9970, 0.3560))
		|| (in_box(uv, vec4(0.3455, 0.4020, 0.7200, 0.6690)) && !in_box(uv, vec4(0.4065, 0.5100, 0.4515, 0.6700)))
		|| (in_box(uv, vec4(0.0065, 0.6910, 0.4055, 0.9740)) && !in_box(uv, vec4(0.1105, 0.7890, 0.1645, 1.0)));
}
void fragment() {
	if (texture(art, UV).a < cutout) discard;
	vec3 p = pow(texture(art, UV).rgb * tint.rgb, vec3(0.45455));
	// Which family a spot belongs to is read from a small copy of the picture: the packed blocks of the
	// full one waver in hue and would speckle the walls.
	vec3 q = pow(textureLod(art, UV, max(0.0, log2(float(textureSize(art, 0).x)) - 8.0)).rgb * tint.rgb, vec3(0.45455));
	if (painted > 0.5) {
		p *= painted < 1.5 ? COLOR.rgb : pow(COLOR.rgb, vec3(0.45455));
		q = p;
	}
	float dark = 1.0 - smoothstep(0.05, 0.13, max(p.r, max(p.g, p.b)));
	if (soft > 0.5) {
		vec3 wide = pow(textureLod(art, UV, max(0.0, log2(float(textureSize(art, 0).x)) - 5.0)).rgb * tint.rgb, vec3(0.45455));
		q = mix(q, wide, dark);
		p = mix(p, wide * 0.55, dark);
	}
	float high = max(p.r, max(p.g, p.b));
	float s = (high - min(p.r, min(p.g, p.b))) / max(high, 0.001);
	float top = max(q.r, max(q.g, q.b));
	float d = top - min(q.r, min(q.g, q.b));
	float sat = d / max(top, 0.001);
	float h = hue_of(q, top, d);
	vec3 pure = p / max(high, 0.02);
	vec3 paint = mix(pure, vec3(1.0), 0.16) * (0.62 + 0.36 * smoothstep(0.05, 0.75, high));
	vec3 pale = mix(vec3(0.70, 0.67, 0.80), vec3(0.985, 0.972, 1.0), smoothstep(0.12, 0.75, high));
	paint = mix(paint, pale, 1.0 - smoothstep(0.10, 0.24, s));
	paint = mix(paint, mix(vec3(0.60, 0.54, 0.72), pale, smoothstep(0.03, 0.22, high)), stone * (1.0 - smoothstep(0.40, 0.55, s) * smoothstep(0.15, 0.30, high)));
	float brown = smoothstep(9.0, 14.0, h) * (1.0 - smoothstep(36.0, 41.0, h)) * smoothstep(0.28, 0.40, sat) * (1.0 - smoothstep(0.58, 0.68, sat) * smoothstep(0.50, 0.66, top));
	paint = mix(paint, mix(vec3(0.780, 0.500, 0.310), vec3(0.945, 0.740, 0.455), smoothstep(0.16, 0.72, high)), brown);
	if (panels > 0.5 && in_panel(UV)) {
		paint = mix(vec3(0.780, 0.500, 0.310), mix(vec3(0.955, 0.865, 0.690), vec3(1.0, 0.955, 0.830), smoothstep(0.16, 0.44, high)), smoothstep(0.05, 0.15, high));
	}
	paint = mix(paint, vec3(0.745, 0.465, 0.285), (1.0 - smoothstep(0.05, 0.12, high)) * (1.0 - max(stone, soft)));
	vec3 coral = mix(vec3(0.900, 0.390, 0.360), vec3(1.0, 0.590, 0.500), smoothstep(0.60, 0.90, high));
	paint = mix(paint, coral, rug * smoothstep(0.34, 0.46, sat) * (1.0 - smoothstep(26.0, 32.0, h) * (1.0 - smoothstep(330.0, 340.0, h))));
	float boards = smoothstep(18.0, 24.0, h) * (1.0 - smoothstep(46.0, 52.0, h)) * smoothstep(0.42, 0.50, sat);
	paint = mix(paint, mix(vec3(0.560, 0.800, 0.340), vec3(0.700, 0.890, 0.430), smoothstep(0.35, 0.82, high)), meadow * boards * smoothstep(0.7, 0.9, FRONT_FACING ? up : -up));
	paint = mix(paint, p, gentle * smoothstep(0.30, 0.46, high));
	ALBEDO = pow(paint, vec3(2.2));
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	if (!FRONT_FACING) NORMAL = -NORMAL;
}
