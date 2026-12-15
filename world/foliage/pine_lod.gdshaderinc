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
