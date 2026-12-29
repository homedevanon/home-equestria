shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never, shadows_disabled;
// Glass covers and jars in Cantertown's public rooms (v0.5.1): clear in the middle, a pale rim.
global uniform vec4 interior_light;
void fragment() {
	float rim = pow(max(1.0 - abs(dot(NORMAL, VIEW)), 0.0), 2.2);
	float day = smoothstep(.12, .35, dot(interior_light.rgb, vec3(.2126, .7152, .0722)));
	ALBEDO = vec3(.78, .93, 1.0) * mix(.42, 1.0, day);
	ALPHA = .07 + .50 * rim;
}
