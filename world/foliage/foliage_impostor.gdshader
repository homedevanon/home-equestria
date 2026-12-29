shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;
#include "res://world/foliage/vegetation_color.gdshaderinc"
varying vec4 local_ground_color;
#ifdef FOREST_CARDS
#include "res://world/foliage/impostors/card_species.gdshaderinc"
#else
uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
#endif
varying flat vec2 atlas_cell;
// Seasons: x = deciduous share, y = snow response at the plant (vegetation_season_local). Green
// texels thin in square patches, thin_cells across the quad, by the leaf cards' hash rule.
uniform float thin_cells = 16.0;
// Winter twigs: fallen green texels show bare-twig pictures, twig_cells across the quad.
uniform float twig_cells = 8.0;
varying flat vec2 season_local;
varying flat float plant_seed;
varying flat vec3 autumn_tree;
// Show look (v0.5.1). The picture was taken of the old tree: it keeps only its outline and where it is light or deep, the greens are
// those of the near tree (same hue, taken from the same root). leaf_light = brightest green of this picture, picture_centre = middle
// of the picture above the root, foot_from = where the painted foot starts (UV), root_light = greens brighter than this are roots.
uniform vec3 picture_centre = vec3(0.0);
uniform float leaf_light = 0.2;
uniform float foot_from = 2.0;
uniform float root_light = 0.0;
varying flat vec2 show_own;
#include "res://world/look/show_tree.gdshaderinc"

void vertex() {
	vec3 centre = MODEL_MATRIX[3].xyz;
#ifdef FOREST_CARDS
	forest_slot = forest_species(INSTANCE_ID);
	vec4 shape = forest_shape[forest_slot];
	VERTEX *= shape.w;
	vec3 root = (MODEL_MATRIX * vec4(-shape.xyz, 1.0)).xyz;
	// Both sides of this fade use the picture centre for copse cards.
	forest_fade = forest_copse_fade(MAIN_CAM_INV_VIEW_MATRIX[3].xyz, centre);
	if (distance(MAIN_CAM_INV_VIEW_MATRIX[3].xyz, INSTANCE_CUSTOM.xyz) > -INSTANCE_CUSTOM.w) {
		VERTEX = vec3(0.);
	}
#else
	vec3 root = (MODEL_MATRIX * vec4(-picture_centre, 1.0)).xyz;
#endif
	show_own = show_tree_own(root);
	local_ground_color = vegetation_ground(centre.xz);
	season_local = vegetation_season_local(centre.xz);
	plant_seed = float(vegetation_seed(root) & 65535u);
	autumn_tree = vegetation_autumn_tree(root);
	vec3 size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	// Use the viewport camera in both the color and shadow passes, including XR.
	vec3 toward = normalize(MAIN_CAM_INV_VIEW_MATRIX[3].xyz - centre + vec3(0.0, 0.0, 0.00001));
	vec3 local_view = vec3(dot(toward, MODEL_MATRIX[0].xyz) / max(size.x, 0.00001),
		dot(toward, MODEL_MATRIX[1].xyz) / max(size.y, 0.00001),
		dot(toward, MODEL_MATRIX[2].xyz) / max(size.z, 0.00001));
	// atan(0, 0) is undefined (NaN on some drivers): looking straight down, picture 0 stands in.
	vec2 flat_view = dot(local_view.xz, local_view.xz) > 1e-10 ? local_view.xz : vec2(0.0, 1.0);
	float azimuth = mod(floor(atan(flat_view.x, flat_view.y) * 8.0 / TAU + 0.5), 8.0);
	float elevation = clamp(floor(asin(clamp(local_view.y, -1.0, 1.0)) / radians(35.0) + 0.5), 0.0, 2.0);
	atlas_cell = vec2(azimuth, elevation);
	vec3 right = normalize(cross(vec3(0.0, 1.0, 0.00001), toward));
	vec3 up = cross(toward, right);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(right * max(size.x, size.z), 0.0),
		vec4(up * size.y, 0.0), vec4(toward * size.z, 0.0), vec4(centre, 1.0));
}
// 128 square single-channel views of the actual six bare trees.
#ifndef FOREST_CARDS
uniform sampler2D branch_silhouette : filter_linear_mipmap, repeat_disable;
#endif
uniform bool has_silhouette = false;

void fragment() {
	show_spring = vec3(0.0);
	vec2 mask_coord = (UV + atlas_cell) / vec2(8.0, 3.0);
	vec2 mask_dx = dFdx(mask_coord);
	vec2 mask_dy = dFdy(mask_coord);
#ifdef FOREST_CARDS
	vec4 finish = forest_finish[forest_slot];
	vec4 color = forest_picture(forest_slot, mask_coord, mask_dx, mask_dy);
#else
	vec4 finish = vec4(leaf_light, foot_from, root_light, blossom_tree);
	vec4 color = texture(atlas, mask_coord);
#endif
	float green = vegetation_green_mask(color.rgb);
	float kept = 1.0;
	float bloom = 0.0;
	vec2 twig_q = UV * twig_cells;
	vec2 twig_dx = vec2(0.0);
	vec2 twig_dy = vec2(0.0);
	// This plant's spring (vegetation_spring_tree).
	vec4 spring_tree = season_local.x > 0.001 ? vegetation_spring_tree(autumn_tree, finish.w) : vec4(1.0, 0.0, 0.0, 1.0);
	bool growing = vegetation_spring_active(spring_tree);
	if (season_leaf_drop > 0.001 || growing) { twig_dx = dFdx(twig_q); twig_dy = dFdy(twig_q); }
#ifdef FOREST_CARDS
	// Keep derivatives above the dither, including on partial coverage.
	if (impostor_dither(FRAGCOORD.xy) < forest_fade) { discard; }
#endif
	if (green > 0.3 && (season_leaf_drop > 0.001 || season_blossom > 0.001)) {
		float patch_hash = vegetation_cell_hash(vec3(floor(UV * thin_cells) + vec2(plant_seed, 0.0), 0.0), 1.0);
		kept = vegetation_patch_kept(vegetation_leaf_kept(patch_hash, 1.0, season_local.x, evergreen, finish.w), patch_hash, season_local.x, evergreen);
		if (!vegetation_spring_on() && finish.w > 0.0) bloom = vegetation_blossom_on(fract(patch_hash * 16.0));
	}
	// Spring: the whole crown buds, flowers and leafs out together (vegetation_spring_far).
	float bloom_kind = 0.0;
	if (green > 0.3 && growing) {
		vec2 far = vegetation_spring_far(spring_tree, UV * 26.0, fract(float(plant_seed) / 977.0));
		kept = far.x;
		bloom_kind = far.y;
	}
	if (has_silhouette && !evergreen && season_leaf_drop >= .99999 && season_local.x >= .90) {
		float edge = clamp(log2(max(.001, 128.0 * max(length(mask_dx * vec2(8., 3.)), length(mask_dy * vec2(8., 3.))))), 0., 4.);
#ifdef FOREST_CARDS
		float wood = forest_wood(forest_slot, mask_coord, edge);
#else
		float wood = textureLod(branch_silhouette, mask_coord, edge).r;
#endif
		ALPHA = min(1., wood * (.82 + .145 * edge));
		ALBEDO = season_snow_albedo(vec3(.21,.154,.108), season_snow_cover * season_local.y * .1);
	} else if (kept < 0.5) {
		// Bare twigs where the leaves have fallen.
		vec4 twig = vegetation_twig_lace(twig_q, twig_dx, twig_dy, uint(plant_seed), 0.6);
		ALBEDO = season_snow_albedo(twig.rgb, vegetation_twig_snow(1.0 - UV.y * 1.3, season_local.y, 0.0) * 0.4);
		ALPHA = color.a * twig.a;
	} else {
		ALBEDO = vegetation_ground_hue(color.rgb, local_ground_color, 0.85 * green);
		ALBEDO = vegetation_season_tint_tree(ALBEDO, green, season_local.x, evergreen, 0.0, autumn_tree);
		ALBEDO = vegetation_spring_young(ALBEDO, green, season_local.x);
		if (SHOW_TREE > 0.0) {
			float rel = dot(color.rgb, vec3(0.2126, 0.7152, 0.0722)) / finish.x;
			float foot = atlas_cell.y < 1.5 ? smoothstep(finish.y - 0.02, finish.y + 0.02, UV.y) * step(finish.z, rel) : 0.0;
			float leaf = vegetation_green_mask(ALBEDO);
			vec3 bark = mix(color.rgb, vec3(0.330, 0.160, 0.095), 0.60);
			vec3 crown = show_tree(ALBEDO, show_own, evergreen) * mix(1.0, mix(0.80, 1.07, smoothstep(0.76, 0.97, rel)), show_own.y);
			// The foot of a tree lies in the lawn, the roots of the blossom tree are bark.
			vec3 low = finish.z > 0.0 ? bark : mix(ALBEDO, vec3(0.255, 0.560, 0.085), 0.8 * leaf);
			ALBEDO = mix(mix(bark, crown, green), low, foot * green);
			ALBEDO = mix(vegetation_season_tint_tree(vegetation_ground_hue(color.rgb, local_ground_color, 0.85 * green), green, season_local.x, evergreen, 0.0, autumn_tree), ALBEDO, show_own.y);
		}
		ALBEDO = vegetation_blossom(ALBEDO, bloom);
		ALBEDO = vegetation_blossom_tree(ALBEDO, bloom_kind, spring_tree.z, 0.0);
		EMISSION = vegetation_spring_light(ALBEDO, bloom_kind, green, season_local.x) * (1.0 - show_look);
		show_spring = vegetation_spring_light(vec3(1.0), bloom_kind, green, season_local.x) * show_look;
		// A broad canopy: snow settles on its upper half (the quad's top in UV).
		ALBEDO = vegetation_crown_snow(ALBEDO, 1.0 - UV.y * 1.3, season_local.y);
		ALPHA = color.a;
	}
	ALPHA_SCISSOR_THRESHOLD = 0.35;
	// A broad canopy receives daylight from above; avoid view-facing lighting changes.
	vec3 above = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	// Show Style: the round of the crown, so that the picture has the sun side and the shade side of the tree it stands for.
	vec3 round_ = vec3((UV.x * 2.0 - 1.0) * 0.8, 0.0, 0.6) + above * mix(0.75, -0.15, UV.y);
	NORMAL = normalize(mix(above, round_, show_look * step(0.5, show_own.y)));
	ROUGHNESS = 1.0;
	LIGHT_VERTEX = show_shade_point(VERTEX, NORMAL, show_own.y);
}
