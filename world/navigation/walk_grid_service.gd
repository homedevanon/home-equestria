class_name WalkGridService
extends Node3D
## Physics sampling stays on the main thread with a wall-time budget. Search
## sees immutable array snapshots on one worker; completed results carry revisions.
signal navigation_ready
signal navigation_failed(message: String)
signal rebuild_started
## 8 (2026-11-19): town house roofs and attics became navigation ceilings (house_nav_ceiling.gd);
## the town's houses are not in a zone's collider hashes, so cached chunks would keep them as floor.
## 9 (Horseville overhaul compat): columns also carry the overhaul's ground merge (_merge_terrain).
const CACHE_VERSION := 9
const WATER_MASK := 1 << 15
## Resident chunks, ~250 KB each (arrays + published view): 384 is ~95 MB and holds a
## ~300 m town; 128 thrashed Horseville's working set. One route still asks for at most
## ROUTE_CHUNKS, so the planner's reach is unchanged. Desktop keeps 768 (~190 MB): at 384 the
## town still evicted and reloaded chunks every step, 0.8 ms per physics step with a warm cache
## (2026-10-23 CPU pass). Quest keeps 384 for its memory.
const MAX_CHUNKS := 384
var max_chunks := MAX_CHUNKS if OS.has_feature("android") else MAX_CHUNKS * 2
const ROUTE_CHUNKS := 128
## Route choice from modChad's Pathfinding Fix 1.1.0 (ported 2026-11-20). The coarse chunk corridor
## scores every 16 m chunk alike, and the exact search then stays inside that band, so a road just
## outside it is never used. With OPEN_ROUTES a route up to corridor_off_m searches every resident
## chunk with a larger budget; one that runs out of budget is asked once more inside the corridor.
## A failed route also grows its chunk set by expand_step per retry up to route_chunks (was 12 and
## ROUTE_CHUNKS), so a way round a river needs fewer searches. A quality tier that lowered the
## search limit keeps the corridor. false = routing as before.
## Horseville overhaul compat: on. The overhaul's town of rivers and bridges needs the detours (its own copy
## of this route choice was always on).
const OPEN_ROUTES := true
const OPEN_ROUTES_DESKTOP := {"corridor_off_m": 200.0, "open_limit": 400000, "expand_step": 32, "route_chunks": ROUTE_CHUNKS * 2}
const OPEN_ROUTES_QUEST := {"corridor_off_m": 80.0, "open_limit": 150000, "expand_step": 24, "route_chunks": ROUTE_CHUNKS}
const BUDGET_REASON := "Search budget reached"
const SAMPLE_BUDGET_US := 1000
const SIM_CORE := preload("res://world/performance/simulation.gd")
## Cold route admission shares the sampling slice. Keep most of it for keys, rays and paint.
const ROUTE_ADMISSION_SHARE := 0.25
## Share of the slice for speculative sampling while no route or spawn waits (2026-10-23 CPU pass:
## a cold cache burnt the full 1 ms on every physics step for minutes after load).
const IDLE_BUDGET_SHARE := 0.3
## Old caches of this zone (terrain or zone edits make a new one) are removed after this long
## unused; the dev's folder had 339 of them, 12 GB.
const STALE_CACHE_DAYS := 3
## Chunks a spawn is waiting on (game.gd _scatter_spots); sampled with the boosted budget.
var urgent: Array[Vector2i] = []
var grid := WalkGrid.new()
var layers: MapLayers
var ready_for_paths := false
var baking := false
var _dirty := false
var revision := 0
var statistics := {}
## Worker searches since start, by outcome, for profiling (statistics.searches).
var search_counts := {"path":0,"wander":0,"retry":0,"stale":0,"cancelled":0,"busy_ms":0.0,"failed":0,"grown_chunks":0,"native":0,"native_cpu_ms":0.0,"native_wander":0,"concurrent_peak":0}
## Route search expansion cap from the quality tier (quality.gd nav_search_limit), read when a
## search starts so a tier change applies to the next route.
var _search_limit := WalkPlanner.LIMIT
var _search_started := 0
var zone_id := ""
var bounds := AABB()
var _content: Node3D
var _queue: Array[Vector2i] = []
var _column := 0
var _blockers := {}
var _dynamic_chunks: Dictionary = {}
var _cache_dir := ""
var _jobs: Array[Dictionary] = []
## Number of waiting jobs that reference each coordinate, including unloaded chunks.
var _waiting_chunks: Dictionary = {}
var _active: Dictionary = {}
var _worker := -1
var preset_geometry: Dictionary = {}
var _next_request := 0
var _pending_result := {}
var _water_body: StaticBody3D
var _paint_stamp := ""
var _paint_timer := 0.0
var _ray := PhysicsRayQueryParameters3D.new()
## dev 2026-10-20 multithreading: _sample_column() in C++ (pony_column_sampler.h), still on the main
## thread: Godot 4.5 gives only the main thread a space's direct state, and Jolt queries do not lock
## bodies. One-line rollback: NATIVE_COLUMNS = false.
const NATIVE_COLUMNS := true
var _column_sampler: RefCounted = ClassDB.instantiate("PonyColumnSampler") if NATIVE_COLUMNS and ClassDB.class_exists("PonyColumnSampler") else null
## Perf trial grid_parallel (2026-11-24): the sampler on all cores (pony_column_parallel.cpp), --try=grid_parallel.
const TRY := preload("res://world/perf/try_switch.gd")
var _volume := PhysicsShapeQueryParameters3D.new()
## True while the native sampler includes the heightmap ground in the same column pass.
var _native_merge := false
var _room_cache := {}
var _cancelled := {}
var generation := 0
var _paint_queue: Array[Vector2i] = []
var _paint_column := 0
var _io_queue: Array[Dictionary] = []
var _io_job := {}
var _io_worker := -1
var _prune_worker := -1
var _prune_cancel: Array = [false]
var _terrain_paths = preload("res://world/navigation/terrain_paths.gd").new()
var _io_loaded: WalkChunk
## Derived copies are keyed on everything _apply_paint reads (see _derived_path); a live
## terrain control edit turns them off for the session.
var _derive_cache := true
var _derive_base := ""
var _derive_regions := {}
## Chunks sampled while a house door was open; never cached, resampled once it shuts.
var _door_tainted := {}
## Perf overhaul 2026-11-21 (lane walk_grid): each chunk's cache file carries its own key
## (walk_grid_keys.gd: the static shapes under it, the ray range, the terrain texels under it), so
## a release, a mod or a placed house resamples only the chunks whose ground changed. One file per
## coordinate in user://navigation/walkgrid/<zone>_chunks/. The key is taken when a chunk is
## admitted and again when its sampling ends; a chunk is saved only under the key its samples were
## taken with. Keys come from a registry of static bodies kept up to date through SceneTree
## node_added / node_removed (version 2: a memoised digest, tens of microseconds; version 1's
## physics query per key cost 6 to 24 ms in house chunks and regressed the A/B round).
## Rollback: CHUNK_KEYS = false (the old folder hash); `-- --walk-grid-keys=on|off` overrides it
## for one launch (A/B and the proofs).
const CHUNK_KEYS := true
static var chunk_keys: bool = _chunk_keys_wanted()
static func _chunk_keys_wanted() -> bool:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--walk-grid-keys="): return arg.ends_with("=on")
	return CHUNK_KEYS
const KEYS := preload("res://world/navigation/walk_grid_keys.gd")
var _keys: RefCounted = KEYS.new() if chunk_keys else null
## Admitted chunks waiting for their key (state QUEUED until keyed and looked up).
var _key_queue: Array[Vector2i] = []
## Key of each resident chunk's current samples ("" = not keyable, never cached).
var _chunk_keys: Dictionary = {}
## Keys of chunks evicted this session, reused when they come back (no physics query); dropped
## for any area a late collider, notify_geometry_changed or a blocker touches.
var _session_keys: Dictionary = {}
## Chunks resampled once because their key changed while they were sampled.
var _key_retried: Dictionary = {}
## Baked town chunks (walk_grid_bake.gd), {coord: [key, offset, size]}; empty when none ship.
## Rollback: BAKED_GRID = false.
const BAKED_GRID := true
const RESIDENT_BAKED := true
## _evict(): chunks of every queued route are kept while an unrouted chunk can go.
const PROTECT_ROUTES := true
const BAKE := preload("res://world/navigation/walk_grid_bake.gd")
var _baked: Dictionary = {}
var _baked_path := ""
var _room_samples := {}
## Counters for the log line ("[walk-grid] <zone> sampling ..." / "quiet ...").
var _counts := {"sampled": 0, "loaded": 0, "derived_loaded": 0, "baked": 0, "keyed": 0}
var _was_sampling := false
var _sampling_since := 0
## Admission time (msec) of chunks not yet READY, and the first READY_LOG admission-to-ready
## times with their source, for the "how soon is the ground there" question (statistics.ready).
var _admitted_at: Dictionary = {}
var _ready_log: Array = []
const READY_LOG := 400
## Late colliders: a static body entering or leaving the tree (an interior streamed in, a house
## placed or given, a mod's building) is (re)registered with the key registry; resident chunks its
## bounds touch get a fresh key, and a chunk whose key changed is resampled. Bodies moved in place
## are not seen here; their owners call notify_geometry_changed() as before.
## Rollback: LATE_COLLIDERS = false (the registry then only knows the bodies present at start).
const LATE_COLLIDERS := true
var _rekey: Dictionary = {}
## Main-thread floor for registering bodies while the registry is behind (keys wait on it).
const REGISTER_MIN_US := 400
## Native route search (`-- --native-navigation search`, native_navigation_backend.gd). One
## search still runs at a time per service; while it runs natively, _native_busy stands in for
## _worker. The legacy WalkPlanner stays the default and answers wander searches either way.
const NATIVE_BACKEND := preload("res://world/navigation/native_navigation_backend.gd")
var _native_world := -1
## Published chunk views by coord (a view is replaced, never edited, on every revision).
var _native_views: Dictionary = {}
var _native_synced: Dictionary = {}
## Native actor handle [slot, generation] per requester instance id.
var _native_actors: Dictionary = {}
var _native_busy := false
var _native_handle := PackedInt64Array()
var _native_generation := 0

static func bake(content: Node3D, cfg: Dictionary = {}, preset: Dictionary = {}) -> Node3D:
	var service := WalkGridService.new()
	service.name = "Navigation"
	service._content = content
	service.preset_geometry = preset
	service.zone_id = str(cfg.get("id", content.name)).to_lower()
	content.add_child(service)
	return service

func _ready() -> void:
	add_to_group("pony_navigation")
	# ZoneManager has already installed the final zone transform before _ready.
	if get_parent().get_parent() != null and str(get_parent().get_parent().name).begins_with("Zone_"):
		zone_id = str(get_parent().get_parent().name).trim_prefix("Zone_")
	layers = MapLayers.load_zone(zone_id)
	if is_instance_valid(WorldTerrain.instance):
		var doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(WorldTerrain.TEXTURES))
		_terrain_paths.bind(WorldTerrain.instance.terrain.data, doc.get("textures", []))
		if WorldTerrain.instance.biome_surfaces != null:
			WorldTerrain.instance.biome_surfaces.controls_changed.connect(_terrain_controls_changed)
	_ray.collision_mask = 1
	_ray.hit_back_faces = true
	_volume.collision_mask = 1
	var shape := CylinderShape3D.new()
	shape.radius = WalkGrid.CELL*.72
	shape.height = .20
	_volume.shape = shape
	# On full-resolution land the moving collision window and the headless
	# height shape triangulate the same soil differently. Use the imported
	# height field everywhere. Building, tree, stair and water queries remain
	# physical. This affects navigation probes only, never actors' contacts.
	_stable_land = zone_id in ["horseville", "cantertown"] and is_instance_valid(WorldTerrain.instance) and not WorldTerrain.instance.half_res
	_sync_land_probe(true)
	if _column_sampler != null and _column_sampler.has_method(&"set_merge_terrain") and not TRY.off("grid_parallel"):
		_column_sampler.set_merge_terrain(true)
		_native_merge = true
		# An explicit bake still enables the full pool below. Leave mobile and
		# small pools on the single-threaded native merge.
		if not TRY.on("grid_parallel") and not OS.has_feature("mobile") and not OS.has_feature("web"):
			var workers := int(ProjectSettings.get_setting("threading/worker_pool/max_threads", -1))
			if workers <= 0: workers = OS.get_processor_count()
			if workers >= 3 and OS.get_processor_count() >= 4 and _column_sampler.has_method(&"set_parallel_blocks"):
				_column_sampler.set_parallel_blocks(4)
				_wide_route_wave = workers >= 8 and OS.get_processor_count() >= 12
				_column_sampler.set_parallel(true)
				_bounded_sampling = true
	if _column_sampler != null and TRY.on("grid_parallel") and _column_sampler.has_method(&"set_parallel"): _column_sampler.set_parallel(true)
	_setup_geometry()
	_draw_window_setup()
	if chunk_keys:
		_keys.mask = 1 | WATER_MASK
		_keys.limits = bounds
		_keys.scan(get_tree().root)
		if LATE_COLLIDERS:
			get_tree().node_added.connect(_collider_added)
			get_tree().node_removed.connect(_collider_removed)
	ready_for_paths = true
	navigation_ready.emit()

## World AABB and cache signature of one collider, or [] when it does not block walking.
## Thousands of trimesh colliders per zone: the parent mesh's AABB is free, a debug mesh per
## shape costs ~0.2 ms each (1.4 s for the Heartland), and hashing the face arrays ~0.2 s;
## the scene file's mtime (added by _setup_geometry) covers geometry edits instead.
static func collider_signature(col: CollisionShape3D) -> Array:
	var body := col.get_parent() as CollisionObject3D
	if col.disabled or col.shape == null or body == null or not (body.collision_layer & 1): return []
	var parent_mesh := body.get_parent() as MeshInstance3D
	var box: AABB
	var signature: Variant
	if col.shape is ConcavePolygonShape3D and parent_mesh != null and parent_mesh.mesh != null:
		box = parent_mesh.global_transform * parent_mesh.mesh.get_aabb()
		signature = (col.shape as ConcavePolygonShape3D).data.size()
	else:
		box = col.global_transform * col.shape.get_debug_mesh().get_aabb()
		var shape_properties := {}
		for property in col.shape.get_property_list():
			if property.usage & PROPERTY_USAGE_STORAGE:
				var value: Variant = col.shape.get(property.name)
				if not value is Object: shape_properties[property.name] = hash(value)
		signature = shape_properties
	var parts: Array = [col.global_transform,col.shape.get_class(),signature]
	# Only opted-in shells change their cache signature; ordinary terrain caches remain valid.
	if body.get_meta("navigation_ceiling", false): parts.append("ceiling_not_walkable_v1")
	return [box,parts]

## ZoneManager attaches the colliders one by one and can hand over their merged AABB and
## signatures (`preset` = {bounds, hashes}) so a 8k-collider zone does not spend 60 ms here.
func _setup_geometry() -> void:
	var hashes := []
	var has_bounds := false
	if not preset_geometry.is_empty():
		has_bounds = preset_geometry.has("bounds")
		if has_bounds: bounds = preset_geometry.bounds
		hashes = preset_geometry.hashes.duplicate()
	else:
		for node in _content.find_children("*","CollisionShape3D",true,false):
			var sig := collider_signature(node as CollisionShape3D)
			if sig.is_empty(): continue
			bounds = bounds.merge(sig[0]) if has_bounds else sig[0]
			has_bounds = true
			hashes.append(sig[1])
	if _content.scene_file_path != "": hashes.append([_content.scene_file_path,FileAccess.get_modified_time(_content.scene_file_path)])
	if not has_bounds: bounds = AABB(Vector3(-128,-32,-128),Vector3(256,96,256))
	_water_body = StaticBody3D.new()
	_water_body.name = "NavigationWaterSamples"
	_water_body.collision_layer = WATER_MASK
	_water_body.collision_mask = 0
	add_child(_water_body)
	# Water is tagged by the zone processor (group navigation_water, saved in the bake); the
	# shader check only confirms it. Walking every mesh's materials cost 20+ ms per zone.
	for node in get_tree().get_nodes_in_group("navigation_water"):
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null or not _content.is_ancestor_of(mi): continue
		var col := CollisionShape3D.new()
		col.shape = mi.mesh.create_trimesh_shape()
		_water_body.add_child(col)
		col.global_transform = mi.global_transform
		hashes.append([mi.global_transform,hash(mi.mesh.get_faces())])
	# Some columns fall back to Terrain3D when detailed physics is unloaded. Tie those
	# persisted samples to the terrain import, while leaving collision-only fixtures alone.
	if is_instance_valid(WorldTerrain.instance) and WorldTerrain.instance.navigation_revision != "":
		hashes.append(["world_terrain", WorldTerrain.instance.navigation_revision])
	# Horseville overhaul: columns sampled before the ground merge (_merge_terrain) are measured again
	hashes.append(["overhaul_ground_merge", 2 if _stable_land else 1])
	_cache_dir = "user://navigation/walkgrid/%s_%s" % [zone_id,var_to_bytes([CACHE_VERSION,hashes]).hex_encode().sha256_text()]
	# Per-chunk keys: one folder per zone. The old whole-zone hash folders are no longer written,
	# so the stale-folder prune below removes them once untouched for STALE_CACHE_DAYS, as it did
	# before. `-- --keep-walkgrid-folders` skips the prune for one launch (A/B rounds against an
	# older build that still reads those folders).
	if chunk_keys: _cache_dir = "user://navigation/walkgrid/%s_chunks" % zone_id
	if chunk_keys and BAKED_GRID and not ("--no-baked-walk-grid" in OS.get_cmdline_user_args()):
		_baked_path = BAKE.path_for(zone_id, is_instance_valid(WorldTerrain.instance) and WorldTerrain.instance.half_res)
		_baked = BAKE.read_index(_baked_path, KEYS.KEY_VERSION)
		if zone_id == "cantertown":
			_room_samples = BAKE.read_index(BAKE.ROOMS, KEYS.KEY_VERSION, "", _baked)
	# A town shipped baked stays resident on desktop: the cap covers its whole footprint, so a chunk
	# loaded once is never evicted and reloaded while routes cross the town (the crowd spot of the
	# 2026-11-21 whole-game rounds evicted and reloaded about one chunk a step at the 768 cap, and
	# each change re-snapshot and re-synced the native grid). Costs about 125 KB a chunk held
	# (walk_grid.md has the measured figure). The Quest keeps its cap. Rollback:
	# RESIDENT_BAKED = false, or `-- --walk-grid-resident=off` for one launch.
	# Keyed chunks can stay resident even when no matching survey ships.
	# The margin covers the routes that cross the edge of the zone.
	if RESIDENT_BAKED and (not _baked.is_empty() or chunk_keys) and not OS.has_feature("android") \
			and not ("--walk-grid-resident=off" in OS.get_cmdline_user_args()):
		var a := WalkGrid.chunk_of(WalkGrid.column(bounds.position))
		var b := WalkGrid.chunk_of(WalkGrid.column(bounds.end))
		max_chunks = maxi(max_chunks, (b.x - a.x + 1) * (b.y - a.y + 1) + 256)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_cache_dir))
	if _prune_worker < 0 and not ("--keep-walkgrid-folders" in OS.get_cmdline_user_args()):
		_prune_worker = WorkerThreadPool.add_task(_prune_stale.bind(ProjectSettings.globalize_path("user://navigation/walkgrid"),
			zone_id + "_", _cache_dir.get_file(), Time.get_unix_time_from_system() - STALE_CACHE_DAYS * 86400.0, _prune_cancel), false, "Walk grid cache prune")
	_paint_stamp = _paint_signature()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_cache_dir.path_join("derived")))
	_derive_base = _derive_signature()

var _quality_node: Node
const CPU_PROFILE := preload("res://world/performance/cpu_profile.gd")
## A bounded live batch runs the first block here and three more in the shared pool.
## The Overhaul enables this only for its native surface merge. Offline bakes keep
## the original large batches and the serial fallback keeps its per-column deadline.
var _bounded_sampling := false
var _wide_route_wave := false

## The terrain collider can be replaced as the streaming window moves.
var _stable_land := false
var _land_rid := RID()

## A moving vehicle can cross many tiles between physics frames. Keep its
## shapes out of persistent queries until the owner marks them parked again.
func vehicle_parking_changed(frame: PhysicsBody3D, pad: PhysicsBody3D) -> void:
	if not is_node_ready() or not is_inside_tree(): return
	if chunk_keys and _keys != null:
		for body: PhysicsBody3D in [frame, pad]:
			if _keys.relevant(body): _keys.queue_body(body)
			else: _keys.remove_body(body)
	_sync_land_probe(true)

func _sync_land_probe(force := false, leaving: Node = null) -> void:
	if not _stable_land and not force: return
	var land: Node = WorldTerrain.instance
	var fresh := RID()
	if _stable_land and is_instance_valid(land) and is_instance_valid(land.terrain):
		var collision: Object = land.terrain.get_collision()
		if is_instance_valid(collision): fresh = collision.get_rid()
	if not force and fresh == _land_rid: return
	var skips: Array[RID] = []
	if fresh.is_valid(): skips.append(fresh)
	for body: Node in get_tree().get_nodes_in_group(&"walk_grid_in_motion"):
		if body != leaving and body is PhysicsBody3D and body.is_inside_tree():
			skips.append(body.get_rid())
	_ray.exclude = skips
	_volume.exclude = skips
	_land_rid = fresh

func _prepare_columns(_coord: Vector2i) -> bool:
	_sync_land_probe()
	return true

## A custom grid may override ensure_near() for its own geometry.
func _preview_wander_ground() -> bool:
	return (get_script() as Script).get_base_script() == null

func _column_allowance(requested: bool, boosted: bool) -> int:
	if boosted or not _bounded_sampling: return 128 * 6
	return 128 if requested else 64


func _physics_process(delta: float) -> void:
	var profile_start := Time.get_ticks_usec() if CPU_PROFILE.enabled else 0
	_poll_io()
	_paint_timer -= delta
	if _paint_timer <= 0.0:
		_paint_timer = 2.0
		var stamp := _paint_signature()
		if stamp != _paint_stamp: _paint_stamp = stamp; reload_layers()
	var start := Time.get_ticks_usec()
	var count := 0
	# The Quality autoload is looked up once (it lives as long as the tree), not every physics tick.
	if not is_instance_valid(_quality_node): _quality_node = get_node_or_null("/root/Quality")
	var quality_node := _quality_node
	var base_budget: int = int(quality_node.get_value("nav_sample_budget_us", SAMPLE_BUDGET_US)) if quality_node != null else SAMPLE_BUDGET_US
	# Off: no deadline, the oldest waiter admits all its missing chunks at once, as before.
	_admit_waiting_route(start + (int(base_budget * ROUTE_ADMISSION_SHARE) if SIM_CORE.enabled else 1 << 40))
	# A route waiting on unsampled chunks gets those chunks first and a larger slice of
	# the tick: a follower must not stand for seconds while fresh ground is measured.
	var budget := base_budget
	if _jobs.is_empty() and urgent.is_empty(): budget = int(base_budget * IDLE_BUDGET_SHARE)
	# Spawn placement names the chunks it is waiting on; they behave like a waiting route.
	if not urgent.is_empty():
		urgent.assign(urgent.filter(func(c): return not grid.chunks.has(c) or grid.chunks[c].state != WalkChunk.State.READY))
	# Any waiting route or spawn whose own chunks still need sampling or painting this tick.
	var route_work := false
	var waiting_for_samples := false
	if not _jobs.is_empty() or not urgent.is_empty():
		var wanted: Array[Vector2i] = []
		var deriving: Array[Vector2i] = []
		var keying: Array[Vector2i] = []
		# SAMPLING and DERIVING are set only where the chunk joins _queue or _paint_queue. Looking each of
		# up to 256 chunks up in those lists took a part of every step's slice that grew with the lists.
		# QUEUED can also mean "waits for its file".
		for c: Vector2i in (urgent if _jobs.is_empty() else _jobs[0].chunks):
			var waiting: WalkChunk = grid.chunks.get(c)
			if waiting == null or waiting.state == WalkChunk.State.READY: continue
			if waiting.state == WalkChunk.State.SAMPLING: wanted.append(c)
			elif waiting.state == WalkChunk.State.DERIVING: deriving.append(c)
			elif waiting.state == WalkChunk.State.QUEUED and c in _key_queue: keying.append(c)
		# release() empties the lists and leaves the states.
		if _queue.is_empty(): wanted.clear()
		if _paint_queue.is_empty(): deriving.clear()
		# Player follows/commands/approaches, spawns: request_path queues them first.
		var urgent_job := _jobs.is_empty() or bool(_jobs[0].get("priority", false))
		waiting_for_samples = not wanted.is_empty()
		route_work = waiting_for_samples or not deriving.is_empty() or not keying.is_empty()
		if not keying.is_empty():
			if urgent_job: budget = base_budget * 6
			for c in keying: _key_queue.erase(c)
			_key_queue = keying + _key_queue
		if not deriving.is_empty():
			if urgent_job: budget = base_budget * 6
			# Keep partial progress, then finish chunks needed by the oldest route
			# before unrelated disk-cache loads and speculative sampling.
			var partial: Array[Vector2i] = []
			if _paint_column > 0: partial.append(_paint_queue[0])
			for c in deriving: _paint_queue.erase(c)
			for c in partial: deriving.erase(c); _paint_queue.erase(c)
			_paint_queue = partial + deriving + _paint_queue
		# The 6x slice only while the waiting route's own chunks need work.
		# Unrelated chunks stay at the base budget: with 40 wandering mares a
		# job was always pending and every tick burnt the full 6 ms here (2026-09-17).
		if not wanted.is_empty():
			# A follower's route or a spawn earns the slice; autonomous trips, wanders and
			# route certification do not: one was always waiting and every tick burnt 6 ms.
			if urgent_job:
				budget = base_budget * 6
			# A partly sampled head must stay first. When the wanted chunks
			# already follow it in order, removal and reinsertion do no work.
			if _queue[0] not in wanted and not (_column > 0 and _queue.size() > wanted.size() and _queue.slice(1, wanted.size()+1) == wanted):
				var partial: Array[Vector2i] = []
				if _column > 0: partial.append(_queue[0])
				for c in wanted: _queue.erase(c)
				for c in partial: wanted.erase(c); _queue.erase(c)
				_queue = partial + wanted + _queue
	# Only speculative chunks queued (the waiting routes' own ground is done or not admitted yet):
	# the idle share, as with no route at all (W1/W2-PERF-STEP-OTHER: 466-694 us a step here, about
	# 55% of all non-pony script time, spent on wander ground while a route waited elsewhere).
	if not route_work: budget = mini(budget, int(base_budget * IDLE_BUDGET_SHARE))
	# Register static bodies that came or went; resident chunks they touch get a fresh key, and a
	# changed key resamples them.
	if chunk_keys and _keys.busy():
		_keys.advance(maxi(start + budget, Time.get_ticks_usec() + REGISTER_MIN_US))
	if chunk_keys:
		for c: Vector2i in _keys.take_changed():
			_session_keys.erase(c)
			if _chunk_keys.has(c): _rekey[c] = true
	while chunk_keys and not _keys.busy() and not _rekey.is_empty() and Time.get_ticks_usec()-start < budget:
		var coord: Vector2i = _rekey.keys()[0]
		_rekey.erase(coord)
		if grid.chunks.has(coord) and _chunk_keys.has(coord): _check_key(coord)
	# Key admitted chunks (a memoised digest each), then look them up on disk. Keys wait while the
	# registry has bodies to read.
	while not _key_queue.is_empty() and Time.get_ticks_usec()-start < budget and (not _keys.busy() or _session_keys.has(_key_queue[0])):
		var coord: Vector2i = _key_queue.pop_front()
		if not grid.chunks.has(coord) or grid.chunks[coord].state != WalkChunk.State.QUEUED: continue
		if _session_keys.has(coord):
			_chunk_keys[coord] = _session_keys[coord]
		else:
			_chunk_keys[coord] = _chunk_key(coord)
			_counts.keyed += 1
		_admit_keyed(coord, grid.chunks[coord], STAGE_DERIVED)
	# Publish sampled ground before sampling more. A busy town keeps _queue
	# nonempty for minutes; spending the whole slice there starves DERIVING
	# chunks, so every resident waits despite the ground already being sampled.
	var paint_from := Time.get_ticks_usec()
	while not _paint_queue.is_empty() and Time.get_ticks_usec()-start < budget:
		var coord := _paint_queue[0]
		var chunk: WalkChunk = grid.chunks[coord]
		if PAINT_RUNS:
			_paint_column += _apply_paint_run(chunk, _paint_column, start + budget)
		else:
			_apply_paint(chunk,_paint_column)
			_paint_column += 1
		if (layers.rasters.is_empty() and not chunk.painted and not is_instance_valid(_terrain_paths.data)) or _paint_column == WalkGrid.CHUNK_CELLS*WalkGrid.CHUNK_CELLS:
			chunk.painted = not layers.rasters.is_empty()
			chunk.state = WalkChunk.State.READY
			_note_ready(coord, "baked" if chunk.has_meta("baked") else ("loaded" if chunk.from_cache else "sampled"))
			_counts["painted"] = int(_counts.get("painted", 0)) + 1
			chunk.last_used_frame = Engine.get_physics_frames()
			if _derive_cache and _blockers.is_empty() and not _dynamic_blocks(coord) and not _door_tainted.has(coord):
				if not chunk_keys:
					_io_queue.append({"kind":"save","chunk":chunk.cache_copy(),"coord":coord,"path":_derived_path(coord)})
				elif str(_chunk_keys.get(coord, "")) != "":
					var derived_copy := chunk.cache_copy()
					var derive_key := _derive_key(coord, str(_chunk_keys[coord]))
					derived_copy.set_meta("cache_key", derive_key)
					_io_queue.append({"kind":"save","chunk":derived_copy,"coord":coord,"path":_keyed_path(coord, true, derive_key)})
			_paint_queue.pop_front(); _paint_column = 0
			grid.touch(coord); _room_cache.clear(); generation += 1
			navigation_ready.emit()
	_counts["paint_us"] = int(_counts.get("paint_us", 0)) + Time.get_ticks_usec() - paint_from
	var door_checked := Vector2i(2147483647, 2147483647)
	# With the draw window in use, columns are sampled on a worker while the frame renders.
	var on_main := not _draw_window_active()
	# The native pool checks its deadline between waves. Do not start another
	# 4 x 16 columns for a background job with only a few microseconds left.
	# A boost for keying or painting does not entitle unrelated ground to
	# a full urgent sampling slice. A partial head still finishes promptly.
	if not waiting_for_samples:
		budget = mini(budget, int(base_budget * IDLE_BUDGET_SHARE))
	var column_cap := _column_allowance(waiting_for_samples, budget > base_budget)
	# A backlog of requested ground can use a second native wave within
	# the same deadline. Keep previews, the last tiles and small CPUs cheap.
	var backlog := _wide_route_wave and _bounded_sampling and _queue.size() >= 4 and not _survey_only.has(_queue[0])
	if backlog: column_cap = maxi(column_cap, 256)
	if on_main and not _queue.is_empty() and urgent.is_empty() and _survey_only.has(_queue[0]):
		column_cap = _survey_cap(column_cap, waiting_for_samples)
	while on_main and not _queue.is_empty() and Time.get_ticks_usec()-start < budget and count < column_cap:
		var coord := _queue[0]
		if not grid.chunks.has(coord): _queue.pop_front(); _column = 0; continue
		# Do not spend the tail of an urgent slice on a preview or on
		# another trip. A partially sampled head is still completed first.
		if budget > base_budget and _column == 0:
			var pinned: Array = urgent if _jobs.is_empty() else _jobs[0].chunks
			if coord not in pinned: break
		if not _prepare_columns(coord): break
		var chunk: WalkChunk = grid.chunks[coord]
		if coord != door_checked:
			door_checked = coord
			if _door_open_over(coord): _door_tainted[coord] = true
		if chunk.trunk_rows.y > 0 and _column == 0:
			_column = chunk.trunk_rows.x
		var sampled := 0
		if _column_sampler != null:
			# dev 2026-10-20 multithreading: one native call samples this chunk's columns until the
			# budget or the per-tick column cap runs out (same rays, parameters and order).
			# A route slice normally covers two 64-column waves. On large
			# desktop pools dispatch one 128-column wave instead. Keep the
			# original four blocks for shorter and speculative batches.
			if _wide_route_wave and _bounded_sampling:
				var remaining := mini(WalkGrid.CHUNK_CELLS*WalkGrid.CHUNK_CELLS-_column, column_cap-count)
				_column_sampler.set_parallel_blocks(8 if remaining >= 128 and (route_work or backlog) else 4)
			var until := chunk.trunk_rows.y if chunk.trunk_rows.y > 0 else WalkGrid.CHUNK_CELLS*WalkGrid.CHUNK_CELLS
			sampled = _column_sampler.sample(get_world_3d().direct_space_state, _ray, _volume, chunk, _column,
				mini(until-_column, column_cap-count), start+budget, bounds, _blockers.values(),
				WorldTerrain.instance if is_instance_valid(WorldTerrain.instance) else null)
		if sampled <= 0:
			_sample_column(chunk,_column)
			sampled = 1
		else:
			# Horseville overhaul: the heightmap's ground joins the natively sampled columns (_merge_terrain);
			# _sample_column() does it itself.
			if not _native_merge:
				for merged in range(_column, _column + sampled): _merge_terrain(chunk, merged)
		count += sampled
		_advance_sampling(coord, chunk, sampled, start)
	baking = not _queue.is_empty() or not _key_queue.is_empty() or not _paint_queue.is_empty() or not _io_queue.is_empty() or _io_worker >= 0
	_dirty = baking
	statistics = {"chunks":grid.chunks.size(),"queued":_queue.size(),"sample_us":Time.get_ticks_usec()-start,"columns":count,"revision":revision,"searches":search_counts}
	if chunk_keys:
		statistics["keying"] = _key_queue.size(); statistics["keys"] = _keys.stats; statistics["counts"] = _counts
	_report_sampling()
	if _worker >= 0 and WorkerThreadPool.is_task_completed(_worker):
		WorkerThreadPool.wait_for_task_completion(_worker)
		_worker = -1
		_complete_search(_pending_result)
		_pending_result = {}
	# dev 2026-10-20 multithreading: with the native backend, several searches run at once
	# (_running); otherwise exactly the old one-search-at-a-time path below.
	if not _running.is_empty():
		_poll_parallel()
	elif _native_busy:
		_poll_native()
	if _worker < 0 and (not _native_busy or not _running.is_empty()) and PARALLEL_SEARCH and NATIVE_BACKEND.wander_enabled():
		_dispatch_parallel()
	elif _worker < 0 and not _native_busy and _running.is_empty():
		for i in _jobs.size():
			var job := _jobs[i]
			if not _route_chunks_ready(job): continue
			_take_waiting_job(i)
			_active = job
			_active.revision = revision
			_active.cancel_signal = Semaphore.new()
			var snapshot := grid.snapshot()
			_search_limit = int(_quality_node.get_value("nav_search_limit", WalkPlanner.LIMIT)) if is_instance_valid(_quality_node) else WalkPlanner.LIMIT
			search_counts[job.kind] += 1; _search_started = Time.get_ticks_usec()
			if job.kind == "path" and NATIVE_BACKEND.search_enabled() and _start_native(job, snapshot):
				break
			_worker = WorkerThreadPool.add_task(_search.bind(snapshot,job),false,"Pony terrain route")
			break
	if profile_start: CPU_PROFILE.record("nav_walk_grid", profile_start)

## `sampled` more columns of the queue head are done; a finished chunk goes on to painting.
func _advance_sampling(coord: Vector2i, chunk: WalkChunk, sampled: int, start: int, end_key: Variant = null) -> void:
	_column += sampled
	if chunk.trunk_rows.y > 0 and _column >= chunk.trunk_rows.y:
		# A re-key, door swing or collision edit during the read or the
		# survey invalidates the clean rows too. Restart the full chunk.
		var still_same: bool = chunk.trunk_key == _chunk_key(coord) and not _keys.busy() and _blockers.is_empty() and not _door_tainted.has(coord)
		chunk.trunk_rows = Vector2i.ZERO
		chunk.trunk_key = ""
		if not still_same:
			_column = 0
			return
		_counts["trunk_repairs"] = int(_counts.get("trunk_repairs", 0)) + 1
		_column = WalkGrid.CHUNK_CELLS*WalkGrid.CHUNK_CELLS
	if _column != WalkGrid.CHUNK_CELLS*WalkGrid.CHUNK_CELLS: return
	if chunk_keys and not _finish_keyed_sample(coord, chunk, end_key): return
	chunk.state = WalkChunk.State.DERIVING
	chunk.sample_ms = (Time.get_ticks_usec()-start)/1000.0
	_counts.sampled += 1
	if not chunk_keys and _blockers.is_empty() and not _dynamic_chunks.has(coord) and not _door_tainted.has(coord): _io_queue.append({"kind":"save","chunk":chunk.cache_copy(),"coord":coord})
	_paint_queue.append(coord)
	_queue.pop_front(); _column = 0

## Perf overhaul 2026-11-21 (lane walk_grid): column sampling while the frame renders. Between
## RenderingServer.frame_pre_draw and frame_post_draw the main thread only renders (rendering on
## the main thread): no script, deferred call, tween or physics step runs and no body moves, so
## the Jolt space is stable for read-only queries from a worker. At pre-draw one high-priority
## task samples the queue head with the native sampler until a deadline of DRAW_SHARE of the last
## draw's length (capped); at post-draw the main thread waits for it (at most one column late) and
## does the bookkeeping. Without a drawn frame in the last DRAW_STALE frames (headless, minimised),
## with a separate render thread (render_thread.gd separate()) or without the native sampler, the
## main-thread budget samples as before. Rollback: DRAW_WINDOW_SAMPLING = false.
const DRAW_WINDOW_SAMPLING := false
const DRAW_SHARE := 0.8
const DRAW_CAP_US := 4000
const DRAW_MIN_US := 150
const DRAW_STALE := 2
## Waiting chunks keyed per drawn frame at most (each a physics box query).
const DRAW_KEYS := 16
var _draw_task := -1
var _draw_plan := {}
var _draw_done := 0
var _draw_started := 0
var _draw_length_us := 0
var _draw_frame := -1000
var _draw_usable := false
var _draw_door_checked := Vector2i(2147483647, 2147483647)

func _draw_window_setup() -> void:
	# `-- --walk-grid-draw-window=on|off` overrides the default for one launch (A/B and the proof).
	var wanted := DRAW_WINDOW_SAMPLING
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--walk-grid-draw-window="): wanted = arg.ends_with("=on")
	if not wanted or _column_sampler == null: return
	# 2026-11-25: asked through the render-thread helper. The engine consumes `--render-thread`, so the
	# old command-line test never saw it: with `=on` and a separate thread the worker would sample the
	# Jolt space while the main thread runs the next physics steps (pre-draw does not hold the main
	# thread then, and post-draw arrives as a deferred call).
	if preload("res://world/perf/render_thread.gd").separate(): return
	_draw_usable = true
	RenderingServer.frame_pre_draw.connect(_on_pre_draw)
	RenderingServer.frame_post_draw.connect(_on_post_draw)

func _draw_window_active() -> bool:
	return _draw_usable and Engine.get_process_frames() - _draw_frame <= DRAW_STALE

func _on_pre_draw() -> void:
	_draw_started = Time.get_ticks_usec()
	_draw_frame = Engine.get_process_frames()
	if _draw_task >= 0 or not ready_for_paths or not is_inside_tree(): return
	if _queue.is_empty(): return
	var space := get_world_3d().direct_space_state
	var terrain: Object = WorldTerrain.instance if is_instance_valid(WorldTerrain.instance) else null
	var length := clampi(int(_draw_length_us * DRAW_SHARE), DRAW_MIN_US, DRAW_CAP_US)
	# Chunks waiting for a key go first (cheap, and on the load path); taken off the queue here,
	# put back at post-draw if the deadline came first.
	# Keys are taken on the main thread (the registry is not shared with workers).
	var keying: Array[Vector2i] = []
	_draw_plan = {"start": _draw_started, "keying": keying, "keys": {}, "end_key": null}
	var chunk: WalkChunk = grid.chunks.get(_queue[0]) if not _queue.is_empty() else null
	if chunk != null and chunk.is_allocated():
		var coord := _queue[0]
		if coord != _draw_door_checked:
			_draw_door_checked = coord
			if _door_open_over(coord): _door_tainted[coord] = true
		_draw_plan.coord = coord; _draw_plan.chunk = chunk; _draw_plan.first = _column
	_draw_done = 0
	_draw_task = WorkerThreadPool.add_task(_draw_work.bind(space, _draw_plan, _draw_started + length, _blockers.values(), terrain),
		true, "Walk grid sampling (draw window)")

## Worker: keys of waiting chunks, then the same native column call the main-thread loop makes,
## then the end-of-sampling key when the chunk is done. Writes only `plan` and _draw_done.
func _draw_work(space: PhysicsDirectSpaceState3D, plan: Dictionary, deadline: int, blockers: Array, terrain: Object) -> void:
	if not plan.has("chunk") or Time.get_ticks_usec() >= deadline: return
	var chunk: WalkChunk = plan.chunk
	var first: int = plan.first
	var total := WalkGrid.CHUNK_CELLS*WalkGrid.CHUNK_CELLS
	_draw_done = _column_sampler.sample(space, _ray, _volume, chunk, first, total - first, deadline, bounds, blockers, terrain)

func _on_post_draw() -> void:
	_draw_length_us = Time.get_ticks_usec() - _draw_started
	_join_draw_task()

func _join_draw_task() -> void:
	if _draw_task < 0: return
	WorkerThreadPool.wait_for_task_completion(_draw_task)
	_draw_task = -1
	var plan := _draw_plan
	_draw_plan = {}
	var keys: Dictionary = plan.get("keys", {})
	var keying: Array = plan.get("keying", [])
	for i in range(keying.size() - 1, -1, -1):
		var c: Vector2i = keying[i]
		if not grid.chunks.has(c) or grid.chunks[c].state != WalkChunk.State.QUEUED: continue
		if not keys.has(c):
			_key_queue.push_front(c)
			continue
		_chunk_keys[c] = keys[c]
		_counts.keyed += 1
		_admit_keyed(c, grid.chunks[c], STAGE_DERIVED)
	if not plan.has("chunk"): return
	# Nothing can have changed the queue since pre-draw; checked anyway.
	if _draw_done <= 0 or _queue.is_empty() or _queue[0] != plan.coord or grid.chunks.get(plan.coord) != plan.chunk or _column != int(plan.first): return
	_counts["draw_columns"] = int(_counts.get("draw_columns", 0)) + _draw_done
	_advance_sampling(plan.coord, plan.chunk, _draw_done, int(plan.start), plan.end_key)

## A finished search (worker or native): cancelled, expanded to more chunks, delivered, or
## reported stale when the geometry it read changed meanwhile.
func _complete_search(result: Dictionary) -> void:
	var job := _active
	_active = {}
	search_counts.busy_ms += (Time.get_ticks_usec()-_search_started)/1000.0
	_deliver(job, result)

## Delivery of one finished search, shared by the single search and the parallel ones.
func _deliver(job: Dictionary, result: Dictionary) -> void:
	var current: bool = not bool(result.get("stale", false)) and (job.revision == revision or _answer_stands(job, result))
	if _cancelled.has(job.id):
		_cancelled.erase(job.id); search_counts.cancelled += 1
	elif current and _expand_route(job,result): search_counts.retry += 1
	elif current and job.kind == "path" and (result.get("path", PackedVector3Array()) as PackedVector3Array).is_empty():
		search_counts.failed += 1
		if job.callback.is_valid(): job.callback.call(result,job.id,revision)
	elif current and job.callback.is_valid(): job.callback.call(result,job.id,revision)
	elif job.callback.is_valid():
		job.callback.call({"path":PackedVector3Array(),"stale":true},job.id,revision); search_counts.stale += 1

## Perf 2026-12-24: where the ground changed at each revision, so that a route or a search elsewhere goes on. The new
## key of one chunk or a door that fell shut made every walking pony of the zone drop her search, her place in the
## queue and her route, and ask again in the same few steps. Rollback: CHANGE_PLACES = false.
static var CHANGE_PLACES := true
const CHANGES_KEPT := 32
## A body's width and the nearest-cell search round a changed chunk (metres).
const CHANGE_REACH := 2.0
const EVERYWHERE := Rect2(-1e6, -1e6, 2e6, 2e6)
## [revision, area], the newest last.
var _changes: Array[Array] = []

func _ground_changed(area := EVERYWHERE) -> void:
	revision += 1
	_changes.append([revision, area.grow(CHANGE_REACH)])
	if _changes.size() > CHANGES_KEPT: _changes.pop_front()

## True when the ground this line passes over changed after revision `since`, or when that is no longer known.
func line_changed(line: PackedVector3Array, since: int) -> bool:
	if since == revision: return false
	var age := revision - since
	if not CHANGE_PLACES or line.is_empty() or age < 0 or age > _changes.size(): return true
	if int(_changes[-1][0]) != revision or int(_changes[-age][0]) != since + 1: return true
	for k in range(_changes.size() - age, _changes.size()):
		var area: Rect2 = _changes[k][1]
		var a := Vector2(line[0].x, line[0].z)
		if area.has_point(a): return true
		for i in range(1, line.size()):
			var b := Vector2(line[i].x, line[i].z)
			if area.intersects(Rect2(a, Vector2.ZERO).expand(b), true): return true
			a = b
	return false

## An answer from before a change stands when the way it names is as it was. The native search looks itself at
## every chunk it read (navigation_jobs.cpp poll: "Route geometry changed while searching"). "No route" does
## not stand: the change may have opened one.
func _answer_stands(job: Dictionary, result: Dictionary) -> bool:
	var line: PackedVector3Array = result.get("path", PackedVector3Array())
	if job.kind == "wander":
		var goal: Vector3 = result.get("destination", Vector3.INF)
		if goal.is_finite(): line = PackedVector3Array([goal])
	return not line_changed(line, int(job.revision))

## Starts the active route search on the native backend; false keeps the GDScript worker.
func _start_native(job: Dictionary, snapshot: Dictionary) -> bool:
	var submitted := _submit_native(job, snapshot)
	if submitted.is_empty(): return false
	_native_handle = PackedInt64Array([submitted[0], submitted[1]])
	_native_busy = true
	return true

## Submits one native route intent: [actor slot, actor generation, intent generation], or empty.
func _submit_native(job: Dictionary, snapshot: Dictionary) -> PackedInt64Array:
	if _native_world < 0:
		_native_world = NATIVE_BACKEND.acquire_world()
		if _native_world < 0: return PackedInt64Array()
	var native := NATIVE_BACKEND.instance()
	_sync_native(snapshot)
	var requester: Object = job.callback.get_object() if job.callback.is_valid() else null
	var key: int = requester.get_instance_id() if requester != null else 0
	var handle := _native_actor_for(key, NATIVE_BACKEND.profile_of(job.profile))
	if handle.size() != 2:
		push_error("Native route search could not register a %s actor; using the GDScript search" % zone_id)
		return PackedInt64Array()
	_native_generation += 1
	var intent := {"owner": key, "generation": _native_generation, "from": job.from, "goal": job.to,
		"any_floor": bool(job.get("any_floor", false)), "relaxed": bool(job.get("relaxed", false)),
		"expansion_limit": _search_limit, "priority": 1 if bool(job.get("priority", false)) else 0}
	if _open_route(job):
		intent["use_corridor"] = false
		intent["expansion_limit"] = maxi(_search_limit, int(_open_rules().open_limit))
	# Phase 2 follower options (only with -- --native-navigation follow): a cramped start may leave
	# its nook along capsule-sized floor, and obstruction evidence keeps the search out of discs.
	var extra: Dictionary = job.get("extra", {})
	if extra.has("escape_reach"): intent["escape_reach"] = float(extra.escape_reach)
	if extra.has("blocked"): intent["blocked"] = extra.blocked
	var accepted: int = native.submit_intent(handle[0], handle[1], intent)
	if accepted != _native_generation:
		push_error("Native route search rejected a %s request; using the GDScript search" % zone_id)
		return PackedInt64Array()
	search_counts.native += 1
	return PackedInt64Array([handle[0], handle[1], _native_generation])

## The native actor [slot, generation] of one requester (a navigator), registered on first use and
## shared by its searches and its native follower. Empty when the native world is unavailable.
func _native_actor_for(key: int, profile: Dictionary) -> PackedInt64Array:
	var native := NATIVE_BACKEND.instance()
	if native == null or _native_world < 0: return PackedInt64Array()
	var handle: PackedInt64Array = _native_actors.get(key, PackedInt64Array())
	if handle.size() == 2 and native.is_actor_live(handle[0], handle[1]):
		native.update_actor_profile(handle[0], handle[1], profile)
		return handle
	_sweep_native_actors()
	handle = native.register_actor(_native_world, profile)
	if handle.size() == 2:
		_native_actors[key] = handle
	return handle

## Phase 2 follower: the requester's native actor in this service's world, with the current READY
## chunks published (once per revision; free while the snapshot is unchanged). Empty when the
## native backend cannot run here.
func native_follow_actor(requester: Object, locomotion: Resource) -> PackedInt64Array:
	if not NATIVE_BACKEND.follow_enabled() or requester == null: return PackedInt64Array()
	if _native_world < 0:
		_native_world = NATIVE_BACKEND.acquire_world()
		if _native_world < 0: return PackedInt64Array()
	_sync_native(grid.snapshot())
	return _native_actor_for(requester.get_instance_id(), NATIVE_BACKEND.profile_of(WalkGrid.profile(locomotion)))

## Keeps the follower's ground current: publishes chunks that changed since the last call.
func native_follow_sync() -> void:
	if _native_world >= 0: _sync_native(grid.snapshot())

## Publishes changed READY chunk views (each converted once per revision) and removes
## chunks that left the snapshot. Skipped while the snapshot object is unchanged.
func _sync_native(snapshot: Dictionary) -> void:
	if is_same(snapshot, _native_synced): return
	_native_synced = snapshot
	_counts["native_syncs"] = int(_counts.get("native_syncs", 0)) + 1
	# Only the chunks told since the last hand-over (WalkGrid.touch); `snapshot` is always the current one.
	if not grid.unsynced_all:
		for coord: Vector2i in grid.unsynced: _sync_view(coord, snapshot.get(coord))
		grid.unsynced.clear()
		return
	grid.unsynced_all = false
	grid.unsynced.clear()
	for coord: Vector2i in _native_views.keys():
		if not snapshot.has(coord):
			NATIVE_BACKEND.remove_chunk(_native_world, coord)
			_native_views.erase(coord)
	for coord: Vector2i in snapshot: _sync_view(coord, snapshot[coord])

## One chunk's view, or null when it has left the snapshot.
func _sync_view(coord: Vector2i, view: Variant) -> void:
	if view != null:
		if is_same(_native_views.get(coord), view): return
		if NATIVE_BACKEND.publish_view(_native_world, coord, view) > 0:
			_native_views[coord] = view
			return
	elif not _native_views.has(coord): return
	NATIVE_BACKEND.remove_chunk(_native_world, coord)
	_native_views.erase(coord)

func _poll_native() -> void:
	for result: Dictionary in NATIVE_BACKEND.take_results(_native_world):
		if _native_handle.size() != 2 or int(result.get("slot", -1)) != _native_handle[0] \
				or int(result.get("generation", -1)) != _native_handle[1] \
				or int(result.get("intent_generation", -1)) != _native_generation:
			continue
		_native_busy = false
		search_counts.native_cpu_ms += float(result.get("cpu_ms", 0.0))
		_complete_search(NATIVE_BACKEND.legacy_result(result))
		return

func _cancel_native() -> void:
	var native := NATIVE_BACKEND.instance()
	if _native_busy and native != null and _native_handle.size() == 2:
		native.cancel_intent(_native_handle[0], _native_handle[1], _native_generation)
	_native_busy = false

## Requesters that left the tree keep no native actor slot.
func _sweep_native_actors() -> void:
	if _native_actors.size() < 64: return
	var native := NATIVE_BACKEND.instance()
	for key: int in _native_actors.keys():
		if key != 0 and not is_instance_id_valid(key):
			var handle: PackedInt64Array = _native_actors[key]
			if native != null: native.unregister_actor(handle[0], handle[1])
			_native_actors.erase(key)

func _release_native() -> void:
	if _native_world < 0: return
	_cancel_native()
	var native := NATIVE_BACKEND.instance()
	if native != null:
		for handle: PackedInt64Array in _native_actors.values():
			native.unregister_actor(handle[0], handle[1])
	_native_actors.clear(); _native_views.clear(); _native_synced = {}
	grid.unsynced_all = true
	NATIVE_BACKEND.release_world(_native_world)
	_native_world = -1

## dev 2026-10-20 multithreading: parallel searches. One-line rollback: PARALLEL_SEARCH = false
## (or `-- --native-navigation off`) restores the single search per service with the GDScript
## wander. With it on, wander searches run natively (PonyWanderJob, one low-priority
## WorkerThreadPool task each) and route searches as native intents (their scheduler workers follow
## the pool too), up to NATIVE_BACKEND.search_concurrency() at once across all services.
## Each search reads its own immutable snapshot (native chunks published once per revision on
## the main thread; workers never see nodes or Dictionaries).
## Ownership: _running, _jobs, callbacks and the counter below are main thread only. A running
## search's result crosses back through the pool's task completion (wander) or the native result
## queue (route), both polled here. Delivery keeps today's rules: a job records `revision` when
## it starts and is reported stale if the geometry changed meanwhile; at most one search per
## requester runs at a time, so one pony's results keep their request order; finished searches
## are delivered in start order.
const PARALLEL_SEARCH := true
## Searches running in parallel, oldest first: {job, key, kind, started, done, result,
## wander (PonyWanderJob) | handle [slot, generation, intent generation]}.
var _running: Array[Dictionary] = []
## Parallel searches in flight over every service (main thread only).
static var _parallel_in_flight := 0

func _requester_key(job: Dictionary) -> int:
	var callback: Callable = job.callback
	var requester: Object = callback.get_object() if callback.is_valid() else null
	return requester.get_instance_id() if requester != null else 0

## Starts every ready job the concurrency budget allows, in queue order (the same readiness and
## chunk-admission rules as the single search: only the oldest waiter admits missing chunks).
func _dispatch_parallel() -> void:
	# Nothing waits: nothing can start and the running count (the peak) only grows below.
	if _jobs.is_empty(): return
	var limit := NATIVE_BACKEND.search_concurrency()
	var busy := {}
	for entry: Dictionary in _running: busy[entry.key] = true
	var i := 0
	while i < _jobs.size() and _parallel_in_flight < limit:
		var job := _jobs[i]
		if not _route_chunks_ready(job):
			i += 1
			continue
		var key := _requester_key(job)
		if busy.has(key):
			i += 1
			continue
		_take_waiting_job(i)
		if not _start_parallel(job, key):
			# The native backend refused it: the GDScript worker takes this job, as before.
			_active = job
			_active.revision = revision
			_active.cancel_signal = Semaphore.new()
			search_counts[job.kind] += 1; _search_started = Time.get_ticks_usec()
			_worker = WorkerThreadPool.add_task(_search.bind(grid.snapshot(),job),false,"Pony terrain route")
			return
		busy[key] = true
	search_counts.concurrent_peak = maxi(int(search_counts.get("concurrent_peak", 0)), _running.size())

func _start_parallel(job: Dictionary, key: int) -> bool:
	var snapshot := grid.snapshot()
	_search_limit = int(_quality_node.get_value("nav_search_limit", WalkPlanner.LIMIT)) if is_instance_valid(_quality_node) else WalkPlanner.LIMIT
	var entry := {"job": job, "key": key, "kind": str(job.kind), "started": Time.get_ticks_usec(), "done": false, "result": {}}
	if job.kind == "path":
		var submitted := _submit_native(job, snapshot)
		if submitted.is_empty(): return false
		entry.handle = submitted
	else:
		if _native_world < 0:
			_native_world = NATIVE_BACKEND.acquire_world()
			if _native_world < 0: return false
		_sync_native(snapshot)
		var context: Dictionary = job.get("context", {})
		# The seed is drawn here, on the main thread: concurrent searches never share the global RNG.
		var params := {"from": job.from, "radius": float(job.radius), "interest": job.interest,
			"home": job.get("home", Vector3.INF), "leash": float(job.get("leash", INF)),
			"recent": context.get("recent", []), "heading": context.get("heading", Vector3.ZERO), "seed": randi()}
		var wander: RefCounted = NATIVE_BACKEND.instance().wander_job(_native_world, NATIVE_BACKEND.profile_of(job.profile), params)
		if wander == null: return false
		wander.start()
		entry.wander = wander
		search_counts.native_wander = int(search_counts.get("native_wander", 0)) + 1
	job.revision = revision
	search_counts[job.kind] += 1
	_running.append(entry)
	_parallel_in_flight += 1
	_native_busy = _running_route()
	return true

func _running_route() -> bool:
	for entry: Dictionary in _running:
		if entry.kind == "path": return true
	return false

## Collects finished parallel searches and delivers them, oldest first.
func _poll_parallel() -> void:
	if _native_world >= 0 and _running_route():
		for result: Dictionary in NATIVE_BACKEND.take_results(_native_world):
			for entry: Dictionary in _running:
				if entry.done or entry.kind != "path": continue
				var handle: PackedInt64Array = entry.handle
				if int(result.get("slot", -1)) != handle[0] or int(result.get("generation", -1)) != handle[1] \
						or int(result.get("intent_generation", -1)) != handle[2]:
					continue
				entry.done = true
				search_counts.native_cpu_ms += float(result.get("cpu_ms", 0.0))
				entry.result = NATIVE_BACKEND.legacy_result(result)
				break
	var finished: Array[Dictionary] = []
	for i in range(_running.size()-1, -1, -1):
		var entry: Dictionary = _running[i]
		if not entry.done and entry.kind == "wander" and entry.wander.is_done():
			entry.done = true
			entry.result = {"destination": entry.wander.destination(), "intent": entry.job.get("intent", "Exploring")}
		if entry.done:
			finished.push_front(entry)
			_running.remove_at(i)
			_parallel_in_flight -= 1
	_native_busy = _running_route()
	# Callbacks may request or cancel searches; finished entries are already out of _running.
	for entry: Dictionary in finished:
		search_counts.busy_ms += (Time.get_ticks_usec()-int(entry.started))/1000.0
		_deliver(entry.job, entry.result)

## Cancels one parallel search: a route intent is withdrawn at once and never answers; a wander is
## told to stop and is dropped silently when its task ends (the single search's rule).
func _cancel_parallel(id: int) -> void:
	for i in range(_running.size()-1, -1, -1):
		var entry: Dictionary = _running[i]
		if int(entry.job.id) != id: continue
		if entry.kind == "path":
			var native := NATIVE_BACKEND.instance()
			var handle: PackedInt64Array = entry.handle
			if native != null: native.cancel_intent(handle[0], handle[1], handle[2])
			_running.remove_at(i)
			_parallel_in_flight -= 1
			search_counts.busy_ms += (Time.get_ticks_usec()-int(entry.started))/1000.0
			search_counts.cancelled += 1
		else:
			_cancelled[id] = true
			entry.wander.cancel()
	_native_busy = _running_route()

## Zone unload: stops every parallel search. Returns true when none is left; `block` waits for
## running wander tasks (each stops within 128 cells once cancelled).
func _drain_parallel(block: bool) -> bool:
	for i in range(_running.size()-1, -1, -1):
		var entry: Dictionary = _running[i]
		if entry.kind == "wander":
			entry.wander.cancel()
			if block: entry.wander.wait()
			elif not entry.wander.is_done(): continue
		_running.remove_at(i)
		_parallel_in_flight -= 1
	_native_busy = _running_route()
	return _running.is_empty()

## Body-room results shared by this service's searches (one search runs at a time).
var _search_room := {"views": {}, "profiles": {}, "entries": 0}

func _search(snapshot: Dictionary, job: Dictionary) -> void:
	var planner := WalkPlanner.new()
	planner.cancel_signal = job.cancel_signal
	planner.shared = _search_room
	planner.limit = _search_limit
	if job.kind == "wander":
		_pending_result = {"destination":planner.wander(snapshot,job.from,job.profile,job.radius,job.interest,job.get("home",Vector3.INF),job.get("leash",INF),job.get("context",{})), "intent":job.get("intent", "Exploring")}
	else:
		planner.use_corridor = not _open_route(job)
		_pending_result = planner.plan(snapshot,job.from,job.to,job.profile,job.get("any_floor",false),job.get("relaxed",false))

func _open_rules() -> Dictionary:
	return OPEN_ROUTES_QUEST if OS.has_feature("android") else OPEN_ROUTES_DESKTOP

## True when this route search skips the coarse corridor (OPEN_ROUTES).
func _open_route(job: Dictionary) -> bool:
	if not OPEN_ROUTES or str(job.get("kind", "path")) != "path" or bool(job.get("corridor_only", false)): return false
	if _search_limit < WalkPlanner.LIMIT: return false
	var from: Vector3 = job.get("from", Vector3.ZERO)
	var to: Vector3 = job.get("to", Vector3.ZERO)
	return Vector2(from.x - to.x, from.z - to.z).length() <= float(_open_rules().corridor_off_m)

func _sample_column(chunk: WalkChunk, column: int) -> void:
	chunk.clear_column(column)
	var cell := chunk.coord*WalkGrid.CHUNK_CELLS + Vector2i(column%WalkGrid.CHUNK_CELLS,column/WalkGrid.CHUNK_CELLS)
	var x := (cell.x+.5)*WalkGrid.CELL
	var z := (cell.y+.5)*WalkGrid.CELL
	var space := get_world_3d().direct_space_state
	_ray.from = Vector3(x,bounds.end.y+5.0,z)
	_ray.to = Vector3(x,bounds.position.y-5.0,z)
	_ray.collision_mask = WATER_MASK
	_ray.hit_from_inside = false
	var water := space.intersect_ray(_ray)
	var water_y: float = water.position.y if not water.is_empty() else -INF
	_ray.collision_mask = 1
	var height := bounds.end.y+5.0
	var found := 0
	var base_excludes: Array[RID] = _ray.exclude.duplicate()
	var floor_excludes: Array[RID] = base_excludes.duplicate()
	for attempt in 6:
		_ray.from = Vector3(x,height,z)
		_ray.to = Vector3(x,bounds.position.y-5.0,z)
		_ray.hit_from_inside = false
		_ray.exclude = floor_excludes
		var hit := space.intersect_ray(_ray)
		_ray.exclude = base_excludes # Overhead geometry must still constrain headroom.
		if hit.is_empty(): break
		height = hit.position.y-.025
		# Non-walkable roof/ceiling shells still block motion and headroom rays,
		# but must not consume both floor spans above an accessible restaurant.
		if hit.collider.get_meta("navigation_ceiling", false):
			floor_excludes.append(hit.rid)
			continue
		if hit.normal.y <= .01: continue
		var slot := column*WalkGrid.SPANS+found
		chunk.floor_y[slot] = hit.position.y
		chunk.slope_deg[slot] = ceili(rad_to_deg(acos(clampf(hit.normal.y,-1,1)))-.001)
		chunk.water_depth[slot] = maxf(0.0,water_y-hit.position.y)
		chunk.flags[slot] = WalkGrid.SOLID | (WalkGrid.WATER if chunk.water_depth[slot] > .001 else 0)
		_ray.from = hit.position+Vector3.UP*.03
		_ray.to = Vector3(x,bounds.end.y+5.0,z)
		_ray.hit_from_inside = true
		var ceiling := space.intersect_ray(_ray)
		chunk.headroom[slot] = ceiling.position.y-hit.position.y if not ceiling.is_empty() else INF
		# Catch thin vertical walls between column centres. The foot band clears
		# ordinary ramp rise across this radius, while final profile erosion owns width.
		_volume.transform = Transform3D(Basis.IDENTITY,hit.position+Vector3.UP*.237)
		if not space.intersect_shape(_volume,1).is_empty(): chunk.headroom[slot] = 0.0
		for box in _blockers.values():
			if box.grow(.18).has_point(hit.position+Vector3.UP*.3): chunk.headroom[slot] = 0.0
		found += 1
		if found >= WalkGrid.SPANS: break
	if found > 0:
		_merge_terrain(chunk, column, water_y)
	if found == 0 and is_instance_valid(WorldTerrain.instance):
		# No physics floor here (unloaded zone, or outside Terrain3D's dynamic collision
		# radius): the world heightmap is the ground.
		var ground: float = WorldTerrain.instance.height_at(Vector3(x,0.0,z))
		if is_finite(ground):
			var normal: Vector3 = WorldTerrain.instance.normal_at(Vector3(x,ground,z))
			var slot := column*WalkGrid.SPANS
			chunk.floor_y[slot] = ground
			chunk.slope_deg[slot] = ceili(rad_to_deg(acos(clampf(normal.y,-1,1)))-.001)
			chunk.water_depth[slot] = maxf(0.0,water_y-ground)
			chunk.flags[slot] = WalkGrid.SOLID | (WalkGrid.WATER if chunk.water_depth[slot] > .001 else 0)
			# A Terrain3D fallback is still surrounded by real rocks/plants. The lack
			# of a downward floor hit must not grant clearance through those colliders.
			_ray.from = Vector3(x, ground + .03, z)
			_ray.to = Vector3(x, maxf(ground + 3.0, bounds.end.y + 5.0), z)
			_ray.hit_from_inside = true
			var ceiling := space.intersect_ray(_ray)
			chunk.headroom[slot] = ceiling.position.y-ground if not ceiling.is_empty() else INF
			_volume.transform = Transform3D(Basis.IDENTITY, Vector3(x, ground + .237, z))
			if not space.intersect_shape(_volume, 1).is_empty(): chunk.headroom[slot] = 0.0
			for box in _blockers.values():
				if box.grow(.18).has_point(Vector3(x,ground+.3,z)): chunk.headroom[slot] = 0.0

## Horseville overhaul (2026-11-23 play test; from PR #20 "Fix followers getting stuck at house entrances and on buried
## approach ramps", ponywizard, its merge done after the native sampler too, which this game's library cannot change).
## Terrain3D only has collision near the player: sampled farther off, a column's rays pass through the ground and
## land on whatever lies under it, the Carousel Boutique's buried entry ramp (0.55 m under the street, a false drop
## no pony could step down, cached for good), a lowered building's foundation, the bank under a bridge. Seen from
## near, the same column has the ground on top. The heightmap's ground joins the column's floors in height order
## unless a floor already lies on it, so a column reads the same however far the player stood when it was sampled.
func _merge_terrain(chunk: WalkChunk, column: int, water_y := NAN) -> void:
	var terrain: Node = WorldTerrain.instance if is_instance_valid(WorldTerrain.instance) else null
	if terrain == null: return
	var cell := chunk.coord*WalkGrid.CHUNK_CELLS + Vector2i(column%WalkGrid.CHUNK_CELLS,column/WalkGrid.CHUNK_CELLS)
	var x := (cell.x+.5)*WalkGrid.CELL
	var z := (cell.y+.5)*WalkGrid.CELL
	var first := column*WalkGrid.SPANS
	var found := 0
	while found < WalkGrid.SPANS and is_finite(chunk.floor_y[first+found]) and chunk.flags[first+found] & WalkGrid.SOLID: found += 1
	if found == 0: return                        # (the sampler's own heightmap fallback has it)
	var ground: float = terrain.height_at(Vector3(x,0,z))
	if not is_finite(ground): return              # a terrain hole (under a building) or no region
	var index := 0
	while index < found and chunk.floor_y[first+index] > ground+.025: index += 1
	if index == WalkGrid.SPANS: return
	var slot := first+index
	if index < found:
		if chunk.floor_y[slot] >= ground-.025: return     # the ground itself, or a floor on it
		if index+1 < WalkGrid.SPANS:
			chunk.floor_y[slot+1] = chunk.floor_y[slot]
			chunk.slope_deg[slot+1] = chunk.slope_deg[slot]
			chunk.water_depth[slot+1] = chunk.water_depth[slot]
			chunk.flags[slot+1] = chunk.flags[slot]
			chunk.headroom[slot+1] = minf(chunk.headroom[slot], ground-chunk.floor_y[slot])
	var space := get_world_3d().direct_space_state
	if is_nan(water_y):
		_ray.from = Vector3(x,bounds.end.y+5.0,z); _ray.to = Vector3(x,bounds.position.y-5.0,z)
		_ray.collision_mask = WATER_MASK; _ray.hit_from_inside = false
		var water := space.intersect_ray(_ray)
		water_y = water.position.y if not water.is_empty() else -INF
		_ray.collision_mask = 1
	var normal: Vector3 = terrain.normal_at(Vector3(x,ground,z))
	chunk.floor_y[slot] = ground
	chunk.slope_deg[slot] = ceili(rad_to_deg(acos(clampf(normal.y,-1,1)))-.001)
	chunk.water_depth[slot] = maxf(0.0,water_y-ground)
	chunk.flags[slot] = WalkGrid.SOLID | (WalkGrid.WATER if chunk.water_depth[slot] > .001 else 0)
	# its clearance against the same scenery and blockers as any other floor
	_ray.from = Vector3(x, ground + .03, z)
	_ray.to = Vector3(x, maxf(ground + 3.0, bounds.end.y + 5.0), z)
	_ray.hit_from_inside = true
	var ceiling := space.intersect_ray(_ray)
	chunk.headroom[slot] = ceiling.position.y-ground if not ceiling.is_empty() else INF
	_volume.transform = Transform3D(Basis.IDENTITY, Vector3(x, ground + .237, z))
	if not space.intersect_shape(_volume, 1).is_empty(): chunk.headroom[slot] = 0.0
	for box in _blockers.values():
		if box.grow(.18).has_point(Vector3(x,ground+.3,z)): chunk.headroom[slot] = 0.0


## Trail weights of the chunk being painted (terrain_paths.chunk_weights).
var _trail_chunk: WalkChunk
var _trail_weights := PackedFloat64Array()

## 0.1.0 perf: _apply_paint() over a run of columns in one call, with the chunk's arrays held in
## locals and stored back once. `chunk.trail_weight[slot] = x` copied the whole 8 KB array on every
## write (the property read shares it, the write copies it): two copies per column, 64 MB per chunk.
## Same columns, same values, same per-column time check as the old loop. Rollback: PAINT_RUNS = false.
const PAINT_RUNS := true

## Without the native reader the fallback makes 16,384 terrain calls
## in one go. Leave those to the deadline-aware per-column path instead.
func _paint_weights(coord: Vector2i) -> PackedFloat64Array:
	if not ClassDB.class_exists(&"PonyTrailWeights"): return PackedFloat64Array()
	return _terrain_paths.chunk_weights(coord, WalkGrid.CELL, WalkGrid.CHUNK_CELLS)

## Columns from `first` until the chunk ends, its quick finish (nothing to paint) or `deadline`
## (usec); at least one. Returns how many it painted.
func _apply_paint_run(chunk: WalkChunk, first: int, deadline: int) -> int:
	var total := WalkGrid.CHUNK_CELLS*WalkGrid.CHUNK_CELLS
	var quick := layers.rasters.is_empty() and not chunk.painted and not is_instance_valid(_terrain_paths.data)
	if first == 0:
		chunk._cached_view = {}
		if chunk.trail_weight.size() != chunk.flags.size(): chunk.trail_weight.resize(chunk.flags.size())
	if first == 0 or _trail_chunk != chunk:
		_trail_chunk = chunk
		_trail_weights = _paint_weights(chunk.coord)
	var weights := _trail_weights
	var trail := chunk.trail_weight
	var floor_y := chunk.floor_y
	var flags := chunk.flags
	var paint_cost := chunk.paint_cost
	var painting := not (layers.rasters.is_empty() and not chunk.painted)
	# Most rural tiles have no road. All slots then receive zero regardless
	# of height. Fill the packed array once, including any old trail marks.
	if first == 0 and not painting and weights.size() == total and weights.count(0.0) == total:
		trail.fill(0)
		chunk.trail_weight = trail
		return total
	var terrain: Node = WorldTerrain.instance if is_instance_valid(WorldTerrain.instance) else null
	var base := chunk.coord*WalkGrid.CHUNK_CELLS
	var column := first
	while true:
		var cell := base+Vector2i(column%WalkGrid.CHUNK_CELLS,column/WalkGrid.CHUNK_CELLS)
		var terrain_point := Vector3((cell.x+.5)*WalkGrid.CELL,0,(cell.y+.5)*WalkGrid.CELL)
		var surface_weight: float = weights[column] if column < weights.size() else _terrain_paths.weight_at(terrain_point)
		var ground: float = terrain.height_at(terrain_point) if terrain != null and surface_weight > 0.0 else NAN
		for span in WalkGrid.SPANS:
			var slot := column*WalkGrid.SPANS+span
			trail[slot] = roundi(surface_weight*255.0) if is_finite(ground) and absf(floor_y[slot]-ground)<.5 else 0
		if painting:
			var local := _content.to_local(terrain_point)
			var xz := Vector2(local.x,local.z)
			var paint := layers.flags_at(xz)
			var cost := layers.cost_at(xz)
			paint_cost[column] = 255 if is_inf(cost) else mini(254,roundi(cost*WalkGrid.PAINT_SCALE))
			for span in WalkGrid.SPANS:
				var slot := column*WalkGrid.SPANS+span
				flags[slot] &= ~(WalkGrid.PAINT_BLOCK|WalkGrid.PAINT_TRAIL|WalkGrid.PAINT_FORD)
				if paint.block: flags[slot] |= WalkGrid.PAINT_BLOCK
				if paint.trail: flags[slot] |= WalkGrid.PAINT_TRAIL
				if paint.ford: flags[slot] |= WalkGrid.PAINT_FORD
				# Paint conveys intent; it cannot conjure a bridge or make deep water safe.
				if paint.lake and not paint.ford and not (paint.bridge and span == 0 and chunk.water_depth[slot] <= .001): flags[slot] |= WalkGrid.PAINT_BLOCK
		column += 1
		if quick or column == total or Time.get_ticks_usec() >= deadline: break
	chunk.trail_weight = trail
	if painting:
		chunk.flags = flags
		chunk.paint_cost = paint_cost
	return column - first

func _apply_paint(chunk: WalkChunk, column: int) -> void:
	if column == 0: chunk._cached_view = {}
	if column == 0 and chunk.trail_weight.size() != chunk.flags.size(): chunk.trail_weight.resize(chunk.flags.size())
	var terrain_point := Vector3((chunk.coord.x*WalkGrid.CHUNK_CELLS+column%WalkGrid.CHUNK_CELLS+.5)*WalkGrid.CELL,0,
		(chunk.coord.y*WalkGrid.CHUNK_CELLS+column/WalkGrid.CHUNK_CELLS+.5)*WalkGrid.CELL)
	# The whole chunk's trail weights at its first column (or when another chunk interleaves).
	if column == 0 or _trail_chunk != chunk:
		_trail_chunk = chunk
		_trail_weights = _paint_weights(chunk.coord)
	var surface_weight: float = _trail_weights[column] if column < _trail_weights.size() else _terrain_paths.weight_at(terrain_point)
	var ground := WorldTerrain.instance.height_at(terrain_point) if is_instance_valid(WorldTerrain.instance) and surface_weight > 0.0 else NAN
	for span in WalkGrid.SPANS:
		var slot := column*WalkGrid.SPANS+span
		chunk.trail_weight[slot] = roundi(surface_weight*255.0) if is_finite(ground) and absf(chunk.floor_y[slot]-ground)<.5 else 0
	if layers.rasters.is_empty() and not chunk.painted: return
	if true:
		var cell := chunk.coord*WalkGrid.CHUNK_CELLS+Vector2i(column%WalkGrid.CHUNK_CELLS,column/WalkGrid.CHUNK_CELLS)
		var world := Vector3((cell.x+.5)*WalkGrid.CELL,0,(cell.y+.5)*WalkGrid.CELL)
		var local := _content.to_local(world)
		var xz := Vector2(local.x,local.z)
		var paint := layers.flags_at(xz)
		var cost := layers.cost_at(xz)
		chunk.paint_cost[column] = 255 if is_inf(cost) else mini(254,roundi(cost*WalkGrid.PAINT_SCALE))
		for span in WalkGrid.SPANS:
			var slot := column*WalkGrid.SPANS+span
			chunk.flags[slot] &= ~(WalkGrid.PAINT_BLOCK|WalkGrid.PAINT_TRAIL|WalkGrid.PAINT_FORD)
			if paint.block: chunk.flags[slot] |= WalkGrid.PAINT_BLOCK
			if paint.trail: chunk.flags[slot] |= WalkGrid.PAINT_TRAIL
			if paint.ford: chunk.flags[slot] |= WalkGrid.PAINT_FORD
			# Paint conveys intent; it cannot conjure a bridge or make deep water safe.
			if paint.lake and not paint.ford and not (paint.bridge and span == 0 and chunk.water_depth[slot] <= .001): chunk.flags[slot] |= WalkGrid.PAINT_BLOCK

func ensure_chunk(c: Vector2i) -> void:
	# An explicit owner has asked for this ground, including placement and
	# command_support calls that do not create a path request.
	_survey_only.erase(c)
	if grid.chunks.has(c): grid.chunks[c].last_used_frame = Engine.get_physics_frames(); return
	if grid.chunks.size() >= max_chunks and not _evict(): return
	var chunk := WalkChunk.new(); chunk.coord = c
	_admitted_at[c] = Time.get_ticks_msec()
	_admit(c, chunk, _derive_cache)
	grid.chunks[c] = chunk
	# No snapshot reset: a new chunk is QUEUED or SAMPLING, never in the snapshot (and
	# _evict above resets it itself).
	chunk.last_used_frame = Engine.get_physics_frames()

## Admit the oldest route before processing terrain queues. Later routes can still start if their
## chunks are already ready. Make one attempt even if the admission slice is already spent.
func _admit_waiting_route(deadline: int) -> void:
	# The player may have left after a background pair request was queued.
	# Preserve any ready search; release its waiter only if it still needs ground.
	if not _jobs.is_empty() and _jobs[0].kind == "path" and _jobs[0].get("relaxed",false) and _remote_pair(_jobs[0].callback) and not _route_chunks_ready(_jobs[0]):
		var survey := _jobs[0]
		_take_waiting_job(0)
		survey.callback.call_deferred({"stale":true,"path":PackedVector3Array()}, survey.id, revision)
	if _jobs.is_empty(): return
	var admitted := 0
	for c: Vector2i in _jobs[0].chunks:
		if grid.chunks.has(c): continue
		if admitted > 0 and Time.get_ticks_usec() >= deadline: break
		ensure_chunk(c)
		# A full cache of protected chunks cannot admit any other coordinate either.
		if not grid.chunks.has(c): break
		if _jobs.size() == 1 and _jobs[0].kind == "path" and _jobs[0].get("relaxed", false) and not _jobs[0].get("priority", false):
			if _pair_owner(_jobs[0].callback) != null:
				_survey_only[c] = grid.chunks[c].get_instance_id()
		admitted += 1
	if admitted > 0:
		_counts["route_admitted"] = int(_counts.get("route_admitted", 0)) + admitted

func _route_chunks_ready(job: Dictionary) -> bool:
	# The chunk that was missing the last time is asked first: a route across town looked at its many
	# ready ones on each step before it came to the same missing one.
	var missing: Variant = job.get("missing")
	if missing != null:
		var still: WalkChunk = grid.chunks.get(missing)
		if still == null or still.state != WalkChunk.State.READY: return false
	for c: Vector2i in job.chunks:
		var chunk: WalkChunk = grid.chunks.get(c)
		if chunk == null or chunk.state != WalkChunk.State.READY:
			job.missing = c
			return false
	return true

## Disk first: a derived copy skips DERIVING, a sampled copy skips physics; else sample.
func _admit(c: Vector2i, chunk: WalkChunk, derived: bool) -> void:
	if chunk_keys:
		# Keyed in _physics_process inside the step budget, then _admit_keyed().
		chunk.state = WalkChunk.State.QUEUED
		if c not in _key_queue: _key_queue.append(c)
		return
	if _blockers.is_empty() and not _dynamic_chunks.has(c):
		var path := _derived_path(c) if derived else ""
		var is_derived := path != "" and FileAccess.file_exists(path)
		if not is_derived: path = _cache_dir.path_join("%d_%d.res"%[c.x,c.y])
		if FileAccess.file_exists(path):
			chunk.state = WalkChunk.State.QUEUED
			_io_queue.append({"kind":"load","coord":c,"revision":revision,"derived":is_derived,"path":path})
			return
	chunk.allocate()
	chunk.state = WalkChunk.State.SAMPLING
	_queue.append(c)

## A keyed chunk: its derived copy, else its sampled copy, when the stored key matches; else
## sampling. The loaded file's key is checked again when the IO worker returns it (_poll_io).
## Stages, each tried once in order: STAGE_DERIVED (the user's painted copy), STAGE_SAMPLED (the
## baked chunk when its key matches, else the user's sampled copy), then sampling.
const STAGE_DERIVED := 0
const STAGE_SAMPLED := 1
const STAGE_SAMPLE := 2
func _admit_keyed(c: Vector2i, chunk: WalkChunk, stage: int) -> void:
	var key := str(_chunk_keys.get(c, ""))
	if key != "" and _blockers.is_empty() and not _dynamic_blocks(c):
		var baked: Array = _baked.get(c, [])
		var baked_path := _baked_path
		var baked_match := not baked.is_empty() and str(baked[0]) == key
		if not baked_match and _room_samples.has(c) and _room_samples[c].has(key):
			baked = _room_samples[c][key]
			baked_path = BAKE.ROOMS
			baked_match = true
		if stage <= STAGE_DERIVED and _derive_cache and baked_match and str(baked[3]) != "" and str(baked[3]) == _derive_key(c, key):
			# The baked chunk painted exactly as this world would paint it: ready without painting.
			chunk.state = WalkChunk.State.QUEUED
			_io_queue.append({"kind":"load","coord":c,"revision":revision,"derived":true,"path":baked_path,"key":str(baked[3]),"baked":baked})
			return
		var derive_key := _derive_key(c, key) if stage <= STAGE_DERIVED and _derive_cache else ""
		if derive_key != "" and FileAccess.file_exists(_keyed_path(c, true, derive_key)):
			chunk.state = WalkChunk.State.QUEUED
			_io_queue.append({"kind":"load","coord":c,"revision":revision,"derived":true,"path":_keyed_path(c, true, derive_key),"key":derive_key})
			return
		if stage <= STAGE_SAMPLED:
			if baked_match:
				chunk.state = WalkChunk.State.QUEUED
				_io_queue.append({"kind":"load","coord":c,"revision":revision,"derived":false,"path":baked_path,"key":key,"baked":baked})
				return
			if FileAccess.file_exists(_keyed_path(c, false, key)):
				chunk.state = WalkChunk.State.QUEUED
				_io_queue.append({"kind":"load","coord":c,"revision":revision,"derived":false,"path":_keyed_path(c, false, key),"key":key})
				return
			# Only after a miss on both local caches. A changed building,
			# terrain tile or mod still requires the ordinary full survey.
			var rows := _repair_rows(c, baked)
			if rows.y > 0:
				chunk.state = WalkChunk.State.QUEUED
				_io_queue.append({"kind":"load","coord":c,"revision":revision,"derived":false,
					"path":_baked_path,"key":str(baked[0]),"baked":baked,"trunk_rows":rows,"trunk_key":key})
				return
	chunk.allocate()
	chunk.state = WalkChunk.State.SAMPLING
	_queue.append(c)

## Only a difference confined to a known trunk interval can reuse part of a bake.
func _repair_rows(c: Vector2i, baked: Array) -> Vector2i:
	if baked.is_empty() or zone_id != "horseville" or not _bounded_sampling or _draw_usable or _door_tainted.has(c):
		return Vector2i.ZERO
	var terrain := WorldTerrain.instance if is_instance_valid(WorldTerrain.instance) else null
	var repair: Array = _keys.trunk_rows(c, bounds, terrain)
	if repair.is_empty() or _merged_key(repair[0]) != str(baked[0]): return Vector2i.ZERO
	return repair[1]

## Key of chunk c, empty while the registry still has bodies to read.
func _chunk_key(c: Vector2i) -> String:
	var key: String = _keys.chunk_key(c, bounds, WorldTerrain.instance if is_instance_valid(WorldTerrain.instance) else null)
	return _merged_key(key)

func _merged_key(key: String) -> String:
	if key.is_empty(): return ""
	var version := "overhaul_ground_merge_2|" if _stable_land else "overhaul_ground_merge_1|"
	return (version + key).sha256_text()

## Sampling of `coord` just finished. Takes its key again: unchanged (or never taken) -> saved
## under it; changed while sampling -> sampled once more from the first column (false).
func _finish_keyed_sample(coord: Vector2i, chunk: WalkChunk, taken: Variant = null) -> bool:
	var key := str(taken) if taken != null else _chunk_key(coord)
	var before: Variant = _chunk_keys.get(coord)
	# Registry behind (a body came or went this moment): publish, cache nothing; the chunk is
	# re-keyed when the registry catches up if the body touched it.
	if key == "": before = null
	if before != null and str(before) != key and not _key_retried.has(coord):
		if _reload_for_key(coord, key): return false
		_key_retried[coord] = true
		_chunk_keys[coord] = key
		_column = 0
		return false
	_key_retried.erase(coord)
	# A second change while resampling: publish, never cache.
	_chunk_keys[coord] = key if before == null or str(before) == key else ""
	if str(_chunk_keys[coord]) != "" and _blockers.is_empty() and not _dynamic_blocks(coord) and not _door_tainted.has(coord):
		var copy := chunk.cache_copy()
		copy.set_meta("cache_key", key)
		_io_queue.append({"kind":"save","chunk":copy,"coord":coord,"path":_keyed_path(coord, false, key)})
	return true

## Takes a resident chunk's key again. A chunk waiting on its file only records the new key (the
## file is then refused); a published or painting chunk with a changed key loads the cache file of
## its new key when there is one, else is resampled, and routes replan as after any other ground
## change. A chunk being sampled loads that file at once when there is one, else is checked when
## its sampling ends.
func _check_key(coord: Vector2i) -> void:
	var fresh := _chunk_key(coord)
	if fresh == "" or fresh == str(_chunk_keys[coord]): return
	var chunk: WalkChunk = grid.chunks[coord]
	match chunk.state:
		WalkChunk.State.QUEUED:
			_chunk_keys[coord] = fresh
		WalkChunk.State.SAMPLING:
			# Only the first queue entry can have sampled columns. If no
			# columns exist for this chunk yet, start with this new key.
			# Otherwise the normal end check would discard a full clean pass.
			# Preserve the check for partial, in-flight and retried samples.
			if not _reload_for_key(coord, fresh) and not _draw_usable and _draw_task < 0 and not _key_retried.has(coord):
				if not _queue.is_empty() and (_queue[0] != coord or _column == 0):
					_chunk_keys[coord] = fresh
		WalkChunk.State.READY, WalkChunk.State.DERIVING:
			var published := chunk.state == WalkChunk.State.READY
			if not _reload_for_key(coord, fresh):
				_reset_chunk(coord)
				_counts["late_resampled"] = int(_counts.get("late_resampled", 0)) + 1
			if published:
				_ground_changed(_chunk_rect(coord))
				grid.touch(coord)
				_room_cache.clear()
				rebuild_started.emit()

## The key of resident chunk `coord` changed to `fresh` (a static body came, went or moved) and a
## cache file under `fresh` is on disk: the chunk is loaded from it instead of being sampled again
## (true). Ultracode 2026-11-25: in the town overhaul the houses furnish for seconds after the first
## chunks around the player are keyed (652 furniture bodies after the first key, 22 chunks), so every
## launch sampled those chunks twice although the file of their final key was already on disk.
func _reload_for_key(coord: Vector2i, fresh: String) -> bool:
	_survey_only.erase(coord)
	if fresh == "" or not _blockers.is_empty() or _dynamic_blocks(coord): return false
	var baked: Array = _baked.get(coord, [])
	var matches := not baked.is_empty() and str(baked[0]) == fresh
	if not matches and _room_samples.has(coord): matches = _room_samples[coord].has(fresh)
	if not matches and not FileAccess.file_exists(_keyed_path(coord, false, fresh)) \
			and not (_derive_cache and FileAccess.file_exists(_keyed_path(coord, true, _derive_key(coord, fresh)))) \
			and _repair_rows(coord, baked).y == 0:
		return false
	_door_tainted.erase(coord)
	if not _queue.is_empty() and _queue[0] == coord: _column = 0
	_queue.erase(coord)
	if not _paint_queue.is_empty() and _paint_queue[0] == coord: _paint_column = 0
	_paint_queue.erase(coord)
	_key_queue.erase(coord); _key_retried.erase(coord)
	var chunk := WalkChunk.new(); chunk.coord = coord
	chunk.state = WalkChunk.State.QUEUED
	chunk.last_used_frame = grid.chunks[coord].last_used_frame
	grid.chunks[coord] = chunk
	_chunk_keys[coord] = fresh
	_counts["key_reloaded"] = int(_counts.get("key_reloaded", 0)) + 1
	_admit_keyed(coord, chunk, STAGE_DERIVED)
	return true

## Opening a Cantertown room replaces an existing guard shape. Index it
## with the same deadlines and stale-result checks as an added collider.
func street_shell_changed(body: StaticBody3D) -> void:
	if zone_id == "cantertown" and chunk_keys and ready_for_paths:
		_keys.touch_body(body)


## SceneTree node_added: a static body, or a shape added under one, is (re)registered with the
## key registry. Every other node costs two type checks.
func _collider_added(node: Node) -> void:
	if node is CollisionObject3D:
		if _keys.relevant(node): _keys.queue_body(node)
	elif node is CollisionShape3D or node is CollisionPolygon3D:
		var body := node.get_parent() as CollisionObject3D
		if body != null: _keys.touch_body(body)

## SceneTree node_removed: the body leaves the registry; a removed shape re-reads its body.
func _collider_removed(node: Node) -> void:
	if node is CollisionObject3D:
		_keys.remove_body(node)
		if node.has_meta(&"walk_grid_parked") and is_inside_tree(): _sync_land_probe(true, node)
	elif node is CollisionShape3D or node is CollisionPolygon3D:
		var body := node.get_parent() as CollisionObject3D
		if body != null: _keys.touch_body(body)

## Ground changed after the zone signature (notify_geometry_changed) kept a chunk out of the old
## folder cache for the session. A chunk key sees those changes itself (terrain texels, every
## static shape, taken again after the change), so keyed chunks are cached and loaded as usual.
## Rollback: KEYED_DYNAMIC = false (such chunks sample every session, as before).
const KEYED_DYNAMIC := true
func _dynamic_blocks(c: Vector2i) -> bool:
	return _dynamic_chunks.has(c) and not (chunk_keys and KEYED_DYNAMIC)

func _note_ready(c: Vector2i, source: String) -> void:
	_survey_only.erase(c)
	var at: Variant = _admitted_at.get(c)
	if at == null: return
	_admitted_at.erase(c)
	if _ready_log.size() < READY_LOG: _ready_log.append([c, source, Time.get_ticks_msec() - int(at), int(at)])

## Admission-to-ready times so far: {source: [count, median ms, max ms]} and the raw log.
func ready_report() -> Dictionary:
	var by := {}
	for row: Array in _ready_log:
		if not by.has(row[1]): by[row[1]] = []
		(by[row[1]] as Array).append(int(row[2]))
	var out := {}
	for source: String in by:
		var times: Array = by[source]
		times.sort()
		out[source] = [times.size(), times[times.size() / 2], times[-1]]
	return out

## One file per coordinate; the key inside the file decides whether it is still valid.
## One file per coordinate and key: ground that flips between two states (an interior streamed
## in and out) keeps both copies instead of resampling at every flip.
func _keyed_path(c: Vector2i, derived: bool, key: String) -> String:
	return _cache_dir.path_join(("derived/%d_%d_%s.res" if derived else "%d_%d_%s.res") % [c.x, c.y, key.substr(0, 16)])

## Key of a derived copy: the chunk's samples plus everything painting reads (_derived_path).
func _derive_key(c: Vector2i, key: String) -> String:
	return (_derive_stamp(c) + "|" + key).sha256_text()

## Logs when sampling starts and when it goes quiet, so a run's log tells whether the walk grid
## was sampling (and costing up to its budget each physics step) during a measurement.
func _report_sampling() -> void:
	var sampling := not _queue.is_empty()
	if sampling == _was_sampling: return
	_was_sampling = sampling
	var now := Time.get_ticks_msec()
	if sampling:
		_sampling_since = now
		print("[walk-grid] %s sampling: %d chunks queued (sampled %d, loaded %d so far)" % [zone_id, _queue.size(), _counts.sampled, _counts.loaded])
	else:
		print("[walk-grid] %s quiet after %.1f s: sampled %d, loaded %d (derived %d, baked %d), keyed %d, key time %.1f ms, evicted %d, key reloads %d, cap %d" % [
			zone_id, (now - _sampling_since) / 1000.0, _counts.sampled, _counts.loaded, _counts.derived_loaded, _counts.baked,
			_counts.keyed, float(_keys.stats.usec) / 1000.0 if _keys != null else 0.0,
			int(_counts.get("evicted", 0)), int(_counts.get("key_reloaded", 0)), max_chunks])

func ensure_near(pos: Vector3, radius := 18.0) -> Array[Vector2i]:
	return _near_chunks(pos, radius, false)

func _near_chunks(pos: Vector3, radius: float, preview: bool) -> Array[Vector2i]:
	var a := WalkGrid.chunk_of(WalkGrid.column(pos-Vector3(radius,0,radius)))
	var b := WalkGrid.chunk_of(WalkGrid.column(pos+Vector3(radius,0,radius)))
	var result: Array[Vector2i] = []
	var center := Vector2(pos.x, pos.z)
	for z in range(a.y,b.y+1):
		for x in range(a.x,b.x+1):
			var c := Vector2i(x,z)
			var spare := preview and not _waiting_chunks.has(c) and (not grid.chunks.has(c) or _survey_only.has(c))
			if spare:
				# Do not open the diagonal corners of a square when even the
				# nearest point is outside the optional wander radius. Never
				# trim placement calls, start tiles, pins or the search area.
				var rect := _chunk_rect(c)
				if center.distance_squared_to(center.clamp(rect.position, rect.end)) > radius * radius: continue
			ensure_chunk(c)
			if spare and grid.chunks.has(c): _survey_only[c] = grid.chunks[c].get_instance_id()
			result.append(c)
	return result

func request_path(from: Vector3, to: Vector3, profile: Resource, callback: Callable, any_floor := false, relaxed := false, extra: Dictionary = {}) -> int:
	_next_request += 1
	if not include_supported_ground(from) or not include_supported_ground(to):
		callback.call_deferred({"path":PackedVector3Array(),"reason":"Destination is outside collision terrain"},_next_request,revision)
		return _next_request
	var coords: Array[Vector2i] = []
	var seen := {}
	var steps := maxi(1,ceili(from.distance_to(to)/8.0))
	var margin: float = profile.radius + 1.0 # nearest-cell search plus body clearance
	var extent := Vector3(margin, 0, margin)
	for i in steps+1:
		var sample:=from.lerp(to,float(i)/steps)
		var a:=WalkGrid.chunk_of(WalkGrid.column(sample-extent))
		var b:=WalkGrid.chunk_of(WalkGrid.column(sample+extent))
		for z in range(a.y,b.y+1):
			for x in range(a.x,b.x+1):
				var q := Vector2i(x,z)
				if seen.has(q): continue
				seen[q] = true
				coords.append(q)
				if coords.size() > ROUTE_CHUNKS:
					callback.call_deferred({"path":PackedVector3Array(),"reason":"Route exceeds resident chunk budget"},_next_request,revision)
					return _next_request
	if relaxed and _remote_pair(callback) and not _all_resident(coords):
		# A stale answer clears only the current probe. No failed route is stored.
		callback.call_deferred({"stale":true,"path":PackedVector3Array()}, _next_request, revision)
		return _next_request
	# Sim core: the oldest waiting route admits its chunks in budgeted slices (_admit_waiting_route);
	# admitting a whole route here was one main-thread burst per request. Off: as before.
	if not SIM_CORE.enabled:
		for c in coords: ensure_chunk(c)
	else:
		var frame := Engine.get_physics_frames()
		for c in coords:
			var chunk: WalkChunk = grid.chunks.get(c)
			if chunk != null: chunk.last_used_frame = frame
	# Requested travel precedes speculative wander selection in a busy town, and travel
	# the player waits on (follow, commands, a mare walking up to greet) precedes
	# autonomous trips and route certification (relaxed).
	var requester := callback.get_object()
	var priority := not relaxed
	if not priority and is_instance_valid(requester):
		var approaching: Variant = requester.get("_approaching_player")
		var owner: String = str(requester.get("command_owner"))
		var activity: String = str(requester.get_meta("player_waiting_route", ""))
		priority = (approaching is bool and approaching) or owner == "social:player_greeting" or (not activity.is_empty() and activity == owner)
	_enqueue_path({"id":_next_request,"kind":"path","from":from,"to":to,"profile":WalkGrid.profile(profile),"chunks":coords,"callback":callback,"revision":revision,"any_floor":any_floor,"relaxed":relaxed,"priority":priority,"extra":extra})
	return _next_request

## Whether this grid may answer for a pony who stands here. Only a grid above the land refuses
## (world/navigation/cloud_grid.gd).
func serves(_at:Vector3)->bool:
	return true

## Zone geometry bounds are a streaming/cache footprint, not an invisible fence.
## Extend only around a supported requested point; cell physics still certifies every step.
func include_supported_ground(at:Vector3)->bool:
	if not at.is_finite():return false
	if at.x>=bounds.position.x and at.z>=bounds.position.z and at.x<=bounds.end.x and at.z<=bounds.end.z:return true
	var query:=PhysicsRayQueryParameters3D.create(at+Vector3.UP*2.,at-Vector3.UP*5.,1)
	var hit:=get_world_3d().direct_space_state.intersect_ray(query)
	var ground:float=hit.position.y if not hit.is_empty() else (WorldTerrain.instance.height_at(at) if is_instance_valid(WorldTerrain.instance) else NAN)
	if not is_finite(ground):return false
	bounds=bounds.merge(AABB(Vector3(at.x-24.,ground-8.,at.z-24.),Vector3(48.,40.,48.)))
	return true

func request_wander(from: Vector3, radius: float, profile: Resource, callback: Callable, spot := "", home: Vector3 = Vector3.INF, leash := INF, context: Dictionary = {}) -> int:
	_next_request += 1
	var interest: Vector3 = context.get("interest", Vector3.INF)
	var intent: String = str(context.get("intent", "Exploring somewhere new")) if interest.is_finite() else "Exploring somewhere new"
	var hot: Dictionary = layers.hot_spot(spot)
	if hot.is_empty() and not interest.is_finite():
		var local := _content.to_local(from)
		var nearby := layers.nearest_hot_spots(Vector2(local.x,local.z))
		if not nearby.is_empty() and randf() < .8: hot = nearby.slice(0, mini(4, nearby.size())).pick_random()
	if not hot.is_empty() and not interest.is_finite():
		interest = _content.to_global(Vector3(hot.pos.x,0,hot.pos.y)); interest.y = from.y
		intent = "Visiting " + str(hot.get("id", "a nearby place")).replace("_", " ")
	# Pick a reachable next stretch from resident ground. A 55 m outing used to wait
	# for 64 complete chunks before taking a single step, repeatedly timing out in
	# town. Only require the local neighbourhood; the worker may use farther cells
	# already resident, and later outings extend the journey as she moves.
	# Only the newly requested neighbours are previews. The walker's
	# own start chunk is pinned below and always gets its ordinary budget.
	if _preview_wander_ground():
		_near_chunks(from, minf(radius, 8.0) + profile.radius, true)
	else:
		ensure_near(from, minf(radius, 8.0) + profile.radius)
	# A stroll needs some reachable ground, not every surrounding tile. Requiring
	# all four/nine tiles parked newly loaded residents behind cold sampling even
	# with a clear local route. The worker only traverses published safe cells;
	# missing neighbours remain impassable and continue loading at the normal budget.
	var start_chunk := WalkGrid.chunk_of(WalkGrid.column(from))
	var job := {"id":_next_request,"kind":"wander","from":from,"radius":radius,"interest":interest,"intent":intent,"context":context.duplicate(true),"home":home,"leash":leash,"profile":WalkGrid.profile(profile),"chunks":[start_chunk],"callback":callback,"revision":revision}
	_jobs.append(job)
	_pin_waiting_chunks(job)
	return _next_request

func closest(pos: Vector3, profile: Resource, radius := 1.0) -> Vector3:
	_sync_cells(grid.snapshot())
	var settings := WalkGrid.profile(profile)
	var sig := settings.hash()
	if radius < .5: return _closest_column(pos, settings, sig, radius)
	if radius < 3.0:
		var near := _nearest_cached(pos, settings, _rooms_for(settings, sig), radius)
		return _cell_point(near) if near.y >= 0 else Vector3.INF
	# A landmark asks 3, 8 and 14 m round itself, each time anew while it finds nothing. The same question on the
	# same published ground has the same answer (_sync_cells forgets it with the next chunk).
	var asked := [pos, radius, settings]
	var known: Variant = _wide_known.get(asked)
	if known == null:
		var key := _nearest_cached(pos, settings, _rooms_for(settings, sig), radius)
		known = _cell_point(key) if key.y >= 0 else Vector3.INF
		if _wide_known.size() >= 512: _wide_known.clear()
		_wide_known[asked] = known
	return known

## Main-thread queries (steering, closest, trails) run many times per tick over the same
## few cells. Each cell is decoded once per published snapshot instead of once per query,
## and plain has_room results are kept per snapshot and profile. Both reset with it.
const CELL_CACHE_LIMIT := 32768
var _cells_for: Dictionary = {}
var _cells := {}
var _rooms := {}
var _wide_known := {}      # [point, radius, body] -> closest() of 3 m and more

func _sync_cells(data: Dictionary) -> void:
	if is_same(data, _cells_for) and _cells.size() < CELL_CACHE_LIMIT: return
	_cells_for = data; _cells = {}; _rooms = {}; _wide_known = {}

## WalkGrid.sample(snapshot, key) for the snapshot given to _sync_cells. Read only.
func _cell(key: Vector3i) -> Dictionary:
	var s: Variant = _cells.get(key)
	if s == null:
		s = WalkGrid.sample(_cells_for, key)
		_cells[key] = s
	return s

## WalkGrid.sample(grid.snapshot(), key) from the same per-snapshot cache. Read only.
func cached_sample(key: Vector3i) -> Dictionary:
	_sync_cells(grid.snapshot())
	return _cell(key)

func _cell_point(key: Vector3i) -> Vector3:
	return Vector3((key.x+.5)*WalkGrid.CELL,_cell(key).get("height",NAN),(key.z+.5)*WalkGrid.CELL)

## closest() for radius < .5: this column's span with body room within `radius` of pos.
## _room_cache keeps its old lifetime (cleared on publish, not on eviction).
func _closest_column(pos: Vector3, settings: Dictionary, sig: int, radius: float) -> Vector3:
	var c := WalkGrid.column(pos)
	for span in WalkGrid.SPANS:
		var k := Vector3i(c.x,span,c.y)
		var point := _cell_point(k)
		if not point.is_finite() or absf(point.y-pos.y) > radius: continue
		var known: Variant = _room_cache.get(sig)
		if known == null: known = {}; _room_cache[sig] = known
		var room: Variant = known.get(k)
		if room == null:
			room = _pure_room(k, settings, _rooms_for(settings, sig))
			known[k] = room
		if room: return point
	return Vector3.INF

## This snapshot's has_room memo for a profile; a throwaway one if another profile
## shares its hash, so a collision can only cost time.
func _rooms_for(settings: Dictionary, sig: int) -> Dictionary:
	var entry: Variant = _rooms.get(sig)
	if entry == null:
		entry = [settings, {}]; _rooms[sig] = entry
	elif entry[0] != settings: return {}
	return entry[1]

## WalkGrid.has_room(snapshot, key, settings), memoised in `rooms` (from _rooms_for).
func _pure_room(key: Vector3i, settings: Dictionary, rooms: Dictionary) -> bool:
	var known: Variant = rooms.get(key)
	if known == null:
		known = _has_room_cached(key, settings)
		rooms[key] = known
	return known

## WalkGrid.has_room() reading cached samples.
func _has_room_cached(key: Vector3i, p: Dictionary) -> bool:
	var center := _cell(key)
	if not WalkGrid.allowed(center,p): return false
	var r := ceili(p.radius/WalkGrid.CELL)
	for z in range(-r,r+1):
		for x in range(-r,r+1):
			if x*x+z*z == 0 or Vector2(x,z).length()*WalkGrid.CELL > p.radius: continue
			var found := false
			for span in WalkGrid.SPANS:
				if WalkGrid.connected(center,_cell(Vector3i(key.x+x,span,key.z+z)),Vector2(x,z).length()*WalkGrid.CELL,p): found = true; break
			if not found: return false
	return true

## WalkGrid.nearest() reading cached samples and room results.
func _nearest_cached(pos: Vector3, p: Dictionary, rooms: Dictionary, radius: float) -> Vector3i:
	if NEAREST_BY_DISTANCE: return _nearest_by_distance(pos, p, rooms, radius)
	var c := WalkGrid.column(pos)
	var best := Vector3i(0,-1,0)
	var best_d := radius*radius
	var r := ceili(radius/WalkGrid.CELL)
	for z in range(-r,r+1):
		for x in range(-r,r+1):
			for span in WalkGrid.SPANS:
				var key := Vector3i(c.x+x,span,c.y+z)
				if not WalkGrid.allowed(_cell(key),p): continue
				var d := _cell_point(key).distance_squared_to(pos)
				if d <= best_d and _pure_room(key,p,rooms): best_d = d; best = key
	return best

## 0.1.0 perf: _nearest_cached() tested body room (25+ cells each) for every allowed cell that beat
## the running best in scan order. This collects the allowed cells first and tests them nearest
## first, stopping at the first with room: the same answer (smallest distance, a tie going to the
## later cell in scan order, as `d <= best_d` did) with one or two room tests instead of ~15.
## Rollback: NEAREST_BY_DISTANCE = false.
const NEAREST_BY_DISTANCE := true
var _near_keys: Array[Vector3i] = []
var _near_dist := PackedFloat64Array()
const NEAR_FIRST := 6

## Perf 2026-12-24: the same cells in the same order, read from the published arrays: WalkGrid.allowed() and the
## height written out, no record made for each cell (25,000 of them when a landmark asks 14 m round), and a chunk
## that is not measured yet is passed as a whole.
func _nearest_by_distance(pos: Vector3, p: Dictionary, rooms: Dictionary, radius: float) -> Vector3i:
	var c := WalkGrid.column(pos)
	var limit := radius*radius
	var r := ceili(radius/WalkGrid.CELL)
	_near_keys.clear(); _near_dist.clear()
	const SIDE := WalkGrid.CHUNK_CELLS
	var steepest: float = p.slope
	var clearance: float = p.clearance
	var wade: float = p.wade + .001
	var swim: bool = p.swim
	var end := c.x+r+1
	for z in range(c.y-r,c.y+r+1):
		var deep := (z+.5)*WalkGrid.CELL
		var row := posmod(z,SIDE)*SIDE
		var x := c.x-r
		while x < end:
			var chunk := Vector2i(floori(float(x)/SIDE),floori(float(z)/SIDE))
			var stop := mini(end,(chunk.x+1)*SIDE)
			var view: Variant = _cells_for.get(chunk)
			if view == null: x = stop; continue
			var flags: PackedByteArray = view.flags
			var floors: PackedFloat32Array = view.floor_y
			var slopes: PackedByteArray = view.slope_deg
			var depths: PackedFloat32Array = view.water_depth
			var headroom: PackedFloat32Array = view.headroom
			while x < stop:
				var slot := (row+x-chunk.x*SIDE)*WalkGrid.SPANS
				for span in WalkGrid.SPANS:
					var i := slot+span
					var flag := flags[i]
					if not (flag & WalkGrid.SOLID) or flag & (WalkGrid.NO_CLEARANCE|WalkGrid.PAINT_BLOCK) or slopes[i] > steepest: continue
					if not (headroom[i]+.001 >= clearance) or not (swim or depths[i] <= wade): continue
					var d := Vector3((x+.5)*WalkGrid.CELL,floors[i],deep).distance_squared_to(pos)
					if d <= limit: _near_keys.append(Vector3i(x,span,z)); _near_dist.append(d)
				x += 1
	var count := _near_dist.size()
	for asked in NEAR_FIRST:
		var best := -1
		var best_d := limit
		for i in count:
			if _near_dist[i] <= best_d: best_d = _near_dist[i]; best = i
		if best < 0: return Vector3i(0,-1,0)
		if _pure_room(_near_keys[best],p,rooms): return _near_keys[best]
		_near_dist[best] = INF
	# The nearest ones have no room (a landmark deep in its walls): the rest in rings of 6 cm, so that the next
	# nearest one is looked for among some hundred cells, not among all 25,000 again. The order stays the same.
	var rings: Array[Array] = []
	rings.resize(int(radius*16.0)+2)
	for i in count:
		if _near_dist[i] <= limit: rings[int(sqrt(_near_dist[i])*16.0)].append(i)
	for ring: Array in rings:
		while true:
			var best := -1
			var best_d := limit
			for i: int in ring:
				if _near_dist[i] <= best_d: best_d = _near_dist[i]; best = i
			if best < 0: break
			if _pure_room(_near_keys[best],p,rooms): return _near_keys[best]
			_near_dist[best] = INF
	return Vector3i(0,-1,0)

## True when nothing *known* along the segment is bad: every sample is walkable or lies
## in a chunk that is not sampled yet. Following a player over ground they just walked
## may proceed on the controller's physical probes while the grid catches up; a sampled
## cell that refuses stays a refusal.
func segment_unknown_or_clear(from: Vector3, to: Vector3, profile: Resource, respect_trails := false) -> bool:
	var length := Vector2(to.x-from.x, to.z-from.z).length()
	if length > 2.5: return false
	if steering_segment_clear(from, to, profile, respect_trails): return true
	var count := maxi(1, ceili(length / (WalkGrid.CELL * .5)))
	var any_unknown := false
	var previous := Vector3.INF
	for i in count + 1:
		var p := from.lerp(to, float(i) / count)
		var floor := closest(p, profile, .4)
		if floor.is_finite():
			if previous.is_finite() and not steering_segment_clear(previous, p, profile, respect_trails): return false
			previous = p
			continue
		var chunk := WalkGrid.chunk_of(WalkGrid.column(p))
		if not grid.chunks.has(chunk) or grid.chunks[chunk].state != WalkChunk.State.READY:
			ensure_chunk(chunk); any_unknown = true; previous = Vector3.INF; continue
		return false
	# A known disconnected step or grass shortcut is not an unknown-ground exception.
	return any_unknown


func is_walkable(pos: Vector3, profile: Resource) -> bool:
	var floor := closest(pos,profile,.4)
	return floor.is_finite() and Vector2(pos.x-floor.x,pos.z-floor.z).length() <= .2


func trail_weight_at(pos: Vector3) -> float:
	_sync_cells(grid.snapshot())
	var column := WalkGrid.column(pos)
	for span in WalkGrid.SPANS:
		var sample := _cell(Vector3i(column.x, span, column.y))
		if not sample.is_empty() and absf(float(sample.height)-pos.y) < .4:
			return float(sample.get("trail", 0.0))
	return 0.0


## A placed pony may already overlap the grid's clearance margin. Permit only a
## short departure to full-clearance ground; every centre cell must still have
## legal floor, slope, headroom and water. The caller also sweeps the physical body.
func escape_point(from: Vector3, locomotion: Resource, reach:=0.0) -> Vector3:
	if is_walkable(from, locomotion): return Vector3.INF
	# Long, narrow starts need a little more distance to find full body
	# clearance. Preserve the near search first and the same floor test.
	var goal := closest(from, locomotion, locomotion.radius + WalkGrid.CELL * 2.0)
	if not goal.is_finite() and reach>0.:goal=closest(from,locomotion,minf(reach,2.))
	if not goal.is_finite(): return Vector3.INF
	var planner := WalkPlanner.new()
	planner.data = grid.snapshot()
	planner.profile = WalkGrid.profile(locomotion)
	planner.profile.radius = 0.0
	var corridor := planner.corridor_segment(from, goal)
	return goal if not corridor.is_empty() and absf(corridor[0].y-from.y) < .4 else Vector3.INF


## Short, bounded steering checks reuse the per-column clearance cache. Unlike endpoint
## snapping this rejects a shortcut through a tree, cliff or disconnected bridge span.
func steering_segment_clear(from: Vector3, to: Vector3, locomotion: Resource, respect_trails := false) -> bool:
	var length := Vector2(to.x-from.x, to.z-from.z).length()
	if length > 2.5: return false
	var count := maxi(1, ceili(length / (WalkGrid.CELL * .5)))
	var settings := WalkGrid.profile(locomotion)
	var sig := settings.hash()
	_sync_cells(grid.snapshot())
	var minimum_trail := 0.0
	if respect_trails:
		minimum_trail = 1.0
		for endpoint in [from, to]:
			var column := WalkGrid.column(endpoint)
			var value := 0.0
			for span in WalkGrid.SPANS:
				var sample := _cell(Vector3i(column.x,span,column.y))
				if not sample.is_empty() and absf(sample.height-endpoint.y)<.4: value=maxf(value,float(sample.get("trail",0)))
			minimum_trail = minf(minimum_trail,value)
		minimum_trail -= .25
	var previous := {}
	var previous_key := Vector2i(2147483647, 2147483647)
	for i in count + 1:
		var p := from.lerp(to, float(i) / count)
		var floor := _closest_column(p, settings, sig, .4)
		if not floor.is_finite(): return false
		var cell := WalkGrid.column(floor)
		var current := {}
		for span in WalkGrid.SPANS:
			var sample := _cell(Vector3i(cell.x, span, cell.y))
			if not sample.is_empty() and absf(sample.height-floor.y) < .01:
				current = sample; break
		if current.is_empty() or float(current.get("trail", 0.0)) < minimum_trail: return false
		if not previous.is_empty() and cell != previous_key:
			if not WalkGrid.connected(previous, current, Vector2(cell-previous_key).length()*WalkGrid.CELL, settings): return false
			if cell.x != previous_key.x and cell.y != previous_key.y:
				for side in [Vector2i(cell.x, previous_key.y), Vector2i(previous_key.x, cell.y)]:
					var clear := false
					for span in WalkGrid.SPANS:
						var middle := _cell(Vector3i(side.x,span,side.y))
						if WalkGrid.connected(previous,middle,WalkGrid.CELL,settings) and WalkGrid.connected(middle,current,WalkGrid.CELL,settings): clear = true; break
					if not clear: return false
		previous = current; previous_key = cell
	return true

func nearby_places(at: Vector3, maximum := 30.0) -> Array:
	var result: Array = []
	if layers == null or not is_instance_valid(_content): return result
	for spot: Dictionary in layers.hot_spots:
		var position := _content.to_global(Vector3(spot.pos.x, 0, spot.pos.y))
		var distance := Vector2(position.x - at.x, position.z - at.z).length()
		if distance <= maximum:
			result.append({"id": spot.id, "name": str(spot.get("name", str(spot.id).replace("_", " "))), "kind": spot.kind, "distance": distance})
	result.sort_custom(func(a, b): return a.distance < b.distance)
	return result.slice(0, 3)


func hot_spot_world(id: String, near_y: float) -> Vector3:
	var spot := layers.hot_spot(id)
	if spot.is_empty(): return Vector3.INF
	var world := _content.to_global(Vector3(spot.pos.x,0,spot.pos.y))
	world.y = near_y
	return world

func spawn_world(id: String, index: int) -> Vector3:
	var chosen := Vector2.INF
	for spawn in layers.spawns:
		if spawn.id == id: chosen = spawn.pos; break
	if not chosen.is_finite() and index < layers.spawns.size(): chosen = layers.spawns[index].pos
	if not chosen.is_finite() and not layers.hot_spots.is_empty():
		var hot: Dictionary = layers.hot_spots[index%layers.hot_spots.size()]
		var angle := index*2.399963
		chosen = hot.pos+Vector2(cos(angle),sin(angle))*minf(hot.radius*.6,2.6)
	return _content.to_global(Vector3(chosen.x,0,chosen.y)) if chosen.is_finite() else Vector3.INF

## True while path request `request_id` is still queued only because chunks of its corridor are
## not READY yet (not admitted, being keyed, loading, sampled or painted). False when it is running,
## finished, cancelled, unknown, or waits only for a free search slot (2026-11-21, for the
## navigator's "Waiting for the ground to be sampled" reason).
func route_waits_on_sampling(request_id: int) -> bool:
	for job: Dictionary in _jobs:
		if int(job.id) != request_id: continue
		return job.kind == "path" and not _route_chunks_ready(job)
	return false

func cancel_request(id: int) -> void:
	if id < 0: return
	for i in range(_jobs.size()-1,-1,-1):
		if _jobs[i].id == id: _take_waiting_job(i)
	if not _running.is_empty(): _cancel_parallel(id)
	if not _active.is_empty() and _active.id == id:
		# With parallel searches running, _active can only be the GDScript fallback worker.
		if _native_busy and _running.is_empty():
			# The native intent is cancelled atomically and will never deliver a result.
			_cancel_native()
			_active = {}
			search_counts.busy_ms += (Time.get_ticks_usec()-_search_started)/1000.0
			search_counts.cancelled += 1
			return
		_cancelled[id] = true
		_active.cancel_signal.post()

func set_blocker(id: StringName, box: AABB) -> void:
	var prior: AABB = _blockers.get(id,box)
	_blockers[id] = box
	_invalidate(prior.merge(box))


## Physics geometry changed after the zone signature was made (world-editor vegetation).
## Transient collider states must never enter the original zone's disk cache.
func notify_geometry_changed(box: AABB) -> void:
	if not bounds.intersects(box): return
	box = bounds.intersection(box)
	var a := WalkGrid.chunk_of(WalkGrid.column(box.position - Vector3.ONE))
	var b := WalkGrid.chunk_of(WalkGrid.column(box.end + Vector3.ONE))
	var affected := false
	for z in range(a.y, b.y + 1):
		for x in range(a.x, b.x + 1):
			var coord := Vector2i(x, z)
			_dynamic_chunks[coord] = true
			_session_keys.erase(coord)
			if chunk_keys and _chunk_keys.has(coord): _rekey[coord] = true
			if affected: continue
			affected = grid.chunks.has(coord) or _waiting_chunks.has(coord) or coord in _active.get("chunks", [])
			for entry: Dictionary in _running:
				if coord in entry.job.chunks: affected = true
	_io_queue = _io_queue.filter(func(job): return job.kind != "save" or not _dynamic_blocks(job.coord))
	# The bodies there may have moved in place: read them again (their keys follow).
	if chunk_keys: _keys.notify(box, true)
	# Streaming distant trees must still forbid stale disk data, but cannot change a
	# route whose cached/requested coverage never included them. Keep pending chunks
	# and queued/active coverage here as well as READY chunks: those may hold old work.
	if affected: _invalidate(box)

## A house door came to rest shut. Only chunks sampled while a leaf was open can hold an
## open doorway; they alone are resampled, and navigators replan only if one was in use.
func door_settled_shut(box: AABB) -> void:
	if _door_tainted.is_empty(): return
	var area := Rect2(box.position.x-1.0, box.position.z-1.0, box.size.x+2.0, box.size.z+2.0)
	var published := false
	var changed := Rect2()
	for c: Vector2i in _door_tainted.keys():
		if not _chunk_rect(c).intersects(area): continue
		_door_tainted.erase(c)
		if not grid.chunks.has(c): continue
		if grid.chunks[c].state == WalkChunk.State.READY:
			changed = changed.merge(_chunk_rect(c)) if published else _chunk_rect(c)
			published = true
			grid.touch(c)
		_reset_chunk(c)
	if published:
		_ground_changed(changed)
		_room_cache.clear()
		rebuild_started.emit()

func _door_open_over(c: Vector2i) -> bool:
	var doors := get_tree().get_nodes_in_group("open_house_doors")
	if doors.is_empty(): return false
	var rect := _chunk_rect(c).grow(1.0)
	for door: Node in doors:
		var box: AABB = door.navigation_world_box()
		if rect.intersects(Rect2(box.position.x, box.position.z, box.size.x, box.size.z)): return true
	return false

func _chunk_rect(c: Vector2i) -> Rect2:
	var size := WalkGrid.CHUNK_CELLS*WalkGrid.CELL
	return Rect2(Vector2(c)*size, Vector2(size, size))

func remove_blocker(id: StringName) -> void:
	if not _blockers.has(id): return
	var box: AABB = _blockers[id]
	_blockers.erase(id)
	_invalidate(box)

func _invalidate(box: AABB) -> void:
	var a := WalkGrid.chunk_of(WalkGrid.column(box.position-Vector3.ONE))
	var b := WalkGrid.chunk_of(WalkGrid.column(box.end+Vector3.ONE))
	_ground_changed(_chunk_rect(a).merge(_chunk_rect(b)))
	grid._snapshot_frame = -1
	_room_cache.clear()
	rebuild_started.emit()
	for z in range(a.y,b.y+1):
		for x in range(a.x,b.x+1):
			var c := Vector2i(x,z)
			_session_keys.erase(c)
			if grid.chunks.has(c): _reset_chunk(c)

func _reset_chunk(c: Vector2i) -> void:
	_survey_only.erase(c)
	_door_tainted.erase(c)
	if not _queue.is_empty() and _queue[0] == c: _column = 0
	_queue.erase(c)
	if not _paint_queue.is_empty() and _paint_queue[0] == c: _paint_column = 0
	_paint_queue.erase(c)
	# Its ground changed: the samples get the key taken when this resampling ends.
	_key_queue.erase(c); _chunk_keys.erase(c); _key_retried.erase(c)
	var chunk := WalkChunk.new(); chunk.coord = c; chunk.allocate()
	chunk.state = WalkChunk.State.SAMPLING
	# (With no date it was the first to be thrown out of a full cache, although somepony stands on it.)
	chunk.last_used_frame = grid.chunks[c].last_used_frame
	grid.chunks[c] = chunk; _queue.append(c)

func reload_layers() -> void:
	layers = MapLayers.load_zone(zone_id)
	_derive_base = _derive_signature()
	for chunk in grid.chunks.values():
		if chunk.state == WalkChunk.State.READY:
			chunk.state = WalkChunk.State.DERIVING
			_paint_queue.append(chunk.coord)
	_paint_column = 0
	_ground_changed()
	grid._snapshot_frame = -1
	_room_cache.clear()
	navigation_ready.emit()

func _paint_signature() -> String:
	var stamp := []
	for dir in [MapLayers.working_dir(zone_id),MapLayers.published_dir(zone_id)]:
		for file in ["layers.json","paint_trail.png","paint_avoid.png","paint_block.png","paint_ford.png","paint_lake.png","paint_bridge.png"]:
			var path: String = dir.path_join(file)
			# Review 2026-12-07: modified times only. Hashing layers.json every 2 s per zone read the whole
			# file inside the physics step; a repaint always writes the file and so changes its time.
			stamp.append(FileAccess.get_modified_time(path))
	return str(stamp)

func _evict() -> bool:
	# Chunks of every queued route too, while anything else can go (2026-11-21: with only the
	# oldest waiter protected, 100 cross-town routes at the Quest's cap evicted and reloaded 3743
	# chunks in 600 steps). When everything left is routed, today's rule: the oldest waiter still
	# admits its chunks. Order: least recently used (ensure_chunk refreshes it on every route
	# admission). Rollback: PROTECT_ROUTES = false.
	var found: Variant = _oldest_chunk()
	if found == null: return false
	var oldest: Vector2i = found
	# READY-only eviction kept a full cache of unfinished samples and discarded
	# each freshly usable chunk. Evict the least recently needed work instead.
	var was_ready: bool = grid.chunks[oldest].state == WalkChunk.State.READY
	# A ready chunk waits in none of these.
	if not was_ready:
		_queue.erase(oldest)
		_paint_queue.erase(oldest)
		_io_queue = _io_queue.filter(func(job): return job.kind != "load" or job.coord != oldest)
	_door_tainted.erase(oldest)
	if _chunk_keys.has(oldest) and was_ready: _session_keys[oldest] = _chunk_keys[oldest]
	_admitted_at.erase(oldest)
	_key_queue.erase(oldest); _chunk_keys.erase(oldest); _key_retried.erase(oldest)
	grid.chunks.erase(oldest)
	_survey_only.erase(oldest)
	if was_ready: grid.touch(oldest)
	_counts["evicted"] = int(_counts.get("evicted", 0)) + 1
	return true

## Perf 2026-12-24: the resident chunks by last use, oldest first, made once and used until it is spent. A use only
## moves forward, so the first chunk whose use is still the noted one is the oldest of all; one used since is newer
## than every chunk noted here. Looking at all 2236 chunks for each one thrown out was the cost of a full cache.
var _lru_coords: Array = []
var _lru_order := PackedInt64Array()   # last_used_frame << 20 | place in _lru_coords
var _lru_at := 0

func _oldest_chunk() -> Variant:
	for fresh: bool in [false, true]:
		if fresh: _sort_by_use()
		var waiting: Variant = null
		for i in range(_lru_at, _lru_order.size()):
			var c: Vector2i = _lru_coords[_lru_order[i] & 0xFFFFF]
			var chunk: WalkChunk = grid.chunks.get(c)
			if chunk == null or chunk.last_used_frame != _lru_order[i] >> 20:
				if i == _lru_at: _lru_at += 1
				continue
			if _chunk_in_use(c): continue
			if not PROTECT_ROUTES or not _waiting_chunks.has(c): return c
			if waiting == null: waiting = c
		# Only chunks of waiting routes were left in a list made now.
		if fresh: return waiting
	return null

func _sort_by_use() -> void:
	_lru_coords = grid.chunks.keys()
	_lru_order.resize(_lru_coords.size())
	for i in _lru_coords.size():
		_lru_order[i] = (grid.chunks[_lru_coords[i]] as WalkChunk).last_used_frame << 20 | i
	_lru_order.sort()
	_lru_at = 0

## The oldest waiter's chunks, those of a running search or a spawn, and the column work in progress stay;
## queued speculative chunks can yield.
func _chunk_in_use(c: Vector2i) -> bool:
	if not _jobs.is_empty() and c in _jobs[0].chunks: return true
	if not _active.is_empty() and c in _active.chunks: return true
	for entry: Dictionary in _running:
		if c in entry.job.chunks: return true
	return c in urgent or (not _queue.is_empty() and _queue[0] == c) or (not _paint_queue.is_empty() and _paint_queue[0] == c)

func debug_mesh(center: Vector3, radius := 12.0, water := false) -> ImmediateMesh:
	var mesh := ImmediateMesh.new()
	var data := grid.snapshot()
	var c := WalkGrid.column(center)
	var r := ceili(radius/WalkGrid.CELL)
	var count := 0
	mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for z in range(c.y-r,c.y+r+1,2):
		for x in range(c.x-r,c.x+r+1,2):
			for span in WalkGrid.SPANS:
				var key := Vector3i(x,span,z)
				var s := WalkGrid.sample(data,key)
				if s.is_empty(): continue
				var p := WalkGrid.point(data,key)+Vector3.UP*.035
				var color := Color(.15,.8,.3) if not (s.flags & WalkGrid.PAINT_BLOCK) else Color.RED
				if s.slope > 20 or s.clearance < 1.2: color = Color(.8,.25,.15)
				elif s.paint < 1: color = Color(1,.8,.2)
				if water: color = Color(.1,.8,1).lerp(Color(.1,.05,.7),clampf(s.water/.5,0,1))
				mesh.surface_set_color(color)
				for offset in [Vector3(-.1,0,0),Vector3(.1,0,0),Vector3(0,0,-.1),Vector3(0,0,.1)]: mesh.surface_add_vertex(to_local(p+offset))
				count += 4
				if count >= 8000: break
			if count >= 8000: break
		if count >= 8000: break
	if count == 0:
		mesh.surface_add_vertex(Vector3.ZERO); mesh.surface_add_vertex(Vector3.ZERO)
	mesh.surface_end()
	return mesh

## Zone unload: stop taking work and report when the workers are done, so ZoneManager can
## free the zone without _exit_tree blocking the main thread on a route search or cache IO.
func release() -> bool:
	_survey_only.clear()
	ready_for_paths = false
	_join_draw_task()
	_release_native()
	if not _active.is_empty() and _active.has("cancel_signal"): _active.cancel_signal.post()
	_jobs.clear(); _waiting_chunks.clear(); _queue.clear(); _key_queue.clear(); _paint_queue.clear(); _io_queue.clear()
	if _worker >= 0 and WorkerThreadPool.is_task_completed(_worker):
		WorkerThreadPool.wait_for_task_completion(_worker); _worker = -1
	if _io_worker >= 0 and WorkerThreadPool.is_task_completed(_io_worker):
		WorkerThreadPool.wait_for_task_completion(_io_worker); _io_worker = -1
	var parallel_done := _drain_parallel(false)
	return _worker < 0 and _io_worker < 0 and parallel_done

func _exit_tree() -> void:
	ready_for_paths = false
	_join_draw_task()
	_release_native()
	if not _active.is_empty() and _active.has("cancel_signal"): _active.cancel_signal.post()
	if _worker >= 0: WorkerThreadPool.wait_for_task_completion(_worker)
	if _io_worker >= 0: WorkerThreadPool.wait_for_task_completion(_io_worker)
	if _prune_worker >= 0:
		_prune_cancel[0] = true
		WorkerThreadPool.wait_for_task_completion(_prune_worker); _prune_worker = -1
	_drain_parallel(true)

## Worker: delete this zone's other cache folders untouched since `before` (unix seconds).
static func _prune_stale(root: String, prefix: String, keep: String, before: float, cancel: Array) -> void:
	for folder in DirAccess.get_directories_at(root):
		if bool(cancel[0]): return
		# zone_<64-hex hash> exactly: "house_" must not match another zone such as "house_b_...".
		if not folder.begins_with(prefix) or folder == keep or folder.length() != prefix.length() + 64: continue
		if not folder.substr(prefix.length()).is_valid_hex_number(): continue
		var path := root.path_join(folder)
		if FileAccess.get_modified_time(path) > before: continue
		if not _remove_tree(path, cancel): return

static func _remove_tree(path: String, cancel: Array) -> bool:
	for sub in DirAccess.get_directories_at(path):
		if not _remove_tree(path.path_join(sub), cancel): return false
	for file in DirAccess.get_files_at(path):
		if bool(cancel[0]): return false
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)
	return true

## Perf overhaul 2026-11-21 (lane walk_grid): one IO task carries up to IO_BATCH jobs, loads
## before saves (keyed caches only: a stale file is refused by its key). One job per physics step
## made a town of cached or baked chunks take 13 s and more to come back after load.
## Rollback: IO_BATCH = 1.
const IO_BATCH := 16
var _io_batch: Array[Dictionary] = []
var _io_results: Array = []

func _poll_io() -> void:
	if _io_worker >= 0 and WorkerThreadPool.is_task_completed(_io_worker):
		WorkerThreadPool.wait_for_task_completion(_io_worker); _io_worker = -1
		var batch := _io_batch
		var results := _io_results
		_io_batch = []; _io_results = []
		for i in batch.size():
			_io_job = batch[i]
			_io_loaded = results[i] as WalkChunk
			var c: Vector2i = _io_job.coord
			if _io_job.kind == "load" and grid.chunks.has(c) and grid.chunks[c].state == WalkChunk.State.QUEUED and _io_job.has("key"):
				_finish_keyed_load(c)
			elif _io_job.kind == "load" and grid.chunks.has(c) and grid.chunks[c].state == WalkChunk.State.QUEUED:
				if _io_job.derived:
					# The key is taken again now: a paint reload or control edit since the request
					# falls back to the sampled copy (or sampling) instead of stale derived data.
					if _io_loaded != null and _io_loaded.is_allocated() and _io_loaded.trail_weight.size() == _io_loaded.flags.size() \
							and _derive_cache and _blockers.is_empty() and not _dynamic_chunks.has(c) and _io_job.path == _derived_path(c):
						_io_loaded.state = WalkChunk.State.READY; _io_loaded.from_cache = true
						_io_loaded.painted = not layers.rasters.is_empty()
						_io_loaded.last_used_frame = Engine.get_physics_frames()
						grid.chunks[c] = _io_loaded
						grid.touch(c); _room_cache.clear(); generation += 1
						navigation_ready.emit()
					else:
						_admit(c, grid.chunks[c], false)
				elif _io_loaded != null and _io_loaded.is_allocated() and _io_job.revision == revision:
					_io_loaded.state = WalkChunk.State.DERIVING; _io_loaded.from_cache = true
					_io_loaded.last_used_frame = Engine.get_physics_frames()
					grid.chunks[c] = _io_loaded; _paint_queue.append(c)
				else:
					grid.chunks[c].allocate(); grid.chunks[c].state = WalkChunk.State.SAMPLING; _queue.append(c)
			_io_loaded = null; _io_job = {}
	if _io_worker < 0 and not _io_queue.is_empty():
		if chunk_keys and IO_BATCH > 1:
			for job: Dictionary in _io_queue:
				if _io_batch.size() >= IO_BATCH: break
				if job.kind == "load": _io_batch.append(job)
			for job: Dictionary in _io_queue:
				if _io_batch.size() >= IO_BATCH: break
				if job.kind != "load": _io_batch.append(job)
			for job: Dictionary in _io_batch: _io_queue.erase(job)
		else:
			_io_batch.append(_io_queue.pop_front())
		_io_results.resize(_io_batch.size())
		_io_worker = WorkerThreadPool.add_task(_cache_io_batch.bind(_io_batch, _io_results),false,"Terrain cache IO")

## Worker: every job of one batch; results[i] is the chunk a load read (or null).
func _cache_io_batch(batch: Array[Dictionary], results: Array) -> void:
	for i in batch.size():
		_cache_io(batch[i])
		results[i] = _io_loaded
		_io_loaded = null

## A keyed load came back: used only when the file's key is the one asked for and nothing
## invalidated the chunk meanwhile; a stale derived copy falls back to the sampled one, a stale
## sampled copy to sampling.
func _finish_keyed_load(c: Vector2i) -> void:
	var wanted := str(_chunk_keys.get(c, ""))
	var usable := _io_loaded != null and _io_loaded.is_allocated() and wanted != "" and _blockers.is_empty() \
		and not _dynamic_blocks(c)
	if _io_job.has("trunk_rows"):
		if not usable or wanted != _io_job.trunk_key or str(_io_loaded.get_meta("cache_key", "")) != _io_job.key:
			_admit_keyed(c, grid.chunks[c], STAGE_SAMPLE)
			return
		# The worker stripped all baked paint. Do not expose these floors
		# to either pathfinder before resampling and normal derivation.
		_io_loaded.remove_meta("cache_key")
		_io_loaded.trunk_rows = _io_job.trunk_rows
		_io_loaded.trunk_key = wanted
		_io_loaded.state = WalkChunk.State.SAMPLING
		_io_loaded.last_used_frame = Engine.get_physics_frames()
		grid.chunks[c] = _io_loaded
		_queue.append(c)
		return
	if _io_job.derived:
		if usable and _derive_cache and _io_loaded.trail_weight.size() == _io_loaded.flags.size() \
				and str(_io_loaded.get_meta("cache_key", "")) == _derive_key(c, wanted):
			_io_loaded.state = WalkChunk.State.READY; _io_loaded.from_cache = true
			_io_loaded.painted = not layers.rasters.is_empty()
			_io_loaded.last_used_frame = Engine.get_physics_frames()
			grid.chunks[c] = _io_loaded
			grid.touch(c); _room_cache.clear(); generation += 1
			_counts.loaded += 1; _counts.derived_loaded += 1
			if _io_job.has("baked"): _counts.baked += 1
			_note_ready(c, "baked_painted" if _io_job.has("baked") else "derived")
			navigation_ready.emit()
		else:
			_admit_keyed(c, grid.chunks[c], STAGE_SAMPLED)
	elif usable and str(_io_loaded.get_meta("cache_key", "")) == wanted:
		_io_loaded.state = WalkChunk.State.DERIVING; _io_loaded.from_cache = true
		_io_loaded.last_used_frame = Engine.get_physics_frames()
		grid.chunks[c] = _io_loaded; _paint_queue.append(c)
		_counts.loaded += 1
		if _io_job.has("baked"):
			_counts.baked += 1
			_io_loaded.set_meta("baked", true)
	elif _io_job.has("baked") and FileAccess.file_exists(_keyed_path(c, false, wanted)):
		# A baked chunk that failed to read: the user's own sampled copy, else sampling.
		_io_job.erase("baked")
		_io_queue.push_front({"kind":"load","coord":c,"revision":revision,"derived":false,"path":_keyed_path(c, false, wanted),"key":wanted})
	else:
		_admit_keyed(c, grid.chunks[c], STAGE_SAMPLE)

func _cache_io(job: Dictionary) -> void:
	var path: String = job.get("path", _cache_dir.path_join("%d_%d.res"%[job.coord.x,job.coord.y]))
	if job.kind == "load" and job.has("baked"):
		_io_loaded = BAKE.load_chunk(path, job.coord, job.baked)
		if _io_loaded != null:
			# Asked for its samples only: undo the bake's paint (this world paints differently).
			if not bool(job.derived): BAKE.strip_paint(_io_loaded)
			_io_loaded.set_meta("cache_key", str(job.key))
	elif job.kind == "load": _io_loaded = ResourceLoader.load(path,"",ResourceLoader.CACHE_MODE_IGNORE) as WalkChunk
	else: ResourceSaver.save(job.chunk,path)

## Keep the same queue class when a route discovers that it needs a detour.
## FIFO within the class lets other waiting customers get their turn too.
## On a cold grid a four-metre walk used to wait for every chunk of
## every earlier cross-town trip. Let a small local request pass long
## background routes at enqueue time. Keep FIFO within a class, keep
## player priority, and bound how often any waiting route is passed.
## No larger sampling slice, direct movement over unknown ground or
## interruption of an active search. A detour is charged like any trip.
const LOCAL_TRIP_M:=12.
const MAX_LOCAL_PASS:=6

static func _near_route(job:Dictionary)->bool:
	if job.get("kind")!="path" or job.chunks.size()>4 or not job.has("from") or not job.has("to"):return false
	var start:Vector3=job.from
	var target:Vector3=job.to
	return start.distance_squared_to(target)<=LOCAL_TRIP_M*LOCAL_TRIP_M

func _enqueue_path(job: Dictionary) -> void:
	var priority: bool=job.get("priority",false)
	var insertion: int=0
	while insertion<_jobs.size() and _jobs[insertion].kind=="path" and (not priority or _jobs[insertion].get("priority",false)):
		insertion+=1
	if not priority and _near_route(job):
		while insertion>0:
			var earlier:Dictionary=_jobs[insertion-1]
			if earlier.get("priority",false) or _near_route(earlier) or int(earlier.get("local_passes",0))>=MAX_LOCAL_PASS:break
			earlier.local_passes=int(earlier.get("local_passes",0))+1
			insertion-=1
	_jobs.insert(insertion,job)
	_pin_waiting_chunks(job)

func _pin_waiting_chunks(job: Dictionary) -> void:
	for c: Vector2i in job.chunks:
		_survey_only.erase(c)
		_waiting_chunks[c] = int(_waiting_chunks.get(c, 0)) + 1

func _take_waiting_job(index: int) -> void:
	for c: Vector2i in _jobs[index].chunks:
		var count: int = _waiting_chunks[c]
		if count == 1: _waiting_chunks.erase(c)
		else: _waiting_chunks[c] = count - 1
	_jobs.remove_at(index)

func _expand_route(job: Dictionary, result: Dictionary) -> bool:
	if job.kind != "path" or not result.get("path",PackedVector3Array()).is_empty(): return false
	# An open search that ran out of budget: once more inside the corridor.
	if str(result.get("reason", "")) == BUDGET_REASON and _open_route(job):
		job["corridor_only"] = true
		_enqueue_path(job)
		return true
	var candidates: Array = result.get("frontier",[])
	var end_chunk := WalkGrid.chunk_of(WalkGrid.column(job.to))
	candidates.sort_custom(func(a,b): return Vector2(a-end_chunk).length_squared()<Vector2(b-end_chunk).length_squared())
	var added := 0
	for c in candidates:
		var center := Vector3((c.x+.5)*16.0,0,(c.y+.5)*16.0)
		if center.x+8 < bounds.position.x or center.x-8 > bounds.end.x or center.z+8 < bounds.position.z or center.z-8 > bounds.end.z: continue
		if c in job.chunks: continue
		if job.chunks.size() >= (int(_open_rules().route_chunks) if OPEN_ROUTES else ROUTE_CHUNKS):
			result.reason = "Route needs more than the resident chunk budget; no unsafe shortcut returned"
			break
		job.chunks.append(c); added += 1
		if added >= (int(_open_rules().expand_step) if OPEN_ROUTES else 12): break
	if added == 0: return false
	if job.get("relaxed",false) and _remote_pair(job.callback) and not _all_resident(job.chunks):
		# All original candidates must be present to run this exact expansion.
		# No unmeasured ground can certify a journey.
		return false
	search_counts.grown_chunks += added
	_enqueue_path(job)
	return true


func _terrain_controls_changed(locations: Array) -> void:
	if chunk_keys: _keys.drop_memo()
	var changed := false
	for coord: Vector2i in grid.chunks:
		var region := Vector2i(floori(float(coord.x*16)/WorldTerrain.REGION), floori(float(coord.y*16)/WorldTerrain.REGION))
		if region not in locations: continue
		var chunk: WalkChunk = grid.chunks[coord]
		if chunk.state in [WalkChunk.State.READY, WalkChunk.State.DERIVING]:
			chunk.state = WalkChunk.State.DERIVING
			if not _paint_queue.is_empty() and _paint_queue[0] == coord: _paint_column = 0
			if coord not in _paint_queue: _paint_queue.append(coord)
			changed = true
	if changed:
		_ground_changed(); grid._snapshot_frame = -1; _room_cache.clear()
	# Region hashes predate this edit, and chunks at a region edge are not re-derived.
	_derive_cache = false

## Inputs of _apply_paint that are not in the chunk itself: map paint rasters and their
## frame, the zone transform they are read through, and which Terrain3D textures are trails.
## Sampled arrays come from the same cache directory (its key covers geometry and terrain).
func _derive_signature() -> String:
	var parts: Array = [_content.global_transform, is_instance_valid(_terrain_paths.data), layers.cell, layers.origin, layers.size]
	var trails: Array = _terrain_paths.trail_ids.keys(); trails.sort(); parts.append(trails)
	var names: Array = layers.rasters.keys(); names.sort()
	for name: String in names:
		var digest := HashingContext.new(); digest.start(HashingContext.HASH_SHA256)
		digest.update((layers.rasters[name] as Image).get_data())
		parts.append([name, digest.finish().hex_encode()])
	return var_to_bytes(parts).hex_encode().sha256_text()

## Also keyed on the live control and height maps of every Terrain3D region the chunk's
## trail weights read (bilinear, so one metre past its far edge).
func _derived_path(c: Vector2i) -> String:
	return _cache_dir.path_join("derived/%d_%d_%s.res" % [c.x, c.y, _derive_stamp(c).sha256_text().substr(0, 24)])

func _derive_stamp(c: Vector2i) -> String:
	var stamp := _derive_base
	var size := WalkGrid.CHUNK_CELLS*WalkGrid.CELL
	for rz in range(floori(c.y*size/WorldTerrain.REGION), floori((c.y*size+size+1.0)/WorldTerrain.REGION)+1):
		for rx in range(floori(c.x*size/WorldTerrain.REGION), floori((c.x*size+size+1.0)/WorldTerrain.REGION)+1):
			var loc := Vector2i(rx, rz)
			if not _derive_regions.has(loc):
				var region: Object = _terrain_paths.data.get_region(loc) if is_instance_valid(_terrain_paths.data) else null
				_derive_regions[loc] = "-" if region == null else "%d.%d" % [hash(region.get_control_map().get_data()), hash(region.get_height_map().get_data())]
			stamp += ":" + _derive_regions[loc]
	return stamp

## Pair certification looks between two places for a possible future
## offscreen trip. It has no assigned traveller. Preserve all resident
## lookups but do not open new Horseville ground on its behalf while
## the player is in the capital or the sky city.
func _remote_pair(callback: Callable) -> bool:
	var life := _pair_owner(callback)
	if life == null: return false
	var game := life.get_parent()
	var player := game.get("player") as Node3D
	if not is_instance_valid(player) or not player.is_inside_tree(): return false
	var pos := player.global_position
	if not pos.is_finite(): return false
	var here := Vector2(pos.x, pos.z)
	for region: String in ["cantertown", "cloudsdale"]:
		var place := WorldLayout.region(region)
		if not place.is_empty() and WorldLayout.footprint(place).has_point(here): return true
	return false

func _all_resident(coords: Array[Vector2i]) -> bool:
	for c in coords:
		var chunk: WalkChunk = grid.chunks.get(c)
		if chunk == null or chunk.state != WalkChunk.State.READY: return false
	return true

## Only chunks first admitted for a prospective trip or a wander halo.
## A caller claiming the chunk removes it, as do replacement and publication.
var _survey_only := {}
var _preview_turn := false

func _pair_owner(callback: Callable) -> Node:
	if zone_id != "horseville" or not callback.is_valid() or callback.get_method() != &"_route_ready": return null
	var life := callback.get_object() as Node
	if not is_instance_valid(life) or not life.is_inside_tree(): return null
	var script := life.get_script() as Script
	if script == null or script.resource_path != "res://world/life/living_world_runtime.gd": return null
	var game := life.get_parent()
	return life if is_instance_valid(game) and game.get("life") == life else null

func _survey_cap(normal: int, requested: bool) -> int:
	# Do not carry a shortened cap across a chunk boundary.
	if WalkGrid.CHUNK_CELLS * WalkGrid.CHUNK_CELLS - _column <= normal: return normal
	var c := _queue[0]
	var chunk: WalkChunk = grid.chunks.get(c)
	if chunk == null or _survey_only[c] != chunk.get_instance_id(): return normal
	if not _waiting_chunks.has(c):
		# Leave a partially sampled preview at full speed when a route needs
		# the head to clear. Otherwise use alternating idle opportunities.
		# Count opportunities locally so a second grid or an uneven frame
		# cadence cannot take every turn.
		if requested or not _active.is_empty() or not _running.is_empty(): return normal
		# A placement without a route may be behind several previews.
		if _queue.size() > _survey_only.size(): return normal
		for queued in _queue:
			if not _survey_only.has(queued): return normal
		_preview_turn = not _preview_turn
		return mini(normal, 32) if _preview_turn else 0
	if _jobs.size() != 1 or not requested or _waiting_chunks.get(c, 0) != 1: return normal
	var job := _jobs[0]
	if job.kind != "path" or job.get("priority", false) or not job.get("relaxed", false): return normal
	var life := _pair_owner(job.callback)
	if life == null or life._route_job.get("request", -1) != job.id or life._route_job.get("service") != self: return normal
	# Reserve the normal throughput for the entire route plus room for
	# painting, dispatch and the next retry before the 30 s lease expires.
	var left := float(life._route_job.until) - float(life.core.state.elapsed)
	var reserve := 3.0 + float(job.chunks.size() * 32) * Engine.time_scale / Engine.physics_ticks_per_second
	return mini(normal, 64) if left > reserve else normal
