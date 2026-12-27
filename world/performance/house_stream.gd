extends RefCounted
## Preserve our SurfaceTool inputs only until their visible survey, including
## homes that finish during or after the initial scan. No generated file, second mesh or change to placement.
const TRY := preload("res://world/perf/try_switch.gd")
const DRAW := preload("res://world/performance/draw_source.gd")
const LIMIT := 32 * 1024 * 1024
const ORDINARY := Mesh.ARRAY_FORMAT_VERTEX | Mesh.ARRAY_FORMAT_NORMAL | Mesh.ARRAY_FORMAT_TANGENT | Mesh.ARRAY_FORMAT_COLOR | Mesh.ARRAY_FORMAT_TEX_UV | Mesh.ARRAY_FORMAT_TEX_UV2 | Mesh.ARRAY_FORMAT_INDEX
static var _cached := {}
static var _bytes := 0
static var _reader: RefCounted
static var _enabled := false
static var _checked := false

class Entry:
	var source: WeakRef
	var surface: Array
	var cost: int
	func invalidate() -> void: surface = []

# Only the budget for this actual town will consume the transient copies.
# A game without that module must never begin collecting them.
static func begin() -> void:
	_checked = true
	var can_match := not TRY.off("town_lods") and DisplayServer.get_name() != "headless" and FileAccess.file_exists("res://world/performance/town_lods/catalog.json")
	_enabled = not TRY.off("assembly_arrays") and (native_reader() != null or can_match)

static func native_reader() -> RefCounted:
	if TRY.off("town_arrays"): return null
	if _reader == null:
		if not DRAW.supported or RenderingServer.get_rendering_device() == null: return null
		if not ClassDB.class_exists("TownDrawSourceNative"): return null
		_reader = ClassDB.instantiate("TownDrawSourceNative") as RefCounted
		if _reader == null or not _reader.has_method("committed") or not _reader.has_method("decode"):
			_reader = null
	return _reader

static func finish(tool: SurfaceTool, material: Material) -> ArrayMesh:
	if not _checked:
		# Chimneys are fitted in the child's _ready, before the main town
		# creates its budget. Only opt in for the already loaded observer.
		_checked = true
		var script := ResourceLoader.get_cached_ref("res://world/performance/town_render_budget.gd") as GDScript
		var handler: Variant = script.get_script_constant_map().get("STREAM") if script != null else null
		if handler is Script and handler.resource_path == "res://world/performance/house_stream.gd": begin()
	if not _enabled or _bytes >= LIMIT or tool.get_primitive_type() != Mesh.PRIMITIVE_TRIANGLES: return tool.commit()
	var data := tool.commit_to_arrays()
	if data.size() != Mesh.ARRAY_MAX or not data[Mesh.ARRAY_VERTEX] is PackedVector3Array: return tool.commit()
	for i in range(Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_INDEX):
		if data[i] != null: return tool.commit()
	# Both callers begin a TRIANGLES tool and use append_from on ordinary kit
	# pieces with a single final material. Match SurfaceTool::commit(flags=0).
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	if mesh.get_surface_count() != 1: return mesh
	if material != null: mesh.surface_set_material(0, material)
	if (mesh.surface_get_format(0) & ~ORDINARY) != (1 << 35): return mesh
	var count := mesh.surface_get_array_len(0)
	var indices := mesh.surface_get_array_index_len(0)
	if (indices if indices > 0 else count) < 1800: return mesh
	var cost := DRAW.array_bytes(data)
	if cost <= 0: return mesh
	if _bytes + cost > LIMIT: return mesh
	_bytes += cost
	var record := Entry.new()
	record.source = weakref(mesh)
	record.surface = data
	record.cost = cost
	mesh.changed.connect(record.invalidate, CONNECT_ONE_SHOT)
	_cached[mesh.get_instance_id()] = record
	return mesh

static func take(mesh: ArrayMesh) -> Array:
	return committed(take_inputs(mesh))

## Match every original channel before any device-specific conversion.
## This is the same one-shot reservation used by the fallback.
static func take_inputs(mesh: ArrayMesh) -> Array:
	if _cached.is_empty(): return []
	var id := mesh.get_instance_id()
	var record: Entry = _cached.get(id)
	if record == null: return []
	_cached.erase(id)
	# Retire the original reservation exactly once, even when changed()
	# already cleared its arrays. Late houses can now use the freed space.
	_bytes -= record.cost
	var source := record.source.get_ref() as ArrayMesh
	if source != null and source.changed.is_connected(record.invalidate): source.changed.disconnect(record.invalidate)
	if source != mesh or record.surface.is_empty() or mesh.get_surface_count() != 1: return []
	return record.surface

static func committed(data: Array) -> Array:
	if _reader == null or data.is_empty(): return []
	var arrays: Array = _reader.call("committed", data)
	return arrays if arrays.size() == Mesh.ARRAY_MAX else []

static func clear(leaving := false) -> void:
	_enabled = false
	_checked = not leaving
	_cached.clear()
	_bytes = 0
