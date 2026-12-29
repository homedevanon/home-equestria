shader_type spatial;
render_mode cull_disabled, world_vertex_coords, diffuse_burley, specular_disabled;

#include "res://world/seasons/season.gdshaderinc"
#include "res://world/foliage/pine_lod.gdshaderinc"
uniform int kind = 0;
uniform sampler2D foliage : source_color, filter_linear_mipmap, repeat_disable;
uniform float reach = 36.0;
uniform sampler2DArray ground_layers : filter_linear_mipmap, repeat_enable;
uniform bool painted = false;
varying vec3 world_p;
varying vec3 base_rgb;
varying float upwards;
varying float cam_dist;
varying flat vec4 card;   // kind 3: normal and paint, as the real crown (pine_lod.gdshaderinc)

void vertex() {
	vec3 foot = MODEL_MATRIX[3].xyz;
	vec3 eye = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	vec3 p = VERTEX;
	vec2 offset = foot.xz - eye.xz;
	float seed = fract(sin(dot(foot.xz,vec2(37.2,18.23)))*3791.72);
	cam_dist = length(offset);
	float growth = 1.0 - smoothstep(reach*.75,reach,cam_dist);
	float high = max(0.0,p.y-foot.y);
	vec3 tint = mix(vec3(.74,.84,.99),vec3(1.16,1.04,.81),seed);
	base_rgb = COLOR.rgb*tint;
	if (kind == 0 || kind == 2 || kind == 3) {
		float gust = sin(dot(foot.xz,vec2(.44,.23)) + TIME*1.24 + high*.61);
		p.xz += vec2(.017,.012)*gust*high;
		if (kind == 0) {
			// The rhizome stays fixed while the fronds yield to a passing body.
			float touch = (1.-smoothstep(.05,1.16,cam_dist)) * (1.-smoothstep(1.94,2.9,abs(eye.y-foot.y)));
			p.xz += offset/max(.15,cam_dist)*touch*high*.79;
			p.y -= touch*high*.65;
			base_rgb = mix(base_rgb,base_rgb.bgr*vec3(1.75,.68,.46),season_leaf_turn*.66);
		}
	}
	if (kind == 3 || (kind == 2 && MODEL_MATRIX[1].y > .5)) {
		growth = distance(eye,foot) < fir_switch(foot.xz) ? 1. : 0.;
	}
	card = kind == 3 ? fir_card(foot,eye) : vec4(0.,1.,0.,1.);
	VERTEX = mix(foot,p,growth);
	world_p = p;
	upwards = kind == 3 ? (p.y-foot.y)/(10.*max(length(MODEL_MATRIX[1].xyz),.01)) : NORMAL.y;   // kind 3: share of the height
}

void fragment() {
	vec3 c = base_rgb;
	if ((kind == 2 || kind == 3) && UV.x >= 0.) {
		vec4 needles = texture(foliage,UV);
		if (needles.a < (kind == 3 ? .28 : .44)) discard;
		c *= needles.rgb;
		if (kind == 3) {
			// Keep sunlit and shaded sides from flipping as the view crosses
			// one of the three far cutouts.
			NORMAL = normalize((VIEW_MATRIX*vec4(card.xyz,0.)).xyz);
			c *= card.w;
		}
	}
	if (painted && kind != 3 && cam_dist < 54.) {
		bool stone = kind >= 5;
		vec2 uv = world_p.xz + world_p.y*vec2(.26,.72);
		if (kind == 1) uv = vec2(world_p.x+world_p.z,world_p.y*3.6);
		vec4 d = texture(ground_layers, vec3(uv*(stone ? .84 : .51),stone ? 0. : 2.));
		c *= 1. + (d.r-.5)*(1.-smoothstep(34.,54.,cam_dist))*(stone ? 1.31 : .72);
	}
	float snow = max(season_snow_cover, smoothstep(612.,866.,world_p.y));
	float frost = smoothstep(.04,.81,upwards) * smoothstep(.14,.88,snow);
	if (kind == 3) {
		// The cards stand upright and stayed green between white trees. They take the snow of the far picture.
		frost = smoothstep(.03,.76,(upwards+.12)/1.2) * smoothstep(.10,.88,snow) * .957;
		NORMAL = normalize((VIEW_MATRIX*vec4(mix(card.xyz,vec3(.12,.97,.21),frost),0.)).xyz);
	}
	c = mix(c,vec3(.73,.844,.92),frost*.94);
	if (!FRONT_FACING && kind != 3) NORMAL = -NORMAL;
	ALBEDO = c * (1.-.24*season_wetness);
	ROUGHNESS = .88-.25*season_wetness;
	EMISSION = c * (.04+.085*sky_daylight);
}
