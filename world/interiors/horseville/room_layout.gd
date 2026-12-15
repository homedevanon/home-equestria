extends "res://world/interiors/horseville/room_plan.gd"
## Try complete arrangements of real pieces. A use point owns the walk back
## to its room's meeting point, so adding a cabinet cannot isolate a seat.
# A pony stands between the front lip and the table. Seating._front and
# these walks use the same landing spot, including the seat cushion offset.
const LANDING := LANE + .031
const SEAT_GAP := LANDING*2. + .008
const STOVES := ["kitchen-island","compact-kitchen"]
const SEATS := ["armchair","sofa","chaise-longue","wooden-bench","floor-cushion","chair","writing-chair"]
const STORAGE := ["wardrobe","icebox","pantry","bookshelf","vanity","cradle"]
const LAMPS := ["wall-sconce","candle-niche","floor-lamp","table-lamp","pendant-lamp"]
const KEEPSAKES := ["garden-hat","dried-lavender","apple-board","garden-plate","moon-plate",
	"letter-bag","artist-palette","paper-kite","reed-pipes","porch-chimes"]
const COLLECTIONS := {
	"gardener":["garden-hat","dried-lavender","garden-plate"],
	"host":["reed-pipes","porch-chimes","garden-plate"],
	"reader":["letter-bag","moon-plate","artist-palette"],
	"baker":["apple-board","garden-plate","dried-lavender"],
	"parent":["paper-kite","porch-chimes","reed-pipes"],
	"collector":["artist-palette","moon-plate","letter-bag"]
}
const SITE_KEYS := "res://world/interiors/horseville/site_keys.json"
const INTERESTS := ["gardener","host","reader","baker","parent","collector"]
static var _keys: Dictionary
var interest: String
var preferred: String
var shelf: Array
var counter_key: String
var nursery_space: Dictionary = {}
var _placed: Dictionary = {}
var _original_lanes: int
var _fixed_boxes: int
var _seated := false
var _mats: Array[Rect2] = []

func quilt(index: int) -> String:
	var model := "single" if beds[index].has("single") else "bed"
	return model+str(posmod(hash(key+":quilt")+index,3))

func begin() -> void:
	if _keys.is_empty(): _keys = JSON.parse_string(FileAccess.get_file_as_string(SITE_KEYS))
	shelf = _keys.shelves.get(key,[])
	# Preserve station names even when the second bed needs the shorter counter.
	counter_key = STOVES[1] if key in _keys.compact else STOVES[0]
	interest = INTERESTS[posmod(hash(key+":pastime"),INTERESTS.size())]
	preferred = STOVES[int(posmod(hash("stove:"+key),5)==0 and rooms[0].get_area()<54.)]
	_original_lanes = lanes.size()
	_fixed_boxes = avoid.size()

func _shuffle(rows: Array) -> Array:
	for i in range(rows.size()-1,0,-1):
		var other := rng.randi_range(0,i)
		var record: Variant = rows[i]
		rows[i] = rows[other]
		rows[other] = record
	return rows

static func _piece(id: String, centre: Vector2, face: Vector2, room: int, lift := 0.) -> Dictionary:
	var bounds: AABB = models[id].bounds
	var offset := xz(bounds.get_center())
	if lift==0.: lift = -bounds.position.y
	var pos := centre-right(face)*offset.x-face*offset.y
	return {"id":id,"pos":pos,"yaw":atan2(face.x,face.y),"front":face,"size":bounds.size,
		"room":room,"lift":lift,"scale":1.,"box":aligned(centre,xz(bounds.size),face)}

func _overlap(box: Rect2, padding := .044) -> bool:
	for used in avoid:
		if box.grow(padding).intersects(used): return true
	return false

func _can_stand(p: Dictionary) -> bool:
	var box: Rect2 = p.box
	if not on_level(box,p.room) or not door_clear(box) or not clear_walks(box): return false
	if _overlap(box) or _on_mat(box): return false
	if not clears_overhead(box,p.room,p.size.y): return false
	if p.id in STORAGE and behind_window(box): return false
	return true

func _approach(p: Dictionary, depth := .636) -> bool:
	var face: Vector2 = p.front
	var edge: Vector2 = p.pos+face*float(models[p.id].bounds.end.z)
	var centre := edge+face*(LANDING if p.id in SEATS else depth)
	var target: Vector2 = hubs[p.room]
	var steps: Array[Vector2] = [centre]
	if p.id in STOVES or p.id in ["sofa","chaise-longue","wooden-bench","bookshelf"]:
		var spread: float = .12 if loft!=null and p.id=="compact-kitchen" else minf(.525,p.size.x*.5-.22)
		steps = [centre+right(face)*spread,centre-right(face)*spread]
	for point in steps:
		var clearance := .556 if loft!=null and p.id=="compact-kitchen" else .659
		if not rooms[p.room].grow(-clearance).has_point(point): return false
		if not _free_path(point,centre,LANE): return false
	# Do not approach a chair through its back. Keep access to both ends.
	if crosses(p.box,centre,target,LANE) or not _free_path(centre,target,LANE): return false
	p.walk = [centre,target,steps[0],steps[-1]]
	p.stand = centre
	return true

func _take(p: Dictionary) -> void:
	p.index = pieces.size()+10
	if p.id in STOVES: p.index = 0
	if p.id=="bookshelf": p.index = int(shelf[0]) if not shelf.is_empty() else 1
	pieces.append(p)
	_placed[p.id] = p
	if p.has("upper"): return
	if p.has("walk"):
		_lane(p.walk[0],p.walk[1])
		_lane(p.walk[2],p.walk[3])
	if p.has("via"): _lane(p.walk[1],p.via)
	if p.id.begins_with("rug-") or p.id=="doormat": _mats.append(p.box)
	elif not p.get("mounted",false): avoid.append(p.box)

func _rewind() -> void:
	pieces.clear()
	_placed.clear()
	_seated = false
	_mats.clear()
	lanes.resize(_original_lanes)
	avoid.resize(_fixed_boxes)

func _walls_for(id: String, dense: bool, near: Vector2, room: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var size := xz(models[id].bounds.size)
	for i in flat.size():
		if room>=0 and room!=i: continue
		var area := flat[i]
		for face: Vector2 in FACES:
			# Never put a free-standing cabinet with its back to the open arch.
			if i==1 and face==normal: continue
			var along := right(face)
			var span := along.abs().dot(area.size)-size.x
			if span<0. or face.abs().dot(area.size)<size.y: continue
			var base := _towards(area,face)+face*(size.y*.5)
			var count := maxi(1,ceili(span/(.315 if dense else .85)))
			var shift := rng.randf_range(.1,.9)
			for j in count+1:
				var slide := clampf((j+shift-.5)/count,0.,1.)
				var centre := base+along*(slide-.5)*span
				var box := aligned(centre,size,face)
				if not clears_overhead(box,i,models[id].bounds.size.y):
					centre += face*(DRAPE-WALL+.008)*ratio
					box = aligned(centre,size,face)
				if i==0 and -face==normal:
					var half := size.x*.5+arch_span
					if absf((centre-arch_mid).dot(along))<half+.073: continue
				if _overlap(box) or _on_mat(box) or not door_clear(box) or not clear_walks(box): continue
				var p := _piece(id,centre,face,i)
				if id in ["armchair","chaise-longue","chair","floor-cushion","planter","toy-chest","pull-snail"]:
					# Pull a reading chair away from the wall and turn it in.
					var angle := rng.randf_range(.056,.277)
					var turn := face.rotated(signf(face.cross(hubs[i]-centre))*angle)
					var towards := centre+face*(size.x*.5*sin(angle)+.04)
					var angled := _piece(id,towards,turn,i)
					if _can_stand(angled): p = angled
				if not on_level(box,i) or not clears_overhead(box,i,p.size.y): continue
				if (id in STORAGE or id=="fireplace") and behind_window(box): continue
				if id in STOVES or id in SEATS or id in ["bookshelf","fireplace","writing-desk","dining-table","round-cafe-table","coffee-table"]:
					if not _approach(p): continue
				var score := rng.randf()
				if near.is_finite():
					if id in ["icebox","pantry"] and centre.distance_to(near)>2.95: continue
					if id in ["cradle","wardrobe","vanity"] and centre.distance_to(near)>4.35: continue
				if near.is_finite(): score -= centre.distance_to(near)*.57
				if id in STOVES:
					if behind_window(box): score -= .71
					for bed in bed_areas:
						if bed.room==i:
							score -= .44
							score += minf(3.6,centre.distance_to(bed.pos))*.43
							if gap2(bed.box,p.pos)<1.24: score -= 1.2
						else: score += 1.81
				if id in SEATS and behind_window(box): score += .28
				p.score = score
				result.append(p)
	result.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.score>b.score)
	return result

func along_wall(id: String, near := Vector2.INF, room := -1, dense := false) -> bool:
	var choices := _walls_for(id,dense,near,room)
	if choices.is_empty(): return false
	_take(choices[0])
	return true

func _required_table() -> bool:
	if not along_wall("coffee-table",entry,-1,true): return false
	_placed["coffee-table"].welcome_table = true
	return true

func _shelve() -> bool:
	if shelf.is_empty() or along_wall("bookshelf",Vector2.INF,-1,true): return true
	if loft==null or design!="house_e": return false
	# The narrow annex has windows on three sides. Leave the fabric and
	# the cooking space clear and put this case against the loft rail.
	var centre := Vector2(loft.bed.box.position.x-.749,-.052*ratio)
	var p := _piece("bookshelf",centre,Vector2.DOWN,0)
	p.upper = loft.height
	p.lift += loft.height
	p.stand = centre+Vector2.DOWN*.884
	_take(p)
	return true

func essentials(welcome: bool) -> bool:
	# Shelf and station slot numbers predate this kit. Fit them first.
	_rewind()
	rng.seed = hash("furnish:"+key)
	for id: String in [preferred,STOVES[1-STOVES.find(preferred)]]:
		var counters := _walls_for(id,true,Vector2.INF,-1)
		for stove in counters:
			_take(stove)
			if _shelve() and (not welcome or _required_table()):
				# On the smaller plans, check a complete arrangement before
				# accepting a counter. Its long edge can otherwise rule out
				# every chair after a welcome table has claimed the short bay.
				if not _tight() or (seat() and standing_light()): return true
			_rewind()
	return false

# The tops are the contact planes from the Blender models. The writing desk's
# rear letter tray and the clock's roof extend beyond those contact planes.
const TOP := {"bedside-table":.544,"dresser":.805,"writing-desk":.812,
	"coffee-table":.4456,"round-cafe-table":.7466,"dining-table":.774}

func _on_top(support: Dictionary, id: String) -> bool:
	if support.has("decoration") or support.has("welcome_table"): return false
	# E often has room for just one high wall ornament. Use its clear
	# dresser top for a second clue about who lives there, independently
	# of the stream that lays out the counter, seat and lamp.
	if support.id=="dresser" and design=="house_e":
		var objects := ["posy","yarn-basket","fruit-dish","lemonade","preserves"]
		var pick := ("serving:"+key+":dresser").sha256_buffer()[0]%objects.size()
		if not _placed.has(objects[pick]): id = objects[pick]
	var y: float = TOP[support.id]+support.lift+.0002
	var face: Vector2 = support.front
	var offset := Vector2.ZERO
	if support.id=="writing-desk": offset = Vector2(-.049,.101)
	if support.id in ["dresser","dining-table"]: offset.x = rng.randf_range(-.21,.21)
	var at: Vector2 = support.pos+right(face)*offset.x+face*offset.y
	var b: AABB = models[id].bounds
	var centre := at+right(face)*b.get_center().x+face*b.get_center().z
	var p := _piece(id,centre,face,support.room,y)
	if not support.box.encloses(p.box): return false
	if support.has("upper"): p.upper = support.upper
	elif not clears_overhead(p.box,p.room,y+b.end.y): return false
	p.mounted = true
	p.support = support.index
	support.decoration = id
	_take(p)
	return true

func _setting(table: Dictionary, fallback: String) -> void:
	# A breakfast table can carry preserves or a pie. Save the owners'
	# needlework for low tables. No choosing from the welcome surface.
	var other := "cottage-tea-set" if fallback=="fruit-dish" else "fruit-dish"
	var options := ["lemonade","baked-pie","preserves",fallback,other]
	if table.id=="coffee-table": options[2] = "yarn-basket"
	var roll := ("serving:"+key+":"+str(table.id)).sha256_buffer()
	var first := int(roll[0])%options.size()
	for i in options.size():
		var selected: String = options[(first+i)%options.size()]
		if not _placed.has(selected) and _on_top(table,selected): return
	_on_top(table,fallback)

func _step_beside(p: Dictionary, id: String, direction: int) -> bool:
	var dist: float = SEAT_GAP+models[id].bounds.end.z
	var side: Vector2 = right(p.front)*direction
	var near_end: Vector2 = p.box.get_center()+side*(p.size.x*.5+dist)
	var face := -side
	var item := _piece(id,near_end,face,p.room)
	if not _can_stand(item) or not _at_table(item,p): return false
	_take(item)
	return true

func _at_table(item: Dictionary, table: Dictionary) -> bool:
	var face: Vector2 = item.front
	var stand: Vector2 = item.pos+face*(models[item.id].bounds.end.z+LANDING)
	if not rooms[item.room].grow(-.659).has_point(stand): return false
	var hub := hubs[item.room]
	for inset: float in [0.,.864,-.864]:
		var side := stand+right(face)*inset
		if not rooms[item.room].grow(-.659).has_point(side): continue
		if not _free_path(stand,side,LANE) or not _free_path(side,hub,LANE): continue
		if crosses(item.box,side,hub,LANE): continue
		if crosses(table.box,stand,side,LANE) or crosses(table.box,side,hub,LANE): continue
		item.walk = [stand,side,stand,stand]
		item.via = hub
		item.stand = stand
		return true
	return false

func _chair_at(p: Dictionary) -> void:
	for signum: int in _shuffle([1,-1]):
		if _step_beside(p,"chair",signum) and p.id=="round-cafe-table": return

func _goal(id: String, near := Vector2.INF, room := -1, dense := false) -> bool:
	if _placed.has(id): return false
	if id=="writing-desk":
		var desks := _walls_for(id,true,near,room)
		if desks.is_empty(): return false
		for desk in desks:
			var q := _piece("writing-chair",desk.pos+desk.front*(models[desk.id].bounds.end.z+SEAT_GAP+models["writing-chair"].bounds.end.z),-desk.front,desk.room)
			if not _can_stand(q) or not _at_table(q,desk): continue
			desk.erase("walk")
			desk.stand = q.stand
			_take(desk)
			_take(q)
			_on_top(desk,"journal")
			return true
		_take(desks[0])
		_on_top(desks[0],"journal")
		return true
	if not along_wall(id,near,room,dense): return false
	var p: Dictionary = _placed[id]
	match id:
		"round-cafe-table","dining-table":
			_chair_at(p)
			_setting(p,"fruit-dish" if rng.randf()<.39 else "cottage-tea-set")
		"dresser","coffee-table":
			if rng.randf()<.73:
				if id=="dresser": _on_top(p,"posy")
				else: _setting(p,"cottage-tea-set")
		"sofa":
			var foot: Vector2 = p.pos+p.front*2.35
			if rooms[p.room].grow(-.49).has_point(foot) and _free_path(foot,p.stand,LANE):
				_lane(foot,p.stand)
				p.sleep_couch = true
	return true

func _table_lamp() -> bool:
	for bed in bed_areas:
		if bed.has("upper"): continue
		for signum: int in _shuffle([1,-1]):
			var bounds: AABB = models["bedside-table"].bounds
			var near_head: Vector2 = bed.pos-bed.front*(BED.y-bounds.size.z)*.5
			var centre: Vector2 = near_head+right(bed.front)*signum*(BED.x*.5+bounds.size.x*.5+.083)
			var table := _piece("bedside-table",centre,bed.front,bed.room)
			if not _can_stand(table) or not clears_overhead(table.box,table.room,1.17): continue
			_take(table)
			if _on_top(table,"table-lamp"): return true
	return false

func standing_light() -> bool:
	if _placed.has("floor-lamp") or _placed.has("table-lamp"): return true
	if rng.randf()<.72 and _table_lamp(): return true
	if along_wall("floor-lamp",bed_areas[0].pos,-1,true): return true
	for table in _walls_for("bedside-table",true,bed_areas[0].pos,-1):
		if not clears_overhead(table.box,table.room,1.17): continue
		_take(table)
		if _on_top(table,"table-lamp"): return true
	return false

func _over_other(p: Dictionary, margin: float) -> bool:
	if loft!=null and p.room==0:
		if p.id=="pendant-lamp" or loft.opening.intersects(p.box) or loft.head.intersects(p.box): return true
	var bounds: AABB = models[p.id].bounds
	var lo := elevate(p.room,p.lift+bounds.position.y)
	var hi := elevate(p.room,p.lift+bounds.end.y)
	for bed in bed_areas:
		if not bed.has("upper") and bed.box.intersects(p.box.grow(margin)) and lo<elevate(bed.room,1.19): return true
	# Protect the view from the room too. A shallow plate can physically fit
	# in the gap behind a bookcase without ever being visible or reachable.
	var view: Rect2 = p.box.grow(margin)
	if p.id!="pendant-lamp": view = view.expand(view.get_center()+p.front*.79)
	for q in pieces:
		if not q.box.intersects(view): continue
		var other: AABB = models[q.id].bounds
		var other_y := elevate(q.room,q.lift)
		var top := maxf(1.29,other.end.y) if q.id in STOVES else other.end.y
		if lo<other_y+top+margin and hi>other_y+other.position.y-margin: return true
	return false

func hang(id: String, near := Vector2.INF) -> bool:
	if _placed.has(id): return false
	if id=="pendant-lamp":
		for row: Array in _shuffle(bays.pendants.duplicate()):
			var at := Vector2(row[1],row[2])*ratio
			var p := _piece(id,at,Vector2.DOWN,int(row[0]),row[3]*ratio-.0072)
			p.pos = at
			if p.lift<3.23 or _over_other(p,.12): continue
			p.mounted = true
			_take(p)
			return true
		return false
	var bounds: AABB = models[id].bounds
	var best := {}
	var weight := -INF
	for span: Array in bays.bays:
		var room := int(span[0])
		var face := ahead(span[1])
		var width: float = span[4]*ratio
		if width<bounds.size.x+.018: continue
		var wall := Vector2(span[2],span[3])*ratio
		var centre := wall+face*(bounds.get_center().z-bounds.position.z+.0002)
		var y := rng.randf_range(1.59,1.72)
		if id in LAMPS: y = rng.randf_range(1.66,1.76)
		if id=="cottage-crockery-rack": y = 1.68
		y = clampf(y,ratio*.985-bounds.position.y,ratio*2.246-bounds.end.y)
		var p := _piece(id,centre,face,room,y)
		if not door_clear(p.box) or _over_other(p,.065): continue
		var rank := rng.randf()
		if near.is_finite(): rank -= centre.distance_to(near)*.57
		if id in LAMPS: rank -= width*.63
		if rank>weight:
			best = p
			weight = rank
	if best.is_empty(): return false
	best.mounted = true
	_take(best)
	return true

func lights() -> void:
	if not _placed.has("floor-lamp") and not _placed.has("table-lamp"):
		standing_light()
	var light := "candle-niche" if rng.randf()<.38 else "wall-sconce"
	if rng.randf()<.28 and hang("pendant-lamp"): return
	if not hang(light,entry) and not hang("wall-sconce",entry): hang("pendant-lamp")

func _on_mat(box: Rect2) -> bool:
	for mat in _mats:
		if mat.intersects(box.grow(.027)): return true
	return false

func _carpet(id: String, room: int, at: Vector2, face: Vector2, factor: float) -> bool:
	var b: AABB = models[id].bounds
	var box := aligned(at,xz(b.size)*factor,face)
	if not on_level(box,room) or _overlap(box,.027) or _on_mat(box): return false
	# Tall-sill houses can fit a mat under the moving leaf. The remaining
	# houses keep their rugs entirely behind its reach.
	if design not in ["house_a","house_b","house_c"] and not door_clear(box): return false
	var p := _piece(id,at,face,room)
	p.pos = at
	p.box = box
	p.scale = factor
	p.lift = -b.position.y*factor
	p.size = b.size*factor
	_take(p)
	return true

func rugs() -> void:
	var variants := _shuffle(["rug-round","rug-petals","rug-oval","rug-runner"])
	for i in rooms.size():
		var used := false
		var face := Vector2.RIGHT if rooms[i].size.x>rooms[i].size.y else Vector2.DOWN
		var area := rooms[i].get_area()
		var factors := [1.09,.9,.715,.596]
		if area>31.: factors.push_front(1.37)
		if area>56.: factors.push_front(1.72)
		if area<54. and pieces.any(func(p: Dictionary) -> bool: return p.room==i and p.has("on_rug")): continue
		for scale: float in factors:
			for id: String in variants:
				if id=="rug-runner" and scale>1.12: continue
				var offset := Vector2(rng.randf_range(-.12,.12),rng.randf_range(-.12,.12))
				var at := hubs[i]+offset
				var poses := [at,hubs[i],hubs[i]+face*.31,hubs[i]-face*.31]
				for v: Vector2 in poses:
					if _carpet(id,i,v,face,scale):
						used = true
						break
				if used: break
			if used: break
		variants.reverse()
	var inward := .87 if design in ["house_b","house_c"] else .59
	_carpet("doormat",0,door-Vector2.DOWN*inward,Vector2.DOWN,1.)

func seat() -> bool:
	if _seated: return true
	var lounge := ["sofa","sofa","armchair","chaise-longue","wooden-bench","floor-cushion"]
	var preferred_seat: String = lounge[rng.randi_range(0,lounge.size()-1)]
	for id: String in [preferred_seat,"sofa","armchair","chaise-longue","wooden-bench","chair","floor-cushion"]:
		if _goal(id,Vector2.INF,-1,id=="chair" or id=="floor-cushion"):
			_seated = true
			return true
	return false

func interests() -> Array:
	var extras := _shuffle(["icebox","vanity","dresser","wardrobe","pantry","fireplace",
		"planter","coffee-table","bookshelf","round-cafe-table","wooden-bench"])
	var sets := {
		"gardener":["planter","round-cafe-table","dresser"],
		"host":["dining-table","chair","fireplace","wooden-bench"],
		"reader":["bookshelf","writing-desk","armchair"],
		"baker":["dining-table","pantry","icebox"],
		"parent":["toy-chest","pull-snail","wardrobe"],
		"collector":["vanity","bookshelf","writing-desk","dresser"]
	}
	return sets[interest]+extras

func finish_piece(id: String) -> void:
	var near := Vector2.INF
	var stove: Dictionary = _placed.get(STOVES[0],_placed.get(STOVES[1],{}))
	match id:
		"icebox","pantry","dining-table":
			if id!="dining-table" and _placed.has("icebox") and interest!="baker": return
			_goal(id,stove.pos,stove.room)
			return
		"wardrobe","dresser","vanity","cradle","toy-chest": near = bed_areas[0].pos
		"pull-snail":
			if not _placed.has("toy-chest"): return
			near = _placed["toy-chest"].pos
		"bookshelf":
			if _placed.has("writing-desk"): near = _placed["writing-desk"].pos
		"coffee-table","round-cafe-table":
			if _placed.has("round-cafe-table") or _placed.has("coffee-table") and not _placed["coffee-table"].has("welcome_table"): return
			if _placed.has("sofa"): near = _placed.sofa.pos
			if _placed.has("dining-table"): return
	_goal(id,near)

func _loft_rug() -> void:
	if not loft: return
	var n := posmod(hash(key+":loft rug"),7)
	if n==0: return
	var top := loft.height
	var face := Vector2.DOWN
	var id: String = ["rug-oval","rug-petals","rug-round"][n%3]
	var region: Rect2
	match design:
		"house_b":
			id = "rug-runner" if n<5 else "rug-oval"
			if id=="rug-runner": face = Vector2.RIGHT
			region = Rect2(-.786*ratio,-1.308*ratio,2.776*ratio,loft.bed.box.position.y+1.222*ratio)
		"house_e":
			# The western end is clear of both stair rails and the shelf.
			region = Rect2(-3.47*ratio,.334*ratio,loft.bed.box.position.x+3.354*ratio,1.307*ratio)
		"house_h":
			top = loft.balcony[-1].y
			region = Rect2(-2.78,1.336,2.25,1.659)
			region = Rect2(region.position*ratio,region.size*ratio)
	var b: AABB = models[id].bounds
	var room_for := region.size/aligned(Vector2.ZERO,xz(b.size),face).size
	var scale := minf(room_for.x,room_for.y)*(.84+.021*n)
	var p := _piece(id,region.get_center(),face,0)
	p.pos = region.get_center()
	p.size = b.size*scale
	p.box = aligned(p.pos,xz(p.size),face)
	p.upper = top
	p.scale = scale
	p.lift = top-b.position.y*scale
	_take(p)

func _nightstand() -> void:
	if loft==null or not loft.other.is_empty(): return
	var bed := loft.bed
	# In E the ledge next to the bed extends back over the first flight.
	var near_head: Vector2 = bed.pos-bed.front*.757
	var centre: Vector2 = near_head+right(bed.front)*1.39
	var face: Vector2 = bed.front
	var top := loft.height
	if design=="house_b":
		# The full bedside strip is clear in B. Some readers want the lamp
		# by their pillow, others farther down the side of the mattress.
		var slot := ("bedside:"+key).sha256_buffer()[0]%4
		centre += face*(.185*slot)
	if design=="house_e": centre = near_head-right(face)*1.39
	if design=="house_h":
		# H's bed abuts a solid rise. Light its higher window seat instead.
		centre = Vector2(.61,2.76)*ratio
		top = loft.balcony[-1].y
		face = Vector2.LEFT
	var table := _piece("bedside-table",centre,face,0)
	table.upper = top
	table.lift += top
	_take(table)
	_on_top(table,"table-lamp")

func details() -> void:
	_nightstand()
	_loft_rug()
	var stove: Dictionary = _placed.get(STOVES[0],_placed.get(STOVES[1],{}))
	var pictures := _shuffle(["picture-hills","picture-night","clock"])
	if interest=="baker" or rng.randf()<.63: hang("cottage-crockery-rack",stove.pos)
	for id: String in pictures:
		if hang(id,bed_areas[0].pos) and rng.randf()<.48: break
	if rooms.size()>1: hang("wall-sconce" if _placed.has("candle-niche") else "candle-niche",hubs[1])
	rugs()
	# Give quieter corners the things the residents actually use. Use an
	# independent stream so adding a keepsake never moves a bed or book.
	rng.seed = hash("keepsakes:"+key)
	var choices := _shuffle(KEEPSAKES.duplicate())
	# One clue to the household's interest, then a different pastime.
	if rng.randf()<.75: choices.push_front(_shuffle(COLLECTIONS[interest].duplicate())[0])
	var count := 0
	var target := 2 if rooms.size()>1 or rng.randf()<.37 else 1
	for id: String in choices:
		var near := entry
		if id in ["moon-plate","paper-kite","reed-pipes"]: near = bed_areas[0].pos
		if id in ["garden-plate","apple-board","dried-lavender"]: near = stove.pos
		if id=="artist-palette" and _placed.has("writing-desk"): near = _placed["writing-desk"].pos
		if hang(id,near): count += 1
		if count>=target: break

func limit() -> int:
	var area := 0.
	for r in rooms: area += r.get_area()
	return clampi(roundi(area*.24)+rng.randi_range(2,5),7,25)

# Reserve an entire sitting or dining group before fitting the cupboards.
# A table can stand at a window, or face the seats across an open strip.
func gathering() -> bool:
	var food := interest in ["baker","host"]
	var tablet := "dining-table" if food else "coffee-table"
	if _placed.has(tablet): tablet = "round-cafe-table"
	var sets := _shuffle(["wooden-bench","chair","armchair"] if food else ["armchair","chaise-longue","sofa"])
	var tries := 0
	var size := xz(models[tablet].bounds.size)
	for id: String in sets:
		for seat_at in _walls_for(id,false,Vector2.INF,-1):
			var room: int = seat_at.room
			if rooms[room].get_area()<15.: continue
			var face: Vector2 = seat_at.front
			var side := right(face)
			var depth: float = models[seat_at.id].bounds.end.z
			var spacing := SEAT_GAP+rng.randf_range(0.,.025)
			var ahead_of: Vector2 = seat_at.pos+face*(depth+spacing+size.y*.5)
			for offset: float in [0.,.31,-.31]:
				var centre := ahead_of+side*offset
				var table := _piece(tablet,centre,face,room)
				if not _can_stand(table) or not _at_table(seat_at,table): continue
				var room_to_side: float = maxf(0.,seat_at.size.x*.5-.48)
				if room_to_side>0.:
					var a: Vector2 = seat_at.stand+side*room_to_side
					var b: Vector2 = seat_at.stand-side*room_to_side
					if not _free_path(a,b,LANE) or crosses(table.box,a,b,LANE): continue
					seat_at.walk[2] = a
					seat_at.walk[3] = b
				_take(seat_at)
				_seated = true
				for factor: float in [1.26,1.07,.86]:
					if _carpet("rug-oval" if food else "rug-round",room,centre,face,factor):
						# The star is 1 mm higher than the surrounding weave.
						table.lift = (.0155 if food else .01615)*factor
						table.on_rug = true
						break
				_take(table)
				_setting(table,"fruit-dish" if rng.randf()<.31 else "cottage-tea-set")
				for direction: int in _shuffle([1,-1]):
					if _step_beside(table,"chair" if food else "floor-cushion",direction): break
				return true
			tries += 1
			if tries>20: return false
	return false

func _tight() -> bool:
	return flat[0].get_area()<26. or bed_areas.size()>1

func priorities() -> Array:
	var essential_count := pieces.size()
	var tight := _tight()
	# A decorating seed cannot decide who needs a crib. The market carries one.
	nursery_space.clear()
	if interest == "parent":
		# Leave the former bay open for a later purchase. Preserve the other
		# furnishings, door sweep and traffic lanes when a family moves in.
		var bays_for_delivery := _walls_for("cradle", false, bed_areas[0].pos, -1)
		if not bays_for_delivery.is_empty():
			nursery_space = bays_for_delivery[0]
			avoid.append(nursery_space.box)
	if interest=="reader": finish_piece("writing-desk")
	var grouped := _seated or common_room()
	if rooms[0].get_area()>54. or interest=="baker": _scullery()
	if not grouped: grouped = gathering()
	var first := grouped or tight or rng.randf()<.37
	if first and not grouped: seat()
	if not tight: standing_light()
	if rng.randf()<.71: _scullery()
	var order := interests()
	if not first:
		finish_piece(order.pop_front())
		seat()
	if not _seated and not pieces.any(func(p: Dictionary) -> bool: return p.id in SEATS):
		# A welcome table and the optional scullery can use the last seat
		# bay even on a large plan. Keep the accepted kitchen, shelf and
		# welcome surface, then reserve the seat before retrying extras.
		var fixed := pieces.slice(0,essential_count)
		_rewind()
		for p: Dictionary in fixed: _take(p)
		seat()
		standing_light()
		return interests()
	return order

func _scullery() -> void:
	var stove: Dictionary = _placed.get(STOVES[0],_placed.get(STOVES[1],{}))
	var face: Vector2 = stove.front
	for side: int in _shuffle([-1,1]):
		for kind: String in ["icebox","pantry","dresser"]:
			if _placed.has(kind): continue
			var ext := xz(models[kind].bounds.size)
			var width: float = (stove.size.x+ext.x)*.5+rng.randf_range(.053,.138)
			var mid: Vector2 = stove.box.get_center()+side*width*right(face)
			mid += face*((ext.y-stove.size.z)*.5)
			var p := _piece(kind,mid,face,stove.room)
			if not _can_stand(p): continue
			_take(p)
			if kind=="dresser": _on_top(p,"fruit-dish" if not _placed.has("fruit-dish") else "posy")
			break

func _opposite(table: Dictionary, face: Vector2, id: String, slip: float) -> Dictionary:
	var half := float(table.size.z)*.5
	var edge: float = models[id].bounds.end.z
	var at: Vector2 = table.pos-face*(half+edge+SEAT_GAP)+right(face)*slip
	var p := _piece(id,at,face,table.room)
	if not _can_stand(p) or not _at_table(p,table): return {}
	var span := maxf(0.,float(p.size.x)*.5-.485)
	var a: Vector2 = p.stand+right(face)*span
	var b: Vector2 = p.stand-right(face)*span
	if not _free_path(a,b,LANE) or crosses(table.box,a,b,LANE): return {}
	p.walk[2] = a
	p.walk[3] = b
	return p

# A hall can accommodate seating on both sides of a table. Try the clear
# quarters first. The centre stays open for traffic between the door and bed.
func common_room() -> bool:
	var room := flat[0]
	var side := Vector2.RIGHT if room.size.x>room.size.y else Vector2.DOWN
	var face := right(side)
	if room.size.dot(face.abs())<4.86 or room.size.dot(side)<6.5: return false
	var meal := interest in ["host","baker","parent"]
	var centrepiece := "dining-table" if meal else "coffee-table"
	if _placed.has(centrepiece): centrepiece = "round-cafe-table"
	var left := _shuffle(["wooden-bench","chair"] if meal else ["sofa","chaise-longue"])
	var right_seat := _shuffle(["chair","wooden-bench"] if meal else ["armchair","floor-cushion"])
	var reach := room.size.dot(side)
	for signum: int in _shuffle([1,-1]):
		for spread: float in [.27,.373,.321,.215,.39]:
			for longitudinal: float in [0.,.275,-.275,.55,-.55]:
				var at := room.get_center()+side*reach*spread*signum+face*longitudinal
				var table := _piece(centrepiece,at,face,0)
				if not _can_stand(table): continue
				for pair: int in [1,-1]:
					for style in 2:
						var a := _opposite(table,face*pair,left[style],rng.randf_range(-.154,.154))
						if a.is_empty(): continue
						var b := _opposite(table,-face*pair,right_seat[style],rng.randf_range(-.105,.105))
						if b.is_empty(): continue
						_take(a)
						_take(b)
						_seated = true
						for scale: float in [1.53,1.34,1.15,.94,.749]:
							if not _carpet("rug-oval" if meal else "rug-petals",0,at,face,scale): continue
							table.lift = .0155*scale
							table.on_rug = true
							break
						_take(table)
						_setting(table,"fruit-dish" if meal else "cottage-tea-set")
						return true
	return false
