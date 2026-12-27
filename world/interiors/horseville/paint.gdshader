shader_type spatial;
render_mode cull_disabled, diffuse_burley;

// U along the grain. UV2 indexes a paint colour and a separately mipmapped print.
// Resolve paper, board finish and tint per vertex. One texture fetch per fragment.
uniform sampler2DArray prints : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 pigments[64];
// The secondary fabric shares the room material. Zero leaves one-room houses
// and all other uses of this shader on their ordinary colours.
uniform vec3 curtain_plane = vec3(0.0);
uniform vec4 wing_curtains[3];
uniform bool closed_house = false;
uniform vec4 street_doors[8];
uniform vec4 joinery = vec4(-1.0); // timber, panelling, two grain offsets
uniform vec4 roof_roll = vec4(-1.0); // print, density, offset along ridge, slope phase
uniform vec2 board_scale = vec2(1.0);
// The 32 UV tags stay fixed even with additional print choices in the array.
uniform vec2 board_roll = vec2(-1.0, 1.0); // display layer and repeat length in metres
uniform float print_layers[32]; // stable UV2 tag -> compact texture array
uniform vec4 wall_roll = vec4(-1.0); // display layer, scale, shear, offset

#include "res://world/interiors/horseville/house_lean.gdshaderinc"
#include "res://world/interiors/horseville/weather_thatch.gdshaderinc"
#define SHOW_GLOSS 0.24
#include "res://world/look/show_light.gdshaderinc"

// Show Style: near-black dyes read as a clean colour instead of brown-black. Structural timber keeps its dark stain.
vec3 show_lift(vec3 linear) {
	vec3 e = pow(max(linear, vec3(0.0)), vec3(0.45455));
	float high = max(e.r, max(e.g, e.b));
	if (high < 0.02) { return linear; }
	float lifted = high + 0.40 * pow(1.0 - min(high, 1.0), 2.2);
	return pow(e / high * lifted, vec3(2.2));
}

varying flat vec3 tint;
varying flat float print_id;
varying flat vec3 finish; // roughness, metal, fraction of clear varnish
varying vec2 print_uv;

void vertex() {
	if (house_lean.z != 0.0) { fit_gable(VERTEX,NORMAL); }
	int role = clamp(int(floor(UV2.x * 64.0)), 0, 63);
	float layer = clamp(floor(UV2.y * 32.0), 0.0, 31.0);
	// H's upper landing uses honey/oak UVs but wears the household floor finish.
	if (board_roll.x >= 0.0 && role == 30 && layer == 2.0) {
		role = 7;
	}
	// The narrow frieze is now a timber moulding. The original source tags
	// stay on all the meshes, including the wing and any upper surfaces.
	if (role == 0 && layer == 11.0) {
		role = 5;
	}
	float gain = (layer >= 18.0 && layer <= 20.0) ? 1.0 : 1.326;
	tint = COTTAGE_INK(role).rgb * gain;
	if (role >= 21 && role <= 23 && dot(vec3(VERTEX.xz, 1.0), curtain_plane) > 0.0) {
		tint = wing_curtains[role - 21].rgb * gain;
	}
	if (closed_house) {
		// This is the transform of the individual shell even in a MultiMesh.
		// Round to a decimetre so moving between batches keeps the same dye.
		vec2 lot = round(MODEL_MATRIX[3].xz * 10.0);
		float dye = fract(dot(lot,vec2(0.75487767,0.56984029)));
		float wash = fract(dot(lot,vec2(0.1031,0.11369))) - 0.5;
		if (role == 16 || role == 17) {
			tint = street_doors[int(dye * 8.0)].rgb * gain * (role == 16 ? 1.0 : 0.47);
		} else if (role == 19) {
			tint = vec3(0.224,0.389,0.498) * gain;
		}
		tint *= 1.0 + wash * vec3(0.064,0.088,0.126);
	}
	bool timber = role == 4 || role == 6 || role == 28 || role == 29; // beam, end grain, frame, wood
	if (!timber) { tint = mix(tint, show_lift(tint / gain) * gain, show_look); }
	print_uv = UV;
	print_id = print_layers[int(layer)];
	if (role == 7 && board_roll.x >= 0.0) {
		print_uv *= board_scale * ((layer == 4.0 ? 2.46 : 3.0) / board_roll.y);
		print_id = board_roll.x;
	} else if (wall_roll.x >= 0.0 && ((role == 0 && layer >= 7.0 && layer <= 9.0) || (role == 1 && layer == 6.0))) {
		// Interior prints hang level. Tilt only the unprinted street plaster.
		vec2 wall_uv = role == 0 ? UV : vec2(UV.x + UV.y * wall_roll.z, UV.y - UV.x * 0.23);
		print_uv = wall_uv * wall_roll.y + vec2(wall_roll.w, wall_roll.w * 0.61);
		print_id = wall_roll.x;
	} else if (joinery.x >= 0.0 && (layer == 1.0 || layer == 11.0 || layer == 10.0)) {
		print_id = layer == 10.0 ? joinery.y : joinery.x;
		if (layer == 10.0) {
			print_uv.y += joinery.w;
		} else {
			// A 512 x 100 grain study fills one of seven rows across a
			// square roll. The beam UVs cover two metres along, one across.
			print_uv.x *= 2.0 * 7.0 * 100.0 / 512.0;
			print_uv += joinery.zw + vec2(0.19, 0.063) * float(role);
		}
	} else if (layer == 15.0 && (role == 9 || role == 10) && roof_roll.x >= 0.0) {
		print_id = roof_roll.x;
		print_uv = vec2(UV.x + UV.y * 0.13, UV.y - UV.x * 0.22) * roof_roll.y + roof_roll.zw;
	}

	finish = vec3(0.91, 0.0, 0.0);
	if (role >= 41 && role <= 43) {
		finish = vec3(0.52, 1.0, 0.0);
	} else if (joinery.x >= 0.0) {
		if (role == 7) {
			finish.x = 0.68;
		} else if (layer == 1.0 || layer == 10.0 || layer == 11.0) {
			finish.x = 0.79;
			finish.z = layer == 10.0 ? 0.12 : 0.38;
		} else if (role <= 1) {
			finish.x = 0.97;
		}
	}
}

void fragment() {
	vec3 ink = texture(prints, vec3(print_uv, print_id)).rgb;
	ALBEDO = min(vec3(1.0), mix(ink,vec3(0.754),max(finish.z,0.35)) * tint);
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
	ROUGHNESS = finish.x;
	SPECULAR = mix(0.13, 0.35, finish.y) * mix(1.0, 0.65, show_look);
	METALLIC = 0.0;
	if (FRONT_FACING && (cottage_weather.x > 0.0 || cottage_weather.y > 0.0) && UV2.x >= 9.0/64.0 && UV2.x < 11.0/64.0 && floor(UV2.y * 32.0) == 15.0) {
		weather_thatch(ALBEDO, ROUGHNESS, (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz,
			(INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz, ink);
	}
}
