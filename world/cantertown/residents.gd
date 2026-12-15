extends RefCounted
## Positions on the walk06 paving. The rock can be several metres below it.
const GROUND := preload("res://world/cantertown/ground.gd")
const PLACEMENT := preload("res://world/navigation/roster_placement.gd")
const REGION := "cantertown"
const ADDRESSES := "res://world/cantertown/addresses.json"
const OLD_CENTER := Vector3(780,240,-1990)
const OLD_RADIUS := 177.5
const TRANSFORM := Transform3D(Basis(Vector3.UP,GROUND.YAW),GROUND.ORIGIN)

static func active() -> bool:
	return WorldLayout.center(REGION).is_equal_approx(GROUND.ORIGIN)

static func plan(sorted_ids: Array) -> Dictionary:
	var book: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ADDRESSES))
	var extra: Array = book.extra
	var assigned := {}
	var result := {}
	for id: String in sorted_ids:
		var row: Array = book.named.get(id,[])
		if row.is_empty():
			if assigned.size() == extra.size(): return {}
			var index := posmod(preload("res://world/names/id_alias.gd").legacy_id(id).hash(),extra.size())
			while assigned.has(index):
				index = (index + 1) % extra.size()
			assigned[index] = true
			row = extra[index]
		result[id] = TRANSFORM * Vector3(row[0],row[1],row[2])
	return result

## Only inspect the vertical column when a body is about to spawn or a save
## is being restored. Never pull a flying pony down or adopt a roof or rail.
static func street_floor(point: Vector3) -> Vector3:
	var terrain := WorldTerrain.instance
	if not is_instance_valid(terrain) or not terrain.is_inside_tree() or not point.is_finite(): return point
	var local := point - GROUND.ORIGIN
	if absf(local.x)>375.0 or absf(local.z)>360.0 or local.y>30.0: return point
	var start := Vector3(point.x,GROUND.ORIGIN.y+38.0,point.z)
	var ray := PhysicsRayQueryParameters3D.create(start,start-Vector3.UP*65.0,1)
	var space := terrain.get_world_3d().direct_space_state
	var floor_hit := space.intersect_ray(ray)
	if floor_hit.is_empty() or floor_hit.collider.get_meta("canter_kind","") != "walk": return point
	var deck: Vector3 = floor_hit.position
	if point.y >= deck.y - .15: return point
	# The old foot position may be directly under the curb. Use the nearest
	# clear strip of deck. The spawn owner repeats this with the pony's rig.
	var profile := PLACEMENT.PROFILE.new()
	if PLACEMENT.support(space,deck,profile).is_finite(): return deck
	for i in 16:
		var angle := i * TAU / 8.0
		var offset := Vector3(cos(angle),0,sin(angle))*(.85 if i<8 else 1.7)
		ray.from = deck + offset + Vector3.UP
		ray.to = deck + offset - Vector3.UP
		var hit := space.intersect_ray(ray)
		if hit.is_empty() or hit.collider.get_meta("canter_kind","")!="walk": continue
		if PLACEMENT.support(space,hit.position,profile).is_finite(): return hit.position
	# Keep the regular wider search above the paving, never back on the rock.
	return deck

static func _former_address(point: Vector3, old_site: Vector3, scattered: Vector3) -> bool:
	# Exact XZ catches ordinary floor corrections that changed the saved Y.
	var xz := Vector2(point.x,point.z)
	if xz.distance_to(Vector2(old_site.x,old_site.z)) < .1: return true
	if xz.distance_to(Vector2(scattered.x,scattered.z)) < .1 and absf(point.y-GROUND.ORIGIN.y)<.1: return true
	# Older roster sizes sampled the same neighbourhood in a different order.
	return xz.distance_to(Vector2(OLD_CENTER.x,OLD_CENTER.z)) <= OLD_RADIUS and absf(point.y-OLD_CENTER.y)<.1

## Called once after the population and the living-world checkpoint are bound.
## Leave real walks, follower resumes, overnight stays and live actors alone.
static func restore(population: Node, old_sites: Dictionary, scattered: Dictionary) -> int:
	var corrected := 0
	var life: Node = population.life
	var records: Dictionary = life.core.state.residents if is_instance_valid(life) and "core" in life else {}
	for id: String in old_sites:
		if population.live.has(id) or population.visiting.has(id) or population.residence_region(id)!=REGION: continue
		if population.has_method("on_train_trip") and population.on_train_trip(id): continue
		if "balloon" in population.host and is_instance_valid(population.host.balloon) and population.host.balloon.owns(id): continue
		var record: Dictionary = records.get(id,{})
		if record.get("region",REGION)!=REGION or record.get("home_region",REGION)!=REGION: continue
		var saved: Dictionary = population.saved.get(id,{})
		var resume: Dictionary = saved.get("resume",{})
		if resume.has("follow") or resume.has("move") or not record.get("journey",{}).is_empty(): continue
		var home: Vector3 = population.home_position(id,true)
		if not home.is_finite(): continue
		var changed := false
		if saved.get("region","")==REGION:
			var feet: Vector3 = saved.position
			var moved: bool = _former_address(feet,old_sites[id],scattered[id]) and resume.is_empty()
			saved.position = home if moved else street_floor(feet)
			changed = saved.position != feet
		if not record.is_empty():
			var at: Vector3 = life.position_for(id)
			var moved: bool = _former_address(at,old_sites[id],scattered[id]) and resume.is_empty() and record.get("activity","")==""
			var placed := home if moved else street_floor(at)
			if placed != at:
				record.position = [placed.x,placed.y,placed.z]
				if moved: record.place = ""
				life.core.state.revision += 1
				changed = true
		if changed: corrected += 1
	return corrected
