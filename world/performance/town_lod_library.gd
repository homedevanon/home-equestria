extends RefCounted
## Only the town owns this table. The catalog and detached geometry packets
## are disposable. No material, rendering RID or player-supplied resource is
## serialized here. Unknown sources follow the ordinary survey path.
const SOURCE := preload("res://world/performance/town_lod_source.gd")
const WAIT := preload("res://world/perf/patient_wait.gd")
const ROOT := "res://world/performance/town_lods/"
const CATALOG := ROOT + "catalog.json"
const CATALOG_HASH := "f1eb7f9d02fc93d0d10b63068995d3f660a4201a78833b48abd6751f9b7668e0"
const UNCHANGED := "-"
var _catalog_task := -1
var _entries := {}
var _files := {}
var _changed := {}

func begin(town: Node) -> void:
	if DisplayServer.get_name() == "headless" or OS.has_feature("double") or (int(Engine.get_version_info().hex) >> 8) != 0x0405: return
	if not FileAccess.file_exists(CATALOG): return
	# Mounted overrides can change generated geometry without changing
	# the enclosing PackedScene on disk. Keep affected producers live.
	var mods := town.get_node_or_null("/root/Mods")
	if mods != null and mods.has_method(&"pack_rows"):
		for pack: Dictionary in mods.pack_rows():
			if not pack.mounted or pack.bundled: continue
			for path: String in pack.overrides:
				_changed[path] = true
	_catalog_task = WorkerThreadPool.add_task(_read_catalog, false, "Town LOD catalog")

func _read_catalog() -> void:
	var contents := FileAccess.get_file_as_string(CATALOG)
	if contents.sha256_text() != CATALOG_HASH: return
	var data: Variant = JSON.parse_string(contents)
	if not data is Dictionary or data.get("version") != 1: return
	if not data.get("sources") is Dictionary or not data.get("files") is Dictionary or not data.get("matches") is Dictionary: return
	for path: String in data.sources:
		if not path.begins_with("res://world/") or _changed.has(path):
			_changed[path] = true
			continue
		var exists := FileAccess.file_exists(path)
		# Only editor sources contain scripts as plain text. Exported
		# .gdc scripts retain their resource path and the mod guard above.
		if not exists and path.ends_with(".gd") and OS.has_feature("template") and ResourceLoader.exists(path): continue
		if not exists or FileAccess.get_sha256(path) != data.sources[path]:
			_changed[path] = true
	for key: String in data.matches:
		var record: Variant = data.matches[key]
		if not record is Array or record.size() != 2 or not record[0] is String or not record[1] is Array: continue
		var valid := true
		for path: String in record[1]:
			if _changed.has(path) or not data.sources.has(path):
				valid = false
				break
		if valid and (record[0] == UNCHANGED or data.files.has(record[0])):
			_entries[key] = record[0]
	_files = data.files

func ready(wait := false) -> bool:
	if _catalog_task < 0: return true
	if not wait and not WorkerThreadPool.is_task_completed(_catalog_task): return false
	WAIT.job(_catalog_task)
	_catalog_task = -1
	return true

func empty() -> bool:
	return _entries.is_empty()

func clear() -> void:
	ready(true)
	_entries.clear()
	_files.clear()
	_changed.clear()

## Hash every original CPU channel before renderer quantization, including the current
## furnishing layout. A miss here must not relax to matching by owner.
func find(town: Node, mesh: ArrayMesh, users: Array, stream: Array) -> String:
	if _entries.is_empty() or mesh.get_script() != null: return ""
	for s in mesh.get_surface_count():
		if mesh.surface_get_format(s) & Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE: return ""
	var shape := SOURCE.shape(mesh)
	if not stream.is_empty():
		return _entries.get("raw/" + shape + "/" + SOURCE.digest(stream), "")
	if not mesh.resource_path.is_empty():
		return _entries.get("res/" + shape + "/" + mesh.resource_path, "")
	if town == null or not town.is_inside_tree(): return ""
	for ref: WeakRef in users:
		var draw := ref.get_ref() as Node
		if draw == null or not draw.is_inside_tree() or not town.is_ancestor_of(draw): continue
		var owner := SOURCE.provenance(town, draw)
		var lineage: PackedStringArray = owner[1]
		var steps := str(owner[0]).split("/")
		for i in steps.size():
			if steps[i].begins_with("@"): steps[i] = steps[i].rsplit("@", true, 1)[0]
		var key := "draw/" + shape + "/" + ("/".join(steps) + "\n" + "\n".join(lineage)).sha256_text()
		if _entries.has(key): return _entries[key]
	return ""

## Same stored geometry can serve different sources, scales and materials.
## Each binding watches just its own live mesh and is retired exactly once.
class Binding:
	var source: ArrayMesh
	var users: Array
	var edge: float
	var changed := false

	func _init(mesh: ArrayMesh, draws: Array, minimum: float) -> void:
		source = mesh
		users = draws
		edge = minimum
		source.changed.connect(invalidate, CONNECT_ONE_SHOT)

	func invalidate() -> void:
		changed = true

	func release() -> void:
		if source.changed.is_connected(invalidate): source.changed.disconnect(invalidate)

class Packet:
	var surfaces: Array
	var errors: Array
	var reason := "unread"

	## The worker reads only a detached Resource of packed arrays. Verify
	## the whole file before using the engine-native _surfaces layout.
	func read(path: String, key: String, checksum: String) -> void:
		reason = "checksum"
		if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != checksum: return
		reason = "resource"
		var stored := ResourceLoader.load(path, "Resource", ResourceLoader.CACHE_MODE_IGNORE)
		if stored == null or stored.get_meta(&"payload_id", "") != key: return
		var packed: Array = stored.get_meta(&"town_surfaces", [])
		var curves: Array = stored.get_meta(&"level_errors", [])
		reason = "layout"
		if packed.is_empty() or packed.size() != curves.size(): return
		var any_lods := false
		for s in packed.size():
			if not packed[s] is Dictionary or not curves[s] is PackedFloat64Array: return
			var levels: Array = packed[s].get("lods", [])
			if levels.size() != curves[s].size(): return
			if not levels.is_empty(): any_lods = true
		if not any_lods: return
		surfaces = packed
		errors = curves
		reason = ""

	## The main thread alone touches the source and uploads the new draw.
	## Share immutable bytes, never the material slots or distance keys.
	func install(binding: Binding) -> ArrayMesh:
		if surfaces.is_empty(): return null
		reason = "source changed"
		var source := binding.source
		if binding.changed or source.get_surface_count() != surfaces.size(): return null
		var output := []
		for s in surfaces.size():
			var packed: Dictionary = surfaces[s].duplicate()
			var count := source.surface_get_array_len(s)
			var indices := source.surface_get_array_index_len(s)
			reason = "surface format"
			if packed.get("primitive") != Mesh.PRIMITIVE_TRIANGLES or int(packed.get("format", 0)) != (source.surface_get_format(s) | Mesh.ARRAY_FORMAT_INDEX): return null
			if packed.get("vertex_count") != count or packed.get("index_count") != (indices if indices > 0 else count): return null
			reason = "edge sequence"
			if packed.has("lods"):
				packed.lods = packed.lods.duplicate()
				if not SOURCE.set_edges(packed.lods, errors[s], binding.edge): return null
			packed.material = source.surface_get_material(s)
			packed.name = source.surface_get_name(s)
			output.append(packed)
		reason = "upload"
		var mesh := ArrayMesh.new()
		mesh.set("_surfaces", output)
		if mesh.get_surface_count() != surfaces.size(): return null
		mesh.custom_aabb = source.custom_aabb
		mesh.resource_name = source.resource_name
		reason = ""
		return mesh

func enqueue(key: String, mesh: ArrayMesh, edge: float, users: Array, tasks: Dictionary) -> bool:
	if key.length() != 64 or not key.is_valid_hex_number(false) or not _files.has(key): return false
	# Concurrent CACHE_MODE_IGNORE requests for the same path can collide
	# in Godot 4.5. All subscribers use independent bindings on one read.
	for active: Dictionary in tasks.values():
		if active.get("packet_id", "") == key:
			active.bindings.append(Binding.new(mesh, users, edge))
			return true
	var packet := Packet.new()
	var task := WorkerThreadPool.add_task(packet.read.bind(ROOT + key + ".res", key, _files[key]), false, "Read town LODs")
	if task < 0: return false
	tasks[task] = {"packet_id":key, "packet":packet, "bindings":[Binding.new(mesh, users, edge)]}
	return true

static func release(job: Dictionary) -> void:
	if not job.has("packet"): return
	for binding: Binding in job.bindings: binding.release()
