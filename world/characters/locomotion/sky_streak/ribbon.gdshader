shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

// One span per pair. Centre and half-width are already expressed in the
// same head-centred frame for both eyes. The sides never billboard per eye.
uniform vec4 path[96];
uniform vec4 across[96];
uniform int count = 0;
uniform float shine = 0.;
varying float age;
varying float crosswise;
varying float arc;

void vertex() {
	int segment = int(round(UV.x*95.));
	int k = min(95,segment+int(round(UV.y)));
	vec4 c = path[k];
	vec4 b = across[k];
	age = c.w;
	arc = abs(b.w);
	crosswise = VERTEX.y;
	VERTEX = c.xyz + b.xyz * crosswise;
	if (segment >= count-1 || across[segment+1].w < 0.) VERTEX = vec3(0.);
}

vec3 stripes(float v, float aa) {
	vec3 col = vec3(.99,.026,.047);
	col = mix(col,vec3(1.,.262,.021),smoothstep(.17-aa,.17+aa,v));
	col = mix(col,vec3(1.,.935,.076),smoothstep(.337-aa,.337+aa,v));
	col = mix(col,vec3(.066,.81,.144),smoothstep(.50-aa,.50+aa,v));
	col = mix(col,vec3(.022,.39,1.),smoothstep(.676-aa,.676+aa,v));
	return mix(col,vec3(.39,.042,.89),smoothstep(.841-aa,.841+aa,v));
}

float point_light(vec2 p) {
	vec2 q = abs(p);
	float r = length(q);
	return (1.-smoothstep(.1,.73,r+6.*min(q.x,q.y))) + .28*(1.-smoothstep(.0,1.1,r));
}

void fragment() {
	float edge = abs(crosswise);
	float v = .5 - crosswise*.731;
	float aa = clamp(.44*fwidth(v),.002,.125);
	float seed = floor(arc*.345);
	float side = fract(seed*.618)<.5 ? -1. : 1.;
	float dust = point_light(vec2((fract(arc*.345)-.5)*7.,(crosswise-side*.57)*4.));
	float outer = 1.-smoothstep(.64-aa,.72+aa,edge);
	float bloom = (1.-smoothstep(.46,.99,edge)) * .33;
	vec3 col = stripes(v,aa);
	// A narrow warm highlight, and occasional little four-point flecks.
	float gold = (1.-smoothstep(0.,.087+aa,abs(v-.421)))*(.49+.26*shine);
	float light = dust * (.40+.53*step(.64,fract(seed*.739))) + gold;
	col += vec3(1.13,1.08,.99)*light;
	col = mix(col, vec3(1.,.92,.95), (1.-outer)*.73);
	float end = .96-.08*fract(floor(clamp(v,.0,.999)*6.)*.716);
	float fade = 1.-smoothstep(.18,end,age);
	ALBEDO = col;
	ALPHA = fade * smoothstep(.51,1.24,length(VERTEX)) * min(.97+shine*.03, max(outer*.97,bloom) + dust*.78);
}
