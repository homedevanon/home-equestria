// "Toon Style 3D Water Shader - No textures needed" by Megalithium, CC0.
// https://godotshaders.com/shader/toon-style-3d-water-shader-no-textures-needed/
// Based on NekotoArts' Wind Waker water. Vendored for Home: Equestria, which adds (W2-SEAS-G,
// 2026-11-08) still-water ice and river ice rims from the season_ice global x climate A, and rain
// ripple rings while `rain_amount` > 0. Both are written by res://world/seasons/ice_slabs.gd; with
// their defaults (ice_kind 0, rain_amount 0) the water draws exactly as before.
// Inland water (rivers, lakes, canals) with the sea's look (Anon 2026-11-30: "unify water
// everywhere ... the ocean one is better"). A copy of the toon water above (vertex waves, ice,
// rain rings, edge foam unchanged) whose open-water colour, normal and light are the FFT ocean's
// (res://world/water/ocean/ocean_surface.gdshader): the same cascades' slopes (bound by
// world_water.gd from the live WorldOcean, calmer), palette, mottle, cel-band sky reflection and
// sun glint. Without the FFT ocean (Very Low, classic sea) has_fft stays false: flat, same colours.
shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx, shadows_disabled;

#include "res://world/seasons/season.gdshaderinc"
#include "res://world/cloudsdale/rainbow.gdshaderinc"

// Zero on ordinary inland water. A shallow bowl, a tap and a shower
// use the same colours and lighting, at centimetre rather than river scale.
uniform int fixture_kind = 0;
// 1 only on the lake under Cloudsdale (world/cloudsdale/rainbow.gd). UV2.x is then the distance to the
// nearest place where a rainbow fall lands. Every other water skips it.
uniform float rainbow = 0.0;
// Show look (v0.5.1, Anon 2026-12-26): rivers, lakes and canals are flat clear cyan paint with soft patches, a pale
// line at the bank and thin white strokes in the current. Basins and taps (fixture_kind > 0) keep their own look.
// Realism Style (show_look 0) has the water of v0.5.0.
#include "res://world/look/look_switch.gdshaderinc"
#define show_water (show_look > 0.5)
const vec3 SHOW_SHALLOW = vec3(0.130, 0.570, 0.640);
const vec3 SHOW_DEEP = vec3(0.045, 0.375, 0.530);
const vec3 SHOW_BANK = vec3(0.330, 0.720, 0.760);
const vec3 SHOW_LINE = vec3(0.860, 0.960, 0.970);
uniform bool has_fft = false;
uniform sampler2D ocean_derivatives[4] : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float cascade_size[4];
uniform int cascade_count = 4;
uniform float inland_amplitude = 0.35;
uniform sampler2D foam_texture : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 deep_color : source_color = vec3(0.055, 0.2, 0.37);  // a shade darker, Anon 2026-11-30 (was 0.07, 0.25, 0.45)
uniform vec3 shallow_color : source_color = vec3(0.12, 0.5, 0.54);  // a shade darker, Anon 2026-11-30 (was 0.16, 0.62, 0.66)
uniform vec3 sky_tint : source_color = vec3(0.62, 0.75, 0.9);
uniform float reflection_strength = 0.55;
uniform float glint_strength = 2.5;
uniform float glint_power = 380.0;
// Water color and foam color
uniform vec4 WATER_COL : source_color = vec4(0.04, 0.38, 0.88, 1.0);
uniform vec4 WATER2_COL : source_color = vec4(0.04, 0.35, 0.78, 1.0);
uniform vec4 FOAM_COL : source_color = vec4(0.8125, 0.9609, 0.9648, 1.0);

// Water animation and appearance
uniform float distortion_speed = 2.0;
uniform vec2 tile = vec2(5.0, 5.0);
uniform float wave_speed = 2;
uniform float wave_amplitude = 0.5;
uniform float wave_frequency = 1.5;
uniform float time_offset = 0.0;
uniform vec2 water_size = vec2(128.0, 128.0);

// Uniforms for transparency and depth effects

// Only depth is needed for the shoreline. Accumulate covered colour and
// coverage together, then let the hardware blend the lit water over the bed.
uniform sampler2D DEPTH_TEXTURE : hint_depth_texture, filter_linear;
uniform float water_transparency = 0.8; // Adjust this to control overall water transparency
uniform float water_depth_factor = 0.1; // Adjust this to control how quickly water becomes opaque with depth

// Foam uniforms for where the mesh intersects the water mesh
uniform float foam_width = 0.5;
uniform float foam_edge_softness = 0.05;
uniform float foam_smoothness = 0.03;
uniform float foam_distortion_speed = 0.5;
uniform float foam_distortion_amount = 0.1;

// Ice (world/seasons/ice_slabs.gd). 0 never freezes (sea, zone water); 1 still water (lake,
// canals): a skim creeps out from the banks, then a whole sheet while a walkable slab lies on it;
// 2 flowing water (rivers): only a rim at each bank freezes, the middle keeps flowing.
uniform int ice_kind = 0;
// 1 while ice_slabs.gd holds a walkable slab on this surface: the sheet is whole and waves stop.
uniform float ice_solid = 0.0;
// Rivers: fraction of the ribbon width (UV.x) frozen at each bank at full ice.
uniform float ice_rim = 0.22;
// 0 a flat ice colour (Quality water_ice_look = flat), 1 milky/clear patches and cracks.
uniform float ice_detail = 1.0;
// Rain falling now (weather params.rain, 0..1). 0 skips all ripple work.
uniform float rain_amount = 0.0;
// Ripple rings fade out by this view distance (metres): they alias to noise farther away.
uniform float ripple_distance = 40.0;


// Only authored streams bind a direction and speed map. Their surface shares
// the ocean simulation. Flow advects its fine whitecaps without another FFT.
uniform float foam_strength = 0.5;
uniform float edge_fade = 0.15;
uniform float basin_depth_scale = 1.0;
// 0 still, 1 town flow map, 2 local current in UV (metres per second).
uniform float flow_enabled = 0.0;
varying vec2 mesh_current;
uniform sampler2D flow_map : filter_linear, repeat_disable;
uniform vec4 flow_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform float flow_speed = 0.65;
uniform float flow_uv_per_m = 0.0225;
 // Noise function for foam distortion
float noise(vec2 uv) {
    return fract(sin(dot(uv, vec2(12.9898, 78.233))) * 43758.5453);
}

//  noise function for smoother distortion
float smooth_noise(vec2 uv) {
    vec2 id = floor(uv);
    vec2 f = fract(uv);
    
    float a = noise(id);
    float b = noise(id + vec2(1.0, 0.0));
    float c = noise(id + vec2(0.0, 1.0));
    float d = noise(id + vec2(1.0, 1.0));
    
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(a, b, u.x) + (c - a) * u.y * (1.0 - u.x) + (d - b) * u.x * u.y;
}
// Function to calculate foam
float calculate_foam(vec2 uv, float depth_diff, float time) {
    // Add distortion to UV based on time and noise
    vec2 distorted_uv = uv + vec2(
        smooth_noise(uv * 5.0 + time * foam_distortion_speed) * foam_distortion_amount,
        smooth_noise(uv * 5.0 + 100.0 + time * foam_distortion_speed) * foam_distortion_amount
    );
    
    // Calculate foam based on depth difference and distorted UV
    float foam_shape = smoothstep(0.0, foam_width, abs(depth_diff));
    foam_shape = smoothstep(foam_edge_softness, 0.0, foam_shape);
    foam_shape *= smooth_noise(distorted_uv * 10.0);
    
    return foam_shape;
}

  




// Wave height calculation (unchanged)
float calculate_wave_height(vec2 position, float time) {
    float wave_x = sin(position.x * wave_frequency + time * wave_speed);
    float wave_y = cos(position.y * wave_frequency + time * wave_speed);
    return (wave_x + wave_y) * 0.5 * wave_amplitude;
}

varying vec3 water_world;
varying float water_ice;

// How frozen the water is here: season ice x the biome's "ice allowed" (climate A).
float water_ice_amount(vec2 xz) {
    if (ice_kind == 0 || season_ice <= 0.001) return 0.0;
    return season_ice * season_climate(xz, 3);
}

// Vertex shader: frozen still water lies flat (no wave work under a whole sheet).
void vertex() {
    vec4 world_position = MODEL_MATRIX * vec4(VERTEX, 1.0);
    water_world = world_position.xyz;
    mesh_current = flow_enabled > 1.5 ? (MODEL_MATRIX * vec4(UV.x, 0.0, UV.y, 0.0)).xz : vec2(0.0);
    water_ice = water_ice_amount(world_position.xz);
    float calm = 0.0;
    if (ice_kind == 1) calm = ice_solid > 0.5 ? 1.0 : 0.7 * smoothstep(0.1, 0.6, water_ice);
    if (calm < 0.999) {
        float wave = calculate_wave_height(world_position.xz, TIME + time_offset);
        VERTEX.y += wave * (1.0 - calm);
    }
    // Seen from high up the far ground is coarser and cut the narrow streams into pieces: there the water lies a little higher.
    if (show_water && fixture_kind == 0 && ice_kind != 0) {
        vec3 eye = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
        VERTEX.y += 0.5 * smoothstep(45.0, 90.0, distance(eye, world_position.xyz)) * smoothstep(12.0, 35.0, eye.y - world_position.y);
    }
}

// World xz folded to keep the hash arguments small (one straight seam every 1024 m reads as a crack).
vec2 ice_xz(vec2 xz) {
    return mod(xz, 1024.0);
}

// Still water: 1 under a whole sheet; before that a skim reaching out from the shallow banks
// (depth_diff ~ metres of water along the view ray) that never closes over the middle.
float still_ice_cover(float ice, float depth_diff, vec2 xz) {
    if (ice_solid > 0.5) return 1.0;
    if (ice <= 0.001) return 0.0;
    float reach = smoothstep(0.08, 0.6, ice) * 0.8;
    float shore = clamp(depth_diff * 0.25, 0.0, 1.0) + (smooth_noise(xz * 0.15) - 0.5) * 0.3;
    return 1.0 - smoothstep(reach - 0.06, reach + 0.02, shore);
}

// Rivers: a frozen rim at each bank (UV.x runs 0..1 across the ribbon).
float river_ice_rim(float ice, float across, vec2 xz) {
    if (ice <= 0.001) return 0.0;
    float rim = ice_rim * smoothstep(0.1, 0.8, ice);
    float edge = min(across, 1.0 - across) + (smooth_noise(xz * 0.3) - 0.5) * 0.05;
    return 1.0 - smoothstep(rim - 0.015, rim + 0.015, edge);
}

// White-blue ice: milky and clear patches, two scales of thin white cracks (iso-lines of the
// same value noise the foam uses).
vec3 ice_colour(vec2 xz) {
    vec3 milky = vec3(0.78, 0.88, 0.95);
    if (ice_detail < 0.5) return milky;
    vec2 p = ice_xz(xz);
    float patches = smooth_noise(p * 0.08) * 0.6 + smooth_noise(p * 0.31) * 0.4;
    vec3 c = mix(vec3(0.52, 0.70, 0.84), milky, smoothstep(0.3, 0.7, patches));
    float c1 = abs(smooth_noise(p * 0.22) - 0.5);
    float c2 = abs(smooth_noise(p * 0.9 + 37.0) - 0.5);
    float crack = (1.0 - smoothstep(0.0, 0.025, c1)) * 0.8 + (1.0 - smoothstep(0.0, 0.035, c2)) * 0.45;
    return mix(c, vec3(0.96, 0.98, 1.0), clamp(crack, 0.0, 1.0));
}

// One layer of rain rings: a drop per ~0.6 m cell (fewer in light rain), each ring growing and
// fading on its own clock, kept inside its cell.
float ripple_layer(vec2 p, float seed, float t) {
    vec2 id = floor(p);
    float h = noise(id + seed);
    if (h > rain_amount * 0.8 + 0.1) return 0.0;
    vec2 centre = vec2(0.35) + 0.3 * vec2(noise(id + seed + 3.7), noise(id + seed + 9.1));
    float age = fract(t * (0.9 + h * 0.6) + h * 7.0);
    float d = length(fract(p) - centre);
    return (1.0 - smoothstep(0.0, 0.05, abs(d - age * 0.32))) * (1.0 - age);
}

float rain_ripples(vec2 xz, float t) {
    vec2 p = ice_xz(xz) * 1.6;
    return clamp(ripple_layer(p, 0.0, t) + ripple_layer(p + vec2(0.5, 0.31), 13.1, t * 1.13), 0.0, 1.0);
}

// Shift two copies of the ocean foam by half a cycle so the reset is
// hidden, even where the stream curves. No distant or ice-covered samples.
float moving_foam(vec2 xz, float depth, float t, float ice) {
    float near_eye = 1.0 - smoothstep(30.0, 60.0, depth);
    if (flow_enabled < 0.5 || near_eye == 0.0 || ice > 0.6) { return 0.0; }
    vec2 dir = mesh_current;
    float strength = length(dir);
    if (flow_enabled < 1.5) {
        vec2 uv = (xz - flow_rect.xy) / flow_rect.zw;
        vec3 flow = textureLod(flow_map, uv, 0.0).rgb;
        dir = flow.rg * 2.0 - 1.0;
        strength = flow.b;
    }
    float speed = length(dir);
    if (speed <= 0.05 || strength <= 0.002) { return 0.0; }
    vec2 travel = (dir / speed) * (flow_speed * 4.0 * strength);
    float p = fract(t * 0.25);
    float q = fract(p + 0.5);
    vec2 loc = mod(xz, 512.0);
    float a = textureLod(foam_texture, (loc - travel * p) / 9.0, 0.0).b;
    float b = textureLod(foam_texture, (loc - travel * q) / 9.0 + vec2(0.37), 0.0).b;
    if (show_water) {
        // Drawn strokes: a crisp thin line round the crests of the same drifting foam.
        float crest = mix(a, b, abs(2.0 * p - 1.0));
        float stroke = smoothstep(0.585, 0.605, crest) - smoothstep(0.640, 0.665, crest);
        return stroke * near_eye * smoothstep(0.0, 0.25, strength) * (1.0 - smoothstep(0.1, 0.6, ice)) * 0.62;
    }
    float lace = smoothstep(0.53, 0.76, mix(a, b, abs(2.0 * p - 1.0)));
    return lace * near_eye * strength * (1.0 - smoothstep(0.1, 0.6, ice)) * 0.22;
}

void fragment() {
    // Get the depth of the pixel in the scene
    float scene_depth = texture(DEPTH_TEXTURE, SCREEN_UV).r;
    
    // Convert scene depth to view space
    vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, scene_depth);
    vec4 view_coords = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
    view_coords.xyz /= view_coords.w;
    float linear_scene_depth = -view_coords.z;
    
    // Calculate the depth of the water surface in view space
    float linear_water_depth = -VERTEX.z;
    
    // Calculate depth difference
    float depth_diff = linear_scene_depth - linear_water_depth;
    
    // Ice cover here (0 open water .. 1 ice); never computed for the sea.
    float iced = 0.0;
    if (ice_kind == 1) iced = still_ice_cover(water_ice, depth_diff, water_world.xz);
    else if (ice_kind == 2) iced = river_ice_rim(water_ice, UV.x, water_world.xz);
    
    bool painted = show_water && fixture_kind == 0;
    // Painted water reads the true height of water over the bed, so the drawn bank looks alike from every angle.
    // The slow wobble rounds off the corners of the ground's triangles.
    float bank = 0.0;
    if (painted) {
        float drop = depth_diff * max(CAMERA_POSITION_WORLD.y - water_world.y, 0.0) / max(linear_water_depth, 0.1);
        bank = drop + (texture(foam_texture, water_world.xz / 7.0 + vec2(TIME * 0.004, 0.0)).b - 0.5) * 0.12 * smoothstep(0.0, 0.06, drop);
    }
    vec4 final_color = vec4(0.0);
    if (iced < 0.999) {
        // Calculate basic water effect (skipped under whole ice: the costly part)
        // The sea's colour and surface (ocean_surface.gdshader fragment, inland scale).
        vec2 lag = water_world.xz;
        vec3 wn = vec3(0.0, 1.0, 0.0);
        if (has_fft && !painted) {
            vec4 dd = vec4(0.0);
            for (int c = 0; c < cascade_count; c++) dd += texture(ocean_derivatives[c], lag / cascade_size[c]);
            dd *= inland_amplitude * (1.0 - iced);
            vec2 sl = vec2(dd.x / max(dd.z + 1.0, 0.2), dd.y / max(dd.w + 1.0, 0.2));
            wn = normalize(vec3(-sl.x, 1.0, -sl.y));
        }
        if (fixture_kind == 1) {
            // A bather sees small, crossing ripples even in the calm preset.
            vec2 wave = lag * 16.0;
            vec2 ring = sin(wave + vec2(1.28,-1.71) * TIME);
            ring += sin(wave.yx * 1.59 + vec2(-1.03,1.17) * TIME) * .47;
            wn = normalize(wn + vec3(ring.x,.0,ring.y) * .044);
        }
        vec3 ocol = mix(shallow_color, deep_color, smoothstep(1.0, 14.0, depth_diff) * 0.6);
        float mottle = texture(foam_texture, lag / 450.0 + vec2(TIME * 0.0007, 0.0)).b;
        if (fixture_kind == 1) {
            // Short caustic strokes follow the same slope field as the reflections.
            // Use moving world-space detail at bath scale even without FFT.
            float wavelet = dot(wn.xz, vec2(8.0,10.4));
            float shimmer = smoothstep(.59,.92,wavelet) - smoothstep(.92,1.13,wavelet);
            ocol = mix(ocol, sky_tint, .22 * shimmer);
        }
        if (painted) {
            ocol = mix(SHOW_SHALLOW, SHOW_DEEP, smoothstep(0.4, 5.0, depth_diff) * 0.85);
            // Two sizes of soft-edged patches that breathe slowly, as brushed on.
            float patch_a = texture(foam_texture, lag / 61.0 + vec2(TIME * 0.0021, TIME * 0.0013)).b;
            ocol *= mix(0.90, 1.0, smoothstep(0.40, 0.47, mottle)) * mix(1.0, 1.10, smoothstep(0.54, 0.60, patch_a));
            ocol = mix(SHOW_BANK, ocol, smoothstep(0.24, 0.34, bank));
        }
        else ocol *= mix(0.92, 1.07, mottle);
        float landing = 0.0;
        if (rainbow > 0.0) {
            vec4 pool = rb_pool(lag, UV2.x, TIME);
            ocol = mix(ocol, pool.rgb * mix(0.86, 1.10, mottle), rainbow * (0.70 + 0.2 * smoothstep(0.0, 4.0, depth_diff)));
            landing = pool.a;
        }
        vec3 nv = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
        // A jet is a column with a curved side, not a horizontal pool.
        if (fixture_kind >= 2) {
            nv = normalize(NORMAL);
            float bead = sin(water_world.y * 89.0 + TIME * 18.0 + dot(lag,vec2(11.5,17.3)));
            ocol = mix(shallow_color, sky_tint, .34 + .19 * bead);
        }
        float fres = pow(1.0 - clamp(dot(nv, VIEW), 0.0, 1.0), 3.0);
        float bands = smoothstep(0.16, 0.2, fres) * 0.45 + smoothstep(0.42, 0.46, fres) * 0.55;
        ocol = mix(ocol, sky_tint, bands * reflection_strength * (painted ? 0.18 : 1.0));
        NORMAL = nv;
        vec4 water_color = vec4(ocol, 1.0);
        
        // Calculate foam
        float final_line = 0.0;
        vec2 foam_uv = flow_enabled > 1.5 ? lag * 0.16 : UV;
        float foam = 0.0;
        if (painted) // one thin pale line just inside the bank; gone where it would be thinner than a pixel
            final_line = smoothstep(0.025, 0.045, bank) * (1.0 - smoothstep(0.085, 0.110, bank)) * (1.0 - smoothstep(45.0, 120.0, linear_water_depth)) * (1.0 - smoothstep(0.1, 0.6, water_ice));
        else foam = calculate_foam(foam_uv, depth_diff, TIME) * foam_strength;
        foam += moving_foam(lag, linear_water_depth, TIME, water_ice) * smoothstep(0.0, edge_fade, depth_diff);
        
        // See-through over the bed in the shallows, as the sea (0.35 .. 1 over 2.5 m).
        float water_opacity = mix(0.35, 1.0, smoothstep(0.0, 2.5, depth_diff * basin_depth_scale)) * smoothstep(0.0, edge_fade, depth_diff);
        if (painted) water_opacity = mix(0.74, 1.0, smoothstep(0.0, 0.7, bank)) * smoothstep(0.0, 0.03, bank);
        if (fixture_kind >= 2) {
            float film = fixture_kind == 3 ? .57 : .69;
            water_opacity = (film + .20 * bands) * smoothstep(0.0, edge_fade, depth_diff);
        }
        final_color = water_color * water_opacity;
        
        // Add foam
        // White edges toned down (Anon 2026-11-30: "a bit too prominent"; was the full foam).
        final_color = mix(final_color, vec4(FOAM_COL.rgb, 1.0), min(foam, 1.0) * FOAM_COL.a);
        final_color = mix(final_color, vec4(SHOW_LINE, 1.0), final_line * 0.85);
        final_color = mix(final_color, vec4(0.93, 0.96, 1.0, 1.0), landing);
        
        // Rain rings on open water near the eye
        if (rain_amount > 0.001) {
            float fade = 1.0 - smoothstep(ripple_distance * 0.5, ripple_distance, linear_water_depth);
            if (fade > 0.0) {
                float rings = rain_ripples(water_world.xz, TIME) * fade * (1.0 - iced) * clamp(rain_amount * season_climate(water_world.xz, 2) * 1.5, 0.0, 1.0);
                final_color = mix(final_color, vec4(FOAM_COL.rgb, 1.0), rings * 0.55);
            }
        }
    }
    if (iced > 0.001) {
        final_color = mix(final_color, vec4(ice_colour(water_world.xz) * 0.9, 0.9), iced);
    }
    
    // Set final color and alpha (ice is a little glossy; open water keeps the default roughness)
    ALBEDO = final_color.rgb / max(final_color.a, 0.0001);
    ALPHA = final_color.a;
    ROUGHNESS = mix(1.0, 0.25, iced);
    SPECULAR = 1.0 - iced;
    if (rainbow > 0.0) EMISSION = ALBEDO * rainbow * mix(0.10, 0.12, rb_day());
}

// The sea's light: cel bands + a hard sun glint (ocean_surface.gdshader light()).
void light() {
    if (show_water && fixture_kind == 0) {
        DIFFUSE_LIGHT += smoothstep(-0.05, 0.30, dot(NORMAL, LIGHT)) * ATTENUATION * LIGHT_COLOR / PI;
        // The sun glitters on painted water too, softer than on the realistic one (dev 27 Dec).
        float shine = smoothstep(0.25, 0.60, pow(max(dot(NORMAL, normalize(VIEW + LIGHT)), 0.0), glint_power)) * step(0.0, dot(NORMAL, LIGHT));
        SPECULAR_LIGHT += shine * glint_strength * 0.6 * (SPECULAR_AMOUNT / 0.16) * ATTENUATION * LIGHT_COLOR;
    } else {
    float ndl = dot(NORMAL, LIGHT);
    float band = ndl > 0.35 ? 1.0 : (ndl > 0.0 ? 0.72 : 0.48);
    DIFFUSE_LIGHT += band * ATTENUATION * LIGHT_COLOR / PI;
    vec3 H = normalize(VIEW + LIGHT);
    float spec = pow(max(dot(NORMAL, H), 0.0), glint_power);
    float glint = smoothstep(0.25, 0.45, spec) * step(0.0, ndl);
    SPECULAR_LIGHT += glint * glint_strength * (SPECULAR_AMOUNT / 0.16) * ATTENUATION * LIGHT_COLOR;
    }
}
