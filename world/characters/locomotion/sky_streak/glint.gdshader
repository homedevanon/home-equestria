shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add;

uniform float phase = 0.;
void fragment() {
	vec2 p = UV*2.-1.;
	float r = length(p);
	vec2 a = abs(p);
	vec2 b = abs(vec2(p.x+p.y,p.x-p.y)*.707);
	float star = 1.-smoothstep(.05,.46,r*.43+min(a.x,a.y)*(8.+phase*17.));
	float echo = 1.-smoothstep(.03,.42,r*.71+min(b.x,b.y)*10.);
	float light = star*.87 + .35*echo + exp(-r*r*13.)*.52;
	ALBEDO = mix(vec3(.34,.64,1.),vec3(1.,.96,.76),light*.72);
	ALPHA = clamp(light,0.,.85)*(1.-smoothstep(.06,.62,phase));
}
