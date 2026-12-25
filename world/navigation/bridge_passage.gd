extends RefCounted
## Canal paths start and end on dry land. If an endpoint is on the span
## itself, walking back to that bank and then reversing is unnecessary.
## The actual collision under the hooves decides, never the canal map alone.
const RIVER := preload("res://world/navigation/river_crossings.gd")


static func deck(space: PhysicsDirectSpaceState3D, feet: Vector3) -> String:
	var query := PhysicsRayQueryParameters3D.create(feet + Vector3.UP * .18, feet - Vector3.UP * .25, 1)
	var hit := space.intersect_ray(query)
	if hit.is_empty() or hit.normal.y < .6: return ""
	var node := hit.collider as Node
	while is_instance_valid(node):
		var id := String(node.name)
		if RIVER.BRIDGE_ENDS.has(id):
			var ends: Array = RIVER.BRIDGE_ENDS[id]
			var at := Vector2(feet.x, feet.z)
			var on_line := Geometry2D.get_closest_point_to_segment(at, ends[0], ends[1])
			if on_line.distance_squared_to(at) <= 5.0 * 5.0: return id
		node = node.get_parent()
	return ""


static func trim(space: PhysicsDirectSpaceState3D, start: Vector3, finish: Vector3, legs: Array) -> void:
	if legs.is_empty(): return
	var first := deck(space, start)
	var last := deck(space, finish)
	if first.is_empty() and last.is_empty(): return
	if first == last:
		legs.clear()
		return
	if legs.size() < 2: return
	var approaches := RIVER.approaches()
	# Retain every subsequent bridge in a multi-stream itinerary.
	if _straddles(approaches.get(first, []), legs[0], legs[1]): legs.pop_front()
	if legs.size() > 1 and _straddles(approaches.get(last, []), legs[-1], legs[-2]): legs.pop_back()


static func _straddles(pair: Array, a: Vector3, b: Vector3) -> bool:
	if pair.size() != 2: return false
	for i in 2:
		if Vector2(a.x, a.z).distance_to(pair[i]) < .2 and Vector2(b.x, b.z).distance_to(pair[1-i]) < .2: return true
	return false
