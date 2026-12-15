extends RefCounted
## Dimensioned well, authored walking line and the upper bed. Distances
## below are metres in plot axes. The house scales, the mattress does not.
var stair: Array[Vector3] = []
var balcony: Array[Vector3] = []
var bends: Array[Vector2] = []
var opening: Rect2
var head: Rect2
var _soffit_at_turn: float
var _soffit_grade: Vector2
var height: float
var bed: Dictionary
var other: Dictionary
var transit: Array[Vector3] = []

static func _xz(p: Vector3) -> Vector2:
	return Vector2(p.x,p.z)

static func _point(row: Array) -> Vector3:
	return Vector3(row[0],row[1],row[2])

func _init(plan: RefCounted, raw: Dictionary) -> void:
	var r: float = plan.ratio
	height = float(raw.height)*r
	var corner := Vector2(raw.well[0],raw.well[1])*r
	var room: Rect2 = plan.rooms[0]
	var along := Vector2.DOWN if raw.across else Vector2.RIGHT
	var down := Vector2.RIGHT if raw.across else Vector2.DOWN
	for row: Array in raw.stair: stair.append(_point(row)*r)
	for row: Array in raw.get("balcony",[]): balcony.append(_point(row)*r)
	# Keep both kinds of house viable across occupant changes. Do not
	# furnish a flight path just because the treads are absent today.
	var end := corner + down*float(raw.runs[0])*r
	opening = Rect2(room.position,end-room.position)
	plan.avoid.append(opening)
	var far := corner+along*float(raw.runs[1])*r
	head = Rect2(corner*along+room.position*down,far-corner*along-room.position*down)
	# The inclined stringer in lofts.flight hangs 193 mm below the
	# walking line. Use the design rise, independent of the lean applied
	# to the pony's waypoints higher up on the turn.
	_soffit_at_turn = (float(raw.turn)-.193)*r
	_soffit_grade = along*((float(raw.height)-float(raw.turn))/float(raw.runs[1]))
	# E's architrave narrows the approach. Stay on the room side of the
	# reveal while lining up with the first tread at the wall.
	if plan.design=="house_e":
		stair[0].z = -.949*r
		# At the corner only the post cap has begun to lean. At the top
		# the whole shoulder line follows the wall. Use the actual rise at
		# each stop rather than shifting the lower turn as far as the top.
		var rake := -.101+float(raw.get("lean_delta",0.))
		for i in range(3,stair.size()):
			stair[i].x += rake*maxf(0.,stair[i].y+.79-2.96*r)
	var foot := _xz(stair[0])
	var face: Vector2
	var at: Vector2
	var slip := RandomNumberGenerator.new()
	slip.seed = hash("loft:"+plan.key)
	match plan.design:
		"house_b":
			bends = [Vector2(-.609,.15)*r,Vector2(-.609*r,foot.y),foot]
			face = Vector2.UP
			at = Vector2(slip.randf_range(.65,1.00)*r,room.end.y-.266*r-1.05)
		"house_e":
			bends = [Vector2(foot.x,.026*r),foot]
			face = Vector2.LEFT
			at = Vector2(room.end.x-.275*r-1.05,room.end.y-.152*r-1.025-slip.randf_range(0.,.013)*r)
		"house_h":
			bends = [Vector2(-1.771*r,foot.y),foot]
			# The right edge leads to the original balcony door.
			face = Vector2.RIGHT
			at = Vector2(corner.x+.174*r+1.05,slip.randf_range(-.70,-.644)*r)
	var beside: Vector2 = at+face*1.665
	var right := Vector2(face.y,-face.x)
	var span := right.abs()*2.05+face.abs()*2.10
	var bounds := Rect2(at-span*.5,span)
	bed = {"room":0, "pos":at, "slot":"loft", "front":face, "box":bounds,
		"exit":beside,"side_local":Vector3(0.,0.,1.665),"upper":height}
	var target := Vector3(beside.x,height,beside.y)
	if plan.design=="house_b": transit.append(Vector3(stair[-1].x,height,-.88*r))
	if plan.design=="house_e": transit.append(Vector3(-3.32*r,height,stair[-1].z))
	if plan.design=="house_h":
		# Reach the upper flight or the bedroom from the same landing.
		target = balcony[0]
		bed.exit = _xz(target)
		var delta: Vector2 = bed.exit-at
		bed.side_local = Vector3(delta.dot(right),0.,delta.dot(face))
	transit.append(target)

func fits_below_stairs(box: Rect2, top: float) -> bool:
	if top<=_soffit_at_turn or not head.intersects(box): return true
	# Both layouts rise in a positive axis. Use the downhill edge of the
	# overlap so the entire top of the cabinet clears the lowest stringer.
	var edge := box.position.max(head.position)-head.position
	return top<=_soffit_at_turn+edge.dot(_soffit_grade)

func upstairs(plan: RefCounted, count: int) -> int:
	if count<2 or plan.design!="house_b" or plan.ratio<.968: return 1
	var r: float = plan.ratio
	# Broad front gable. Both beds face the same circulation strip across
	# the landing. The outer bed is reached from its inner foot corner.
	var change := Vector2(1.148*r-bed.pos.x,0.)
	bed.pos += change
	bed.box.position += change
	bed.exit += change
	transit[-1].x = bed.exit.x
	other = bed.duplicate()
	other.slot = "loft_pair"
	other.pos.x = -bed.pos.x
	other.box.position.x = other.pos.x-other.box.size.x*.5
	other.exit.x = -.435*r
	other.side_local.x = other.pos.x-other.exit.x
	return 2

func link(plan: RefCounted) -> bool:
	var at: Vector2 = plan.hubs[0]
	for point in bends:
		if not plan._free_path(at,point,plan.LANE): return false
		plan._lane(at,point)
		at = point
	return true
