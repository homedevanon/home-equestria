// Drawn details of the show look (v0.5.1), shared by Horseville's ground and Cantertown's streets: loose groups of pale stones, short
// curved scuffs and curls. They depend on the place only, so nothing swims or repeats.
vec2 sg_hash(vec2 c) {
	vec3 p = fract(vec3(c.xyx) * vec3(.1031, .1030, .0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.xx + p.yz) * p.zy);
}
// Pale stones in small loose groups, one cell of 5.2 m each. x = stone, y = its darker foot.
vec2 sg_stones(vec2 xz) {
	vec2 out_ = vec2(0.0);
	vec2 home = floor(xz / 5.2);
	vec2 pick = sg_hash(home + 17.0);
	if (pick.x > .42) return out_;
	vec2 mid = (home + .3 + .4 * sg_hash(home + 3.0)) * 5.2;
	for (int i = 0; i < 6; i++) {
		vec2 r = sg_hash(home * 7.0 + float(i) * 1.7);
		vec2 q = sg_hash(home * 3.0 + float(i) * 2.9 + 40.0);
		if (float(i) > 2.0 + pick.y * 4.0) break;
		float turn = 2.399 * float(i) + pick.y * 6.28;
		vec2 at = mid + vec2(cos(turn), sin(turn)) * (i == 0 ? 0.0 : .34 + .16 * float(i) * r.x);
		vec2 d = xz - at; float a = q.y * 3.14;
		d = vec2(d.x * cos(a) + d.y * sin(a), d.y * cos(a) - d.x * sin(a));
		vec2 size = vec2(.13 + .13 * r.y, .09 + .07 * q.x);
		float k = pow(pow(abs(d.x / size.x), 2.5) + pow(abs(d.y / size.y), 2.5), .4);
		out_.x = max(out_.x, 1.0 - smoothstep(.90, 1.02, k));
		vec2 e = d + vec2(-.012, -.028);
		float k2 = pow(pow(abs(e.x / (size.x * 1.08)), 2.5) + pow(abs(e.y / (size.y * 1.12)), 2.5), .4);
		out_.y = max(out_.y, 1.0 - smoothstep(.92, 1.06, k2));
	}
	return out_;
}
// Short curved scuffs, and now and then a curl, in cells of 4.6 m.
float sg_strokes(vec2 xz, out float curl) {
	curl = 0.0;
	vec2 home = floor(xz / 4.6);
	vec2 pick = sg_hash(home + 91.0); vec2 r = sg_hash(home + 57.0);
	vec2 d = xz - (home + .32 + .36 * r) * 4.6;
	float turn = pick.y * 6.283;
	d = vec2(d.x * cos(turn) + d.y * sin(turn), d.y * cos(turn) - d.x * sin(turn));
	if (pick.x < .16) {
		float rad = length(d); float ang = atan(d.y, d.x) / 6.28318 + .5;
		float pitch = .17;
		float arm = abs(fract(rad / pitch - ang) - .5) * pitch;
		float in_ = step(rad, .46) * step(.05, rad);
		curl = (1.0 - smoothstep(.016, .030, pitch * .5 - arm)) * in_;
		return 0.0;
	}
	if (pick.x < .50) {
		float bow = 1.1 + 2.2 * r.x; float along = d.x / (.36 + .5 * r.y);
		if (abs(along) >= 1.0) return 0.0;
		float line = abs(d.y - (d.x * d.x) / (2.0 * bow));
		float thick = .026 * sqrt(1.0 - along * along);
		return 1.0 - smoothstep(thick * .7, thick + .006, line);
	}
	return 0.0;
}
float sg_noise(vec2 p) {
	vec2 c = floor(p); vec2 f = p - c; f = f * f * (3.0 - 2.0 * f);
	return mix(mix(sg_hash(c).x, sg_hash(c + vec2(1.0, 0.0)).x, f.x), mix(sg_hash(c + vec2(0.0, 1.0)).x, sg_hash(c + vec2(1.0, 1.0)).x, f.x), f.y);
}
