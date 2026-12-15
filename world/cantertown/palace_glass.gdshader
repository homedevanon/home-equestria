shader_type spatial;
render_mode cull_disabled, ambient_light_disabled, diffuse_lambert;
uniform sampler2D mural : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
global uniform vec4 interior_light;
void fragment() {
	vec3 pane = texture(mural, UV).rgb;
	float sky = smoothstep(.1,.53,dot(interior_light.rgb,vec3(.2126,.7152,.0722)));
	ALBEDO = pane * .17;
	EMISSION = pane * mix(.345,1.16,sky);
	ROUGHNESS = .43;
	SPECULAR = .12;
}
void light() {
	if (!LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT += abs(dot(NORMAL,LIGHT)) * ATTENUATION * LIGHT_COLOR / PI;
	}
}

