extends RefCounted
## Published sculpt heights and biome control bits share a one-byte coverage mask.
## Older extensions and other image formats use the original per-pixel path.
const PARALLEL_OVERLAYS := true
static var _native := PARALLEL_OVERLAYS and ClassDB.class_exists(&"PonyTerrainOverlay") and ClassDB.class_has_method(&"PonyTerrainOverlay", &"apply") and not ("--terrain-overlays=script" in OS.get_cmdline_user_args())
static var peak_threads := 0

static func apply(map: Image, bytes: PackedByteArray, coverage: Image, bounds: Rect2i, painted: Image = null) -> bool:
	if _native:
		var threads: int = ClassDB.class_call_static(&"PonyTerrainOverlay", &"apply", map, bytes, coverage, bounds, painted)
		if threads > 0:
			peak_threads = maxi(peak_threads, threads)
			return true
	var saved := Image.create_from_data(map.get_width(), map.get_height(), false, Image.FORMAT_RF, bytes)
	for y in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			if coverage.get_pixel(x, y).r <= 0: continue
			var pixel := saved.get_pixel(x, y)
			if painted != null:
				if not is_finite(pixel.r): return false
				painted.set_pixel(x, y, Color.WHITE)
			map.set_pixel(x, y, pixel)
	return true

## Sparse, surveyed changes to the loaded terrain. Each image has a separate
## alpha mask so raw RF control words and exact height values survive unchanged.
static func stamp_map(map: Image, tile: Resource, layer: String) -> void:
	for patch: Image in tile.get_meta(layer):
		map.blit_rect_mask(patch, patch.get_meta("mask"), Rect2i(Vector2i.ZERO, patch.get_size()), patch.get_meta("offset"))


static func stamp_region(region: Object, path: String) -> int:
	if region == null: return 0
	var tile := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	if tile == null: return 0
	var flags := 0
	if tile.has_meta("height"):
		var height: Image = region.get_height_map()
		stamp_map(height, tile, "height")
		region.set_height_map(height)
		flags |= 1
	if tile.has_meta("control"):
		var control: Image = region.get_control_map()
		stamp_map(control, tile, "control")
		region.set_control_map(control)
		flags |= 2
	region.set_edited(true)
	return flags

