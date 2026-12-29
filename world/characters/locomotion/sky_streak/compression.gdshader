shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

uniform float squeeze = 0.;
uniform float phase = 0.;
varying float theta;
void vertex() {
	theta = UV.x * 6.283185;
	float ripples = sin(theta*11. + phase*8.) + .46*sin(theta*19.-phase*14.);
	VERTEX.xy *= .86 + .32*squeeze + UV.y*UV.y*.042*ripples;
	VERTEX.z *= 1. + .52*squeeze;
}
void fragment() {
	float t = UV.y;
	float lane = abs(fract(theta*2.22817+sin(t*4.)*.064)-.5);
	float wisps = (1.-smoothstep(.004,.07,lane)) * smoothstep(.06,.38,t)*(1.-smoothstep(.42,1.,t));
	float lip = 1.-smoothstep(.0,.058,abs(t-.201-.038*sin(11.*theta)));
	float wave = fract(.87-t*1.52+phase*2.8);
	float mist = (1.-smoothstep(0.,.23,wave))*(1.-t)*.25;
	float rim = pow(max(1.-abs(dot(NORMAL,VIEW)),0.),2.);
	vec3 col = mix(vec3(.43,.82,1.),vec3(1.,.91,.68),.5+.5*sin(theta*3.+t*2.7));
	ALBEDO = mix(col,vec3(1.08,1.21,1.25),.70*rim+wisps*.30);
	ALPHA = min(.74, (.12+.44*rim+wisps*.66+lip*.44+mist)*(1.-smoothstep(.35,1.,t))) * squeeze * smoothstep(.57,1.45,length(VERTEX));
}
