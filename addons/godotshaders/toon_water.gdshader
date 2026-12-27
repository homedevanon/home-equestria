// "Toon Style 3D Water Shader - No textures needed" by Megalithium, CC0.
// https://godotshaders.com/shader/toon-style-3d-water-shader-no-textures-needed/
// Based on NekotoArts' Wind Waker water. Vendored for Home: Equestria, which adds (W2-SEAS-G,
// 2026-11-08) still-water ice and river ice rims from the season_ice global x climate A, and rain
// ripple rings while `rain_amount` > 0. Both are written by res://world/seasons/ice_slabs.gd; with
// their defaults (ice_kind 0, rain_amount 0) the water draws exactly as before. A flow map
// (`flow_enabled`, 2026-11-15) moves the Horseville canals downstream; off by default.
shader_type spatial;

#include "res://world/seasons/season.gdshaderinc"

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
// How much of the foam shows (1: as the original). The Horseville canals use a faint, wide, soft fade along the
// shore instead of a hard white rim (world_water.gd, 2026-11-24 play test).
uniform float foam_strength = 1.0;
// What the water does to the ground seen through it: the colour it takes on at `shallow_tint_depth` metres and
// deeper (white: nothing, as the original). The canals tint their stream bed teal and darker, as water does.
uniform vec3 shallow_tint : source_color = vec3(1.0);
uniform float shallow_tint_depth = 0.5;
// How much of the toon pattern's white cells show (1: as the original).
uniform float pattern_foam = 1.0;
// Metres of depth over which the water's own colour fades in from its edge (0: none, as the original).
uniform float edge_fade = 0.0;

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

// River flow (2026-11-15, world/water/world_water.gd from world/water/horseville_flow.json, baked by
// tools/town_planner/build/bake_flow.py). flow_map RG = direction * 0.5 + 0.5 in world x, z, B = speed
// 0..1, over the world rectangle flow_rect (corner x, z, size x, z). The toon pattern drifts along the
// current by the usual two-phase flow-map technique, and soft foam flecks, stretched along the current,
// ride on it in world metres (the pattern itself is far too large to show a 3 m brook moving). With
// flow_enabled 0 (every other water) or speed 0 (lakes, still pools) nothing here runs.
uniform float flow_enabled = 0.0;
uniform sampler2D flow_map : filter_linear, repeat_disable;
uniform vec4 flow_rect = vec4(0.0, 0.0, 1.0, 1.0);
// metres per second at speed 1
uniform float flow_speed = 0.65;
// seconds one phase of the two-phase drift lasts
uniform float flow_cycle = 4.0;
// the pattern's UV (UV * tile) per world metre, to move it at flow_speed
uniform float flow_uv_per_m = 0.0225;
// how strongly the flecks show (0 none)
uniform float flow_fleck = 0.2;
// flecks fade out by this view distance (metres): they turn to shimmer farther off
uniform float flow_fleck_distance = 60.0;


// Math constants
const float TWOPI = 6.283185307;
const float SIXPI = 18.84955592;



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
    water_ice = water_ice_amount(world_position.xz);
    float calm = 0.0;
    if (ice_kind == 1) calm = ice_solid > 0.5 ? 1.0 : 0.7 * smoothstep(0.1, 0.6, water_ice);
    if (calm < 0.999) {
        float wave = calculate_wave_height(world_position.xz, TIME + time_offset);
        VERTEX.y += wave * (1.0 - calm);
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

// Circle function for water effects 
float circ(vec2 pos, vec2 c, float s) {
    c = abs(pos - c);
    c = min(c, 1.0 - c);
    return smoothstep(0.0, 0.002, sqrt(s) - sqrt(dot(c, c))) * -1.0;
}

// Water layer function
// use the circles to draw the toon water design
float waterlayer(vec2 uv) {
     uv = mod(uv, 1.0); // Clamp to [0..1]

    float ret = 1.0;

    ret += circ(uv, vec2(0.37378, 0.277169), 0.0268181);
    ret += circ(uv, vec2(0.0317477, 0.540372), 0.0193742);
    ret += circ(uv, vec2(0.430044, 0.882218), 0.0232337);
    ret += circ(uv, vec2(0.641033, 0.695106), 0.0117864);
    ret += circ(uv, vec2(0.0146398, 0.0791346), 0.0299458);
    ret += circ(uv, vec2(0.43871, 0.394445), 0.0289087);
    ret += circ(uv, vec2(0.909446, 0.878141), 0.028466);
    ret += circ(uv, vec2(0.310149, 0.686637), 0.0128496);
    ret += circ(uv, vec2(0.928617, 0.195986), 0.0152041);
    ret += circ(uv, vec2(0.0438506, 0.868153), 0.0268601);
    ret += circ(uv, vec2(0.308619, 0.194937), 0.00806102);
    ret += circ(uv, vec2(0.349922, 0.449714), 0.00928667);
    ret += circ(uv, vec2(0.0449556, 0.953415), 0.023126);
    ret += circ(uv, vec2(0.117761, 0.503309), 0.0151272);
    ret += circ(uv, vec2(0.563517, 0.244991), 0.0292322);
    ret += circ(uv, vec2(0.566936, 0.954457), 0.00981141);
    ret += circ(uv, vec2(0.0489944, 0.200931), 0.0178746);
    ret += circ(uv, vec2(0.569297, 0.624893), 0.0132408);
    ret += circ(uv, vec2(0.298347, 0.710972), 0.0114426);
    ret += circ(uv, vec2(0.878141, 0.771279), 0.00322719);
    ret += circ(uv, vec2(0.150995, 0.376221), 0.00216157);
    ret += circ(uv, vec2(0.119673, 0.541984), 0.0124621);
    ret += circ(uv, vec2(0.629598, 0.295629), 0.0198736);
    ret += circ(uv, vec2(0.334357, 0.266278), 0.0187145);
    ret += circ(uv, vec2(0.918044, 0.968163), 0.0182928);
    ret += circ(uv, vec2(0.965445, 0.505026), 0.006348);
    ret += circ(uv, vec2(0.514847, 0.865444), 0.00623523);
    ret += circ(uv, vec2(0.710575, 0.0415131), 0.00322689);
    ret += circ(uv, vec2(0.71403, 0.576945), 0.0215641);
    ret += circ(uv, vec2(0.748873, 0.413325), 0.0110795);
    ret += circ(uv, vec2(0.0623365, 0.896713), 0.0236203);
    ret += circ(uv, vec2(0.980482, 0.473849), 0.00573439);
    ret += circ(uv, vec2(0.647463, 0.654349), 0.0188713);
    ret += circ(uv, vec2(0.651406, 0.981297), 0.00710875);
    ret += circ(uv, vec2(0.428928, 0.382426), 0.0298806);
    ret += circ(uv, vec2(0.811545, 0.62568), 0.00265539);
    ret += circ(uv, vec2(0.400787, 0.74162), 0.00486609);
    ret += circ(uv, vec2(0.331283, 0.418536), 0.00598028);
    ret += circ(uv, vec2(0.894762, 0.0657997), 0.00760375);
    ret += circ(uv, vec2(0.525104, 0.572233), 0.0141796);
    ret += circ(uv, vec2(0.431526, 0.911372), 0.0213234);
    ret += circ(uv, vec2(0.658212, 0.910553), 0.000741023);
    ret += circ(uv, vec2(0.514523, 0.243263), 0.0270685);
    ret += circ(uv, vec2(0.0249494, 0.252872), 0.00876653);
    ret += circ(uv, vec2(0.502214, 0.47269), 0.0234534);
    ret += circ(uv, vec2(0.693271, 0.431469), 0.0246533);
    ret += circ(uv, vec2(0.415, 0.884418), 0.0271696);
    ret += circ(uv, vec2(0.149073, 0.41204), 0.00497198);
    ret += circ(uv, vec2(0.533816, 0.897634), 0.00650833);
    ret += circ(uv, vec2(0.0409132, 0.83406), 0.0191398);
    ret += circ(uv, vec2(0.638585, 0.646019), 0.0206129);
    ret += circ(uv, vec2(0.660342, 0.966541), 0.0053511);
    ret += circ(uv, vec2(0.513783, 0.142233), 0.00471653);
    ret += circ(uv, vec2(0.124305, 0.644263), 0.00116724);
    ret += circ(uv, vec2(0.99871, 0.583864), 0.0107329);
    ret += circ(uv, vec2(0.894879, 0.233289), 0.00667092);
    ret += circ(uv, vec2(0.246286, 0.682766), 0.00411623);
    ret += circ(uv, vec2(0.0761895, 0.16327), 0.0145935);
    ret += circ(uv, vec2(0.949386, 0.802936), 0.0100873);
    ret += circ(uv, vec2(0.480122, 0.196554), 0.0110185);
    ret += circ(uv, vec2(0.896854, 0.803707), 0.013969);
    ret += circ(uv, vec2(0.292865, 0.762973), 0.00566413);
    ret += circ(uv, vec2(0.0995585, 0.117457), 0.00869407);
    ret += circ(uv, vec2(0.377713, 0.00335442), 0.0063147);
    ret += circ(uv, vec2(0.506365, 0.531118), 0.0144016);
    ret += circ(uv, vec2(0.408806, 0.894771), 0.0243923);
    ret += circ(uv, vec2(0.143579, 0.85138), 0.00418529);
    ret += circ(uv, vec2(0.0902811, 0.181775), 0.0108896);
    ret += circ(uv, vec2(0.780695, 0.394644), 0.00475475);
    ret += circ(uv, vec2(0.298036, 0.625531), 0.00325285);
    ret += circ(uv, vec2(0.218423, 0.714537), 0.00157212);
    ret += circ(uv, vec2(0.658836, 0.159556), 0.00225897);
    ret += circ(uv, vec2(0.987324, 0.146545), 0.0288391);
    ret += circ(uv, vec2(0.222646, 0.251694), 0.00092276);
    ret += circ(uv, vec2(0.159826, 0.528063), 0.00605293);

	return max(ret, 0.0);
}


// Water effect function to return vec4
vec4 water(vec2 uv, vec3 cdir, float iTime) {
    uv *= vec2(0.25);

    vec2 a = 0.025 * cdir.xz / cdir.y;
    float h = sin(uv.x + iTime);
    uv += a * h;
    h = sin(0.841471 * uv.x - 0.540302 * uv.y + iTime);
    uv += a * h;

    float d1 = mod(uv.x + uv.y, TWOPI);
    float d2 = mod((uv.x + uv.y + 0.25) * 1.3, SIXPI);
    d1 = iTime * 0.07 + d1;
    d2 = iTime * 0.5 + d2;
    vec2 dist = vec2(
        sin(d1) * 0.15 + sin(d2) * 0.05,
        cos(d1) * 0.15 + cos(d2) * 0.05
    );

    vec4 ret = mix(WATER_COL, WATER2_COL, waterlayer(uv + dist.xy));
    ret = mix(ret, FOAM_COL, waterlayer(vec2(1.0) - uv - dist.yx) * pattern_foam);
    return ret;
}

// One layer of flecks at world point p: a soft fleck in some ~1.4 m cells, each an ellipse stretched
// along the current `dir` about its own centre (so a bending current only bends the fleck).
float fleck_layer(vec2 p, vec2 dir, float seed) {
    vec2 side = vec2(-dir.y, dir.x);
    vec2 g = p / 1.4;
    vec2 id = floor(g);
    float best = 0.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 cell = id + vec2(float(i), float(j));
            float h = noise(cell + seed);
            if (h > 0.42) continue;
            vec2 centre = (cell + 0.2 + 0.6 * vec2(noise(cell + seed + 5.3), noise(cell + seed + 11.7))) * 1.4;
            vec2 d = p - centre;
            float len = 0.45 + 0.5 * noise(cell + seed + 2.1);
            float wide = 0.05 + 0.05 * noise(cell + seed + 8.9);
            float e = length(vec2(dot(d, dir) / len, dot(d, side) / wide));
            best = max(best, smoothstep(1.0, 0.45, e) * (0.55 + 0.45 * h / 0.42));
        }
    }
    return best;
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
    vec4 water_world_pos = INV_VIEW_MATRIX * vec4(VERTEX, 1.0);
    vec4 water_view_pos = VIEW_MATRIX * water_world_pos;
    float linear_water_depth = -water_view_pos.z;
    
    // Calculate depth difference
    float depth_diff = linear_scene_depth - linear_water_depth;
    
    // Ice cover here (0 open water .. 1 ice); never computed for the sea.
    float iced = 0.0;
    if (ice_kind == 1) iced = still_ice_cover(water_ice, depth_diff, water_world.xz);
    else if (ice_kind == 2) iced = river_ice_rim(water_ice, UV.x, water_world.xz);
    
    vec4 final_color = vec4(0.0);
    if (iced < 0.999) {
        // The current here (0 almost everywhere: only the Horseville canals carry a flow map).
        vec2 flow_dir = vec2(0.0);
        float flow = 0.0;
        if (flow_enabled > 0.5) {
            vec2 fuv = (water_world.xz - flow_rect.xy) / flow_rect.zw;
            if (all(greaterThanEqual(fuv, vec2(0.0))) && all(lessThanEqual(fuv, vec2(1.0)))) {
                vec4 f = textureLod(flow_map, fuv, 0.0);
                flow_dir = f.rg * 2.0 - 1.0;
                float n = length(flow_dir);
                flow = n > 0.05 ? f.b * (1.0 - smoothstep(0.1, 0.6, water_ice)) : 0.0;
                flow_dir = n > 0.05 ? flow_dir / n : vec2(0.0);
            }
        }
        // Calculate basic water effect (skipped under whole ice: the costly part)
        vec4 water_color;
        float fleck = 0.0;
        if (flow > 0.002) {
            // Two phases half a cycle apart, each sliding downstream and jumping back while unseen.
            vec2 vel = flow_dir * flow * flow_speed;
            float cycle = TIME / flow_cycle;
            float p0 = fract(cycle);
            float p1 = fract(cycle + 0.5);
            float blend = abs(2.0 * p0 - 1.0);   // 0: all phase 0, 1: all phase 1 (phase 0 is jumping back)
            vec2 shift0 = vel * p0 * flow_cycle;
            vec2 shift1 = vel * p1 * flow_cycle;
            vec4 w0 = water(UV * tile - shift0 * flow_uv_per_m, vec3(0, 1, 0), TIME * distortion_speed);
            vec4 w1 = water(UV * tile - shift1 * flow_uv_per_m, vec3(0, 1, 0), TIME * distortion_speed);
            water_color = mix(w0, w1, blend);
            // Flecks: a fresh scatter each cycle (the seed changes while the phase is unseen).
            float near = 1.0 - smoothstep(flow_fleck_distance * 0.5, flow_fleck_distance, linear_water_depth);
            if (flow_fleck > 0.0 && near > 0.0) {
                vec2 xz = mod(water_world.xz, 512.0);
                float s0 = mod(floor(cycle) * 7.31, 97.0);
                float s1 = mod(floor(cycle + 0.5) * 7.31 + 41.0, 97.0);
                float f0 = fleck_layer(xz - shift0, flow_dir, s0) * sin(3.14159265 * p0);
                float f1 = fleck_layer(xz - shift1, flow_dir, s1) * sin(3.14159265 * p1);
                fleck = max(f0, f1) * flow_fleck * near * smoothstep(0.0, 0.35, flow);
            }
        } else {
            water_color = water(UV * tile, vec3(0, 1, 0), TIME * distortion_speed);
        }

        // Calculate foam
        float foam = calculate_foam(UV, depth_diff, TIME);
        
        // Calculate water opacity based on depth
        float water_opacity = clamp(depth_diff * water_depth_factor, 0.0, 1.0);
        if (edge_fade > 0.0) water_opacity *= smoothstep(0.0, edge_fade, depth_diff);
        
        // The sea uses white transmission. For the canals, approximate the
        // colour filter with a translucent blue-green layer over the actual
        // riverbed. This keeps depth and the edge fade without a screen copy.
        float tint_depth = smoothstep(0.0, max(shallow_tint_depth, 0.001), depth_diff);
        float pass_through = clamp(min(min(shallow_tint.r, shallow_tint.g), shallow_tint.b), 0.0, 1.0);
        vec3 tint = max(shallow_tint - vec3(pass_through), vec3(0.0));
        vec4 shallows = vec4(tint * 0.32, 1.0 - pass_through) * tint_depth;
        final_color = mix(shallows, vec4(water_color.rgb, 1.0), water_opacity * water_transparency * water_color.a);
        
        // Add foam
        final_color = mix(final_color, vec4(FOAM_COL.rgb, 1.0), foam * foam_strength * FOAM_COL.a);
        if (fleck > 0.0) final_color = mix(final_color, vec4(FOAM_COL.rgb, 1.0), fleck * smoothstep(0.0, 0.3, water_opacity));
        // Rain rings on open water near the eye
        if (rain_amount > 0.001) {
            float fade = 1.0 - smoothstep(ripple_distance * 0.5, ripple_distance, linear_water_depth);
            if (fade > 0.0) {
                float rings = rain_ripples(water_world.xz, TIME) * fade * (1.0 - iced) * clamp(rain_amount * 1.5, 0.0, 1.0);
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
}
