// Far landscape (Anon 2026-11-30: "the whole map rendered from any height on any machine with good
// performance"). One cheap layer under the real terrain: heights and the Gaea paint from the 8 m
// island fields (world/terrain/gaea/preview_height.f32, materials.f32), drawn by
// res://world/terrain/far_landscape.gd as camera-snapped clipmap rings. It sinks a little more with
// distance, so wherever Terrain3D has loaded ground, that ground wins the depth test; past the
// loaded window (or the clipmap's reach) this layer is the land.
shader_type spatial;
render_mode cull_back, depth_draw_opaque, skip_vertex_transform;
#include "res://world/seasons/season.gdshaderinc"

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
uniform bool grass_variety = false;  // the near ground's grass variety tint (gaea_fragment)
uniform float sink_base = 2.5;
uniform float sink_per_km = 3.0;
// Inside this reach of the camera the real terrain is always loaded: the layer drops far below it
// there, so runtime sculpts that lower the ground (Ponyville) never let it show through as a
// "ghost hill" without collision (Anon 2026-11-30, 526 -388).
uniform float inner_radius = 0.0;

varying vec3 world_pos;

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
	if (length(xz - CAMERA_POSITION_WORLD.xz) < inner_radius) discard;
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
	ground = mix(ground, mean_bank * vec3(.94, .89, .81), clamp(paint.b, 0.0, 1.0));
	vec3 col = mix(ground, mean_rock * rock_tint, rock);
	// Year-round snow on gentle high ground, as the near terrain's controls paint it.
	float snow = has_snow_map ? texture(far_snow, far_uv(xz)).r : smoothstep(snow_line - 150.0, snow_line + 150.0, h) * smoothstep(.55, .8, n.y);
	// The near ground's snow caps (gaea_fragment): above ~700 m on ground flat enough to hold it.
	float c_line = cap_line + 30.0 * (sin(xz.x * .004 + sin(xz.y * .003) * 2.0) + sin(xz.y * .005 + xz.x * .001));
	snow = max(snow, smoothstep(c_line - 60.0, c_line + 80.0, h) * smoothstep(.35, .62, n.y));
	col = mix(col, vec3(.88, .91, .96), snow);
	// Seasons: green turns with the season's ground colour; winter snow by the shared rule.
	float green = smoothstep(.02, .12, col.g - max(col.r, col.b));
	col = mix(col, season_ground_turn(col, world_pos), green);
	col = season_snow_albedo(col, season_snow_on(n, world_pos) * (1.0 - green));
	// Sea floor: dark wet sand.
	col = mix(col, mean_bank * vec3(.55, .58, .56), smoothstep(sea_level + 1.0, sea_level - 2.0, h));
	ALBEDO = col;
	ROUGHNESS = mix(.92, .75, rock);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
