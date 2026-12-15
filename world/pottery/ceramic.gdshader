shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform vec4 ground : source_color = vec4(0.96,0.88,0.76,1.);
uniform sampler2D glaze : source_color, filter_linear, repeat_disable;
uniform bool painted = false;
void fragment(){
	float t = 1.0 - UV.y;
	vec3 body = ground.rgb;
	float in_wall = 1.0 - step(0., t);
	float shadow = smoothstep(.0,.15,t);
	float edge = max(step(.968,t),max(step(.0,t)*step(t,.023),step(.045,t)*step(t,.059)));
	body *= (1.-in_wall*.32) * (.79+.21*shadow);
	if (painted) {
		vec4 pigment=texture(glaze,UV);
		body=mix(body,pigment.rgb,pigment.a * (1.-in_wall));
	}
	ALBEDO=mix(body,vec3(.94,.49,.103),edge);
	ROUGHNESS=mix(.319,.26,edge);
	METALLIC=edge*.407;
	SPECULAR=.345;
}

