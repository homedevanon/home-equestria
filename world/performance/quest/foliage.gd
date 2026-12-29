extends RefCounted
## Quest profile package: trees and plants near the player.
##
## Leaf cards: a real tree (inside the stand-in distance) is some thousands of camera-facing
## cards with a cut-out leaf picture, about eight deep. Each card is a discarded-or-kept test for
## every pixel it covers, and a tree next to the player covers a large part of the eye image. The
## headset leaves out four cards in ten, by the same per-card number the seasons use, and makes
## the rest 8 % larger: the crown keeps its outline and is about five cards deep.
##
## Leaf colour (leaf_lite): the second colour chain that made the rim highlight is gone, and the
## diffuse term is Lambert. Season colours, blossom and snow on the crown stay.
##
## Trunks, rocks and roots (terrain_contact): no normal map, no roughness map and no highlight,
## and plain trilinear filtering. They are matte bark and stone under cel lighting.
const LEAF_DROP := "0.40"
const LEAF_GROW := "1.08"

## leaf_vertex_colour: every input of the leaf colour chain (authored colours, the card's source
## normal, the ground hue under it, season, autumn, spring and blossom state) is the same over
## one card. The chain is worked out at the four corners of the card, not at each of its pixels
## (some five layers deep over a near crown). Same colours; the opacity mask, the leaf patches
## of a bare crown and the light stay per pixel.
const LEAF_VERTEX_EDITS := [
	["varying vec3 source_world_normal;",
		"varying vec3 source_world_normal;\nvarying vec4 quest_leaf_a;  // Quest leaf_vertex_colour: albedo, crown snow\nvarying vec4 quest_leaf_b;  // highlight, leaf green"],
	["	vec2 corner = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y * 2.0);",
		"""	{
		float q_top = pow(max((source_world_normal.y + gradient_height) * 0.5, 0.0), gradient_strength);
		vec3 q_albedo = mix(underside_color.rgb, leaf_color.rgb, q_top);
		float q_leaf_green = vegetation_green_mask(leaf_color.rgb);
		float q_source_green = vegetation_green_mask(q_albedo);
		float q_snow = vegetation_crown_snow_amount(source_world_normal.y, season_local.y);
		q_albedo = vegetation_ground_hue(q_albedo, local_ground_color, ground_hue_strength * q_leaf_green);
		q_albedo = vegetation_season_tint_tree(q_albedo, q_source_green, season_local.x, evergreen, card_vary, autumn_tree);
		q_albedo = vegetation_spring_young(q_albedo, q_leaf_green, season_local.x);
		q_albedo = show_tree(q_albedo, show_own, evergreen);
		q_albedo = vegetation_blossom(q_albedo, blossom_card);
		q_albedo = vegetation_blossom_tree(q_albedo, spring_card.x, spring_card.z, card_vary);
		if (leaf_amount < 0.999) q_albedo = vegetation_dead_leaves(q_albedo);
		vec3 q_high = vegetation_ground_hue(highlight_color.rgb, local_ground_color, ground_hue_strength * q_leaf_green);
		q_high = vegetation_season_tint_tree(q_high, vegetation_green_mask(highlight_color.rgb), season_local.x, evergreen, card_vary, autumn_tree);
		q_high = show_tree(q_high, show_own, evergreen);
		q_high = vegetation_blossom(q_high, blossom_card);
		q_high = vegetation_blossom_tree(q_high, spring_card.x, spring_card.z, card_vary);
		quest_leaf_a = vec4(season_snow_albedo(q_albedo, q_snow), q_snow);
		quest_leaf_b = vec4(q_high, q_leaf_green);
	}
	vec2 corner = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y * 2.0);"""],
	["""		float top_weight = pow(max((normalize(source_world_normal).y + gradient_height) * 0.5, 0.0), gradient_strength);
		ALBEDO = mix(underside_color.rgb, leaf_color.rgb, top_weight);
		float leaf_green = vegetation_green_mask(leaf_color.rgb);
		float source_green = vegetation_green_mask(ALBEDO);
		float snow = vegetation_crown_snow_amount(normalize(source_world_normal).y, season_local.y);
		ALBEDO = vegetation_ground_hue(ALBEDO, local_ground_color, ground_hue_strength * leaf_green);
		ALBEDO = vegetation_season_tint_tree(ALBEDO, source_green, season_local.x, evergreen, card_vary, autumn_tree);""",
		"""		// Quest leaf_vertex_colour: the chain below runs per card corner (vertex()).
		ALBEDO = quest_leaf_a.rgb;
		float snow = quest_leaf_a.a;
		float leaf_green = quest_leaf_b.a;
		vec3 highlight = quest_leaf_b.rgb;"""],
	["""		ALBEDO = vegetation_spring_young(ALBEDO, leaf_green, season_local.x);
		ALBEDO = show_tree(ALBEDO, show_own, evergreen);
		ALBEDO = vegetation_blossom(ALBEDO, blossom_card);
		ALBEDO = vegetation_blossom_tree(ALBEDO, spring_card.x, spring_card.z, card_vary);
		// The last leaves on a bare tree are dead brown ones.
		if (leaf_amount < 0.999) ALBEDO = vegetation_dead_leaves(ALBEDO);
		vec3 highlight = vegetation_ground_hue(highlight_color.rgb, local_ground_color, ground_hue_strength * leaf_green);
		highlight = vegetation_season_tint_tree(highlight, vegetation_green_mask(highlight_color.rgb), season_local.x, evergreen, card_vary, autumn_tree);
		highlight = show_tree(highlight, show_own, evergreen);
		highlight = vegetation_blossom(highlight, blossom_card);
		highlight = vegetation_blossom_tree(highlight, spring_card.x, spring_card.z, card_vary);
		ALBEDO = season_snow_albedo(ALBEDO, snow);""", ""],
]


static func shader_patches() -> Array:
	return [
		{"cut": "leaf_cards", "path": "res://world/terrain/kits/grassy_fields/leaves.gdshader", "edits": [
			["	card_vary = (fract(card_hash * 7.31) - 0.5) * 0.3;",
				"	if (fract(card_hash * 91.17) < %s) { leaf_kept = 0.0; twig_card = 0.0; }  // Quest: fewer leaf cards\n	card_vary = (fract(card_hash * 7.31) - 0.5) * 0.3;" % LEAF_DROP],
			["+ source_world_normal * inflate_cm) * billboard_scale * 0.01;",
				"+ source_world_normal * inflate_cm) * billboard_scale * 0.01 * %s;" % LEAF_GROW],
		]},
		{"cut": "leaf_lite", "path": "res://world/terrain/kits/grassy_fields/leaves.gdshader", "edits": [
			["render_mode cull_disabled, diffuse_burley, specular_disabled;", "render_mode cull_disabled, diffuse_lambert, specular_disabled;"],
			["		BACKLIGHT = (ALBEDO + highlight * fresnel * highlight_strength) * (1.0 - snow);", "		BACKLIGHT = ALBEDO * (1.0 - snow);  // Quest: no rim highlight"],
		]},
		{"cut": "leaf_vertex_colour", "path": "res://world/terrain/kits/grassy_fields/leaves.gdshader", "edits": LEAF_VERTEX_EDITS},
		{"cut": "contact_lite", "path": "res://world/terrain/kits/grassy_fields/terrain_contact.gdshader", "edits": [
			["render_mode diffuse_burley, specular_schlick_ggx;", "render_mode diffuse_lambert, specular_disabled;"],
			["uniform sampler2D color_texture : source_color, repeat_enable, filter_linear_mipmap_anisotropic;",
				"uniform sampler2D color_texture : source_color, repeat_enable, filter_linear_mipmap;"],
			["uniform sampler2D noise_texture : source_color, repeat_enable, filter_linear_mipmap_anisotropic;",
				"uniform sampler2D noise_texture : source_color, repeat_enable, filter_linear_mipmap;"],
			["	vec3 n = texture(normal_texture, UV).xyz * 2.0 - 1.0;", "	vec3 n = vec3(0.0, 0.0, 1.0);"],
			["	NORMAL_MAP = normalize(mix(ground_n, n, blend)) * 0.5 + 0.5;", "	// Quest: no normal map."],
			["	float local_roughness = mix(1.0, texture(orm_texture, UV).g, use_orm);", "	float local_roughness = 1.0;"],
		]},
	]
