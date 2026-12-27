// Where the show look (v0.5.1) stays out: the Everfree, the castle woods and Hollow Shades keep the ground and the trees of v0.5.0
// (dev 26 December: "wtf everfree"). 1 = deep inside, 0 = outside. Ground (show_ground) and trees (show_tree_own) read the same
// border, and it wanders: the old land edits end on straight lines, which looked like dark squares cut into the lawn.
#ifndef SHOW_WILD
#define SHOW_WILD
float show_wild(vec2 xz) {
	vec2 p = xz + 34.0 * sin(xz.yx * .0131 + vec2(1.7, .4)) + 15.0 * sin(xz.yx * .0370 + vec2(4.0, 2.1)) + 6.0 * sin(xz.yx * .1130 + vec2(.6, 5.2));
	// The Everfree: x -440..560, z 300..1300. The castle woods with the wood between the two: x 400..3520, z 420..3267.
	vec2 forest = abs(p - vec2(60.0, 800.0)) - vec2(500.0);
	vec2 castle = abs(p - vec2(1960.0, 1843.0)) - vec2(1560.0, 1423.0);
	float out_ = min(max(forest.x, forest.y), max(castle.x, castle.y));   // metres outside the border, below 0 inside
	return max(1.0 - smoothstep(-84.0, -40.0, out_), 1.0 - smoothstep(660.0, 700.0, length(p - vec2(5337.0, -1427.0))));
}
#endif
