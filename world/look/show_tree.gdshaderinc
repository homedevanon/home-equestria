// Show look (v0.5.1): the greens of a crown. Needs world/foliage/vegetation_color.gdshaderinc before it. Every tree has one clean
// hue between a yellow green and a teal green, as in the show; the leaf cards, the far crown and the far picture all end here,
// so a tree keeps its colour at every distance. Autumn, blossom and snow colours are not green and stay as they are.
// The Everfree, the castle woods and Hollow Shades keep their dark greens. Rollback: SHOW_TREE = 0.0.
#include "res://world/look/show_wild.gdshaderinc"
#include "res://world/look/look_switch.gdshaderinc"
#define SHOW_TREE (0.86 * show_look)

// x = this tree's place between teal and yellow green, y = 1 outside the dark woods.
vec2 show_tree_own(vec3 root) {
	return vec2(vegetation_hash(vegetation_seed(root) + 911u), 1.0 - show_wild(root.xz));
}

vec3 show_tree(vec3 colour, vec2 own, bool pine) {
	vec3 hue = pine ? vec3(0.066, 0.330, 0.235) : mix(vec3(0.090, 0.375, 0.165), vec3(0.180, 0.445, 0.085), smoothstep(0.15, 0.90, own.x))   /* a step deeper than the lawn, as in the show; no blue, no pale yellow (dev 26 December: "weird tree colors"; 29 December: the yellow end was (0.205, 0.490, 0.090) and stood out of the lawn) */;
	return mix(colour, hue, SHOW_TREE * own.y * vegetation_green_mask(colour));
}

// The outline of one leaf card: a round puff with five scallops, turned differently on every card, in place of the torn leaf
// picture. Together they give the crown the show's soft scalloped edge. The dark woods keep their leaves.
float show_puff(float leaves, vec2 uv, float turn, float tamed) {
	vec2 p = uv * 2.0 - 1.0;
	float edge = 0.64 + 0.17 * abs(cos(2.5 * atan(p.y, p.x + 1e-5) + turn * 31.0));
	return tamed > 0.5 && SHOW_TREE > 0.0 ? clamp(0.333333 + (edge - length(p)) * 2.0, 0.0, 1.0) : leaves;
}

// Three clean tones, as painted: light on top, the crown's own colour, darker underneath.
float show_crown(float up) {
	return mix(1.0, mix(0.93, 1.0, smoothstep(-0.38, -0.12, up)) * mix(1.0, 1.09, smoothstep(0.34, 0.60, up)), show_look);
}

// The puffs of a crown stand out from each other, as the show draws them: some a clear step lighter, some a step deeper, each
// with a lighter rim on the side of the light. Far off the crown is one clean colour again.
vec3 show_lobes(vec3 colour, vec2 uv, float turn, vec2 up, float d, float tamed) {
	if (tamed < 0.5 || SHOW_TREE <= 0.0) return colour;
	float near = 1.0 - smoothstep(45.0, 110.0, d);
	float pick = fract(turn * 53.7);
	float step_ = pick < 0.34 ? 0.88 : (pick > 0.70 ? 1.08 : 1.0);
	float high = dot(uv * 2.0 - 1.0, up);
	float rim = smoothstep(0.34, 0.44, high) * 0.09;
	return colour * mix(1.0, step_ + rim, near);
}

#define SHOW_SHADE_OUT 2.6
// Far off the shadow map is coarser than a crown, and a tree lay wholly in its own shadow (dark olive). The place that asks for
// the shadow is moved out of the crown, along its surface: the crown no longer shades itself there, while a house, a hill or a
// mountain between it and the sun still does (dev 29 December: "trees glow at sunset"; before, the shadow itself was lifted).
vec3 show_shade_point(vec3 at, vec3 normal, float tamed) {
	return at + normal * (SHOW_SHADE_OUT * smoothstep(30.0, 75.0, length(at)) * step(0.5, tamed) * show_look);
}

// The little warm fill of a spring crown (vegetation_spring_light) as light, not as glow: written in fragment().
varying vec3 show_spring;

// Sun side and shade side in soft flat tones. The leaves let a sixth of the sun through, so the shade stays green but is shade.
#define SHOW_LEAF_SHADE 0.17
void light() {
	float facing = dot(NORMAL, LIGHT);
	float tone = LIGHT_IS_DIRECTIONAL ? mix(SHOW_LEAF_SHADE, 1.0, smoothstep(-0.12, 0.40, facing)) : clamp(facing * 0.5 + 0.5, 0.0, 1.0);
	float lit = clamp(facing, 0.0, 1.0);   // Realism Style: the engine's own falloff, with light through the leaves
	DIFFUSE_LIGHT += mix((lit + (1.0 - lit) * BACKLIGHT), vec3(tone), show_look) * ATTENUATION * LIGHT_COLOR / PI;
	// Spring fill only under a high sun: gone at golden hour, at dusk and at night.
	if (LIGHT_IS_DIRECTIONAL) DIFFUSE_LIGHT += show_spring * smoothstep(0.22, 0.55, dot(LIGHT, VIEW_MATRIX[1].xyz));
}
