# Art adapter. Feed from the active Better Clouds material after its sky update.
# This instance has no process or clock. The scene owner calls sync and detach.
extends RefCounted
const VIEW:=preload("res://world/player_view.gd")
const TRY:=preload("res://world/perf/try_switch.gd")
const SHAPE:=preload("res://world/cloudsdale/cloud_shape.gd")

var sky:Node
var control:MeshInstance3D
var material_source:ShaderMaterial
var weather_owner:Node
var detail:Texture3D
var bank:MeshInstance3D
var fields:Array[MeshInstance3D]=[]
var anchors:Array[Node3D]=[]
var ranges:Array[float]=[]
var _volumes:Array[AABB]=[]
# Only small-volume banks whose fine wisps can pass the eye in one frame.
var _local_fields:Array[int]=[]
var _local_bounds:Array[AABB]=[]
var _local_limits:Array[float]=[]
var _local_cells:Array=[]
# Created once on the existing volume worker and retained across mod switches.
var near_samples:Dictionary={}

var centres:Array[Vector3]=[]
var town:Node3D
var shared:Shader
var front:=-1
# The banks at reduced size (SMALL_TAIL), one under the other in one picture: the card then marches all of them at
# the same time. In pictures of their own each would wait for the longest ray of the one before.
var small_view:SubViewport
var small_rects:Array[ColorRect]=[]
var small_drawn:Array[bool]=[]
var small_mats:Array[ShaderMaterial]=[]
var small_done:Array[MeshInstance3D]=[]
var small_wipe:Array[MeshInstance3D]=[]
var small_shared:Shader
var small_deep:ColorRect      # where the rays of the pictures ended, the last part of the picture
var _ahead:CompositorEffect   # copies the view's depth for the next frame (Better Clouds' own, from its puddles)
var _worn:Compositor
var _shared_depth:=false
var _worn_by:Camera3D
var _was:=[]                  # eye, axes and lens of the frame that left that depth
var small_on:=true            # off: every pixel marches, as it was before
# The picture is read by direction, so it holds while the eye stays where it was. Then one before each physics step is enough: the
# card marches it while the processor does the step, and the frames between are free of it.
var with_steps:=not TRY.off("floor_steps")
const KEEP_EYE:=.02           # metres the eye may have gone since the picture was drawn
const KEEP_EDGE:=6            # pixels of the picture kept round the view on each side, for turning
var calm:=CALM_WAS if TRY.off("floor_calm") else CALM   # small_calm
const CALM:=1.                # the rims come from the picture too
const CALM_WAS:=.12           # rims marched again at full size
# While the eye moves the same picture serves too: every pixel looks up where its cloud stands in it (small_turn), and it is
# drawn for where the eye will be in the middle of its use. (--try=no_floor_warp: a new picture for every frame of a walk.)
var warp:=not TRY.off("floor_warp")
const WARP_EYE:=.25           # metres the eye may be from the picture's at most
const WARP_EDGE:=16           # pixels of the picture kept round the view then: as many of the view's as eleven of three were
const WARP_EDGE_WAS:=11
var fine_banks:=not TRY.off("bank_fine")
# In clear air the march reads out of `body` how far it may go in one step. Over a street the thickness is steep and stops at -.223
# (floor_slope), which read as two metres of clear air eight centimetres above the cloud: rays went over the rims of the mounds,
# and which ones they missed changed with every few centimetres of a walk. (--try=no_cloud_rims)
var true_air:=not TRY.off("cloud_rims")
# A walk gets a picture of its own for every frame, drawn from the eye itself. One that served several frames, drawn for
# where the eye was expected, put the edges of the near puffs in two places by turns. (--try=no_bank_walk)
var walk_fresh:=not TRY.off("bank_walk")
const WALKS:=.3               # metres a second
# The picture has a second ray at every edge, for what lies behind it. Between the two each pixel of the view finds its answer
# and none marches: a handful that did held the card up as long as thousands. (--try=no_floor_rims)
var rims:=not TRY.off("floor_rims")
const STRAY:=.1               # metres that a pony before the clouds may go by itself while a picture is read
var _going:=Vector3.ZERO      # metres a second of the eye
var _turning:=Vector3.ZERO    # .. and radians a second
var _stood:=[]                # eye and axes of the frame before
var _kept:=[]                 # eye, axes, lens, usec, reach, picture half width, local motion limit
var _step_drawn:=-1
var _step_seen:=-1
var _bank_flash:=false
var _small_stride:=SMALL_EACH
var _bank_light:Array=[]
var _bank_camera:=0
var _bank_close:=false
var _plain:=.004              # seconds of a frame without a step
var _last:=0
var _eye:Camera3D
var _weather:Array[StringName]=[]   # what all banks take from the sky, and what they were given last
var _given:Array=[]
func remember_near(payload:Dictionary,raw:PackedByteArray)->void:
	if float(payload.calibration[1])<.25 and not payload.has("core"):
		near_samples[str(payload.calibration[0])]=NearVolume.new(payload,raw)

class NearVolume:
	const STRIDE:=4
	var start:Vector3
	var pitch:float
	var dims:Vector3i
	var threshold:int
	var values:=PackedByteArray()

	func _init(payload:Dictionary,raw:PackedByteArray)->void:
		var n:Array=payload.shape
		var size:=Vector3i(n[0],n[1],n[2])
		var o:Array=payload.origin
		start=Vector3(o[0],o[1],o[2])
		pitch=STRIDE*float(payload.step)
		dims=(size+Vector3i.ONE*(STRIDE-1))/STRIDE
		# Keep the fog's full possible reach plus maximum flight lead or one interpolation cell, and
		# half a sample diagonal. The original R8 volume still draws the fog.
		var near:=5.77*float(payload.calibration[1])+maxf(WARP_EYE,.434*pitch)+.867*pitch
		threshold=floori(float(payload.bias)-near*float(payload.per_metre))
		values.resize(dims.x*dims.y*dims.z)
		var next:=0
		for z:int in range(0,size.z,STRIDE):
			for y:int in range(0,size.y,STRIDE):
				var cursor:=(z*size.y+y)*size.x
				for x:int in dims.x:
					values[next]=raw[cursor+x*STRIDE]
					next+=1

	func close(at:Vector3)->bool:
		var cell:=Vector3i(((at-start)/pitch).round())
		if cell.x<0 or cell.y<0 or cell.z<0 or cell.x>=dims.x or cell.y>=dims.y or cell.z>=dims.z:return true
		return values[(cell.z*dims.y+cell.y)*dims.x+cell.x]>=threshold
const BANK_DECL:="""
uniform sampler3D field : filter_linear, repeat_disable;
uniform vec3 city_anchor=vec3(0.);
uniform vec3 texel_origin=vec3(-246.,-51.,-138.756);
uniform float spacing=1.412;
// The bigger town: beyond these places (metres from texel_origin) the samples lie further apart. One field, one march.
uniform vec3 core_from=vec3(-1.e6);
uniform vec3 core_to=vec3(1.e6);
uniform float core_wide=1.;
uniform float cloud_units=13.0;
uniform float body_size=1.;
uniform float field_tone=0.049;
uniform float entry_bias=0.039;
uniform float d_limit=15.;
uniform float packed_bias=128.;
uniform float layer_step=1.;
uniform float bank_growth=0.;   // only for the desktop picture
uniform float surface_pad=0.;
uniform float add_billow=1.;
uniform float cloud_shadow_step=1.;
uniform float floor_setback=.316;
uniform float calm_top=1.;
// The walked top (dev 26 December: "no depth perception on the ground in cloudsdale these mares look like they're floating").
uniform float floor_slope=.266;    // how fast the cloud thickens below its top, a metre
uniform float floor_firm=1.;       // .. and how much less of it one looks through, close by
uniform vec2 floor_wrap=vec2(.39,1.21); // .. between which depths it closes over what stands in it, metres
uniform float floor_relief=0.;     // light swells and blue hollows, 0 to 1
// The show draws its cloud streets with long curls that end in spirals. One tile is 26 m wide: r the line, g the soft shade inside it.
uniform sampler2D floor_swirls : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform float front_on=0.;
uniform sampler3D front_field : filter_linear, repeat_disable;
uniform vec3 front_anchor=vec3(0.);
uniform vec3 front_origin=vec3(0.);
uniform float front_spacing=1.;
uniform float front_limit=15.;
uniform float front_bias=128.;
uniform vec3 front_core_from=vec3(-1.e6);
uniform vec3 front_core_to=vec3(1.e6);
uniform float front_core_wide=1.;
// Close by the cloud closes over a foot within centimetres; from afar that drowned whole houses in white.
// Near the eye, resolve contact at the opaque pixel. Farther away
// fade it back into the cloud sample instead of switching on a ring.
float fine_contact(float metres){return 1.-smoothstep(96.,164.,metres);}
float wrap_end(vec3 at){return mix(floor_wrap.y,max(floor_wrap.y,1.21),smoothstep(45.,180.,distance(at,sky_eye)));}
float bank_sdf(vec3 uvw){
	return (packed_bias-textureLod(field,uvw,0.).r*255.)/(d_limit*body_size);
}
vec3 bank_uv(vec3 p){
	vec3 q=p-city_anchor-texel_origin;
	vec3 m=clamp(q,core_from,core_to);
	return (m/spacing+(q-m)/core_wide+.5)/vec3(textureSize(field,0));
}
// Where a sample stands, in metres from texel_origin.
vec3 bank_spot(vec3 i){
	vec3 m=clamp(i,core_from/spacing,core_to/spacing);
	return m*spacing+(i-m)*core_wide;
}
float bank_height(vec3 uvw){
	float tall=float(textureSize(field,0).y);
	vec3 v=vec3(0.,1.77/tall,0.);
	float at=(uvw.y*tall-.5)*spacing;
	float apart=at<core_from.y || at>core_to.y?core_wide:spacing;
	float flank=bank_sdf(uvw+v)-bank_sdf(uvw-v);
	return clamp(.521+.417*flank/max(3.54*apart/body_size,.1),.071,.96);
}
"""
const BANK_DENSITY:="""
	body=-1.;
	crease=1.;
	hl=0.;
	shade_z=sky_cloud_shape.z;
	vec3 uvw=bank_uv(p);
	if(any(greaterThan(abs(uvw-.5),vec3(.5))))return 0.;
	float sdf=bank_sdf(uvw);
	// Three noise bands of unit range add at most .1195 here.
	// The softened light probes and custom billow settings still
	// need the original wide guard band.
	float empty=widen>0. || cloud_billow!=0. || surface_pad!=0.?
		5.77+widen/field_tone:(entry_bias+.122)/field_tone;
	if(sdf>empty){body=-3.-max(.18,sdf-3.27);return 0.;}
	float far=distance(p,sky_eye);
	float h=bank_height(uvw);
	float hb=h;
	float near_detail=1.-smoothstep(cloud_detail_near,cloud_detail_far,far);
	vec3 q=city_anchor+(p-city_anchor)*cloud_units+vec3(sky_cloud_offset.x,0.,sky_cloud_offset.y);
	vec2 wq=q.xz*cloud_shape_scale*.18+cloud_seed;
	vec3 shape3=bc_local_shape()?bc_shape_at(p.xz,bc_cell_at(p.xz)):sky_cloud_shape;
	shade_z=shape3.z;
	float cluster=cloud_veil==0. ? .5 : textureLod(cloud_noise_even,vec3(wq*.31+vec2(.71,.23),.19),0.).r;
	vec3 sp=q*cloud_shape_scale+vec3(cloud_seed.x,0.,cloud_seed.y);
	float ev=bc_cloud_time*cloud_shape_scale;
	vec3 spa=sp-bc_evolve_a*ev;
	float n2=textureLod(cloud_noise_even,(sp-bc_evolve_b*ev)*2.7+vec3(.13),0.).r;
	float shape=textureLod(cloud_noise_even,spa,0.).r*.62+n2*.26+textureLod(cloud_noise_even,(sp-bc_evolve_c*ev)*7.3+vec3(.41),0.).r*.12;
	float d=entry_bias-field_tone*sdf+(shape-.5)*.239;
	d+=surface_pad*(smoothstep(.63,.91,h)-.5);
"""
const BANK_RAY:="""
	vec3 mn=city_anchor+texel_origin+bank_spot(vec3(-.5));
	vec3 mx=city_anchor+texel_origin+bank_spot(vec3(textureSize(field,0))-.5);
	vec3 rec=sign(rd+vec3(1.e-15))/max(abs(rd),vec3(1.e-8));
	vec3 a0=(mn-ro)*rec;
	vec3 a1=(mx-ro)*rec;
	vec3 e=min(a0,a1);
	vec3 x=max(a0,a1);
	float t0=max(from,max(e.x,max(e.y,e.z)));
	float t1=min(t_limit,min(x.x,min(x.y,x.z)));
	float leaves=min(x.x,min(x.y,x.z));
	span.z=leaves<=t0 || t_limit>leaves+1.?1.:0.;
	if (t1<=t0) return vec4(0.);
	float max_d=30000.;
	float far_from=1.e9;
	float dt_min=layer_step*.378;
	float dt_first=min(t1-t0,dt_min);
	// Use planes of the local field rather than equally spaced shells
	// around the camera. The major component keeps a bounded ray step.
	vec3 ar=abs(rd);
	vec3 major=ar.y>=max(ar.x,ar.z)?vec3(0.,sign(rd.y),0.):
		(ar.x>=ar.z?vec3(sign(rd.x),0.,0.):vec3(0.,0.,sign(rd.z)));
	float plane_step=layer_step*.273*min(1.,cloud_inside_step*1.29);
	float period=plane_step/max(dot(major,rd),.5);
	float first=fract(.5-dot(ro-city_anchor+rd*t0,major)/plane_step)*period;
	float t=t0+(first<t1-t0?first:dt_first*.5);
	bool fined=false;
	float light_at=-1.e9;
	float lit_depth=0.;
#ifdef BANK_RESOLVE_WRAP
	float before_wrap=-1.;
#endif
"""
const BANK_MARCH:="""
	// The support field has a very thin boundary. Find the actual
	// crossing, rather than snapping to the first positive noise sample.
	// The density field can become positive just outside the support.
	if(!fined && floor_firm>1. && body>0. && came>.05 && t<90.){
		float inside=bank_sdf(bank_uv(p))+floor_setback;
		if(inside<=0.){
			float lo=max(t-came,t0);
			float hi=t;
			float outside=bank_sdf(bank_uv(ro+rd*lo))+floor_setback;
			if(outside>0.){
				for(int k=0;k<5;k++){
					float m=mix(lo,hi,clamp(outside/max(outside-inside,1.e-5),.08,.92));
					float side=bank_sdf(bank_uv(ro+rd*m))+floor_setback;
					if(side<=0.){hi=m;inside=side;}else{lo=m;outside=side;}
				}
				hi=mix(lo,hi,clamp(outside/max(outside-inside,1.e-5),0.,1.));
			}else hi=lo;
			fined=true;
			came=.5*min(max(t1-hi,0.),plane_step);
			t=hi+min(came,.0123);
			continue;
		}
	}
	// Negative air samples carry a conservative distance estimate to skip empty sky.
	// Retain the short strides at the walked surface and in nearby wisps.
	float stride_base=layer_step*clamp(.273+t*.0039/body_size,.273,1.64);
	stride_base*=1.+bank_growth*smoothstep(36.,168.,t/body_size);
	float step_len=stride_base;
	if(body>0.) step_len*=min(1.,cloud_inside_step*1.29);
	else if(body<=-3.) step_len=max(step_len,(-3.-body)*body_size);
	else step_len=max(step_len,max(0.,(-.72*body/field_tone-1.287)*body_size));
	// An empty-space skip must land on the same grid as an adjacent
	// ray. The first solid surface starts its own sequence in world space.
	if(!fined && t<35.*body_size){
		step_len=max(1.,floor(step_len/period+.5))*period;
	}else if(fined){
		step_len=mix(plane_step,step_len,smoothstep(14.,48.,t));
	}
	step_len=min(step_len,t1-t+.5*min(step_len,dt_first));
	if(body>0.){
		if(span.x<0.) span.x=max(0.,t-min(came,stride_base));
		span.y=t+step_len;
		grows=mix(grows,vec3(t),greaterThan(vec3(trans),vec3(.75,.5,.25)));
	}
	came=step_len;
"""
# span: from where to where it met cloud (x below 0: nowhere); z 1: nothing beyond t_limit could change the layer; w: how
# far away what it shows is on average. grows: where a quarter, half and three quarters of what is behind were hidden (the
# last cloud met, if it never came to that).
const SEEN:="float seen = alpha > 0.0001 ? depth_sum / alpha : t0;"
const MARCH_OLD:="vec4 cloud_layer_march(vec3 ro, vec3 rd, vec3 sky_col, float time, float t_limit, float key_vis) {"
const MARCH_NEW:="vec4 bank_march(vec3 ro,vec3 rd,vec3 sky_col,float time,float t_limit,out vec4 span,out vec3 grows,float from) {\n\tconst float key_vis=1.;\n\tfloat came=1.e9;\n\tspan=vec4(-1.,0.,0.,0.);\n\tgrows=vec3(0.);"
const MARCH_ALSO:="vec4 cloud_layer_march(vec3 ro,vec3 rd,vec3 sky_col,float time,float t_limit,float key_vis) {\n\tvec4 span;\n\tvec3 grows;\n\treturn bank_march(ro,rd,sky_col,time,t_limit,span,grows,0.);\n}\n"
const BANK_FRONT:="""
// How far the eye sees before the great bank of the town closes the view. The small banks of single
// buildings are drawn after it, so without this a roof cloud would show through the street above it.
// Restrict the expensive occultation walk to rays that can touch
// this secondary bank before hitting an opaque surface.
float bank_end(vec3 ro,vec3 rd,float scene){
	vec3 offset=city_anchor+texel_origin-ro;
	vec3 inv=sign(rd+vec3(1.e-15))/max(abs(rd),vec3(1.e-8));
	vec3 lo=(offset+bank_spot(vec3(-.5)))*inv;
	vec3 hi=(offset+bank_spot(vec3(textureSize(field,0))-.5))*inv;
	vec3 e=min(lo,hi);
	vec3 x=max(lo,hi);
	float begin=max(0.,max(e.x,max(e.y,e.z)));
	float end=min(scene,min(x.x,min(x.y,x.z)));
	return end>begin?end:0.;
}
float town_front(vec3 ro,vec3 rd,float far,float scene){
	vec3 size=vec3(textureSize(front_field,0));
	float s=.35;
	// The farthest secondary bank is visible up to 430 m from its centre
	// with <50 m half-diagonal. Even the .55 m minimum stride spans that
	// interval in under 900 steps. Keep the ordinary early returns.
	for(int i=0;i<900;i++){
		if(s>=far)return scene;
		vec3 q=ro+rd*s-front_anchor-front_origin;
		vec3 m=clamp(q,front_core_from,front_core_to);
		float sd=(front_bias-textureLod(front_field,(m/front_spacing+(q-m)/front_core_wide+.5)/size,0.).r*255.)/front_limit;
		if(sd<-1.15)return s;
		s+=max(.55,sd*.92);
	}
	return scene;
}
"""
## Soft shadows on the cloud: under ponies, the player, lamps and benches. The cloud is drawn after everything and no light's
## shadow falls on it, so each gets an oval at its foot, in the world (the headset sees it as well). Only where cloud is under it.
const FEET:=16
const FLOOR_FEET:="""
uniform vec4 feet[16];       // where it stands (x, y, z) and how long half of it is
uniform vec4 feet_way[16];   // which way it is long (x, z), how wide half of it is, how dark
uniform int feet_many=0;
vec3 floor_feet(vec3 eye,vec3 rd,float scene){
	float dark=0.;
	vec3 under=vec3(0.);
	for(int i=0;i<feet_many;i++){
		float t=(feet[i].y-eye.y)/(abs(rd.y)>1.e-4?rd.y:1.e-4);
		if(t<=0. || scene<t*.985-.04)continue;   // (something stands before the floor here)
		vec2 d=eye.xz+rd.xz*t-feet[i].xz;
		vec2 w=feet_way[i].xy;
		float q=length(vec2(dot(d,w)/feet[i].w,dot(d,vec2(-w.y,w.x))/feet_way[i].z));
		float k=(1.-smoothstep(.30,1.30,q))*feet_way[i].w;
		if(k>dark){dark=k;under=feet[i].xyz;}
	}
	if(dark<.004)return vec3(1.);
	dark*=1.-smoothstep(.45,1.5,bank_sdf(bank_uv(under))*body_size);   // (in the air, or on a hard floor: none)
	return mix(vec3(1.),vec3(.40,.48,.74),dark);
}
"""
const BANK_FRAGMENT:="""
global uniform vec4 bc_refl;
void vertex() {
	POSITION=vec4(VERTEX.xy,.5,1.);
	if (bc_refl.x>0. && abs(CAMERA_POSITION_WORLD.y-bc_refl.z)<.01)POSITION=vec4(2.,2.,2.,1.);
	// (The light quad settles every pixel of the view the picture was made for. Any other camera marches.)
	if (small_on>.5 && small_rims>.5 && small_mine(CAMERA_POSITION_WORLD,INV_VIEW_MATRIX,PROJECTION_MATRIX,VIEWPORT_SIZE.x))POSITION=vec4(2.,2.,2.,1.);
}
void fragment() {
	if(PROJECTION_MATRIX[3][3]!=0.) discard;
	float depth=textureLod(bc_depth,SCREEN_UV,0.).r;
	vec4 view=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,max(depth,1.e-7),1.);
	view.xyz/=view.w;
	vec3 rd=normalize((INV_VIEW_MATRIX*vec4(view.xyz,0.)).xyz);
	float scene=depth>0.?length(view.xyz):1.e9;
	// (small_from takes the bare direction: a picture that was drawn for a step ahead would leave cloud out close by.)
	float from=small_on>.5 && distance(CAMERA_POSITION_WORLD,small_eye)<(small_warp>.5?.02:.06)?small_from(rd,scene):0.;
	if(from>=scene) discard;
	if(front_on>.5){
		float edge=bank_end(CAMERA_POSITION_WORLD,rd,scene);
		if(edge<=0.)discard;
		scene=town_front(CAMERA_POSITION_WORLD,rd,edge,scene);
	}
	vec4 span;
	vec3 grows;
	vec4 layer=bank_march(CAMERA_POSITION_WORLD,rd,bc_over_sky(rd),sky_time,scene,span,grows,from);
	if(layer.a<.002) discard;
	ALBEDO=bc_fog((layer.rgb+bc_over_air(rd))*exposure,rd);
	if(feet_many>0)ALBEDO*=floor_feet(CAMERA_POSITION_WORLD,rd,scene);
	ALPHA=layer.a;
}
"""
## How many pixels of the view one of the small picture covers, each way. (Three, and four on a large window, until
## 2026-12-27: with a second ray at every edge no pixel is marched in the view, so a bank one stands in was enlarged as
## coarsely as the far ones. --try=no_bank_fine brings that back.)
const SMALL_EACH:=2.38
const SMALL_EACH_WIDE:=3.
const SMALL_WAS:=3.
const SMALL_WAS_WIDE:=4.
## Marks what small_at() settled. Any number but 1: that is the outline's (shaders/post_outline_mask.gdshader).
const DONE:=201
const DONE_HEAD:="""shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, fog_disabled, shadows_disabled;
stencil_mode write, %d;
global uniform vec4 bc_refl;
uniform sampler2D bc_depth : hint_depth_texture, filter_nearest;
"""
const DONE_VERTEX:="""
void vertex() {
	POSITION=vec4(VERTEX.xy,.5,1.);
	if (bc_refl.x>0. && abs(CAMERA_POSITION_WORLD.y-bc_refl.z)<.01)POSITION=vec4(2.,2.,2.,1.);
}
"""
## The light quad's: only for the view its picture was made for (then the heavy one stays away: BANK_FRAGMENT).
const LIGHT_VERTEX:="""
// Draw only the part of the screen which can read a nonempty texel.
// When the old lens clamps an outer sample the same texel may serve
// any ray outside the picture. Keep the full quad in that case.
vec2 small_corner(vec2 corner,vec3 eye,mat4 view,mat4 lens){
	vec2 size=small_place.zw;
	if(any(lessThan(small_bounds.zw,vec2(0.))) || any(greaterThanEqual(small_bounds.xy,size)))return vec2(2.);
	if(any(lessThanEqual(small_bounds.xy,vec2(1.))) || any(greaterThanEqual(small_bounds.zw,size-2.)))return corner;
	if(lens[3][3]!=0. || lens[2][3]!=-1. || lens[0][3]!=0. || lens[1][3]!=0. || lens[0][1]!=0. || lens[1][0]!=0.)return corner;
	vec2 lo=((small_bounds.xy-1.)/size*2.-1.)*small_tan;
	vec2 hi=((small_bounds.zw+2.)/size*2.-1.)*small_tan;
	// small_project adds gone * trust / t to a unit vector. Its
	// length never exceeds .13, so the relative change when mapping
	// back from the old picture is at most .13/(1.-.13) < .15.
	float pad=.001;
	if(small_warp>.5 && distance(eye,small_eye)>.00001)pad+=.16*length(vec3(max(abs(lo),abs(hi)),1.));
	vec2 best=vec2(-1.);
	for(int i=0;i<4;i++){
		vec2 c=vec2((i&1)==0?lo.x:hi.x,(i&2)==0?lo.y:hi.y);
		vec3 ray=small_basis*vec3(c.x,-c.y,1.);
		vec4 clip=lens*(view*vec4(ray,0.));
		if(clip.w<=pad+.01)return corner;
		vec2 outside=corner*clip.xy+pad*(abs(vec2(lens[0][0],lens[1][1]))+abs(lens[2].xy));
		best=max(best,max(outside/(clip.w-pad),outside/(clip.w+pad)));
	}
	return corner*min(best+.003,vec2(1.));
}
void vertex() {
	POSITION=vec4(VERTEX.xy,.5,1.);
	if (bc_refl.x>0. && abs(CAMERA_POSITION_WORLD.y-bc_refl.z)<.01)POSITION=vec4(2.,2.,2.,1.);
	else if(small_rims>.5){
		if(!small_mine(CAMERA_POSITION_WORLD,INV_VIEW_MATRIX,PROJECTION_MATRIX,VIEWPORT_SIZE.x))POSITION=vec4(2.,2.,2.,1.);
		else POSITION.xy=small_corner(VERTEX.xy,CAMERA_POSITION_WORLD,VIEW_MATRIX,PROJECTION_MATRIX);
	}
}
"""
const DONE_FRAGMENT:="""
void fragment() {
	if(PROJECTION_MATRIX[3][3]!=0. || distance(CAMERA_POSITION_WORLD,small_eye)>=small_reach) discard;
	float depth=textureLod(bc_depth,SCREEN_UV,0.).r;
	vec4 view=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,max(depth,1.e-7),1.);
	view.xyz/=view.w;
	vec3 rd=normalize((INV_VIEW_MATRIX*vec4(view.xyz,0.)).xyz);
	vec4 layer;
	float scene=depth>0.?length(view.xyz):1.e9;
	vec3 to=rd;
	vec3 point=CAMERA_POSITION_WORLD+rd*scene;
	if(small_warp>.5)to=small_turn(CAMERA_POSITION_WORLD-small_eye,rd,scene);
	int way=small_at(to,scene,1./(PROJECTION_MATRIX[0][0]*VIEWPORT_SIZE.x),point,layer);
	if(way==2) discard;
	ALBEDO=layer.rgb;
	if(feet_many>0 && layer.a>.01)ALBEDO*=floor_feet(CAMERA_POSITION_WORLD,rd,scene);
	ALPHA=layer.a;
}
"""
const WIPE_FRAGMENT:="""
void fragment() {
	ALPHA=0.;
}
"""

## The banks were marched at full size: often hundreds of steps a pixel for smooth white cloud. Now each is marched at
## a third of the size, before the view is drawn, and the view reads that picture.
## A ray of the picture ends at the scene, as far as the last frame's depth shows it from here (small_scene). That
## may be out of date, so each texel also says for which depths it holds: the ray's own end, where it met cloud
## first and last, and whether anything behind it would change it. The pixel knows its true depth and takes the mix
## of the four rays round it only if they hold for that depth. A steep change in opacity or a partial
## match calls for a wider cubic footprint. At a moving edge with no match, small_guess checks nearby
## rays against the surface. With rims off the unresolvable pixels march again at full resolution.
## That asks for three quads a bank in the view: one wipes the marks of the bank before, a light one draws what the
## picture answers and marks those pixels in the stencil, and the heavy march is started only for the rest (rims off; with
## them the light one answers all). With both
## in one shader the card carried every thin rim in a group of its own that waited for its longest ray (harbour,
## RTX 4080 Super: 6.6 ms at full size, 3.2 with one quad, 1.9 with three).
const SMALL_READ:="""
uniform vec4 small_bounds=vec4(-1.e6,-1.e6,1.e6,1.e6);
uniform sampler2D small : filter_nearest, repeat_disable;
uniform float small_on=0.;
uniform vec3 small_eye=vec3(0.);
uniform mat3 small_basis=mat3(1.);
uniform vec2 small_tan=vec2(1.);
uniform vec4 small_place=vec4(0.,0.,1.,1.);   // this bank's part of the picture: from, size
uniform vec2 small_deep=vec2(0.);             // .. and the part that says where the rays ended
uniform float small_calm=.12;  // how far the four may be apart and still be mixed
uniform float small_fine=0.;   // half a pixel of the view it was made for
uniform float small_slide=1.;  // convert motion into the original three-pixel units
uniform float small_near=.002;
uniform float small_least=.2;
uniform float small_reach=.06; // metres the eye may be from where the picture was drawn
uniform float small_warp=0.;   // 1: a pixel looks up where its cloud stands in the picture, not its bare direction
uniform float small_in=3.5;    // .. how deep in the cloud lies what one sees of it, metres
uniform float small_rims=0.;   // 1: the picture has a second ray at every edge, and no pixel is marched in the view
uniform vec2 small_lens=vec2(1.);
// The view that the picture was made for (a photo or a mirror has another eye, lens or direction, or finer pixels).
bool small_mine(vec3 eye,mat4 view,mat4 lens,float across){
	return distance(eye,small_eye)<small_reach && 1./(lens[0][0]*across)>=small_fine && dot(-view[2].xyz,small_basis[2])>.86 && abs(lens[0][0]-small_lens.x)<.001*small_lens.x && abs(abs(lens[1][1])-small_lens.y)<.001*small_lens.y;
}
// near: no cloud before this. holds: from where to where a pixel's depth may lie for this ray to be right (x: exactly,
// z: with room for a wall or a street seen at a flat angle, which only a ray that ended on the scene gets), w: how far away
// what it shows is.
void small_open(vec4 v,float end,bool second,out vec3 c,out float a,out float near,out vec4 holds,out vec4 grows){
	if(end>60000.)end=1.e9;
	uint xy=packHalf2x16(v.xy);
	uint zw=packHalf2x16(v.zw);
	uvec4 w=uvec4(xy&65535u,xy>>16u,zw&65535u,zw>>16u);
	w=((w&uvec4(32767u))-uvec4(1024u))|((w&uvec4(32768u))>>uvec4(1u));
	uvec3 q=uvec3(w.x,w.y,w.z)&uvec3(2047u);
	c=second?vec3(q>>uvec3(3u))/255.:small_rims>.5?vec3(q>>uvec3(1u))/1023.:vec3(q)/2047.;
	grows=vec4(-1.);
	c*=c*8.;
	a=float((w.x>>11u)|((w.y>>11u)<<4u))/255.;
	uint from=(w.z>>11u)|((w.w&63u)<<4u);
	bool all_ways=(w.w&64u)!=0u;
	near=from==1023u?(all_ways?1.e9:end):from==0u?0.:.25*exp2(float(from)/64.);
	float far=.25*exp2(float(w.w>>7u)/16.);
	grows.w=end;
	holds=vec4(from==1023u?0.:min(end,far),(all_ways?1.e9:end)*1.07+.05,from==1023u?-1.:far<end?far:end*.93-.05,near);
	if(from==1023u)return;
	if(second){
		vec3 g=vec3(q&uvec3(7u));
		g.z=g.z<.5?0.:max(far-near,0.)*exp2((g.z-7.)*.8);
		g.y*=g.z/7.;
		g.x*=g.y/7.;
		grows.xyz=near+g;
		holds.w=grows.y;
		if(end<1.e8){   // (as in small_pick)
			holds.z=max(holds.z,end*.98-.03);
			if(!all_ways)holds.y=end*1.003+.1;
		}
		return;
	}
	float share=float((q.x&1u)|((q.y&1u)<<1u)|((q.z&1u)<<2u))/7.;
	holds.w+=small_rims>.5?share*share*max(far-near,0.):min(.5*max(holds.x-near,0.),small_in);
}
void small_texel(ivec2 at,out vec3 c,out float a,out float near,out vec4 holds){
	vec4 grows;
	small_open(texelFetch(small,at,0),texelFetch(small,at+ivec2(small_deep-small_place.xy),0).r,false,c,a,near,holds,grows);
}
// Whether a ray of the picture is right for a pixel of this depth.
bool small_fits(float scene,vec4 holds){
	return scene>=holds.z && scene<=holds.y;
}
// The ray of the two at a texel that is right for this depth. (Beside an edge the second went on to what is behind it.)
void small_pick(ivec2 at,float scene,out vec3 c,out float a,out float near,out vec4 holds,out vec4 grows){
	vec3 end=texelFetch(small,at+ivec2(small_deep-small_place.xy),0).rgb;
	small_open(texelFetch(small,at,0),end.x,false,c,a,near,holds,grows);
	if(small_rims<.5)return;
	// (An end that was worked out, not seen: just before it may be the street over the cloud, and behind it more cloud.)
	if(end.z>.5 && end.x<6.e4){
		holds.z=max(holds.z,end.x*.98-.03);
		holds.y=min(holds.y,end.x*1.003+.1);
	}
	if(end.y<=0. || small_fits(scene,holds))return;
	vec3 c2; float a2; float near2; vec4 holds2; vec4 grows2;
	small_open(texelFetch(small,at+ivec2(0,int(small_place.w)),0),end.y,true,c2,a2,near2,holds2,grows2);
	// (If neither is: the one that went on past this depth, or else the farther one.)
	if(!small_fits(scene,holds2) && (holds.y>=scene || holds2.y<=holds.y))return;
	c=c2; a=a2; near=near2; holds=holds2; grows=grows2;
}
vec2 small_spot(vec3 rd){
	vec3 v=rd*small_basis;
	return (vec2(v.x,-v.y)/max(v.z,.01)/small_tan*.5+.5)*small_place.zw-.5;
}
// A ray starting inside fog can have an optical depth closer than the eye
// displacement. Projecting that point into the old view can reverse the ray
// and leave a hole (the second pass expects the picture to settle it). Only
// translate reliable depths; turn with the camera at the eye itself.
vec3 small_project(vec3 gone,vec3 rd,float t,float dd){
	float trust=smoothstep(4.*dd,64.*dd,t*t);
	return normalize(gone*trust+rd*t);
}
// The eye is a step from where the picture was drawn. In which direction did the picture see what this pixel shows? That
// hangs on how far it is: the cloud there, or the scene where no cloud is before it. scene comes back as seen from there.
vec3 small_turn(vec3 gone,vec3 rd,inout float scene){
	float dd=dot(gone,gone);
	if(dd<1.e-8)return rd;
	float b=dot(rd,gone);
	float full=scene;
	if(scene<1.e8)scene=sqrt(max(scene*scene+2.*b*scene+dd,0.));
	float t=min(full,1.e6);
	vec3 to=small_project(gone,rd,t,dd);
	// The ray's actual endpoint must still follow a nearby wall or railing.
	// Only temper the estimated depth when this endpoint hardly moves.
	vec2 fixed_ray=small_spot(rd);
	float open_air=1.-smoothstep(.15,1.2,small_slide*length(small_spot(to)-fixed_ray));
	ivec2 previous=ivec2(-1);
	for(int i=0;i<3;i++){
		vec3 c; float a; float near; vec4 holds; vec4 grows;
		ivec2 at=clamp(ivec2(floor(small_spot(to)+.5)),ivec2(0),ivec2(small_place.zw)-1)+ivec2(small_place.xy);
		// Scene depth stays fixed. The same address selects the same ray
		// and repeats the exact projection already held in to.
		if(i>0 && all(equal(at,previous)))break;
		previous=at;
		vec2 texel=vec2(at)-small_place.xy;
		float n=scene;
		if(all(greaterThanEqual(texel,small_bounds.xy)) && all(lessThanEqual(texel,small_bounds.zw))){
			small_pick(at,scene,c,a,near,holds,grows);
			if(near<0.)break;
			n=min(near>=scene?scene:max(holds.w,near),scene);
		}
		float was=t;
		t=min(full,max(sqrt(max(b*b-dd+n*n,0.))-b,.05));
		to=small_project(gone,rd,t,dd);
		// One nearest texel can be dense and its neighbour empty. A large
		// correction can then jump back and forth across the same silhouette.
		// Fade before it crosses that footprint. small_at still interpolates
		// all four colours and opacities and tests the original scene depth.
		if(open_air>0.){
			float slide=small_slide*length(small_spot(to)-fixed_ray);
			float hold=open_air*smoothstep(.15,1.2,slide);
			if(hold>=1.)to=rd;
			else if(hold>0.)to=normalize(mix(to,rd,hold));
		}
		if(abs(1./t-1./was)*dd<1.e-7)break;
	}
	return dot(to,small_basis[2])<.01?rd:to;
}
// About what a ray of the picture would have met had it ended at this depth. (Cloud closes the view round where it is seen.)
float small_cut(float scene,float a,float near,vec4 holds,vec4 grows){
	if(scene<=near)return 0.;
	if(scene>=holds.x)return a;
	if(grows.z>=0.){
		vec4 from=vec4(max(near,min(grows.x*.985,2.*grows.x-grows.y)),grows.xyz);   // (near lies a step before the cloud)
		vec4 part=clamp((vec4(scene)-from)/max(vec4(grows.xyz,holds.x)-from,vec4(.01)),vec4(0.),vec4(1.));
		return min(a,dot(part,vec4(.25,.25,.25,max(a-.75,0.))));
	}
	vec2 in_it=(vec2(scene,holds.x)-near)/max(holds.w-near,.02);
	in_it=1.-exp(-1.1*in_it*in_it*in_it);
	return a*min(in_it.x/max(in_it.y,1.e-4),1.);
}
// The same, but a ray that ended just behind this depth stood on the same wall or street, and counts whole. (A street at a flat
// angle: each ray enters the cloud on it a little later than the one below, so to cut one short left bright streaks.)
float small_part(float scene,float a,float near,vec4 holds,vec4 grows){
	float cut=smoothstep(1.02,1.04,grows.w/scene);
	return cut<=0.?a:mix(a,small_cut(scene,a,near,holds,grows),cut);
}
float small_round_it(vec3 point,float scene,float down){
	if(scene>=1.e8)return 0.;
	float body; float crease;
	cloud_density_at(point,0.,false,false,body,crease);
	if(body<=0.)return 0.;
	float wrap=(1.-exp(-body*cloud_wrap))*smoothstep(floor_wrap.x,wrap_end(point),-bank_sdf(bank_uv(point)));
	return 1.-pow(1.-wrap,mix(1.,1.8,smoothstep(0.,.15,-down)));
}
// As small_pick, but a ray that ended a little before or behind this depth goes first. Returns how well it fits (0 to 1).
// (At the rim of a wall in cloud the depth changes fast from pixel to pixel: every ray on the wall ended a bit too early, and
// those that went past it, cut short, know little of the cloud before it. The rim came out as a dark, ragged line.)
float small_by(ivec2 at,float scene,out vec3 c,out float a,out float near,out vec4 holds,out vec4 grows){
	small_pick(at,scene,c,a,near,holds,grows);
	float off=abs(grows.w-scene);
	float other=texelFetch(small,at+ivec2(small_deep-small_place.xy),0).g;
	if(other>0. && abs(other-scene)<min(off,.05*scene)){
		small_open(texelFetch(small,at+ivec2(0,int(small_place.w)),0),other,true,c,a,near,holds,grows);
		off=abs(other-scene);
	}
	off/=.02*scene+.05;
	return 1./(1.+off*off);
}
// No ray round the pixel is right for it: the nearest ones, best those that ended about there, or else went farther.
vec4 small_guess(ivec2 at,vec2 f,float scene,vec3 point,float down){
	vec4 sum=vec4(0.);
	vec4 tone=vec4(0.);
	float all=0.;
	for(int i=0;i<16;i++){
		ivec2 o=ivec2(i&3,i>>2)-1;
		ivec2 q=at+o;
		if(min(q.x,q.y)<0 || q.x>=int(small_place.z) || q.y>=int(small_place.w))continue;
		vec3 c; float a; float near; vec4 holds; vec4 grows;
		float close=small_by(q+ivec2(small_place.xy),scene,c,a,near,holds,grows);
		if(scene<1.e8 && near>scene+max(.1,.012*scene))a=0.;
		vec2 off=vec2(o)-f;
		float k=exp(-dot(off,off)*1.4)*((holds.y>=scene?.02:1.e-4)+close)+1.e-9;
		tone+=vec4(c,1.)*a*k;
		a=small_part(scene,a,near,holds,grows);
		sum+=vec4(c*a,a)*k;
		all+=k;
	}
	// Cloud lies round what stands in it on every side (the march adds that at its end, "wrap"): a ray that went past it
	// knows nothing of that, and a roof or a post in the cloud came out bare. It hangs on this one point alone.
	float round_it=small_round_it(point,scene,down);
	// Not one of them did: something that moves by itself was here (a pony). Then the nearest farther out. (Or none met cloud,
	// and it needs its colour.)
	for(int i=0;i<24 && (all<.001 || (tone.a<=0. && round_it>.004));i++){
		float turn=float(i)*.7854;
		ivec2 q=at+ivec2(vec2(cos(turn),sin(turn))*exp2(float(i>>3)+1.6));
		if(min(q.x,q.y)<0 || q.x>=int(small_place.z) || q.y>=int(small_place.w))continue;
		vec3 c; float a; float near; vec4 holds; vec4 grows;
		small_pick(q+ivec2(small_place.xy),scene,c,a,near,holds,grows);
		if(tone.a<=0.)tone=vec4(c,1.)*a;
		if(all>=.001 || holds.y<scene)continue;
		a=small_cut(scene,a,near,holds,grows);
		sum=vec4(c*a,a);
		all=1.;
	}
	sum/=max(all,.001);
	if(tone.a>0.){
		sum.rgb+=tone.rgb/tone.a*(1.-sum.a)*round_it;
		sum.a+=(1.-sum.a)*round_it;
	}
	return vec4(sum.rgb/max(sum.a,1.e-5),sum.a);
}
// A positive cubic kernel softens a one-ray change in opacity without ringing.
// The texture contains bit fields. Filter decoded, premultiplied values only,
// accepting the same depth interval as the centre four rays.
vec4 small_kernel(float x){
	float y=1.-x;
	return vec4(y*y*y,4.-6.*x*x+3.*x*x*x,4.-6.*y*y+3.*y*y*y,x*x*x)/6.;
}
vec4 small_rim(ivec2 spot,vec2 f,float scene,vec4 weight,vec4 a,vec3 c0,vec3 c1,vec3 c2,vec3 c3){
	vec4 x=small_kernel(f.x);
	vec4 y=small_kernel(f.y);
	vec4 k=weight*x.yzyz*y.yyzz;
	float norm=dot(k,vec4(1.));
	k*=a;
	vec4 total=vec4(c0*k.x+c1*k.y+c2*k.z+c3*k.w,dot(k,vec4(1.)));
	for(int i=0;i<12;i++){
		// Outer ring of the 4 by 4 footprint. Do not cross the bank's atlas tile.
		ivec2 j=i<8?ivec2(i&3,(i>>2)*3):ivec2((i&1)*3,1+((i-8)>>1));
		ivec2 q=spot+j-1;
		float tap=x[j.x]*y[j.y];
		if(tap<.0001 || min(q.x,q.y)<0 || q.x>=int(small_place.z) || q.y>=int(small_place.w))continue;
		vec3 colour; float alpha; float near; vec4 holds; vec4 grows;
		small_pick(q+ivec2(small_place.xy),scene,colour,alpha,near,holds,grows);
		if(!small_fits(scene,holds))continue;
		if(holds.y<1.e8){
			float miss=(grows.w-scene)/(2.*(small_near*scene+.01));
			tap/=1.+miss*miss;
		}
		alpha=small_part(scene,alpha,near,holds,grows);
		total+=vec4(colour,1.)*(alpha*tap);
		norm+=tap;
	}
	return total/max(norm,1.e-8);
}
// 0: no cloud before the scene here. 1: layer. 2: march.
int small_at(vec3 rd,float scene,float pixel,vec3 point,out vec4 layer){
	layer=vec4(0.);
	vec3 v=rd*small_basis;
	vec2 size=small_place.zw;
	if(v.z<.01 || pixel<small_fine)return 2;
	vec2 p=(vec2(v.x,-v.y)/v.z/small_tan*.5+.5)*size-.5;
	bool all_of=small_rims>.5;
	if(all_of)p=clamp(p,vec2(0.),size-1.001);   // (something close at the side of the view: the edge is near enough)
	ivec2 at=ivec2(floor(p));
	if(min(at.x,at.y)<0 || at.x+1>=int(size.x) || at.y+1>=int(size.y))return 2;
	// Test the four actual neighbouring rays, after the motion warp
	// and edge clamp. Only a completely clear block bypasses small_pick.
	if(any(lessThan(vec2(at)+1.,small_bounds.xy)) || any(greaterThan(vec2(at),small_bounds.zw)))return 0;
	vec2 f=p-vec2(at);
	ivec2 spot=at;
	at+=ivec2(small_place.xy);
	vec3 c0; vec3 c1; vec3 c2; vec3 c3;
	vec4 a;
	vec4 near;
	vec4 h0; vec4 h1; vec4 h2; vec4 h3;
	vec4 g0; vec4 g1; vec4 g2; vec4 g3;
	bool open_sky=false;
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
	// No cloud in front or behind, for every ray this pixel can read.
	// small_pack stores 1023 for absent near, 1 for complete and 0 for
	// far. These give half word 1024 + 63 + 64. A real span with its six
	// high near bits set starts above 13 km and cannot have far <= .25 m.
	// The depth picture can overrule a completed ray at a hidden edge.
	vec2 texels=vec2(textureSize(small,0));
	vec2 corner=vec2(at)+vec2(1.);
	if(scene<=1.e9 && all(equal(textureGather(small,corner/texels,3),vec4(unpackHalf2x16(1151u).x)))){
		vec2 hidden_at=(corner+small_deep-small_place.xy)/texels;
		if(small_rims<.5 || all(lessThanEqual(textureGather(small,hidden_at,2),vec4(.5))))return 0;
	}
	// Distant sky with no occluder in any of the four neighbouring depth samples.
	// The first layer always fits at 1e9. If every span is absent the ordinary
	// near test returns 0. Otherwise all four weights survive and no ray is cut.
	bool infinite=all_of && scene==1.e9 && small_near>=0. && small_near<.5;
	vec2 ends_at=(vec2(spot)+vec2(1.)+small_deep)/vec2(textureSize(small,0));
	open_sky=infinite && all(greaterThan(textureGather(small,ends_at,0),vec4(6.e4)));
#endif
	vec4 use=vec4(1.);
	vec4 weight=vec4(1.);
	vec4 k=vec4((1.-f.x)*(1.-f.y),f.x*(1.-f.y),(1.-f.x)*f.y,f.x*f.y);
	float sum=k.x+k.y+k.z+k.w;
	if(open_sky){
		small_open(texelFetch(small,at,0),1.e9,false,c0,a.x,near.x,h0,g0);
		small_open(texelFetch(small,at+ivec2(1,0),0),1.e9,false,c1,a.y,near.y,h1,g1);
		small_open(texelFetch(small,at+ivec2(0,1),0),1.e9,false,c2,a.z,near.z,h2,g2);
		small_open(texelFetch(small,at+ivec2(1,1),0),1.e9,false,c3,a.w,near.w,h3,g3);
		if(all(equal(near,vec4(1.e9))))return 0;
	}else{
		small_pick(at,scene,c0,a.x,near.x,h0,g0);
		small_pick(at+ivec2(1,0),scene,c1,a.y,near.y,h1,g1);
		small_pick(at+ivec2(0,1),scene,c2,a.z,near.z,h2,g2);
		small_pick(at+ivec2(1,1),scene,c3,a.w,near.w,h3,g3);
		float slack=small_near*scene+.01;
		if(scene<=min(min(near.x,near.y),min(near.z,near.w))+slack)return 0;
		vec4 lo=vec4(h0.x,h1.x,h2.x,h3.x);
		vec4 ends=vec4(g0.w,g1.w,g2.w,g3.w);
		vec4 hi=mix(ends,vec4(1.e9),step(vec4(1.e8),vec4(h0.y,h1.y,h2.y,h3.y)));
		// Rays that ended on something else (the railing beside this pixel) do not count.
		use=step(vec4(h0.z,h1.z,h2.z,h3.z),vec4(scene))*step(vec4(scene),vec4(h0.y,h1.y,h2.y,h3.y));
		k*=use;
		sum=k.x+k.y+k.z+k.w;
		if(sum<(all_of?.02:small_least)){
			if(!all_of)return 2;
			layer=small_guess(spot,f,scene,point,rd.y);
			return 1;
		}
		// The rest ended round this depth, not all before or all behind it.
		vec4 lows=mix(vec4(1.e9),lo,use);
		vec4 highs=hi*use;
		if(scene+slack<min(min(lows.x,lows.y),min(lows.z,lows.w)) || scene-slack>max(max(highs.x,highs.y),max(highs.z,highs.w))){
			if(!all_of)return 2;
			layer=small_guess(spot,f,scene,point,rd.y);
			return 1;
		}
		if(all_of){
			// (The nearer a ray ended to this depth the more it knows: a railing before cloud vanished among the rays beside it. Beside
			// the nearest one, so that the rows of a street at a flat angle still blend.)
			vec4 miss=abs(hi-scene)*(1.-step(vec4(1.e8),hi))/(2.*slack);
			weight=use/(1.+miss*miss);
			k*=weight;
			// (A ray that went on behind this pixel: only what it had met up to here counts.)
			a=vec4(small_part(scene,a.x,near.x,h0,g0),small_part(scene,a.y,near.y,h1,g1),small_part(scene,a.z,near.z,h2,g2),small_part(scene,a.w,near.w,h3,g3));
			sum=k.x+k.y+k.z+k.w;
		}
	}
	const vec3 grey=vec3(.3,.55,.15);
	vec4 b=sqrt(vec4(dot(c0,grey),dot(c1,grey),dot(c2,grey),dot(c3,grey))*a);
	vec4 a_low=mix(vec4(9.),a,use);
	vec4 b_low=mix(vec4(9.),b,use);
	a*=use;
	b*=use;
	float rough=max(max(max(a.x,a.y),max(a.z,a.w))-min(min(a_low.x,a_low.y),min(a_low.z,a_low.w)),max(max(b.x,b.y),max(b.z,b.w))-min(min(b_low.x,b_low.y),min(b_low.z,b_low.w)));
	if(!all_of && rough>small_calm)return 2;
	k*=a/sum;
	layer.a=k.x+k.y+k.z+k.w;
	layer.rgb=c0*k.x+c1*k.y+c2*k.z+c3*k.w;
	if(all_of){
		float rim=smoothstep(.045,.20,rough);
		if(any(lessThan(use,vec4(.5))))rim=max(rim,smoothstep(.002,.06,layer.a));
		// Do not smooth away detail when all four samples stand on
		// a solid surface rather than either side of its silhouette.
		if(scene<1.e8 && all(greaterThan(use,vec4(.5))))rim*=.33;
		if(rim>0.)layer=mix(layer,small_rim(spot,f,scene,weight,a,c0,c1,c2,c3),rim);
	}
	layer.rgb/=max(layer.a,1.e-5);
	float fine=fine_contact(scene);
	if(floor_firm>1. && fine>0. && layer.a>.00001 && layer.a<.998){
		if(-bank_sdf(bank_uv(point))>floor_wrap.x){
			// The small buffer already includes (1-fine) of the wrap.
			// Apply only the remaining coverage, in transmittance space.
			float w=small_round_it(point,scene,rd.y);
			layer.a+=(1.-layer.a)*fine*w/max(1.-(1.-fine)*w,1.e-5);
		}
	}
	return 1;
}
"""
const SMALL_FROM:="""
// Before this there is no cloud on any of the four rays round the pixel's. (1e9: on none of them, up to where they end.)
float small_from(vec3 rd,float scene){
	vec3 v=rd*small_basis;
	if(v.z<.01)return 0.;
	ivec2 at=ivec2(floor((vec2(v.x,-v.y)/v.z/small_tan*.5+.5)*small_place.zw-.5));
	if(min(at.x,at.y)<0 || at.x+1>=int(small_place.z) || at.y+1>=int(small_place.w))return 0.;
	at+=ivec2(small_place.xy);
	float first=1.e9;
	for(int i=0;i<4;i++){
		vec3 c; float a; float near; vec4 holds;
		small_texel(at+ivec2(i&1,i>>1),c,a,near,holds);
		first=min(first,near);
	}
	return max(first*.98-2.*body_size,0.);
}
"""
const SMALL_HEAD:="""shader_type canvas_item;
render_mode unshaded, blend_disabled;
uniform float small_each=3.;
#define BANK_RESOLVE_WRAP
"""
# Where the scene ends a ray of the picture, by the depth that the last frame left (metres straight ahead of its camera).
const SMALL_SCENE:="""
uniform vec4 small_bounds=vec4(-1.e6,-1.e6,1.e6,1.e6);
uniform vec3 small_eye=vec3(0.);
uniform mat3 small_basis=mat3(1.);
uniform vec2 small_tan=vec2(1.);
uniform vec4 small_place=vec4(0.,0.,1.,1.);
uniform sampler2D small_ahead : filter_nearest, repeat_disable;
uniform vec3 small_was_eye=vec3(0.);
uniform mat3 small_was_basis=mat3(1.);
uniform vec2 small_was_lens=vec2(1.);
uniform float small_sky=1.e9;
uniform float small_two=0.;   // 1: a second ray at every edge, drawn below the first ones
uniform float small_stray=0.; // metres the eye may go before the next picture
vec3 small_ray(vec2 at){
	at=(at-small_place.xy)/small_place.zw*2.-1.;
	return normalize(small_basis*vec3(at.x*small_tan.x,-at.y*small_tan.y,1.));
}
// (As coarse as the picture keeps it: the pixel must know the very end that was marched to.)
float small_round(float t){
	t=unpackHalf2x16(packHalf2x16(vec2(min(t,60000.),0.))).x;
	return t>=60000.?1.e9:t;
}
float small_shown(vec2 at){
	return texelFetch(small_ahead,clamp(ivec2(at),ivec2(0),textureSize(small_ahead,0)-1),0).r;
}
// What stands behind a thing that the last frame showed at `at`, `ahead` metres off: how far this ray goes to it. 0: nothing.
// As the eye goes a near thing slides over what is behind it, along a line in the picture. On both sides of the thing that
// line is followed to the first farther one. A ray, a wall and a street are all straight along it in one over the depth: so
// where they meet behind the thing is known, though no frame saw it. (The depth beside the thing alone was some
// centimetres too deep for a street: the ray then went through the paving, into the cloud below.)
float small_behind(vec3 from,vec3 to,vec2 at,float ahead){
	if(to.z<.01)return 0.;
	vec2 size=vec2(textureSize(small_ahead,0));
	vec3 by=from+to*max((ahead-from.z)/to.z,.01);   // (here the ray passes the near thing; far off it comes to `way`)
	vec2 start=(vec2(by.x,-by.y)/max(by.z,.01)*small_was_lens*.5+.5)*size;
	vec2 way=(vec2(to.x,-to.y)/to.z*small_was_lens*.5+.5)*size-start;
	float far=length(way);
	way=far>.05?way/far:vec2(1.,0.);
	float slide=clamp(small_stray*small_was_lens.x*.5*size.x/max(ahead,.2),small_each*2.4,170.)*.2;
	for(int i=1;i<=5;i++){
		float found=0.;
		for(int k=0;k<2;k++){
			float side=k==0?1.:-1.;
			vec2 one=floor(at+way*side*slide*float(i))+.5;
			float z=small_shown(one);
			if(z<ahead*1.07+.05)continue;
			if(z>small_sky)return 1.e9;
			vec2 two=floor(one+way*side*16.)+.5;
			float z2=small_shown(two);
			float u=dot(one-start,way);
			float slope=abs(z2/z-1.)<.3 && all(greaterThan(two,vec2(0.))) && all(lessThan(two,size))?(1./z2-1./z)/(dot(two-start,way)-u):0.;
			float meet=far>.05?clamp((1./ahead-1./z+slope*u)/max(slope+1./(ahead*far),1.e-7),0.,far):0.;
			float over=1./z+slope*(meet-u);
			if(over*ahead<.98 && over>0.)z=1./over;
			found=max(found,z);
		}
		if(found>0.)return max((found-min(found*.03,.08)-from.z)/to.z,.01);   // (a little too near does no harm)
	}
	return 0.;
}
// at: where the last frame showed it. x below 0: nowhere. hidden: it stands behind something close, not seen in the last frame.
float small_scene(vec3 rd,out vec2 at,out bool hidden){
	vec3 from=(small_eye-small_was_eye)*small_was_basis;
	vec3 to=rd*small_was_basis;
	vec3 p=to;
	vec2 size=vec2(textureSize(small_ahead,0));
	float t=1.e9;
	at=vec2(-1.);
	hidden=false;
	bool found=small_two<.5;
	float nearest=1.e9;
	vec2 before=vec2(0.);
	for(int i=0;i<4;i++){
		if(p.z<.01)return 1.e9;
		vec2 uv=(vec2(p.x,-p.y)/p.z*small_was_lens*.5+.5)*size;
		// (Just outside the last view its rim goes on, a better guess than the open sky.)
		if(small_two>.5 && all(lessThan(abs(uv-size*.5),size*.5+48.)))uv=clamp(uv,vec2(.5),size-.5);
		if(min(uv.x,uv.y)<0. || uv.x>=size.x || uv.y>=size.y)return 1.e9;
		at=uv;
		float ahead=texelFetch(small_ahead,ivec2(uv),0).r;
		if(ahead<nearest){nearest=ahead;before=uv;}
		if(ahead>small_sky)return 1.e9;
		float was=t;
		t=max((ahead-from.z)/max(to.z,.01),0.);
		if(abs(t-was)<.05*t)found=true;
		if(abs(t-was)<.0005*t)break;
		p=from+to*t;
	}
	if(found)return small_round(t);
	// (To and fro between two depths: this ray passes behind something close, where the last frame did not see.)
	hidden=true;
	at=before;
	t=small_behind(from,to,before,nearest);
	return t>0.?small_round(t):1.e9;
}
// Where the second ray ends: at what stands behind an edge, or at the nearest if nothing is farther. 0: no edge here.
float small_other(vec3 rd,float scene,vec2 at,bool hidden){
	if(at.x<0.)return 0.;
	// (Behind something close may come anything, up to the sky.)
	if(hidden)return scene<1.e8?1.e9:0.;
	vec3 from=(small_eye-small_was_eye)*small_was_basis;
	vec3 to=rd*small_was_basis;
	float along=max(to.z,.01);
	float least=1.e9;
	float most=0.;
	for(int i=0;i<8;i++){
		float turn=float(i)*.7854+.39;
		float ahead=small_shown(at+vec2(cos(turn),sin(turn))*small_each*1.6);
		float t=ahead>small_sky?1.e9:max((ahead-from.z)/along,.01);
		least=min(least,t);
		most=max(most,t);
	}
	if(scene<1.e8 && (most>scene*1.03+.02 || least<scene*.97-.02)){
		float behind=small_behind(from,to,at,from.z+to.z*scene);
		if(behind>scene)return small_round(behind);
	}
	if(most>scene*1.07+.05)return small_round(most);
	if(least<scene*.9-.05)return small_round(least);
	return 0.;
}
"""
const SMALL_DEEP:="""
void fragment(){
	vec3 rd=small_ray(FRAGCOORD.xy);
	vec2 at;
	bool hidden;
	float scene=small_scene(rd,at,hidden);
	COLOR=vec4(min(scene,65000.),small_two>.5?min(small_other(rd,scene,at,hidden),65000.):0.,hidden?1.:0.,1.);
}
"""
const SMALL_TAIL:="""
// Fifteen bits in each half float (1024 up: never a value that a card may flush or call no number).
vec4 small_pack(vec3 c,float a,vec4 span,vec3 grows,bool second){
	c=sqrt(clamp(c/8.,vec3(0.),vec3(1.)));
	uvec3 q=uvec3(c*2047.+.5);
	if(second){   // (rays that go on behind an edge: a bit less colour, and how the cloud grows along the way)
		vec3 g=max(min(grows,vec3(span.y))-max(span.x,0.),vec3(0.));
		vec3 of=clamp(vec3(g.x/max(g.y,.01),g.y/max(g.z,.01),g.z/max(span.y-max(span.x,0.),.01)),vec3(0.),vec3(1.));
		q=(uvec3(c*255.+.5)<<uvec3(3u))|uvec3(vec3(of.xy*7.,clamp(7.+log2(max(of.z,1.e-4))/.8,0.,7.))+.5);
	}else if(small_two>.5){   // (the last bit of each colour says how deep in the cloud lies what one sees of it)
		uint share=uint(sqrt(clamp((span.w-span.x)/max(span.y-span.x,.01),0.,1.))*7.+.5);
		q=(uvec3(c*1023.+.5)<<uvec3(1u))|uvec3(share&1u,(share>>1u)&1u,share>>2u);
	}
	uint o=uint(clamp(a,0.,1.)*255.+.5);
	uint near=span.x<0.?1023u:uint(clamp(floor(log2(max(span.x,.25)*4.)*64.),0.,1022.));
	uint far=uint(clamp(ceil(log2(max(span.y,.25)*4.)*16.),0.,255.));
	uvec4 w=uvec4(q.x|((o&15u)<<11u),q.y|((o>>4u)<<11u),q.z|((near&15u)<<11u),(near>>4u)|(span.z>.5?64u:0u)|(far<<7u));
	w=((w&uvec4(16383u))+uvec4(1024u))|((w&uvec4(16384u))<<uvec4(1u));
	return vec4(unpackHalf2x16(w.x|(w.y<<16u)),unpackHalf2x16(w.z|(w.w<<16u)));
}
vec4 small_march(vec3 rd,float scene,bool second){
	float town=1.e9;
	bool beside=false;
	if(front_on>.5){
		float edge=bank_end(small_eye,rd,scene);
		beside=edge<=0.;
		if(!beside)town=town_front(small_eye,rd,edge,scene);
	}
	vec4 span=vec4(-1.,0.,1.,0.);
	vec3 grows=vec3(0.);
	vec4 layer=vec4(0.);
	if(!beside)layer=bank_march(small_eye,rd,bc_over_sky(rd),sky_time,min(scene,town),span,grows,0.);
	if(layer.a>.9985)span.z=1.;
	float end=min(scene,town);
	if(layer.a>0. && end<1.e8 && (span.x<0. || span.y>end-2.)){
		// (Cloud wraps round what ends the ray, also where the ray met none before.)
		span.x=span.x<0.?max(end-1.,0.):span.x;
		span.y=max(span.y,end);
	}
	if(town<scene){   // (the town's cloud ends the ray: whatever stands behind it changes nothing)
		span.z=1.;
		if(layer.a>0.)span.y=max(span.y,town);
	}
	return small_pack(bc_fog((layer.rgb+bc_over_air(rd))*exposure,rd),layer.a,span,grows,second);
}
void fragment(){
	vec2 at=FRAGCOORD.xy;
	bool second=at.y>=small_place.y+small_place.w;
	if(second)at.y-=small_place.w;
	vec2 texel=at-small_place.xy-.5;
	if(any(lessThan(texel,small_bounds.xy)) || any(greaterThan(texel,small_bounds.zw))){
		COLOR=small_pack(vec3(0.),0.,vec4(-1.,0.,1.,0.),vec3(0.),second);
	}else{
		vec3 rd=small_ray(at);
		vec2 was;
		bool hidden;
		float scene=small_scene(rd,was,hidden);
		if(second)scene=small_other(rd,scene,was,hidden);
		COLOR=second && scene<=0.?vec4(0.):small_march(rd,scene,second);
	}
}
"""

## True for the cloud code that bank_code() can work on.
static func knows(src:String)->bool:
	for token:String in ["cloud_noise_even","float cloud_density_hz(","float dome_w =","body = d;","float wrap = 1.0 - exp(-be * cloud_wrap);",MARCH_OLD,"vec3 to_sun;","int max_steps =","float crease;","float d = cloud_density_hz(p, time, true, true, 0.0, body, crease, d_h, d_z);","if (d > 0.001)","uniform float bc_swept =","bc_over_air(",SEEN]:
		if not src.contains(token):return false
	return true

func attach(scene:Node3D,world_sky:Node,clouds:Node)->bool:
	detach()
	if not is_instance_valid(scene) or not is_instance_valid(world_sky) or not is_instance_valid(clouds):return false
	if not (clouds.has_method("_sync") and clouds.has_method("_lights") and clouds.has_method("_fog")):return false
	var overlays:Variant=clouds.get("_overlays")
	if not overlays is Dictionary or not overlays.has(world_sky):return false
	control=overlays[world_sky] as MeshInstance3D
	if not is_instance_valid(control) or control.mesh==null:return false
	material_source=control.material_override as ShaderMaterial
	if material_source==null or material_source.shader==null:return false
	detail=clouds.get("_detail") as Texture3D
	if detail==null:return false
	if not knows(material_source.shader.code):return false
	sky=world_sky
	weather_owner=clouds
	var layers:Array=[]
	var art:Array[Node3D]=[]
	if scene.has_meta("cloud_layers"):art.append(scene)
	for child in scene.find_children("*","Node3D",true,false):
		if child.has_meta("cloud_layers"):art.append(child)
	for obj:Node3D in art:
		for info in obj.get_meta("cloud_layers",[]):
			layers.append(info)
			anchors.append(obj)
	if layers.is_empty() or layers.size()>6:
		detach()
		return false
	for desc:Dictionary in layers:
		var row:Array=desc.calibration
		var a:Array=desc.origin
		var b:Array=desc.shape
		var origin:=Vector3(a[0],a[1],a[2])
		var low:=SHAPE.spot_of(desc,-.5*Vector3.ONE)
		var high:=SHAPE.spot_of(desc,Vector3(b[0],b[1],b[2])-.5*Vector3.ONE)
		var mn:=origin+low
		var mx:=origin+high
		centres.append(origin+(low+high)*.5)
		_volumes.append(AABB(mn,mx-mn))
		ranges.append(float(row[3]))
		bank=MeshInstance3D.new()
		bank.mesh=control.mesh
		var prepared:=fog_material(desc)
		if prepared==null:
			bank.free()
			detach()
			return false
		bank.material_override=prepared
		bank.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bank.gi_mode=GeometryInstance3D.GI_MODE_DISABLED
		bank.custom_aabb=control.custom_aabb
		bank.extra_cull_margin=control.extra_cull_margin
		sky.add_child(bank)
		fields.append(bank)
		var mat:ShaderMaterial=bank.material_override
		var size:float=row[1]
		if size<.25:
			_local_fields.append(fields.size()-1)
			_local_bounds.append(AABB(mn,mx-mn).grow(WARP_EYE))
			_local_limits.append(size*.2)
			_local_cells.append(near_samples.get(str(row[0])))
		mat.set_shader_parameter("body_size",size)
		mat.set_shader_parameter("cloud_units",13./size)
		mat.set_shader_parameter("layer_step",size*float(row[2]))
		mat.set_shader_parameter("entry_bias",.051 if size==1. else .063)
		mat.set_shader_parameter("cloud_shadow_step",1.)
		mat.set_shader_parameter("floor_setback",.36 if size>.9 else .103)
		if size>.9:
			# The town's streets: feet stand .37 to .43 m under the edge of the field, so there the surface is.
			mat.set_shader_parameter("floor_slope",3.)
			mat.set_shader_parameter("floor_firm",60.)
			mat.set_shader_parameter("floor_relief",1.)
			mat.set_shader_parameter("floor_swirls",preload("res://world/cloudsdale/swirls.res"))
			mat.set_shader_parameter("floor_wrap",Vector2(.40,.60))
		if size<.181:mat.set_shader_parameter("field_tone",.068)
		mat.render_priority=120+fields.size()

		town=anchors[fields.size()-1]
		bank.visible=false
		apply_weather(true)
		if mat.get_shader_parameter("cloud_noise_even")==null:
			detach()
			return false
	for i in layers.size():
		if str(layers[i].calibration[0])=="Town":front=i
	for i in fields.size():
		if front<0 or i==front:continue
		var from:ShaderMaterial=fields[front].material_override
		var to:ShaderMaterial=fields[i].material_override
		for pair:Array in [["front_field","field"],["front_origin","texel_origin"],["front_spacing","spacing"],["front_limit","d_limit"],["front_bias","packed_bias"],["front_core_from","core_from"],["front_core_to","core_to"],["front_core_wide","core_wide"]]:to.set_shader_parameter(pair[0],from.get_shader_parameter(pair[1]))
		to.set_shader_parameter("front_anchor",anchors[front].global_position)
		to.set_shader_parameter("front_on",1.)
	_make_small()
	return true

# Keep camera position, bounds and the depth compositor on every frame.
# The banks all share the same slow weather, except for lightning.
var _bank_weather_at := 0
var _bank_weather_hour := -1.
var _weather_was_flashing := false

func sync(camera:Camera3D)->bool:
	if not is_instance_valid(sky) or not is_instance_valid(weather_owner) or not is_instance_valid(control) or control.material_override!=material_source:
		detach()
		return false
	if not is_instance_valid(camera) or not camera.is_inside_tree():return false
	var now:=Time.get_ticks_usec()
	var clock:=sky.get_node_or_null(^"/root/TimeOfDay")
	var hour:=float(clock.get("day")) * 24.0 + float(clock.get("hours")) if clock!=null else 0.
	var flash:bool=weather_owner.has_method(&"_flashing") and weather_owner.call(&"_flashing")==true
	var refresh:bool=now>=_bank_weather_at or absf(hour-_bank_weather_hour)>=.01 or camera!=_eye \
		or flash or _weather_was_flashing or camera.get_viewport().use_xr or is_instance_valid(VIEW.xr_viewport)
	_weather_was_flashing=flash
	if refresh:
		_bank_weather_at=now+41667
		_bank_weather_hour=hour
	_eye=camera
	for i in fields.size():
		bank=fields[i]
		town=anchors[i]
		if not is_instance_valid(town) or not is_instance_valid(bank) or not town.is_inside_tree():
			detach()
			return false
		var showing:=bank.visible
		bank.visible=town.is_visible_in_tree() and camera.global_position.distance_squared_to(town.to_global(centres[i]))<ranges[i]*ranges[i]
		if bank.visible:
			if refresh or not showing:
				apply_weather(false)
			else:
				(bank.material_override as ShaderMaterial).set_shader_parameter("city_anchor",town.global_position)
			if front>=0 and i!=front:bank.material_override.set_shader_parameter("front_anchor",anchors[front].global_position)
	_stand(camera)
	return true

## Who and what stands on the town's cloud near the eye. The list is made anew three times a second, the places each frame.
const FEET_FAR:=55.
var _standing:Array[Node3D]=[]
var _still:Array=[]           # lamps and benches of the town: [place, half length, half width, way]
var _still_of:Node3D
var _next_look:=0
func _stand(camera:Camera3D)->void:
	if front<0 or front>=fields.size() or not is_instance_valid(fields[front]):return
	var at:=PackedVector4Array()
	var way:=PackedVector4Array()
	if fields[front].visible:
		var eye:=camera.global_position
		var now:=Time.get_ticks_msec()
		if now>=_next_look:
			_next_look=now+330
			_look_round(eye)
		for one:Node3D in _standing:
			if at.size()>=FEET:break
			if not is_instance_valid(one) or not one.is_inside_tree() or not one.is_visible_in_tree():continue
			var p:=one.get_global_transform_interpolated()
			var ahead:=Vector2(p.basis.z.x,p.basis.z.z).normalized()
			var pony:=one.is_in_group("ai_characters")
			var near:=1.-smoothstep(FEET_FAR*.6,FEET_FAR,p.origin.distance_to(eye))
			at.append(Vector4(p.origin.x,p.origin.y,p.origin.z,.62 if pony else .34))
			way.append(Vector4(ahead.x,ahead.y,.36 if pony else .30,.80*near))
		for row:Array in _still_near:
			if at.size()>=FEET:break
			var p:Vector3=row[0]
			at.append(Vector4(p.x,p.y,p.z,row[1]))
			way.append(Vector4(row[3].x,row[3].y,row[2],.55*(1.-smoothstep(FEET_FAR*.6,FEET_FAR,p.distance_to(eye)))))
	var many:=at.size()
	at.resize(FEET)
	way.resize(FEET)
	var mats:Array[ShaderMaterial]=[fields[front].material_override]
	if front<small_done.size() and is_instance_valid(small_done[front]):mats.append(small_done[front].material_override as ShaderMaterial)
	for mat:ShaderMaterial in mats:
		if many==0 and int(mat.get_shader_parameter(&"feet_many") if mat.get_shader_parameter(&"feet_many")!=null else 0)==0:continue
		mat.set_shader_parameter(&"feet",at)
		mat.set_shader_parameter(&"feet_way",way)
		mat.set_shader_parameter(&"feet_many",many)

var _still_near:Array=[]
func _look_round(eye:Vector3)->void:
	var tree:=sky.get_tree()
	var found:Array[Node3D]=[]
	for one:Node in tree.get_nodes_in_group("ai_characters"):
		if one is Node3D and (one as Node3D).global_position.distance_squared_to(eye)<FEET_FAR*FEET_FAR:found.append(one)
	found.sort_custom(func(a:Node3D,b:Node3D)->bool:return a.global_position.distance_squared_to(eye)<b.global_position.distance_squared_to(eye))
	_standing=found.slice(0,FEET-3)
	var game:=tree.current_scene
	var player:Variant=game.get("player") if game!=null else null
	if player is Node3D and is_instance_valid(player):_standing.push_front(player)
	var town_:=anchors[front]
	if _still_of!=town_:
		_still_of=town_
		_still=_find_still(town_)
	_still_near=_still.filter(func(row:Array)->bool:return (row[0] as Vector3).distance_squared_to(eye)<FEET_FAR*FEET_FAR)
	# (Many stand deep in the cloud: their shade belongs on its top, beside them. Looked for once for each.)
	var left:=6
	for row:Array in _still_near:
		if left<=0 or row[4]:continue
		left-=1
		row[4]=true
		row[0]=_top_beside(row[0],maxf(row[1],row[2])+.3,row[5])
	_still_near=_still_near.filter(func(row:Array)->bool:return row[4] and is_finite((row[0] as Vector3).y))
	_still_near.sort_custom(func(a:Array,b:Array)->bool:return (a[0] as Vector3).distance_squared_to(eye)<(b[0] as Vector3).distance_squared_to(eye))

func _top_beside(at:Vector3,off:float,top:float)->Vector3:
	var space:=anchors[front].get_world_3d().direct_space_state
	var low:=INF
	for i:int in 4:
		var spot:=at+Vector3([off,-off,0.,0.][i],0.,[0.,0.,off,-off][i])
		var hit:=space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(spot.x,top+.2,spot.z),Vector3(spot.x,at.y-1.5,spot.z)))
		if not hit.is_empty():low=minf(low,hit.position.y)
	return Vector3(at.x,low if is_finite(low) else NAN,at.z)

## Lamps, benches, tubs: loose pieces of the town, small on the ground. Measured once, from their boxes.
func _find_still(from:Node3D)->Array:
	var out:=[]
	for one:Node in from.find_children("*","MeshInstance3D",true,false):
		var piece:=one as MeshInstance3D
		if piece.mesh==null:continue
		var box:=piece.global_transform*piece.get_aabb()
		if box.size.x>3.2 or box.size.z>3.2 or box.size.y<.35 or maxf(box.size.x,box.size.z)<.25:continue
		var mid:=box.get_center()
		var tall:=box.size.y>2.2   # (a lamp: its foot is thinner than its arm)
		out.append([Vector3(mid.x,box.position.y,mid.z),.42 if tall else box.size.x*.62+.12,.42 if tall else box.size.z*.62+.12,Vector2(1.,0.),false,box.end.y])
	return out

func detach()->void:
	if RenderingServer.frame_pre_draw.is_connected(_draw_small):RenderingServer.frame_pre_draw.disconnect(_draw_small)
	if is_instance_valid(small_view):small_view.queue_free()
	small_view=null
	_wear(null)
	if _ahead!=null:_ahead.call(&"close")
	_ahead=null
	_worn=null
	_was=[]
	small_rects.clear()
	small_drawn.clear()
	small_mats.clear()
	for obj:MeshInstance3D in small_done+small_wipe:
		if is_instance_valid(obj):obj.queue_free()
	small_done.clear()
	small_wipe.clear()
	small_shared=null
	_given=[]
	_bank_weather_at=0
	_bank_weather_hour=-1.
	_weather_was_flashing=false
	_stood=[]
	_kept=[]
	_bank_light.clear()
	_bank_flash=false
	_bank_camera=0
	_bank_close=false
	_eye=null
	for obj in fields:
		if is_instance_valid(obj):
			obj.visible=false
			obj.queue_free()
	fields.clear()
	front=-1
	centres.clear()
	_volumes.clear()
	anchors.clear()
	ranges.clear()
	_local_fields.clear()
	_local_bounds.clear()
	_local_limits.clear()
	_local_cells.clear()
	shared=null
	material_source=null
	control=null
	detail=null
	bank=null
	weather_owner=null
	sky=null
	town=null

func splice(src:String,start:String,finish:String,body:String)->String:
	var a:=src.find(start)
	var b:=src.find(finish,a+1)
	assert(a>=0 and b>a, "Check Better Clouds material boundaries "+start+" .. "+finish)
	return src.left(a)+body+src.substr(b)

func bank_code()->String:
	var s:String=material_source.shader.code
	assert(s.contains("cloud_noise_even") and s.count("float cloud_density_hz(")==1)
	s=s.insert(s.find("float cloud_density_hz("),BANK_DECL)
	var density:=s.find("float cloud_density_hz(")
	s=s.left(s.find("{",density)+1)+BANK_DENSITY+s.substr(s.find("float dome_w =",density))
	assert(s.count("body = d;")==1 and s.count("float wrap = 1.0 - exp(-be * cloud_wrap);")==1)
	s=s.replace("body = d;", """
	// Where a broad, upward-facing bank supports a street, the visible density
	// cannot fill the free air above that walking level. This also prevents
	// opaque forefaces from picking up the sky's terrain wrap at close range.
	float calm=calm_top*(1.-smoothstep(54.,157.,far))*smoothstep(.578,.796,h);
	calm*=smoothstep(.036,.143,body_size);
	float damp_edge=mix(.0,.279,1.-smoothstep(.29,.77,body_size));
	float street=clamp((-floor_setback-sdf)*floor_slope + damp_edge*.348,-.223,.37);
	// A walked crest keeps a quiet top, with the same fine noise as the surrounding banks.
	d=mix(d,street+(shape-.5)*.052,calm);
	float lintel=smoothstep(.26,.84,body_size);
	float shelter=(1.-smoothstep(21.,142.,far))*lintel*smoothstep(.65,.883,h);
	hb=mix(hb,.597+.385*shape,shelter);
	crease=min(crease,1.-shelter*(.423+.245*(1.-shape)));
	body=d;
	""")
	if true_air:
		# The soft field from before the street's own shape keeps the true distance.
		assert(s.count("float calm=calm_top*")==1 and s.count("*(1.-shape)));\n	body=d;")==1)
		s=s.replace("float calm=calm_top*","float open_air=d;\n	float calm=calm_top*")
		s=s.replace("*(1.-shape)));\n	body=d;","*(1.-shape)));\n	body=d>0.?d:min(-.0001,max(d,open_air));")
	s=s.replace("float wrap = 1.0 - exp(-be * cloud_wrap);", """
#ifdef BANK_RESOLVE_WRAP
	// Adjacent samples on a pitched roof can end half a metre apart.
	// Keep the volume and reconstruct its contact with the roof later.
	if(floor_firm>1. && fine_contact(t_limit)>0.)before_wrap=trans;
#endif
	float threshold=bank_sdf(bank_uv(pe));
	float wrap=(1.0-exp(-be*cloud_wrap))*smoothstep(floor_wrap.x,wrap_end(pe),-threshold);
	""")
	s=s.replace("* cloud_billow *","* cloud_billow * add_billow *")
	s=s.replace("float cv = (1.0 - crease) * cloud_crevice * crease_view;","""float cv = (1.0 - crease) * cloud_crevice * crease_view;
			// Recover the underside light that a free-floating cloud receives from clear sky.
			// On a broad, supporting crest close to the eye the overhead sky fills that space.
			float contact=smoothstep(.221,.73,body_size)*(1.-smoothstep(14.,109.,t))*smoothstep(.51,.82,h);
			vec3 coat=textureLod(cloud_noise_even,(p-city_anchor)*.0317+vec3(.617,.042,.143),0.).rgb;
			cv=max(cv,contact*(.258+.385*smoothstep(.253,.826,coat.x)));
			sun_term*=mix(1.,.75+.236*coat.x,contact);
			// Swells and hollows some metres across, so that the eye finds the floor. Two sizes, one drawn edge between them.
			float ground=smoothstep(.221,.73,body_size)*(1.-smoothstep(45.,190.,t))*smoothstep(.51,.82,h);
			float hollow=0.;
			vec3 drawn=vec3(1.);
			if(floor_relief>0. && ground>.01){
				vec2 on=(p.xz-city_anchor.xz);
				float swell=textureLod(cloud_noise_even,vec3(on*.052,.37),0.).r*.66+textureLod(cloud_noise_even,vec3(on.yx*.171,.71),0.).r*.34;
				hollow=(1.-smoothstep(.40,.53,swell))*ground*floor_relief;
				// (a pixel's footprint on the floor, in texels of the drawing: no derivatives inside a march)
				vec2 curl=textureLod(floor_swirls,on/26.,log2(max(t*.0475/sqrt(abs(rd.y)+.02),1.))).rg*ground*floor_relief*(1.-smoothstep(40.,130.,t));
				drawn=mix(vec3(1.),vec3(.70,.82,1.),curl.g)*mix(vec3(1.),vec3(.46,.68,.97),curl.r);
			}
			""")
	s=s.replace("vec3 lit = sun_term + amb;","vec3 lit = (sun_term*town_sun + amb)*mix(vec3(1.),vec3(.60,.69,.90),hollow)*drawn;")
	# Store colour including contact light, but leave that last opacity
	# for the actual opaque surface, at the resolution of the player's view.
	s=s.replace("return vec4(col, alpha);","""
#ifdef BANK_RESOLVE_WRAP
	if(before_wrap>=0. && alpha>0.){
		float volume_alpha=1.-pow(before_wrap,cover_k);
		alpha=max(1./255.,mix(alpha,volume_alpha,fine_contact(t_limit)));
	}
#endif
	return vec4(col, alpha);""")
	s=s.replace("float absorb = d * step_len * 0.009","float absorb = d * step_len * mix(1.,floor_firm,ground) * 0.009")
	s=s.replace("cloud_detail_blur * cloud_detail_scale * 64.0","cloud_detail_blur * cloud_detail_scale * 64.0 * cloud_units")
	# Along a dense ray the next few sun chords are nearly the same.
	# Keep a fresh first sample on every puff. Limit reuse to one
	# neighbouring pair in the fine near field.
	s=s.replace("float od = cloud_sun_depth(p, to_sun, time) *", """
				if (t-light_at>min(1.42*body_size,step_len*1.45) || body<.034) {
					lit_depth=cloud_sun_depth(p,to_sun,time);
					light_at=t;
				}
				float od = lit_depth *""")
	s=s.replace("p + to_sun * at,","p + to_sun * at * cloud_shadow_step / cloud_units,")
	var ray:=s.find("vec4 cloud_layer_march(")
	s=s.left(s.find("{",ray)+1)+BANK_RAY+s.substr(s.find("vec3 to_sun;",ray))
	# A grazing ray used to stop after 185 samples even in clear air, leaving
	# holes through the far side of the bank. At the smallest supported inside
	# step (.25), the growing strides cross the largest shipped diagonal in
	# 2769 iterations. Keep a safety bound and still exit on opacity or t1.
	s=splice(s,"int max_steps =","float crease;","int max_steps=3072; float body; ")
	var next:=s.find("float d = cloud_density_hz(p, time, true, true, 0.0, body, crease, d_h, d_z);",ray)
	assert(next>0)
	s=s.left(s.find(";",next)+1)+BANK_MARCH+s.substr(s.find("if (d > 0.001)",next))
	s=s.replace("d * step_len * 0.009","d * step_len * cloud_units * 0.009").replace("prev_body = body;","").replace("dt_prev = step_len;","")
	s=s.replace("float he = clamp((pe.y - cloud_base - cloud_city_rise(pe.xz)) / cloud_thickness - (cloud_base_broad > 0.0 ? cloud_base_lift(pe) : 0.0), 0.0, 1.0);","float he = bank_height(bank_uv(pe));")
	var seen:=s.find(SEEN,ray)
	assert(seen>0)
	s=s.insert(seen+SEEN.length(),"\n\tspan.w=seen;")
	s=s.insert(s.find("\n}\n",ray)+3,MARCH_ALSO).replace(MARCH_OLD,MARCH_NEW)
	# The 1.x sky mask and lifted-floor test belong to the sky overlay alone.
	# A street bank sits below the lifted floor and reads its own foreground depth.
	var end:=s.find("uniform float bc_swept =")
	var mask:=s.find("uniform sampler2D bc_mask :",ray)
	if mask>s.find("bc_over_air(") and mask<end:end=mask
	assert(end>ray and s.find("bc_over_air(")<end)
	s=s.left(end)+BANK_FRONT+SMALL_READ+SMALL_FROM+FLOOR_FEET+BANK_FRAGMENT
	var modes:=s.find(";",s.find("render_mode"))+1
	s=s.insert(modes,"\nstencil_mode read, compare_not_equal, %d;"%DONE)
	return _own_look(s)

## The city's cloud keeps a shape and an inner colour of its own. The sky's clouds are drawn as loose round puffs
## (sky_controller.gd SHOW_PUFFS); those values ate metres deep into the banks, and the city lay in fog. Under names of
## their own nothing of the sky writes over them.
const OWN_LOOK:={"cloud_erosion":".70","cloud_billow":"0.","cloud_billow_mode":"0.","cloud_warp":".45","cloud_top_warp":".45","cloud_edge_softness":".08","cloud_top_softness":".05",
	"cloud_crevice":".60","cloud_crevice_tint":"vec3(.62,.75,1.04)","cloud_inner_tint":"vec3(1.30,1.35,1.68)","cloud_under_light":"2.1"}
static func _own_look(s:String)->String:
	for name:String in OWN_LOOK:
		var own:="town_"+name.trim_prefix("cloud_")
		s=RegEx.create_from_string("\\b"+name+"\\b").sub(s,own,true)
		s=RegEx.create_from_string("(uniform \\w+ "+own+"\\b[^=;]*)(=[^;]*)?;").sub(s,"$1= "+OWN_LOOK[name]+";")
	# Tops in the sun whiter than the shaded sides, so that the puffs stand out.
	return s.insert(s.find("\n",s.find("global uniform"))+1,"uniform float town_sun = 1.75;\n")

## The shader of the small picture, from bank_code(): the same march for every third pixel.
static func small_code(whole:String)->String:
	if whole.count(SMALL_READ)!=1:return ""
	# The floor drawing must use the pixel footprint of the bank march.
	var cloud:=_cloud(whole).replace("t*.0475/sqrt(","t*.0475*small_each/sqrt(")
	return SMALL_HEAD+cloud+SMALL_SCENE+SMALL_TAIL

## What bank_code() knows of the clouds, without the view's own part.
static func _cloud(whole:String)->String:
	var lines:=PackedStringArray()
	for line:String in whole.left(whole.find(SMALL_READ)).substr(whole.find("global uniform")).split("\n"):
		if not line.contains("hint_depth_texture"):lines.append(line)
	return "\n".join(lines)

## The light quad reads the picture, and asks how dense the cloud is at a point (small_round_it).
static func light_code(whole:String)->String:return DONE_HEAD%DONE+_cloud(whole)+SMALL_READ+FLOOR_FEET+LIGHT_VERTEX+DONE_FRAGMENT
static func wipe_code()->String:return DONE_HEAD%0+DONE_VERTEX+WIPE_FRAGMENT

func new_shader(code:String)->Shader:
	var made:=Shader.new()
	made.code=code
	return made

func _make_small()->void:
	if RenderingServer.get_current_rendering_method()!="forward_plus":return   # (elsewhere a picture has too few bits)
	var code:=small_code(shared.code)
	if code.is_empty():return
	const AHEAD:="res://mods/better_clouds/reflect_depth.gd"
	if not ResourceLoader.exists(AHEAD):return
	_ahead=(load(AHEAD) as GDScript).new()
	_ahead.access_resolved_depth=true
	_shared_depth=_ahead.has_method(&"wear")
	small_shared=new_shader(code)
	var light:=new_shader(light_code(shared.code))
	var wipe:=new_shader(wipe_code())
	var names:Array[StringName]=[]
	_weather.clear()
	for u:Dictionary in small_shared.get_shader_uniform_list():
		var name:=StringName(u.name)
		if str(name).begins_with("small_"):continue
		names.append(name)
		if not BANK_DECL.contains(" "+str(name)+"=") and not BANK_DECL.contains(" "+str(name)+" :"):_weather.append(name)
	if names.is_empty():return
	small_view=SubViewport.new()
	small_view.name="CloudBanksSmall"
	small_view.disable_3d=true
	small_view.use_hdr_2d=true
	small_view.transparent_bg=true
	small_view.gui_disable_input=true
	small_view.size=Vector2i(64,64)
	small_view.render_target_update_mode=SubViewport.UPDATE_DISABLED
	for drawn:MeshInstance3D in fields:
		var from:ShaderMaterial=drawn.material_override
		var mat:=ShaderMaterial.new()
		mat.shader=small_shared
		for name:StringName in names:
			var value:Variant=from.get_shader_parameter(name)
			if value!=null:mat.set_shader_parameter(name,value)
		var rect:=ColorRect.new()
		rect.material=mat
		rect.visible=false
		small_view.add_child(rect)
		small_rects.append(rect)
		small_drawn.append(false)
		mat.set_shader_parameter(&"small_ahead",_ahead.get(&"texture"))
		small_mats.append(mat)
		small_wipe.append(_quad(drawn,wipe,-20.))
		small_done.append(_quad(drawn,light,-10.))
		var deep_in:Variant=from.get_shader_parameter(&"body_size")
		var done:=small_done.back().material_override as ShaderMaterial
		done.set_shader_parameter(&"small_in",3.5*(float(deep_in) if deep_in!=null else 1.))
		for name:StringName in names:
			var value:Variant=from.get_shader_parameter(name)
			if value!=null:done.set_shader_parameter(name,value)
	small_deep=ColorRect.new()
	var deep:=ShaderMaterial.new()
	deep.shader=new_shader(SMALL_HEAD+SMALL_SCENE+SMALL_DEEP)
	deep.set_shader_parameter(&"small_ahead",_ahead.get(&"texture"))
	small_deep.material=deep
	small_view.add_child(small_deep)
	sky.add_child(small_view)
	for drawn:MeshInstance3D in fields+small_done:(drawn.material_override as ShaderMaterial).set_shader_parameter(&"small",small_view.get_texture())
	RenderingServer.frame_pre_draw.connect(_draw_small)

## A second quad for a bank, drawn just before it.
func _quad(of:MeshInstance3D,code:Shader,before:float)->MeshInstance3D:
	var made:=MeshInstance3D.new()
	made.mesh=of.mesh
	made.cast_shadow=of.cast_shadow
	made.gi_mode=of.gi_mode
	made.custom_aabb=of.custom_aabb
	made.extra_cull_margin=of.extra_cull_margin
	made.sorting_offset=before
	made.visible=false
	var mat:=ShaderMaterial.new()
	mat.shader=code
	mat.render_priority=of.material_override.render_priority
	made.material_override=mat
	sky.add_child(made)
	return made

func _give(mat:ShaderMaterial,name:StringName,value:Variant)->void:
	if mat.get_shader_parameter(name)!=value:mat.set_shader_parameter(name,value)

# Inside a building's bank, the usual 25 cm prediction can cross the
# whole visible layer. A picture from the other side cannot be repaired
# by shifting rays. Bound the reuse by the local scale instead.
func _eye_limit(eye:Vector3)->float:
	var limit:=WARP_EYE
	for i in _local_fields.size():
		var id:=_local_fields[i]
		if not is_instance_valid(fields[id]) or not fields[id].visible or not is_instance_valid(anchors[id]):continue
		var at:=eye-anchors[id].global_position
		if not _local_bounds[i].has_point(at):continue
		var volume:NearVolume=_local_cells[i]
		if volume==null or volume.close(at):limit=minf(limit,_local_limits[i])
	return limit

## Bounds in texel centres in the picture's own camera. The eye and axes
## may lead the displayed camera. Always clip after reprojection, never
## against where the player was when selecting the banks.
func _screen_bounds(index:int,eye:Vector3,axes:Basis,wide:Vector2,size:Vector2i)->Vector4:
	var full:=Vector4(-1.,-1.,size.x,size.y)
	if index>=_volumes.size() or not wide.is_finite() or minf(wide.x,wide.y)<=0.:return full
	if absf(axes.x.dot(axes.y))+absf(axes.y.dot(axes.z))+absf(axes.z.dot(axes.x))>.00001:return full
	var field:=_volumes[index]
	var origin:=anchors[index].global_position-eye
	var low:=Vector2.INF
	var high:=-Vector2.INF
	var screen:=Vector2(size)*.5
	var behind:=0
	for i in 8:
		var p:Vector3=(field.get_endpoint(i)+origin)*axes
		# An eye inside or a box crossing the eye plane gets all pixels.
		if p.z<-.05:
			behind+=1
			continue
		if p.z<=.05:return full
		var at:=(Vector2(p.x,-p.y)/p.z/wide+Vector2.ONE)*screen-Vector2.ONE*.5
		low=low.min(at)
		high=high.max(at)
	if behind==8:return Vector4(-8.,-8.,-4.,-4.)
	if behind>0:return full
	# Outward rounding and a border for CPU/GPU differences. All
	# remaining texels still get a correctly packed empty primary AND
	# secondary ray, including those consulted when guessing a rim.
	low=low.floor()-Vector2.ONE*3.
	high=high.ceil()+Vector2.ONE*3.
	return Vector4(low.x,low.y,high.x,high.y)

## Just before each frame is drawn: the camera stands where it will be drawn from.
func _draw_small()->void:
	var view:Viewport=null
	if small_on and is_instance_valid(sky) and is_instance_valid(_eye) and _eye.is_inside_tree() and _eye.projection==Camera3D.PROJECTION_PERSPECTIVE:view=_eye.get_viewport()
	# (A headset has two eyes: there the banks are marched as before.)
	if view!=null and (view.use_xr or is_instance_valid(VIEW.xr_viewport)):view=null
	if view!=null and not fields.any(func(drawn:MeshInstance3D)->bool:return is_instance_valid(drawn) and drawn.is_visible_in_tree()):view=null
	var size:=Vector2i.ZERO
	var axes:Basis
	var eye:Vector3
	var wide:Vector2
	var lens:Projection
	var fine:=0.
	var asked:=false
	var edge:=(WARP_EDGE if fine_banks else WARP_EDGE_WAS) if warp else KEEP_EDGE
	var rows:=2 if rims else 1
	if view!=null:
		var full:=(Vector2(view.get_texture().get_size())*view.scaling_3d_scale).floor().max(Vector2(16.,16.))
		var at:=_eye.get_global_transform_interpolated()
		lens=_eye.get_camera_projection()
		# Keep at least the original density on smaller screens and in magnified views.
		var large:=full.x>=2560. and full.y>=1440. and lens.y.y<=1.9 and rims
		_small_stride=(SMALL_EACH_WIDE if large else SMALL_EACH) if fine_banks else (SMALL_WAS_WIDE if large else SMALL_WAS)
		size=Vector2i((full/float(_small_stride)).ceil())+Vector2i(edge,edge)*2
		eye=at.origin
		axes=Basis(at.basis.x.normalized(),at.basis.y.normalized(),-at.basis.z.normalized())
		wide=Vector2(size)*float(_small_stride)/full/Vector2(lens.x.x,lens.y.y)
		fine=.9/(lens.x.x*full.x)
	if not is_instance_valid(small_view):return
	_wear(_eye if view!=null else null)
	# (No depth to end the rays by: then the pictures cost more than they save.)
	if view!=null and (_worn_by==null or not bool(_ahead.get(&"ready")) or _was.is_empty()):view=null
	# Only this viewport's camera needs the sky slice staggered. The sky can
	# run first during pre-draw, so keep this signal through cached frames.
	var step_camera:=_eye.get_instance_id() if view!=null and with_steps else 0
	if small_view.get_meta(&"_cloud_step_camera",0)!=step_camera:small_view.set_meta(&"_cloud_step_camera",step_camera)
	var whole:=Vector2i(size.x,size.y*(fields.size()*rows+1))
	# An unchanged eye needs no local volume query, even on a turn.
	var allowed:=WARP_EYE
	if view!=null and warp:
		var still:bool=not _kept.is_empty() and not _stood.is_empty() and eye==_kept[0] and eye==_stood[0] and _going.is_zero_approx()
		allowed=float(_kept[6]) if still else _eye_limit(eye)
	if _keeps(view!=null and small_view.size==whole,eye,axes,Vector2(lens.x.x,lens.y.y),fine,allowed):
		_leave_depth(eye,axes,lens)
		if small_view.render_target_update_mode!=SubViewport.UPDATE_DISABLED:small_view.render_target_update_mode=SubViewport.UPDATE_DISABLED
		return
	var deep:=Vector2(0.,size.y*fields.size()*rows)
	var at_eye:=eye
	var at_axes:=axes
	var stray:=0.   # .. and the eye
	if view!=null and warp and with_steps:
		# Drawn for the middle of its use, as far as the view then still has the picture's edge round it.
		var lead:=0. if _walks() else clampf((1./maxf(Engine.physics_ticks_per_second,1.)-_plain)*.5,0.,.02)
		var room:=float(_small_stride*(edge-2))*2.2*fine/(1.+1./(lens.x.x*lens.x.x))
		# The predicted source can lie in the fog even if this eye is
		# just outside it. Bound both ends before accepting the lead.
		var shift:=(_going*lead).limit_length(allowed*.6)
		if not shift.is_zero_approx():allowed=minf(allowed,_eye_limit(eye+shift))
		# When the camera already travels this far in a frame, sample
		# from this frame's eye. Preserve look-ahead for rotation.
		if allowed==WARP_EYE:at_eye+=shift
		elif _going.length()*_plain<allowed:at_eye+=shift.limit_length(allowed*.6)
		var turn:=(_turning*lead).limit_length(room*.7)
		if turn.length_squared()>1.e-10:at_axes=Basis(turn.normalized(),turn.length())*axes
		stray=minf(_going.length()*(lead*1.3+_plain),WARP_EYE)
	var reach:=WARP_EYE+.05 if warp else .06
	var fresh:=view!=null and small_view.size!=whole
	if fresh:small_view.size=whole
	for i in fields.size():
		if not is_instance_valid(fields[i]):continue
		var mat:ShaderMaterial=fields[i].material_override
		var mine:=small_mats[i]
		var on:=view!=null and fields[i].is_visible_in_tree()
		# (Read from its second frame on: the first has yet to be drawn.)
		var read:=on and small_drawn[i] and not fresh
		_give(mat,&"small_on",1. if read else 0.)
		# (The marks of the bank before go, also where this one has no picture yet.)
		small_wipe[i].visible=on and not (rims and read)
		small_done[i].visible=read
		var done:ShaderMaterial=small_done[i].material_override
		small_drawn[i]=on
		if small_rects[i].visible!=on:small_rects[i].visible=on
		if not on:continue
		if not asked:
			asked=true
			_hand_on(mat)
		var place:=Vector4(0.,size.y*i*rows,size.x,size.y)
		if mine.get_shader_parameter(&"small_place")!=place or mat.get_shader_parameter(&"small_deep")!=deep:
			small_rects[i].position=Vector2(0.,size.y*i*rows)
			small_rects[i].size=Vector2(size.x,size.y*rows)
			mine.set_shader_parameter(&"small_place",place)
			for m:ShaderMaterial in [mat,done]:
				m.set_shader_parameter(&"small_place",place)
				m.set_shader_parameter(&"small_deep",deep)
		for name:StringName in [&"city_anchor",&"front_anchor"]:
			_give(mine,name,mat.get_shader_parameter(name))
			_give(done,name,mat.get_shader_parameter(name))
		var bounds:=_screen_bounds(i,at_eye,at_axes,wide,size)
		for m:ShaderMaterial in [mat,mine,done]:
			_give(m,&"small_bounds",bounds)
			m.set_shader_parameter(&"small_eye",at_eye)
			m.set_shader_parameter(&"small_basis",at_axes)
			m.set_shader_parameter(&"small_tan",wide)
		for m:ShaderMaterial in [mat,done]:
			_give(m,&"small_rims",1. if rims else 0.)
			_give(m,&"small_reach",reach)
			_give(m,&"small_fine",fine)
			_give(m,&"small_slide",float(_small_stride)/3.)
			_give(m,&"small_lens",Vector2(lens.x.x,lens.y.y))
			_give(m,&"small_warp",1. if warp else 0.)
		_give(mine,&"bank_growth",.68)
		_where(mine,stray+STRAY)
		_give(done,&"small_calm",calm)
	if asked:
		small_deep.position=deep
		small_deep.size=Vector2(size)
		var last:=small_deep.material as ShaderMaterial
		_give(last,&"small_place",Vector4(deep.x,deep.y,size.x,size.y))
		last.set_shader_parameter(&"small_eye",at_eye)
		last.set_shader_parameter(&"small_basis",at_axes)
		last.set_shader_parameter(&"small_tan",wide)
		_where(last,stray+STRAY)
	_leave_depth(eye,axes,lens)
	_kept=[at_eye,at_axes,Vector2(lens.x.x,lens.y.y),Time.get_ticks_usec(),minf(stray*1.5+KEEP_EYE,allowed),wide*(Vector2.ONE-Vector2(3.,3.)/Vector2(size)),allowed] if asked else []
	if asked:
		# Record flashes on every draw, including a camera cut or a newly visible layer.
		_bank_flash=_weather_was_flashing
		_bank_light=_light_sample()
		_bank_camera=_eye.get_instance_id()
		_bank_close=allowed<WARP_EYE
	var mode:=SubViewport.UPDATE_ALWAYS if asked else SubViewport.UPDATE_DISABLED
	if small_view.render_target_update_mode!=mode:small_view.render_target_update_mode=mode

## True: the picture drawn last still answers this frame, and the next frame has no physics step.
func _light_sample()->Array:
	# Timestamp the material that the bank actually received.
	var sample:Array=[_bank_weather_hour]
	for name:StringName in [&"bc_sun_dir",&"bc_sun_energy",&"bc_moon_dir",&"bc_moon_energy",&"bc_weather_sun",
			&"bc_sun_on",&"bc_moon_on",&"cloud_seed",&"bc_swept",&"cloud_light_samples"]:
		sample.append(material_source.get_shader_parameter(name))
	for anchor:Node3D in anchors:sample.append(anchor.global_position if is_instance_valid(anchor) else Vector3.INF)
	return sample

func _same_light()->bool:
	var sample:=_light_sample()
	if sample.size()!=_bank_light.size():return false
	for i in sample.size():
		if sample[i]==_bank_light[i]:continue
		if i<6:
			if sample[i] is float and _bank_light[i] is float and absf(float(sample[i])-float(_bank_light[i]))<.01:continue
			if sample[i] is Vector3 and _bank_light[i] is Vector3 and (sample[i] as Vector3).distance_squared_to(_bank_light[i])<.000004:continue
		return false
	return true

func _keeps(able:bool,eye:Vector3,axes:Basis,lens:Vector2,fine:float,allowed:float)->bool:
	var now:=Time.get_ticks_usec()
	var gone:=float(now-_last)*1.e-6
	_last=now
	var step:=Engine.get_physics_frames()
	var stepped:=step!=_step_seen
	_step_seen=step
	if not stepped:_plain=lerpf(_plain,clampf(gone,.0005,.1),.2)
	if warp:_watch(eye,axes,gone)
	if not able or not with_steps or _kept.is_empty():return false
	if _bank_camera!=_eye.get_instance_id() or _kept[2]!=lens:return false
	var moved:=eye.distance_to(_kept[0])
	if moved>(minf(float(_kept[4]),allowed) if warp else KEEP_EYE):return false
	var turned:=maxf((axes.x-(_kept[1] as Basis).x).length(),maxf((axes.y-(_kept[1] as Basis).y).length(),(axes.z-(_kept[1] as Basis).z).length()))
	if warp:
		if not _covers(axes,lens):return false
	elif turned>fine*2.2*float(_small_stride*(KEEP_EDGE-2)):return false
	for i in fields.size():
		var on:=is_instance_valid(fields[i]) and fields[i].is_visible_in_tree()
		if on!=small_drawn[i] or small_done[i].visible!=on:return false
	if _weather_was_flashing or _bank_flash or not _same_light():return false
	# Refresh from the exact eye on the last frame of a physics step.
	# In thin fog, keep the frame local to the eye as before.
	if _walks() and (_bank_close or allowed<WARP_EYE):return false
	# New depth is still captured and the foreground is resolved every frame.
	# An eye in thin vapour or a moving view keeps the short schedule.
	var beat:=1./maxf(Engine.physics_ticks_per_second,1.)
	var age:=now-int(_kept[3])
	var resting:=warp and rims and not _bank_close and allowed==WARP_EYE and moved<.005 and turned<.003 \
		and _turning.length_squared()<.0025 and _going.length_squared()<.01
	if resting:
		if age<66000:return true
		if age>=90000:return false
	elif age>int(beat*2.5e6):return false
	# A sky slice is issued at the first frame of the tick. Prefer its
	# last frame for a bank that has actually reached its refresh time.
	if _step_drawn!=step and Engine.get_physics_interpolation_fraction()+_plain/beat>=1.:
		_step_drawn=step
		return false
	return true

func _walks()->bool:return walk_fresh and warp and _going.length_squared()>WALKS*WALKS

## How the eye moves, evened out over a few frames. (A jump is no movement.)
func _watch(eye:Vector3,axes:Basis,gone:float)->void:
	if not _stood.is_empty() and gone>1.e-5 and gone<.1 and eye.distance_squared_to(_stood[0])<1.:
		var was:Basis=_stood[1]
		var blend:=clampf(gone*60.,.1,.7)
		_going=_going.lerp((eye-_stood[0])/gone,blend)
		_turning=_turning.lerp((was.x.cross(axes.x)+was.y.cross(axes.y)+was.z.cross(axes.z))*(.5/gone),blend)
	else:
		_going=Vector3.ZERO
		_turning=Vector3.ZERO
	_stood=[eye,axes]

## All four corners of the view lie in the picture.
func _covers(axes:Basis,lens:Vector2)->bool:
	var of:Basis=_kept[1]
	var wide:Vector2=_kept[5]
	for i in 4:
		var way:=axes.z+axes.x*((1. if i&1 else -1.)/lens.x)+axes.y*((1. if i&2 else -1.)/lens.y)
		var ahead:=way.dot(of.z)
		if ahead<.05 or absf(way.dot(of.x))>wide.x*ahead or absf(way.dot(of.y))>wide.y*ahead:return false
	return true

## Where this frame's depth is seen from, for the next picture.
func _leave_depth(eye:Vector3,axes:Basis,lens:Projection)->void:
	_was=[]
	if not is_instance_valid(_worn_by):return
	_was=[eye,axes,Vector2(lens.x.x,lens.y.y),_eye.far*.98]
	if _shared_depth:_ahead.set(&"bank_eye",eye)
	_ahead.set(&"near",_eye.near)
	_ahead.set(&"far",_eye.far)

func _where(mat:ShaderMaterial,stray:float)->void:
	_give(mat,&"small_each",float(_small_stride))
	_give(mat,&"small_two",1. if rims else 0.)
	mat.set_shader_parameter(&"small_stray",stray)
	mat.set_shader_parameter(&"small_was_eye",_was[0])
	mat.set_shader_parameter(&"small_was_basis",_was[1])
	mat.set_shader_parameter(&"small_was_lens",_was[2])
	mat.set_shader_parameter(&"small_sky",_was[3])

## Join the active compositor. Only the old external mod needs a private depth pass.
func _wear(camera:Camera3D)->void:
	if _ahead==null:return
	var previous:Camera3D=_worn_by if is_instance_valid(_worn_by) else null
	if previous!=camera or (_worn!=null and previous==null):
		_was=[]
		_kept=[]
		_bank_camera=0
	if _shared_depth:
		_worn=_ahead.call(&"wear",camera,previous,_worn) as Compositor
		_worn_by=camera
		return
	if previous!=null and previous==camera and camera.compositor==_worn:return
	if _worn!=null:
		var effects:=_worn.compositor_effects
		effects.erase(_ahead)
		_worn.compositor_effects=effects
		if previous!=null and previous.compositor==_worn and effects.is_empty():previous.compositor=null
		_worn=null
	_worn_by=null
	if camera!=null and camera.compositor==null:
		_worn=Compositor.new()
		_worn.compositor_effects=[_ahead]
		camera.compositor=_worn
		_worn_by=camera


## Sun, weather and fog are the same for every bank: read from one, given to the pictures when they changed.
func _hand_on(from:ShaderMaterial)->void:
	var row:Array=[]
	for name:StringName in _weather:row.append(from.get_shader_parameter(name))
	if row==_given:return
	for k in row.size():
		if row[k]==null or (k<_given.size() and _given[k]==row[k]):continue
		for mat:ShaderMaterial in small_mats:mat.set_shader_parameter(_weather[k],row[k])
		for quad:MeshInstance3D in small_done:(quad.material_override as ShaderMaterial).set_shader_parameter(_weather[k],row[k])
	_given=row

func apply_weather(first:bool)->void:
	var m:ShaderMaterial=bank.material_override
	var ref:ShaderMaterial=sky.get("_sky_material")
	if ref==null:ref=sky.environment.sky.sky_material
	assert(ref!=null)
	if first:
		for u:Dictionary in m.shader.get_shader_uniform_list():
			var field:=str(u.name)
			if field in ["city_anchor","field","packed_bias","texel_origin","d_limit","spacing","core_from","core_to","core_wide"]:continue
			var value:Variant=ref.get_shader_parameter(field)
			if value==null:value=material_source.get_shader_parameter(field)
			if value!=null:m.set_shader_parameter(field,value)
	weather_owner._sync(bank,ref)
	weather_owner._lights(sky,m)
	weather_owner._fog(sky,m)
	# _sync excludes bc_* uniforms. Keep the two changing terms in bc_over_air
	# in step with the live sky as evening falls, including the small pictures.
	for name:StringName in [&"bc_night_glow",&"bc_air_back"]:
		var air:Variant=material_source.get_shader_parameter(name)
		if air!=null:_give(m,name,air)
	m.set_shader_parameter("city_anchor",town.global_position)
	m.set_shader_parameter("cloud_detail",detail)

func fog_material(payload:Dictionary)->ShaderMaterial:
	var s:Array=payload.shape
	var total:=int(s[0])*int(s[1])*int(s[2])
	var data:=(payload.data as PackedByteArray).decompress(total,FileAccess.COMPRESSION_DEFLATE)
	if data.size()!=total:return null
	var imgs:Array[Image]=[]
	var size:=int(s[0])*int(s[1])
	for i in int(s[2]):
		imgs.append(Image.create_from_data(s[0],s[1],false,Image.FORMAT_R8,data.slice(i*size,(i+1)*size)))
	var tx:=ImageTexture3D.new()
	var e:=tx.create(Image.FORMAT_R8,s[0],s[1],s[2],false,imgs)
	if e!=OK:return null
	var p:=ShaderMaterial.new()
	if shared==null:
		shared=Shader.new()
		shared.code=bank_code()
	p.shader=shared
	p.render_priority=Material.RENDER_PRIORITY_MAX-2
	p.set_shader_parameter("field",tx)
	p.set_shader_parameter("cloud_detail",detail)
	p.set_shader_parameter("spacing",payload.step)
	p.set_shader_parameter("texel_origin",Vector3(payload.origin[0],payload.origin[1],payload.origin[2]))
	p.set_shader_parameter("d_limit",float(payload.per_metre))
	p.set_shader_parameter("packed_bias",float(payload.bias))
	set_core(p,payload)
	return p

## The even core of a cloud whose outer samples lie further apart (cloud_shape.gd spot_of). A cloud without one is even all through.
static func set_core(mat:ShaderMaterial,payload:Dictionary)->void:
	var even:=not payload.has("core")
	var a:Array=[-1e6,-1e6,-1e6] if even else payload.core[0]
	var b:Array=[1e6,1e6,1e6] if even else payload.core[1]
	var step:=1. if even else float(payload.step)
	mat.set_shader_parameter("core_from",Vector3(a[0],a[1],a[2])*step)
	mat.set_shader_parameter("core_to",Vector3(b[0],b[1],b[2])*step)
	mat.set_shader_parameter("core_wide",1. if even else float(payload.wide))
