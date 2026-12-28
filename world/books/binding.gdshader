shader_type spatial;
render_mode cull_back;

// A full jacket and a strip of spine type share a single layer. Resting
// copies index the set by instance, a held copy uses its own high-res layer.
uniform sampler2DArray sheets : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float plate = -1.0;
// Only the one-copy overlay used when browsing advances from the row.
uniform bool browsing = false;
uniform bool spine_only = false;
varying flat float story;

void vertex() {
	story = plate < 0.0 ? INSTANCE_CUSTOM.x : plate;
	// Moves nothing: depth and colour are then drawn by this one shader (black books on AMD, world/look/one_depth.gd).
	VERTEX = VERTEX;
}

// Show look (v0.5.1): dark leather becomes clear full colour, grey leather takes one of six show inks.
vec3 cheerful(vec3 ink) {
	vec3 p = pow(ink, vec3(0.45455));
	float high = max(p.r, max(p.g, p.b));
	float s = (high - min(p.r, min(p.g, p.b))) / max(high, 0.001);
	int pick = int(mod(floor(story * 7.0 + 0.5), 6.0));
	vec3 dye = pick == 0 ? vec3(0.93, 0.38, 0.56) : pick == 1 ? vec3(0.36, 0.67, 0.93) : pick == 2 ? vec3(0.98, 0.74, 0.32)
		: pick == 3 ? vec3(0.62, 0.48, 0.90) : pick == 4 ? vec3(0.43, 0.80, 0.55) : vec3(0.96, 0.52, 0.36);
	vec3 clear_ink = mix(p / max(high, 0.02), vec3(1.0), 0.14) * (0.72 + 0.28 * high);
	clear_ink = mix(dye * (0.86 + 0.3 * high), clear_ink, smoothstep(0.16, 0.34, s) * smoothstep(0.06, 0.14, high));
	return pow(mix(clear_ink, p, smoothstep(0.62, 0.85, high)), vec3(2.2));
}

void fragment() {
	vec2 uv = UV;
	vec3 ink;
	if (spine_only && uv.x < .859) {
		// A board glimpsed between upright neighbours. Copies displayed
		// face up and books in hand always carry the full jacket.
		float inset = max(abs(uv.x-.43)*2.56,abs(uv.y-.5)*2.22);
		float rule = 1.0 - smoothstep(.005,.023,abs(inset-1.0));
		ink = mix(textureLod(sheets,vec3(.02,.016,story),0.0).rgb,vec3(.9,.52,.16),rule);
	} else if (uv.x < 1.0) {
		if (spine_only) uv.x = (uv.x * 1024.0 - 878.0) / 146.0;
		ink = texture(sheets, vec3(uv,story)).rgb;
	} else if (uv.x < 2.0) {
		ink = textureLod(sheets, vec3(.016,.016,story),0.0).rgb * .62;
	} else if (uv.x < 3.0) {
		float leaf = 0.045 * sin(uv.y * 160.0) * (1.0 - smoothstep(.005,.04, fwidth(uv.y)));
		ink = vec3(.93,.78,.53) * (.88 + leaf);
	} else if (uv.x < 4.0) {
		ink = vec3(.94,.56,.15);
	} else {
		vec2 p = abs(vec2(uv.x-4.5, uv.y-.5));
		float edge = max(p.x, p.y);
		float rim = 1.0 - smoothstep(.002,.006,abs(edge-.441));
		float seal = (1.0 - smoothstep(.08,.085,dot(p,vec2(1.0,.68)))) * smoothstep(.04,.045,dot(p,vec2(1.0,.68)));
		ink = mix(textureLod(sheets, vec3(.016,.016,story),0.0).rgb * .86, vec3(.88,.51,.15), max(rim,seal));
	}
	if (uv.x < 2.0 || uv.x >= 4.0) ink = cheerful(ink);
	vec3 gleam = vec3(0.0);
	if (browsing && uv.x > .859 && uv.x < 1.0) {
		float trim = max(abs(uv.x - .924) * 17.5, abs(uv.y - .5) * 2.05);
		gleam = vec3(.11,.61,1.0) * (.18 + .84 * smoothstep(.81,.91,trim));
	}
	ALBEDO = ink;
	EMISSION = ink * .11 + gleam;
	ROUGHNESS = .79;
	SPECULAR = .16;
}
