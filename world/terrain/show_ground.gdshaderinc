// Painted ground of the show look (v0.5.1). Needs the helpers of gaea_surface.gdshaderinc. gaea_material.gd puts the call after the land cover
// and before the seasons, so autumn tints it and snow covers it. All of it depends only on the place, so the stored ground
// (ground_store.gd) works it out once and keeps it.
#include "res://world/look/show_strokes.gdshaderinc"
#include "res://world/look/look_switch.gdshaderinc"
#include "res://world/look/show_wild.gdshaderinc"
const vec3 SG_ROAD = vec3(.345, .560, .420);       // street of Horseville
const vec3 SG_ROAD_DEEP = vec3(.262, .455, .335);  // its big soft patches
const vec3 SG_ROAD_PALE = vec3(.398, .565, .440);
const vec3 SG_STONE = vec3(.539, .737, .565);      // groups of pale stones
const vec3 SG_LINE = vec3(.170, .300, .215);       // scuffs and cracks
const vec3 SG_PATH = vec3(.665, .470, .235);       // country lanes
const vec3 SG_PATH_DEEP = vec3(.520, .345, .160);
const vec3 SG_SOIL = vec3(.500, .255, .115);       // ploughed fields (paint 3)
const vec3 SG_SOIL_DEEP = vec3(.345, .160, .072);
const vec3 SG_LAWN = vec3(.195, .500, .090);       // lawn and meadow
const vec3 SG_LAWN_LIGHT = vec3(.400, .650, .115);
const vec3 SG_MOSS = vec3(.046, .150, .072);       // floor of the Everfree
const vec3 SG_MOSS_LIGHT = vec3(.092, .245, .088);
const vec3 SG_LIP = vec3(.105, .330, .085);        // dark lip where the lawn ends

// Share of street (x), of country lane (y), of forest soil (z) and of ploughed field (w) at a Terrain3D uv, blended between the four paint records around it.
vec4 sg_paint_record(ivec2 at) {
	ivec3 c = get_index_coord(vec2(at), FRAGMENT_PASS);
	if (c.z < 0) return vec4(0.0);
	uint bits = floatBitsToUint(texelFetch(_control_maps, c, 0).r);
	int b = DECODE_BASE(bits); int o = DECODE_OVER(bits); float m = DECODE_BLEND(bits);
	return mix(vec4(b == 22 ? 1.0 : 0.0, (b == 1 || b == 4) ? 1.0 : 0.0, (b == 10 || b == 11) ? 1.0 : 0.0, b == 3 ? 1.0 : 0.0), vec4(o == 22 ? 1.0 : 0.0, (o == 1 || o == 4) ? 1.0 : 0.0, (o == 10 || o == 11) ? 1.0 : 0.0, o == 3 ? 1.0 : 0.0), m);
}
vec4 sg_paint(vec2 at) {
	vec2 cell = floor(at); vec2 f = at - cell; f = f * f * (3.0 - 2.0 * f);
	ivec2 i = ivec2(cell);
	return mix(mix(sg_paint_record(i), sg_paint_record(i + ivec2(1, 0)), f.x), mix(sg_paint_record(i + ivec2(0, 1)), sg_paint_record(i + ivec2(1, 1)), f.x), f.y);
}
vec3 show_ground(vec3 albedo, vec2 xz, vec2 grid, float grass, float natural_rock, float dist, vec3 up) {
	float flat_ = smoothstep(.80, .93, up.y);
	vec4 paints = sg_paint(grid);
	vec3 paint = paints.xyw;
	// The paint grid is 1 m wide. Only near an edge four more reads round its steps off.
	float any_ = paint.x + paint.y + paint.z;
	if (any_ > .01 && any_ < .99) {
		paint = paint * .36 + .16 * (sg_paint(grid + vec2(.85, .35)).xyw + sg_paint(grid + vec2(-.35, .85)).xyw + sg_paint(grid + vec2(-.85, -.35)).xyw + sg_paint(grid + vec2(.35, -.85)).xyw);
		float sway = (broad_variation(xz / 1.9) - .5) * .22 + (broad_variation(xz / .55 + 7.0) - .5) * .07;
		paint += sway * (paint / max(any_, .001)) * smoothstep(0.0, .25, any_) * smoothstep(1.0, .75, any_);
	}
	vec3 result = albedo;
	// Lawn and meadow: clear leaf green with wide, soft, quiet swells. Hard little patches read as camouflage from above (dev 26 December).
	// Forest soil outside the real woods (old land edits left whole squares of it) is lawn too.
	float lawn = clamp(max(grass, paints.z), 0.0, 1.0) * (1.0 - clamp(natural_rock, 0.0, 1.0)) * (1.0 - show_wild(xz));
	if (lawn > .01 || any_ > .01) {
		const vec3 w = vec3(.2126, .7152, .0722);
		float tone = mix(clamp(dot(albedo, w) / dot(SG_LAWN, w), .90, 1.30), 1.0, clamp(paints.z, 0.0, 1.0));
		float broad = .80 * broad_variation(xz / 95.0 + 5.0) + .20 * broad_variation(xz / 31.0 + 23.0);
		float light_ = smoothstep(.46, .72, broad); float deep = 1.0 - smoothstep(.28, .50, broad);
		vec3 green = mix(SG_LAWN, SG_LAWN_LIGHT, light_ * .30) * mix(1.0, .93, deep);
		green *= mix(1.0, tone, .35);
		float on = max(lawn, smoothstep(.01, .2, any_));   // under the drawn edge the blend of road and grass is replaced too
		result = mix(result, green, on * mix(.94, 1.0, clamp(paints.z, 0.0, 1.0)) * flat_);
	}
	// Floor of the wild woods: deep moss. The old dark soil turned near-black without the filmic filter of v0.5.0.
	float wild = show_wild(xz) * (1.0 - clamp(natural_rock, 0.0, 1.0)) * flat_;
	if (wild > .01) {
		float moss_ = .75 * broad_variation(xz / 41.0 + 11.0) + .25 * broad_variation(xz / 13.0 + 3.0);
		vec3 moss = mix(SG_MOSS, SG_MOSS_LIGHT, smoothstep(.40, .70, moss_) * .75);
		result = mix(result, moss, wild * .84);
	}
	// Streets, squares and lanes.
	float road = paint.x + paint.y + paint.z;
	if (road > .02) {
		float town = paint.x / max(road, .001); float field = smoothstep(.35, .65, paint.z / max(road, .001));
		float soft = max(fwidth(road) * .75, .012);
		float inside = smoothstep(.5 - soft, .5 + soft, road);
		float lip = smoothstep(.30, .40, road) * (1.0 - inside);
		result = mix(result, SG_LIP * mix(1.0, 1.35, 1.0 - town), lip * .72 * flat_);
		float a = .6 * broad_variation(xz / 7.5 + 3.0) + .4 * broad_variation(xz / 2.7 + 13.0);
		float b = .65 * broad_variation(xz / 12.0 + 71.0) + .35 * broad_variation(xz / 3.6 + 37.0);
		float patch_ = smoothstep(.565, .590, a); float pale = smoothstep(.600, .630, b) * (1.0 - patch_);
		vec3 ground = mix(SG_ROAD, SG_ROAD_DEEP, patch_ * .62);
		ground = mix(ground, SG_ROAD_PALE, pale * .55);
		vec3 lane = mix(SG_PATH, SG_PATH_DEEP, patch_ * .55);
		lane = mix(lane, SG_PATH * 1.16, pale * .6);
		ground = mix(lane, ground, town);
		ground = mix(ground, mix(SG_SOIL, SG_SOIL_DEEP, patch_ * .45) * mix(1.0, 1.14, pale), field);
		if (dist < 90.0) {
			float near = 1.0 - smoothstep(60.0, 90.0, dist);
			vec2 st = sg_stones(xz) * smoothstep(.62, .74, road);
			float curl; float line = sg_strokes(xz, curl);
			float inner = smoothstep(.70, .82, road) * near;
			vec3 stone = mix(mix(vec3(.80, .62, .36), SG_STONE, town), SG_SOIL * 1.35, field);
			vec3 dark = mix(mix(SG_PATH_DEEP * .72, SG_LINE, town), SG_SOIL_DEEP * .85, field);
			ground = mix(ground, dark, line * .55 * inner);
			ground = mix(ground, stone, curl * .60 * inner);
			ground = mix(ground, dark, st.y * .60 * near);
			ground = mix(ground, stone, st.x * near);
		}
		// A thin darker line inside the edge, as if painted with a brush.
		float rim = inside * (1.0 - smoothstep(.56, .64, road));
		ground = mix(ground, mix(mix(SG_PATH_DEEP, SG_ROAD_DEEP, town), SG_SOIL_DEEP, field), rim * .75);
		result = mix(result, ground, inside * flat_);
	}
	return result;
}
