// Linear illuminance for one pane. Godot's QuadMesh uses zero at the head of the sash.
// Keep the lower pane rosy, the upper part cream and the edge inside the rebate darker.
// Both distances use this shape so the colour holds together as the real room unloads.
vec3 lamplit_glass(vec2 uv) {
    vec2 p = abs(uv * 2.0 - 1.0);
    float edge = max(p.x, p.y);
    float core = 1.0 - smoothstep(0.55, 1.09, edge);
    float high = 1.0 - smoothstep(0.07, 0.96, uv.y + p.x * p.x * 0.14);
    vec3 warm = mix(vec3(3.26, 0.395, 0.078), vec3(5.1, 2.26, 0.41), high);
    return warm * mix(0.72, 1.0, core);
}

// Derive the shade and slow, correlated flame motion once per vertex.
// Keep the same pane ID and phase on either side of the streaming boundary.
float lamp_shade(float seed, float pane, float clock) {
    float p = fract((pane * 3.17 + seed * 57.0) * 0.1031);
    p *= p + 33.33;
    float shade = 0.86 + 0.14 * fract(p * (p + p));
    float flame = sin(clock * (1.7 + seed * 1.9) + seed * 40.0) * sin(clock * 0.61 + seed * 17.0);
    return shade * (1.0 + 0.045 * flame);
}
