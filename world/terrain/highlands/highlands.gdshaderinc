#include "res://world/terrain/highlands/ground_cover.gdshaderinc"

// Terrain3D and the distant clipmap share catchments, strata and snow.
// Slices carry local and broad reflectance in RG and signed XY normals in BA.
uniform sampler2DArray highland_layers : filter_linear_mipmap, repeat_enable;
uniform sampler2D highland_relief : filter_linear_mipmap, repeat_disable;
uniform bool highland_active = false;
uniform bool highland_fine = true;

// Same lee slope and two drift scales in snow_cover_query.gd. A treeless
// pass can hold snow in summer, a steep sunny cliff stays mostly exposed.
float highland_cap(vec3 p, vec3 n) {
	if (p.y < 500.0) return 0.0;
	float wind = season_drift_noise(p.xz * .009 + 31.0) - .5;
	float drift = season_drift_noise(p.xz * .05 - 12.0) - .5;
	float catchment = p.y + 149.0 * wind + 56.0 * drift + 32.0 * n.z;
	// Deep high drifts join over the upper shoulders. The exposed walls
	// still shed snow. The capital sits well below the summer snowline.
	float load = smoothstep(730., 1240., catchment);
	float ledge = n.y + (drift * (.32 - .13 * load) + wind * (.12 + .11 * load)
			+ n.z * (.095 - .085 * load) - n.x * .055) * (1. - .25 * load);
	float cling = smoothstep(.58 - .24 * load, .94 - .28 * load, ledge);
	float ridges = smoothstep(601.,876.,catchment) * cling * smoothstep(.26,.43,n.y);
	// Bedrock is steep across the entire crown. Change the altitude where
	// snow settles on an exposed face, instead of breaking it into shelves.
	float shoulder = p.y + wind*81. + drift*14. + n.z*18.
			- 128.*(1.-smoothstep(.12,.74,n.y));
	float crown = smoothstep(1260.,1480.,shoulder)*smoothstep(.024,.18,n.y);
	return mix(crown,ridges,highland_outside_canter(p.xz));
}

// Project joints onto a tilted bedding plane. Vertical faces use their
// height as a coordinate, so fissures keep their width on a sheer wall.
vec4 highland_strata(vec3 p, vec3 n, float metres) {
	vec3 w = n*n;
	w *= w;
	w /= max(.001, dot(w,vec3(1.0)));
	vec3 q = p / metres;
	vec4 a = texture(highland_layers, vec3(q.zy,0.0));
	vec4 b = texture(highland_layers, vec3(q.xz,0.0));
	vec4 c = texture(highland_layers, vec3(q.xy,0.0));
	return a*w.x + b*w.y + c*w.z;
}

// The clipmap passes its unsunk ground height. The catchment index follows
// the same cell centres as Gaea's reference field in both shaders.
void highland_ground(vec3 p, vec3 n, vec2 field_uv, float distance_m, float natural,
		bool near_ground, float close_prints, float city_rock, inout vec3 albedo, inout vec3 mapped, inout float depth, inout float roughness) {
	float slope = 1.0 - n.y;
	float base = highland_outcrop(p.y, n.y);
	float mask = max(base * natural, smoothstep(390.0, 571.0, p.y)) * (1. - city_rock);
	if (mask <= .001) return;
	float ridge = texture(highland_relief,field_uv).r;
	vec4 drift = texture(highland_layers,vec3(p.xz * .0019 + p.y * vec2(.00033,-.00021),3.0));
	vec4 cracks = texture(highland_layers,vec3((p.xz + p.y*vec2(.21,-.38)) * .0091,3.0));
	float warp = (drift.r - .5) * 34.0 + (cracks.r - .5) * 5.5;
	vec3 q = vec3(p.x + warp*.32, p.y + p.z*.18 - p.x*.21 + warp, p.z - warp*.27);
	// The scanned cliff has long vertical joints. Project two differently
	// inclined outcrops and bend their contact across the ridge. Rotate the
	// projection weights with each frame to avoid smearing on side faces.
	const mat3 west = mat3(vec3(.773533,-.604350,.190809), vec3(.426327,.718981,.548919), vec3(-.468927,-.343260,.813806));
	const mat3 east = mat3(vec3(.879153,.428792,-.207912), vec3(-.453441,.618534,-.641723), vec3(-.146565,.658448,.738217));
	vec3 bend = vec3(drift.g-.5,drift.r-.5,cracks.r-.5) * vec3(27.,33.,8.);
	vec4 block = highland_strata(west * (q + bend), west * n, 178.7);
	vec4 fault = highland_strata(east * (p - bend) + vec3(17.,53.,84.), east * n, 96.3);
	float seam = smoothstep(.17,.83,.62 * drift.r + .38 * cracks.g);
	vec4 wall = mix(block, fault, .21 + .58 * seam);
	float fine = highland_fine && near_ground ? 1.0-smoothstep(48.0,158.0,distance_m) : 0.0;
	if (fine > .001) {
		vec4 seams = highland_strata(q+vec3(1.4,4.3,7.1),n,16.5);
		wall = mix(wall, seams, vec4(.78,.32,.80,.80)*fine);
		if (distance_m < 28.) {
			float toe = 1.-smoothstep(11.,28.,distance_m);
			vec4 fragments = highland_strata(p,n,3.25);
			wall.r = clamp(wall.r + (fragments.r-.5)*toe*.62,0.,1.);
			wall.ba = mix(wall.ba,fragments.ba,toe*.71);
		}
	}
	float shelf = smoothstep(.23,.86,wall.g*.76+cracks.r*.24);
	float vein = smoothstep(.0,.27,wall.r + cracks.g*.14 - .09);
	// Lighter fractured bands alternate with deep slate in shaded slots.
	vec3 shale = vec3(.075,.084,.117);
	vec3 limestone = vec3(.39,.335,.294);
	vec3 rock = mix(shale,limestone,clamp(.66*shelf+.43*drift.r-.08,.0,1.0));
	// The broad bedding changes along the massif. Finer fractures cross
	// it, with breaks in the darker seam where a vein carries through.
	float bedding = (q.y + p.x*.034 + (wall.g-.5)*8.5) * .126;
	float fracture = (1.-smoothstep(.008,.12,abs(fract(bedding)-.5))) * (1.-smoothstep(.39,.65,wall.g));
	float glint = smoothstep(.48,.71,wall.r) * smoothstep(.25,.73,drift.r);
	rock *= (.31+1.29*wall.r) * (.42+.58*vein) * (.55+.80*ridge);
	rock *= 1. + .18*glint - .32*fracture*(1.-smoothstep(220.,640.,distance_m));
	rock *= mix(vec3(.84,.91,1.13),vec3(1.15,1.07,.98),drift.g);
	float rubble = (1.0 - smoothstep(.13,.43,slope)) * (1.0 - smoothstep(690.0,825.0,p.y));
	float peat = smoothstep(.18,.75,cracks.r*.67+drift.r*.48 + ridge*.15-.24);
	vec3 scree = mix(vec3(.142,.135,.135),vec3(.274,.254,.223),peat);
	rock = mix(rock,scree*(.33+.82*wall.g+.39*wall.r),rubble*.73);
	vec2 detail = (wall.ba - .5)*1.44;
	if (fine > .001 && rubble > .05) {
		vec4 gravel = texture(highland_layers,vec3(p.xz*.34,1.0));
		rock *= 1.0 + (gravel.r-.5)*1.36*rubble*fine;
		detail = mix(detail,(gravel.ba-.5)*1.55,fine*rubble);
	}
	float cap = highland_cap(p,n);
	// Deposit snow in the shelter of a ledge. The drift changes the
	// transition, leaving bare or fully snow-covered ground unchanged.
	cap = clamp(cap + (cracks.g*.47 + wall.r*.37 - ridge*.44 - .19)*cap*(1.0-cap)*2.8,.0,1.0);
	float winter = season_snow_cover > .001 ? season_snow_on(n,p) : 0.0;
	float floor_trail = near_ground && (cap > .0 || winter > .0) ? season_snow_trail(p.xz) : .0;
	winter = mix(winter,winter/(1.0-floor_trail*.85),close_prints);
	float snow = max(cap,winter_ground(p.xz,winter));
	float step_mask = floor_trail * (1.0 - close_prints);
	vec3 ice = mix(vec3(.445,.594,.776),vec3(.907,.943,.972),smoothstep(.07,1.04,ridge*.56+n.y*.44+drift.r*.14));
	ice *= .80 + .18*drift.g + .08*cracks.r + .13*ridge;
	if (snow > .015 && fine > .001) {
		// Wind combs soft flutes into snow. Change scale twice before they
		// become subpixel. Both samples are mip filtered in world space.
		vec2 uv = vec2(.88*p.x+.47*p.z, .88*p.z-.47*p.x);
		vec4 frost = texture(highland_layers,vec3(uv * vec2(.098,.030),3.0));
		vec4 powder = texture(highland_layers,vec3(uv*.61,3.0));
		float flute = frost.g*.54 + frost.r*.24 + powder.g*.22;
		ice *= 1.0 + (flute-.61)*.53*fine;
		detail = mix(detail, (frost.ba + powder.ba - 1.0)*.42, snow*fine);
	}
	ice *= mix(vec3(1.0),vec3(.48,.64,.81),step_mask);
	// A blue lip where powder banks against dark rock. Keep the snow
	// response above the stone and below the physical trail impressions.
	ice *= mix(vec3(.78,.85,.94),vec3(1.035,1.035,1.02),smoothstep(.30,.84,snow));
	vec3 ground = mix(rock,ice,snow);
	albedo = mix(albedo,ground,mask);
	roughness = mix(roughness,mix(.86,.71,snow),mask);
	if (near_ground) {
		vec3 local = normalize(vec3(detail.x,1.,detail.y));
		mapped = mix(mapped,local,mask);
		depth = mix(depth,mix(.92,.42,snow) * (1.0-smoothstep(150.0,900.0,distance_m)),mask);
	}
}

// The grass and weather still read the wide, coarse R8 track map. In the
// central eight metres prefer the true boot/hoof outline and its bevel.
uniform sampler2D imprint_map : filter_linear, repeat_disable;
uniform vec4 imprint_window = vec4(0.0);
vec4 highland_imprint(vec2 xz) {
	if (imprint_window.z < 1.0) return vec4(0.0);
	vec2 uv = (xz - imprint_window.xy)/imprint_window.z;
	float edge = max(abs(uv.x-.5),abs(uv.y-.5));
	if (edge >= .5) return vec4(0.0);
	float fade = 1.0-smoothstep(.34,.497,edge);
	vec2 d = vec2(.00390625,0.0);
	float a = textureLod(imprint_map,uv,0.0).r;
	float sx = textureLod(imprint_map,uv+d,0.0).r - textureLod(imprint_map,uv-d,0.0).r;
	float sz = textureLod(imprint_map,uv+d.yx,0.0).r - textureLod(imprint_map,uv-d.yx,0.0).r;
	return vec4(sx,-sz,a,fade);
}

void highland_press(vec4 print_depth, float snow, inout vec3 albedo, inout vec2 normal, inout float depth, inout float roughness) {
	float strength = print_depth.a * smoothstep(.09,.55,snow);
	float floor_mask = strength * print_depth.z;
	float lip = strength * length(print_depth.xy);
	albedo *= vec3(1.) - vec3(.40,.29,.16)*floor_mask + vec3(.16,.15,.10)*lip;
	normal += print_depth.xy*.47*strength;
	depth = mix(depth, .92, clamp(lip+floor_mask,0.,1.));
	roughness = mix(roughness,.58,floor_mask);
}

// Show look (v0.5.1): the scanned rock stays as it is, its own colours only a little stronger (dev 26 December: "restore them but make
// the colors slightly more vibrant"). Snow, meadow and the dark woods keep theirs. Rollback: SHOW_ROCK = 0.0.
#include "res://world/look/look_switch.gdshaderinc"
#define SHOW_ROCK (0.38 * show_look)
#include "res://world/look/show_wild.gdshaderinc"
void show_mountain(vec3 p, inout vec3 col) {
	float lum = dot(col, vec3(.2126, .7152, .0722));
	float amount = (1. - smoothstep(.012, .070, col.g - max(col.r, col.b))) * (1. - smoothstep(.50, .70, lum));
	float up = abs(normalize(cross(dFdx(p), dFdy(p)) + vec3(0., 1e-6, 0.)).y);
	amount *= max(smoothstep(60., 150., p.y), 1. - smoothstep(.74, .90, up)) * (1. - show_wild(p.xz) * (1. - smoothstep(120., 200., p.y)));
	col = max(col + (col - lum) * SHOW_ROCK * amount, vec3(0.)) * (1. + .06 * amount * show_look);
}
// Integrate a short bank of cold mist below the observer. Use the fraction
// of this particular sight line under the inversion, not a white overlay on
// every high-altitude camera. Close terrain and detail stay clear.
void highland_air(vec3 p, vec3 eye, inout vec3 col, inout vec3 ambient) {
	show_mountain(p,col);
	float lift = smoothstep(150.,620.,max(eye.y,p.y));
	if (lift < .001) return;
	float d = length(p-eye);
	if (d < 144.) return;
	float inversion = 342. + 106.*sin(p.x*.0037+p.z*.0019);
	float a = smoothstep(-21.,inversion,eye.y);
	float b = smoothstep(-21.,inversion,p.y);
	float path = (1.-.82*a*b-.22*abs(a-b));
	float mist = lift * path * smoothstep(144.,1970.,d)*.30;
	col *= 1.-mist*.87;
	ambient += mix(vec3(.028,.043,.084),vec3(.44,.58,.75),sky_daylight)*mist;
}

// Broad penumbra from the actual tree distribution. No periodic stand mask.
// Always sample a smoothed mip so the 8 m bake grid cannot show in flight.
uniform sampler2D fir_canopy : filter_linear_mipmap, repeat_disable;
void highland_belt(vec3 p, vec3 n, float coverage, float dist, float natural, inout vec3 col) {
	if (natural < .01 || p.y < 1. || p.y > 1430.) return;
	vec2 uv = ((p.xz+vec2(8192.,10240.))*.125+.5)/vec2(2561.,2049.);
	float forest = textureLod(fir_canopy,uv,1.15+1.8*smoothstep(1600.,6500.,dist)).r;
	float shadow = smoothstep(.08,.93,forest)*natural*smoothstep(.53,.91,n.y);
	float far_mix = smoothstep(1200.,4900.,dist);
	vec3 shade = col*vec3(.80,.92,.86);
	vec3 distant = mix(shade,vec3(.070,.235,.140),.68+.16*coverage);
	col = mix(col,mix(shade,distant,far_mix),shadow);
}
