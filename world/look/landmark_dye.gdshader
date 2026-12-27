shader_type spatial;
render_mode cull_disabled, specular_disabled;
#include "res://world/look/show_light.gdshaderinc"
// Keeps the drawing of an older texture (checks, folds) and gives it two colours of the show.
uniform sampler2D picture : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 deep : source_color = vec4(0.3, 0.4, 0.6, 1.0);
uniform vec4 light : source_color = vec4(0.6, 0.8, 0.9, 1.0);
uniform vec2 reach = vec2(0.02, 0.16); // brightness of the darkest and the lightest part of the picture
void fragment() {
	vec4 c = texture(picture, UV);
	if (c.a < 0.4) discard;
	ALBEDO = mix(deep.rgb, light.rgb, smoothstep(reach.x, reach.y, dot(c.rgb, vec3(0.3, 0.55, 0.15))));
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	if (!FRONT_FACING) NORMAL = -NORMAL;
}
