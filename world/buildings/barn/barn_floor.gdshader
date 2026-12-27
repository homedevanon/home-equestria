shader_type spatial;
render_mode specular_disabled;

#include "res://world/look/show_light.gdshaderinc"

// Only expose the original floor beneath the door. The old wall boxes
// share this material and must stay out of the painted interior.
uniform sampler2D timber : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tint : source_color;
uniform vec2 scale_xz;
uniform float floor_y;
varying vec2 board_xz;
varying flat int slab;

void vertex() {
	board_xz = VERTEX.xz;
	slab = 0;
	if (NORMAL.y > 0.99 && abs(VERTEX.y - floor_y) < 0.0001) {
		// All four corners of the 4.6 m landing lie inside the wider
		// room slab's edges. Each box has separate vertices per face.
		slab = abs(VERTEX.x - 1.857) < 2.31 ? 2 : 1;
	}
}

void fragment() {
	// The packed boards overlap on Z 9.65..9.80. Split that interval
	// once so the two coplanar faces never fight for the same pixel.
	if (slab != (board_xz.y < 9.725 ? 1 : 2) ||
			board_xz.y < 9.359934 || abs(board_xz.x - 1.857) > 2.30) {
		discard;
	}
	ALBEDO = texture(timber, board_xz * scale_xz).rgb * tint.rgb;
	ROUGHNESS = 1.0;
}
