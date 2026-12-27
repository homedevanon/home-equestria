shader_type spatial;
render_mode cull_disabled, specular_disabled;
#include "res://world/look/show_light.gdshaderinc"
// Town Hall: of the older shell only the round rooms are drawn, its outside is replaced by the show model
// (landmarks.gd). Metres from the tower axis: ground floor drum, then the smaller hall above.
uniform sampler2DArray source_layers : source_color, filter_linear_mipmap, repeat_enable;
uniform mat4 to_metres;
uniform vec4 rooms = vec4(5.31, 5.35, 4.2, 12.45); // radius below, height, radius above, top
varying flat float layer;
varying vec3 place;
void vertex() {
	layer = round(COLOR.r * 255.0);
	place = (to_metres * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	float r = length(place.xz);
	if (place.y > rooms.w || r > (place.y < rooms.y ? rooms.x : rooms.z)) discard;
	ALBEDO = texture(source_layers, vec3(UV, layer)).rgb;
	ROUGHNESS = 0.85;
	SPECULAR = 0.0;
	if (!FRONT_FACING) NORMAL = -NORMAL;
}
