extends RefCounted
## All plan distances are real metres in the house XZ frame. A plot scales the
## rooms, window openings and woodwork. It never scales the ponies or their beds.
const KIT := preload("res://world/interiors/horseville/kit.res")
const SOUVENIRS := preload("res://world/interiors/horseville/souvenirs.res")
const BAYS := "res://world/interiors/horseville/wall_bays.json"
const SIDES := ["back", "front", "left", "right"]
const FACES := [Vector2.DOWN, Vector2.UP, Vector2.RIGHT, Vector2.LEFT]
const LANE := .45
const TURN := .80
const BED := Vector2(2.05, 2.10)
const WALL := .201
const DRAPE := .402
const STEP := .39
static var _walls: Dictionary
static var models: Dictionary = Dictionary(KIT.get_meta("models")).merged(SOUVENIRS.get_meta("models"))
const LOFT := preload("res://world/interiors/horseville/loft_plan.gd")
var loft: LOFT
var key: String
var design: String
var ratio: float
var bays: Dictionary
var rooms: Array[Rect2] = []
var level: Array[float] = []
var flat: Array[Rect2] = []
var slopes: Array[Rect2] = []
var folds: Array[AABB] = []
var windows: Array[Rect2] = []
var entry: Vector2
var door: Vector2
var hinge: Vector2
var handle: Vector2
var reach: float
var opened: Rect2
var pull: Rect2
var turn_in := Vector2.INF
var passage := Vector2.INF
var normal: Vector2
var arch_mid: Vector2
var arch_span: float
var hubs: Array[Vector2] = []
var bed_areas: Array[Dictionary] = []
var beds: Array[Dictionary] = []
var residents := 1
var shared := false
var lanes: Array[Vector4] = []
var avoid: Array[Rect2] = []
var pieces: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()

static func right(face: Vector2) -> Vector2:
	return Vector2(face.y,-face.x)

static func ahead(side: String) -> Vector2:
	return FACES[SIDES.find(side)]

static func xyz(p: Vector2, y := 0.) -> Vector3:
	return Vector3(p.x,y,p.y)

static func xz(v: Vector3) -> Vector2:
	return Vector2(v.x,v.z)

static func aligned(p: Vector2, size: Vector2, face := Vector2.DOWN) -> Rect2:
	var span := right(face).abs()*size.x+face.abs()*size.y
	return Rect2(p-span*.5,span)

static func gap2(box: Rect2, at: Vector2) -> float:
	return at.distance_squared_to(at.clamp(box.position,box.end))

static func _towards(room: Rect2, face: Vector2) -> Vector2:
	return room.get_center()-face*room.size*.5

func elevate(room: int, height: float) -> float:
	return level[room]+height

# The first STEP metres of a side room rise from the arch to its boards.
# Points and heights use the plot's metre frame. Loft routes and the
# separate entrance sill never use this ground-floor passage measurement.
func wing_lift_at(point: Vector2) -> float:
	if rooms.size()<2 or not rooms[1].has_point(point): return 0.
	var depth := (point-rooms[1].position).dot(normal)
	return level[1]*clampf(depth/(STEP*ratio),0.,1.)

func setup(plan: Dictionary, plot_scale: float, place: String, inside: Vector2) -> void:
	key = place
	design = plan.design
	ratio = plot_scale/float(plan.reference_scale)
	if _walls.is_empty(): _walls = JSON.parse_string(FileAccess.get_file_as_string(BAYS))
	bays = _walls[design]
	rng.seed = hash("rooms:"+preload("res://world/names/id_alias.gd").legacy_id(place))
	for raw: Dictionary in plan.rooms:
		var r: Array = raw.rect
		var at := Vector2(r[0],r[1])*ratio
		var rect := Rect2(at,Vector2(r[2],r[3])*ratio-at)
		rooms.append(rect)
		level.append(float(raw.lift)*ratio)
		flat.append(rect.grow(-WALL*ratio))
	if rooms.size()>1:
		var arch: Dictionary = plan.passage
		normal = Vector2.DOWN if arch.side=="front" else Vector2.RIGHT
		var mid := (float(arch.min)+float(arch.max))*.5*ratio
		var wall := _towards(rooms[1],normal)
		passage = wall*normal+right(normal).abs()*mid
		arch_mid = passage
		arch_span = float(arch.max-arch.min)*.5*ratio
		var off := normal*(STEP+.017-WALL)*ratio
		flat[1] = Rect2(flat[1].position+off,flat[1].size-off)
	if plan.has("loft"): loft = LOFT.new(self,plan.loft)
	entry = inside
	# A pony can step past the end of the open leaf before turning in the
	# narrow loft houses. Keep the first stop on the axis of the doorway.
	if design=="house_b": entry.y -= .246*ratio
	if design=="house_c":
		# Clear the projecting brass pull on the smallest plot too.
		entry += Vector2(.045,.235)*ratio
	var pivot: Array = plan.door.pivot
	hinge = Vector2(pivot[0],pivot[2])*ratio
	reach = float(plan.door.width)*ratio
	door = hinge+Vector2.RIGHT*reach*.5
	handle = hinge+Vector2.RIGHT*reach*.83
	opened = Rect2(hinge-Vector2(.057*ratio,reach),Vector2(.061*ratio,reach))
	pull = Rect2(hinge-Vector2(.184*ratio,reach*.83+.028),Vector2(.314*ratio,.056))
	# C turns left past the open door, then between the bed and the pull.
	if design=="house_c":
		turn_in = Vector2(hinge.x-.748*ratio,entry.y)
	# B and C rise to the front lip. All other entrances are level inside.
	if design in ["house_b","house_c"]:
		slopes.append(aligned(door-Vector2(0,.19)*ratio,Vector2(reach+1.0*ratio,.396*ratio)))
	for win: Dictionary in plan.panes:
		if float(win.base)>2.2: continue
		var room := int(win.room)
		var face := ahead(win.side)
		var along := right(face).abs()
		var line := _towards(rooms[room],face)*face.abs()+along*float(win.at)*ratio
		var width := float(win.width)*ratio
		windows.append(aligned(line+face*.28*ratio,Vector2(width+.13*ratio,.65*ratio),face))
		if not win.get("curtain",false): continue
		# Include the hem, drawn folds and the brass button at the tie.
		for signum: float in [-1.,1.]:
			var centre := line+along*signum*(width*.5+.046*ratio)+face*(DRAPE*.5*ratio)
			var zone := aligned(centre,Vector2(.836,DRAPE)*ratio,face)
			# The exported sill already includes the wing's rise.
			var low := (maxf(.62,float(win.base)-.18)-.044)*ratio
			folds.append(AABB(xyz(zone.position,low),xyz(zone.size,2.5*ratio)))

func clears_overhead(box: Rect2, room: int, top: float) -> bool:
	var height := elevate(room,top+.012)
	if loft!=null and room==0 and not loft.fits_below_stairs(box,height): return false
	for hem in folds:
		if height<hem.position.y: continue
		if box.intersects(Rect2(xz(hem.position),xz(hem.size))): return false
	return true

func behind_window(box: Rect2) -> bool:
	for w in windows:
		if box.intersects(w): return true
	return false

func on_level(box: Rect2, room: int) -> bool:
	if not flat[room].grow(.0001).encloses(box): return false
	for slope in slopes:
		if box.intersects(slope): return false
	return true

func door_clear(box: Rect2) -> bool:
	# The leaf swings from +X to -Z. Include both metal pulls and the
	# 75 cm radius needed to reach the latch from the closed side.
	if gap2(box,handle)<.75*.75: return false
	if box.end.x<hinge.x-.216*ratio or box.position.y>hinge.y+.18*ratio: return true
	return gap2(box,hinge)>pow(reach+.084*ratio,2)

static func crosses(box: Rect2, a: Vector2, b: Vector2, radius: float) -> bool:
	# Project a capsule onto an axis-aligned furniture footprint.
	var limit := radius*radius
	if minf(a.x,b.x)>box.end.x+radius or maxf(a.x,b.x)<box.position.x-radius: return false
	if minf(a.y,b.y)>box.end.y+radius or maxf(a.y,b.y)<box.position.y-radius: return false
	if gap2(box,a)<limit or gap2(box,b)<limit: return true
	var line := b-a
	var n := Vector2(-line.y,line.x)
	var centre := box.get_center()
	var sep := absf(n.dot(centre-a))-.5*n.abs().dot(box.size)
	if sep>=radius*n.length(): return false
	if sep<=0.: return true
	var nearest := centre-n.sign()*signf(n.dot(centre-a))*box.size*.5
	return nearest.distance_squared_to(Geometry2D.get_closest_point_to_segment(nearest,a,b))<limit

func _free_path(a: Vector2, b: Vector2, radius: float) -> bool:
	if crosses(opened,a,b,LANE) or crosses(pull,a,b,LANE): return false
	for box in avoid:
		if crosses(box,a,b,radius): return false
	return true

func clear_walks(box: Rect2) -> bool:
	if gap2(box,entry)<TURN*TURN or gap2(box,hubs[0])<TURN*TURN: return false
	for walk in lanes:
		if crosses(box,Vector2(walk.x,walk.y),Vector2(walk.z,walk.w),LANE): return false
	return true

func _lane(a: Vector2,b: Vector2) -> void:
	lanes.append(Vector4(a.x,a.y,b.x,b.y))

func _clear_hub(room: int) -> Vector2:
	var centre := rooms[room].get_center()
	if room>0 and rooms[room].size.dot(normal)<2.85*ratio:
		centre -= normal*.19*ratio
	var radius := TURN if room==0 else LANE
	var area := rooms[room].grow(-radius-.15*ratio)
	var start := (turn_in if turn_in.is_finite() else entry) if room==0 else passage
	var xs := [centre.x,clampf(start.x,area.position.x,area.end.x)]
	var zs := [centre.y,clampf(start.y,area.position.y,area.end.y)]
	for used in avoid:
		if not rooms[room].intersects(used): continue
		var box: Rect2 = used.grow(radius+.02)
		if box.position.x>area.position.x: xs.append(box.position.x)
		if box.end.x<area.end.x: xs.append(box.end.x)
		if box.position.y>area.position.y: zs.append(box.position.y)
		if box.end.y<area.end.y: zs.append(box.end.y)
	if room==0 and turn_in.is_finite():
		# Candidate outside the hinge arc. The main room also needs
		# turning space clear of the end of the bed.
		xs.append(hinge.x-.65*ratio)
	xs.append_array([area.position.x,area.end.x])
	zs.append_array([area.position.y,area.end.y])
	var best := Vector2.INF
	var score := INF
	for x: float in xs:
		for z: float in zs:
			var at := Vector2(x,z)
			var d := centre.distance_squared_to(at)
			if d>=score or not _free_path(at,at,radius) or not _free_path(start,at,LANE): continue
			if room==0 and passage.is_finite() and not _free_path(at,passage,LANE): continue
			best = at
			score = d
	return best

func _bed_side(p: Dictionary) -> Vector2:
	var q: Vector2 = hubs[p.room]
	var best := Vector2.INF
	var score := INF
	var face: Vector2 = p.front
	for local: Vector2 in [Vector2(1.575,.25),Vector2(-1.575,.25),Vector2(1.575,.70),
			Vector2(-1.575,.70),Vector2(0.,1.65)]:
		var at: Vector2 = p.pos+right(face)*local.x+face*local.y
		if not rooms[p.room].grow(-.535).has_point(at): continue
		if not _free_path(at,q,LANE): continue
		var d := q.distance_squared_to(at)+(.32 if local.x==0. else 0.)
		if d<score:
			score = d
			best = at
	return best

func _routes() -> bool:
	if rooms.size()==1: return _link()
	# A wide arch can serve a bed at one end and retain the walk at the
	# other. Stay one shoulder width inside each post, including its trim.
	for fraction: float in [0.,.55,-.55,1.,-1.]:
		passage = arch_mid+right(normal).abs()*fraction*(arch_span-.658)
		if not _free_path(passage-.37*normal,passage+.41*normal,LANE): continue
		if _link(): return true
	return false

func _link() -> bool:
	hubs.clear()
	lanes.clear()
	for i in rooms.size():
		var q := _clear_hub(i)
		if not q.is_finite(): return false
		hubs.append(q)
	_lane(door,entry)
	if turn_in.is_finite():
		if not _free_path(entry,turn_in,LANE): return false
		_lane(entry,turn_in)
		_lane(turn_in,hubs[0])
	else:
		_lane(entry,hubs[0])
	if passage.is_finite():
		for point in hubs: _lane(point,passage)
		_lane(passage-.37*normal,passage+.41*normal)
	if loft!=null and not loft.link(self): return false
	for p in bed_areas:
		var exit := _bed_side(p)
		if not exit.is_finite(): return false
		p.exit = exit
		_lane(exit,hubs[p.room])
		var offset: Vector2 = exit-p.pos
		p.side_local = Vector3(offset.dot(right(p.front)),0.,offset.dot(p.front))
	return true

func _bed_fits(box: Rect2, at: Vector2, face: Vector2, room: int) -> bool:
	if not on_level(box,room) or not door_clear(box): return false
	if gap2(box,entry)<TURN*TURN or crosses(box,door,entry,.51): return false
	if not clears_overhead(box,room,.636): return false
	var head := aligned(at-face*.951,Vector2(2.03,.201),face)
	var pillows := aligned(at-face*.598,Vector2(1.78,.52),face)
	return clears_overhead(head,room,1.1) and clears_overhead(pillows,room,.775)

func _bed_choices() -> Array[Dictionary]:
	var possible: Array[Dictionary] = []
	for i in flat.size():
		var room := flat[i]
		for side in FACES.size():
			var face: Vector2 = FACES[side]
			var along := right(face).abs()
			var free := along.dot(room.size)-BED.x
			if free<0. or face.abs().dot(room.size)<BED.y: continue
			var line := _towards(room,face)+face*BED.y*.5
			for corner: int in [0,1,2]:
				var at: Vector2 = line+along*(free*[-.5,.5,0.][corner])
				var tested := false
				for shim in [Vector2.ZERO,Vector2(0,1),Vector2(1,0),Vector2.ONE]:
					var pos: Vector2 = at+(face*shim.y+along*shim.x*(1 if corner==0 else -1))*(DRAPE-WALL+.009)*ratio
					var box := aligned(pos,BED,face)
					if not _bed_fits(box,pos,face,i): continue
					var slot := "%d:%d:%s"%[i,side,["corner_a","corner_b","wall_50"][corner]]
					var weight := rng.randf()*1.12+.06*minf(6.,pos.distance_to(door))
					if i==1: weight += .34
					if corner==2: weight -= .39
					possible.append({"pos":pos,"front":face,"box":box,"slot":slot,"room":i,"weight":weight})
					tested = true
					break
				if tested and free<.16: break
	possible.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.weight>b.weight)
	return possible

func _arrange(options: Array[Dictionary], start: int, count: int) -> bool:
	if bed_areas.size()==count: return _routes()
	for i in range(start,options.size()):
		var p := options[i]
		var fits := true
		for box in avoid:
			if box.grow(.127).intersects(p.box):
				fits = false
				break
		if not fits: continue
		bed_areas.append(p)
		avoid.append(p.box)
		if _arrange(options,i+1,count): return true
		avoid.pop_back()
		bed_areas.pop_back()
	return false

func sleep_places(people: int, couple := false) -> int:
	# Reserve a full bay for every two ponies. Neighbours use independent
	# beds, bodies and rest points, sharing only the approach to the bay.
	residents = maxi(1,people)
	shared = couple and people>=2
	var options := _bed_choices()
	for target in range((residents+1)/2,0,-1):
		var upper := loft.upstairs(self,target) if loft!=null else 0
		if _arrange(options,0,target-upper):
			if upper>1: bed_areas.push_front(loft.other)
			if upper>0: bed_areas.push_front(loft.bed)
			for i in bed_areas.size():
				var area := bed_areas[i]
				if (shared and i==0) or i*2+1>=residents:
					beds.append(area)
					continue
				for offset: float in [-.535,.535]:
					var single := area.duplicate()
					var delta := right(area.front)*offset
					single.pos += delta
					single.box = aligned(single.pos,Vector2(.976,BED.y),area.front)
					single.side_local.x -= offset
					single.slot += "_left" if offset<0. else "_right"
					single.single = true
					beds.append(single)
			return beds.size()
	return 0
