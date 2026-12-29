shader_type spatial;
render_mode unshaded, cull_disabled;

// The lantern pools on the cut stone and the colours of the geode are
// baked on the lining. Only the small mineral highlights move.
varying vec3 colour;
varying float mineral;
varying float bulb;
varying vec3 world_pos;

void vertex() {
	colour = pow(max(COLOR.rgb,vec3(0.)),vec3(2.2));
	mineral = float(COLOR.a>.28 && COLOR.a<.37);
	bulb = float(COLOR.a>.52 && COLOR.a<.71);
	world_pos = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
}
void fragment() {
	vec3 value = colour;
	if (mineral+bulb>.01) {
		float t = dot(world_pos, vec3(.637,.926,.73)) + TIME*.84;
		float gleam = pow(max(1.-abs(dot(NORMAL,VIEW)),0.),4.);
		value += value * (mineral*(.23*gleam+.104*sin(t)) + bulb*(.88+.06*cos(t*.48)));
	}
	ALBEDO = value;
}

