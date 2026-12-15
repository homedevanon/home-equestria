extends RefCounted
## The first and last straight extend past each stopping mark. The two
## consists keep facing forward as they turn onto their return routes.
const STORE := "res://world/express/diagram/"
const FLOOR := 1.244
const RAIL := .267
const LAYOVER := 60.
const RUN := 780.
const PERIOD := RUN + LAYOVER
const MEET := 380.
const UNITS := 6
const FIRST_COACH := 2
const LAST_COACH := 5
const LEAD := 35.08
const TAIL := -18.706
const VIEWPOINTS := {
	"river":"Saddlewater Bridge", "meadows":"The meadows", "switchback":"The long climb",
	"meet":"Passing the down train", "aurora":"Sunrise ledge", "grotto":"Crystal gallery",
	"windows":"Summit windows", "palisade":"Crown Road", "linden":"Crown Road", "dock":"Next station"
}

var up: bool
var cars: Array
var events: Dictionary
var bores: Array
var length: float
var _step: float
var _start: float
var _tick: float
var _path: PackedVector3Array
var _timing: PackedFloat64Array
var joints: PackedFloat32Array

func _init(valley: String, ascend: bool) -> void:
	up = ascend
	var data: Resource = load(STORE+valley+("_up" if up else "_down")+".res")
	var line: Dictionary = data.get_meta("service")
	assert(line.up==up and line.dwell==LAYOVER and line.run==RUN)
	_path = data.get_meta("axis")
	_timing = data.get_meta("clock")
	joints = data.get_meta("fishplates")
	cars = data.get_meta("cars")
	events = line.events
	bores = line.bores
	length = line.length
	_step = line.step
	_start = line.apron
	_tick = line.time

## Keys store both distance and velocity. Hermite interpolation preserves
## a stopped train at each end, including the last few millimetres.
func distance(seconds: float) -> float:
	if seconds <= 0.: return 0.
	if seconds >= RUN: return length
	var q := seconds/_tick
	var i := int(q)
	var t := q-i
	i *= 2
	var a := _timing[i]
	var b := _timing[i+2]-a
	var v := _timing[i+1]*_tick
	var w := _timing[i+3]*_tick
	return a+t*(v+t*(3.*b-2.*v-w+t*(w+v-2.*b)))

func speed(seconds: float) -> float:
	if seconds <= 0. or seconds >= RUN: return 0.
	return (distance(seconds+.025)-distance(seconds-.025))*20.

func point(at: float) -> Vector3:
	var q := clampf((at+_start)/_step,1.,_path.size()-2.001)
	var i := int(q)
	var t := q-i
	var a := _path[i]
	# Interpolate around the nearest local origin. Keeping the large survey
	# coordinates out of the cubic helps a tracked eye on a slow approach.
	return a + Vector3.ZERO.cubic_interpolate(_path[i+1]-a,_path[i-1]-a,_path[i+2]-a,t)

func pose(at: float, span: float) -> Transform3D:
	var back := point(at-span*.5)
	var fore := point(at+span*.5)
	return Transform3D(Basis.looking_at(fore-back,Vector3.UP),back.lerp(fore,.5))

func vehicle(at: float, unit: int) -> Transform3D:
	var item: Dictionary = cars[unit]
	return pose(at+item.center,item.axles)

func at_platform(start: bool) -> Transform3D:
	var mark := .0 if start else length
	var stop := pose(mark,12.)
	stop.origin.y += FLOOR
	return stop

## Positive distances fall inside masonry. Negative distances are daylight.
func cover(at: float) -> float:
	var nearest := -INF
	for interval: Array in bores:
		var d := minf(at-interval[0], interval[1]-at)
		if d < nearest and at < interval[0]: break
		nearest=maxf(nearest,d)
	return nearest

func next_view(track_time: float) -> Dictionary:
	var key := "dock"
	var when := RUN
	for event: String in VIEWPOINTS:
		if not events.has(event) or event=="dock": continue
		var prelude := 6. if event=="meet" else 4.
		var sec: float = events[event][1]-prelude
		if sec < track_time+5. or sec >= when or sec < 0.: continue
		when=sec
		key=event
	var title: String=VIEWPOINTS[key]
	if key=="meet" and not up: title="Passing the up train"
	return {"time":when,"title":title,"id":key}
