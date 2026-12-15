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
	VERTEX = mix(foot,p,growth);
	world_p = p;
	upwards = NORMAL.y;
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
			NORMAL = normalize((VIEW_MATRIX*vec4(.12,.97,.21,0.)).xyz);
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
	c = mix(c,vec3(.73,.844,.92),frost*.94);
	if (!FRONT_FACING && kind != 3) NORMAL = -NORMAL;
	ALBEDO = c * (1.-.24*season_wetness);
	ROUGHNESS = .88-.25*season_wetness;
	EMISSION = c * (.04+.085*sky_daylight);
}
