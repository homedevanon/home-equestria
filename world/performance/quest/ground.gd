extends RefCounted
## Quest profile package: the near ground (cut "ground_quest", default on). Called by
## world/terrain/gaea_material.gd _quest_edits(): the ground shader is built at run time, so this
## is a text rewrite of that built shader, not a shader patch.
##
## On the headset the near ground was about half of the GPU frame (PC proxy, Radeon integrated GPU:
## 26 ms of 52 ms in the open view). Nearly all of it was fragment code. This rewrite replaces the
## whole fragment() with a short path and moves the broad values to the vertex shader:
##   - per pixel: the four control records (smooth path and grass edges, no 1 m steps), at most two
##     ground textures (the two ids with the largest share), one smooth height-weighted edge between
##     them, Lambert light, the interpolated vertex normal (no height reads per pixel);
##   - per vertex (the varyings below): the normal, the Terrain3D colour map, the macro variation,
##     the Gaea paint colour (from the mean colour of each paint texture), the land cover tints,
##     the season and climate values, the snow road verge and the shelter.
## Kept: biome colours, the land cover, season colour, snow, footprints, leaf litter, wet ground,
## puddles, the Cantertown limestone, the highland rock, mist and caps.
## What looks worse: the Gaea paint (rock, banks) and the desert show the ground texture's detail
## under their colour, not their own texture; no detiling rotation and no grass variety (the
## 12 m repeat of a ground texture can show); no normal maps; no puddle ripples, no snow glints;
## leaf litter has no single leaves; a third texture at a three-way corner takes the colour of the
## second.
## Off: --quest-off=ground_quest (PC proxy) or the switch file. The terrain_lite edits then apply.

const VERTEX_MARK := "\t// Convert model space to view space w/ skip_vertex_transform render mode"
const VARYING_MARK := "varying vec3 v_vertex;"
const RENDER_SHIPPED := "diffuse_burley,specular_schlick_ggx"
const RENDER_QUEST := "diffuse_lambert,specular_disabled"

const VARYINGS := """
// Quest ground (world/performance/quest/ground.gd): broad values, made once per vertex.
varying vec3 q_n;      // world normal from the height map
varying vec4 q_tint;   // rgb: colour map x macro variation x land cover tint; a: 1 = sand reads as stone
varying vec4 q_gaea;   // rgb: Gaea paint colour (x the same tints); a: its share
varying vec4 q_dry;    // desert and badlands: albedo = albedo x a + rgb x detail
varying vec4 q_m;      // x: cold-north share, y: season_live, z: natural share (auto mask), w: forest cover
varying vec4 q_s;      // x: snow amount, y: snow drift, z: snow left after roads/forest/crowns, w: wetness
varying vec4 q_l;      // x: leaf litter amount, y: broad litter patch, z: brown share, w: unused
varying vec2 q_x;      // x: wetness kept under shelter, y: rock share
"""

const VERTEX_TAIL := """	// Quest ground (world/performance/quest/ground.gd): the broad values, once per vertex.
	{
		float q_h = texelFetch(_height_maps, get_index_coord(start_pos, VERTEX_PASS), 0).r;
		float q_hx = texelFetch(_height_maps, get_index_coord(start_pos + vec2(1.0, 0.0), VERTEX_PASS), 0).r;
		float q_hz = texelFetch(_height_maps, get_index_coord(start_pos + vec2(0.0, 1.0), VERTEX_PASS), 0).r;
		q_n = normalize(vec3(q_h - q_hx, _vertex_spacing, q_h - q_hz));
		vec3 q_ruv = get_index_uv(UV2);
		vec4 q_cm = q_ruv.z > -1.0 ? textureLod(_color_maps, q_ruv, max(log2(scale * _vertex_density), 0.0)) : COLOR_MAP_DEF;
		vec3 q_macro = vec3(1.0);
		if (enable_macro_variation) {
			float q_n1 = textureLod(noise_texture, rotate_vec2(fma(UV, vec2(noise1_scale * .1), noise1_offset), vec2(cos(noise1_angle), sin(noise1_angle))), 0.0).r;
			float q_n2 = textureLod(noise_texture, UV * noise2_scale * .1, 0.0).r;
			q_macro = mix(macro_variation1, vec3(1.), q_n1) * mix(macro_variation2, vec3(1.), q_n2);
			q_macro = mix(vec3(1.0), q_macro, clamp(q_n.y + macro_variation_slope, 0., 1.));
		}
		// Shares of the control record at this vertex (the vertices sit on the control texels).
		int q_b = DECODE_BASE(control); int q_o = DECODE_OVER(control); float q_mw = DECODE_BLEND(control);
		float q_natural = mix(gaea_natural(q_b), gaea_natural(q_o), q_mw);
		float q_grass = mix((q_b == 0 || q_b == 2 || q_b == 17) ? 1.0 : 0.0, (q_o == 0 || q_o == 2 || q_o == 17) ? 1.0 : 0.0, q_mw);
		float q_green = mix((q_b == 0 || q_b == 2 || q_b == 10 || q_b == 17) ? 1.0 : 0.0, (q_o == 0 || q_o == 2 || q_o == 10 || q_o == 17) ? 1.0 : 0.0, q_mw);
		float q_rock = mix(gaea_rock(q_b), gaea_rock(q_o), q_mw);
		float q_bank = mix(q_b == 18 ? 1.0 : 0.0, q_o == 18 ? 1.0 : 0.0, q_mw);
		float q_dryid = mix((q_b == 8 || q_b == 9) ? 1.0 : 0.0, (q_o == 8 || q_o == 9) ? 1.0 : 0.0, q_mw);
		float q_forest = mix(season_forest_id(q_b), season_forest_id(q_o), q_mw);
		float q_road = mix(season_road_id(q_b), season_road_id(q_o), q_mw);
		float q_street = mix(q_b == 22 ? 1.0 : 0.0, q_o == 22 ? 1.0 : 0.0, q_mw);
		// Gaea paint (gaea_prepare and gaea_albedo, with the mean colour of each paint texture).
		vec4 q_style = vec4(0.0);
		if (gaea_enabled) q_style = textureLod(gaea_field, ((v_vertex.xz - gaea_origin) / gaea_cell + vec2(.5)) / gaea_samples, 0.0);
		q_style.r = max(q_style.r, smoothstep(.10, .40, 1.0 - q_n.y));
		float q_amount = q_style.a * q_natural;
		float q_auto = q_amount;
		float q_nat = max(q_natural, .001);
		q_style.r = clamp(max(q_style.r, q_rock / q_nat), 0.0, 1.0);
		q_style.b = clamp(q_bank / q_nat, 0.0, 1.0);
		float q_fav = gaea_grass_weight(v_vertex.xz) * q_grass / q_nat;
		if (gaea_original_grass) {
			q_amount *= 1.0 - q_fav * (1.0 - max(q_style.r, q_style.b));
			q_fav = 0.0;
		}
		vec3 q_ground = mix(surface_mean[0], surface_mean[1], smoothstep(0.0, 1.0, clamp(q_style.g * 3.0, 0.0, 1.0))) * vec3(.60, .82, .64);
		if (q_fav > .001) q_ground = mix(q_ground, surface_mean[gaea_grass_slot], min(q_fav, 1.0));
		vec3 q_bankc = mix(surface_mean[4], surface_mean[5], smoothstep(0.0, 1.0, broad_variation(v_vertex.xz / 85.0)));
		q_bankc *= mix(vec3(.94, .89, .81), vec3(.53, .58, .57), q_style.b);
		q_ground = mix(q_ground, q_bankc, q_style.b);
		vec3 q_paint = mix(q_ground, surface_mean[9] * vec3(.86, .91, .97), q_style.r) * (.93 + .10 * broad_variation(v_vertex.xz / 190.0));
		// Land cover (land_cover_albedo). Green ground is grass by id here, not by its colour.
		vec4 q_lc = textureLod(land_cover, (v_vertex.xz - land_cover_rect.xy) / max(land_cover_rect.zw, vec2(1.0)), 0.0) * land_cover_amount;
		float q_lcmask = land_cover_amount > 0.0 ? mix(q_auto, max(q_auto, q_dryid), clamp(q_lc.r + q_lc.g, 0.0, 1.0)) : 0.0;
		float q_keep = land_cover_keep(v_vertex.xz);
		float q_nb = broad_variation(v_vertex.xz / 140.0);
		float q_nf = broad_variation(v_vertex.xz / 37.0 + 5.3);
		float q_field = smoothstep(.30, .75, broad_variation(v_vertex.xz / 420.0 + 17.0) * .7 + q_nb * .3);
		float q_gr = q_green * (1.0 - q_style.r);
		vec3 q_lcmul = mix(vec3(1.0), mix(vec3(.86, .97, .84), vec3(1.14, 1.08, .74), q_field), q_gr * .8 * q_keep);
		q_lcmul *= mix(vec3(1.0), vec3(.46, .60, .48), q_lc.b * q_gr);
		q_lcmul *= mix(vec3(1.0), vec3(1.0, .98, 1.02), q_style.r * smoothstep(150.0, 650.0, v_vertex.y) * q_keep * (1.0 - max(q_lc.r, q_lc.g)));
		q_lcmul = mix(vec3(1.0), q_lcmul, q_lcmask);
		vec3 q_t = q_cm.rgb * q_macro;
		float q_r = q_lc.r > .004 ? q_lc.r : 0.0;
		float q_g = q_lc.g > .004 ? q_lc.g : 0.0;
		vec3 q_desert = mix(mix(vec3(.62, .43, .19), vec3(.74, .50, .21), smoothstep(.40, .70, q_nb * .7 + q_nf * .3)) * q_t, vec3(.58, .43, .27), q_style.r);
		vec3 q_earth = mix(vec3(.40, .16, .08), vec3(.52, .27, .13), q_nf) * q_t;
		float q_strata = sin(v_vertex.y * .21 + sin(v_vertex.y * .053) * 2.0 + q_nb * 2.5) * .5 + .5;
		vec3 q_band = mix(vec3(.50, .24, .12), vec3(.58, .34, .19), smoothstep(.3, .9, q_strata) * (.6 + .4 * q_nf));
		vec3 q_bad = mix(q_earth, mix(q_earth, q_band, smoothstep(.55, .85, q_style.r)), q_style.r);
		q_dry = vec4((q_desert * q_r * (1.0 - q_g) + q_bad * q_g) * q_lcmask, 1.0 - q_lcmask + q_lcmask * (1.0 - q_r) * (1.0 - q_g));
		float q_stone = v_vertex.y > 160.0 + 40.0 * sin(v_vertex.x * .006 + sin(v_vertex.z * .004) * 2.0) ? 1.0 : 0.0;
		q_tint = vec4(q_t * q_lcmul, q_stone);
		q_gaea = vec4(q_paint * q_cm.rgb * q_lcmul, q_amount);
		// Seasons: one climate read for all four channels.
		vec4 q_clim = vec4(1.0);
		float q_live = 1.0;
		if (season_climate_rect.z > 0.0) {
			q_clim = textureLod(season_climate_map, clamp((v_vertex.xz - season_climate_rect.xy) / season_climate_rect.zw, vec2(0.0), vec2(1.0)), 0.0);
			q_live = smoothstep(0.0, 0.08, q_clim.r + q_clim.g + q_clim.b + q_clim.a);
		}
		q_m = vec4(q_lc.a * q_gr * q_lcmask, q_live, q_auto, q_lc.b);
		float q_canopy = season_canopy(v_vertex.xz);
		vec4 q_snow = vec4(0.0, 0.0, 1.0, 0.0);
		if (season_snow_cover > .001) {
			q_snow.x = season_snow_cover * q_clim.r;
			q_snow.y = season_snow_drift(v_vertex.xz);
			// The road verge: the shipped shader's two rings of control reads, once per vertex.
			vec2 q_push = (vec2(broad_variation(v_vertex.xz * .7), broad_variation(v_vertex.xz * .7 + 31.7)) - .5) * 2.2 * _vertex_density;
			vec2 q_at = start_pos + q_push;
			float q_near = 1.2 * _vertex_density;
			float q_far = 2.6 * _vertex_density;
			float q_ra = season_road_texel(q_at + vec2(q_near, q_near)) + season_road_texel(q_at + vec2(-q_near, q_near))
				+ season_road_texel(q_at + vec2(q_near, -q_near)) + season_road_texel(q_at + vec2(-q_near, -q_near));
			float q_rb = season_road_texel(q_at + vec2(q_far, 0.0)) + season_road_texel(q_at - vec2(q_far, 0.0))
				+ season_road_texel(q_at + vec2(0.0, q_far)) + season_road_texel(q_at - vec2(0.0, q_far));
			float q_trodden = smoothstep(.14, .72, (q_road * 2.0 + q_ra + q_rb * .75) / 9.0);
			float q_clear = mix(mix(.85, .42, smoothstep(.5, .9, season_snow_cover)), .88, q_street);
			q_snow.z = 1.0 - max(q_trodden * q_clear, max(q_forest, q_canopy * .85));
		}
		q_snow.w = season_wetness > .001 ? season_wetness * q_clim.b : 0.0;
		q_s = q_snow;
		q_x = vec2(1.0 - .6 * max(q_forest, q_canopy), q_rock);
		q_l = vec4(0.0);
		if (season_leaf_litter > .001) {
			float q_under = max(clamp(q_forest * 2.0, 0.0, 1.0), q_canopy);
			q_l.x = season_leaf_litter * q_clim.g * mix(.2, 1.0, q_under) * (1.0 - .8 * q_road) * (1.0 - q_rock);
			q_l.y = broad_variation(v_vertex.xz / 3.0) * .6;
			q_l.z = max(smoothstep(.55, .95, season_leaf_turn), broad_variation(v_vertex.xz / 1.3) * .55);
		}
	}
"""

const FRAGMENT := """void fragment() {
	// Quest ground (world/performance/quest/ground.gd): the short path. The broad values come from
	// the vertex shader (q_* varyings); this reads the control records and at most two textures.
	const vec3 LUMA = vec3(.2126, .7152, .0722);
	// Local copies: varyings are not passed to functions here.
	float gaea_amount = q_gaea.a;
	float auto_mask = q_m.z;
	float forest_cover = q_m.w;
	float wet_ground = q_s.w;
	vec2 uv = UV;
	vec2 uv2 = UV2;  // a built-in cannot be passed to a function as it is
	vec3 region_uv = get_index_uv(uv2);
	vec2 index_id = floor(uv);
	vec2 weight = fract(uv);
	vec2 invert = 1.0 - weight;
	vec4 weights = vec4(invert.x * weight.y, weight.x * weight.y, weight.x * invert.y, invert.x * invert.y);
	vec3 base_ddx = dFdxCoarse(v_vertex);
	vec3 base_ddy = dFdyCoarse(v_vertex);
	float region_mip = log2(max(length(base_ddx.xz), length(base_ddy.xz)) * _vertex_density);
	float bias = mix(mipmap_bias, depth_blur + 1., smoothstep(0.0, 1.0, (v_vertex_xz_dist - bias_distance) * DIV_1024));
	base_ddx *= bias;
	base_ddy *= bias;

	// The four control records of this 1 m cell (one when a pixel is wider than a cell).
	ivec3 i3 = get_index_coord(index_id, FRAGMENT_PASS);
	uvec4 control = uvec4(floatBitsToUint(texelFetch(_control_maps, i3, 0).r));
	int n = 3;
	if (region_mip < 0.0 && region_uv.z > -1.0) {
		ivec3 i0; ivec3 i1; ivec3 i2;
		int last = int(_region_size) - 1;
		if (i3.z >= 0 && i3.x < last && i3.y < last) {
			i0 = i3 + ivec3(0, 1, 0); i1 = i3 + ivec3(1, 1, 0); i2 = i3 + ivec3(1, 0, 0);
		} else {
			i0 = get_index_coord(index_id + vec2(0.0, 1.0), FRAGMENT_PASS);
			i1 = get_index_coord(index_id + vec2(1.0, 1.0), FRAGMENT_PASS);
			i2 = get_index_coord(index_id + vec2(1.0, 0.0), FRAGMENT_PASS);
		}
		control.x = floatBitsToUint(texelFetch(_control_maps, i0, 0).r);
		control.y = floatBitsToUint(texelFetch(_control_maps, i1, 0).r);
		control.z = floatBitsToUint(texelFetch(_control_maps, i2, 0).r);
		n = weight.y >= .5 ? (weight.x >= .5 ? 1 : 0) : (weight.x >= .5 ? 2 : 3);
	} else {
		weights = vec4(0.0, 0.0, 0.0, 1.0);
	}
	ivec4 base = ivec4(control >> uvec4(27u) & uvec4(31u));
	ivec4 over = ivec4(control >> uvec4(22u) & uvec4(31u));
	vec4 mixw = vec4(control >> uvec4(14u) & uvec4(255u)) * DIV_255;
	// One grass: the light (2) and bright (17) grass read as the town's grass (0), as the shipped
	// ground does on lawns. Sand (8) high on the mountains reads as mountain stone (21).
	base *= ivec4(notEqual(base, ivec4(2))) * ivec4(notEqual(base, ivec4(17)));
	over *= ivec4(notEqual(over, ivec4(2))) * ivec4(notEqual(over, ivec4(17)));
	if (q_tint.a > .5) {
		base += ivec4(equal(base, ivec4(8))) * 13;
		over += ivec4(equal(over, ivec4(8))) * 13;
	}
	// The two textures: the main id of the nearest record, and the first other id around it.
	ivec4 dom = base + (over - base) * ivec4(greaterThanEqual(mixw, vec4(.5)));
	int id_a = dom[n];
	int id_b = dom.w != id_a ? dom.w : (dom.z != id_a ? dom.z : (dom.y != id_a ? dom.y : (dom.x != id_a ? dom.x : (base[n] != id_a ? base[n] : over[n]))));
	vec4 wb = weights * (1.0 - mixw);
	vec4 wo = weights * mixw;
	float share_a = dot(wb, vec4(equal(base, ivec4(id_a)))) + dot(wo, vec4(equal(over, ivec4(id_a))));
	float share_b = id_b == id_a ? 0.0 : dot(wb, vec4(equal(base, ivec4(id_b)))) + dot(wo, vec4(equal(over, ivec4(id_b))));
	float t = share_b / max(share_a + share_b, .0001);

	// Side projection on steep ground, as Terrain3D does it.
	vec3 n_w = normalize(q_n);
	vec2 p_uv = v_vertex.xz;
	vec2 p_dx = base_ddx.xz;
	vec2 p_dy = base_ddy.xz;
	if (enable_projection && n_w.y <= projection_threshold) {
		vec2 xz = round(normalize(-n_w.xz) * 1.3065629648763765);
		xz *= abs(xz.x) + abs(xz.y) > 1.5 ? 0.7071067811865475 : 1.0;
		xz = vec2(-xz.y, xz.x);
		p_uv = vec2(dot(v_vertex.xz, xz), -v_vertex.y);
		p_dx = vec2(dot(base_ddx.xz, xz), -base_ddx.y);
		p_dy = vec2(dot(base_ddy.xz, xz), -base_ddy.y);
	}
	float scale_a = _texture_uv_scale_array[id_a];
	vec4 alb_a = textureGrad(_texture_array_albedo, vec3(p_uv * scale_a, float(id_a)), p_dx * scale_a, p_dy * scale_a);
	vec3 col = alb_a.rgb * _texture_color_array[id_a].rgb;
	if (share_b > .001) {
		float scale_b = _texture_uv_scale_array[id_b];
		vec4 alb_b = textureGrad(_texture_array_albedo, vec3(p_uv * scale_b, float(id_b)), p_dx * scale_b, p_dy * scale_b);
		// A smooth edge that the higher texture (alpha = height) pushes a little, as Terrain3D's
		// height blend does. It stays 0 and 1 at the ends, so no seam.
		t = smoothstep(.1, .9, t + (alb_b.a - alb_a.a) * 2.0 * t * (1.0 - t));
		col = mix(col, alb_b.rgb * _texture_color_array[id_b].rgb, t);
	}
	float rough_base = clamp(texelFetch(_texture_array_normal, ivec3(0), 0).a + _texture_roughness_mod_array[id_a], 0., 1.);
	float roughness = rough_base;

	// Gaea paint and the dry land cover: their colour over this texture's own detail.
	float detail = 1.0;
	if (q_gaea.a > .001 || q_dry.a < .999) {
		vec3 mean_a = textureLod(_texture_array_albedo, vec3(.5, .5, float(id_a)), 14.0).rgb;
		detail = clamp(dot(alb_a.rgb, LUMA) / max(dot(mean_a, LUMA), .02), .4, 2.0);
	}
	ALBEDO = mix(col * q_tint.rgb, q_gaea.rgb * detail, q_gaea.a);
	if (q_m.x > .001) {
		vec3 cool = mix(vec3(dot(ALBEDO, LUMA)), ALBEDO, .55) * vec3(.90, 1.0, 1.08) * 1.12;
		ALBEDO = mix(ALBEDO, cool, q_m.x);
	}
	ALBEDO = ALBEDO * q_dry.a + q_dry.rgb * detail;
	if (highland_active) highland_belt(v_vertex, n_w, forest_cover, v_vertex_xz_dist, auto_mask, ALBEDO);

	// Seasons: green ground turns toward the season's colour (value kept).
	if (season_ground.a > .001) {
		vec3 s_chroma = ALBEDO / max(max(ALBEDO.r, max(ALBEDO.g, ALBEDO.b)), .0001);
		float s_green = smoothstep(.02, .18, s_chroma.g - s_chroma.r) * smoothstep(.02, .2, s_chroma.g - s_chroma.b);
		vec3 s_turned = season_ground.rgb * (dot(ALBEDO, LUMA) / max(dot(season_ground.rgb, LUMA), .00001));
		ALBEDO = mix(ALBEDO, s_turned, clamp(season_ground.a * s_green * q_m.y, 0.0, 1.0));
	}

	if (ct_fine_bank(v_vertex.xz)) discard;
	vec3 ct_skin;
	vec3 ct_facing;
	float ct_mix;
	ct_limestone(v_vertex, n_w, ct_skin, ct_facing, ct_mix);
	vec3 normal_w = n_w;
	if (ct_mix > .0) {
		ALBEDO = mix(ALBEDO, ct_skin * vec3(.937, .94, 1.016), ct_mix);
		normal_w = normalize(mix(n_w, ct_facing, ct_mix));
		roughness = mix(roughness, .854, ct_mix);
	}

	// Snow, footprints, leaf litter, wet ground and puddles.
	vec4 h_print = vec4(0.);
	float h_dust = 0.0;
	vec3 h_mapped = vec3(0.0, 1.0, 0.0);
	float h_depth = 0.0;
	if (highland_active && v_vertex_xz_dist < 7.5 && (season_snow_cover > .001 || v_vertex.y > 500.0)) {
		h_print = highland_imprint(v_vertex.xz);
	}
	bool s_probe = CAMERA_VISIBLE_LAYERS == SEASON_PROBE_LAYERS;
	float s_cover = 0.0;
	if (season_snow_cover > .001 && q_s.x > .001) {
		float s = q_s.x;
		float cover = smoothstep(.55, .85, n_w.y);
		if (s < .93) cover *= smoothstep(1.0 - s, 1.0 - s + mix(.1, .35, s), q_s.y + n_w.z * .35 * (1.0 - s) + s * .5);
		float trail = season_snow_trail(v_vertex.xz);
		s_cover = clamp(cover * (1.0 - trail * .85), 0.0, 1.0);
		if (h_print.a > .001) s_cover = mix(s_cover, s_cover / (1. - trail * .85), h_print.a);
		s_cover *= q_s.z;
		if (s_cover > .001) {
			vec3 s_snow = season_snow_albedo(ALBEDO, s_cover);
			s_snow *= mix(vec3(1.0), vec3(.93, .96, 1.02), smoothstep(.6, 1.0, s_cover) * clamp((1.0 - n_w.y) * 8.0, 0.0, 1.0));
			h_dust = s_cover;
			ALBEDO = s_snow * (1.0 - .12 * trail * (1. - h_print.a));
			roughness = mix(roughness, .82, s_cover);
		}
	}
	if (season_leaf_litter > .001 && !s_probe && q_l.x > .001) {
		float l_amount = q_l.x * (1.0 - s_cover);
		float l_mask = smoothstep(1.05 - l_amount, 1.25 - l_amount, q_l.y + broad_variation(v_vertex.xz / .7) * .4 + .25);
		if (l_mask > 0.0) {
			ALBEDO = mix(ALBEDO, mix(vec3(.74, .38, .09), vec3(.32, .2, .09), q_l.z) * .85, l_mask);
			roughness = mix(roughness, .9, l_mask);
		}
	}
	if (season_wetness > .001 && season_wet_surfaces && !s_probe) {
		season_wet(ALBEDO, roughness, q_s.w * q_x.x * (1.0 - s_cover));
		if (season_puddles && q_s.w >= .35) {
			float p_mask = season_puddle(v_vertex, n_w, wet_ground, v_vertex_xz_dist) * (1.0 - q_x.y) * (1.0 - s_cover);
			if (p_mask > .001) {
				ALBEDO = mix(ALBEDO, ALBEDO * .45 + vec3(.015, .02, .025), p_mask);
				roughness = mix(roughness, .04, p_mask);
			}
		}
	}

	// The highland rock, the snow cap and the mist, as on the shipped ground.
	if (highland_active && v_vertex.y > 125.0) {
		vec2 h_uv = ((v_vertex.xz - gaea_origin) / gaea_cell + vec2(.5)) / gaea_samples;
		highland_ground(v_vertex, n_w, h_uv, v_vertex_xz_dist, gaea_amount, true, h_print.a, ct_mix, ALBEDO, h_mapped, h_depth, roughness);
	} else if (!highland_active && v_vertex.y > 480.0) {
		float c_line = 700.0 + 30.0 * (sin(v_vertex.x * .004 + sin(v_vertex.z * .003) * 2.0) + sin(v_vertex.z * .005 + v_vertex.x * .001));
		float c_jit = (broad_variation(v_vertex.xz / 41.0) - .5) * .55 + (broad_variation(v_vertex.xz / 11.0 + 3.7) - .5) * .30;
		float c_cover = clamp(smoothstep(c_line - 70.0, c_line + 90.0, v_vertex.y + c_jit * 110.0) * smoothstep(.26, .74, n_w.y + c_jit * .24), 0.0, 1.0);
		vec3 c_snow = season_snow_albedo(vec3(.92, .94, .98), 1.0) * mix(vec3(1.0), vec3(.88, .93, 1.04), clamp((1.0 - n_w.y) * 3.5, 0.0, 1.0));
		ALBEDO = mix(ALBEDO, c_snow, c_cover);
		roughness = mix(roughness, .82, c_cover);
	}
	if (h_print.a > .001) {
		h_dust = max(h_dust, highland_cap(v_vertex, n_w));
		vec2 h_rg = h_mapped.xz;
		highland_press(h_print, h_dust, ALBEDO, h_rg, h_depth, roughness);
	}
	if (highland_active && !s_probe) highland_air(v_vertex, CAMERA_POSITION_WORLD, ALBEDO, EMISSION);

	NORMAL = mat3(VIEW_MATRIX) * normal_w;
	ROUGHNESS = roughness;
	SPECULAR = 1. - rough_base;
}
"""


## The built ground shader with the Quest fragment, or the source unchanged (and a warning) when
## the shader no longer has the expected layout.
static func rewrite(source: String) -> String:
	var v_start := source.find("void vertex() {")
	var f_start := source.rfind("void fragment() {")
	var v_end := source.find("\n}\n", v_start) + 3 if v_start >= 0 else -1
	if v_start < 0 or f_start < 0 or v_end < 3 or v_end > f_start or source.count(VARYING_MARK) != 1:
		push_warning("[quest] ground shader layout changed: ground_quest not applied")
		return source
	var vertex := source.substr(v_start, v_end - v_start)
	if vertex.count(VERTEX_MARK) != 1 or not vertex.contains("uint control = ") or not vertex.contains("vec2 start_pos"):
		push_warning("[quest] ground vertex() changed: ground_quest not applied")
		return source
	vertex = vertex.replace(VERTEX_MARK, VERTEX_TAIL + VERTEX_MARK)
	# vertex() moves to just before fragment(): it calls the helpers that are defined after it.
	var head := source.substr(0, v_start) + source.substr(v_end, f_start - v_end)
	head = head.replace(VARYING_MARK, VARYING_MARK + VARYINGS).replace(RENDER_SHIPPED, RENDER_QUEST)
	print("[quest] ground shader: short path (ground_quest)")
	return head + vertex + "\n" + FRAGMENT
