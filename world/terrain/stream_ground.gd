extends RefCounted
## Paired with the river survey in world/water/rivers.json. Source regions
## stay unmodified. All resident, streamed, photo and physics readers use the
## same sparse corrections. No tile state or per-frame work is retained.
const STAMP := preload("res://world/terrain/terrain_overlay.gd")
const BASE := "res://world/terrain/streams/"
const INDEX := BASE + "index.json"
const SHORES := preload("res://world/terrain/shoreline.gd")
static var _index: Dictionary = {}

static func survey() -> Dictionary:
	if _index.is_empty():
		_index = JSON.parse_string(FileAccess.get_file_as_string(INDEX))
	return _index

static func revision() -> String:
	return SHORES.revision() + ":streams:" + str(survey().version) + ":" + FileAccess.get_md5("res://world/water/rivers.json")

## The far mesh and the terrain material used to see cliff outlines from
## the pre-sculpt terrain. Apply the survey once to both 8 m inputs.
static func horizon(map: Image, layer: String) -> void:
	if not survey().fields.has("horizon"): return
	var tile: Resource = load(BASE + "horizon.res")
	STAMP.stamp_map(map, tile, layer)
	if layer == "paint": SHORES.published(map, "horizon", layer)

## A published sculpt or paint tile can replace the whole underlying image.
## Restore the matching field immediately before that tile's normal upload.
## The editor's working layer then remains free to change these pixels.
static func published(map: Image, cell: Vector2i, layer: String) -> void:
	var key := "1_%d_%d" % [cell.x, cell.y]
	var fields: Dictionary = survey().fields
	if fields.has(key) and layer in fields[key]:
		var tile := ResourceLoader.load(BASE + key + ".res", "", ResourceLoader.CACHE_MODE_IGNORE)
		STAMP.stamp_map(map, tile, layer)
	SHORES.published(map, key, layer)

static func apply(data: Object, cells: Array, half: bool) -> int:
	var fields: Dictionary = survey().fields
	var flags := 0
	for cell: Vector2i in cells:
		var key := "%d_%d_%d" % [2 if half else 1, cell.x, cell.y]
		if fields.has(key):
			flags |= STAMP.stamp_region(data.get_region(cell), BASE + key + ".res")
		flags |= SHORES.apply(data, cell, key)
	return flags
