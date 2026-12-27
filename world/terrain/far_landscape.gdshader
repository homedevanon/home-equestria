// Far landscape (Anon 2026-11-30: "the whole map rendered from any height on any machine with good
// performance"). One cheap layer under the real terrain: heights and the Gaea paint from the 8 m
// island fields (world/terrain/gaea/preview_height.f32, materials.f32), drawn by
// res://world/terrain/far_landscape.gd as camera-snapped clipmap rings. It sinks a little more with
// distance, so wherever Terrain3D has loaded ground, that ground wins the depth test; past the
// loaded window (or the clipmap's reach) this layer is the land.
shader_type spatial;
render_mode cull_back, depth_draw_opaque, skip_vertex_transform;
#include "res://world/seasons/season.gdshaderinc"
#include "res://world/look/show_wild.gdshaderinc"
#include "res://world/terrain/highlands/highlands.gdshaderinc"
#include "res://world/cantertown/limestone.gdshaderinc"

uniform sampler2D far_height : filter_linear, repeat_disable;
uniform sampler2D far_paint : filter_linear, repeat_disable;
uniform sampler2D far_snow : filter_linear, repeat_disable;   // snow the near ground wears, 0..1
uniform bool has_snow_map = false;
uniform vec2 far_origin;      // world x, z of texel (0, 0)
uniform vec2 far_samples;     // texels
uniform float far_cell = 8.0; // metres per texel
uniform vec3 mean_grass_a;
uniform vec3 mean_grass_b;
uniform vec3 mean_bank;
uniform vec3 mean_rock;
uniform float sea_level = -80.0;
uniform float snow_line = 1300.0;
uniform vec3 grass_tint = vec3(.60, .82, .64);
// Vista look (2026-12-04, "white, grey and green as far as the eye can see"): the rock colour's tint
// and the height where snow caps start on gentle ground. Defaults are the look before.
uniform vec3 rock_tint = vec3(.86, .91, .97);
uniform float cap_line = 700.0;
uniform bool painted_fields = false;
// Realism Style has the plain far land of v0.5.0.
#include "res://world/look/look_switch.gdshaderinc"
uniform bool grass_variety = false;  // the near ground's grass variety tint (gaea_fragment)
uniform float sink_base = 2.5;
uniform float sink_per_km = 3.0;
// Inside this reach of the camera the real terrain is always loaded: the layer drops far below it
// there, so runtime sculpts that lower the ground (Horseville) never let it show through as a
// "ghost hill" without collision (Anon 2026-11-30, 526 -388).
uniform float inner_radius = 0.0;
uniform vec3 window_origin = vec3(0.0); // x,z of the rings; nonzero last component for streamed terrain

varying vec3 world_pos;

// Land cover: the near ground's map and looks (gaea_surface.gdshaderinc land_cover_albedo) in flat
// colours, so the far land shows the same desert, badlands, forest and cold north. The noise is the
// near ground's broad_variation, so meadow patches and dunes meet the near ground where it ends.
global uniform sampler2D land_cover : filter_linear_mipmap, repeat_disable;
global uniform vec4 land_cover_rect;
global uniform float land_cover_amount;
uint lc_mix_bits(uint v) {
	v = (v ^ (v >> 16u)) * 2246822519u;
	v = (v ^ (v >> 13u)) * 3266489917u;
	return v ^ (v >> 16u);
}
float lc_random(vec2 cell) {
	ivec2 i = ivec2(cell);
	uint hsh = lc_mix_bits(uint(i.x) * 1597334677u ^ uint(i.y) * 3812015801u);
	return float(hsh & 65535u) / 65535.0;
}
float lc_broad(vec2 p) {
	vec2 c = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(lc_random(c), lc_random(c + vec2(1, 0)), f.x), mix(lc_random(c + vec2(0, 1)), lc_random(c + vec2(1, 1)), f.x), f.y);
}
vec3 far_land_cover(vec3 albedo, vec4 lc, vec3 p, float rockw) {
	const vec3 luma = vec3(.2126, .7152, .0722);
	float lum = dot(albedo, luma);
	float green = smoothstep(.02, .10, albedo.g - max(albedo.r, albedo.b)) * (1.0 - rockw);
	float keep = smoothstep(1000.0, 1400.0, length(p.xz - vec2(330.0, -100.0)));
	float nb = lc_broad(p.xz / 140.0);
	float nf = lc_broad(p.xz / 37.0 + 5.3);
	vec3 col = albedo;
	float field = smoothstep(.30, .75, lc_broad(p.xz / 420.0 + 17.0) * .7 + nb * .3);
	col *= mix(vec3(1.0), mix(vec3(.86, .97, .84), vec3(1.14, 1.08, .74), field), green * .8 * keep);
	col *= mix(vec3(1.0), vec3(.46, .60, .48), lc.b * green);
	vec3 cool = mix(vec3(dot(col, luma)), col, .55) * vec3(.90, 1.0, 1.08) * 1.12;
	col = mix(col, cool, lc.a * green);
	col *= mix(vec3(1.0), vec3(1.0, .98, 1.02), rockw * smoothstep(150.0, 650.0, p.y) * keep * (1.0 - max(lc.r, lc.g)));
	float rock_detail = clamp(lum / .30, .35, 1.8);
	if (lc.r > .004) {
		float dune = smoothstep(.40, .70, nb * .7 + nf * .3);
		vec3 dg = mix(vec3(.62, .43, .19), vec3(.74, .50, .21), dune);
		col = mix(col, mix(dg, vec3(.58, .43, .27) * rock_detail, rockw), lc.r);
	}
	if (lc.g > .004) {
		vec3 earth = mix(vec3(.40, .16, .08), vec3(.52, .27, .13), nf);
		float strata = sin(p.y * .21 + sin(p.y * .053) * 2.0 + nb * 2.5) * .5 + .5;
		vec3 band = mix(vec3(.50, .24, .12), vec3(.58, .34, .19), smoothstep(.3, .9, strata) * (.6 + .4 * nf));
		col = mix(col, mix(earth, mix(earth, band * rock_detail, smoothstep(.55, .85, rockw)), rockw), lc.g);
	}
	return col;
}

// Same lawn and woodland colours, noise and edges as show_ground.gdshaderinc.
// The distant survey stores bank and rock cover directly. Individual paths,
// streets and field borders live in the full-resolution control pages.
vec3 far_fields(vec3 col, vec2 xz, float bank, float rock, float slope_up) {
	const vec3 lawn = vec3(.195, .500, .090);
	const vec3 light_lawn = vec3(.400, .650, .115);
	const vec3 luma = vec3(.2126, .7152, .0722);
	float flat_ = smoothstep(.80, .93, slope_up);
	float wild = show_wild(xz);
	float grass = (1.0-bank)*(1.0-rock)*(1.0-wild);
	if (grass > .01) {
		float broad = .80*lc_broad(xz/95.0+5.0)+.20*lc_broad(xz/31.0+23.0);
		float light_ = smoothstep(.46, .72, broad);
		float deep = 1.0-smoothstep(.28, .50, broad);
		float tone = clamp(dot(col,luma)/dot(lawn,luma),.90,1.30);
		vec3 green = mix(lawn,light_lawn,light_*.30)*mix(1.0,.93,deep)*mix(1.0,tone,.35);
		col = mix(col,green,grass*.94*flat_);
	}
	float woodland = wild*(1.0-rock)*flat_;
	if (woodland > .01) {
		float moss_ = .75*lc_broad(xz/41.0+11.0)+.25*lc_broad(xz/13.0+3.0);
		vec3 moss = mix(vec3(.046,.150,.072),vec3(.092,.245,.088),smoothstep(.40,.70,moss_)*.75);
		col = mix(col,moss,woodland*.84);
	}
	return col;
}

// Auto material (gaea_surface.gdshaderinc auto_albedo, set by world/debug/texture_lab.gd): the same
// five textures (4 = dirt, 2026-12-06) and slope/height rules as the near ground, so far mountains match. Far away only
// the large scales matter: two of them blended against repeats, rock projected from the side.
uniform bool auto_enabled = false;
uniform sampler2DArray auto_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 auto_tile_m = vec4(6.0, 5.0, 14.0, 8.0);
uniform float auto_far_mult = 7.0;
uniform vec2 auto_rock_slope = vec2(.30, .48);
uniform vec2 auto_scree_slope = vec2(.12, .30);
uniform float auto_snow_line = 650.0;
uniform float auto_snow_blend = 120.0;
uniform float auto_macro = .35;
uniform float auto_dirt_tile_m = 6.0;
uniform float auto_dirt_amount = .5;

float auto_hash(vec2 p) { return fract(sin(dot(floor(p), vec2(127.1, 311.7))) * 43758.5453); }
float auto_noise(vec2 p) {
	vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(auto_hash(p), auto_hash(p + vec2(1, 0)), f.x), mix(auto_hash(p + vec2(0, 1)), auto_hash(p + vec2(1, 1)), f.x), f.y);
}
vec3 auto_far_sample(int layer, vec3 p, vec3 n, bool tri) {
	vec3 col = vec3(0.0);
	for (int k = 0; k < 2; k++) {
		float m = (layer < 4 ? auto_tile_m[layer] : auto_dirt_tile_m) * auto_far_mult * (k == 0 ? 1.0 : 4.3);
		vec3 c;
		if (tri) {
			vec3 tw = pow(abs(n), vec3(4.0)); tw /= max(dot(tw, vec3(1.0)), .0001);
			c = texture(auto_tex, vec3(p.zy / m, float(layer))).rgb * tw.x
				+ texture(auto_tex, vec3(p.xz / m, float(layer))).rgb * tw.y
				+ texture(auto_tex, vec3(p.xy / m, float(layer))).rgb * tw.z;
		} else {
			c = texture(auto_tex, vec3(p.xz / m, float(layer))).rgb;
		}
		col += c * .5;
	}
	return col;
}
// gaea_surface.gdshaderinc auto_dirt; the fine 9 m noise is 24 m here, as finer would shimmer far away.
float auto_far_dirt(vec3 p, float slope, float rock) {
	if (auto_dirt_amount <= 0.0) return 0.0;
	float d1 = auto_noise(p.xz / 31.0 + 4.3); float d2 = auto_noise(p.xz / 24.0 + 11.9);
	float edge = smoothstep(auto_scree_slope.x - .10, auto_scree_slope.x + .02, slope + (d2 - .5) * .10)
		* (1.0 - smoothstep(auto_rock_slope.x, auto_rock_slope.y + .06, slope));
	float below_snow = smoothstep(auto_snow_line - auto_snow_blend - 220.0, auto_snow_line - auto_snow_blend, p.y + (d1 - .5) * 120.0);
	float patches = smoothstep(1.0 - auto_dirt_amount * .55, 1.08 - auto_dirt_amount * .55, d1 + (d2 - .5) * .35);
	float dirt = max(max(edge * .75, below_snow * .6), patches) * smoothstep(.15, .55, d2 + auto_dirt_amount * .3);
	return clamp(dirt * (.4 + auto_dirt_amount * 1.2), 0.0, 1.0) * (1.0 - rock * .85);
}
vec3 auto_far_albedo(vec3 p, vec3 n) {
	float slope = 1.0 - n.y;
	float n1 = auto_noise(p.xz / 55.0); float n2 = auto_noise(p.xz / 23.0 + 7.7); float n3 = auto_noise(p.xz / 140.0 + 3.1);
	float rock = smoothstep(auto_rock_slope.x, auto_rock_slope.y, slope + (n1 - .5) * .16);
	float scree = smoothstep(auto_scree_slope.x, auto_scree_slope.y, slope + (n2 - .5) * .14) * (1.0 - rock);
	float snow = smoothstep(auto_snow_line - auto_snow_blend, auto_snow_line + auto_snow_blend, p.y + (n3 - .5) * 160.0)
		* (1.0 - smoothstep(.55, .80, slope));
	float grass = (1.0 - rock) * (1.0 - scree);
	vec3 col = vec3(0.0);
	if (grass > .001) col += auto_far_sample(0, p, n, false) * grass;
	if (scree > .001) col += auto_far_sample(1, p, n, false) * scree;
	if (rock > .001) col += auto_far_sample(2, p, n, true) * rock;
	float dirt = auto_far_dirt(p, slope, rock);
	if (dirt > .001) col = mix(col, auto_far_sample(4, p, n, false), dirt);
	if (snow > .001) col = mix(col, auto_far_sample(3, p, n, slope > .25), snow);
	float m1 = auto_noise(p.xz / 380.0); float m2 = auto_noise(p.xz / 900.0 + 19.0);
	vec3 macro_tint = mix(vec3(.90, .93, .88), vec3(1.08, 1.04, .94), m2);
	return col * mix(vec3(1.0), macro_tint * (.86 + .28 * m1), auto_macro);
}

vec2 far_uv(vec2 xz) {
	return ((xz - far_origin) / far_cell + vec2(.5)) / far_samples;
}

// Past the field's edge the texture would repeat its last row for ever ("lolwtf the far lands",
// Anon 2026-11-30): there the land goes down under the sea within 400 m.
float far_out(vec2 xz) {
	vec2 lo = far_origin; vec2 hi = far_origin + far_samples * far_cell;
	vec2 o = max(lo - xz, xz - hi);
	return max(o.x, o.y);
}

float far_h(vec2 xz) {
	return mix(textureLod(far_height, far_uv(xz), 0.0).r, sea_level - 300.0, smoothstep(0.0, 400.0, far_out(xz)));
}

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float d = length(w.xz - CAMERA_POSITION_WORLD.xz);
	w.y = far_h(w.xz) - sink_base - d * sink_per_km * .001;
	world_pos = w;
	VERTEX = (VIEW_MATRIX * vec4(w, 1.0)).xyz;
	NORMAL = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
}

void fragment() {
	vec2 xz = world_pos.xz;
	// Inside this reach the real terrain is drawn: cut out per pixel. (Sinking the vertices there
	// drew walls at the cut, "curtains" around a hollow mountain, Anon 2026-11-30.)
	if (window_origin.z > 0.0) {
		if (length(xz - window_origin.xy) < inner_radius) discard;
	} else {
		if (length(xz - CAMERA_POSITION_WORLD.xz) < inner_radius) discard;
	}
	float e = far_cell;
	float hx = far_h(xz + vec2(e, 0.0)) - far_h(xz - vec2(e, 0.0));
	float hz = far_h(xz + vec2(0.0, e)) - far_h(xz - vec2(0.0, e));
	vec3 n = normalize(vec3(-hx, 2.0 * e, -hz));
	float h = far_h(xz);
	vec4 paint = texture(far_paint, far_uv(xz));
	float rock = max(paint.r, smoothstep(.10, .40, 1.0 - n.y));
	vec3 ground = mix(mean_grass_a, mean_grass_b, clamp(paint.g * 3.0, 0.0, 1.0)) * grass_tint;
	if (grass_variety) {
		// As gaea_fragment's grass variety, without its noise: lush on low flats, olive up high.
		float dry = clamp(max(smoothstep(70.0, 330.0, h), smoothstep(.05, .28, 1.0 - n.y) * .75), 0.0, 1.0);
		vec3 t = ground * mix(vec3(.90, 1.05, .86), vec3(1.12, 1.0, .72), dry);
		vec3 luma = vec3(.2126, .7152, .0722);
		ground = t * dot(ground, luma) * mix(1.04, .96, dry) / max(dot(t, luma), .0001);
	}
	// Dry banks use the same sand mean as gaea_surface.gdshaderinc.
	vec3 bank = painted_fields && show_look > 0.5 ? vec3(.86, .568, .142) : mean_bank * vec3(.94, .89, .81);
	ground = mix(ground, bank, clamp(paint.b, 0.0, 1.0));
	vec3 col = mix(ground, mean_rock * rock_tint, rock);
	if (auto_enabled) col = mix(col, auto_far_albedo(vec3(xz.x, h, xz.y), n), 1.0 - clamp(paint.b, 0.0, 1.0));
	vec4 lc = texture(land_cover, (xz - land_cover_rect.xy) / max(land_cover_rect.zw, vec2(1.0))) * land_cover_amount;
	if (land_cover_amount > 0.0) col = far_land_cover(col, lc, vec3(xz.x, h, xz.y), rock);
	if (highland_active) highland_belt(vec3(xz.x,h,xz.y),n,lc.b,length(xz-CAMERA_POSITION_WORLD.xz),1.,col);
	if (painted_fields && show_look > 0.5) col = far_fields(col, xz, clamp(paint.b,0.0,1.0), rock, n.y);
	// Year-round snow on gentle high ground, as the near terrain's controls paint it.
	float snow = has_snow_map ? texture(far_snow, far_uv(xz)).r : smoothstep(snow_line - 150.0, snow_line + 150.0, h) * smoothstep(.55, .8, n.y);
	// The near ground's snow caps (gaea_fragment): above ~700 m on ground flat enough to hold it.
	float c_line = cap_line + 30.0 * (sin(xz.x * .004 + sin(xz.y * .003) * 2.0) + sin(xz.y * .005 + xz.x * .001));
	snow = max(snow, smoothstep(c_line - 60.0, c_line + 80.0, h) * smoothstep(.35, .62, n.y));
	col = mix(col, vec3(.88, .91, .96), snow);
	vec3 ct_skin;
	vec3 ct_facing;
	float ct_mix;
	ct_limestone(vec3(xz.x,h,xz.y),n,ct_skin,ct_facing,ct_mix);
	col = mix(col,ct_skin*vec3(.937,.94,1.016),ct_mix);
	n = normalize(mix(n,ct_facing,ct_mix));
	// Seasons: green turns with the season's ground colour; winter snow by the shared rule.
	float green = smoothstep(.02, .12, col.g - max(col.r, col.b));
	col = mix(col, season_ground_turn(col, world_pos), green);
	col = season_snow_albedo(col, season_snow_on(n, world_pos) * (1.0 - green));
	// Sea floor: dark wet sand.
	col = mix(col, mean_bank * vec3(.55, .58, .56), smoothstep(sea_level + 1.0, sea_level - 2.0, h));
	float finish = mix(.92, .75, rock);
	if (highland_active && h > 125.0) {
		vec3 direction = vec3(0.0,1.0,0.0);
		float strength = 0.0;
		highland_ground(vec3(xz.x,h,xz.y),n,far_uv(xz),length(xz-CAMERA_POSITION_WORLD.xz),1.0,false,0.,ct_mix,col,direction,strength,finish);
	}
	if (highland_active) highland_air(vec3(xz.x,h,xz.y),CAMERA_POSITION_WORLD,col,EMISSION);
	ALBEDO = col;
	ROUGHNESS = finish;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
