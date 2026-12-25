shader_type spatial;
// The stream through the city and the great arch: UV.x across, UV.y the seconds the water has run,
// UV2.x its width in metres, UV2.y how much of it is froth. Opaque, as the falls are.
render_mode cull_back, specular_schlick_ggx, shadows_disabled;

#include "res://world/cloudsdale/rainbow.gdshaderinc"
#include "res://world/cloudsdale/rainbow_air.gdshaderinc"

uniform float glow_day = 0.10;
uniform float glow_night = 0.10;
// Ragged banks, for the stream. The arch has clean ones.
uniform bool banks = true;

void fragment() {
	vec4 water = rb_run(UV.x, UV2.x, UV.y, UV2.y, 0.37, TIME);
	if (banks) {
		float eye = length(VERTEX);
		float side = abs(UV.x - 0.5) * 2.0;
		float shore = rb_wave(vec2(UV.x * UV2.x * 1.3, UV.y * 1.9)) * 0.6 + rb_wave(vec2(UV.x * UV2.x * 3.1 + 5.0, UV.y * 6.1 - TIME * 0.35)) * 0.4;
		if (eye < 320.0 && shore < smoothstep(0.74, 1.0, side) * 0.9) discard;
		water.rgb = mix(water.rgb, vec3(0.93, 0.96, 1.0), smoothstep(0.62, 0.95, side + (shore - 0.5) * 0.5) * 0.75);
	}
	ALBEDO = water.rgb;
	EMISSION = water.rgb * mix(glow_night, glow_day, rb_day());
	ROUGHNESS = banks ? 0.24 : 0.5;
	SPECULAR = 0.4;
	BACKLIGHT = water.rgb * 0.35;
	FOG = rb_air(length(VERTEX));
}
