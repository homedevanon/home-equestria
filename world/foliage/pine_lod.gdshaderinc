// Both sides of the crown handoff use the main camera, including in stereo.
// Vary the handoff per tree so a flight never switches a whole row together.
float fir_hash(vec2 point) {
	vec3 q = fract(vec3(point.xyx)*vec3(.1031,.11369,.13787));
	q += dot(q,q.yzx+19.19);
	return fract((q.x+q.y)*q.z);
}
float fir_switch(vec2 point) {
	return 97.0 + 21.0*fir_hash(point);
}
// A flat picture of a fir has no branches that shade each other, so it stood much lighter than the real crown it takes over from.
// Deeper needles and a normal turned part way to the eye give it that crown's mean colour in sun, shade, evening and night, in both
// styles (fitted 2026-12-29, captures/town-polish-20261229/firs_before_after.png). The dark woods keep their look (show_wild).
#include "res://world/look/show_wild.gdshaderinc"
const float FIR_DEEP = .72;   // the crown's paint, of the picture's
const float FIR_TURN = .40;   // 0 = lit from above only, 1 = facing the eye
vec3 fir_normal(vec3 foot, vec3 eye, float turn) {
	vec2 to_eye = eye.xz - foot.xz;
	return mix(vec3(.12, .97, .21), vec3(to_eye.x, 0.0, to_eye.y) / max(length(to_eye), 1.0), turn);
}
// xyz = the normal of the card in the world, w = its paint.
vec4 fir_card(vec3 foot, vec3 eye) {
	float open_ = 1.0 - show_wild(foot.xz);
	return vec4(fir_normal(foot, eye, FIR_TURN * open_), mix(1.0, FIR_DEEP, open_));
}
