shader_type spatial;
render_mode cull_disabled, shadows_disabled, specular_schlick_ggx;
global uniform vec4 interior_light;
uniform float hours = -1.0;
instance uniform float lamps = 1.0;
instance uniform float in_house = 0.0;
instance uniform vec2 sash_axis = vec2(0.);
instance uniform vec2 lite_extent = vec2(1.3,1.8);
varying vec2 local_uv;
varying float night;
varying float outside;
#include "res://world/buildings/window_glow/lamp_glass.gdshaderinc"

void vertex() {
	local_uv = vec2(dot(VERTEX.xz,sash_axis) / max(.07,lite_extent.x),1.0 - VERTEX.y / max(.07,lite_extent.y));
	vec3 dir = MODEL_NORMAL_MATRIX * vec3(-sash_axis.y,0.,sash_axis.x);
	// Each sash's local +Z points out of the room. The rebate is 32 mm
	// behind the hinge. Unframed conservatory glazing has no lamp card.
	vec3 eye = CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz;
	outside = (1.0 - in_house) * smoothstep(.055, .49, dot(eye,dir)+.032);
	float luma = dot(interior_light.rgb,vec3(.2126,.7152,.0722));
	night = hours < 0. ? 1.0 - smoothstep(.12,.35,luma) : hours;
}

void fragment() {
	vec2 uv = clamp(local_uv, vec2(.0),vec2(1.0));
	// Within the household interaction reach both sides have the clear
	// inside finish. Return to the street colour before the room unloads.
	float street = outside * smoothstep(2.625, 4.34, length(VERTEX));
	float lamplight = night * clamp(lamps,0.,1.) * street;
	vec3 day = mix(vec3(.110,.500,.640),vec3(.300,.780,.850),uv.y);
	float line = uv.x+.71*uv.y;
	float band = .5*fwidth(line);
	float gleam = smoothstep(.46-band,.49+band,line) - smoothstep(.56-band,.57+band,line);
	// UV extent is one pane. Keep the reflection on resolved glass,
	// and widen the highlight before it can wink between the bars.
	vec2 step_uv = fwidth(local_uv);
	float sheen = 1. - smoothstep(.015,.10,max(step_uv.x,step_uv.y));
	float fresnel = pow(max(1.0 - abs(dot(NORMAL, VIEW)), 0.0), 3.0);
	if (dot(NORMAL,VIEW)<0.) NORMAL = -NORMAL;
	day = mix(day,vec3(.168,.640,.770),street);
	ALBEDO = day * (1.0 + gleam * .264*(1.-street));
	ROUGHNESS = mix(.52,.278,sheen);
	SPECULAR = mix(.14,.5,sheen);
	EMISSION = mix(day * (.39 - .33 * night) * street, lamplit_glass(uv) * mix(.72,.86,sheen), lamplight);
	float opacity = mix(.071,.449,street) + fresnel * .128 + .336 * lamplight;
	// The walk mesh carries the same blue behind its painted lead. Let it
	// appear in the glass well before the furnished instance is released.
	ALPHA = mix(clamp(opacity,.071,.952),.962,street);
}
