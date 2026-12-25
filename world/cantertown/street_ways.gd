extends RefCounted
## Long walks in the capital. One walk-grid search covers about two hundred metres of
## terraced street. A longer trip goes in legs, and a straight leg here ends on a cliff,
## a canal or a roof. These points are on the streets and at the front doors, and every
## link between two of them was walked by the same grid (tools/cantertown/street_survey.gd).
## The grid still plans and checks each leg. Without the file nothing changes.
const GROUND := preload("res://world/cantertown/ground.gd")
const FILE := "res://world/cantertown/street_ways.json"
const CITY_RADIUS := 760.0
const ONE_SEARCH := 118.0

class Streets extends AStar3D:
	var walked := {}
	func _compute_cost(a: int, b: int) -> float: return walked.get(Vector2i(mini(a,b),maxi(a,b)), 9999.0)

static var _map: Streets

static func _load() -> void:
	if _map != null: return
	_map = Streets.new()
	if not FileAccess.file_exists(FILE): return
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(FILE))
	if not doc is Dictionary: return
	var points: Array = doc.points
	for i in points.size(): _map.add_point(i, Vector3(points[i][0],points[i][1],points[i][2]))
	for link: Array in doc.links:
		var a := int(link[0])
		var b := int(link[1])
		_map.connect_points(a,b)
		_map.walked[Vector2i(mini(a,b),maxi(a,b))] = float(link[2])

static func inside(at: Vector3) -> bool:
	return Vector2(at.x-GROUND.ORIGIN.x,at.z-GROUND.ORIGIN.z).length() < CITY_RADIUS and absf(at.y-GROUND.ORIGIN.y) < 90.0

## A terrace above is much farther than it looks.
static func _apart(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x-b.x,a.z-b.z).length() + absf(a.y-b.y)*8.0

static func _close(at: Vector3, count: int) -> Array[int]:
	var best: Array[int] = []
	var costs: Array[float] = []
	for id: int in _map.get_point_ids():
		var cost := _apart(at,_map.get_point_position(id))
		var place := costs.bsearch(cost)
		if place >= count: continue
		costs.insert(place,cost)
		best.insert(place,id)
		if best.size() > count:
			best.pop_back()
			costs.pop_back()
	return best

## The points to pass on the way, in order. Empty for a short walk, outside the city and
## for a pegasus who may fly the distance.
static func route(nav: Node, to: Vector3) -> Array:
	var from: Vector3 = nav.pony.global_position
	if Vector2(from.x-to.x,from.z-to.z).length() <= ONE_SEARCH or not inside(from) or not inside(to): return []
	if nav._flight_shortcuts and nav.pony.identity != null and nav.pony.identity.has_wings(): return []
	return between(from,to)

static func between(from: Vector3, to: Vector3) -> Array:
	_load()
	if _map.get_point_count() == 0: return []
	var goal: int = _close(to,1)[0]
	var best: PackedVector3Array = []
	var cost := INF
	for first: int in _close(from,2):
		var ids := _map.get_id_path(first,goal)
		if ids.is_empty(): continue
		var sum := _apart(from,_map.get_point_position(first))
		for i in range(1,ids.size()): sum += _map._compute_cost(ids[i-1],ids[i])
		if sum < cost:
			cost = sum
			best = _map.get_point_path(first,goal)
	# Do not go back to a point she can already see past, or beyond the turning to her goal.
	while best.size() > 1 and _apart(from,best[1]) < 72.0: best.remove_at(0)
	while best.size() > 1 and _apart(to,best[-2]) < 72.0: best.remove_at(best.size()-1)
	return Array(best)
