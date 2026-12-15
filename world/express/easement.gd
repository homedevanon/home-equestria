extends RefCounted
## The two shipped Horseville layouts share the main line from Saddlewater.
## Select the valley approach from the actual mounted station data before
## terrain, foliage, station placement or navigation can sample the world.
const BASE := "res://world/express/grade/"
const SCENERY := "res://world/props/horseville/rnl_scenery.json"
const STAMP := preload("res://world/terrain/terrain_overlay.gd")
static var _survey: Dictionary = {}
static var _valley := ""

static func valley() -> String:
	if _valley.is_empty():
		var scenery: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SCENERY))
		for row: Dictionary in scenery.entries:
			if row.id != "trainstation_01": continue
			var at := Vector2(row.position[0], row.position[2])
			if at.distance_to(Vector2(-58.23, -245.0)) < .05:
				_valley = "orchard"
			elif at.distance_to(Vector2(-49.142, -279.255)) < .05:
				_valley = "mill"
			break
		if _valley.is_empty():
			push_warning("The installed station has no surveyed railway approach.")
			_valley = "unknown"
	return _valley

static func _index() -> Dictionary:
	if _survey.is_empty():
		_survey = JSON.parse_string(FileAccess.get_file_as_string(BASE + "index.json"))
	return _survey

static func revision() -> String:
	return ":express:" + valley() + ":" + str(_index().version) + ":apron1"

static func _key(cell: Vector2i, half: bool) -> String:
	if cell.y < -3 or cell.y >= 0 or cell.x < -1 or cell.x > 1: return ""
	var district := valley()
	if district == "unknown": return ""
	var suffix := "_%d_%d_%d" % [2 if half else 1, cell.x, cell.y]
	return district + suffix if _index().fields.has(district + suffix) else "orchard" + suffix

static func apply(data: Object, cells: Array, half: bool) -> int:
	var flags := 0
	for cell: Vector2i in cells:
		var key := _key(cell, half)
		if key.is_empty() or not _index().fields.has(key): continue
		flags |= STAMP.stamp_region(data.get_region(cell), BASE + key + ".res")
	return flags

## A full resolution publication may replace the whole region. Run after the
## river field and before the editor's working layer. No save files are changed.
static func published(map: Image, cell: Vector2i, layer: String) -> void:
	var key := _key(cell, false)
	if key.is_empty() or not _index().fields.has(key) or not layer in _index().fields[key]: return
	var tile := ResourceLoader.load(BASE + key + ".res", "", ResourceLoader.CACHE_MODE_IGNORE)
	if tile: STAMP.stamp_map(map, tile, layer)

