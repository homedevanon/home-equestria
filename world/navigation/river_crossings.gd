extends RefCounted
## Horseville's town river and the bridges over it, for pony trips (world/characters/navigation/
## pony_navigator.gd). A long pony lead picks straight legs; one that meets the river stops on
## the bank (the arrival escort stalled at X 103, Z -47 on 2026-09-30). When the straight way
## from a pony to her goal crosses water, route() gives the approach points of the cheapest
## bridge, 5 m off each end on dry bank, in walking order.
##
## Water: the town canal grid (world/water/horseville_canals.json, 1 m cells, NaN = dry), the
## same data the water surface is built from. Bridges: the fitted deck ends of the four placed
## bridges in world/props/horseville/rnl_scenery.json (tools/rnl_scenery/plan.py; the two stone
## footbridges were rejected by the layout and do not exist). Verified by
## tools/navigation/probe_river_paths.gd, which walk-grid-routes every approach pair.
## Re-fitted square to the water with dry ends on 2026-10-22 (tools/rnl_scenery/fit_bridges.py;
## tools/rnl_scenery/probe_bridges.gd checks these against the placed nodes). The Cottage bridge
## (bridge_04, 2026-10-25, player board #2) joins Flustershy's bank to the island between the
## south and north channels, which the Market road and East bridges reach from the other sides.
const CANALS := "res://world/water/horseville_canals.json"
const BRIDGE_ENDS := {
	"bridge_01": [Vector2(58.43, -56.46), Vector2(71.57, -29.54)],   # South bridge
	"bridge_02": [Vector2(194.96, -76.94), Vector2(197.04, -47.06)], # Market road bridge
	"bridge_03": [Vector2(245.47, -18.62), Vector2(274.53, -11.38)], # East bridge
	"bridge_04": [Vector2(211.03, -37.23), Vector2(196.97, -10.77)], # Cottage bridge
}
## Approach pairs walked end to end by a pony, used instead of the computed ones. The South
## bridge's old skewed placement put its computed south point beside the ramp rail
## (tools/navigation/river_trips.gd, 2026-09-30); since the 2026-10-22 re-fit every bridge
## runs straight across with dry ends, so the computed points (5 m off each end) are used.
const WALKED := {}
const APPROACH := 5.0
const STEP := 1.5

static var _loaded := false
static var _heights := PackedFloat32Array()
static var _width := 0
static var _depth := 0
static var _origin := Vector2.ZERO
static var _cell := 1.0
static var _approaches: Dictionary = {}   # bridge id -> [Vector2, Vector2], dry ends

static func _load() -> void:
	if _loaded: return
	_loaded = true
	if not FileAccess.file_exists(CANALS): return
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(CANALS))
	if not doc is Dictionary: return
	_width = int(doc.width); _depth = int(doc.depth); _cell = float(doc.cell)
	_origin = Vector2(float(doc.origin[0]), float(doc.origin[1]))
	_heights = Marshalls.base64_to_raw(String(doc.heights)).to_float32_array()
	if _heights.size() != _width * _depth: _heights = PackedFloat32Array()
	for id: String in BRIDGE_ENDS:
		var a: Vector2 = BRIDGE_ENDS[id][0]
		var b: Vector2 = BRIDGE_ENDS[id][1]
		var along := (b - a).normalized()
		_approaches[id] = WALKED[id] if WALKED.has(id) else [_dry_beyond(a, -along), _dry_beyond(b, along)]

## Out from a deck end along the span until the bank is dry, then APPROACH metres more.
static func _dry_beyond(end: Vector2, outward: Vector2) -> Vector2:
	var at := end
	for i in 20:
		if not wet(at): break
		at += outward
	return at + outward * APPROACH

## Water under this ground point (outside the town grid counts as dry).
static func wet(at: Vector2) -> bool:
	_load()
	if _heights.is_empty(): return false
	var i := int(round((at.x - _origin.x) / _cell))
	var j := int(round((at.y - _origin.y) / _cell))
	if i < 0 or j < 0 or i >= _width or j >= _depth: return false
	return not is_nan(_heights[j * _width + i])

## The straight ground line between two points passes over water.
static func crosses(from: Vector2, to: Vector2) -> bool:
	_load()
	if _heights.is_empty(): return false
	var length := from.distance_to(to)
	var count := maxi(1, ceili(length / STEP))
	# wet() for each point, written out: a trip over water asks for some thousand points in one step.
	var heights := _heights
	var width := _width
	var depth := _depth
	var origin := _origin
	var cell := _cell
	for k in range(1, count):
		var at := from.lerp(to, float(k) / count)
		var i := int(round((at.x - origin.x) / cell))
		var j := int(round((at.y - origin.y) / cell))
		if i < 0 or j < 0 or i >= width or j >= depth: continue
		if not is_nan(heights[j * width + i]): return true
	return false

## Bridge approach points to walk through, in order, from `from` to `to` (world positions);
## [] when the straight way stays dry or no single bridge joins the two banks.
static func route(from: Vector3, to: Vector3) -> Array:
	_load()
	var a := Vector2(from.x, from.z)
	var b := Vector2(to.x, to.z)
	if _heights.is_empty() or not crosses(a, b): return []
	var best: Array = []
	var best_cost := INF
	for id: String in _approaches:
		var ends: Array = _approaches[id]
		for flip in 2:
			var near: Vector2 = ends[flip]
			var far: Vector2 = ends[1 - flip]
			if crosses(a, near) or crosses(far, b): continue
			var cost := a.distance_to(near) + near.distance_to(far) + far.distance_to(b)
			if cost < best_cost: best_cost = cost; best = [near, far]
	var points: Array = []
	for p: Vector2 in best:
		var y: float = WorldTerrain.instance.height_at(Vector3(p.x, 0, p.y)) if is_instance_valid(WorldTerrain.instance) else NAN
		points.append(Vector3(p.x, y if is_finite(y) else from.y, p.y))
	return points

## Every bridge's approach pair, for labs and the probe.
static func approaches() -> Dictionary:
	_load()
	return _approaches.duplicate(true)


# --- Sim core (2026-12-07): day-trip bridge planning off the main thread --------------------------
## An additive block, so a pack that rewrites route() (Horseville Overhaul's thirteen-bridge chains)
## merges it unchanged; the day runner uses it only for the game's own scripts (sim_core_policy.gd).
## request_route() scans the canal grid on a WorkerThreadPool task (it only reads the grid _load()
## filled on the main thread), take_route() hands the flat bridge points back (null while pending, at
## most one a rendered frame), route_heights() adds the terrain heights on the main thread.
static var _jobs: Dictionary = {}       # task id -> {"flat": Array}
static var _discarded: Array[int] = []
static var _commit_frame := -1

## Reads the canal grid now (the day runner's setup, under the loading screen).
static func warm() -> void:
	_load()

static func request_route(from: Vector3, to: Vector3) -> int:
	_load()
	var output := {"flat": []}
	var task := WorkerThreadPool.add_task(_plan.bind(Vector2(from.x, from.z), Vector2(to.x, to.z), output), false, "Day travel bridge route")
	_jobs[task] = output
	return task

static func _plan(a: Vector2, b: Vector2, output: Dictionary) -> void:
	output.flat = _flat_route(a, b)

## The single-bridge choice of the game's route(), without heights (any thread once _load() ran).
static func _flat_route(a: Vector2, b: Vector2) -> Array:
	if _heights.is_empty() or not crosses(a, b): return []
	var best: Array = []
	var best_cost := INF
	for id: String in _approaches:
		var ends: Array = _approaches[id]
		for flip in 2:
			var near: Vector2 = ends[flip]
			var far: Vector2 = ends[1 - flip]
			if crosses(a, near) or crosses(far, b): continue
			var cost := a.distance_to(near) + near.distance_to(far) + far.distance_to(b)
			if cost < best_cost: best_cost = cost; best = [near, far]
	return best

## Terrain heights for flat bridge points (main thread).
static func route_heights(flat: Array, fallback_y: float) -> Array:
	var points: Array = []
	for p: Vector2 in flat:
		var y: float = WorldTerrain.instance.height_at(Vector3(p.x, 0, p.y)) if is_instance_valid(WorldTerrain.instance) else NAN
		points.append(Vector3(p.x, y if is_finite(y) else fallback_y, p.y))
	return points

## A null result is still pending; an array (empty: no bridge) is the finished plan.
static func take_route(task: int) -> Variant:
	if not _jobs.has(task): return []   # shut down (world teardown): no bridge, plan on
	var frame := Engine.get_process_frames()
	if frame == _commit_frame or not WorkerThreadPool.is_task_completed(task): return null
	_commit_frame = frame
	return _finish_route(task)

static func _finish_route(task: int) -> Array:
	if not _jobs.has(task): return []
	WorkerThreadPool.wait_for_task_completion(task)
	var output: Dictionary = _jobs[task]
	_jobs.erase(task)
	return output.flat

static func discard_route(task: int) -> void:
	if not _jobs.has(task): return
	_discarded.append(task)
	reap_discarded_routes()

static func reap_discarded_routes() -> void:
	for i in range(_discarded.size() - 1, -1, -1):
		var task := _discarded[i]
		if WorkerThreadPool.is_task_completed(task):
			_finish_route(task)
			_discarded.remove_at(i)

## Waits for every route task (world teardown): WorkerThreadPool needs each task waited for once.
static func shutdown() -> void:
	for task: int in _jobs.keys():
		WorkerThreadPool.wait_for_task_completion(task)
	_jobs.clear()
	_discarded.clear()
