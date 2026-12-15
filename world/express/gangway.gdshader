shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap;

// Each half folds to the face of its own coach. Position and axes
// are given relative to the centre of the coupler to retain precision.
instance uniform vec4 bow_right = vec4(1.,0.,0.,1.);
instance uniform vec4 bow_up = vec4(0.,1.,0.,1.);
instance uniform vec4 stern_right = vec4(1.,0.,0.,1.);
instance uniform vec4 stern_up = vec4(0.,1.,0.,1.);
varying vec3 thread;

void vertex() {
	float t = .5 + VERTEX.z;
	vec3 a = VERTEX.x*bow_right.xyz + VERTEX.y*bow_up.xyz;
	vec3 b = VERTEX.x*stern_right.xyz + VERTEX.y*stern_up.xyz;
	VERTEX = mix(a,b,t)+vec3(0.,0.,VERTEX.z*bow_right.w);
	thread = pow(max(COLOR.rgb,vec3(0.)),vec3(2.2));
}
void fragment() {
	if (dot(NORMAL,VIEW)<0.) NORMAL=-NORMAL;
	ALBEDO=thread;
	EMISSION=thread*vec3(.243,.169,.162);
	ROUGHNESS=.817;
}
