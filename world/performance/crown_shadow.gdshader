shader_type spatial;
render_mode cull_disabled, unshaded;

// Only the depth pass of merged Grassy crowns uses this shader. The visible
// pass still owns bark, colouring, snow and lighting. The sun and moon use
// orthographic projections, so leaves.gdshader never draws twigs here.
#include "res://world/terrain/kits/grassy_fields/wind.gdshaderinc"
#include "res://world/foliage/vegetation_color.gdshaderinc"

uniform sampler2D opacity_mask : repeat_enable, filter_linear_mipmap;
uniform float billboard_size_cm = 5.0;
uniform float inflate_cm = -1.5;
uniform float billboard_scale = 9.0;
uniform float cutoff = 0.333333;
uniform float wind_intensity = 1.0;
uniform float wind_speed = 1.0;
uniform vec2 wind_direction = vec2(1.0, 0.0);
uniform float wind_influence = 1.0;
uniform float wind_directional_strength = 10.0;
uniform float review_time = -1.0;
uniform bool effects_enabled = true;
uniform float leaf_overlap = 8.0;

// Same provoking vertex as the visible shader. The flat value is negative
// for a shed leaf and one for a whole leaf. Only thinning leaves need seed.
varying flat vec2 coverage;

void vertex() {
	vec3 world_m = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float card_size = 1.0;
	coverage = vec2(1.0, 0.0);
	// The common mature crown needs neither climate nor per-leaf hashes.
	if (!evergreen && (season_leaf_drop > 0.001 || (season_spring > 0.0005 && vegetation_spring_on()))) {
		float deciduous = vegetation_season_local(world_m.xz).x;
		if (deciduous > 0.001) {
			// UV2.y is zero on ordinary cells and one plus the original
			// VERTEX_ID / 4 when unused distant vertices were removed.
			uint card = UV2.y > 0.0 ? uint(UV2.y - 1.0) : uint(VERTEX_ID / 4);
			float hash_value = vegetation_hash(card ^ vegetation_seed(MODEL_MATRIX[3].xyz));
			vec4 spring = vegetation_spring_tree(vegetation_autumn_tree(MODEL_MATRIX[3].xyz), blossom_tree);
			if (vegetation_spring_active(spring)) {
				float place = vegetation_crown_place(world_m, MODEL_MATRIX[3].xyz, length(MODEL_MATRIX[1].xyz));
				float flower = vegetation_spring_flower(spring, place);
				card_size = vegetation_spring_size(spring, flower);
				card_size *= mix(1.0 + (fract(hash_value * 37.7) - 0.5) * 0.34, 1.0, smoothstep(0.7, 1.0, card_size));
				if (card_size <= 0.001) { coverage.x = -1.0; }
			} else if (season_leaf_drop > 0.001) {
				float life = vegetation_leaf_life(hash_value, leaf_overlap, deciduous, evergreen, blossom_tree);
				coverage.x = season_leaf_kept(life) > 0.5 ? vegetation_leaf_amount(life) : -1.0;
				coverage.y = (fract(hash_value * 7.31) - 0.5) * 0.3 + 0.5;
			}
		}
	}
	if (coverage.x >= 0.0) {
		vec3 source_world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
		vec2 corner = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y * 2.0);
		vec3 facing_world = mat3(INV_VIEW_MATRIX) * vec3(corner, 0.0);
		vec3 displacement = (facing_world * UV2.x * billboard_size_cm
			+ source_world_normal * inflate_cm) * billboard_scale * 0.01;
		if (!vegetation_spring_on()) { displacement *= 1.0 + 0.2 * season_blossom * blossom_tree; }
		displacement *= card_size;
		if (effects_enabled) {
			float t = review_time < 0.0 ? TIME : review_time;
			vec2 direction = wind_direction / max(length(wind_direction), 0.00001);
			displacement += vec3(direction.x * wind_directional_strength, 1.0,
				direction.y * wind_directional_strength) * wind_intensity * 0.01;
			displacement += grassy_wind_offset(world_m, t, wind_intensity * wind_influence, 0.25, wind_speed);
		}
		VERTEX += inverse(mat3(MODEL_MATRIX)) * displacement;
	}
}

void fragment() {
	// Keep implicit derivatives in uniform control flow, including on AMD.
	float mask = texture(opacity_mask, UV).r;
	if (mask < cutoff || coverage.x < 0.0) { discard; }
	if (coverage.x < 0.999 && vegetation_leaf_patch(UV, coverage.y) >= coverage.x) { discard; }
}
