shader_type spatial;
// A diffuse reflection on the outer casement, drawn with the same transforms as
// the panes. Keep it on the front of the wall and fade out at grazing angles.
render_mode unshaded, cull_back, blend_add, shadows_disabled, depth_draw_never;
global uniform vec4 interior_light;

varying float amount;

void vertex() {
    vec3 toward_eye = CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz;
    float d = length(toward_eye);
    float face = dot(normalize(MODEL_MATRIX[2].xyz), toward_eye / max(d, 0.05));
    float luma = dot(interior_light.rgb, vec3(0.2126, 0.7152, 0.0722));
    float lit = step(1.0, INSTANCE_CUSTOM.w) * (1.0 - smoothstep(0.12, 0.35, luma));
    amount = lit * smoothstep(0.43, 0.79, face) * smoothstep(4.0, 10.0, d) * (1.0 - smoothstep(39.0, 60.0, d));
    if (amount < 0.001) {
        VERTEX = vec3(0.0);
    } else {
        VERTEX.xy *= vec2(1.94, 1.73);
        VERTEX.z += 0.215 / max(0.001, length(MODEL_MATRIX[2].xyz));
    }
}

void fragment() {
    vec2 p = UV * 2.0 - 1.0;
    float soft = max(0.0, 1.0 - dot(p, p));
    ALBEDO = vec3(0.140, 0.035, 0.011) * (soft * soft * amount);
}
