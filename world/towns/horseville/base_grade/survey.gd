extends RefCounted
## The optional unbundled town and the rebuilt town have different streets.
## Restore the 42 original buildings, market terraces, fair and balloon hill.
## No per-frame work or terrain writes to a world, mod or source file.
const TOWN := "res://world/towns/horseville/layout.json"
const MAP := "res://world/terrain/sculpt/index.json"
const TILES := "res://world/towns/horseville/base_grade/"
const FIELD := preload("res://world/terrain/terrain_overlay.gd")
const LAYOUT := "15147dd611a852022a90bd37d046dff0"
const PUBLISHED := "95c1818d079a1a06e6fff0e8d8d7494f"
static var _layout := ""


static func matches() -> bool:
	if _layout.is_empty():
		_layout = "yes" if FileAccess.get_md5(TOWN) == LAYOUT and FileAccess.get_md5(MAP) == PUBLISHED else "no"
	return _layout == "yes"


static func revision() -> String:
	return ":base-streets:3" if matches() else ""


static func published(map: Image, cell: Vector2i) -> void:
	if cell.y != -1 or cell.x not in [-1,0] or not matches(): return
	var tile := ResourceLoader.load(TILES + "1_%d_-1.res" % cell.x, "", ResourceLoader.CACHE_MODE_IGNORE)
	if tile != null: FIELD.stamp_map(map, tile, "height")


## The 2 m tier has its sculpt pre-baked. Include prefetched pages too.
static func reduced(data: Object, cells: Array, half: bool) -> int:
	if not half or not matches(): return 0
	var flags := 0
	for cell: Vector2i in cells:
		if cell.y != -1 or cell.x not in [-1,0]: continue
		flags |= FIELD.stamp_region(data.get_region(cell), TILES + "2_%d_-1.res" % cell.x)
	return flags
