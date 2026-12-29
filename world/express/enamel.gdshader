shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap, specular_schlick_ggx;

// The workshop stores swatches as sRGB bytes. The fourth byte distinguishes
// metal, lantern glass and small cut stones. Geometry is opaque in this pass.
global uniform vec4 interior_light;
varying vec3 enamel;
varying float grade;
varying float dark;
uniform float interior = 0.0;
uniform bool nightjar = false;
instance uniform float warmth = 1.0;
instance uniform float highlight = 0.0;

void vertex() {
	vec3 swatch = COLOR.rgb;
	// Change only the raspberry lacquer on the second engine and tender.
	// Both locomotives keep the same brass, lights, cab and firebox.
	if (nightjar && swatch.r-swatch.g>.196 && swatch.b-swatch.g>.095 && swatch.r>swatch.b-.063) {
		swatch = vec3(.64*swatch.g+.082,.4*swatch.r+.515*swatch.b,.727*swatch.r+.245*swatch.b);
	}
	enamel = pow(max(swatch, vec3(0.)), vec3(2.2));
	grade = COLOR.a;
	dark = 1. - smoothstep(.105, .345, dot(interior_light.rgb, vec3(.21,.715,.075)));
}

void fragment() {
	vec3 paint = enamel;
	float brass = float(grade > .19 && grade < .28);
	float crystal = float(grade > .286 && grade < .37);
	float bulb = float(grade > .51 && grade < .69);
	if (dot(NORMAL, VIEW)<0.) NORMAL = -NORMAL;
	ALBEDO = paint;
	METALLIC = .235 * brass + .095 * crystal;
	ROUGHNESS = .865 - .468 * brass - .5 * crystal - .2 * bulb;
	SPECULAR = .267 + .173 * brass + .336 * crystal;
	// Clamped to 1 as well: the dot can round past 1 where a face looks straight at the eye, and pow() of
	// the negative rest is not a number (one such pixel is a white flash in the glow).
	float gloss = pow(1. - clamp(dot(NORMAL,VIEW),0.,1.),3.);
	EMISSION = paint * (bulb*(1.03 + .61*dark)*warmth + crystal*(.17+.33*gloss) + .041*brass);
	EMISSION += paint*interior*(.157 + vec3(1.,.68,.43)*.236*warmth);
	EMISSION += vec3(.57,.37,.17)*highlight*(.213+.51*gloss);
}

