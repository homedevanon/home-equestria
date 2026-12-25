shader_type spatial;
// Spray and mist where a fall lands. Cards that turn to the eye, soft on every side; the water's
// surface cuts them at the bottom. No depth is read, so it costs the headset nothing extra.
render_mode blend_mix, depth_draw_never, cull_disabled, world_vertex_coords, shadows_disabled, specular_disabled;

#include "res://world/cloudsdale/rainbow.gdshaderinc"

// Custom: width, height, seed, density.
varying flat vec4 form;
varying flat float eye;

void vertex() {
	form = INSTANCE_CUSTOM;
	vec3 at = MODEL_MATRIX[3].xyz;
	vec3 away = at - CAMERA_POSITION_WORLD;
	eye = length(away);
	vec3 right = normalize(vec3(-away.z, 0.0, away.x) + vec3(0.0001, 0.0, 0.0));
	float breath = 1.0 + 0.06 * sin(TIME * 0.6 + form.z * 40.0);
	VERTEX = at + right * (UV.x - 0.5) * form.x * breath + vec3(0.0, (1.0 - UV.y) * form.y * breath, 0.0);
	NORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	p.y = 1.0 - UV.y;	// 0 at the foot, 1 at the top
	float curl = rb_wave(vec2(p.x * 2.6 + form.z * 31.0, p.y * 2.4 - TIME * 0.42)) * 0.65
		+ rb_wave(vec2(p.x * 6.1 - form.z * 13.0, p.y * 5.6 - TIME * 0.9)) * 0.35;
	float body = 1.0 - smoothstep(0.25, 1.0, length(vec2(p.x, p.y * 0.95)) + (curl - 0.5) * 0.75);
	float hue = 0.5 + p.x * 0.42 + (curl - 0.5) * 0.3;
	vec3 tint = mix(vec3(0.94, 0.97, 1.0), rb_bands(clamp(hue, 0.0, 1.0)), 0.20);
	ALBEDO = tint;
	EMISSION = tint * mix(0.03, 0.16, rb_day());
	ROUGHNESS = 1.0;
	// One flies and swims through it: it opens before it fills the view.
	ALPHA = body * form.w * smoothstep(form.x * 0.12, form.x * 0.55 + 3.0, eye);
}
