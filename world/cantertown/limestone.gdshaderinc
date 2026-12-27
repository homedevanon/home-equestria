// The terrain, horizon and spring share the survey and repeating detail arrays.
// Skip all projection samples outside the actual Mount Canter paint mask.
uniform sampler2DArray ct_stone_bank : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray ct_stone_detail : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool ct_stone_ready = false;
uniform bool ct_spring_visible = false;

bool ct_fine_bank(vec2 xz) {
	if (!ct_spring_visible) return false;
	vec2 q = xz - vec2(303., -2570.);
	float along = dot(q, vec2(.06986, -.997556)) - 120.;
	float lateral = dot(q, vec2(.997556, .06986)) - 242. - .46 * along;
	return abs(lateral)<52. && abs(along-240.)<201.;
}

// Coordinates are in Blender metres (east, uphill, elevation above court).
vec3 ct_project(float slice, vec3 pos, vec3 n, mat3 basis, float scale) {
	vec3 p = (basis * pos) / scale;
	vec3 w = abs(basis * n);
	w *= w;
	w *= w;
	w /= max(w.x + w.y + w.z, 0.0001);
	vec4 a = texture(ct_stone_detail, vec3(p.y, -p.z, slice));
	vec4 b = texture(ct_stone_detail, vec3(p.x, -p.z, slice));
	vec4 c = texture(ct_stone_detail, vec3(p.x, -p.y, slice));
	vec4 texel = w.x * a + w.y * b + w.z * c;
	return vec3(texel.r, texel.b * 2.0 - 1.0, texel.a * 2.0 - 1.0);
}

void ct_limestone(vec3 world_pos, vec3 base_normal, out vec3 stone_rgb, out vec3 out_normal, out float coverage) {
	vec2 tex = (world_pos.xz + vec2(1025.0,4097.0)) / 4096.0;
	coverage = 0.;
	stone_rgb = vec3(0.);
	out_normal = base_normal;
	if (!ct_stone_ready || any(lessThan(tex,vec2(.01))) || any(greaterThan(tex,vec2(.99,.69)))) return;
	vec4 field = texture(ct_stone_bank,vec3(tex,0.));
	// Match the low meadow grass on the slopes near Meadow Lake. Fade
	// the stone palette before any rectangular edge of the survey.
	float meadow_edge = smoothstep(52.,204.,world_pos.y);
	float cliff = smoothstep(.08,.34,1.-base_normal.y);
	field.a *= max(meadow_edge,cliff);
	float rim = min(min(world_pos.x+860.,2626.-world_pos.x),min(world_pos.z+4044.,-1368.-world_pos.z));
	field.a *= smoothstep(0.,174.,rim);
	if (field.a<.001) return;
	coverage = field.a;
	field.rgb = mix(field.rgb/12.92,pow((field.rgb+.055)/1.055,vec3(2.4)),step(vec3(.04045),field.rgb));
	vec4 relief = texture(ct_stone_bank,vec3(tex,1.));
	vec2 xz = relief.rg * 2.0 - 1.0;
	vec3 geom = normalize(vec3(xz.x, sqrt(max(0.0001,1.0 - dot(xz,xz))), xz.y));
	geom = normalize(mix(normalize(base_normal), geom, .74));
	float grass = relief.b;
	vec3 d = world_pos - vec3(303.,805.,-2570.);
	mat3 studio = mat3(vec3(.997556,.06986,0.), vec3( 0.,0.,1.), vec3( .06986,-.997556,0.));
	vec3 p = studio*d;
	vec3 n = studio*geom;
	vec3 bend = sin(p.yzx*.0125 + sin(p.zxy*.0132)) + .54*sin(p.zxy*.0302 + p.yzx*.0081);
	vec3 p_big = p + bend*9.6;
	vec3 p_little = p + bend*2.45;
	vec3 joint = ct_project(0., p_big, n, mat3(vec3(0.8347897,0.4669469,0.2916965), vec3(-0.5189253,0.8443347,0.1334745), vec3(-0.1839640,-0.2627918,0.9471524)), 334.);
	vec3 ledge = ct_project(1., p_big, n, mat3(vec3(0.9204190,0.1485367,0.3616154), vec3(0.0000974,0.9249182,-0.3801662), vec3(-0.3909333,0.3499474,0.8512978)), 187.);
	vec3 grain = ct_project(0., p_little, n, mat3(vec3(0.5722119,-0.7360759,-0.3616154), vec3(0.7508090,0.6475800,-0.1300999), vec3(0.3299383,-0.1970594,0.9232055)), 48.);
	vec3 flake = ct_project(1., p_little, n, mat3(vec3(0.6898901,0.7103375,0.1395431), vec3(-0.7184188,0.6481065,0.2526509), vec3(0.0890286,-0.2745518,0.9574420)), 15.3);
	vec3 a = mix(ledge, joint, .548);
	vec3 b = mix(grain, flake, .43);
	float lightness = mix(1., a.x*b.x*3.83, .86);
	float meadow = .94 + (b.x-.50)*.43 + (a.x-.50)*.22;
	// Herbaceous strips on sheltered shelves. Reuse the broad strata so the
	// green follows the stone and keeps the same silhouette at both distances.
	float light_on_shelf = a.x - .5 + (b.x-.5)*.43;
	float upper_edge = world_pos.y - light_on_shelf*155. + geom.z*44.;
	float belt = smoothstep(178.,325.,world_pos.y) * (1.-smoothstep(922.,1330.,upper_edge));
	float loam = geom.y + light_on_shelf*.27 + (.40-relief.a)*.16;
	float extra = belt * smoothstep(.572,.857,loam) * (1. - grass) * .81;
	vec3 turf = mix(vec3(.082,.209,.072),vec3(.313,.474,.105),
			clamp(.47 + light_on_shelf*1.3 + geom.z*.19,0.,1.));
	grass = max(grass,extra);
	stone_rgb = mix(field.rgb,turf,extra) * mix(lightness,meadow,grass);
	// Lower valleys and the spring never pay for drift samples.
	if (world_pos.y > 1160.) {
		float snow = highland_cap(world_pos,normalize(base_normal));
		vec3 powder = mix(vec3(.53,.69,.86),vec3(.935,.97,1.),snow)
				* (.958+.064*(a.x-.5));
		stone_rgb = mix(stone_rgb, powder, snow);
		// A bank of settled snow loses the sharp, granular stone normal.
		grass = max(grass,snow);
	}
	float sun = sky_daylight * (1.0 - relief.a);
	stone_rgb *= mix(vec3(1.), vec3(.55,.68,.84),sun*.84);
	vec2 grit = (a.yz*.225+b.yz*.119) * (1.-.85*grass);
	vec3 east = normalize(cross(geom,abs(geom.z)>.91 ? vec3(1.,0.,0.) : vec3(0.,0.,1.)));
	vec3 uphill = cross(east,geom);
	out_normal = normalize(geom + east*grit.x + uphill*grit.y);
}


