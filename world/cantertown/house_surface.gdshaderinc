// Colours are authored sRGB. A fourth byte distinguishes lanterns, glass, metal and water.
global uniform vec4 interior_light;
uniform float hours = -1.0;
uniform bool indoors = false;
#ifdef INTERIOR_PASS
uniform float daylight_fill = 0.0;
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

#ifdef BOXWOOD
uniform sampler2D cuttings : repeat_enable, filter_linear_mipmap_anisotropic;
varying vec3 hedge_coord;
varying flat vec3 hedge_face;
#endif

void vertex() {
#ifdef BOXWOOD
	hedge_coord = VERTEX;
	hedge_face = abs(NORMAL);
#endif
	tag = COLOR.a;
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
		vec3 blue = (pigment.rgb * value + vec3(.051 * value)) * .997;
		enamel = mix(enamel,blue,glazed*pigment.a);
		vec3 plaster = mix(enamel, vec3(.743)+pigment.rgb*.282,wall*.493);
		enamel = mix(enamel,plaster,pigment.a);
	}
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
	ROUGHNESS = .83 - .41 * metal - .39 * daylight - .53 * water;
	SPECULAR = .2 + .4 * metal + .19 * water;
	vec3 pearl = mix(vec3(2.11,.37,.091),vec3(4.53,1.78,.404),side_glow);
	vec3 glimmer = mix(rgb * .296 * (1.-.93*night), pearl, lit);
	// Real lamps illuminate the furnishings. Only the street facade
	// receives a small fill so distant silhouettes remain readable.
#ifdef INTERIOR_PASS
	// Low, cool skylight left after the window light and fixture pools.
	// Down-facing surfaces receive less than the floor. The day/night
	// transition follows the same sky as the glass on the street.
	vec3 world_n = (INV_VIEW_MATRIX * vec4(NORMAL,0.)).xyz;
	float bounce = .74 + .25 * world_n.y;
	vec3 dim = mix(min(interior_light.rgb * .192, vec3(.138,.156,.19)),
		vec3(.036,.045,.071), night);
	// Public halls publish their measured window to floor ratio. The
	// default stays zero for the furnished residences and palace.
	vec3 skylight = vec3(1.,.94,.87) * daylight_fill * mix(1.,.14,night);
	vec3 room = rgb * (dim + skylight) * bounce;
	glimmer = rgb * (.54 - .38 * night);
#else
	vec3 room = indoors ? vec3(0.) : rgb * mix(.034,.014,night);
#endif
	EMISSION = room + daylight * glimmer + bulb * (lit * vec3(2.1,.88,.257) + rgb * .34 * lamps) + water * rgb * (.136 + .19 * ripple) + vec3(.32,.23,.078) * flash + highlight * rgb;
	EMISSION += rooflight * (rgb*vec3(1.66,1.19,.981)*(.21+lit*.64)+lit*vec3(.28,.173,.09));
}
