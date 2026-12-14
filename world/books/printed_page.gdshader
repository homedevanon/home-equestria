shader_type spatial;
render_mode unshaded, fog_disabled;

// Blend the printed pixels as ink coverage. Interpolating already-linear
// paper and ink makes a half-covered black stroke look pale grey.
uniform sampler2D impression : filter_linear_mipmap, repeat_disable, hint_default_white;
uniform bool reverse_ink = false;
uniform bool title_leaf = false;
uniform bool blank = true;

void fragment() {
	vec2 texel = UV * vec2(textureSize(impression,0));
	float width = max(length(dFdx(texel)),length(dFdy(texel)));
	// The room's low-detail texture bias costs hairlines and punctuation.
	// Choose a mip for the footprint of the page in this eye instead.
	float level = max(0.,log2(max(width,1.))-.42);
	vec3 c = textureLod(impression,UV,level).rgb;
	if (!title_leaf) {
		if (reverse_ink) c = 1.-c;
		float value = dot(c,vec3(.2126,.7152,.0722));
		c *= mix(.59,1.,smoothstep(.18,.86,value));
		if (reverse_ink) c = 1.-c;
	}
	if (blank) c = vec3(.93,.9,.81);
	if (!OUTPUT_IS_SRGB) {
		c = mix(c/12.92,pow((c+.055)/1.055,vec3(2.4)),step(vec3(.04045),c));
	}
	ALBEDO = c;
}
