// The haze of the sky, as rainbow.gd reads it twice a second: colour and density, then begin, end and curve.
uniform vec4 rb_haze = vec4(0.0);
uniform vec3 rb_haze_span = vec3(1.0, 2.0, 1.0);

// The engine's own depth fog, but it never takes the last of the colour: a rainbow shows through rain and snow.
vec4 rb_air(float metres) {
	float veil = pow(smoothstep(rb_haze_span.x, rb_haze_span.y, metres), rb_haze_span.z) * rb_haze.a;
	// Far haze takes the tone of the sky behind it, which is darker than the haze itself.
	return vec4(rb_haze.rgb * 0.70, min(veil, 0.56));
}
