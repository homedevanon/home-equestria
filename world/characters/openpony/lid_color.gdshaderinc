// Colour only the moving upper skin inside the original eye opening. The
// Blender attribute identifies upper-lid skin; it is not a feathered paint mask.
uniform vec4 eyelid_color : source_color = vec4(0.0);
uniform vec2 eyelid_weights = vec2(0.0);
uniform mat4 eyelid_rest_from_pose = mat4(1.0);
varying vec2 eyelid_region;
varying vec3 eyelid_position;

float lid_color_coverage() {
	vec3 p = eyelid_position;
	float x = (-(abs(p.x) - 0.072) + (-p.z - 0.357)) * 0.7071067812 / 0.110 - 0.004 / 0.110;
	float y = 0.5 - (p.y - 0.920) / 0.148;
	// Smooth conic fitted to the actual Blender liner's neutral contour.
	// As the lid retracts, its colour disappears behind that contour instead
	// of being compressed into a patch on the forehead. Only a pixel of AA.
	float edge = -2.85472243*x*x + 0.58196072*x*y - 7.24897094*y*y - 1.65669624*x + 7.68471236*y - 1.0;
	float aa = max(fwidth(edge), 0.001);
	float upper_skin = step(0.0001, max(eyelid_region.x, eyelid_region.y));
	float amount = p.x > 0.0 ? eyelid_weights.x : eyelid_weights.y;
	return smoothstep(-aa, aa, edge) * upper_skin * amount;
}

vec3 colored_lid(vec3 surface, vec3 shade_ratio) {
	if (eyelid_color.a <= 0.0 || max(eyelid_weights.x, eyelid_weights.y) <= 0.0) return surface;
	return mix(surface, eyelid_color.rgb * shade_ratio, lid_color_coverage() * eyelid_color.a);
}

// Painted freckles (Applejack's six, dev 2026-11-03): round spots fixed in head UV space, so
// they ride the moving cheek skin. xy = UV centre, z = radius in UV units (z <= 0 unused),
// w = how much the UV is stretched vertically there (1 or 0 = none), keeping the spots round.
uniform vec4 freckle_color : source_color = vec4(0.0);
uniform vec4 freckle_spots[6];

float freckle_coverage(vec2 uv) {
	float covered = 0.0;
	for (int i = 0; i < 6; i++) {
		vec4 spot = freckle_spots[i];
		if (spot.z <= 0.0) continue;
		vec2 delta = uv - spot.xy;
		delta.y *= spot.w > 0.0 ? spot.w : 1.0;
		float d = length(delta) / spot.z;
		float aa = max(fwidth(d), 0.001);
		covered = max(covered, 1.0 - smoothstep(1.0 - aa, 1.0 + aa, d));
	}
	return covered;
}

// Eyebags (a board OC mod's Floor Bored, 2026-12-03): a tapered crescent tucked under each eye in
// the head's mirrored UV space (like the freckles), riding the skin, with a thin line along its
// lower edge. eyebag_arc: xy = the lower lid's circle centre (UV), z = where the crescent starts
// (radius), w = its thickness at the middle (UV). eyebag_span: x, y = start and end angle in degrees
// (0 = +u, 90 = +v, downward); the crescent tapers to nothing at both; z = the line's width (UV),
// w = vertical UV stretch. eyebag_line = the line colour (alpha 0 = no line); a second, shorter line
// runs inside the crescent (Anon: "she needs lines, straight black lines").
// Off while both colours have alpha 0 (every pony but those that set them).
uniform vec4 eyebag_color : source_color = vec4(0.0);
uniform vec4 eyebag_line : source_color = vec4(0.0);
uniform vec4 eyebag_arc = vec4(0.5373, 0.7430, 0.056, 0.014);
uniform vec4 eyebag_span = vec4(25.0, 105.0, 0.0025, 1.0);
// A thin soft shadow under the crescent (Anon: "a grey shadow underneath them, thin, very thin, close
// to the eye ... fill it with just the tiniest bit of purple"): this colour, eyebag_shadow_size UV
// thick under the middle, tapering to the corners like the crescent.
uniform vec4 eyebag_shadow : source_color = vec4(0.0);
uniform float eyebag_shadow_size = 0.0;

// x = fill coverage, y = line coverage, z = shadow coverage.
vec3 eyebag_coverage(vec2 uv) {
	vec2 d = uv - eyebag_arc.xy;
	d.y *= eyebag_span.w > 0.0 ? eyebag_span.w : 1.0;
	float r = length(d);
	float t = (degrees(atan(d.y, d.x)) - eyebag_span.x) / max(eyebag_span.y - eyebag_span.x, 1.0);
	if (t <= 0.0 || t >= 1.0) return vec3(0.0);
	float outer = eyebag_arc.z + eyebag_arc.w * sin(3.14159265 * t);
	float soft = max(fwidth(r), 0.0008);
	float fill = smoothstep(eyebag_arc.z - soft, eyebag_arc.z + soft, r) * (1.0 - smoothstep(outer - soft, outer + soft, r));
	float half_line = eyebag_span.z * 0.5 * smoothstep(0.0, 0.25, min(t, 1.0 - t));
	float line = 1.0 - smoothstep(half_line, half_line + soft, abs(r - outer));
	// The second line: halfway into the crescent, over its middle 60 %.
	float t2 = (t - 0.2) / 0.6;
	float half2 = (t2 > 0.0 && t2 < 1.0) ? eyebag_span.z * 0.5 * smoothstep(0.0, 0.3, min(t2, 1.0 - t2)) : 0.0;
	float inner = eyebag_arc.z + 0.5 * (outer - eyebag_arc.z);
	float line2 = 1.0 - smoothstep(half2, half2 + soft, abs(r - inner));
	float shadow_outer = outer + eyebag_shadow_size * sin(3.14159265 * t);
	float shadow = smoothstep(outer - soft, outer + soft, r) * (1.0 - smoothstep(shadow_outer - soft * 2.0, shadow_outer + soft, r));
	return vec3(fill, max(line * step(0.0001, half_line), line2 * step(0.0001, half2)), shadow * step(0.00001, eyebag_shadow_size));
}

// Blaze (a board OC mod's Verity, 2026-12-04: "add her nose diamond"): a narrow diamond down the
// middle of the face, between the eyes. The head's two halves share one mirrored UV layout whose
// edge is the face's centre line, so half a diamond drawn against that edge shows as a whole one.
// blaze_ab = two UV points of the centre line (top tip, then lower), blaze_cd = two more (lower
// still, bottom tip); blaze_width = half width in UV at the middle, tapering to both tips.
// Off while blaze_color has alpha 0 (every pony but those that set it). Near tier only, like freckles.
uniform vec4 blaze_color : source_color = vec4(0.0);
uniform vec4 blaze_ab = vec4(0.4481, 0.7286, 0.4592, 0.7679);
uniform vec4 blaze_cd = vec4(0.4634, 0.7960, 0.4630, 0.8040);
uniform float blaze_width = 0.016;

float blaze_segment(vec2 uv, vec2 from, vec2 to, float s0, float s1) {
	vec2 along = to - from;
	float t = clamp(dot(uv - from, along) / max(dot(along, along), 1e-8), 0.0, 1.0);
	float d = length(uv - (from + along * t));
	float s = mix(s0, s1, t);
	float half_width = blaze_width * (1.0 - abs(2.0 * s - 1.0));
	float aa = max(fwidth(d), 0.0005);
	return (1.0 - smoothstep(half_width - aa, half_width + aa, d)) * step(0.0005, half_width);
}

float blaze_coverage(vec2 uv) {
	vec2 a = blaze_ab.xy; vec2 b = blaze_ab.zw; vec2 c = blaze_cd.xy; vec2 d = blaze_cd.zw;
	float l1 = length(b - a); float l2 = length(c - b); float l3 = length(d - c);
	float total = max(l1 + l2 + l3, 1e-6);
	float covered = blaze_segment(uv, a, b, 0.0, l1 / total);
	covered = max(covered, blaze_segment(uv, b, c, l1 / total, (l1 + l2) / total));
	return max(covered, blaze_segment(uv, c, d, (l1 + l2) / total, 1.0));
}

vec3 freckled(vec3 surface, vec3 shade_ratio, vec2 uv) {
	if (blaze_color.a > 0.0) surface = mix(surface, blaze_color.rgb * shade_ratio, blaze_coverage(uv) * blaze_color.a);
	if (eyebag_color.a > 0.0 || eyebag_line.a > 0.0) {
		vec3 bag = eyebag_coverage(uv);
		surface = mix(surface, eyebag_shadow.rgb * shade_ratio, bag.z * eyebag_shadow.a);
		surface = mix(surface, eyebag_color.rgb * shade_ratio, bag.x * eyebag_color.a);
		surface = mix(surface, eyebag_line.rgb, bag.y * eyebag_line.a);
	}
	if (freckle_color.a <= 0.0) return surface;
	return mix(surface, freckle_color.rgb * shade_ratio, freckle_coverage(uv) * freckle_color.a);
}
