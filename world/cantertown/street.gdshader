shader_type spatial;
render_mode cull_back, specular_disabled;
// Cantertown's streets, pavements and lawns as the show paints them (v0.5.1): lilac road with soft ovals, pale lilac
// flagstones with thin drawn joints, clear green lawn with curls. Colours in linear light. Same strokes as Horseville's ground.
#include "res://world/look/show_light.gdshaderinc"
#include "res://world/look/show_strokes.gdshaderinc"
#include "res://world/seasons/season.gdshaderinc"
uniform int kind = 0;   // 0 road, 1 pavement, 2 lawn
varying vec3 place;
varying vec3 up;

void vertex() {
	place = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec2 xz = place.xz;
	float near = 1.0 - smoothstep(60.0, 95.0, -VERTEX.z);
	float a = 0.6 * sg_noise(xz / 7.5 + 3.0) + 0.4 * sg_noise(xz / 2.7 + 13.0);
	float b = 0.65 * sg_noise(xz / 12.0 + 71.0) + 0.35 * sg_noise(xz / 3.6 + 37.0);
	float dark = smoothstep(0.565, 0.590, a);
	float pale = smoothstep(0.600, 0.630, b) * (1.0 - dark);
	float curl = 0.0;
	float line = near > 0.01 ? sg_strokes(xz, curl) * near : 0.0;
	curl *= near;
	vec3 c;
	if (kind == 0) {
		c = mix(mix(vec3(0.560, 0.525, 0.735), vec3(0.440, 0.405, 0.640), dark * 0.5), vec3(0.680, 0.650, 0.835), pale * 0.6);   // lilac as the paving beside it: green read as a lawn under the palace
		vec2 st = near > 0.01 ? sg_stones(xz) * near : vec2(0.0);
		c = mix(c, vec3(0.330, 0.290, 0.540), max(line * 0.5, st.y * 0.55));
		c = mix(c, vec3(0.790, 0.760, 0.900), max(st.x, curl * 0.6));
	} else if (kind == 1) {
		c = mix(vec3(0.694, 0.651, 0.791), vec3(0.571, 0.527, 0.716), dark * 0.5);
		c = mix(c, vec3(0.831, 0.791, 0.871), pale * 0.6);
		if (near > 0.01) {
			// Flagstones in a running bond, every joint a thin line that never quite closes.
			vec2 q = xz / vec2(1.9, 1.25);
			float row = floor(q.y);
			q.x += 0.5 * mod(row, 2.0) + 0.23 * sg_hash(vec2(row, 5.0)).x;
			vec2 cell = floor(q); vec2 f = q - cell;
			vec2 r = sg_hash(cell + 19.0);
			vec2 d = min(f, 1.0 - f) * vec2(1.9, 1.25);
			float joint = 1.0 - smoothstep(0.012, 0.026, min(d.x, d.y));
			joint *= smoothstep(0.28, 0.42, sg_noise(xz * 0.9 + 50.0));
			c = mix(c, c * mix(vec3(0.94, 0.94, 0.97), vec3(1.05, 1.04, 1.02), r.x), near);
			c = mix(c, vec3(0.392, 0.342, 0.565), joint * 0.6 * near);
		}
	} else {
		c = mix(vec3(0.185, 0.435, 0.090), vec3(0.370, 0.560, 0.120), smoothstep(0.545, 0.575, b) * 0.6);
		c *= mix(1.0, 0.84, dark);
		c = mix(c, vec3(0.480, 0.680, 0.190), max(curl, line * 0.6) * 0.7);
		c = season_ground_turn(c, place);
	}
	if (kind != 2) c = season_snow_albedo(c, season_snow_on(normalize(up), place));
	float rough = 1.0;
	season_wet(c, rough, season_wet_amount(place) * 0.35);
	ALBEDO = c;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
