// Liquid rainbow: the falls, the stream and the arch of Cloudsdale, and the lake below it.
global uniform vec4 interior_light;

const vec3 RB_BANDS[7] = vec3[7](vec3(0.93, 0.07, 0.12), vec3(0.98, 0.30, 0.05), vec3(0.99, 0.76, 0.06),
	vec3(0.09, 0.66, 0.18), vec3(0.05, 0.60, 0.90), vec3(0.09, 0.18, 0.84), vec3(0.44, 0.10, 0.74));

// 0 at night, 1 by day. The same measure the city's own surfaces use.
float rb_day() {
	return smoothstep(0.105, 0.345, dot(interior_light.rgb, vec3(0.21, 0.715, 0.075)));
}

float rb_seed(vec2 cell) {
	vec3 v = fract(vec3(cell.xyx) * vec3(0.1015, 0.1032, 0.0974));
	v += dot(v, v.yzx + 33.33);
	return fract((v.x + v.y) * v.z);
}

float rb_wave(vec2 st) {
	vec2 cell = floor(st);
	vec2 u = fract(st);
	u = u * u * (3.0 - 2.0 * u);
	return mix(mix(rb_seed(cell), rb_seed(cell + vec2(1.0, 0.0)), u.x),
		mix(rb_seed(cell + vec2(0.0, 1.0)), rb_seed(cell + 1.0), u.x), u.y);
}

// Red at 0, violet at 1, with a soft step between two colours.
vec3 rb_bands(float t) {
	float p = clamp(t * 7.0 - 0.5, 0.0, 5.999);
	int i = int(p);
	return mix(RB_BANDS[i], RB_BANDS[i + 1], smoothstep(0.22, 0.78, fract(p)));
}

// The same colours without an end, for swirls.
vec3 rb_ring(float t) {
	float p = fract(t) * 7.0;
	int i = min(int(p), 6);
	return mix(RB_BANDS[i], RB_BANDS[(i + 1) % 7], smoothstep(0.15, 0.85, fract(p)));
}

// Running water. across: 0 to 1 over the width; wide: that width in metres; travel: seconds the water
// has run to get here, so that threads stretch where it speeds up; churn: 0 smooth, 1 mostly froth.
// rgb is the colour, a the froth.
vec4 rb_run(float across, float wide, float travel, float churn, float seed, float time) {
	float metres = fwidth(across) * wide;
	float close = 1.0 - smoothstep(0.12, 0.9, metres);
	float mid = 1.0 - smoothstep(1.2, 7.0, metres);
	float at = across * wide;
	float t = travel - time;
	float rope = mix(0.5, rb_wave(vec2(at * 0.33 + seed * 37.0, t * 0.55)), mid);
	float thread = 0.5;
	if (close > 0.0) {
		thread = 0.62 * rb_wave(vec2(at * 2.1 + seed * 19.0, t * 1.7)) + 0.38 * rb_wave(vec2(at * 6.7, t * 4.3 + seed * 11.0));
		thread = mix(0.5, thread, close);
	}
	vec3 colour = rb_bands(clamp(across + (rope - 0.5) * 0.17 + (thread - 0.5) * 0.05, 0.0, 1.0));
	colour *= 0.78 + 0.30 * rope + 0.26 * thread;
	float rim = smoothstep(0.33, 0.5, abs(across - 0.5));
	float froth = smoothstep(0.60, 0.92, thread * 0.55 + rope * 0.38 + churn * 0.42 + rim * 0.20);
	return vec4(mix(colour, vec3(0.93, 0.96, 1.0), froth * 0.86), froth);
}

// The lake: colours drift and curl, and wash out in rings from every place a fall lands.
// ring: metres from the nearest one. a is the froth.
vec4 rb_pool(vec2 xz, float ring, float time) {
	vec2 p = xz * 0.0105;
	vec2 bend = vec2(rb_wave(p * 1.9 + vec2(time * 0.011, 3.1)), rb_wave(p * 1.9 + vec2(8.3, -time * 0.013))) - 0.5;
	float field = rb_wave(p + bend * 1.9) * 1.7 + rb_wave(p * 3.7 + bend * 2.6) * 0.32 + ring * 0.0085 - time * 0.017;
	vec3 colour = rb_ring(field);
	float rough = rb_wave(xz * 0.42 + vec2(time * 0.7, -time * 0.5)) * 0.6 + rb_wave(xz * 1.3 - vec2(time, time * 0.8)) * 0.4;
	float froth = 1.0 - smoothstep(-1.0, 9.0, ring + (rough - 0.5) * 16.0);
	float wash = sin((ring + (rough - 0.5) * 3.0) * 0.62 - time * 2.6);
	froth = max(froth, smoothstep(0.55, 1.0, wash) * exp(-max(ring, 0.0) * 0.055) * 0.55 * smoothstep(0.3, 0.6, rough));
	return vec4(colour, froth);
}
