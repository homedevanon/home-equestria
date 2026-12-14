// The mirror pool (Too Many Pinkie Pies; mirror_pool.gd): a pool sunk a little into the ground, faked on
// a flat patch lying on the ground over it, drawn like the show's (the water is an
// opaque cartoon mirror, not a view into depth, and the white lines in the art are the bank's edges seen
// in it). Each fragment follows the view ray down to the water at `water_y`, or into the short bank above
// it (straight down under the outline) where that comes first: so only the far bank shows, a dark band,
// as in the show. The water is opaque: brighter where it is seen at a glancing angle (it mirrors the
// light), a soft band of reflected light across it, lines of light hanging from the far rim and fading
// in and out (edge_lines), rings where something broke it, and the glow when the magic works. Outside the
// outline the patch is cut away and the ground shows. Object space: the ground at the middle at y = 0,
// the outline in the xz plane, sized by `half_size`.
shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;

uniform vec2 half_size = vec2(3.0, 2.1);
uniform float water_y = -0.2;
uniform vec3 bank : source_color = vec3(0.16, 0.35, 0.39);
uniform vec3 water_near : source_color = vec3(0.17, 0.66, 0.72);
uniform vec3 water : source_color = vec3(0.26, 0.79, 0.79);
uniform vec3 water_light : source_color = vec3(0.50, 0.88, 0.84);
uniform vec3 glint : source_color = vec3(0.86, 1.0, 1.0);
// Daylight on the pool (the body sets it from the time of day), and the magic's glow (0-1).
uniform float light = 1.0;
uniform float glow = 0.0;
// Rings spreading on the water, up to four at once: each (x, z) where it started in object space, and
// its age in seconds in z (below 0: none). They add up, as ripples do: crest on crest rises higher, a
// crest on a trough flattens, and each ring goes on through the others.
uniform vec4 ripples[4];

varying vec3 local;
varying vec3 eye;

// The outline: an ellipse wobbled into the show's lobed shape. Negative inside, about metres.
float outline(vec2 p) {
	vec2 q = p / half_size;
	float a = atan(q.y, q.x);
	float r = 1.0 + 0.07 * sin(3.0 * a + 0.6) + 0.045 * sin(5.0 * a + 2.1) + 0.03 * sin(2.0 * a - 1.0);
	return (length(q) - r) * min(half_size.x, half_size.y);
}

// Places round the rim that may have a line hanging from them (edge_lines).
const float LINES = 28.0;

float hash2(vec2 c) {
	return fract(sin(dot(c, vec2(127.1, 311.7))) * 43758.5453);
}

// Lines of light hanging from the far rim, as the show draws the bank's edges seen in its mirror-like
// water (the lines in the art are the edges below the water, not glints; a gentle fade
// in and out for a slight, mysterious current). From the water point `p` along the line of sight away
// from the viewer to where it leaves the pool: a line belongs to a fixed place on the rim and runs from
// just below it towards the viewer, so it stands upright on screen; each has its own length and fades in
// and out on its own slow beat.
float edge_lines(vec2 p) {
	vec2 away = normalize(p - eye.xz + vec2(0.0001));
	// Where the line of sight leaves: inside the ellipse a little wider than the lobes, then halved down.
	vec2 big = half_size * 1.15;
	float a2 = dot(away / big, away / big);
	float b = 2.0 * dot(p / big, away / big);
	float c = dot(p / big, p / big) - 1.0;
	float lo = 0.0;
	float hi = (-b + sqrt(max(b * b - 4.0 * a2 * c, 0.0))) / (2.0 * a2);
	for (int k = 0; k < 10; k++) {
		float mid = 0.5 * (lo + hi);
		if (outline(p + away * mid) > 0.0) { hi = mid; } else { lo = mid; }
	}
	vec2 rim = p + away * hi;
	float place = atan(rim.y / half_size.y, rim.x / half_size.x) / TAU * LINES;
	float slot = floor(place + 0.5);
	float id = mod(slot, LINES);
	if (hash2(vec2(id, 1.0)) < 0.4) return 0.0;
	float across = abs(place - slot - (hash2(vec2(id, 2.0)) - 0.5) * 0.5) * TAU / LINES * length(rim);
	float reach = 0.6 + 1.4 * hash2(vec2(id, 3.0));
	float body = smoothstep(0.04, 0.1, hi) * (1.0 - smoothstep(reach * 0.55, reach, hi));
	float thin = 1.0 - smoothstep(0.015, 0.04, across);
	float beat = 0.5 + 0.5 * sin(TIME * (0.35 + 0.3 * hash2(vec2(id, 4.0))) + TAU * hash2(vec2(id, 5.0)));
	return thin * body * smoothstep(0.15, 0.85, beat);
}

void vertex() {
	local = VERTEX;
	eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

void fragment() {
	if (outline(local.xz) > 0.0) {
		discard;
	}
	vec3 dir = normalize(local - eye);
	vec3 colour;
	// Down to the water; where the ray would meet it outside the outline, it met the bank on the way
	// (the far side; the outline is near enough convex that it cannot leave and come back).
	float to_water = dir.y < -0.0001 ? max((water_y - local.y) / dir.y, 0.0) : 0.0;
	if (dir.y >= -0.0001 || outline((local + dir * to_water).xz) > 0.0) {
		colour = bank;
	} else {
		vec3 at = local + dir * to_water;
		// Opaque, mirror-like: deeper cyan looking down into it near the viewer, brighter at a glancing
		// angle further off, with a soft band of reflected light between.
		float glancing = 1.0 - clamp(-dir.y, 0.0, 1.0);
		colour = mix(water_near, water, smoothstep(0.25, 0.6, glancing));
		colour = mix(colour, water_light, smoothstep(0.62, 0.95, glancing) * 0.8);
		colour += vec3(0.07, 0.08, 0.07) * exp(-pow((glancing - 0.7) / 0.06, 2.0));
		colour = mix(colour, glint, edge_lines(at.xz) * 0.7 * smoothstep(0.3, 0.6, glancing));
		float rings = 0.0;
		for (int i = 0; i < 4; i++) {
			float age = ripples[i].z;
			if (age < 0.0) continue;
			float from = length(at.xz - ripples[i].xy);
			rings += sin(from * 14.0 - age * 7.0) * exp(-age * 0.9) * exp(-from * 0.6);
		}
		colour += vec3(0.18, 0.22, 0.22) * max(rings, 0.0);
	}
	ALBEDO = colour * light + vec3(0.25, 0.45, 0.45) * glow;
}
