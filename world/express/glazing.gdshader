shader_type spatial;
render_mode cull_disabled, unshaded, blend_mix, depth_draw_never, fog_disabled;

// A clear interior and a tinted outside reflection. The streak lies on
// the pane itself, so it stays put as the two eyes move past it.
global uniform vec4 interior_light;
varying vec3 tint;
varying vec3 local;
varying float inside_view;

void vertex() {
	local = VERTEX;
	tint = pow(max(COLOR.rgb, vec3(0.)),vec3(2.2));
	vec3 eye = (inverse(MODELVIEW_MATRIX)*vec4(0.,0.,0.,1.)).xyz;
	inside_view = float(abs(eye.x) < 1.66 && abs(eye.z) < 4.2);
}

void fragment() {
	float daylight = clamp(dot(interior_light.rgb, vec3(.21,.715,.075))*1.7, .28, 1.);
	float f = 1.-abs(dot(NORMAL,VIEW));
	float line = fract((local.y + .416*local.z - .527*local.x)*.48);
	float reflected = smoothstep(.482,.51,line)*(1.-smoothstep(.657,.694,line));
	reflected += smoothstep(.747,.767,line)*(1.-smoothstep(.784,.81,line))*.72;
	ALBEDO = mix(tint,vec3(.95,1.,1.),.59*reflected)*daylight;
	float coating = .37 + .36 * reflected + .15 * f*f;
	ALPHA = mix(coating,.066+.041*reflected,inside_view);
}
