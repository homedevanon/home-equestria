shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;
#include "res://world/seasons/season.gdshaderinc"
#include "res://world/foliage/pine_lod.gdshaderinc"

// The atlas contains premultiplied sRGB. Divide after the mip filter so
// needles keep their colour even when only a fraction of a pixel wide.
uniform sampler2DArray profiles : filter_linear_mipmap, repeat_disable;
uniform float reach = 3900.;
uniform float density = 1.;
uniform float city_near = 0.;
uniform sampler2D ground_height : filter_linear, repeat_disable;
uniform bool height_ready = false;
uniform float mesh_cells = 32.;
uniform vec2 height_origin;
uniform float height_cell;
varying flat float layer;
varying flat float tint;
varying flat float slope;
varying flat float shade;
varying flat float falloff;
varying flat float painted;   // 1 = a fir of the mountain city: up close a painted model (gardens.gd), in both styles
const vec3 CITY_FIR = vec3(.076,.400,.232);   // its mean paint, fitted like FIR_DEEP
varying flat vec4 card;   // normal and paint, as the real crown (pine_lod.gdshaderinc)

float grid_base(vec2 pos, float stride) {
	vec2 grid = (pos-height_origin)/stride;
	vec2 base = floor(grid)*(stride/height_cell)+.5;
	vec2 uv = base/vec2(textureSize(ground_height,0));
	vec2 dx = vec2(stride/height_cell)/vec2(textureSize(ground_height,0));
	float a = textureLod(ground_height,uv,0.).r;
	float b = textureLod(ground_height,uv+vec2(dx.x,0.),0.).r;
	float c = textureLod(ground_height,uv+vec2(0.,dx.y),0.).r;
	float d = textureLod(ground_height,uv+dx,0.).r;
	vec2 t = fract(grid);
	// The clipmap can use either diagonal. Choose the lower triangle on
	// exposed crests to keep the foot enclosed through the transition.
	float plane = a + (b-a)*t.x + (c-a)*t.y;
	float bend = a+d-b-c;
	return plane+min(bend*min(t.x,t.y),bend*max(0.,t.x+t.y-1.));
}
float root_drop(vec3 foot, vec3 eye) {
	float d = length(eye.xz-foot.xz);
	if (!height_ready || d<height_cell*mesh_cells) return 0.;
	// Match Terrain3D's radial morph between successive powers of two.
	float spacing = max(height_cell,exp2(floor(log2(d/(mesh_cells+4.)))));
	float morph = smoothstep(.55,.95,(d/spacing-mesh_cells-4.)/(mesh_cells-2.));
	// Only the transition band needs both four-tap height samples.
	float ground = grid_base(foot.xz,morph == 1. ? spacing*2. : spacing);
	if (morph > 0. && morph < 1.) {
		ground = mix(ground,grid_base(foot.xz,spacing*2.),morph);
	}
	return min(0.,ground-foot.y)*smoothstep(height_cell*mesh_cells,height_cell*mesh_cells*1.5,d);
}

void vertex() {
	vec3 foot = MODEL_MATRIX[3].xyz;
	float height = MODEL_MATRIX[1].y;
	vec3 eye = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	vec3 direction = eye - foot;
	float d = length(direction);
	float species = INSTANCE_CUSTOM.x;
	painted = step(.5,species);
	card = painted > .5 ? vec4(fir_normal(foot,eye,.5),1.) : fir_card(foot,eye);
	float mix_id = fir_hash(foot.xz);
	float limit = species < .5 ? fir_switch(foot.xz) : city_near;
	float end = reach * (.82 + .18*fir_hash(foot.zx+5.71));
	if (d < limit || d > end || INSTANCE_CUSTOM.y >= density) {
		VERTEX = vec3(0.);
	} else {
		vec3 centre = foot + vec3(0.,height*.48+root_drop(foot,eye),0.);
		vec3 facing = normalize(eye-centre);
		float flat_dist = length(facing.xz);
		vec3 right = flat_dist < .0001 ? vec3(1.,0.,0.) : vec3(facing.z,0.,-facing.x) / flat_dist;
		vec3 up = cross(facing,right);
		// A single plane points to the central eye. The projected shape is
		// chosen from the actual crown as it appears at 0, 30, 60 and 90 deg.
		float angle = asin(clamp(facing.y,0.,1.))*1.9098593;
		float view = clamp(floor(angle+.31+.38*mix_id),0.,3.);
		layer = species*4.+view;
		tint = mix_id;
		slope = facing.y;
		shade = species > .5 ? 1.15 : 1.;
		falloff = smoothstep(end*.91,end,d);
		if (mix_id<.5) UV.x = 1.-UV.x;
		vec2 corner = VERTEX.xy;
		vec3 world = centre+(corner.x*right+corner.y*up)*(1.2*height);
		VERTEX = (world-foot)/height;
		NORMAL = vec3(0.,1.,0.);
	}
}

void fragment() {
	vec4 sample_ = texture(profiles,vec3(UV,layer));
	float cutoff = mix(.25,.095,smoothstep(.011,.112,length(fwidth(UV))));
	if (sample_.a < cutoff + falloff*.91) discard;
	vec3 needles = min(vec3(1.),sample_.rgb/max(.018,sample_.a));
	needles = pow(needles,vec3(2.2))*shade;
	vec3 color = needles * mix(vec3(.74,.84,.99),vec3(1.16,1.04,.81),tint);
	color *= card.w;
	if (painted > .5) {
		// The photo only says where a branch is light or deep, and what is trunk.
		float light_ = smoothstep(0.,.11,dot(needles,vec3(.3,.6,.1)));
		float wood = smoothstep(.004,.020,needles.r-needles.g);
		color = mix(CITY_FIR*mix(.80,1.40,light_)*mix(.95,1.05,tint),color,wood);
	}
	float tips = smoothstep(.03,.76,1.-UV.y+.23*slope);
	float snow = tips*smoothstep(.10,.88,season_snow_cover)*.90;
	color = mix(color,vec3(.73,.844,.92),snow);
	float side = (UV.x-.5)*1.55;
	NORMAL = normalize((VIEW_MATRIX*vec4(mix(card.xyz,vec3(.12,.97,.21),snow),0.)).xyz+vec3(side,0.,0.));
	ALBEDO = color*(1.-.24*season_wetness);
	ROUGHNESS = .9;
	EMISSION = color*(.04+.085*sky_daylight)*(1.-painted);
}
