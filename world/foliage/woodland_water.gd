extends RefCounted
## Height-aware water clearance shared by tree trunks, crown impostors and
## ground plants. A lake disc can extend under a dry hill. Keep those roots.
## Read the world inputs, including mounted replacements, before physics runs.
const CELL := 64.
const MARGIN := .30
const RAINBOW := "res://world/cloudsdale/rainbow.json"
var bodies := {}
var sea := -80.

func _init() -> void:
	var lakes: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://world/water/lakes.json"))
	sea = float(lakes.sea_level)
	for lake: Dictionary in lakes.lakes:
		var p := Vector3(lake.center[0],lake.center[1],lake.center[2])
		_index(p,p,float(lake.radius))
	# The lake under Cloudsdale has an uneven shore. A disc to its farthest point is enough: ground above the water keeps its roots.
	if FileAccess.file_exists(RAINBOW):
		var plan: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(RAINBOW))
		var pool := Vector3(plan.root[0]+plan.lake.centre[0],plan.lake.level,plan.root[2]+plan.lake.centre[1])
		_index(pool,pool,float(plan.lake.shore.max()))
	var streams: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://world/water/rivers.json"))
	for river: Dictionary in streams.rivers:
		var points: Array = river.points
		var widths: Array = river.get("widths", [])
		for i in range(1,points.size()):
			var a: Array = points[i-1]
			var b: Array = points[i]
			var span := maxf(widths[i-1],widths[i]) if widths.size()==points.size() else float(river.width)
			_index(Vector3(a[0],a[1],a[2]),Vector3(b[0],b[1],b[2]),span*.5)

func _index(start: Vector3, end: Vector3, radius: float) -> void:
	var a := Vector2(start.x,start.z)
	var b := Vector2(end.x,end.z)
	var extent := Vector2.ONE * (radius+.5)
	var lo := Vector2i(((a.min(b)-extent)/CELL).floor())
	var hi := Vector2i(((a.max(b)+extent)/CELL).floor())
	var body := [a,b,start.y,end.y,(radius+.5)*(radius+.5)]
	for z in range(lo.y,hi.y+1):
		for x in range(lo.x,hi.x+1):
			var key := Vector2i(x,z)
			if not bodies.has(key): bodies[key] = []
			bodies[key].append(body)

func submerged(pos: Vector3) -> bool:
	if pos.y <= sea + MARGIN: return true
	var p := Vector2(pos.x,pos.z)
	var cell := Vector2i((p/CELL).floor())
	if not bodies.has(cell): return false
	for record: Array in bodies[cell]:
		var a: Vector2 = record[0]
		var line: Vector2 = record[1]-a
		var length2 := line.length_squared()
		var t := clampf((p-a).dot(line)/length2,0.,1.) if length2>0. else 0.
		if p.distance_squared_to(a+line*t) > float(record[4]): continue
		var surface := lerpf(record[2],record[3],t)
		# Generated rivers crossing cliffs are trimmed by RiverSupport.
		if length2>0. and surface-pos.y>4.5: continue
		if pos.y<=surface+MARGIN: return true
	return false
