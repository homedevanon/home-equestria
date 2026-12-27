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
	vec3 hue = pine ? vec3(0.066, 0.330, 0.235) : mix(vec3(0.090, 0.375, 0.165), vec3(0.205, 0.490, 0.090), smoothstep(0.15, 0.90, own.x))   /* a step deeper than the lawn, as in the show; no blue, no pale yellow (dev 26 December: "weird tree colors") */;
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
	return mix(1.0, mix(0.93, 1.0, smoothstep(-0.38, -0.12, up)) * mix(1.0, 1.18, smoothstep(0.34, 0.60, up)), show_look);
}

// The puffs of a crown stand out from each other, as the show draws them: some a clear step lighter, some a step deeper, each
// with a lighter rim on the side of the light. Far off the crown is one clean colour again.
vec3 show_lobes(vec3 colour, vec2 uv, float turn, vec2 up, float d, float tamed) {
	if (tamed < 0.5 || SHOW_TREE <= 0.0) return colour;
	float near = 1.0 - smoothstep(45.0, 110.0, d);
	float pick = fract(turn * 53.7);
	float step_ = pick < 0.34 ? 0.88 : (pick > 0.70 ? 1.13 : 1.0);
	float high = dot(uv * 2.0 - 1.0, up);
	float rim = smoothstep(0.34, 0.44, high) * 0.13;
	return colour * mix(1.0, step_ + rim, near);
}

// Sun side and shade side in flat tones. Leaves let some sun through, so the shade stays green.
void light() {
	float facing = dot(NORMAL, LIGHT);
	float tone = LIGHT_IS_DIRECTIONAL ? mix(0.64, 1.0, smoothstep(-0.08, 0.48, facing)) : clamp(facing * 0.5 + 0.5, 0.0, 1.0);
	float sun = ATTENUATION;
	// Far off the shadow map is too coarse for a crown: the tree lies wholly in its own shadow and turns dark olive, most of all
	// from above. There the painted tones do the shading. The dark woods keep their shade.
	if (LIGHT_IS_DIRECTIONAL && show_own.y > 0.5) sun = mix(sun, 1.0, 0.85 * smoothstep(30.0, 75.0, 1.0 / max(FRAGCOORD.w, 1e-5)));
	float lit = clamp(facing, 0.0, 1.0);   // Realism Style: the engine's own falloff, with light through the leaves
	DIFFUSE_LIGHT += mix((lit + (1.0 - lit) * BACKLIGHT) * ATTENUATION, vec3(tone * sun), show_look) * LIGHT_COLOR / PI;
}
