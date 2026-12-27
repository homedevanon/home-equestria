shader_type spatial;
render_mode cull_disabled, diffuse_burley;

// Exterior walls and outside door faces only. Room surfaces and moving
// window bars keep the original paint shader. Shared edges face both ways.
uniform sampler2DArray prints : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray flourishes : filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 pigments[64];
uniform float print_layers[32];
uniform vec4 joinery;
uniform vec4 roof_roll;
uniform vec4 wall_roll;
uniform vec4 panel; // centre of bay xy, inverse width and height of a half drawing
uniform vec4 figure; // centre clearance, layer, roll and height variation
uniform vec3 outer_sash;
uniform vec4 returns[18]; // original pigments through the inset slot
uniform vec4 shared_wall; // footprint between main and side rooms, min xz and max xz
uniform vec3 stem;
uniform vec3 bloom;
uniform vec3 dot_ink;
uniform bool closed_house = false;
uniform vec4 street_doors[8];
// Per style: plaster, timber, two sheaves, shutters, stem, bloom and dots.
uniform vec4 street_palette[64];

#include "res://world/interiors/horseville/house_lean.gdshaderinc"
#include "res://world/interiors/horseville/weather_thatch.gdshaderinc"
#define SHOW_GLOSS 0.24
#include "res://world/look/show_light.gdshaderinc"

global uniform vec4 interior_light;
// How much the panes of a closed house glow: none by day, two of three houses at night.
varying flat float lamp;

// Window colours of the show, one pair per closed house: painted frame, flat pane.
vec3 show_frame(vec2 lot) {
	int pick = int(fract(dot(lot, vec2(0.31830989, 0.61803399))) * 5.0);
	return pick == 0 ? vec3(0.539,0.017,0.220) : pick == 1 ? vec3(0.194,0.032,0.122) : pick == 2 ? vec3(0.651,0.082,0.319) : pick == 3 ? vec3(0.271,0.078,0.371) : vec3(0.451,0.052,0.147);
}
vec3 show_pane(vec2 lot) {
	int pick = int(fract(dot(lot, vec2(0.41421356, 0.73205081))) * 4.0);
	return pick == 0 ? vec3(0.753,0.418,0.723) : pick == 1 ? vec3(0.434,0.753,0.745) : pick == 2 ? vec3(0.651,0.456,0.753) : vec3(0.753,0.480,0.610);
}
varying flat vec3 tint;
varying flat float print_id;
varying flat vec3 finish; // roughness, metal, clear varnish
varying vec2 print_uv;
varying vec3 local_pos;
varying flat int accent;
varying flat int role;
varying flat int street_row;

void vertex() {
	// Measure the sign before moving the gable. The pigment bends with its wall.
	local_pos = VERTEX;
	if (house_lean.z != 0.0) { fit_gable(VERTEX, NORMAL); }
	role = clamp(int(floor(UV2.x * 64.0)), 0, 63);
	int layer = clamp(int(floor(UV2.y * 32.0)), 0, 31);
	print_uv = UV;
	print_id = print_layers[layer];
	tint = COTTAGE_INK(role).rgb * 1.326;
	accent = 0;
	street_row = 0;
	finish = vec3(0.91, 0.0, 0.0);
	lamp = 0.0;
	if (role >= 41 && role <= 43) {
		finish = vec3(0.52, 1.0, 0.0);
	} else if (role == 1 && layer == 6) {
		// Warm lime, with no horizontal seams at the gable cuts.
		print_uv = vec2(UV.x + UV.y * wall_roll.z, UV.y - UV.x * 0.23);
		print_uv = print_uv * wall_roll.y + vec2(wall_roll.w, wall_roll.w * 0.61);
		print_id = wall_roll.x;
		finish.x = 0.97;
		if (NORMAL.z > 0.8 && VERTEX.z > 0.0) { accent = 1; }
	} else if (layer == 1 || layer == 10 || layer == 11) {
		print_id = layer == 10 ? joinery.y : joinery.x;
		if (layer == 10) {
			print_uv.y += joinery.w;
		} else {
			print_uv.x *= 2.0 * 7.0 * 100.0 / 512.0;
			print_uv += joinery.zw + vec2(0.19, 0.063) * float(role);
		}
		finish = vec3(0.79, 0.0, layer == 10 ? 0.12 : 0.38);
		// The wood path wraps its V coordinate around a 117 × 105 mm rail.
		// Only the outward face receives the coloured stripe.
		if (role == 18 && layer == 1) { accent = 3; }
	} else if (layer == 15 && (role == 9 || role == 10)) {
		// Bleached upper courses turn into a deeper sheaf at the rolled edge.
		print_id = roof_roll.x;
		print_uv = vec2(UV.x + UV.y * 0.13, UV.y - UV.x * 0.22) * roof_roll.y + roof_roll.zw;
		accent = 2;
	}
	if (!closed_house) {
		// Only stain the outside of the door inset and garden shutters.
		if ((role == 17 && NORMAL.z < 0.5) ||
			(role == 15 && layer == 10 && dot(local_pos.xz,NORMAL.xz) < 0.0)) {
			tint = COTTAGE_RETURN(role).rgb * 1.326;
		}
	} else {
		// The world-space origin stays stable when the street batches into a MultiMesh.
		vec2 lot = round(MODEL_MATRIX[3].xz * 10.0);
		float dye = fract(dot(lot,vec2(0.75487767,0.56984029)));
		float wash = fract(dot(lot,vec2(0.1031,0.11369))) - 0.5;
		street_row = ((int(dye * 8.0) + int(figure.y)) % 8) * 8;
		if (role == 1) {
			tint = street_palette[street_row].rgb * 1.326;
		} else if (role == 4 || role == 6) {
			tint = street_palette[street_row+1].rgb * (role == 4 ? 1.326 : 0.82);
		} else if (role == 9 || role == 10) {
			tint = street_palette[street_row + role - 7].rgb * 1.326;
		} else if (role == 15) {
			tint = street_palette[street_row+4].rgb * 1.326;
		} else if (role == 16 || role == 17) {
			tint = street_doors[int(dye * 8.0)].rgb * 1.326 * (role == 16 ? 1.0 : 0.47);
		} else if (role == 19) {
			tint = show_pane(lot) * 1.326;
			float night = 1.0 - smoothstep(0.12, 0.35, dot(interior_light.rgb, vec3(0.2126, 0.7152, 0.0722)));
			lamp = night * step(fract(dot(lot, vec2(0.6180339, 0.3247179))), 0.66);
		} else if (role == 18) {
			tint = show_frame(lot) * 1.326;
		}
		tint *= 1.0 + wash * vec3(0.064,0.088,0.126);
	}
	if (accent == 2) {
		tint *= mix(vec3(0.87,0.76,0.60),vec3(1.0),smoothstep(-0.2,0.78,NORMAL.y));
	}
}

void fragment() {
	vec3 ink = texture(prints, vec3(print_uv, print_id)).rgb;
	vec3 paint = tint;
	// Projected height in pixels of one metre at this surface. Preserve
	// the near drawing and suppress flashes from unresolved window bars.
	float detail = smoothstep(1.0, 6.5, 0.5 * VIEWPORT_SIZE.y * PROJECTION_MATRIX[1][1] / max(.01, -VERTEX.z));
	bool partition = role == 1 && all(greaterThanEqual(local_pos.xz,shared_wall.xy))
		&& all(lessThanEqual(local_pos.xz,shared_wall.zw));
	if (partition || (!FRONT_FACING && !closed_house && role < 18)) {
		// Slivers of the reverse show inside between the roof courses, in the
		// inset of a porthole and along the hinge edge of a swinging door.
		paint = COTTAGE_RETURN(role).rgb * 1.326;
	} else if (accent == 1) {
		// Reflect only within the measured bay. Each side gets a single stroke.
		vec2 sign_position = local_pos.xy - panel.xy;
		vec2 uv = vec2(abs(sign_position.x) - figure.x, -sign_position.y) * panel.zw + vec2(0.0,0.5);
		float hand = sign(sign_position.x);
		uv.y += hand * figure.z * (uv.x - 0.42);
		uv.y = (uv.y-0.5)*(1.0 + hand*figure.w) + 0.5;
		if (min(uv.x,uv.y) >= 0.0 && max(uv.x,uv.y) <= 1.0) {
			vec4 line = closed_house ? street_palette[street_row+5] : vec4(stem,figure.y);
			vec3 flower = closed_house ? street_palette[street_row+6].rgb : bloom;
			vec3 dots = closed_house ? street_palette[street_row+7].rgb : dot_ink;
			vec3 m = texture(flourishes,vec3(uv,line.w)).rgb;
			float coverage = dot(m,vec3(1.0));
			vec3 dye = line.rgb*m.r + flower*m.g + dots*m.b;
			paint = paint * (1.0 - min(coverage,1.0)) + dye * 1.326;
		}
	} else if (accent == 2) {
		ink = mix(vec3(0.754),ink,0.55);
	} else if (accent == 3 && UV.y > 0.222 && UV.y < 0.339) {
		paint = closed_house ? tint : outer_sash * 1.326;
	}
	// Below one pixel the dark beam and sash are sampled against
	// their much paler plaster. Approximate that footprint with this
	// actual lot's plaster pigment. Leave resolved timber untouched.
	if ((role == 4 || role == 6 || role == 18) && detail < 1.0) {
		vec3 lime = closed_house ? street_palette[street_row].rgb : COTTAGE_INK(1).rgb;
		paint = mix(paint, lime * 1.326, .32 * (1. - detail));
	}
	// Drawn surfaces: the print only whispers. Straw keeps its strokes.
	ALBEDO = min(vec3(1.0), mix(ink,vec3(0.754),accent == 2 ? finish.z : max(finish.z,0.82)) * paint);
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
	EMISSION = lamp * vec3(1.35, 0.86, 0.13) * mix(.19, 1., detail);
	ROUGHNESS = finish.x;
	SPECULAR = 0.14;
	METALLIC = 0.0;
	if (FRONT_FACING && (cottage_weather.x > 0.0 || cottage_weather.y > 0.0) && accent == 2) {
		weather_thatch(ALBEDO, ROUGHNESS, (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz,
			(INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz, ink);
	}
}
