extends "res://world/buildings/house_interior.gd"
## A civic entrance already owns its motion, sensor, frame and collision.
## Give HouseTravel the two ends of its walking line while the room is
## open. No lease on a home, resident slot, second door or extra map pin.
var business_open := true
var _key := ""
var _site: Node3D
var _gate: Node3D
var _hall := Vector3.INF
var _range := 0.

func install(site: Node3D, id: String, entry: Dictionary) -> void:
	_site = site
	_key = id
	_gate = entry.doors[0]
	_hall = entry.at
	doorway = _gate.position
	door_width = _gate.width*2.
	var box: AABB = entry.box
	floor_y = box.position.y
	_ceiling_y = minf(floor_y + 2.8,box.end.y)
	floors.append(Rect2(box.position.x,box.position.z,box.size.x,box.size.z))
	approach = _site.get_node("NavigationAnchor").position
	_range = pow(maxf(approach.length(),box.size.length())+3.,2.)
	name = "PublicEntry"
	site.add_child(self)

func _ready() -> void:
	furnish = false
	furnish_done = true
	_floor_fitted = true
	_furnished = true
	_bed_settled = true
	set_process(false)

func set_active(active: bool) -> void:
	if active and not is_in_group("public_passages"): add_to_group("public_passages")
	if not active and is_in_group("public_passages"): remove_from_group("public_passages")

func label() -> String: return str(_site.get_meta("ai_label",_key.capitalize()))
func place_id() -> String: return "landmark:cantertown_"+_key
func door() -> Node: return self
func _reach_squared() -> float: return _range
func inside() -> Vector3: return to_global(_hall)
func center() -> Vector3: return inside()
func fits(profile: Resource) -> bool:
	return door_width > profile.radius*2. + .08 and profile.clearance + .1 < _gate.height

func contains(at: Vector3, lighting := false) -> bool:
	if not at.is_finite(): return false
	var local := to_local(at)
	return local.y > floor_y-.14 and local.y <= (_ceiling_y if lighting else floor_y+.42) \
		and floors[0].grow(.032).has_point(Vector2(local.x, local.z))

func on_passage(at: Vector3) -> bool:
	var p := to_local(at)
	return absf(p.x-doorway.x) < .73 and p.z > _hall.z+.09 and p.z < approach.z-.53 \
		and p.y < maxf(approach.y,floor_y)+.39 and p.y > minf(approach.y,floor_y)-.74

func request_visit(pony: Node3D) -> bool:
	return is_instance_valid(pony) and is_inside_tree() and is_instance_valid(_gate) and _gate.automatic

func request_passage(pony: Node3D) -> bool:
	if not request_visit(pony): return false
	if pony.has_method("passage_steps"): pony.passage_steps(self, true)
	# The automatic sensor wakes on the porch. Do not drive the door
	# remotely from the bottom of the approach, or pass a shut leaf.
	var local := _gate.to_local(pony.global_position)
	if _gate._at_door(local):
		# A lower-detail actor can walk on the same floor without an
		# attached physics capsule. Test its actual position as well.
		_gate.approach(pony.global_position, 0.)
	return absf(local.z) > 1.14 or _gate.fraction > .86

func release_passage(pony: Node) -> void:
	if is_instance_valid(pony) and pony.has_method("passage_steps"): pony.passage_steps(self, false)

func local_waypoint(from: Vector3, to: Vector3) -> Vector3:
	# The post-office and school foyers narrow to the width of the door.
	# Stay on the aisle until both hooves clear the return wall.
	var a := to_local(from)
	var b := to_local(to)
	var lane := _hall
	if _key == "post": lane.z = -.81
	elif _key == "donuts": lane = Vector3(3.03, floor_y, 1.03)
	elif _key == "library": lane.z = .29
	else: return to
	if a.z > lane.z+.25 and absf(b.x-doorway.x) > 1.: return to_global(lane)
	if b.z > lane.z+.25 and absf(a.x-doorway.x) > 1.: return to_global(lane)
	return to

