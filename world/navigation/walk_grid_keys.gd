extends RefCounted
## Per-chunk cache keys for the walk grid (perf overhaul 2026-11-21, lane walk_grid).
##
## The old cache folder was named by one hash over every input of the zone; for the town that
## included WorldTerrain.navigation_revision, the md5 of about sixty files (scripts among them), so
## any release or edit reset every player's whole grid. A chunk's key now covers only what its
## columns can read:
## - every static body on the walking or water layer whose bounds touch the chunk (grown by
##   MARGIN), described by its transform, layers, `navigation_ceiling` tag and every shape (owner
##   transform, disabled flag, class, a hash of the shape's data). Only static bodies count
##   (StaticBody3D, frozen-static RigidBody3D); characters, loose rigid bodies, kinematic bodies
##   (doors, trains) and areas stayed out of the old key as well. Terrain3D stands in by its texels.
## - the ray range (the service's bounds in y),
## - the Terrain3D height and control texels under the chunk (plus a border), or "absent".
##
## Version 2 (after the first A/B round, 2026-11-21): version 1 asked the physics space for every
## shape in the chunk's prism on each key; house chunks hold thousands of small interior shapes
## and a key cost 6 to 24 ms on the main thread. Bodies are now registered once (a scan of the
## tree when the service starts, then SceneTree node_added / node_removed), each body's signature
## is built once in budgeted slices, a chunk index maps chunks to bodies, and a chunk's key is a
## memoised digest of its bodies' signatures: tens of microseconds, recomputed only when a body
## touching the chunk is added, removed or re-registered, or its terrain is notified.
## A body moved in place without notify_geometry_changed() is not seen (the walk grid's contract
## for moved geometry, as before).
const KEY_VERSION := 2
## Metres around the chunk: the clearance volume (radius 0.18 m) and blocker growth (0.18 m).
const MARGIN := 0.5
## Terrain texels around the chunk (bilinear heights and normals read neighbours).
const TEXEL_BORDER := 2
## Result cap of the tools' own physics queries (bake_walk_grid.gd).
const MAX_RESULTS := 16384
## Shape owners read per slice of a large body (an interior lining holds 2000 and more).
const SLICE_OWNERS := 64
const EARLY_SHAPES := &"_walk_grid_shape_info"
const LARGE_SURFACE := 24000 # face vertices

var mask := 1
## Area the index covers (the service's bounds); bodies wholly outside are not indexed.
var limits := AABB()
## instance id -> [signature, Rect2i of chunk coords, optional grown trunk AABB]
var _bodies: Dictionary = {}
## chunk -> {instance id: true}
var _chunks: Dictionary = {}
## chunk -> key (memo)
var _keys: Dictionary = {}
## Bodies waiting to be (re)registered, in order from _pending_at, and the one being read in slices.
## (Taking the first out of the list moved all others, thousands in a town, for each body.)
var _pending: Array[int] = []
var _pending_at := 0
var _pending_set: Dictionary = {}
var _work: Dictionary = {}
class ShapeBook extends RefCounted:
	var entries := {}
	func forget(id: int) -> void:
		entries.erase(id)

var _shape_infos := ShapeBook.new()
## Chunks whose body set changed since take_changed() (the service re-checks resident ones).
var _changed: Dictionary = {}
var stats := {"keys": 0, "usec": 0, "registered": 0, "register_usec": 0, "scanned": 0}


## Static, blocking, on the walking or water layer.
func relevant(node: Node) -> bool:
	var body := node as CollisionObject3D
	if body == null or not (body.collision_layer & mask): return false
	# A vehicle may explicitly opt in while parked. Both the undercarriage
	# and its pad leave this index before the first turn or lift.
	if body.has_meta(&"walk_grid_parked"): return bool(body.get_meta(&"walk_grid_parked"))
	if body is Area3D or body is CharacterBody3D or body is AnimatableBody3D: return false
	# Terrain3D's collision (an editor-mode child body) stands in by its texels.
	if body.get_parent() != null and body.get_parent().get_class() == "Terrain3D": return false
	if body is RigidBody3D:
		var rigid := body as RigidBody3D
		return rigid.freeze and rigid.freeze_mode == RigidBody3D.FREEZE_MODE_STATIC
	return body is StaticBody3D


## Every relevant body under `root` (once, when the service starts). The look itself goes on in advance():
## over the whole game it held one frame for 41 ms (22 500 bodies) each time a zone's service started. No key is
## taken before it is done (busy()). A body that comes meanwhile is announced by the service's node_added.
func scan(root: Node) -> void:
	_unread = [root]


## Nodes whose branch has not been looked at yet, and the least time one step gives to that.
var _unread: Array = []
const SCAN_MIN_US := 2000

func _look_on(deadline: int) -> void:
	var count := 0
	while not _unread.is_empty():
		var next: Variant = _unread.pop_back()
		# Gone or taken out since it was noted: remove_body() and node_added speak for it.
		if not is_instance_valid(next): continue
		var node: Node = next
		if not node.is_inside_tree(): continue
		if node is CollisionObject3D:
			stats.scanned += 1
			if relevant(node): queue_body(node)
		if node.get_child_count() > 0: _unread.append_array(node.get_children())
		count += 1
		if count & 31 == 0 and Time.get_ticks_usec() >= deadline: return


func queue_body(node: Node) -> void:
	var id := node.get_instance_id()
	if _pending_set.has(id): return
	_pending_set[id] = true
	_pending.append(id)


## A body left the tree: its chunks change now.
func remove_body(node: Node) -> void:
	var id := node.get_instance_id()
	_pending_set.erase(id)
	if not _work.is_empty() and int(_work.id) == id: _work = {}
	_unindex(id)


## A shape owner came or went under a registered body: read the body again.
func touch_body(node: Node) -> void:
	if relevant(node) and node.is_inside_tree(): queue_body(node)


## Re-register every indexed body touching `box` (it may have moved: notify_geometry_changed),
## and drop the memoised keys there (terrain texels may have changed).
func notify(box: AABB, reread_bodies: bool) -> void:
	var size := WalkGrid.CHUNK_CELLS * WalkGrid.CELL
	var a := Vector2i(floori((box.position.x - MARGIN) / size), floori((box.position.z - MARGIN) / size))
	var b := Vector2i(floori((box.end.x + MARGIN) / size), floori((box.end.z + MARGIN) / size))
	for z in range(a.y, b.y + 1):
		for x in range(a.x, b.x + 1):
			var c := Vector2i(x, z)
			_keys.erase(c)
			if reread_bodies and _chunks.has(c):
				for id: int in _chunks[c]:
					var node: Object = instance_from_id(id)
					if node != null and node is Node and (node as Node).is_inside_tree(): queue_body(node as Node)


func busy() -> bool:
	return not _pending.is_empty() or not _work.is_empty() or not _unread.is_empty()


func take_changed() -> Dictionary:
	var out := _changed
	_changed = {}
	return out


## Registers waiting bodies until `deadline` (usec); a large body is read over several calls.
func advance(deadline: int) -> void:
	var started := Time.get_ticks_usec()
	if not _unread.is_empty(): _look_on(maxi(deadline, started + SCAN_MIN_US))
	while (not _work.is_empty() or not _pending.is_empty()) and Time.get_ticks_usec() < deadline:
		if _work.is_empty():
			var id: int = _pending[_pending_at]
			_pending_at += 1
			if _pending_at == _pending.size():
				_pending.clear()
				_pending_at = 0
			_pending_set.erase(id)
			var node: Object = instance_from_id(id)
			if node == null or not node is CollisionObject3D or not (node as Node).is_inside_tree() or not relevant(node as Node):
				_unindex(id)
				continue
			var body := node as CollisionObject3D
			if _far(body.global_position):
				_unindex(id)
				continue
			var digest := HashingContext.new()
			digest.start(HashingContext.HASH_SHA256)
			var owners := body.get_shape_owners()
			digest.update(var_to_bytes([body.global_transform, body.collision_layer & mask,
				body.get_meta("navigation_ceiling", false), owners.size()]))
			_work = {"id": id, "body": body, "owners": owners, "i": 0, "digest": digest, "box": AABB(), "has_box": false}
		var work := _work
		var body: CollisionObject3D = work.body
		if not is_instance_valid(body) or not body.is_inside_tree():
			_unindex(int(work.id)); _work = {}
			continue
		var owners: PackedInt32Array = work.owners
		var digest: HashingContext = work.digest
		var end := mini(int(work.i) + SLICE_OWNERS, owners.size())
		var to_world := body.global_transform
		var prepared: ShapeBook = body.get_meta(EARLY_SHAPES) if body.has_meta(EARLY_SHAPES) else _shape_infos
		for i in range(int(work.i), end):
			var owner := owners[i]
			var local := body.shape_owner_get_transform(owner)
			var disabled := body.is_shape_owner_disabled(owner)
			for j in body.shape_owner_get_shape_count(owner):
				var shape := body.shape_owner_get_shape(owner, j)
				if shape == null: continue
				var info := _shape_info(shape, prepared)
				digest.update(var_to_bytes([local, disabled, info[0]]))
				if disabled: continue
				var world_box: AABB = to_world * local * (info[1] as AABB)
				work.box = world_box if not work.has_box else (work.box as AABB).merge(world_box)
				work.has_box = true
		work.i = end
		if end < owners.size(): continue
		_unindex(int(work.id))
		if work.has_box:
			_index(int(work.id), digest.finish().hex_encode(), work.box, body.has_meta(&"walk_streamed_trunk"))
		_work = {}
		stats.registered += 1
	stats.register_usec += Time.get_ticks_usec() - started


## Origin more than FAR_MARGIN outside the indexed area (another zone's body): not read at all.
const FAR_MARGIN := 256.0
func _far(at: Vector3) -> bool:
	if limits.size == Vector3.ZERO: return false
	return at.x < limits.position.x - FAR_MARGIN or at.z < limits.position.z - FAR_MARGIN \
		or at.x > limits.end.x + FAR_MARGIN or at.z > limits.end.z + FAR_MARGIN


func _index(id: int, signature: String, box: AABB, trunk := false) -> void:
	box = box.grow(MARGIN)
	if limits.size != Vector3.ZERO:
		var flat := AABB(Vector3(limits.position.x, box.position.y, limits.position.z), Vector3(limits.size.x, box.size.y, limits.size.z))
		if not flat.intersects(box): return
		box = flat.intersection(box)
	var size := WalkGrid.CHUNK_CELLS * WalkGrid.CELL
	var a := Vector2i(floori(box.position.x / size), floori(box.position.z / size))
	var b := Vector2i(floori(box.end.x / size), floori(box.end.z / size))
	var rect := Rect2i(a, b - a + Vector2i.ONE)
	_bodies[id] = [signature, rect]
	if trunk: _bodies[id].append(box)
	for z in range(a.y, b.y + 1):
		for x in range(a.x, b.x + 1):
			var c := Vector2i(x, z)
			if not _chunks.has(c): _chunks[c] = {}
			_chunks[c][id] = true
			_keys.erase(c)
			_changed[c] = true


func _unindex(id: int) -> void:
	if not _bodies.has(id): return
	var rect: Rect2i = _bodies[id][1]
	_bodies.erase(id)
	for z in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var c := Vector2i(x, z)
			if _chunks.has(c):
				(_chunks[c] as Dictionary).erase(id)
				if (_chunks[c] as Dictionary).is_empty(): _chunks.erase(c)
			_keys.erase(c)
			_changed[c] = true


## Key of chunk `coord`; "" while bodies still wait to be registered (the caller waits).
func chunk_key(coord: Vector2i, bounds: AABB, terrain: Object) -> String:
	var known: Variant = _keys.get(coord)
	if known != null: return known
	if busy(): return ""
	var started := Time.get_ticks_usec()
	var parts := PackedStringArray()
	for id: int in _chunks.get(coord, {}):
		parts.append(str(_bodies[id][0]))
	var key := _digest(coord, bounds, terrain, parts)
	_keys[coord] = key
	stats.keys += 1
	stats.usec += Time.get_ticks_usec() - started
	return key


func _digest(coord: Vector2i, bounds: AABB, terrain: Object, parts: PackedStringArray) -> String:
	parts.sort()
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(var_to_bytes([KEY_VERSION, bounds.position.y, bounds.end.y]))
	for part in parts: digest.update(part.to_ascii_buffer())
	digest.update(_terrain_bytes(coord, terrain))
	return digest.finish().hex_encode()


## Full keys always include every trunk. On a miss, check whether removing
## only streamed trunks recovers the exact baked geometry. A vertical column
## cannot hit a cylinder outside its Z interval plus the clearance margin.
## Use whole rows so the usual native sampler can run one contiguous batch.
func trunk_rows(coord: Vector2i, bounds: AABB, terrain: Object) -> Array:
	if busy(): return []
	var first := WalkGrid.CHUNK_CELLS
	var end := 0
	var parts := PackedStringArray()
	var origin := coord.y * WalkGrid.CHUNK_CELLS
	for id: int in _chunks.get(coord, {}):
		var row: Array = _bodies[id]
		if row.size() == 2:
			parts.append(str(row[0]))
			continue
		var grown: AABB = row[2]  # already includes MARGIN, as for the full key
		first = mini(first, floori(grown.position.z / WalkGrid.CELL) - origin)
		end = maxi(end, floori(grown.end.z / WalkGrid.CELL) - origin + 1)
	first = maxi(0, first)
	end = mini(WalkGrid.CHUNK_CELLS, end)
	if first >= end or end - first >= WalkGrid.CHUNK_CELLS: return []
	return [_digest(coord, bounds, terrain, parts), Vector2i(first, end) * WalkGrid.CHUNK_CELLS]


## Some persistent streets are already loaded long before the player
## approaches their walk grid. Prepare the large local surface digests
## here. The body retains only IDs, digests and boxes, never face buffers.
## Poses, layers, disabled shapes and membership are still read at survey.
static func prepare_streets(root: Node) -> void:
	for body: StaticBody3D in root.find_children("*","StaticBody3D",true,false):
		var table: ShapeBook = body.get_meta(EARLY_SHAPES) if body.has_meta(EARLY_SHAPES) else null
		for owner in body.get_shape_owners():
			for index in body.shape_owner_get_shape_count(owner):
				var shape := body.shape_owner_get_shape(owner,index) as ConcavePolygonShape3D
				if shape == null or shape.get_faces().size() < LARGE_SURFACE: continue
				if table == null: table = ShapeBook.new()
				_shape_info(shape, table)
		if table != null: body.set_meta(EARLY_SHAPES, table)


## Keep an unchanged shape cheap to share. A collision owner can resize a shape
## in place, then notify_geometry_changed() to re-key the affected bodies. The
## resource ID survives that edit, so its cached bounds and digest must not.
## A weak signal target also avoids retaining a whole survey in a reused
## shape when its town or walk grid is released.
static func _shape_info(shape: Shape3D, table: ShapeBook) -> Array:
	var id := shape.get_instance_id()
	var known: Variant = table.entries.get(id)
	if known != null: return known
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(shape.get_class().to_ascii_buffer())
	var box := AABB()
	if shape is BoxShape3D:
		var size := (shape as BoxShape3D).size
		digest.update(var_to_bytes(size))
		box = AABB(-size * .5, size)
	elif shape is SphereShape3D:
		var r := (shape as SphereShape3D).radius
		digest.update(var_to_bytes(r))
		box = AABB(-Vector3.ONE * r, Vector3.ONE * r * 2.0)
	elif shape is CapsuleShape3D:
		var r := (shape as CapsuleShape3D).radius
		var h := (shape as CapsuleShape3D).height
		digest.update(var_to_bytes([r, h]))
		box = AABB(Vector3(-r, -h * .5, -r), Vector3(r * 2.0, h, r * 2.0))
	elif shape is CylinderShape3D:
		var r := (shape as CylinderShape3D).radius
		var h := (shape as CylinderShape3D).height
		digest.update(var_to_bytes([r, h]))
		box = AABB(Vector3(-r, -h * .5, -r), Vector3(r * 2.0, h, r * 2.0))
	elif shape is ConvexPolygonShape3D:
		var points := (shape as ConvexPolygonShape3D).points
		var bytes := points.to_byte_array()
		digest.update(bytes)
		box = _points_box(points, bytes)
	elif shape is ConcavePolygonShape3D:
		var faces := (shape as ConcavePolygonShape3D).get_faces()
		var bytes := faces.to_byte_array()
		digest.update(bytes)
		digest.update(var_to_bytes((shape as ConcavePolygonShape3D).backface_collision))
		box = _points_box(faces, bytes)
	elif shape is HeightMapShape3D:
		var map := shape as HeightMapShape3D
		digest.update(var_to_bytes([map.map_width, map.map_depth]))
		digest.update(map.map_data.to_byte_array())
		var low := 0.0
		var high := 0.0
		if not map.map_data.is_empty():
			low = map.get_min_height(); high = map.get_max_height()
		box = AABB(Vector3(-map.map_width * .5, low, -map.map_depth * .5), Vector3(map.map_width, high - low, map.map_depth))
	else:
		# WorldBoundaryShape3D and anything unusual: data through the property list, bounds the
		# whole index area (clipped to `limits` when indexed).
		for property in shape.get_property_list():
			if property.usage & PROPERTY_USAGE_STORAGE:
				var value: Variant = shape.get(property.name)
				if not value is Object: digest.update(var_to_bytes([property.name, value]))
		box = AABB(Vector3.ONE * -1e6, Vector3.ONE * 2e6)
	var info := [digest.finish().hex_encode().substr(0, 32), box]
	table.entries[id] = info
	shape.changed.connect(table.forget.bind(id), CONNECT_ONE_SHOT)
	return info


## Bounds of a point list (`bytes`: the same points). The engine finds those of a long list, a loop here
## would take milliseconds. The shape's debug mesh was asked for them before: it sorts out every edge,
## uploads a wire and a solid copy of the shape, and the shape keeps both for as long as it lives.
static func _points_box(points: PackedVector3Array, bytes: PackedByteArray) -> AABB:
	if points.is_empty(): return AABB()
	if points.size() > 256 and bytes.size() == points.size() * 12:
		var list := NavigationMeshSourceGeometryData3D.new()
		list.set_vertices(bytes.to_float32_array())
		return list.get_bounds()
	var low := points[0]
	var high := points[0]
	for p in points:
		low = low.min(p); high = high.max(p)
	return AABB(low, high - low)


## Memoised key of `coord`, or "" (none taken since the last change there).
func peek(coord: Vector2i) -> String:
	return str(_keys.get(coord, ""))


## Drops every memoised key (terrain controls changed; bodies stay registered).
func drop_memo() -> void:
	_keys.clear()


## Height and control texels of every Terrain3D region the chunk (plus border) reads.
func _terrain_bytes(coord: Vector2i, terrain: Object) -> PackedByteArray:
	var out := PackedByteArray()
	if terrain == null or not is_instance_valid(terrain): return "no-terrain".to_ascii_buffer()
	var t3d: Object = terrain.get("terrain")
	var data: Object = t3d.get("data") if t3d != null else null
	if data == null: return "no-terrain-data".to_ascii_buffer()
	var spacing := float(t3d.get("vertex_spacing"))
	var region_m := float(WorldBiomeField.REGION)
	var size := WalkGrid.CHUNK_CELLS * WalkGrid.CELL
	var border := spacing * TEXEL_BORDER
	var x0 := coord.x * size - border
	var z0 := coord.y * size - border
	var x1 := coord.x * size + size + border
	var z1 := coord.y * size + size + border
	for rz in range(floori(z0 / region_m), floori(z1 / region_m) + 1):
		for rx in range(floori(x0 / region_m), floori(x1 / region_m) + 1):
			var loc := Vector2i(rx, rz)
			out.append_array(var_to_bytes([loc, spacing]))
			var region: Object = data.get_region(loc)
			if region == null:
				out.append_array("absent".to_ascii_buffer())
				continue
			var heights: Image = region.get_height_map()
			var controls: Image = region.get_control_map()
			if heights == null:
				out.append_array("no-heights".to_ascii_buffer())
				continue
			var origin := Vector2(rx * region_m, rz * region_m)
			var a := Vector2i(floori((maxf(x0, origin.x) - origin.x) / spacing), floori((maxf(z0, origin.y) - origin.y) / spacing))
			var b := Vector2i(ceili((minf(x1, origin.x + region_m) - origin.x) / spacing), ceili((minf(z1, origin.y + region_m) - origin.y) / spacing))
			var rect := Rect2i(a, b - a + Vector2i.ONE).intersection(Rect2i(Vector2i.ZERO, heights.get_size()))
			out.append_array(var_to_bytes(rect))
			out.append_array(heights.get_region(rect).get_data())
			if controls != null: out.append_array(controls.get_region(rect.intersection(Rect2i(Vector2i.ZERO, controls.get_size()))).get_data())
	return out
