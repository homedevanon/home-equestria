shader_type canvas_item;
render_mode unshaded;

// Soft arc in peripheral vision. At either endpoint the frame must be
// completely clear or completely covered, even on ultrawide displays.
uniform float shut : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec2 eye = UV * 2.0 - 1.0;
	float rim = abs(eye.y) + 0.31 * eye.x * eye.x;
	float edge = mix(1.50, -0.15, shut);
	COLOR.a *= smoothstep(edge - 0.14, edge + 0.14, rim);
}
