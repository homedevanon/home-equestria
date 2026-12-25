// Thatch is painted by a custom cottage material. Retain its print, the
// warm rolled edge and the character of the individual house under snow.
// No ground trail sample here. A path under the eaves can't clear the roof.
#include "res://world/seasons/season.gdshaderinc"
global uniform vec2 cottage_weather;

void weather_thatch(inout vec3 colour, inout float matte, vec3 point, vec3 up, vec3 fibres) {
	if (up.y <= .05) return;
	float powder = season_snow_cover * cottage_weather.x;
	float wet = season_wetness * cottage_weather.y;
	if (max(powder, wet) <= .001) return;
	if (wet > .001) {
		wet *= season_climate(point.xz, 2) * smoothstep(.12, .62, up.y);
		season_wet(colour, matte, wet);
	}
	if (powder <= .001) return;
	powder *= season_climate(point.xz, 0);
	float fleck = dot(fibres - vec3(.754), vec3(.23, .68, .09));
	float bank = .66 * season_drift_noise(point.xz * .52)
		+ .34 * season_drift_noise(point.xz * 1.62 + vec2(7.3, 1.9));
	// The lee slope keeps a little more powder as the front passes.
	float hold = up.y + .22 * (bank - .5) + up.z * .09 + fleck * .14;
	float crest = smoothstep(.12, .38, hold);
	float pile = smoothstep(.58, .94, powder + .34 * (bank - .5) + .46 * (hold - .42));
	float dust = min(1., .26 * powder + pile) * crest;
	vec3 white = season_snow_albedo(vec3(.84, .91, 1.), .77) * (1.0 + clamp(fleck, -.26, .21) * .26);
	colour = mix(colour, white, dust);
	matte = mix(matte, .84, dust);
}
