extends RefCounted
## Which room somepony is in, from its floor up to its ceiling. For what she is told, and for roof rescue.
## house_lookup.gd answers for the floor of a home only: its routes, doors and beds rely on that. This one also
## knows the public rooms and the palace of the capital, the restaurant and the spa, and it keeps somepony
## on a chair, on a bed or upstairs in her room. On the roof she is outdoors.
const HOUSES := preload("res://world/buildings/house_lookup.gd")
const CAPITAL := preload("res://world/cantertown/footing.gd")
## Higher than any furniture, lower than any roof.
const FURNITURE := 1.3
const CEILING := 14.0


## {"node", "id", "name"} of the room, or {} outdoors.
static func at(tree: SceneTree, point: Vector3, exclude: Array[RID] = []) -> Dictionary:
	if tree == null or not point.is_finite(): return {}
	var home := HOUSES.at(tree, point)
	if home != null: return _home(home)
	for group: StringName in [&"house_interiors", &"capital_addresses", &"public_passages"]:
		for house: Node3D in tree.get_nodes_in_group(group):
			if not house.has_method("contains") or not house.has_method("place_id"): continue
			if (house.global_position - point).length_squared() > house._reach_squared(): continue
			if _holds(house, point, exclude): return _home(house)
	for venue: Node3D in tree.get_nodes_in_group(&"walk_in_interiors"):
		if venue.has_method("contains") and venue.contains(point): return _venue(venue)
	# A room without doors, beds or routes of its own (the schoolhouse) gives its box in its own frame.
	for hall: Node3D in tree.get_nodes_in_group(&"surveyed_rooms"):
		if _in_box(hall.get_meta("room_box", AABB()), hall.to_local(point)): return _venue(hall)
	var civic := CAPITAL.city(tree, point)
	return _capital(civic, point, exclude) if civic != null else {}


static func _home(home: Node3D) -> Dictionary:
	var id: String = home.place_id() if home.has_method("place_id") else str(home.name)
	return {"node": home, "id": id, "name": home.label() if home.has_method("label") else id}


## The volume of a house reaches up to its ridge, so its roof lies inside it. Above the furniture there has to be a ceiling overhead.
static func _holds(house: Node3D, point: Vector3, exclude: Array[RID]) -> bool:
	if not house.contains(point, true): return false
	var p := house.to_local(point)
	# The town hall counts its open front steps as supported floor. They are no room.
	if str(house.get("home_kind")) == "town_hall" and not house.contains(house.to_global(Vector3(p.x, house.floor_y, p.z))): return false
	return (p.y - house.floor_y) * house.global_basis.y.length() < FURNITURE or _covered(house, point, CEILING, exclude)


static func _covered(node: Node3D, point: Vector3, height: float, exclude: Array[RID]) -> bool:
	var up := PhysicsRayQueryParameters3D.create(point + Vector3.UP * .1, point + Vector3.UP * height, 1, exclude)
	return not node.get_world_3d().direct_space_state.intersect_ray(up).is_empty()


static func _venue(venue: Node3D) -> Dictionary:
	var node: Node = venue.get("building") if venue.get("building") is Node else venue
	while node != null and not node.has_meta("ai_label"): node = node.get_parent()
	if node == null: return {"node": venue, "id": str(venue.name), "name": str(venue.name).capitalize()}
	return {"node": venue, "id": "landmark:" + str(node.get_meta("ai_id", venue.name)), "name": str(node.get_meta("ai_label"))}


## Shops and halls count open or shut, furnished or not: only their surveyed room matters.
static func _capital(civic: Node3D, point: Vector3, exclude: Array[RID]) -> Dictionary:
	for key: String in civic.venues.entries:
		var entry: Dictionary = civic.venues.entries[key]
		var site: Node3D = entry.place.node
		if _in_box(entry.box, site.to_local(point)):
			return {"node": site, "id": "landmark:cantertown_" + key, "name": str(site.get_meta("ai_label", entry.place.info.name))}
	if civic.palace == null: return {}
	var p: Vector3 = civic.palace.to_local(point)
	for key: String in civic.palace.bounds:
		var box: AABB = civic.palace.bounds[key]
		# A round tower does not fill its box: outside its wall there is no ceiling, nor over the observatory's deck.
		if _in_box(box, p) and _covered(civic, point, box.end.y - p.y + 6.0, exclude):
			return {"node": civic.palace.halls[key], "id": "palace:" + key, "name": str(civic.structures.royal.info.name)}
	return {}


static func _in_box(box: AABB, p: Vector3) -> bool:
	return p.y > box.position.y - .14 and p.y < box.end.y and p.x > box.position.x - .034 and p.x < box.end.x + .034 \
		and p.z > box.position.z - .034 and p.z < box.end.z + .034
