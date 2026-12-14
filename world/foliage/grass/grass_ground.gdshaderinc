// Terrain3D stores its one- and two-metre grids in separate array layers.
// Resolve the layer once for the common case. Across a region edge each
// corner keeps its own mapping, including missing and negative tiles.
ivec3 texel(ivec2 t) {
	ivec2 loc = ivec2(floor(vec2(t) / region_size));
	ivec2 p = loc + 16;
	if (any(lessThan(p, ivec2(0))) || any(greaterThanEqual(p, ivec2(32)))) return ivec3(0, 0, -1);
	return ivec3(t - loc * int(region_size), region_map[p.y * 32 + p.x] - 1);
}

float ground_height_n(vec2 xz, out vec3 n) {
	vec2 uv = xz / vertex_spacing;
	vec2 f = fract(uv);
	ivec2 t = ivec2(floor(uv));
	ivec3 a = texel(t);
	ivec3 b = a + ivec3(1, 0, 0);
	ivec3 c = a + ivec3(0, 1, 0);
	ivec3 d = a + ivec3(1, 1, 0);
	if (d.x >= int(region_size) || d.y >= int(region_size)) {
		b = texel(t + ivec2(1, 0));
		c = texel(t + ivec2(0, 1));
		d = texel(t + ivec2(1, 1));
	}
	n = vec3(0.0, 1.0, 0.0);
	if (min(min(a.z, b.z), min(c.z, d.z)) < 0) return -1e6;
	float h00 = texelFetch(height_maps, a, 0).r;
	float h10 = texelFetch(height_maps, b, 0).r;
	float h01 = texelFetch(height_maps, c, 0).r;
	float h11 = texelFetch(height_maps, d, 0).r;
	n = normalize(vec3(mix(h00 - h10, h01 - h11, f.y),
		vertex_spacing, mix(h00 - h01, h10 - h11, f.x)));
	return mix(mix(h00, h10, f.x), mix(h01, h11, f.x), f.y);
}

// A batch straddling a screen edge still submits every clump in it. Reject
// whole cells before sampling terrain, using a conservative horizontal cone.
// Every perspective ray has view direction (x, y, -1), with |x,y| <= span.
// Bound its projection along and across the horizontal camera direction.
// This works at *any* terrain height and with head tilt or off-axis eyes.
bool field_cell_visible(vec2 centre, float reach, mat4 eye_basis, mat4 proj, vec3 eye_offset) {
	// Orthographic and oblique projections keep the ordinary terrain path.
	if (proj[3].w != 0.0 || proj[0].y != 0.0 || proj[1].x != 0.0
			|| proj[3].x != 0.0 || proj[3].y != 0.0) return true;
	vec2 forward_xz = -eye_basis[2].xz;
	vec2 across_xz = vec2(-forward_xz.y, forward_xz.x);
	vec2 span = (vec2(1.0) + abs(proj[2].xy)) / abs(vec2(proj[0].x, proj[1].y));
	vec2 along = vec2(dot(eye_basis[0].xz, forward_xz), dot(eye_basis[1].xz, forward_xz));
	float min_forward = dot(forward_xz, forward_xz) - dot(abs(along), span);
	// Looking steeply up/down, rays can point into both half-planes.
	if (min_forward <= 0.0) return true;
	vec2 across = vec2(dot(eye_basis[0].xz, across_xz), dot(eye_basis[1].xz, across_xz));
	float max_side = dot(abs(across), span);
	vec2 delta = centre - eye_basis[3].xz;
	// Both edges have equal normal length. Allow the whole clump to
	// cross either edge, plus the eye separation and a rounding margin.
	float edge_length = length(forward_xz) * length(vec2(min_forward, max_side));
	float margin = (reach + length(eye_offset) + 0.03) * edge_length;
	return abs(dot(delta, across_xz)) * min_forward <= dot(delta, forward_xz) * max_side + margin;
}
