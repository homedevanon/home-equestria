// Look 2026-11-10: cloud shadows on the ground read the shared look values.
#include "res://world/look/look.gdshaderinc"
// Seasons: every season_* global and the shared functions (snow cover, wetness, climate) come
// from res://world/seasons/season.gdshaderinc; res://world/seasons/season_state.gd writes them.
// The ground look itself (tint, snow, litter, wet, puddles) is in gaea_fragment.gdshaderinc.
#include "res://world/seasons/season.gdshaderinc"
// Ground-season inputs bound on this material by res://world/seasons/snow_trail.gd (W2-SEAS-B):
// tree-crown shelter near the camera (R 1 = under a crown; rect = x0, z0, width, depth, width 0 =
// none), the quality tier's wet look and puddles, and the falling rain (ripples in puddles).
uniform sampler2D season_shelter_map : filter_linear, repeat_disable;
uniform vec4 season_shelter_rect = vec4(0.0);
uniform bool season_wet_surfaces = true;
uniform bool season_puddles = false;
uniform float season_rain = 0.0;
// The grass colour probe's only layer (ground_grass.gd PROBE_LAYER): the probe keeps snow (blades
// read it) but not litter or wetness (the blades add those themselves, so the probe never lags).
const uint SEASON_PROBE_LAYERS = 524288u;
// Spring: how strongly a flower drift tints the ground beyond the grass (gaea_fragment.gdshaderinc).
// Off (Anon 2026-11-30: the far colour bands "look gross"; flowers only up close). Was 0.28.
const float LOOK_SPRING_GROUND = 0.0;
// Derived from the accepted study shader; see tools/build_gaea_material.py.
uniform vec4 gaea_grass_region = vec4(0.0);
uniform int gaea_grass_slot = 0;
uniform bool gaea_original_grass = false;
float gaea_grass_weight(vec2 point) {
    return gaea_grass_region.w > gaea_grass_region.z ?
        1.0-smoothstep(gaea_grass_region.z,gaea_grass_region.w,length(point-gaea_grass_region.xy)) : 0.0;
}
uniform sampler2D grass_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray surface_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 surface_mean[10];
uniform bool antitiling_enabled = true;



uint mix_bits(uint v) {
    v = (v ^ (v >> 16u)) * 2246822519u;
    v = (v ^ (v >> 13u)) * 3266489917u;
    return v ^ (v >> 16u);
}

vec3 tile_random(vec2 cell) {
    ivec2 i = ivec2(cell);
    uint h = mix_bits(uint(i.x) * 1597334677u ^ uint(i.y) * 3812015801u);
    return vec3(float(h & 65535u),float((h >> 16u) & 65535u),
                float(mix_bits(h+1013904223u) & 65535u))/65535.0;
}

vec3 shifted_sample(int slot, vec2 uv, vec2 dx, vec2 dy, vec2 cell) {
    vec3 seed = tile_random(cell);
    float angle = seed.z * 6.28318530718;
    mat2 rotation = mat2(vec2(cos(angle),sin(angle)),vec2(-sin(angle),cos(angle)));
    // Explicit gradients come from continuous world coordinates, not the random
    // offset. Otherwise mip selection blurs into lines at cell boundaries.
    return textureGrad(surface_tex,vec3(rotation*uv+seed.xy,float(slot)),rotation*dx,rotation*dy).rgb;
}

vec3 untiled(int slot, vec2 uv, vec2 dx, vec2 dy) {
    vec2 grid = vec2(uv.x-uv.y*0.57735026919,uv.y*1.15470053838);
    vec2 cell = floor(grid);
    vec2 f = fract(grid);
    vec2 a; vec2 b; vec2 c; vec3 w;
    if (f.x+f.y < 1.0) {
        a=cell; b=cell+vec2(1,0); c=cell+vec2(0,1);
        w=vec3(1.0-f.x-f.y,f.x,f.y);
    } else {
        a=cell+vec2(1,1); b=cell+vec2(0,1); c=cell+vec2(1,0);
        w=vec3(f.x+f.y-1.0,1.0-f.x,1.0-f.y);
    }
    w = w*w*w;
    w /= dot(w,vec3(1.0));
    vec3 color = shifted_sample(slot,uv,dx,dy,a)*w.x
                +shifted_sample(slot,uv,dx,dy,b)*w.y
                +shifted_sample(slot,uv,dx,dy,c)*w.z;
    // Approximate variance preservation: prevent washed-out blend centres.
    // This is not the full histogram-transform method of Deliot/Heitz.
    vec3 average=surface_mean[slot];
    return clamp(average+(color-average)*inversesqrt(dot(w,w)),vec3(0),vec3(1));
}

// Terrain3D's own textures without a repeat grid (Anon 2026-11-30: "a very noticeable
// checkerboard pattern of squares where the grass texture repeats"). Cellwise detiling stays off
// for grass (it seams at every cell); this blends three randomly shifted, rotated samples on a
// hex grid like untiled() above, so there is neither a grid nor a seam.
vec3 t3d_shifted(int id, vec2 uv, vec2 dx, vec2 dy, vec2 cell) {
    vec3 seed = tile_random(cell);
    float angle = seed.z * 6.28318530718;
    mat2 rotation = mat2(vec2(cos(angle),sin(angle)),vec2(-sin(angle),cos(angle)));
    return textureGrad(_texture_array_albedo,vec3(rotation*uv+seed.xy,float(id)),rotation*dx,rotation*dy).rgb;
}

vec3 t3d_untiled(int id, vec2 uv, vec2 dx, vec2 dy) {
    vec2 grid = vec2(uv.x-uv.y*0.57735026919,uv.y*1.15470053838)*2.0;
    vec2 cell = floor(grid);
    vec2 f = fract(grid);
    vec2 a; vec2 b; vec2 c; vec3 w;
    if (f.x+f.y < 1.0) {
        a=cell; b=cell+vec2(1,0); c=cell+vec2(0,1);
        w=vec3(1.0-f.x-f.y,f.x,f.y);
    } else {
        a=cell+vec2(1,1); b=cell+vec2(0,1); c=cell+vec2(1,0);
        w=vec3(f.x+f.y-1.0,1.0-f.x,1.0-f.y);
    }
    w = w*w*w;
    w /= dot(w,vec3(1.0));
    vec3 s0 = t3d_shifted(id,uv,dx,dy,a); vec3 s1 = t3d_shifted(id,uv,dx,dy,b); vec3 s2 = t3d_shifted(id,uv,dx,dy,c);
    vec3 color = s0*w.x+s1*w.y+s2*w.z;
    // Keep the contrast a plain sample has (the blend centre would wash out).
    vec3 average = (s0+s1+s2)/3.0;
    return clamp(average+(color-average)*inversesqrt(dot(w,w)),vec3(0),vec3(1));
}

float broad_variation(vec2 p) {
    vec2 c=floor(p); vec2 f=fract(p); f=f*f*(3.0-2.0*f);
    return mix(mix(tile_random(c).x,tile_random(c+vec2(1,0)).x,f.x),
               mix(tile_random(c+vec2(0,1)).x,tile_random(c+vec2(1,1)).x,f.x),f.y);
}

// Land cover (Anon 2026-12-06, a painted Equestria map: "see this shit? this is perfect. make some
// fuckin diversity in landscape"). tools/world_gen/land_cover.py writes world/terrain/land_cover.png on
// the Gaea 8 m grid: R desert, G badlands, B forest, A cold north. It is a global shader value
// (project.godot [shader_globals]) so the near ground, the far landscape (far_landscape.gdshader) and
// the grass blades (ground_grass.gdshader) all read the same map. land_cover_amount 0 turns it off.
// Two looks need no map: sunny and deep-green meadow patches, and lavender-grey high rock.
global uniform sampler2D land_cover : filter_linear_mipmap, repeat_disable;
global uniform vec4 land_cover_rect;   // world x0, z0 of the map's edge, width, depth (metres)
global uniform float land_cover_amount;
// The town and the farm the player knows keep their look (the map is 0 there; this fades the
// map-free looks too).
const vec2 LC_KEEP_CENTRE = vec2(330.0, -100.0);
const vec2 LC_KEEP_RADII = vec2(1000.0, 1400.0);
// Mean linear colours of the Terrain3D textures whose pattern the cover borrows (textures_gen/
// desert_dirt.png, sand.png), so pattern / mean averages 1 and the cover sets the colour.
const vec3 LC_MEAN_HARDPAN = vec3(.857, .675, .315);
const vec3 LC_MEAN_SAND = vec3(.86, .568, .142);

vec4 land_cover_at(vec2 xz) {
	vec2 uv = (xz - land_cover_rect.xy) / max(land_cover_rect.zw, vec2(1.0));
	return texture(land_cover, uv) * land_cover_amount;
}

float land_cover_keep(vec2 xz) {
	return smoothstep(LC_KEEP_RADII.x, LC_KEEP_RADII.y, length(xz - LC_KEEP_CENTRE));
}

// The cover over `albedo` (the ground's colour so far, natural ground only). `rockw` 0..1 rock,
// `tint` the Terrain3D colour map x macro variation, dxz/dyz the screen derivatives of world xz
// (taken outside any branch).
vec3 land_cover_albedo(vec3 albedo, vec4 lc, vec3 p, float rockw, vec3 tint, vec2 dxz, vec2 dyz) {
	const vec3 luma = vec3(.2126, .7152, .0722);
	float lum = dot(albedo, luma);
	float ground = 1.0 - rockw;
	float green = smoothstep(.02, .10, albedo.g - max(albedo.r, albedo.b)) * ground;
	float keep = land_cover_keep(p.xz);
	float nb = broad_variation(p.xz / 140.0);
	float nf = broad_variation(p.xz / 37.0 + 5.3);
	vec3 col = albedo;
	// Meadows: broad sunny yellow-green fields between deeper green ones (the painting's patchwork).
	float field = smoothstep(.30, .75, broad_variation(p.xz / 420.0 + 17.0) * .7 + nb * .3);
	col *= mix(vec3(1.0), mix(vec3(.86, .97, .84), vec3(1.14, 1.08, .74), field), green * .8 * keep);
	// Forest: a darker, cooler floor green.
	col *= mix(vec3(1.0), vec3(.46, .60, .48), lc.b * green);
	// Cold north: paler, cooler, less saturated grass.
	vec3 cool = mix(vec3(dot(col, luma)), col, .55) * vec3(.90, 1.0, 1.08) * 1.12;
	col = mix(col, cool, lc.a * green);
	// High rock: a faint cool grey. The first tint (1.02, .93, 1.10) went bright blue under the night
	// light (dev 2026-12-06 at Foal Mountain: "this is not right").
	float high = smoothstep(150.0, 650.0, p.y);
	col *= mix(vec3(1.0), vec3(1.0, .98, 1.02), rockw * high * keep * (1.0 - max(lc.r, lc.g)));
	float dry = lc.r + lc.g;
	if (dry > .004) {
		// Hardpan pattern for both dry covers; rock keeps its own pattern (its luminance).
		float s9 = _texture_uv_scale_array[9];
		vec3 hard = t3d_untiled(9, p.xz * s9, dxz * s9, dyz * s9) / LC_MEAN_HARDPAN;
		float rock_detail = clamp(lum / .30, .35, 1.8);
		if (lc.r > .004) {
			// Desert: hardpan with dune sand drifts; warm sandstone on rock.
			float s8 = _texture_uv_scale_array[8];
			vec3 sand = t3d_untiled(8, p.xz * s8, dxz * s8, dyz * s8) / LC_MEAN_SAND;
			float dune = smoothstep(.40, .70, nb * .7 + nf * .3);
			vec3 dg = mix(hard * vec3(.62, .43, .19), sand * vec3(.74, .50, .21), dune) * tint;
			vec3 dr = vec3(.58, .43, .27) * rock_detail;
			col = mix(col, mix(dg, dr, rockw), lc.r);
		}
		if (lc.g > .004) {
			// Badlands: red earth; steep rock in soft red-brown layers, as mesa strata. The first bands
			// (red against cream every 20 m) read as candy stripes (dev 2026-12-06), so the layers are
			// close in colour, uneven in height, and only on steep rock.
			vec3 earth = hard * mix(vec3(.40, .16, .08), vec3(.52, .27, .13), nf) * tint;
			float strata = sin(p.y * .21 + sin(p.y * .053) * 2.0 + nb * 2.5) * .5 + .5;
			vec3 band = mix(vec3(.50, .24, .12), vec3(.58, .34, .19), smoothstep(.3, .9, strata) * (.6 + .4 * nf));
			float face = smoothstep(.55, .85, rockw);
			col = mix(col, mix(earth, mix(earth, band * rock_detail, face), rockw), lc.g);
		}
	}
	return col;
}

// Auto material (dev 2026-12-05: textures "meant to be algorithmically applied ... like in ue ...
// like a mountain"), the way UE landscape auto materials work: the layer comes from slope and
// height (grass on flats, scree on mid slopes, rock on steep faces, snow above a line), every edge
// is broken by noise, rock is projected from the side (triplanar), each layer blends a near and a
// far scale by distance so no repeat shows, and broad macro variation sits over it all. Off until
// the texture lab (world/debug/texture_lab.gd) turns it on. Layers: 0 grass, 1 scree, 2 rock, 3 snow, 4 dirt.
// Dirt (dev 2026-12-06: "there's no dirt anymore, just either rock, grass or snow ... add dirt in the
// interim to break up the colors"): bare earth where grass turns to scree or rock, below the snow line,
// and in scattered patches on the grass; never on rock faces, and snow still covers it.
uniform bool auto_enabled = false;
uniform sampler2DArray auto_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 auto_tile_m = vec4(6.0, 5.0, 14.0, 8.0);   // near tile size per layer, metres
uniform float auto_far_mult = 7.0;                       // far tile = near x this
uniform vec2 auto_far_band = vec2(15.0, 90.0);           // near -> far blend distance, metres
uniform vec2 auto_rock_slope = vec2(.30, .48);           // 1 - normal.y: rock fades in over this
uniform vec2 auto_scree_slope = vec2(.12, .30);
uniform float auto_snow_line = 650.0;                    // metres
uniform float auto_snow_blend = 120.0;
uniform float auto_macro = .35;                          // broad brightness/hue variation
uniform float auto_dirt_tile_m = 6.0;                    // layer 4's near tile size, metres
uniform float auto_dirt_amount = .5;                     // 0 = no dirt, 1 = the most

vec3 auto_untiled(int layer, vec2 uv) {
    vec2 dx = dFdx(uv); vec2 dy = dFdy(uv);
    vec2 grid = vec2(uv.x-uv.y*0.57735026919,uv.y*1.15470053838);
    vec2 cell = floor(grid); vec2 f = fract(grid);
    vec2 a; vec2 b; vec2 c; vec3 w;
    if (f.x+f.y < 1.0) { a=cell; b=cell+vec2(1,0); c=cell+vec2(0,1); w=vec3(1.0-f.x-f.y,f.x,f.y); }
    else { a=cell+vec2(1,1); b=cell+vec2(0,1); c=cell+vec2(1,0); w=vec3(f.x+f.y-1.0,1.0-f.x,1.0-f.y); }
    w = w*w*w; w /= dot(w,vec3(1.0));
    vec3 s[3]; vec2 cells[3] = vec2[3](a, b, c);
    for (int i = 0; i < 3; i++) {
        vec3 seed = tile_random(cells[i] + float(layer) * 17.0);
        float angle = seed.z * 6.28318530718;
        mat2 r = mat2(vec2(cos(angle),sin(angle)),vec2(-sin(angle),cos(angle)));
        s[i] = textureGrad(auto_tex, vec3(r*uv+seed.xy, float(layer)), r*dx, r*dy).rgb;
    }
    vec3 color = s[0]*w.x+s[1]*w.y+s[2]*w.z;
    vec3 average = (s[0]+s[1]+s[2])/3.0;
    return clamp(average+(color-average)*inversesqrt(dot(w,w)),vec3(0),vec3(1));
}

// One layer at a world point: the near and far scale blended by distance; triplanar when `tri`.
vec3 auto_layer(int layer, vec3 p, vec3 n, float dist, bool tri) {
    float near_m = layer < 4 ? auto_tile_m[layer] : auto_dirt_tile_m;
    float far_w = smoothstep(auto_far_band.x, auto_far_band.y, dist);
    vec3 result = vec3(0.0);
    for (int k = 0; k < 2; k++) {
        float wk = k == 0 ? 1.0 - far_w : far_w;
        if (wk < .001) continue;
        float m = k == 0 ? near_m : near_m * auto_far_mult;
        vec3 col;
        if (tri) {
            vec3 tw = max(pow(abs(n), vec3(6.0)) - vec3(.01), vec3(0.0)); tw /= max(dot(tw, vec3(1.0)), .0001);
            col = vec3(0.0);
            if (tw.x > 0.0) col += auto_untiled(layer, p.zy / m) * tw.x;
            if (tw.y > 0.0) col += auto_untiled(layer, p.xz / m) * tw.y;
            if (tw.z > 0.0) col += auto_untiled(layer, p.xy / m) * tw.z;
        } else {
            col = auto_untiled(layer, p.xz / m);
        }
        result += col * wk;
    }
    return result;
}

// How much bare dirt shows at a world point (0..1): a band where grass turns to scree or rock, a band
// below the snow line, and patches on the open grass. Rock faces keep most of their rock.
float auto_dirt(vec3 p, float slope, float rock) {
    if (auto_dirt_amount <= 0.0) return 0.0;
    float d1 = broad_variation(p.xz / 31.0 + 4.3); float d2 = broad_variation(p.xz / 9.0 + 11.9);
    float edge = smoothstep(auto_scree_slope.x - .10, auto_scree_slope.x + .02, slope + (d2 - .5) * .10)
        * (1.0 - smoothstep(auto_rock_slope.x, auto_rock_slope.y + .06, slope));
    float below_snow = smoothstep(auto_snow_line - auto_snow_blend - 220.0, auto_snow_line - auto_snow_blend, p.y + (d1 - .5) * 120.0);
    float patches = smoothstep(1.0 - auto_dirt_amount * .55, 1.08 - auto_dirt_amount * .55, d1 + (d2 - .5) * .35);
    float dirt = max(max(edge * .75, below_snow * .6), patches) * smoothstep(.15, .55, d2 + auto_dirt_amount * .3);
    return clamp(dirt * (.4 + auto_dirt_amount * 1.2), 0.0, 1.0) * (1.0 - rock * .85);
}

// The auto material's colour at a world point (normal in world space, `dist` from the camera).
vec3 auto_albedo(vec3 p, vec3 world_normal, float dist) {
    vec3 n = normalize(world_normal);
    float slope = 1.0 - n.y;
    float n1 = broad_variation(p.xz / 55.0); float n2 = broad_variation(p.xz / 23.0 + 7.7); float n3 = broad_variation(p.xz / 140.0 + 3.1);
    float rock = smoothstep(auto_rock_slope.x, auto_rock_slope.y, slope + (n1 - .5) * .16);
    float scree = smoothstep(auto_scree_slope.x, auto_scree_slope.y, slope + (n2 - .5) * .14) * (1.0 - rock);
    float snow = smoothstep(auto_snow_line - auto_snow_blend, auto_snow_line + auto_snow_blend, p.y + (n3 - .5) * 160.0)
        * (1.0 - smoothstep(.55, .80, slope));
    vec3 col = vec3(0.0);
    float grass = (1.0 - rock) * (1.0 - scree);
    if (grass > .001) col += auto_layer(0, p, n, dist, false) * grass;
    if (scree > .001) col += auto_layer(1, p, n, dist, false) * scree;
    if (rock > .001) col += auto_layer(2, p, n, dist, true) * rock;
    float dirt = auto_dirt(p, slope, rock);
    if (dirt > .001) col = mix(col, auto_layer(4, p, n, dist, false), dirt);
    if (snow > .001) col = mix(col, auto_layer(3, p, n, dist, slope > .25), snow);
    // Macro variation: broad, slow light and hue drift so a hillside is never one flat colour.
    float m1 = broad_variation(p.xz / 380.0); float m2 = broad_variation(p.xz / 900.0 + 19.0);
    vec3 macro_tint = mix(vec3(.90, .93, .88), vec3(1.08, 1.04, .94), m2);
    return col * mix(vec3(1.0), macro_tint * (.86 + .28 * m1), auto_macro);
}


vec3 material_pair(float choice, vec2 uv, vec2 dx, vec2 dy) {
    int a=int(floor(choice));
    float blend=smoothstep(0.0,1.0,fract(choice));
    vec3 first=untiled(a,uv,dx,dy);
    if (blend<0.001 || a==9) return first;
    return mix(first,untiled(a+1,uv,dx,dy),blend);
}

vec3 gaea_albedo(vec3 world_position, vec3 world_normal, vec4 paint, float favorite) {
    vec3 result;
    vec3 n=normalize(world_normal);
    vec3 weights=pow(abs(n),vec3(4.0));
    weights/=max(dot(weights,vec3(1.0)),0.0001);
    vec3 p=world_position/24.0;
    vec3 dx=dFdx(p); vec3 dy=dFdy(p);
    vec2 uv=world_position.xz/6.0;
    vec2 gx=dFdx(uv); vec2 gy=dFdy(uv);
    vec3 rock=vec3(0); vec3 ground=vec3(0);
    float macro;
    if (antitiling_enabled) {
        // Sharper projection preserves painted rock detail. Prune only the
        // near-zero blend tails, then renormalize; zero-weight axes cost no reads.
        weights=max(pow(abs(n),vec3(8.0))-vec3(.005),vec3(0));
        weights/=max(dot(weights,vec3(1)),.0001);
        float patch=broad_variation(world_position.xz/85.0);
        if (paint.r>0.0) {
            // Grey cliff rock only (dev 2026-09-24): Stones_01/03 read as rusty brown
            // dirt on the mountains, so the loose-stone shoulders use the cliff rock too.
            float stone=9.0;
            if (weights.x>0.0) rock+=material_pair(stone,p.zy,dx.zy,dy.zy)*weights.x;
            if (weights.y>0.0) rock+=material_pair(stone,p.xz,dx.xz,dy.xz)*weights.y;
            if (weights.z>0.0) rock+=material_pair(stone,p.xy,dx.xy,dy.xy)*weights.z;
        }
        if (paint.r<1.0) {
            if (paint.b<.999) {
                // Keep the selected image's original color; interpolate albedo,
                // not palette indices (which would visit unwanted textures).
                // Grass variants only; GrassAndDirt/Dirt (slots 2-3) were the brown patches.
                if (favorite < .999) ground=material_pair(clamp(paint.g*3.0,0.0,1.0),uv,gx,gy)*vec3(.60,.82,.64);
                if (favorite > .001) ground=mix(ground,untiled(gaea_grass_slot,uv,gx,gy),favorite);
            }
            if (paint.b>.001) {
                vec3 bank=material_pair(4.0+patch,uv,gx,gy);
                // Darken damp sediment towards water; keep the dry outer sand.
                bank*=mix(vec3(.94,.89,.81),vec3(.53,.58,.57),paint.b);
                ground=mix(ground,bank,paint.b);
            }
        }
        macro=.93+.10*broad_variation(world_position.xz/190.0);
        result=mix(ground,rock*vec3(.86,.91,.97),paint.r)*macro;
    } else {
        p=world_position/42.0;
        rock=texture(rock_tex,p.zy).rgb*weights.x+texture(rock_tex,p.xz).rgb*weights.y+texture(rock_tex,p.xy).rgb*weights.z;
        ground=texture(grass_tex,world_position.xz/18.0).rgb;
        macro=.94+.06*sin(world_position.x*.009+sin(world_position.z*.006));
        result=mix(ground*vec3(.80,.89,.70),rock*vec3(.87,.90,.94),paint.r)*macro;
    }
    return result;
}

// Only natural surface categories. Live native roads, mud, forest and snow remain.
uniform sampler2D gaea_field : filter_linear, repeat_disable;
uniform vec2 gaea_origin;
uniform vec2 gaea_samples;
uniform float gaea_cell=8.0;
uniform bool gaea_enabled=true;
float gaea_rock(int id) {
    return (id==6 || id==7 || id==12 || id==13 || id==14 || id==15 || id==21) ? 1.0 : 0.0;
}
float gaea_natural(int id) {
    return (id==0 || id==2 || id==3 || id==17 || id==18 || id==23) ? 1.0 : gaea_rock(id);
}

// Ground seasons (W2-SEAS-B 2026-11-08). Trodden ids: dirt trail, town dirt, gravel, and the town's sage
// streets and squares (22; play test 2026-11-16: "The town streets should be visible in Winter, similar to how
// dirt roads are"). Forest floor:
// damp forest floor (dense canopy), gloomy grass (open forest). CPU mirror: snow_trail.gd shelter_at.
float season_road_id(int id) {
	return (id == 1 || id == 4 || id == 5 || id == 22) ? 1.0 : 0.0;
}
float season_forest_id(int id) {
	return id == 11 ? .8 : (id == 10 ? .45 : 0.0);
}
// Road share of the control texel nearest a Terrain3D uv (world metres x vertex density).
float season_road_texel(vec2 at) {
	ivec3 c = get_index_coord(at, FRAGMENT_PASS);
	if (c.z < 0) return 0.0;
	uint bits = floatBitsToUint(texelFetch(_control_maps, c, 0).r);
	return mix(season_road_id(DECODE_BASE(bits)), season_road_id(DECODE_OVER(bits)), DECODE_BLEND(bits));
}
// Tree-crown shelter near the camera, faded out over the last 12% of the window.
float season_canopy(vec2 xz) {
	if (season_shelter_rect.z <= 0.0) return 0.0;
	vec2 suv = (xz - season_shelter_rect.xy) / season_shelter_rect.zw;
	float edge = min(min(suv.x, suv.y), min(1.0 - suv.x, 1.0 - suv.y));
	if (edge <= 0.0) return 0.0;
	return textureLod(season_shelter_map, suv, 0.0).r * smoothstep(0.0, .12, edge);
}
// Terrain3D region coordinates, including the half-texel offset at sample
// centres. Only wet, sufficiently flat ground around the eye takes these taps.
float pool_height(vec2 world_xz, float fallback) {
	vec2 vertex = world_xz * _vertex_density;
	ivec3 pixel = get_index_coord(floor(vertex), FRAGMENT_PASS);
	if (pixel.z < 0) return fallback;
	vec2 st = (vec2(pixel.xy) + fract(vertex) + vec2(.5)) * _region_texel_size;
	return textureLod(_height_maps, vec3(st, float(pixel.z)), 0.).r;
}
// Shared with world/audio/ground_contact_audio.gd. Real low points flood
// first and dry last. Fine edge variation survives on very level streets.
float season_puddle(vec3 p, vec3 n, float wet, float distance_to_eye) {
	if (wet < .35) return 0.0;
	float level_ground = smoothstep(.975, .995, n.y);
	if (level_ground <= 0.0) return 0.0;
	float bowl = 0.;
	float drain = 0.;
	if (distance_to_eye < 74.) {
		float h = pool_height(p.xz, p.y);
		vec2 dx = vec2(3., 0.);
		vec4 rim = vec4(pool_height(p.xz + dx, h), pool_height(p.xz - dx, h),
			pool_height(p.xz + dx.yx, h), pool_height(p.xz - dx.yx, h)) - h;
		float outlet = min(min(rim.x, rim.y), min(rim.z, rim.w));
		float near_share = 1. - smoothstep(54., 74., distance_to_eye);
		bowl = smoothstep(.015, .135, (rim.x + rim.y + rim.z + rim.w) * .11 + outlet * .56) * near_share;
		drain = smoothstep(.035, .16, -outlet) * near_share;
	}
	float blobs = .5 + .25 * (sin(p.x * .43 + sin(p.z * .29) * 1.7) + sin(p.z * .37 + p.x * .19));
	blobs += .049 * sin(p.z * 2.62 + p.x * 1.73) + .031 * sin(p.x * 5.08 - p.z * 2.57);
	blobs = mix(blobs, .975, bowl * .89) - drain * .56;
	float level = 1.05 - wet * .45;
	return level_ground * smoothstep(.35, .49, wet) * smoothstep(level, level + .1, blobs);
}
// Rain rings on puddles: two offset grids of 0.4 m cells, one ring growing in each.
vec2 season_ripples(vec2 xz, float t) {
	vec2 sum = vec2(0.0);
	for (int i = 0; i < 2; i++) {
		vec2 p = xz * 2.5 + float(i) * 7.31;
		vec3 rnd = tile_random(floor(p) + float(i) * 31.0);
		float phase = fract(t * .9 + rnd.z);
		vec2 d = fract(p) - (.25 + rnd.xy * .5);
		float r = length(d);
		float x = (r - phase * .5) * 30.0;
		if (abs(x) < 3.14159) sum += d / max(r, .001) * sin(x) * (1.0 - phase) * .35;
	}
	return sum;
}
