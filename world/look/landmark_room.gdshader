shader_type spatial;
render_mode cull_disabled, specular_disabled;
#include "res://world/look/show_light.gdshaderinc"
// A walk-in building whose room and outside are one older mesh: only what lies in the box of the room is drawn,
// the outside comes from the show model (landmarks.gd). Colour as the older material had it.
uniform sampler2D picture : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform vec4 tint : source_color = vec4(1.0);
uniform vec3 uv_size = vec3(1.0);
uniform vec3 uv_shift = vec3(0.0);
uniform float painted = 0.0; // 1: the vertices carry colour
uniform mat4 to_room;
uniform vec3 low = vec3(-1000.0);
uniform vec3 high = vec3(1000.0);
varying vec3 place;
void vertex() {
	place = (to_room * vec4(VERTEX, 1.0)).xyz;
	UV = UV * uv_size.xy + uv_shift.xy;
}
void fragment() {
	if (any(lessThan(place, low)) || any(greaterThan(place, high))) discard;
	vec4 c = texture(picture, UV) * tint;
	if (c.a < 0.4) discard;
	ALBEDO = c.rgb * mix(vec3(1.0), COLOR.rgb, painted);
	ROUGHNESS = 0.9;
	SPECULAR = 0.0;
	if (!FRONT_FACING) NORMAL = -NORMAL;
}
