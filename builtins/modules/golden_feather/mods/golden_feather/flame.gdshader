shader_type spatial;
// The changelings' green flame (changeling_flame.gd), after the show's. Four parts, one material each, `part` saying
// which:
// 0 the wall: a row of pointed tongues all the way round her on an open cylinder, rising from the ground, flickering
//   and leaning, covering her by the peak (progress 0.5); after it its foot lifts and it tears into tongues that rise
//   away. A pale tongue inside echoes the outer one.
// 1 the ring: green fire spreading on the ground from her hooves out past the wall's foot, a pale band where the wall
//   stands; it opens from the middle and tears apart after the peak.
// 2 the cylinder and 3 the roof, the filler: inside the wall, a lower cylinder from the ground to under the wall's
//   deepest notch, so it never shows in a notch, filling up as the wall rises, and a cone of flame on it to a point
//   over her, filling up from its foot by the peak: through the notches it shows as flame, green tongues licking up
//   over the inner flame's pale; from above it closes over her.
// Godot's CylinderMesh runs its side's UV.y from 0 at the top to 0.5 at the foot, so the wall's height `h` runs 0.5 at
// the ground to 1 at its top; the wall reaches `sink` (a share of its height over the ground) below the ground, so
// that on a slope no gap shows under it. Opaque and cut out, so it sorts with her. The colours are linear, chosen by
// measuring greens through the game's tonemapper so that it shows the show's #91FF75 and #D7FFCC.
render_mode unshaded, cull_disabled, shadows_disabled;

uniform int part = 0;
uniform float progress = 0.0;
uniform float clock = 0.0;
uniform float seed = 0.0;
uniform float sink = 0.0;
// The cylinder's top, and the roof's foot and point, in the wall's heights (changeling_flame.gd).
uniform float top_share = 0.44;
uniform float base_share = 0.44;
uniform float point_share = 1.0;
// Measured (800 greens through the tonemapper): this shows #99F070 against the show's #91FF75 (the tonemapper adds red as green
// brightens, so nothing reaches it closer), and the tongue #DBFFCC against #D7FFCC.
uniform vec3 flame = vec3(0.0, 1.0, 0.03);
uniform vec3 core = vec3(0.0, 2.8, 0.4);
// Tongues round the wall: about 4.5 big ones across her width, and about three times that all the way round.
uniform float round_tongues = 13.0;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	return 0.6 * noise(p) + 0.3 * noise(p * 2.1) + 0.1 * noise(p * 4.3);
}

// A triangle wave from 0 to 1, peaked: the pointed tips of the tongues.
float tri(float x) {
	return 1.0 - abs(fract(x) * 2.0 - 1.0);
}

// The wall's tongues along its top at `x` (0 to 1 round it): whole numbers of them round, so they meet at the seam.
float tongues(float x, float h, float t) {
	float lean = x + 0.02 * h;
	float big = pow(tri(lean * round_tongues + 0.35 * sin(t * 1.3 + seed + x * 6.2832) + 0.6 * fbm(vec2(t * 0.8, seed + floor(x * 4.0)))), 2.2);
	float small = pow(tri(lean * round_tongues * 2.0 - t * 0.9 + seed), 2.0);
	return 0.2 * big + 0.11 * small + 0.06 * fbm(vec2(x * 40.0, t * 6.0));
}

void fragment() {
	float t = clock;
	float rise = smoothstep(0.0, 0.5, progress);
	float lift = smoothstep(0.55, 1.0, progress);
	// The wall's tongues' mean height now, in shares of its height (rise * 0.95 - 0.22 plus about 0.13 of tongue, on a
	// height that runs 0.5 to 1): the filler follows it, so it never shows ahead of the wall, and is whole by 0.48.
	float wall_top = 1.9 * rise - 1.18;
	float whole = smoothstep(0.43, 0.48, progress);
	float inner = 0.0;
	if (part == 0) {
		float x = UV.x;
		float h = 0.5 + 0.5 * ((1.0 - UV.y * 2.0) * (1.0 + sink) - sink);
		float top = rise * 0.95 - 0.22 + tongues(x, h, t);
		if (h > top) discard;
		float foot = lift * 1.35 - 0.22 + 0.25 * fbm(vec2(x * 24.0 - seed, h * 3.0 - t * 2.0));
		if (h < foot) discard;
		if (fbm(vec2(x * 21.0 + seed, h * 5.0 - t * 3.0)) < lift * 0.8) discard;
		// The pale tongue inside: a band under the outer tips, echoing them.
		float inner_top = top - 0.12 - 0.05 * tri(x * round_tongues + 0.5);
		inner = step(h, inner_top) * step(foot + 0.1, h) * step(0.35, fbm(vec2(x * 30.0 + seed, h * 4.0 - t * 2.5)));
	} else if (part == 1) {
		vec2 p = UV - 0.5;
		// Out from her in wall radii (the square is 2.6 radii across), and the way round (0 to 1).
		float r = length(p) * 2.6;
		float a = atan(p.y, p.x) / 6.2832 + 0.5;
		float outer = rise * (1.0 + 0.22 * pow(tri(a * round_tongues + 0.4 * sin(t * 1.5 + seed)), 2.0) + 0.08 * fbm(vec2(a * 30.0, t * 5.0)));
		if (r > outer) discard;
		float hole = lift * 1.4 - 0.15 + 0.2 * fbm(vec2(a * 20.0 - seed, r * 3.0 - t * 2.0));
		if (r < hole) discard;
		if (fbm(vec2(a * 21.0 + seed, r * 4.0 - t * 3.0)) < lift * 0.8) discard;
		// The pale band where the wall stands, flickering.
		inner = step(abs(r - 0.95 * rise), 0.1 + 0.06 * fbm(vec2(a * 25.0, t * 3.0)));
	} else if (part == 2) {
		// Up the cylinder, 0 at the ground and 1 at its top, and the way round (the same way round as the wall's: both
		// cylinders start their UV.x at the same angle).
		float h = 1.0 - UV.y * 2.0;
		float y = h * top_share;
		float x = UV.x;
		// Filling up behind the wall's top, a little under it; whole by 0.48.
		float fill = max(wall_top - 0.05 + 0.06 * pow(tri(x * round_tongues * 1.5 + 0.4 * sin(t * 2.0 + seed)), 2.0)
			+ 0.03 * fbm(vec2(x * 40.0, t * 6.0)), whole * 2.0);
		if (y > fill) discard;
		// After the peak its foot climbs and it tears, as the wall does.
		float foot = lift * 1.5 - 0.25 + 0.25 * fbm(vec2(x * 24.0 - seed, h * 3.0 - t * 2.0));
		if (h < foot) discard;
		if (fbm(vec2(x * 21.0 + seed, h * 5.0 - t * 3.0)) < lift * 0.8) discard;
		// Mostly the pale inner flame, with green streaks rising through it.
		inner = step(0.38, fbm(vec2(x * 34.0 + seed, h * 2.5 - t * 3.0)));
	} else {
		// Up the roof, 0 at its foot and 1 at its point; filling up from its foot as the wall rises (whole by 0.48), tearing
		// with the rest after the peak.
		float h = 1.0 - UV.y * 2.0;
		float y = base_share + h * (point_share - base_share);
		float x = UV.x;
		if (progress > 0.985) discard;
		float fill = max(wall_top - 0.05 + 0.03 * fbm(vec2(x * 40.0, t * 6.0)), whole * 2.0);
		if (y > fill) discard;
		float foot = lift * 1.6 - 0.3 + 0.25 * fbm(vec2(x * 24.0 - seed, h * 3.0 - t * 2.0));
		if (h < foot) discard;
		if (fbm(vec2(x * 21.0 + seed, h * 5.0 - t * 3.0)) < lift * 0.8) discard;
		// Green tongues of every length up from its foot, leaning a little round it, over the inner flame's pale, the pale
		// flecked with green.
		float swirl = x + 0.04 * sin(h * 7.0 - t * 2.2 + seed);
		float lick = pow(tri(swirl * round_tongues + 0.8 * fbm(vec2(swirl * 4.0, t * 0.9 + seed))), 1.6);
		float amp = 0.5 + 0.7 * fbm(vec2(swirl * 6.0 + seed, t * 1.4));
		float reach_up = 0.15 + 0.55 * lick * amp + 0.1 * fbm(vec2(x * 30.0, h * 4.0 - t * 2.5));
		inner = step(reach_up, h) * step(0.3, fbm(vec2(x * 12.0 + seed, h * 5.0 - t * 3.0)) + 0.4 * h);
	}
	ALBEDO = mix(flame, core, inner);
}
