// Front and sleeve charts share a vertical scale. The print controls
// can cover the fabric or put a single badge on its front panel.
shader_type spatial;
render_mode cull_disabled;

#include "res://world/look/paint_once.gdshaderinc"
#include "res://addons/cel-shader/includes/base-cel-shader.gdshaderinc"

uniform vec4 cloth : source_color = vec4(0.06,0.53,0.58,1.);
uniform vec4 band : source_color = vec4(1.,.82,.40,1.);
uniform int weave = 0;
uniform float size = 1.;
uniform float tilt = 0.;
uniform vec2 shift = vec2(0.);
uniform bool repeat_print = false;
uniform bool spin = false;
uniform sampler2D textile : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec2 picture_rect = vec2(1.);
uniform float spacing = 1.0;

void vertex() {
	// The cap follows a rigid head attachment. Rotate only the two blades
	// about their brass axle, in the original model space.
	if (spin && VERTEX.y > 1.891) {
		float t=TIME*5.;
		mat2 turn=mat2(vec2(cos(t),sin(t)),vec2(-sin(t),cos(t)));
		vec2 center=vec2(-.003,.057);
		VERTEX.xz=center+turn*(VERTEX.xz-center);
		NORMAL.xz=turn*NORMAL.xz;
	}
}

float ribbon(float dist, float radius) {
	float w = min(.14, max(.003, fwidth(dist)));
	return 1.-smoothstep(radius-w,radius+w,abs(dist));
}

void fragment() {
	float part=UV2.x*8.;
	vec3 c=cloth.rgb;
	if (part>=2.) {
		c=COLOR.rgb;
	} else if (part>=1.) {
		c=band.rgb;
	} else if (weave>0) {
		mat2 rotation=mat2(vec2(cos(tilt),-sin(tilt)),vec2(sin(tilt),cos(tilt)));
		vec2 q=rotation*(UV-vec2(.5)-shift)/size;
		vec2 grid=q*6.*spacing;
		vec2 cell=fract(grid+vec2(.5))-vec2(.5);
		if (weave==1) {
			float ink=ribbon(cell.y,.128)+.52*ribbon(abs(cell.y)-.235,.028);
			c=mix(c,band.rgb,clamp(ink,0.,1.));
		} else if (weave==2) {
			float v=ribbon(cell.x,.16),h=ribbon(cell.y,.16);
			c=mix(c,band.rgb,.41*(v+h)+.18*v*h);
		} else if (weave==3) {
			float dot_mask=ribbon(length(cell),.2);
			c=mix(c,band.rgb,dot_mask);
		} else if (weave==4) {
			vec2 uv=q*picture_rect+vec2(.5);
			bool inside=part<.25 && max(abs(uv.x-.5),abs(uv.y-.5))<=.5;
			if (repeat_print || inside) {
				vec4 print_color=texture(textile,repeat_print ? uv : clamp(uv,vec2(.002),vec2(.998)));
				c=mix(c,print_color.rgb,print_color.a);
			}
		}
	}
	float shaded=clamp(UV2.y/.75,.4,1.12);
	float wrap=smoothstep(.0,.79,abs(dot(NORMAL,VIEW)));
	ALBEDO=c*(part>=2. ? 1. : shaded)*(.72+.28*wrap);
	SPECULAR=0.;
	ROUGHNESS=.97;
	if (!FRONT_FACING) NORMAL=-NORMAL;
}

void light() {
	DIFFUSE_LIGHT+=diffuse_light(paint_once(ALBEDO, ALBEDO),LIGHT_COLOR,LIGHT,NORMAL,ATTENUATION);
}
