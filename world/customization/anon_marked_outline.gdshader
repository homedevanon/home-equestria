// Hidden punctuation parks just under the skin. Expanding its hull
// would expose black specks along the temple during a change of pose.
shader_type spatial;
render_mode cull_front, unshaded, depth_draw_never;

uniform vec4 outline_color : source_color = vec4(.06, .075, .06, 1.);
uniform float outline_width = .0016;
uniform float brightness = 1.0;

void vertex() {
	if (UV2.x < .75) VERTEX += normalize(NORMAL) * outline_width;
}

void fragment() {
	if (UV2.x > .75) discard;
	ALBEDO = outline_color.rgb * brightness;
}
