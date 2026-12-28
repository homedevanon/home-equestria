// The engine multiplies DIFFUSE_LIGHT by ALBEDO itself. A cel light() that already puts its paint into DIFFUSE_LIGHT shows paint x paint in
// the sun: Applesack's #FABA62 came out near #F78233. AgX paled that; Show Style draws it as it is, so there the paint counts once
// (dev 2026-12-27). Realism Style keeps the old sum, which its AgX picture was made for. ALBEDO is the shade side, so shade does not change.
// Below 0.02 (near black) the old sum fades back in: Anon's black suit would else show the faint green of its texture.
#include "res://world/look/look_switch.gdshaderinc"
vec3 paint_once(vec3 lit_fill, vec3 albedo) {
	return lit_fill / mix(vec3(1.0), max(albedo, vec3(0.02)), show_look);
}
