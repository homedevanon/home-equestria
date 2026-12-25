extends RefCounted
## Seasonal mesh selection for the six surveyed broadleaf trees. Leave forestry,
## terrain contacts, habitats, trunk collision and individual placements alone.
## All compound meshes and distance levels are packed offline.
const CLIMATE := preload("res://world/seasons/climate_map.gd")
const GROUP := &"seasonal_broadleaves"
const CARDS := &"deciduous_card_casts"
const DATA := &"_branch_source"
const SUMMER := 0
const GROWING := 1
const BARE := 2
const STEM := "res://world/foliage/boughs/"
const PANELS := {
	"sm_tree1": [335,113,60,9],
	"sm_tree2": [355,69,21,15],
	"sm_tree2v2": [368,46,21,15],
	"sm_tree3": [384,145,80,21],
	"sm_tree4": [424,78,47,27],
	"sm_sakuratreetileable": [6928,2821,843,221],
}
static var _sets := {}
static var _phase := SUMMER

static func kit(id: String) -> Resource:
	if not PANELS.has(id): return null
	if not _sets.has(id):
		var file := STEM + id + ".res"
		_sets[id] = load(file) if ResourceLoader.exists(file) else null
	return _sets[id]

static func masks(material: ShaderMaterial, id: String, site: String) -> void:
	if not PANELS.has(id): return
	var file := STEM + id + site + ".res"
	if not ResourceLoader.exists(file): return
	material.set_shader_parameter("branch_silhouette", load(file))
	material.set_shader_parameter("has_silhouette", true)

## Original native mesh, including its leaf and bark materials. The shadow
## merger needs the warm shape even when a town boots into deep snow.
static func source(node: MeshInstance3D) -> Mesh:
	if node.has_meta(DATA):
		var row: Dictionary = node.get_meta(DATA)
		if node.mesh == row.active: return row.original
	return node.mesh

static func town(root: Node3D) -> void:
	var trees := root.get_node_or_null("TownTrees")
	if trees == null: return
	var known := {}
	for m: MeshInstance3D in trees.find_children("*", "MeshInstance3D", true, false):
		if m.mesh == null or m.has_meta(DATA) or m.material_override != null: continue
		if not known.has(m.mesh):
			var file := m.mesh.resource_path
			var id := ""
			if file.begins_with("res://world/foliage/grassy_fields/far/"):
				id = file.get_file().get_basename()
			elif file.contains("world/props/horseville/town_trees") and m.mesh.get_surface_count() == 2:
				# Both town layouts contain the same street LODs, with different node names.
				for tag: String in PANELS:
					if PANELS[tag][1] in [m.mesh.surface_get_array_len(0),m.mesh.surface_get_array_len(1)]:
						id = tag
						break
			known[m.mesh] = id
		if not str(known[m.mesh]).is_empty(): watch(m, known[m.mesh], true)

static func watch(node: GeometryInstance3D, id: String, street := false, positions := PackedFloat32Array()) -> void:
	if not PANELS.has(id) or node.has_meta(DATA) or node.material_override != null: return
	var src: Mesh = node.mesh if node is MeshInstance3D else node.multimesh.mesh
	if src == null or src.get_surface_count() != 2: return
	var slot := -1
	for i in 2:
		if node is MeshInstance3D and node.get_surface_override_material(i) != null: return
		var mat := src.surface_get_material(i) as ShaderMaterial
		if mat == null or mat.shader == null: return
		var path := mat.shader.resource_path
		if path.ends_with("/grassy_fields/leaves.gdshader"):
			if mat.get_shader_parameter("evergreen") == true: return
		elif path.ends_with("/grassy_fields/terrain_contact.gdshader") or path.ends_with("/grassy_fields/sakura_trunk.gdshader"):
			slot = i
		else: return
	if slot < 0: return
	var level: int = PANELS[id].find(src.surface_get_array_len(slot))
	if level < 0: return
	var row := {"original":src, "active":src, "kind":id, "form":"far" if level == 3 else "near",
		"street":street, "buffer":positions, "climate":-1, "cast":null}
	node.set_meta(DATA, row)
	node.add_to_group(GROUP)
	if _phase == SUMMER: return
	if node.is_inside_tree(): _joined(node)
	else: node.tree_entered.connect(_joined.bind(node), CONNECT_ONE_SHOT)

## Cell edges can cross a biome boundary. Keep the climate-aware shader on a
## mixed batch, so one winter hillside never strips a neighbouring green wood.
static func _climate(node: GeometryInstance3D) -> int:
	var box := node.global_transform * node.get_aabb()
	var a := Vector2(box.position.x, box.position.z)
	var b := Vector2(box.end.x, box.end.z)
	var low := 1.
	var high := 0.
	for x in [a.x, (a.x+b.x)*.5, b.x]:
		for z in [a.y, (a.y+b.y)*.5, b.y]:
			var share := CLIMATE.sample(Vector2(x,z),1)
			low = minf(low, share)
			high = maxf(high, share)
	# Plains around town blend with neighbouring presets. Even the centre
	# of a deciduous grove need not read 1. The atlas uses the same limit.
	return BARE if low >= .90 else GROWING if high > .001 else SUMMER

static func _select(node: GeometryInstance3D) -> void:
	if not is_instance_valid(node) or not node.is_inside_tree() or not node.has_meta(DATA): return
	var row: Dictionary = node.get_meta(DATA)
	var now: Mesh = node.mesh if node is MeshInstance3D else node.multimesh.mesh
	if now != row.active or node.material_override != null:
		_unshade(node, row)
		node.remove_from_group(GROUP)
		node.remove_meta(DATA)
		return
	if _phase != SUMMER and row.climate < 0: row.climate = _climate(node)
	var wanted := mini(_phase, maxi(0, row.climate))
	var next: Mesh = row.original
	if wanted != SUMMER:
		var art := kit(row.kind)
		if art != null:
			var key: String = row.form + ("_crown" if wanted == GROWING else "")
			if art.has_meta(key): next = art.get_meta(key)
	if next == row.active: return
	_unshade(node, row)
	if node is MeshInstance3D: node.mesh = next
	else: node.multimesh.mesh = next
	row.active = next
	if wanted == BARE and not row.street and next.has_meta("winter_cast"):
		_shade(node, row, next.get_meta("winter_cast"))

## Keep only the bole and primary forks in woodland shadow maps. Godot also
## uses ArrayMesh.shadow_mesh in depth prepasses, where a different outline
## can erase the visible tree. Use an explicit depth-only twin instead.
static func _shade(node: GeometryInstance3D, row: Dictionary, mesh: Mesh) -> void:
	if node.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_ON: return
	var twin: GeometryInstance3D
	if node is MultiMeshInstance3D:
		var batch := MultiMeshInstance3D.new()
		var source_batch: MultiMesh = node.multimesh
		var copy := MultiMesh.new()
		copy.transform_format = MultiMesh.TRANSFORM_3D
		copy.mesh = mesh
		copy.instance_count = source_batch.instance_count
		# The placement owner has the CPU buffer while building a cell.
		# Retain that shared array and avoid a synchronous render readback.
		if row.buffer.size() != source_batch.instance_count * 12:
			batch.free()
			return
		copy.buffer = row.buffer
		copy.custom_aabb = source_batch.custom_aabb
		batch.multimesh = copy
		twin = batch
	else:
		var stem := MeshInstance3D.new()
		stem.mesh = mesh
		twin = stem
	twin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	twin.layers = node.layers
	twin.visibility_range_begin = node.visibility_range_begin
	twin.visibility_range_end = node.visibility_range_end
	twin.extra_cull_margin = node.extra_cull_margin
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(twin)
	row.cast = weakref(twin)

static func _unshade(node: GeometryInstance3D, row: Dictionary) -> void:
	if row.cast == null: return
	var twin: Node = row.cast.get_ref()
	row.cast = null
	if is_instance_valid(twin):
		twin.queue_free()
		if node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

static func deciduous(node: MeshInstance3D) -> bool:
	if not node.has_meta(DATA): return false
	var row: Dictionary = node.get_meta(DATA)
	if row.climate < 0: row.climate = _climate(node)
	return row.climate == BARE

static func register_cards(draw: MeshInstance3D) -> void:
	draw.add_to_group(CARDS)
	if _phase == BARE: draw.hide()

static func shed(draw: MeshInstance3D) -> bool:
	return _phase == BARE and draw.is_in_group(CARDS)

## Only a season transition or a newly streamed group enters this queue.
## A newer season supersedes unfinished work. There is no idle poll.
const SLICE_US := 950
static var _waiting := {}
static var _queue: Array = []
static var _tree: SceneTree
static var slices := 0
static var peak_us := 0

static func busy() -> bool:
	return not _queue.is_empty() or not _waiting.is_empty()

static func _schedule(tree: SceneTree) -> void:
	if _tree == tree and tree.process_frame.is_connected(_drain): return
	_tree = tree
	tree.process_frame.connect(_drain, CONNECT_ONE_SHOT)

static func _request() -> void:
	# The six packages share the bark and canopy textures. A single
	# in-flight package avoids racing the same texture path during boot.
	if _phase == SUMMER or _queue.is_empty() or not _waiting.is_empty(): return
	for id: String in PANELS:
		if _sets.has(id) or _waiting.has(id): continue
		var file := STEM + id + ".res"
		if ResourceLoader.load_threaded_request(file) == OK:
			_waiting[id] = file
			return
		else: _sets[id] = null

static func _joined(node: GeometryInstance3D) -> void:
	if _phase == SUMMER or not is_instance_valid(node) or not node.is_inside_tree(): return
	_queue.append(node)
	_schedule(node.get_tree())

static func _drain() -> void:
	if not is_instance_valid(_tree): return
	var start := Time.get_ticks_usec()
	for id: String in _waiting.keys():
		var path: String = _waiting[id]
		var state := ResourceLoader.load_threaded_get_status(path)
		if state == ResourceLoader.THREAD_LOAD_IN_PROGRESS: continue
		_sets[id] = ResourceLoader.load_threaded_get(path) if state == ResourceLoader.THREAD_LOAD_LOADED else null
		_waiting.erase(id)
		if Time.get_ticks_usec() - start >= SLICE_US: break
	_request()
	if _waiting.is_empty() or _phase == SUMMER:
		while not _queue.is_empty():
			var pending: Variant = _queue.pop_back()
			if is_instance_valid(pending) and not pending.is_queued_for_deletion(): _select(pending)
			if Time.get_ticks_usec() - start >= SLICE_US: break
	peak_us = maxi(peak_us, Time.get_ticks_usec() - start)
	slices += 1
	if busy(): _schedule(_tree)

static func change(host: Node, drop: float, spring: float) -> void:
	var next := BARE if drop >= .99999 else GROWING if drop > .001 or (spring > .0005 and spring < .69) else SUMMER
	if _phase == next or not host.is_inside_tree(): return
	var old := _phase
	_phase = next
	var tree := host.get_tree()
	slices = 0
	peak_us = 0
	_queue = tree.get_nodes_in_group(GROUP)
	_request()
	if busy(): _schedule(tree)
	if old == BARE or next == BARE:
		for draw: GeometryInstance3D in tree.get_nodes_in_group(CARDS):
			draw.visible = next != BARE

static func reset() -> void:
	_phase = SUMMER
	if is_instance_valid(_tree) and _tree.process_frame.is_connected(_drain):
		_tree.process_frame.disconnect(_drain)
	_tree = null
	_queue.clear()
	for path: String in _waiting.values():
		ResourceLoader.load_threaded_get(path)
	_waiting.clear()
	_sets.clear()
