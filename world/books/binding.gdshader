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
