extends RefCounted
const CANTERTOWN := preload("res://world/cantertown/residents.gd")

## Stable, separated starting neighbourhoods. Final placement still needs physics.
## Region dimensions own the extent; no Horseville coordinates or mesh-name rules.
static func plan(region: Dictionary, residents: Array) -> Dictionary:
	var result := {}
	if residents.is_empty() or region.is_empty(): return result
	var region_id := str(region.id)
	var center := WorldLayout.center(region_id)
	# Several coastal regions have their middle in the sea and a surveyed dry approach.
	if region_id != "horseville" and region.has("spawn") and not region.has("spawn_height"):
		var shore := WorldLayout.spawn(region_id)
		center.x = shore.x; center.z = shore.y
	var size := WorldLayout.footprint(region).size
	var radius := clampf(float(region.get("population_radius", minf(size.x, size.y) * .25)), 12.0, 180.0)
	var ids := residents.duplicate(); ids.sort()
	if region_id == CANTERTOWN.REGION and CANTERTOWN.active():
		var streets := CANTERTOWN.plan(ids)
		if not streets.is_empty(): return streets
	return _spread(region_id,center,radius,ids)

## Match the former deterministic home samples when recovering old checkpoints.
static func restore_cantertown(population: Node) -> void:
	if not CANTERTOWN.active(): return
	var ids: Array = population.config.residents(CANTERTOWN.REGION)
	if ids.is_empty(): return
	ids.sort()
	var old := _spread(CANTERTOWN.REGION,CANTERTOWN.OLD_CENTER,CANTERTOWN.OLD_RADIUS,ids)
	var scattered := _spread(CANTERTOWN.REGION,WorldLayout.center(CANTERTOWN.REGION),163.0,ids)
	var repaired := CANTERTOWN.restore(population,old,scattered)
	if repaired: print("[population] corrected %d Cantertown street positions" % repaired)

static func _spread(region_id: String, center: Vector3, radius: float, ids: Array) -> Dictionary:
	var result := {}
	var chosen: Array[Vector3] = []
	for id: String in ids:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(region_id + ":" + id)
		var selected := center
		var best := -1.0
		# Best candidate sampling spreads homes without making a visible grid/ring.
		for attempt in 16:
			var angle := rng.randf() * TAU
			var reach := pow(rng.randf(), .7) * radius
			var point := center + Vector3(cos(angle), 0, sin(angle)) * reach
			var separation := radius if chosen.is_empty() else INF
			for previous in chosen:
				separation = minf(separation, Vector2(point.x - previous.x, point.z - previous.z).length())
			if separation > best: selected = point; best = separation
		chosen.append(selected)
		result[id] = selected
	return result
