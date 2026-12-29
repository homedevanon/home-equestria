// One water for rivers, canals, lakes, fountains, pools and the sea: small ripples, sky, shade and sun sparkle.
// Used by inland_water.gdshader and ocean/ocean_surface.gdshader, in both visual styles.
#ifndef WATER_SURFACE
#define WATER_SURFACE

// The shallow colour of inland_water.gdshader in linear light, for surfaces without its uniforms.
const vec3 WATER_SHALLOW = vec3(0.0137, 0.214, 0.254);
// Two layers of small ripples: metres per repeat of the finest wave map, and how steep each one is.
const vec2 RIPPLE_SIZE = vec2(2.9, 1.13);
const vec2 RIPPLE_STEEP = vec2(0.70, 0.55);

// 1 near the eye, 0 where a pixel covers too much water to hold a ripple: nothing shimmers far off.
float ripple_near(float footprint) {
	return 1.0 - smoothstep(0.05, 0.30, footprint);
}

// Where each layer reads the wave map. The second one is turned, so the two never line up.
vec2 ripple_uv_a(vec2 at) {
	return at / RIPPLE_SIZE.x;
}
vec2 ripple_uv_b(vec2 at) {
	return vec2(at.x * 0.8 - at.y * 0.6, at.x * 0.6 + at.y * 0.8) / RIPPLE_SIZE.y + vec2(0.31, 0.77);
}

// Both layers together. xy: slope, z: how much the crests gather the light (bright lines on a shallow bed).
vec3 ripple_join(vec4 a, vec4 b, vec2 weight) {
	vec2 w = RIPPLE_STEEP * weight;
	vec2 turned = vec2(b.x * 0.8 + b.y * 0.6, b.y * 0.8 - b.x * 0.6);
	return vec3(a.xy * w.x + turned * w.y, -(a.z + a.w) * w.x - (b.z + b.w) * w.y);
}

// The same without wave maps (classic sea, lowest preset, standalone headset): four bent wave trains.
vec3 ripple_plain(vec2 at, float t) {
	vec2 p = at + 0.31 * sin(at.yx * vec2(0.83, 0.71) + t * vec2(0.37, 0.29));
	vec4 crest = vec4(dot(p, vec2(4.9, 3.1)), dot(p, vec2(-3.3, 6.7)), dot(p, vec2(8.7, -5.9)), dot(p, vec2(-11.3, -7.1)))
		- t * vec4(3.1, 3.6, 4.3, 4.9);
	vec4 s = cos(crest) * vec4(0.034, 0.031, 0.027, 0.023);
	return vec3(s.x * 0.85 - s.y * 0.44 + s.z * 0.83 - s.w * 0.85, s.x * 0.53 + s.y * 0.90 - s.z * 0.56 - s.w * 0.53,
		dot(sin(crest), vec4(0.05, 0.05, 0.045, 0.04)));
}

// How much sky the surface shows: two soft steps over an even rise toward grazing angles.
float water_sky(float grazing) {
	float steps = smoothstep(0.15, 0.22, grazing) * 0.45 + smoothstep(0.40, 0.49, grazing) * 0.55;
	return mix(steps, smoothstep(0.015, 0.70, grazing), 0.5);
}

// Light on the body of the water. It never goes fully dark in its own shade.
float water_shade(float ndl) {
	return mix(0.48, 1.0, smoothstep(-0.12, 0.42, ndl));
}

// The sun on the ripples: hard points of light. Weak light (the moon, `lit` its colour times energy) only glimmers.
float water_sparkle(vec3 n, vec3 v, vec3 l, float power, vec3 lit) {
	vec3 middle = v + l;
	middle = dot(middle, middle) > 0.0 ? normalize(middle) : n;   // light exactly behind the view
	float spec = pow(max(dot(n, middle), 0.0), power);
	return smoothstep(0.20, 0.46, spec) * step(0.0, dot(n, l)) * mix(0.3, 1.0, smoothstep(0.15, 1.6, max(lit.r, max(lit.g, lit.b))));
}
#endif
