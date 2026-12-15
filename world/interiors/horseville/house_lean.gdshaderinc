// The Blender cut planes and the change in sideways travel per metre of rise.
// Shared exterior materials read one row per address (frontage.gd Sheet).
// Eight sets of 96 vec4 use 12 KiB and preserve the original linear colours.
#ifdef COTTAGE_SHEET
uniform vec4 cottage_paint[768];
instance uniform int cottage_offset = 0;
#define COTTAGE_INK(i) cottage_paint[cottage_offset + (i)]
#define house_lean COTTAGE_INK(64)
#define joinery COTTAGE_INK(65)
#define wall_roll COTTAGE_INK(66)
#define roof_roll COTTAGE_INK(67)
#ifdef COTTAGE_FRONTAGE
#define COTTAGE_RETURN(i) COTTAGE_INK(68 + (i))
#define panel COTTAGE_INK(86)
#define figure COTTAGE_INK(87)
#define shared_wall COTTAGE_INK(88)
#define outer_sash COTTAGE_INK(89).rgb
#define stem COTTAGE_INK(90).rgb
#define bloom COTTAGE_INK(91).rgb
#define dot_ink COTTAGE_INK(92).rgb
#endif
#else
uniform vec4 house_lean = vec4(0.0);
#define COTTAGE_INK(i) pigments[i]
#define COTTAGE_RETURN(i) returns[i]
#endif

void fit_gable(inout vec3 p, inout vec3 normal) {
	vec2 rise = p.yy - house_lean.xy;
	p.x += dot(max(rise,vec2(0.0)),house_lean.zw);
	normal.y -= normal.x * dot(step(vec2(0.0),rise),house_lean.zw);
	normal = normalize(normal);
}
