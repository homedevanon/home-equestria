shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

uniform float phase = 0.;
varying vec2 wheel;
varying float radius;

// The outer air rolls back over the front. The short waves share a centre,
// but each leaves its own torn edge in the spreading spectrum.
void vertex() {
	radius = UV.y;
	wheel = VERTEX.xy;
	float a = UV.x*6.283185;
	float teeth = .008*sin(29.*a+5.*phase)+.006*cos(49.*a-3.*phase)+.004*sin(13.*a);
	VERTEX.xy *= 1.+teeth*smoothstep(.4,1.,radius);
	VERTEX.z *= 1.48-phase*.55;
}

vec3 spectrum(float hue) {
	vec3 bands = abs(fract(hue + vec3(0.,.666667,.333333))*6.-3.);
	vec3 light = clamp(bands-1.,0.,1.);
	return light*light*vec3(1.04,.89,1.07)+vec3(.014,.009,.027);
}

float band(float offset,float width,float feather) {
	return 1.-smoothstep(width,width+feather,abs(offset));
}

void fragment() {
	float r = radius;
	float a = atan(wheel.y,wheel.x+.00001);
	float age = phase;
	float grit = sin(58.*a + 12.*age + sin(31.*a)) * .50
				+ sin(113.*a-8.*age) * .31 + sin(149.*a+8.*age)*.19;
	float aa = clamp(fwidth(r)*.65,.001,.031);
	grit *= 1.-smoothstep(.007,.029,aa);
	float distance = r - .014*grit;
	float front = band(distance-.96,.029+grit*.01,.025+aa);
	float shoulder = band(r-.94,.02,.117+aa);
	float wake = band(distance-(.799-.069*age),.019,.038+aa);
	float ripple = band(r-(.648-.12*age),.009,.026+aa);
	float wind = abs(cos(41.*a+.56*sin(23.*a)+.9*age));
	float strands = smoothstep(.7,.99,wind)*(.4+.6*abs(grit));
	float run = (.7+.3*cos(9.*a+2.3))*strands;
	float spray = band(r-.91,.017,.21)*run;
	float ray = max(band(sin(4.*a+.36)*r,.0006,.009),.41*band(sin(7.*a-.59)*r,.0002,.008));
	float inside = 1.-smoothstep(.08,.95,r);
	float flash = 1.-smoothstep(.035,.29,age);
	float globe = exp(-r*r*mix(28.,11.,flash))*(.12+.88*flash);
	float horizon = band(distance-1.022,.001,.012+aa);
	vec3 colour = spectrum((a-2.41)*.159155 + .038*sin(3.*a) + (1.-r)*.14);
	float colour_weight = clamp(front + wake*.71 + ripple*.46 + spray*.7,.0,1.);
	vec3 ice = vec3(.82,1.08,1.33);
	float beam = (.16+.39*run+.16*flash)*inside + globe*.69 + ray*(1.-smoothstep(.67,1.05,r))*(.42+.58*flash);
	vec3 hot = mix(ice,vec3(1.67,1.59,1.65),min(1.,globe+.77*ray));
	ALBEDO = mix(hot,colour,colour_weight) + beam*vec3(.74,.72,.86) + horizon*.45;
	float body = shoulder*.28 + front*.92 + wake*.69 + ripple*.37 + horizon*.48;
	float fade = 1.-smoothstep(.43,1.,age);
	ALPHA = min(.99, body+spray*.66+beam*.96+inside*.07) * fade * smoothstep(.68,1.78,length(VERTEX));
}
