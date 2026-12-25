shader_type spatial;
render_mode cull_disabled;

// The U channel tags the cloth in this one-surface shop sample.
// Pale stitching, buttons and pocket square retain the source colour.
varying vec2 textile;
varying flat int section;
uniform vec4 pants_tint : source_color;
uniform sampler2D pants_pattern : filter_linear_mipmap, repeat_enable;
uniform float pants_scale;
uniform vec4 suit_tint : source_color;
uniform sampler2D suit_pattern : filter_linear_mipmap, repeat_enable;
uniform float suit_scale;
uniform vec4 shirt_tint : source_color;
uniform sampler2D shirt_pattern : filter_linear_mipmap, repeat_enable;
uniform float shirt_scale;
uniform vec4 tie_tint : source_color;
uniform sampler2D tie_pattern : filter_linear_mipmap, repeat_enable;
uniform float tie_scale;

void vertex() {
	section = int(round(UV.x*8.));
	textile = vec2(VERTEX.x, VERTEX.z + VERTEX.y*.42);
}

vec3 printed(vec3 colour, sampler2D weave, float repeat_scale) {
	float stripe = texture(weave, textile * repeat_scale).r;
	return colour * (1. + (stripe-.5)*.42*step(.01, repeat_scale));
}

void fragment() {
	vec3 colour = COLOR.rgb;
	if (section==1) colour=printed(pants_tint.rgb,pants_pattern,pants_scale);
	if (section==2 || section==3) colour=printed(suit_tint.rgb,suit_pattern,suit_scale);
	if (section==3) colour=colour*.71+vec3(.019,.019,.027);
	if (section==4) colour=printed(tie_tint.rgb,tie_pattern,tie_scale);
	if (section==5) colour=printed(shirt_tint.rgb,shirt_pattern,shirt_scale);
	ALBEDO=colour;
	ROUGHNESS=section==0 ? .31 : .76;
}
