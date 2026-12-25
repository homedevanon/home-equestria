// The merged mane and tail have their own geometry instance. Only it
// receives a support plane during a voluntary rest. Keep the tips visible
// as they compress and spread out across a cushion or the floor.
instance uniform vec4 hair_support = vec4(0.0);

vec3 resting_hair(vec3 vertex, mat4 model) {
	if (hair_support.w <= 0.0) return vertex;
	vec3 rel = ((model * vec4(vertex, 1.0)).xyz - hair_support.xyz) / hair_support.w;
	float band = 0.060;
	if (rel.y >= band) return vertex;
	float height = band * exp((rel.y - band) / band);
	vec2 spread = rel.xz / max(0.13, length(rel.xz));
	vec3 push = vec3(spread.x * 0.55, 1.0, spread.y * 0.55) * (height - rel.y) * hair_support.w;
	return vertex + (inverse(mat3(model)) * push);
}
