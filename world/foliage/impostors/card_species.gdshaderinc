// The instances are in species order. The six cumulative counts select one
// of seven slots. Empty slots repeat the preceding count. INSTANCE_CUSTOM
// remains available for the original source bounds centre and distance.
instance uniform vec4 forest_ends_a = vec4(0.);
instance uniform vec2 forest_ends_b = vec2(0.);
uniform vec4 forest_shape[7];  // picture centre in local space, side
uniform vec4 forest_finish[7]; // leaf light, foot start, root light, blossom
varying flat int forest_slot;

int forest_species(int index) {
	float i = float(index);
	return int(dot(step(forest_ends_a, vec4(i)), vec4(1.)) +
			dot(step(forest_ends_b, vec2(i)), vec2(1.)));
}

// Keep each sampler index constant. Different trees may share an invocation
// group. Indexing an array of descriptors directly by species isn't portable.
uniform sampler2D forest_color[7] : source_color, filter_linear_mipmap, repeat_disable;

#ifdef FOREST_COPSE
#include "res://world/foliage/impostors/impostor_fade.gdshaderinc"
varying float forest_fade;

float forest_copse_fade(vec3 eye, vec3 centre) {
	return impostor_fade_amount(eye, centre);
}

vec4 forest_picture(int s, vec2 uv, vec2 dx, vec2 dy) {
	if (s == 0) return textureGrad(forest_color[0], uv, dx, dy);
	if (s == 1) return textureGrad(forest_color[1], uv, dx, dy);
	if (s == 2) return textureGrad(forest_color[2], uv, dx, dy);
	if (s == 3) return textureGrad(forest_color[3], uv, dx, dy);
	if (s == 4) return textureGrad(forest_color[4], uv, dx, dy);
	return textureGrad(forest_color[5], uv, dx, dy);
}
#else
uniform sampler2D forest_normal[7] : filter_linear_mipmap, repeat_disable;

vec4 forest_picture(int s, vec2 uv, float lod) {
	if (s == 0) return textureLod(forest_color[0], uv, lod);
	if (s == 1) return textureLod(forest_color[1], uv, lod);
	if (s == 2) return textureLod(forest_color[2], uv, lod);
	if (s == 3) return textureLod(forest_color[3], uv, lod);
	if (s == 4) return textureLod(forest_color[4], uv, lod);
	if (s == 5) return textureLod(forest_color[5], uv, lod);
	return textureLod(forest_color[6], uv, lod);
}

vec4 forest_normals(int s, vec2 uv, float lod) {
	if (s == 0) return textureLod(forest_normal[0], uv, lod);
	if (s == 1) return textureLod(forest_normal[1], uv, lod);
	if (s == 2) return textureLod(forest_normal[2], uv, lod);
	if (s == 3) return textureLod(forest_normal[3], uv, lod);
	if (s == 4) return textureLod(forest_normal[4], uv, lod);
	if (s == 5) return textureLod(forest_normal[5], uv, lod);
	return textureLod(forest_normal[6], uv, lod);
}
#endif

#ifndef FOREST_EVERFREE
uniform sampler2D forest_bare[6] : filter_linear_mipmap, repeat_disable;

float forest_wood(int s, vec2 uv, float lod) {
	if (s == 0) return textureLod(forest_bare[0], uv, lod).r;
	if (s == 1) return textureLod(forest_bare[1], uv, lod).r;
	if (s == 2) return textureLod(forest_bare[2], uv, lod).r;
	if (s == 3) return textureLod(forest_bare[3], uv, lod).r;
	if (s == 4) return textureLod(forest_bare[4], uv, lod).r;
	return textureLod(forest_bare[5], uv, lod).r;
}
#endif
