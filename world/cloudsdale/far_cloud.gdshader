shader_type spatial;
render_mode cull_disabled, specular_disabled;
// The cloud of the distant Cloudsdale (world/zone_proxies.gd puts it on). From the town one looks up at
// its belly and from Cantertown at its shaded side, and lit like a wall both were darker than the sky
// behind. In a cloud the light goes round and through: the side away from the sun still has HALF of it.
uniform vec4 base_color : source_color = vec4(0.984, 0.992, 1.0, 1.0);
uniform vec4 shade_color : source_color = vec4(0.80, 0.80, 0.97, 1.0);
const float HALF = 0.5;

varying vec3 world_normal;

void vertex() {
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	ALBEDO = mix(base_color.rgb, shade_color.rgb, smoothstep(0.3, -0.8, normalize(world_normal).y));
	ROUGHNESS = 1.0;
}

void light() {
	float round = smoothstep(-0.9, 0.9, dot(NORMAL, LIGHT));
	DIFFUSE_LIGHT += mix(HALF, 1.0, round) * ATTENUATION * LIGHT_COLOR / PI;
}
