extends RefCounted
## Paired with the river survey in world/water/rivers.json. Source regions
## stay unmodified. All resident, streamed, photo and physics readers use the
## same sparse corrections. No tile state or per-frame work is retained.
const BASE := "res://world/terrain/streams/"
const INDEX := BASE + "index.json"
static var _index: Dictionary = {}

static func survey() -> Dictionary:
	if _index.is_empty():
		_index = JSON.parse_string(FileAccess.get_file_as_string(INDEX))
	return _index

static func revision() -> String:
	return ":streams:" + str(survey().version) + ":" + FileAccess.get_md5("res://world/water/rivers.json")

static func _blit(map: Image, tile: Resource, layer: String) -> void:
	for patch: Image in tile.get_meta(layer):
		map.blit_rect_mask(patch, patch.get_meta("mask"), Rect2i(Vector2i.ZERO, patch.get_size()), patch.get_meta("offset"))

## The far mesh and the terrain material used to see cliff outlines from
## the pre-sculpt terrain. Apply the survey once to both 8 m inputs.
static func horizon(map: Image, layer: String) -> void:
	if not survey().fields.has("horizon"): return
	var tile: Resource = load(BASE + "horizon.res")
	_blit(map, tile, layer)

## A published sculpt or paint tile can replace the whole underlying image.
## Restore the matching field immediately before that tile's normal upload.
## The editor's working layer then remains free to change these pixels.
static func published(map: Image, cell: Vector2i, layer: String) -> void:
	var key := "1_%d_%d" % [cell.x, cell.y]
	var fields: Dictionary = survey().fields
	if not fields.has(key) or not layer in fields[key]: return
	var tile := ResourceLoader.load(BASE + key + ".res", "", ResourceLoader.CACHE_MODE_IGNORE)
	_blit(map, tile, layer)

static func apply(data: Object, cells: Array, half: bool) -> int:
	var fields: Dictionary = survey().fields
	var flags := 0
	for cell: Vector2i in cells:
		var key := "%d_%d_%d" % [2 if half else 1, cell.x, cell.y]
		if not fields.has(key): continue
		var region: Object = data.get_region(cell)
		if region == null: continue
		var tile := ResourceLoader.load(BASE + key + ".res", "", ResourceLoader.CACHE_MODE_IGNORE)
		if tile.has_meta("height"):
			var height: Image = region.get_height_map()
			_blit(height, tile, "height")
			region.set_height_map(height)
			flags |= 1
		if tile.has_meta("control"):
			var control: Image = region.get_control_map()
			_blit(control, tile, "control")
			region.set_control_map(control)
			flags |= 2
		region.set_edited(true)
	return flags
