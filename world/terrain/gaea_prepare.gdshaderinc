
	vec4 gaea_style=vec4(0.0);
	float gaea_grass_share=0.0;int gaea_grass_id=-1;
	float gaea_amount=0.0;
	float gaea_favorite=0.0;
	float gaea_auto_mask=0.0;  // natural ground in the authored coverage, for the auto material
	float gaea_woodland=0.0;
	float gaea_dry_share=0.0;  // painted sand (8) and desert dirt (9): the land cover's desert/badlands reach it too
	if (gaea_enabled) {
		vec2 guv=((v_vertex.xz-gaea_origin)/gaea_cell+vec2(.5))/gaea_samples;
		gaea_style=textureLod(gaea_field,guv,0.0);
		int gb = DECODE_BASE(control.w);
		int go = DECODE_OVER(control.w);
		gaea_grass_id = (gb==0 || gb==2 || gb==17) ? gb : ((go==0 || go==2 || go==17) ? go : -1);
		gaea_style.r = max(gaea_style.r, smoothstep(.10, .40, 1.0 - normalize(w_normal).y));

		// Native streets and grass inside the unpainted part of the Gaea map.
		// Keep every painted corner and the original blend, including the pale
		// paving (22). None of these IDs contributes rock, bank, duff or desert.
		const uint grass_ids = 0x00020005u; // 0, 2, 17
		const uint town_ids = 0x00420037u;  // grass plus roads 1, 4, 5, 22
		uvec4 base_bit = uvec4(1u) << (control >> uvec4(27u));
		uvec4 over_bit = uvec4(1u) << ((control >> uvec4(22u)) & uvec4(31u));
		uvec4 pair_bits = base_bit | over_bit;
		uint used_ids = pair_bits.x | pair_bits.y | pair_bits.z | pair_bits.w;
		if (gaea_original_grass && gaea_style.a == 0.0 && (used_ids & town_ids) == used_ids) {
			vec4 base_grass = vec4(notEqual(base_bit & uvec4(grass_ids), uvec4(0u)));
			vec4 over_grass = vec4(notEqual(over_bit & uvec4(grass_ids), uvec4(0u)));
			vec4 painted = vec4((control >> uvec4(14u)) & uvec4(255u)) / 255.0;
			vec4 turf = mix(base_grass, over_grass, painted);
			gaea_grass_share = bilerp ? weights.x * turf.x + weights.y * turf.y
				+ weights.z * turf.z + weights.w * turf.w : turf.w;
			gaea_style.b = 0.0;
		} else {
			float natural=0.0;float rock_weight=0.0;float bank_weight=0.0;
			float grass_weight=0.0;
			float dry_weight=0.0;
			bool fully_natural=true;
			for (int gi=0;gi<4;gi++) {
				uint gc=control[gi];int base=int((gc>>27u)&31u);int over=int((gc>>22u)&31u);
				float mixw=float((gc>>14u)&255u)/255.0;
				float gw=bilerp ? weights[gi] : (gi==3 ? 1.0 : 0.0);
				float eligible=mix(gaea_natural(base),gaea_natural(over),mixw);
				if (gw>0.0 && eligible<1.0) fully_natural=false;
				natural+=gw*eligible;
				gaea_woodland+=gw*mix(season_forest_id(base),season_forest_id(over),mixw);
				grass_weight+=gw*mix((base==0 || base==2 || base==17) ? 1.0 : 0.0,(over==0 || over==2 || over==17) ? 1.0 : 0.0,mixw);
				rock_weight+=gw*mix(gaea_rock(base),gaea_rock(over),mixw);
				bank_weight+=gw*mix(base==18 ? 1.0 : 0.0,over==18 ? 1.0 : 0.0,mixw);
				dry_weight+=gw*mix((base==8 || base==9) ? 1.0 : 0.0,(over==8 || over==9) ? 1.0 : 0.0,mixw);
			}
			if (fully_natural) natural=1.0;
			gaea_grass_share=grass_weight;
			gaea_dry_share=dry_weight;
			gaea_amount=gaea_style.a*natural;
			gaea_auto_mask=gaea_amount;
			gaea_style.r=max(gaea_style.r,rock_weight/max(natural,.001));
			gaea_style.b=bank_weight/max(natural,.001);
			gaea_favorite=gaea_grass_weight(v_vertex.xz)*grass_weight/max(natural,.001);
			if (gaea_original_grass) {
				// Restore the original painted grass, including native color/macro detail.
				// Rock and the sandy banks/beaches keep the Gaea paint (grass everywhere, 2026-11-30).
				gaea_amount*=1.0-gaea_favorite*(1.0-max(gaea_style.r,gaea_style.b));
				gaea_favorite=0.0;
			}
		}
	}

	// With one unrotated paint layer, the four Terrain3D material samples
	// coincide when their detiling pivots match and no corner is projected.
	// The native height normal, color and texture weights are already blended.
	// Keep its first sample, including height alpha, AO and the actual normal.
	const uint blend_and_angle = 0x003FFC00u; // Terrain3D control bits 10 through 21
	if (bilerp && all(equal(control, control.wwww)) && (control.w & blend_and_angle) == 0u) {
		float lowest_up = min(min(index_normal[0].y, index_normal[1].y), min(index_normal[2].y, index_normal[3].y));
		int layer = index[3].z;
		if ((!enable_projection || lowest_up > projection_threshold) && layer >= 0 &&
				all(lessThan(vec2(index[3].xy), vec2(_region_size - 1.0)))) {
			// In the interior of one resident region the two diagonal ends
			// bound all four corners. Reject any fallback lookup at a hole.
			vec2 cell = fma(_region_locations[layer], vec2(_region_size), vec2(index[3].xy));
			vec4 pos = vec4(cell, cell + vec2(1.0)) * _vertex_spacing;
			pos *= DECODE_SCALE(control.w);
			vec4 pivot = floor(fma(pos, vec4(_texture_uv_scale_array[texture_ids[3].x]), vec4(0.5)));
			if (all(equal(cell, index_id)) && all(equal(pivot.xy, pivot.zw))) bilerp = false;
		}
	}
