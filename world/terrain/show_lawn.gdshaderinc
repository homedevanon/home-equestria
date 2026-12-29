// Lawn colours of Show Style, for the ground (show_ground.gdshaderinc) and the far land (far_landscape.gdshader). The blades of
// ground_grass.gdshader read the drawn ground, so they follow by themselves. Realism Style never reads this file.
#ifndef SHOW_LAWN_COLOURS
#define SHOW_LAWN_COLOURS
const float SHOW_LAWN = .6;                              // 1 = the painted green of v0.5.1.2, 0 = the lawn of Realism Style as the screen shows it
const vec3 SL_PAINT = vec3(.195, .500, .090);            // painted lawn and meadow
const vec3 SL_PAINT_LIGHT = vec3(.400, .650, .115);
const vec3 SL_REAL = vec3(.359, .517, .107);             // paint that looks in the show light as Realism Style's lawn looks in its own (noon, summer)
const vec3 SL_REAL_LIGHT = vec3(.430, .511, .147);
const vec3 SG_LAWN = SL_REAL + (SL_PAINT - SL_REAL) * SHOW_LAWN;
const vec3 SG_LAWN_LIGHT = SL_REAL_LIGHT + (SL_PAINT_LIGHT - SL_REAL_LIGHT) * SHOW_LAWN;
#endif
