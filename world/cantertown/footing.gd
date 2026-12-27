extends RefCounted
## What somepony stands on in the capital. Its streets, terraces and stairs are laid on their own stone,
## up to 490 m above the mountain's height field. So height here is measured from the street.
const REACH := 620.0
## The top of a chair or a bench over the floor it stands on.
const SEAT := .75
## Past a palace door the walk or balcony it opens on lies at the level of its sill.
const WALK := 12.0
const DOWN := 160.0


## The capital's civic buildings (landmarks.gd) when the point lies in the city, else null.
static func city(tree: SceneTree, at: Vector3) -> Node3D:
	var civic := tree.get_first_node_in_group(&"civic_buildings") as Node3D
	if civic == null or not civic.is_inside_tree(): return null
	var p := civic.to_local(at)
	return civic if Vector2(p.x, p.z).length_squared() < REACH * REACH and p.y > -DOWN and p.y < DOWN else null


static func paved(body: Object) -> bool:
	return body is Node and str((body as Node).get_meta("canter_kind", "")) == "walk"


## The public building this body belongs to (landmarks.gd Place), or null.
static func building(civic: Node3D, body: Node) -> RefCounted:
	var node := body
	while node != null and node.get_parent() != civic: node = node.get_parent()
	if node == null: return null
	for place: RefCounted in civic.structures.values():
		if place.node == node: return place
	return null


## A floor people use: paving, a doorstep, a porch, a deck, a seat. A roof is not.
static func is_floor(civic: Node3D, hit: Dictionary) -> bool:
	var body := hit.collider as Node3D
	if body == null: return false
	if paved(body): return true
	if body.has_meta("house"):
		var design := _design(civic, body)
		return not design.is_empty() and body.to_local(hit.position).y <= float(design.levels[0]) + SEAT
	var place := building(civic, body)
	if place == null: return false
	var p: Vector3 = place.node.to_local(hit.position)
	var top := 0.0
	if place.info.has("arrival"): top = maxf(top, float(place.info.arrival[1]))
	for seat: Dictionary in place.info.seats: top = maxf(top, float(seat.foot[1]))
	var room: Dictionary = civic.venues.entries.get(place.info.id, {})
	if not room.is_empty(): top = maxf(top, room.box.position.y)
	if p.y <= top + SEAT: return true
	# The palace has walks and balconies at every storey, each behind a door.
	if civic.palace == null: return false
	p = civic.palace.to_local(hit.position)
	for gates: Array in civic.palace.panels.values():
		for gate: Node3D in gates:
			if absf(p.y - gate.position.y) < SEAT and Vector2(p.x - gate.position.x, p.z - gate.position.z).length_squared() < WALK * WALK: return true
	return false


## Height of the street she is over, or NAN where the city has none near.
static func street(civic: Node3D, from: Vector3, hit: Dictionary, exclude: Array[RID] = []) -> float:
	var body := hit.get("collider") as Node3D
	if body != null:
		if body.has_meta("house"): return body.global_position.y
		var place := building(civic, body)
		if place != null: return place.node.global_position.y
	var space := civic.get_world_3d().direct_space_state
	# Through the stall, cart or lamp under her.
	var seen := exclude.duplicate()
	for i in 5:
		var below := _down(space, from, seen)
		if below.is_empty(): break
		if paved(below.collider): return below.position.y
		if not below.collider is CollisionObject3D: break
		seen.append(below.rid)
	var best := -INF
	for radius: float in [3.0, 8.0, 16.0]:
		for i in 8:
			var beside := _down(space, from + Vector3(cos(i * TAU / 8.0), 0, sin(i * TAU / 8.0)) * radius, exclude)
			if not beside.is_empty() and (paved(beside.collider) or beside.collider.is_class("Terrain3D")): best = maxf(best, beside.position.y)
		if is_finite(best): return best
	return NAN


static func _down(space: PhysicsDirectSpaceState3D, from: Vector3, exclude: Array[RID]) -> Dictionary:
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(from + Vector3.UP * .4, from + Vector3.DOWN * DOWN, 1, exclude))


static func _design(civic: Node3D, body: Node) -> Dictionary:
	var homes: Node = civic.get_parent().get_node_or_null("Homes")
	var lot: RefCounted = homes.index.get(str(body.get_meta("house")), null) if homes != null else null
	return preload("res://world/cantertown/addresses.gd").plan(lot.design) if lot != null else {}
