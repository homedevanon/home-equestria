// Colours are authored sRGB. A fourth byte distinguishes lanterns, glass, metal and water.
global uniform vec4 interior_light;
uniform float hours = -1.0;
uniform bool indoors = false;
#ifdef INTERIOR_PASS
uniform float daylight_fill = 0.0;
// Show look (v0.5.1): wallpaper. A wall's spare byte names its pattern (12 sun and moon, 16 striped diamonds, 20 stars,
// 24 heart trellis, 28 stars on a ceiling); UV is metres along the wall and metres below its top edge.
uniform sampler2D show_papers : repeat_enable, filter_linear_mipmap_anisotropic, hint_default_black;
uniform sampler2D show_frieze : repeat_enable, filter_linear_mipmap_anisotropic, hint_default_black;
void show_paper(inout vec3 rgb, float code, vec2 at) {
	vec2 dx = dFdx(at), dy = dFdy(at);
	int kind = int(floor(code * 63.75 - 1.5));   // byte 12, 16, 20, 24, 28 -> 1 to 5
	if (kind < 1 || kind > 5) return;
	vec4 art = textureGrad(show_papers, at * .5, dx * .5, dy * .5);
	float drawn = kind == 1 ? art.r : kind == 2 ? art.g : kind == 4 ? art.a : art.b;
	float light = dot(rgb, vec3(.2126,.7152,.0722));
	vec3 ink = mix(rgb * 1.42 + vec3(.020,.018,.045), rgb * vec3(.800,.690,.850), smoothstep(.30,.46,light));
	rgb = mix(rgb, ink, drawn * (kind == 5 ? .75 : .90));
	if (kind < 5 && at.y < .98) {
		vec4 swag = textureGrad(show_frieze, at * vec2(.5,1.), dx * vec2(.5,1.), dy * vec2(.5,1.));
		vec3 cloth = kind == 1 ? vec3(.352,.205,.680) : kind == 2 ? vec3(.830,.235,.440) : kind == 3 ? vec3(.170,.290,.800) : vec3(.880,.330,.215);
		rgb = mix(rgb, cloth * (1.22 - .52 * smoothstep(.62,.95,swag.r)), smoothstep(.25,.55,swag.r));
		rgb = mix(rgb, vec3(.880,.530,.095), smoothstep(.30,.65,swag.g));
	}
}
#endif
uniform bool avenue = false;
instance uniform vec4 paint = vec4(1.,1.,1.,0.);
instance uniform float lamps = 1.0;
instance uniform float flash = 0.0;
instance uniform vec4 dye : source_color = vec4(1.,1.,1.,0.);
instance uniform float highlight = 0.0;
varying vec3 tint;
varying float night;
varying float tag;
varying float side_glow;
varying float lit_windows;
varying float ripple;
#include "res://world/buildings/window_glow/lamp_glass.gdshaderinc"
#ifndef INTERIOR_PASS
#include "res://world/look/show_light.gdshaderinc"
#endif
// Show look (v0.5.1): the street swatch now picks a wall and a roof that belong together (sRGB), cream, pink, blue, lilac, mint.
void show_house(vec3 swatch, out vec3 wall, out vec3 roof) {
	wall = vec3(.992,.925,.808); roof = vec3(.690,.588,.878);
	if (swatch.r > .89) { wall = vec3(.984,.863,.918); roof = vec3(.875,.569,.749); }
	else if (swatch.r > .80) { wall = vec3(.945,.906,.992); roof = vec3(.796,.612,.910); }
	else if (swatch.r > .60) { wall = vec3(.996,.949,.784); roof = vec3(.725,.561,.835); }
	else if (swatch.r > .42) { wall = vec3(.992,.925,.808); roof = vec3(.639,.565,.898); }
	else if (swatch.g > .50) { wall = vec3(.804,.929,.965); roof = vec3(.549,.698,.902); }
	else { wall = vec3(.839,.949,.894); roof = vec3(.576,.627,.871); }
}

#ifdef INTERIOR_PASS
// Show look (v0.5.1): inside, dark navy, plum and brown paint is lifted until it reads as a clean colour, and shade keeps
// most of the paint, as in the show's rooms. Gold, glass, lamps and water keep their own bytes.
const vec3 SHOW_ROOM_DAY = vec3(.845,.800,.765);
// 28 Dec: dimmed by the same share as the rooms of Horseville the evening before (sky_controller.gd SHOW_ROOM_NIGHT, x 0.695).
const vec3 SHOW_ROOM_NIGHT = vec3(.229,.198,.278);
vec3 show_room_paint(vec3 enamel) {
	float high = max(enamel.r,max(enamel.g,enamel.b));
	float low = min(enamel.r,min(enamel.g,enamel.b));
	float chroma = (high-low)/max(high,.001);
	vec3 pure = enamel/max(high,.02);
	// .12 -> .50, .30 -> .60, .60 -> .77, .90 -> .95
	float value = high + .43*pow(1.-high,2.2)*smoothstep(.02,.10,high);
	// A lifted dark tone would look chalky: pull a coloured one a little further from grey.
	pure = mix(vec3(dot(pure,vec3(.333))),pure,1.+.18*smoothstep(.18,.45,chroma)*(1.-smoothstep(.75,.95,chroma)));
	return clamp(pure*value,vec3(0.),vec3(1.));
}
#endif

#ifdef BOXWOOD
uniform sampler2D cuttings : repeat_enable, filter_linear_mipmap_anisotropic;
varying vec3 hedge_coord;
varying flat vec3 hedge_face;
#endif

#ifdef FRONTAGE
#include "res://world/look/glazing/leadwork.gdshaderinc"
#endif
void vertex() {
#ifdef FRONTAGE
	pane_light=light_behind_bar(VERTEX_ID);
#endif
#ifdef BOXWOOD
	hedge_coord = VERTEX;
	hedge_face = abs(NORMAL);
#endif
	tag = COLOR.a;
#ifdef FRONTAGE
	// Three layers of a venue door jamb were baked on one plane.
	// Raise the ivory lining off the paint and the brass off the lining.
	if (trim_relief > 0.) {
		// The Last Star's lining is cream (1, .91, .65) and its gilding (1, .84, .51) carries no brass tag.
		float gilt = float(tag < .12 && COLOR.r > .95 && COLOR.g > .80 && COLOR.g < .87 && COLOR.b < .6);
		float ivory = float(tag < .12 && min(COLOR.r, COLOR.g) > .86 && COLOR.b > .6);
		float brass = max(gilt, float(tag > .23 && tag < .26));
		VERTEX += NORMAL * (trim_relief * (ivory + 2.0 * brass));
	}
#endif
	if (tag > .122 && tag < .188) {
		float reach = clamp((tag - .129) * 20.833,0.,1.);
		float angle = TIME * 2.781 - reach * 6.901 + VERTEX.x*.281 + VERTEX.z*.31;
		VERTEX.z += reach * (.079*sin(angle)+.021*cos(2.71*angle));
		VERTEX.y += reach * (.064*cos(.845*angle) + .017*sin(angle*2.119));
	}
	ripple = 0.;
	if (tag > .39 && tag < .5) {
		float trail = VERTEX.y * 59. + VERTEX.x * 10.3 + VERTEX.z * 11.72 + TIME * 16.;
		ripple = .43 + .35*sin(trail) + .193*sin(trail*1.76);
	}
	vec4 pigment = avenue ? INSTANCE_CUSTOM : paint;
	vec3 enamel = COLOR.rgb;
	lit_windows = float(pigment.a >= 0.);
	if (pigment.a < 0.) pigment.a = -1.-pigment.a;
	// Preserve the gold hardware, glazing and brick. Pigment on the cool roof
	// echoes in the limewash. The three distances use the same street swatch.
	if (tag < .12 && pigment.a > .01) {
		float glazed = smoothstep(.014,.142,enamel.b-enamel.g) * (1.-smoothstep(.69,.97,enamel.g));
		float wall = smoothstep(.752,.931,min(enamel.r,enamel.g)) * smoothstep(.61,.84,enamel.b);
		float value = max(enamel.b,max(enamel.g,enamel.r));
		vec3 show_wall; vec3 show_roof;
		show_house(pigment.rgb,show_wall,show_roof);
		enamel = mix(enamel,show_roof*clamp(value*.95+.36,.70,1.06),glazed*.90);
		enamel = mix(enamel,show_wall*mix(.93,1.02,smoothstep(.75,.97,value)),wall*.88);
	}
#ifdef INTERIOR_PASS
	if (tag < .12) enamel = show_room_paint(enamel);
#endif
	tint = pow(max(enamel, vec3(0.0)), vec3(2.2));
	float luma = dot(interior_light.rgb,vec3(.2126,.7152,.0722));
	night = hours < 0. ? 1.0 - smoothstep(.12,.35,luma) : hours;
	side_glow = smoothstep(.17,.91,fract((VERTEX.y-.088)*.342));
}

void fragment() {
	vec3 rgb = tint;
	float bulb = smoothstep(.54,.59,tag) * (1. - smoothstep(.65,.72,tag));
	float daylight = step(.753,tag);
	float water = smoothstep(.39,.42,tag) * (1. - smoothstep(.49,.51,tag));
	float metal = smoothstep(.20,.23,tag) * (1. - smoothstep(.26,.3,tag));
	float rooflight = smoothstep(.318,.333,tag)*(1.-smoothstep(.35,.379,tag));
	float lit = night * clamp(lamps,0.,1.) * lit_windows;
	float coverage = max(rgb.r,max(rgb.g,rgb.b))-min(rgb.r,min(rgb.g,rgb.b));
	rgb = mix(rgb, dye.rgb * (.72+dot(rgb,vec3(.299,.587,.114))*.5),dye.a*clamp(coverage*3.4, .15, 1.)*(1.-metal));
	rgb *= 1.0 - .42 * bulb * (1.-lamps);
	// Panes by day: the show's clear cyan; white glints and warm glass stay.
	rgb = mix(rgb, vec3(.168,.686,.811) * (.78 + .7*dot(rgb,vec3(.2126,.7152,.0722))), daylight * .74 * smoothstep(.03,.22,rgb.b-rgb.r));
#ifdef INTERIOR_PASS
	if (tag > .042 && tag < .114) show_paper(rgb, tag, UV);
#endif
	if (dot(NORMAL,VIEW)<0.) NORMAL = -NORMAL;
	rgb = mix(rgb,vec3(.119,.676,.949) * (.67 + .457 * ripple),water * .69);
#ifdef BOXWOOD
	// A tile in metres keeps the painted tufts the same size round corners.
	// Use explicit derivatives so a gate or a roof edge cannot spoil its mip.
	vec2 wall = vec2(hedge_coord.x-hedge_coord.z,hedge_coord.y);
	vec2 st = (hedge_face.y>.68 ? hedge_coord.xz : wall) * .273;
	vec2 sx=dFdx(st), sy=dFdy(st);
	if (tag>.511 && tag<.536) {
		float tuft=textureGrad(cuttings,st,sx,sy).r;
		float under=smoothstep(.16,3.96,hedge_coord.y+.41*tuft);
		rgb *= vec3(.562,.662,.763)+vec3(.629,.426,.163)*under;
		rgb *= (.293+tuft*1.457);
	}
#endif
	ALBEDO = rgb * (1.0 + .16 * metal);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	vec3 pearl = mix(vec3(2.11,.37,.091),vec3(4.53,1.78,.404),side_glow);
	vec3 glimmer = mix(rgb * .296 * (1.-.93*night), pearl, lit);
	// Real lamps illuminate the furnishings. Only the street facade
	// receives a small fill so distant silhouettes remain readable.
#ifdef INTERIOR_PASS
	// Low, cool skylight left after the window light and fixture pools.
	// Down-facing surfaces receive less than the floor. The day/night
	// transition follows the same sky as the glass on the street.
	vec3 world_n = (INV_VIEW_MATRIX * vec4(NORMAL,0.)).xyz;
	float bounce = .90 + .10 * world_n.y;
	vec3 room = rgb * mix(SHOW_ROOM_DAY * (.90 + .32 * daylight_fill), SHOW_ROOM_NIGHT, night) * bounce;
	glimmer = rgb * (.54 - .38 * night);
#else
	vec3 room = indoors ? vec3(0.) : rgb * mix(.034,.014,night);
#endif
	EMISSION = room + daylight * glimmer + bulb * (lit * vec3(2.1,.88,.257) + rgb * .34 * lamps) + water * rgb * (.136 + .19 * ripple) + vec3(.32,.23,.078) * flash + highlight * rgb;
	EMISSION += metal * rgb * vec3(.20,.17,.10) * (1.-.85*night);   // gold stays yellow in shade
	EMISSION += rooflight * (rgb*vec3(1.66,1.19,.981)*(.21+lit*.64)+lit*vec3(.28,.173,.09));
#ifndef INTERIOR_PASS
	// The smallest lantern facets fall below a pixel long before a
	// full-height pane. Suppress their HDR peak while retaining the hue.
	// Use the projected footprint so zoom and render scale agree.
	float px = abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y * .5 / max(.01,-VERTEX.z);
	// Resolve the narrow lines of warm brass against the light behind
	// them as they become smaller than a pixel. Preserve broad windows.
#ifdef FRONTAGE
	float narrow = pane_light * (1.-smoothstep(5.,avenue ? 46. : 22.,px));
	ALBEDO = mix(ALBEDO,vec3(.28,.53,.65),narrow*.62);
	EMISSION = mix(EMISSION,room+glimmer*.83,narrow);
	daylight = max(daylight,narrow);
#endif
	float projected = px * mix(.62,1.,abs(dot(NORMAL,VIEW)));
	float glass_gain = mix(.068,1.,smoothstep(.91,avenue ? 8.2 : 5.85,projected));
	float bulb_gain = mix(.067,1.,smoothstep(1.4,16.,px));
	EMISSION *= mix(1.,glass_gain, max(daylight, rooflight)) * mix(1.,bulb_gain,bulb);
#endif
}
