shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// The sheet travels with the ink. A strip of the same fibres turns away
// over each drum. All closed rolls in a case share a single material.
uniform sampler2D reeds : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D writing : filter_linear, repeat_disable;
uniform float travel = 0.0;
uniform float opened = 1.0;
uniform float plate = -1.0;
uniform bool browsing = false;
uniform bool furled = false;
varying flat float band;
varying flat vec3 across;
varying flat vec3 down;

void vertex() {
	across = normalize(MODELVIEW_MATRIX[0].xyz);
	down = normalize(MODELVIEW_MATRIX[2].xyz);
	band = plate < 0.0 ? INSTANCE_CUSTOM.x : plate;
}

vec3 paper(vec2 p) {
	return texture(reeds, vec2(clamp(p.x, .001, .999), p.y)).rgb;
}

void fragment() {
	vec3 pigment;
	float gloss = .12;
	float rough = .92;
	float type = floor(UV.x);
	vec2 local = vec2(fract(UV.x), UV.y);
	float shine = 0.0;
	if (type < 1.0) {
		vec2 p = vec2(local.x, (local.y-.5)*opened+.5);
		vec2 surface = vec2(p.x,travel + p.y*1.567 + .1);
		vec3 sheet = paper(surface);
		float edge = max(0.,abs(p.y-.5) - opened*.409);
		float curl = smoothstep(0.,.087,edge);
		sheet *= mix(vec3(1.),vec3(.51,.37,.24),curl);
		if (FRONT_FACING) {
			vec2 pixel = vec2(1.)/vec2(textureSize(writing,0));
			vec4 mark = texture(writing,p);
			vec2 spread = pixel*clamp(.40*fwidth(p)/pixel,1.0,2.1);
			vec4 a = texture(writing,p-vec2(spread.x,0.));
			vec4 b = texture(writing,p+vec2(spread.x,0.));
			vec4 c = texture(writing,p-vec2(0.,spread.y));
			vec4 d = texture(writing,p+vec2(0.,spread.y));
			float left = a.a;
			float right = b.a;
			float above = c.a;
			float below = d.a;
			float small = smoothstep(1.0,3.4,length(fwidth(p)/pixel));
			vec4 mean = mix(mark,(mark*2.+a+b+c+d)/6.,small);
			float edge_ink = max(max(left,right),max(above,below));
			float letter = smoothstep(.025,.80,max(mean.a,edge_ink*mix(.52,.77,small)));
			float centre = smoothstep(.32,.91,mean.r);
			float grain = paper(surface * vec2(1.,3.1)).r;
			// A dark green keyline encloses the lighter leaf-green impression.
			vec3 ink = mix(vec3(.003,.022,.010),vec3(.030,.124,.035),centre) * (.75 + grain*.43);

			float bite = smoothstep(.05,.64,opened) * (1.-smoothstep(.004,.083,edge));
			vec2 bevel = vec2(right-left,below-above)*bite;
			NORMAL = normalize(NORMAL + (across*bevel.x+down*bevel.y)*.57);
			float lip = dot(bevel,vec2(-.37,-.69));
			sheet *= 1. + min(lip,0.)*.31;
			sheet += vec3(.38,.25,.145)*max(0.,lip);
			ink *= 1. - .43*clamp(-lip,0.,1.);
			sheet = mix(sheet,ink,letter*bite*clamp(.99+.025*grain,.99,1.));
		}
		pigment = sheet;
	} else if (type < 2.) {
		float vein = .88+.12*sin(local.x*283.0+sin(local.y*18.85));
		pigment = vec3(.245,.082,.038)*vein;
		rough = .58;
		gloss = .44;
	} else if (type < 3.) {
		pigment = vec3(.76,.392,.104);
		rough = .34;
		gloss = .72;
	} else if (type < 4.) {
		// The ferrules extend beyond the paper. Projecting by local X keeps
		// the long water stains at the ends of the roll.
		float roll_u = (local.x-.5)/(furled ? .44 : .51) + .5;
		pigment = paper(vec2(roll_u,local.y + band*.037));
		pigment *= .965 + .03*cos(local.y*37.70);
	} else if (type < 5.) {
		pigment = mix(vec3(.016,.175,.116),vec3(.35,.063,.116),fract(band*.617));
	} else {
		pigment = vec3(.51,.044,.04);
		gloss = .53;
		rough = .46;
	}
	if (browsing) shine = .10+.5*pow(max(1.-abs(dot(normalize(NORMAL),normalize(VIEW))),0.),2.);
	ALBEDO = pigment;
	EMISSION = pigment * (type < 1.0 ? .32 : .12) + vec3(.11,.61,1.)*shine;
	ROUGHNESS = rough;
	SPECULAR = gloss;
}
