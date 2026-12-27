shader_type spatial;
render_mode depth_prepass_alpha, cull_disabled, diffuse_burley, specular_disabled;

// bake_house_views.gd captures each design around a common centre in
// house-root space. INSTANCE_CUSTOM.x selects A..H, independent of plot scale.
uniform sampler2DArray profiles : filter_linear_mipmap, repeat_disable;
uniform sampler2DArray normals : filter_linear_mipmap, repeat_disable;
uniform bool has_normals = false;
uniform vec3 centres[8];
uniform float spans[8];
varying flat float layer;
varying flat vec3 camera_x;
varying flat vec3 camera_y;
varying flat vec3 camera_z;
varying flat vec3 wash;

void vertex() {
	int design = clamp(int(INSTANCE_CUSTOM.x + 0.5), 0, 7);
	vec3 centre = centres[design];
	vec3 eye = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	vec3 direction = eye - (MODEL_MATRIX * vec4(centre, 1.0)).xyz;
	// Uniformly scaled plots. Both eyes share the viewing plane and image.
	vec3 facing = normalize(transpose(mat3(MODEL_MATRIX)) * direction);
	float elevation = degrees(asin(clamp(facing.y, 0.0, 1.0)));
	// Eight bearings at 0, 18 and 40 degrees, four at 64, one at the zenith.
	float count = elevation < 52.0 ? 8.0 : (elevation < 77.0 ? 4.0 : 1.0);
	float start = elevation < 9.0 ? 0.0 : (elevation < 29.0 ? 8.0 :
			(elevation < 52.0 ? 16.0 : (elevation < 77.0 ? 24.0 : 28.0)));
	float yaw = count > 1.0 ? atan(facing.x, facing.z) : 0.0;
	float index = mod(round(yaw * count / TAU), count);
	layer = float(design) * 29.0 + start + index;

	// Keep walls upright near the horizon. Higher up, project the captured
	// eave axis into the plane so flying over a roof never spins the picture.
	float bearing = index * TAU / count;
	vec3 eave = vec3(cos(bearing), 0.0, -sin(bearing));
	vec3 upright = vec3(facing.z, 0.0, -facing.x);
	vec3 axis = mix(upright, eave, smoothstep(2.0, 32.0, elevation));
	vec3 up = normalize(cross(facing, axis));
	vec3 right = cross(up, facing);
	// Bring the plane to the front wall along the eye ray. Otherwise the
	// projected foot cuts through the terrain before reaching the facade.
	float depth = 0.11 * smoothstep(0.0, 12.0, elevation) * (1.0 - smoothstep(20.0, 43.0, elevation));
	VERTEX = centre + (VERTEX.x * right + VERTEX.y * up + facing * depth) * spans[design];
	NORMAL = normalize(vec3(0.0, 1.0, 0.0) + 0.45 * facing);
	if (has_normals) {
		// Rotate from the exact bake pose into this eye's view. Lighting
		// follows the lot orientation even between adjacent captured views.
		float pitch = radians(start < 8.0 ? 0.0 : (start < 16.0 ? 18.0 :
				(start < 24.0 ? 40.0 : (start < 28.0 ? 64.0 : 90.0))));
		vec3 back = vec3(-eave.z * cos(pitch), sin(pitch), eave.x * cos(pitch));
		camera_x = normalize(mat3(MODELVIEW_MATRIX) * eave);
		camera_z = normalize(mat3(MODELVIEW_MATRIX) * back);
		camera_y = cross(camera_z, camera_x);
	}

	// Same stable plot dye and value variation as the closed street material.
	vec2 lot = round(MODEL_MATRIX[3].xz * 10.0);
	float dye = fract(dot(lot, vec2(0.75487767, 0.56984029))) - 0.5;
	float value = fract(dot(lot, vec2(0.1031, 0.11369))) - 0.5;
	wash = vec3(1.0) + dye * vec3(0.22, 0.04, -0.38) + value * vec3(0.22, 0.24, 0.28);
}

void fragment() {
	// Keep fractional roof coverage through the final 1–10 screen pixels.
	// Decode both premultiplied mip chains with the same footprint before
	// any fragment leaves the quad. The opaque centre still occludes.
	vec2 dx = dFdx(UV);
	vec2 dy = dFdy(UV);
	float footprint = max(length(dx),length(dy));
	vec4 texel = textureGrad(profiles, vec3(UV, layer), dx, dy);
	vec2 encoded = textureGrad(normals, vec3(UV, layer), dx, dy).rg;
	if (texel.a < 0.005) { discard; }
	float fade = smoothstep(.05, .35, footprint);
	ALPHA = smoothstep(.015, mix(.94, .59, fade), texel.a);
	vec3 paint = min(vec3(1.0), texel.rgb / texel.a);
	if (has_normals) {
		// Undo coverage weighting and stereographic projection. Clamping to
		// the hemisphere handles a partial texel at maximum magnification.
		vec2 xy = encoded * (2.0 / texel.a) - 1.0;
		float z = max(0.0, 1.0 - dot(xy, xy));
		NORMAL = normalize(camera_x * (2.0 * xy.x) + camera_y * (2.0 * xy.y) + camera_z * z);
	}
	ALBEDO = pow(paint, vec3(2.2)) * wash;
	ROUGHNESS = 0.93;
}
