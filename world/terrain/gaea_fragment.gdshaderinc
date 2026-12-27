
	// Grass without the 12 m repeat grid (gaea_surface t3d_untiled), on fully grassy ground only so
	// path edges keep their height blend.
	// Always the town's grass (0) here, whatever grass the control names: the town's paint and the
	// rebuilt ground name different grasses, and their edge showed as a line (Anon 2026-11-30). The
	// grass variety below mixes the others back in by broad noise.
	if (gaea_grass_id>=0 && gaea_grass_share>.85) {
		float gs=_texture_uv_scale_array[0];
		vec2 guv=v_vertex.xz*gs;
		vec3 g=t3d_untiled(0,guv,dFdx(guv),dFdy(guv))*_texture_color_array[0].rgb;
		ALBEDO=mix(ALBEDO,g*color_map.rgb*macrov,smoothstep(.85,1.0,gaea_grass_share));
	}
	if (gaea_amount>.001) {
		ALBEDO=mix(ALBEDO,gaea_albedo(v_vertex,w_normal,gaea_style,gaea_favorite)*color_map.rgb,gaea_amount);
	}

	// Grass variety (Anon 2026-11-30: the Horseville grass on the whole island, "it just needs to
	// be varied"). Broad patches of the light and the bright grass, then a tint: lush and cool on
	// low flats, drier and olive up the hills and on slopes. Grass only, never on rock. Set
	// GV_STRENGTH to 0.0 to remove it.
	{
		const float GV_STRENGTH = 1.0;
		float gv_on = GV_STRENGTH * clamp(gaea_grass_share, 0.0, 1.0) * (1.0 - clamp(gaea_style.r, 0.0, 1.0));
		if (gv_on > .01) {
			float gv_a = broad_variation(v_vertex.xz / 650.0) * .6 + broad_variation(v_vertex.xz / 170.0 + 11.3) * .4;
			float gv_b = broad_variation(v_vertex.xz / 1300.0 + 43.1);
			if (gaea_grass_id >= 0 && gaea_grass_share > .85 && v_vertex_xz_dist < 2500.0) {
				// Light (2) or bright (17) grass by a second broad noise, blended softly where they
				// meet (a hard switch drew a sharp curved line); both are read only in that band.
				float gv_mix = smoothstep(.52, .78, gv_a) * .6 * smoothstep(.85, 1.0, gaea_grass_share);
				if (gv_mix > .01) {
					float gv_w = smoothstep(.4, .6, gv_b);
					vec2 gv_uv = v_vertex.xz * _texture_uv_scale_array[2];
					vec2 gv_dx = dFdx(gv_uv); vec2 gv_dy = dFdy(gv_uv);
					vec3 gv_g = vec3(0.0);
					if (gv_w < .999) gv_g += (1.0 - gv_w) * t3d_untiled(2, gv_uv, gv_dx, gv_dy) * _texture_color_array[2].rgb;
					if (gv_w > .001) gv_g += gv_w * t3d_untiled(17, gv_uv, gv_dx, gv_dy) * _texture_color_array[17].rgb;
					ALBEDO = mix(ALBEDO, gv_g * color_map.rgb * macrov, gv_mix * gv_on);
				}
			}
			float gv_high = smoothstep(70.0, 330.0, v_vertex.y + (gv_a - .5) * 140.0);
			float gv_slope = smoothstep(.05, .28, 1.0 - normalize(w_normal).y);
			float gv_dry = clamp(max(gv_high, gv_slope * .75) + (gv_b - .5) * .6, 0.0, 1.0);
			vec3 gv_tint = mix(vec3(.90, 1.05, .86), vec3(1.12, 1.0, .72), gv_dry);
			vec3 gv_luma = vec3(.2126, .7152, .0722);
			vec3 gv_t = ALBEDO * gv_tint;
			gv_t *= dot(ALBEDO, gv_luma) * mix(1.04, .96, gv_dry) / max(dot(gv_t, gv_luma), .0001);
			ALBEDO = mix(ALBEDO, gv_t, gv_on);
		}
	}

	// Auto material (gaea_surface auto_albedo): over the natural ground only, when the texture lab
	// turns it on. Roads, towns and painted paths keep their own textures.
	if (auto_enabled && gaea_auto_mask > .001 && (!highland_active || v_vertex.y < 571.0)) {
		ALBEDO = mix(ALBEDO, auto_albedo(v_vertex, w_normal, v_vertex_xz_dist) * color_map.rgb, gaea_auto_mask);
	}

	// Land cover (gaea_surface land_cover_albedo): desert, badlands, forest and cold north from the
	// global map, meadow patches and lavender high rock. Natural ground only, as the auto material.
	// The map and the derivatives are read outside the branch (mipmaps need them).
	{
		vec4 lc = land_cover_at(v_vertex.xz);
		gaea_woodland = max(gaea_woodland, lc.b * gaea_auto_mask * land_cover_keep(v_vertex.xz));
		vec2 lc_dx = dFdx(v_vertex.xz); vec2 lc_dy = dFdy(v_vertex.xz);
		// Desert and badlands also take the painted sand and desert dirt (the south's tan ground);
		// the green looks stay on natural ground. Roads, town dirt and gravel are never touched.
		float lc_mask = mix(gaea_auto_mask, max(gaea_auto_mask, gaea_dry_share), clamp(lc.r + lc.g, 0.0, 1.0));
		if (land_cover_amount > 0.0 && lc_mask > .001) {
			vec3 lc_col = land_cover_albedo(ALBEDO, lc, v_vertex, clamp(gaea_style.r, 0.0, 1.0), color_map.rgb * macrov, lc_dx, lc_dy);
			ALBEDO = mix(ALBEDO, lc_col, lc_mask);
		}
		if (highland_active) highland_belt(v_vertex,normalize(w_normal),lc.b,v_vertex_xz_dist,gaea_auto_mask,ALBEDO);
	}

	// Seasons: green ground turns toward the season's colour (value kept). The uniforms and the
	// shared functions come from res://world/seasons/season.gdshaderinc (via gaea_surface).
	{
		vec3 s_luma = vec3(.2126, .7152, .0722);
		vec3 s_chroma = ALBEDO / max(max(ALBEDO.r, max(ALBEDO.g, ALBEDO.b)), .0001);
		float s_green = smoothstep(.02, .18, s_chroma.g - s_chroma.r) * smoothstep(.02, .2, s_chroma.g - s_chroma.b);
		vec3 s_turned = season_ground.rgb * (dot(ALBEDO, s_luma) / max(dot(season_ground.rgb, s_luma), .00001));
		ALBEDO = mix(ALBEDO, s_turned, clamp(season_ground.a * s_green * (season_ground.a > .001 ? season_live(v_vertex.xz) : 1.0), 0.0, 1.0));
	}

	// Moss, duff and broken slivers of bark. Broad irregular pools of reflected
	// skylight separate layers under the crowns even in fully shaded forest.
	if (highland_active && highland_fine && gaea_woodland > .01 && v_vertex_xz_dist < 90.) {
		float cover = min(gaea_woodland*1.42,1.)*(1.-smoothstep(52.,90.,v_vertex_xz_dist));
		vec2 loc = v_vertex.xz;
		vec4 floor_s = texture(highland_layers, vec3(loc*.37,2.));
		vec4 soil = texture(highland_layers, vec3(mat2(vec2(.047,.084),vec2(-.084,.047))*loc,2.));
		float moss = smoothstep(.22,.75,soil.g*.92+floor_s.g*.28-.09);
		vec3 duff = mix(vec3(.118,.074,.049),vec3(.127,.193,.075),moss);
		duff *= clamp(.16 + 1.38*floor_s.r + .33*soil.g,.19,1.75);
		ALBEDO = mix(ALBEDO,duff,cover*.84);
		mat.normal_rough.xz = mix(mat.normal_rough.xz, (floor_s.ba-.5)*1.34,cover);
		mat.normal_map_depth = mix(mat.normal_map_depth,.82,cover);
		if (CAMERA_VISIBLE_LAYERS != SEASON_PROBE_LAYERS) EMISSION += duff * cover * (.05 + .13*sky_daylight) * (1.-season_snow_cover*.78);
	}

	// Spring flower drifts beyond the grass (125 m): the meadow keeps the drifts' colour bands to
	// the horizon (season.gdshaderinc). Not in the orthographic ground-colour probe the grass
	// reads, or every blade near the eye would take the tint. LOOK_SPRING_GROUND = 0.0 removes it.
	if (season_spring > .0005 && LOOK_SPRING_GROUND > 0.0 && PROJECTION_MATRIX[3][3] < .5 && v_vertex_xz_dist > 60.0) {
		vec3 f_chroma = ALBEDO / max(max(ALBEDO.r, max(ALBEDO.g, ALBEDO.b)), .0001);
		float f_green = smoothstep(.02, .18, f_chroma.g - f_chroma.r) * smoothstep(.02, .2, f_chroma.g - f_chroma.b);
		float f_on = LOOK_SPRING_GROUND * season_flower_bloom() * smoothstep(60.0, 125.0, v_vertex_xz_dist) * season_flower_drift(v_vertex.xz) * f_green * season_live(v_vertex.xz);
		if (f_on > .001) ALBEDO = mix(ALBEDO, season_flower_palette(int(season_flower_pick(v_vertex.xz) * 8.0)), f_on);
	}

	// The cliff surface belongs beneath seasonal cover, mud and footprints.
	// The high-resolution spring patch has exactly the same world transform.
	if (ct_fine_bank(v_vertex.xz)) discard;
	vec3 ct_skin;
	vec3 ct_facing;
	float ct_mix;
	ct_limestone(v_vertex,normalize(w_normal),ct_skin,ct_facing,ct_mix);
	if (ct_mix>.0) {
		ALBEDO = mix(ALBEDO,ct_skin*vec3(.937,.94,1.016),ct_mix);
		NORMAL = normalize(mix(NORMAL, mat3(VIEW_MATRIX)*ct_facing, ct_mix));
		mat.normal_map_depth *= 1.-ct_mix;
		roughness = mix(roughness,.854,ct_mix);
		mat.normal_rough.a = mix(mat.normal_rough.a,.82,ct_mix);
	}

	// Ground seasons (W2-SEAS-B 2026-11-08): snow that settles where it can lie (season_snow_on:
	// up-facing x climate x drifts x cover, minus trodden trails), but not on trodden roads (2 m
	// past their edge too), the forest floor or under tree crowns; leaf litter under trees; rain-
	// wet ground and puddles. A dry, snowless, leafless pixel pays these three uniform tests only.
	vec4 h_print = vec4(0.);
	float h_dust = 0.0;
	if (highland_active && v_vertex_xz_dist < 7.5 && (season_snow_cover > .001 || v_vertex.y > 500.0)) {
		h_print = highland_imprint(v_vertex.xz);
	}
	if (season_snow_cover > .001 || season_leaf_litter > .001 || season_wetness > .001) {
		vec3 s_n = normalize(w_normal);
		float s_road = 0.0; float s_forest = 0.0; float s_rock = 0.0; float s_street = 0.0;
		for (int si = 0; si < 4; si++) {
			float sw = bilerp ? weights[si] : (si == 3 ? 1.0 : 0.0);
			if (sw <= 0.0) continue;
			uint sc = control[si];
			int sb = DECODE_BASE(sc); int so = DECODE_OVER(sc); float sm = DECODE_BLEND(sc);
			s_road += sw * mix(season_road_id(sb), season_road_id(so), sm);
			s_street += sw * mix(sb == 22 ? 1.0 : 0.0, so == 22 ? 1.0 : 0.0, sm);
			s_forest += sw * mix(season_forest_id(sb), season_forest_id(so), sm);
			s_rock += sw * mix(gaea_rock(sb), gaea_rock(so), sm);
		}
		float s_canopy = season_canopy(v_vertex.xz);
		bool s_probe = CAMERA_VISIBLE_LAYERS == SEASON_PROBE_LAYERS;
		float s_cover = 0.0;
		if (season_snow_cover > .001) {
			s_cover = season_snow_on(s_n, v_vertex);
			if (h_print.a > .001) {
				// Undo the broad depression before applying a close sole.
				float h_wide = season_snow_trail(v_vertex.xz);
				s_cover = mix(s_cover, s_cover / (1. - h_wide*.85), h_print.a);
			}
			if (s_cover > .001) {
				// The 2 m road verge needs four more control reads: only where snow would lie,
				// and only within 250 m (farther, a 2 m strip is a pixel or two).
				float s_trodden = s_road;
				if (v_vertex_xz_dist < 250.0) {
					// Look 2026-11-10 (dev: "the snow is still square around the roads, like it's
					// pixelated"): the road paint is a 1 m grid, and the snow's edge followed its
					// steps. Now the edge is read on two rings of four points around a centre that
					// noise pushes about, and blended: a soft line that wanders, as drifted snow does.
					// Old rule: four reads at 2 m, s_trodden = max(s_road, half their sum).
					vec2 s_push = (vec2(broad_variation(v_vertex.xz * .7), broad_variation(v_vertex.xz * .7 + 31.7)) - .5) * 2.2 * _vertex_density;
					vec2 s_at = uv + s_push;
					float s_near = 1.2 * _vertex_density;
					float s_far = 2.6 * _vertex_density;
					float s_ring_a = season_road_texel(s_at + vec2(s_near, s_near)) + season_road_texel(s_at + vec2(-s_near, s_near))
						+ season_road_texel(s_at + vec2(s_near, -s_near)) + season_road_texel(s_at + vec2(-s_near, -s_near));
					float s_ring_b = season_road_texel(s_at + vec2(s_far, 0.0)) + season_road_texel(s_at - vec2(s_far, 0.0))
						+ season_road_texel(s_at + vec2(0.0, s_far)) + season_road_texel(s_at - vec2(0.0, s_far));
					float s_soft = (s_road * 2.0 + s_ring_a + s_ring_b * .75) / 9.0;
					s_trodden = smoothstep(.14, .72, s_soft);
				}
				// Look 2026-11-10: in deep winter the roads are trodden snow, not bare strips (a light
				// dusting still leaves them clear). Old rule: s_trodden * .85 at every depth.
				float s_road_clear = mix(.85, .42, smoothstep(.5, .9, season_snow_cover));
				// The town's streets and squares (texture 22) are swept, not just trodden (play test 2026-11-16:
				// "The town streets should be visible in Winter, similar to how dirt roads are"): their pale
				// sage under trodden snow read as plain snow, so they keep most of their own colour at any depth.
				s_road_clear = mix(s_road_clear, .88, s_street);
				s_cover *= 1.0 - max(s_trodden * s_road_clear, max(s_forest, s_canopy * .85));
			}
			s_cover = winter_ground(v_vertex.xz, s_cover);
			if (s_cover > .001) {
				// Deep drifts: bright, a cold blue on their sloped flanks, softer bumps; trodden
				// snow a little greyer.
				vec3 s_snow = season_snow_albedo(ALBEDO, s_cover);
				float s_deep = smoothstep(.6, 1.0, s_cover);
				s_snow *= mix(vec3(1.0), vec3(.93, .96, 1.02), s_deep * clamp((1.0 - s_n.y) * 8.0, 0.0, 1.0));
				h_dust = s_cover;
				ALBEDO = s_snow * (1.0 - .12 * season_snow_trail(v_vertex.xz) * (1.-h_print.a));
				roughness = mix(roughness, .82, s_cover);
				// Look 2026-11-10: scattered crystals that catch the sun or the moon, near the eye only
				// (farther they would shimmer). Remove this block to go back to matte snow.
				if (v_vertex_xz_dist < 30.0) {
					vec2 g_cell = floor(v_vertex.xz * 28.0);
					float g_hash = fract(sin(dot(g_cell, vec2(12.9898, 78.233))) * 43758.5453);
					roughness = mix(roughness, .06, step(.985, g_hash) * s_cover * (1.0 - v_vertex_xz_dist / 30.0));
				}
				mat.normal_rough.xz *= 1.0 - .7 * s_cover;
				mat.normal_map_depth *= 1.0 - .6 * s_cover;
			}
		}
		if (season_leaf_litter > .001 && !s_probe) {
			// Fallen leaves: thick under crowns and on the forest floor, a few blown over open
			// ground, none on rock, thinner on roads, buried by snow. Deciduous share = climate G.
			float l_under = max(clamp(s_forest * 2.0, 0.0, 1.0), s_canopy);
			float l_amount = season_leaf_litter * season_climate(v_vertex.xz, 1) * mix(.2, 1.0, l_under)
				* (1.0 - .8 * s_road) * (1.0 - s_cover) * (1.0 - s_rock);
			if (l_amount > .001) {
				float l_patch = broad_variation(v_vertex.xz / 3.0) * .6 + broad_variation(v_vertex.xz / .7) * .4;
				// A ragged edge at the size of a leaf, so a patch ends in scattered leaves and not
				// in a painted outline (dev 2026-11-10: the litter was two flat colours).
				// Far away a leaf is smaller than a pixel: there the detail fades to its average,
				// or it would shimmer as the eye moves.
				float l_near = 1.0 - smoothstep(.04, .12, max(fwidth(v_vertex.x), fwidth(v_vertex.z)));
				// Perf 2026-11-11, same picture: far away (l_near 0) the leaf detail is its average
				// and is not read; where no litter shows (l_mask 0) its colour is not worked out.
				float l_leaf = l_near > 0.0 ? mix(.5, broad_variation(v_vertex.xz / .11), l_near) : .5;
				float l_mask = smoothstep(1.05 - l_amount, 1.25 - l_amount, l_patch + .25 + (l_leaf - .5) * .22);
				if (l_mask > 0.0) {
					// Leaf by leaf: gold, orange, red and brown, more brown as the season ends.
					vec3 l_bright = vec3(.74, .38, .09);
					if (l_near > 0.0) {
						float l_pick = broad_variation(v_vertex.xz / .16 + vec2(31.7, 12.3));
						vec3 l_one = l_pick < .4 ? vec3(.80, .55, .12) : (l_pick < .75 ? vec3(.78, .33, .07) : vec3(.55, .14, .08));
						l_bright = mix(l_bright, l_one, l_near);
					}
					float l_brown = max(smoothstep(.55, .95, season_leaf_turn), broad_variation(v_vertex.xz / 1.3) * .55);
					vec3 l_col = mix(l_bright, vec3(.32, .2, .09), l_brown) * mix(.7, 1.0, l_leaf);
					ALBEDO = mix(ALBEDO, l_col, l_mask);
					roughness = mix(roughness, .9, l_mask);
				}
			}
		}
		if (season_wetness > .001 && season_wet_surfaces && !s_probe) {
			// Rain-wet ground: darker and smoother; less under shelter and none on snow. Puddles on
			// flat ground (season_puddle = the footstep splash formula), mirror-smooth, ringed
			// while it rains; not on rock or snow.
			float w_ground = season_wet_amount(v_vertex);
			float w_amount = w_ground * (1.0 - s_cover) * (1.0 - .6 * max(s_forest, s_canopy));
			season_wet(ALBEDO, roughness, w_amount);
			if (season_puddles && w_ground >= .35) {
				float p_mask = season_puddle(v_vertex, s_n, w_ground, v_vertex_xz_dist) * (1.0 - s_rock) * (1.0 - s_cover);
				if (p_mask > .001) {
					// Keep the bottom visible. The reflected sky grows toward the
					// horizon and breaks up on the lit side of a passing ring.
					vec2 p_ripple = season_rain > .01 ? season_ripples(v_vertex.xz, TIME) * season_rain : vec2(0.0);
					vec3 p_view = normalize(INV_VIEW_MATRIX[3].xyz - v_vertex);
					float p_dot = clamp(p_view.y + dot(p_ripple, p_view.xz), 0., 1.);
					float glancing = (1. - p_dot) * (1. - p_dot);
					float crest = max(dot(p_ripple, vec2(.68, -.73)), 0.);
					float edge = 4. * p_mask * (1. - p_mask);
					ALBEDO = mix(ALBEDO, ALBEDO * .44 + vec3(.01, .017, .026), p_mask);
					vec3 sky_tint = mix(vec3(.20, .36, .54), vec3(.28, .36, .44), season_rain);
					EMISSION += (sky_tint * (.034 + .43 * glancing) + crest * .34 + edge * .018)
							* p_mask * (.045 + .955 * sky_daylight);
					roughness = mix(roughness, .055, p_mask);
					mat.normal_rough.xz = mix(mat.normal_rough.xz, p_ripple, p_mask);
					mat.normal_rough.y = mix(mat.normal_rough.y, 1.0, p_mask);
				}
			}
		}
	}

	// The distant clipmap uses the same rock planes and lee snow.
	if (highland_active && v_vertex.y > 125.0) {
		vec2 h_uv = ((v_vertex.xz - gaea_origin) / gaea_cell + vec2(.5)) / gaea_samples;
		vec3 h_normal = mat.normal_rough.xyz;
		highland_ground(v_vertex, normalize(w_normal), h_uv, v_vertex_xz_dist, gaea_amount, true, h_print.a, ct_mix,
						ALBEDO, h_normal, mat.normal_map_depth, roughness);
		mat.normal_rough.xyz = h_normal;
	} else if (!highland_active && v_vertex.y > 480.0) {
		vec3 c_world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float c_line = 700.0 + 30.0 * (sin(c_world.x * .004 + sin(c_world.z * .003) * 2.0) + sin(c_world.z * .005 + c_world.x * .001));
		// Look 2026-12-04 (Anon on Everhoof: "fix the textures of the snow; it's very blocky"): the cap
		// was one flat white with a hard slope rule, so on terraced slopes it lay in straight blocky bands.
		// Now two noise scales move the line and the slope limit (drifts and gaps, not bands), the blend
		// is wider, steep flanks go a cold blue, and the rock's texture detail is smoothed under it.
		float c_jit = (broad_variation(c_world.xz / 41.0) - .5) * .55 + (broad_variation(c_world.xz / 11.0 + 3.7) - .5) * .30;
		float c_up = normalize(w_normal).y;
		float c_cover = smoothstep(c_line - 70.0, c_line + 90.0, c_world.y + c_jit * 110.0)
			* smoothstep(.26, .74, c_up + c_jit * .24);
		c_cover = clamp(c_cover, 0.0, 1.0);
		vec3 c_snow = season_snow_albedo(vec3(.92, .94, .98), 1.0) * mix(vec3(1.0), vec3(.88, .93, 1.04), clamp((1.0 - c_up) * 3.5, 0.0, 1.0));
		ALBEDO = mix(ALBEDO, c_snow, c_cover);
		roughness = mix(roughness, .82, c_cover);
		mat.normal_rough.xz *= 1.0 - .65 * c_cover;
		mat.normal_map_depth *= 1.0 - .55 * c_cover;
	}

	if (h_print.a > .001) {
		h_dust = max(h_dust,highland_cap(v_vertex,normalize(w_normal)));
		vec2 h_rg = mat.normal_rough.xz;
		highland_press(h_print,h_dust,ALBEDO,h_rg,mat.normal_map_depth,roughness);
		mat.normal_rough.xz = h_rg;
	}
	// Break up the lip of moved powder at walking distance. The blue cut
	// shades the cold inside of the trench and the outer bank catches light.
	if (winter_paths_rect.z > 0. && season_snow_cover > .01 && v_vertex_xz_dist < 26.) {
		vec2 uv_path = (v_vertex.xz - winter_paths_rect.xy) / winter_paths_rect.zw;
		vec2 work = textureLod(winter_paths_map, uv_path, .0).rg;
		if (max(work.r,work.g) > .008) {
			vec2 dx = vec2(.14 / winter_paths_rect.z, .0);
			vec2 dz = dx.yx;
			vec2 along = textureLod(winter_paths_map, uv_path+dx,.0).rg - textureLod(winter_paths_map, uv_path-dx,.0).rg;
			vec2 across = textureLod(winter_paths_map, uv_path+dz,.0).rg - textureLod(winter_paths_map, uv_path-dz,.0).rg;
			vec2 tilt = vec2(along.r-along.g, across.r-across.g);
			float fade = (1. - smoothstep(16., 26., v_vertex_xz_dist)) * smoothstep(.03, .42, season_snow_cover);
			float slope = min(1., length(tilt));
			float lip = clamp(work.g * 3.8, .0, 1.);
			float inside = slope * smoothstep(.03,.31,work.r);
			float ice_wash = min(.9, work.r) * smoothstep(.64, .94, work.r);
			ALBEDO *= mix(vec3(1.), vec3(1.) - vec3(.37,.29,.17)*inside + vec3(.15,.135,.096)*lip -
				vec3(.15,.148,.09)*ice_wash, fade);
			mat.normal_rough.xz += tilt * (.51 * fade);
			mat.normal_map_depth = mix(mat.normal_map_depth,.96,slope * fade);
			roughness = mix(roughness,.535,fade*ice_wash);
		}
	}
	// The grass probe reads the ground from 1.5 km overhead. Baking its
	// line-of-sight mist into local blade colour turns the meadow blue.
	if (highland_active && CAMERA_VISIBLE_LAYERS != SEASON_PROBE_LAYERS)
		highland_air(v_vertex,CAMERA_POSITION_WORLD,ALBEDO,EMISSION);
	// Cloud shadows (look 2026-11-10): soft patches of shade that drift with the clouds, so the
	// far land is never one flat sheet of light. Ground only for now.
	if (look_cloud_shadow > .005) {
		vec2 c_p = v_vertex.xz + sky_cloud_offset;
		float c_n = .65 * broad_variation(c_p / 420.0) + .35 * broad_variation(c_p / 130.0 + 7.3);
		float c_cov = clamp(sky_cloud_shape.x, 0.0, 1.0);
		float c_shade = smoothstep(1.0 - c_cov - .05, 1.0 - c_cov + .22, c_n) * look_cloud_shadow;
		ALBEDO *= mix(vec3(1.0), vec3(.60, .66, .80), c_shade);
	}
