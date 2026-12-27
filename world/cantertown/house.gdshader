shader_type spatial;
render_mode cull_disabled, specular_disabled;
#define FRONTAGE
uniform float trim_relief = 0.0;
#include "res://world/cantertown/house_surface.gdshaderinc"

