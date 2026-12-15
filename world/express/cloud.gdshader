shader_type spatial;
render_mode unshaded, cull_back;
global uniform vec4 interior_light;
varying vec3 mist;

void vertex() {
	vec3 n = normalize((MODEL_MATRIX*vec4(NORMAL,0.)).xyz);
	vec3 cream = pow(max(COLOR.rgb,vec3(0.)),vec3(2.2));
	float day = clamp(dot(interior_light.rgb,vec3(.21,.715,.075))*2.,.06,1.);
	mist = cream * mix(vec3(.22,.22,.29),vec3(1.),day)*(.88+.18*n.y);
}

void fragment() {
	ALBEDO=mist;
}
