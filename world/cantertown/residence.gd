extends "res://world/buildings/house_interior.gd"
## A persistent address, with a doorway and a route to each actual bed.
## Players and residents use the same streamed room, doors and furniture.
const ADDRESSES := preload("res://world/cantertown/addresses.gd")
const MOTION := preload("res://world/household/motion.gd")
var lot: RefCounted
var street: Node3D
var people: Node
var occupied: Node3D
var layout: Dictionary
var routes: Array[PackedVector3Array] = []
var outlines: Array[PackedVector2Array] = []
var primary := "Door_0_0_0"
var _passages := {}
var _lease_until := 0
var _opened := {}
var _held_by := {}
var _recheck := 0
var _front_out := Vector3.BACK
var _max_range := 0.

static func _point(p: Array) -> Vector3:
	return Vector3(p[0], p[1], p[2])


func assign(block: Node3D, home: RefCounted, population: Node) -> void:
	street = block
	lot = home
	people = population
	layout = ADDRESSES.plan(lot.design)
	transform = lot.pose
	doorway = _point(layout.door)
	_front_out = _point(layout.face)
	door_width = layout.door_width
	approach = doorway + _front_out * (2.399 if doorway.y > .095 else 1.503)
	approach.y = 0.
	floor_y = layout.levels[0]
	_ceiling_y = layout.levels.back() + 2.55
	_max_range = pow(lot.origin.distance_to(lot.pose.origin) + lot.half.length() + 1., 2.)
	for outline: Array in layout.floor:
		var poly := PackedVector2Array()
		for pair: Array in outline: poly.append(Vector2(pair[0], -pair[1]))
		var rect := Rect2(poly[0],Vector2.ZERO)
		for point: Vector2 in poly: rect = rect.expand(point)
		outlines.append(poly)
		floors.append(rect)
	for item: Dictionary in layout.beds:
		var lane := PackedVector3Array()
		for p: Array in item.path: lane.append(_point(p))
		routes.append(lane)
	name = "Residence%d" % street.get_child_count()
	street.add_child(self)
	refresh_population(population)


func _ready() -> void:
	furnish = false
	_bed_settled = true
	_floor_fitted = true
	_furnished = true
	furnish_done = true
	set_process(false)
	add_to_group("capital_addresses")


func refresh_population(population: Node) -> void:
	if is_instance_valid(population):
		people = population
		set_sleepers(population.residents_of(lot.id))


func set_sleepers(ids: Array) -> void:
	_sleepers = ids.duplicate()
	_sleepers.sort()


func attach_room(room: Node3D) -> void:
	occupied = room
	bed = null
	_extra_beds.clear()
	for i in layout.beds.size():
		var node := room.items.get(str(layout.beds[i].key)) as Node3D
		if not node:
			push_error("[homes] Missing bed at " + lot.id)
			continue
		node.set_meta("house", self)
		node.set_meta("side_local", node.to_local(to_global(routes[i][-1])))
		if i == 0: bed = node
		else: _extra_beds.append(node)
	if not is_in_group("house_interiors"): add_to_group("house_interiors")


func detach_room() -> void:
	if is_in_group("house_interiors"): remove_from_group("house_interiors")
	bed = null
	_extra_beds.clear()
	occupied = null
	_passages.clear()
	_opened.clear()
	_held_by.clear()
	_lease_until = 0
	set_process(false)


func reserved() -> bool:
	if Time.get_ticks_msec() < _lease_until: return true
	if not is_instance_valid(people): return false
	for id: String in _sleepers:
		var actor := people.live.get(id, {}).get("actor") as Node3D
		if is_instance_valid(actor) and actor.is_inside_tree() and contains(actor.global_position): return true
	return false


func place_id() -> String: return lot.id
func label() -> String: return "%s · %s" % [str(lot.record.way).capitalize(),str(lot.id).get_slice("-",str(lot.id).count("-"))]
func door() -> Node: return self
func _reach_squared() -> float: return _max_range
func inside() -> Vector3: return to_global(_point(layout.inside))
func center() -> Vector3: return to_global(approach)
func outside() -> Vector3: return to_global(approach)
func fits(profile: Resource) -> bool: return door_width > profile.radius * 2. + .08 and profile.clearance < 2.25

func contains(point: Vector3, lighting := false) -> bool:
	if not point.is_finite(): return false
	var p := to_local(point)
	var section := Vector2(p.x,p.z)
	if p.y < floor_y - .21 or p.y > _ceiling_y: return false
	for i in range(outlines.size() - 1, -1, -1):
		if p.y + .17 < float(layout.levels[i]): continue
		if Geometry2D.is_point_in_polygon(section, outlines[i]): return true
		if i == 0 or p.y > float(layout.levels[i]) + .29: break
	return false


func _bed_index(id: String) -> int:
	return clampi(_sleepers.find(id),0,routes.size()-1)


func bed_shared(_id: String) -> bool: return false


func ensure_bed(id := "") -> Node3D:
	_lease_until = Time.get_ticks_msec() + 3200
	if not is_instance_valid(occupied):
		if not is_instance_valid(street) or not street.is_inside_tree(): return null
		street.prepare_house(lot)
	if not is_instance_valid(occupied): return null
	var i := _bed_index(id)
	return occupied.items.get(str(layout.beds[i].key)) as Node3D


func bed_side(id := "") -> Vector3:
	return to_global(routes[_bed_index(id)][-1])


func _admit(key: String, pony: Node3D) -> bool:
	if not is_instance_valid(occupied) or not occupied.rows.has(key): return false
	var now := Time.get_ticks_msec()
	if not occupied.active(key):
		occupied._opening(key)
		_opened[key] = true
	_held_by[key] = now + 1200
	_lease_until = now + 3200
	set_process(true)
	if key == primary: _passages[pony.get_instance_id()] = now + 1100
	var leaf: Node3D = occupied.items[key]
	if leaf.has_meta("movement"):
		var swing := leaf.get_meta("movement") as Tween
		if is_instance_valid(swing) and swing.is_running(): return false
	return occupied.active(key)


## True when the house is furnished. Otherwise it is put together over the next frames, ask again.
func stands() -> bool:
	if is_instance_valid(occupied): return true
	# The claim starts now: a house that is ready one tick before she asks again must not close.
	_lease_until = Time.get_ticks_msec() + 3200
	return street.admit(lot)


func request_passage(pony: Node3D) -> bool:
	return stands() and _admit(primary,pony)


func release_passage(pony: Node) -> void:
	if is_instance_valid(pony): _passages.erase(pony.get_instance_id())


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if now < _recheck: return
	_recheck = now + 240
	for token: int in _passages.keys():
		if now > int(_passages[token]) or not is_instance_id_valid(token): _passages.erase(token)
	for key: String in _held_by.keys():
		if now < int(_held_by[key]) or (key == primary and not _passages.is_empty()): continue
		if _opened.has(key) and occupied.active(key):
			if not MOTION.safe_close(occupied.items[key],occupied.rows[key]): continue
			var data: Dictionary = occupied.rows[key]
			if absf(float(data.side)) == 2.:
				var mate := key.left(-1) + str(1-int(data.leaf))
				if occupied.items.has(mate) and not MOTION.safe_close(occupied.items[mate],occupied.rows[mate]): continue
			occupied._opening(key)
		_opened.erase(key)
		_held_by.erase(key)
	if _held_by.is_empty(): set_process(false)


func departure_waypoint(_pony: Node3D, at: Vector3, to: Vector3, _memo: Variant = null) -> Vector3:
	return local_waypoint(at,to)


func local_waypoint_for(pony: Node3D, from: Vector3, to: Vector3) -> Vector3:
	if is_instance_valid(occupied):
		for key: String in occupied.rows:
			var d: Dictionary = occupied.rows[key]
			if d.action != "door" or d.get("exterior",false) or int(d.get("leaf",0)) != 0: continue
			var panel := occupied.items[key] as Node3D
			var near := panel.to_local(from)
			if absf(near.y) < 1.3 and absf(near.z) < 1.42 and absf(near.x)<float(d.width)+.45:
				_admit(key,pony)
	if pony.has_meta("fixture_route"):
		var trip: Dictionary = pony.get_meta("fixture_route")
		var path: PackedVector3Array = trip.path
		if trip.house==get_instance_id() and path.size()>=2 and path[-1].is_equal_approx(to) and pony.get_node("Navigator").command_owner==trip.op:
			var best := INF
			var next := 1
			for i in range(1,path.size()):
				var gap := from.distance_squared_to(Geometry3D.get_closest_point_to_segment(from,path[i-1],path[i]))
				if gap<=best:
					next=i
					best=gap
			if next<path.size()-1 and from.distance_to(path[next])<.28: next+=1
			return path[next]
	return local_waypoint(from,to)


func local_waypoint(from: Vector3, to: Vector3) -> Vector3:
	# Pick the lane of the destination mattress. To leave, trace the
	# resident's nearest lane backwards to the front doorway.
	var local := to_local(from)
	var goal := to_local(to)
	var leaving := goal.distance_to(_point(layout.inside)) < .75
	var best := INF
	var lane := PackedVector3Array()
	for path: PackedVector3Array in routes:
		var d := goal.distance_squared_to(path[-1])
		if leaving:
			d = INF
			for p: Vector3 in path: d = minf(d,p.distance_squared_to(local))
		if d < best:
			lane = path
			best = d
	if lane.is_empty() or (not leaving and best > 2.25): return to
	if leaving:
		lane = lane.duplicate()
		lane.reverse()
	var index := 0
	var near := INF
	for i in lane.size()-1:
		var q := Geometry3D.get_closest_point_to_segment(local,lane[i],lane[i+1])
		var gap := local.distance_squared_to(q)
		if gap <= near:
			index = i
			near = gap
	while index < lane.size()-2 and local.distance_to(lane[index+1]) < .29: index += 1
	if index >= lane.size()-2: return to
	return to_global(lane[index+1])
