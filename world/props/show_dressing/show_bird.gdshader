shader_type spatial;
render_mode cull_disabled, specular_disabled;
// Ground birds of the show dressing. One mesh holds four poses two metres apart along x (0 standing, 1 pecking, 2 head
// turned, 3 in the air); this shader shows one of them and moves it: hop, peck, fly up, come back.
// Written by show_life.gd: clock (seconds) and per bird INSTANCE_CUSTOM = own rhythm 0..1, time of the last event,
// event (0 on the ground, 1 flown up, 2 coming back) * 8 + colour (0 blue, 1 red, 2 yellow), heading of the flight.
#include "res://world/look/show_light.gdshaderinc"
uniform float clock = 0.0;
const float STEP = 1.9;
const float AWAY = 3.4;
const float BACK = 2.6;

varying vec3 paint;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
vec2 spot(float k, float own) { return (vec2(hash(vec2(k, own * 91.0)), hash(vec2(k + 0.37, own * 57.0))) - 0.5) * 0.66; }
vec3 turned(vec3 v, float a) { float c = cos(a); float s = sin(a); return vec3(v.x * c + v.z * s, v.y, v.z * c - v.x * s); }

void vertex() {
	float own = INSTANCE_CUSTOM.x;
	float event = INSTANCE_CUSTOM.y;
	int kind = int(INSTANCE_CUSTOM.z + 0.5) / 8;
	int colour = int(INSTANCE_CUSTOM.z + 0.5) - kind * 8;
	float start = event + own * 0.45;
	float now = clock;
	if (kind == 1) now = min(clock, start);
	if (kind == 2) now = max(clock, event + BACK + 0.45);
	// On the ground: every STEP seconds a short hop to a near place, then standing, pecking or looking about.
	float beat = now / STEP + own * 17.0;
	float k = floor(beat);
	float u = beat - k;
	vec2 a = spot(k, own);
	vec2 b = spot(k + 1.0, own);
	float go = smoothstep(0.0, 0.34, u);
	vec2 at = mix(a, b, go);
	vec2 way = b - a;
	float heading = atan(way.x, way.y);
	float y = u < 0.34 ? abs(sin(u / 0.34 * PI * 2.0)) * 0.055 : 0.0;
	float mood = hash(vec2(k, own * 33.0));
	int pose = 0;
	if (u > 0.40) {
		if (mood < 0.55) pose = fract(u * 5.5) < 0.55 ? 1 : 0;
		else if (mood < 0.85) pose = 2;
	}
	float size = 1.0;
	float beatwing = 0.0;
	vec3 place = vec3(at.x, y, at.y);
	if (kind == 1 && clock > start) {
		float t = clock - start;
		pose = 3;
		heading = INSTANCE_CUSTOM.w + (own - 0.5) * 0.9;
		place += turned(vec3(sin(t * 2.1 + own * 9.0) * 0.35 * min(t, 1.0), t * (1.5 + own * 0.5) + t * t * 0.28, t * 2.4 + t * t * 0.7), heading);
		size = 1.0 - smoothstep(AWAY - 0.9, AWAY, t);
		beatwing = sin(clock * 34.0 + own * 40.0) * 0.95 + 0.15;
	}
	if (kind == 2) {
		float left = event + own * 0.45 + BACK - clock;
		if (left > 0.0) {
			pose = 3;
			heading = INSTANCE_CUSTOM.w + (own - 0.5) * 0.7;
			place += turned(vec3(0.0, left * 1.15 + left * left * 0.35, -left * 2.6), heading);
			size = 1.0 - smoothstep(BACK - 0.6, BACK, left);
			beatwing = sin(clock * 30.0 + own * 40.0) * 0.85 + 0.2;
		}
	}
	int mine = int(floor(VERTEX.x * 0.5 + 0.5));
	vec3 v = VERTEX - vec3(float(mine) * 2.0, 0.0, 0.0);
	vec3 n = NORMAL;
	if (pose == 3 && abs(v.x) > 0.034 && v.y > 0.085) {
		// Wings turn about the shoulder.
		float out_ = abs(v.x) - 0.034;
		float ca = cos(beatwing); float sa = sin(beatwing);
		v.x = sign(v.x) * (0.034 + out_ * ca);
		v.y += out_ * sa;
	}
	v = turned(v, heading) * size;
	NORMAL = turned(n, heading);
	VERTEX = mine == pose ? v + place : vec3(0.0, -400.0, 0.0);
	// Two blues are painted on the model; other birds get their own two colours.
	paint = COLOR.rgb;
	float blue = smoothstep(0.10, 0.22, COLOR.b - COLOR.r) * step(0.30, COLOR.b);
	if (colour > 0 && blue > 0.0) {
		float deep = 1.0 - smoothstep(0.34, 0.46, COLOR.g);   // linear colours: light blue .43, dark blue .24
		vec3 light_ = colour == 1 ? vec3(0.76, 0.165, 0.145) : vec3(0.92, 0.64, 0.105);
		vec3 dark_ = colour == 1 ? vec3(0.50, 0.075, 0.085) : vec3(0.78, 0.40, 0.045);
		paint = mix(paint, mix(light_, dark_, deep), blue);
	}
}

void fragment() {
	ALBEDO = paint;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
