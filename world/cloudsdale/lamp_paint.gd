extends RefCounted
## Shader variations shared by the loading cover and the real glass.
## Keep this free of scene dependencies so priming never loads rooms.
## What the drawn glow and glass show at night, and what is left of it with the lamps out.
const DARK:=[
	["COLOR.rgb*vec3(3.3,2.55,1.7)","COLOR.rgb*vec3(.024,.023,.022)"],
	["vec3(.31,.215,.11)","vec3(.01,.014,.018)"],
]

## A lamp the household does without: [least corner, most corner] around its drawn glow.
const SHUT:="""uniform vec3 shut_low;
uniform vec3 shut_high;
void vertex(){
 if(all(greaterThanEqual(VERTEX,shut_low)) && all(lessThanEqual(VERTEX,shut_high)))VERTEX=shut_low-vec3(0.,3.,0.);
}
void fragment(){"""

## The code of a lamp's material without the evening in it. The same code for a material this was not written for.
static func dark(code:String)->String:
	for pair:Array in DARK:code=code.replace(pair[0],pair[1])
	return code

static func variants(code:String)->PackedStringArray:
	var unlit:=dark(code)
	var extra:=PackedStringArray()
	if unlit==code:return extra
	extra.append(unlit)
	if code.contains(DARK[0][0]) and code.contains("void fragment(){") and not code.contains("void vertex("):
		extra.append(code.replace("void fragment(){",SHUT))
		extra.append(unlit.replace("void fragment(){",SHUT))
	return extra
