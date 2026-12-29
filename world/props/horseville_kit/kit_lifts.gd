extends RefCounted
## Apply the same vertical fit to a kit prop, its collider, its state visuals
## and its activity spots. Legacy pad lifts remain simple metre offsets.
const LIFTS := "res://world/towns/horseville/pad_lifts.json"
const HALF_DATA := "res://world/terrain/data_half"
const DENSITIES := ["high", "medium", "low", "minimum"]
static var _rows: Dictionary = {}
static var _kit: Dictionary = {}
static var _legacy: Dictionary = {}
static var _loaded := false

static func _load() -> void:
	if _loaded: return
	_loaded = true
	if not FileAccess.file_exists(LIFTS): return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(LIFTS))
	if not parsed is Dictionary: return
	_rows = parsed
	_kit = _rows.get("kit_fits", {})
	_legacy = _rows.get("kit", {})

## The kit enters the tree before WorldTerrain. Match its start-up choice
## of 1 m or 2 m ground, including a Custom preset's base. Once the ground
## exists it owns that choice until the player next loads a world.
static func _column(density: String) -> int:
	var full := maxi(0, DENSITIES.find(density))
	if DisplayServer.get_name() == "headless": return full
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null: return full
	var land := tree.get_first_node_in_group("world_terrain")
	if land != null: return 4 if land.half_res else full
	var quality := tree.root.get_node_or_null("Quality")
	if quality == null: return full
	var index: int = quality.preset
	var settings := tree.root.get_node_or_null("Settings")
	if settings != null:
		var chosen := str(settings.get_value("video/quality"))
		if chosen == "Custom": chosen = str(settings.get_value("video/quality_base"))
		var stored: int = quality.PRESET_NAMES.find(chosen)
		if stored >= 0: index = stored
	if float(quality.CONFIG[index].get("terrain_texel_m", 1.0)) < 2.0: return full
	return 4 if DirAccess.dir_exists_absolute(HALF_DATA) and not DirAccess.get_files_at(HALF_DATA).is_empty() else full

## These measurements are tied to the original site. An edited placement
## or a mod reusing an ID elsewhere keeps its own coordinates.
static func _matches(fit: Dictionary, point: Vector3) -> bool:
	var at: Array = fit.at
	return point.distance_squared_to(Vector3(at[0], at[1], at[2])) < .002 * .002

static func y(row: Dictionary) -> float:
	_load()
	var id := str(row.get("id", ""))
	var height := float(row.y) + float(_legacy.get(id, 0.0))
	if not _kit.has(id): return height
	var fit: Dictionary = _kit[id]
	if not _matches(fit, Vector3(row.x, height, row.z)): return height
	var column := _column(str(Engine.get_meta("horseville_town_density", "high")))
	return height + float(fit.mm[column]) * .001

## Shift the whole placed node before batching and walk-grid registration.
static func fit_nodes(town: Node) -> void:
	_load()
	for path: String in _rows.get("nodes", {}):
		var prop := town.get_node_or_null(path) as Node3D
		if prop != null: prop.global_position.y += float(_rows.nodes[path])
	var column := _column(str(town.get_meta("town_density", "high")))
	var fits: Dictionary = _rows.get("node_fits", {})
	for path: String in fits:
		var prop := town.get_node_or_null(path) as Node3D
		var fit: Dictionary = fits[path]
		if prop == null or not _matches(fit, prop.global_position): continue
		prop.global_position.y += float(fit.mm[column]) * .001
		# A short step sideways, in metres, off a wall or another prop.
		var step: Array = fit.get("step", [0.0, 0.0])
		prop.global_position += Vector3(float(step[0]), 0.0, float(step[1]))
