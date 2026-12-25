extends RefCounted
## Mount Canter is a local height stamp, applied before the published sculpt
## and before collision. No game save or source Terrain3D resource is written.
const DIR := "res://world/cantertown/ground/"
const EXTENT := Rect2i(-1,-4,4,3)
const ORIGIN := Vector3(303,805,-2570)
const YAW := -.06991045181129016

static func apply(data: Object, cells: Array, half_res: bool) -> int:
	var changed := 0
	for cell: Vector2i in cells:
		if not EXTENT.has_point(cell): continue
		var region: Object = data.get_region(cell)
		if region == null: continue
		var tile := DIR + "%d_%d.res" % [cell.x,cell.y]
		var source: Image = ResourceLoader.load(tile,"",ResourceLoader.CACHE_MODE_IGNORE)
		if source == null:
			push_error("Missing Mount Canter height field "+tile)
			continue
		var coverage: Image = source.get_meta("mask")
		var height: Image = region.get_height_map()
		if half_res:
			source.resize(512,512,Image.INTERPOLATE_BILINEAR)
			# Even one edited corner contributes to the resampled height.
			coverage.resize(512,512,Image.INTERPOLATE_BILINEAR)
		assert(height.get_size() == source.get_size() and height.get_format()==Image.FORMAT_RF)
		height.blit_rect_mask(source,coverage,Rect2i(Vector2i.ZERO,source.get_size()),Vector2i.ZERO)
		region.set_height_map(height)
		region.set_edited(true)
		changed += 1
	return changed

static func horizon(target: Image, config: Dictionary) -> void:
	# Each vertex in the far Gaea field is 8 m from its neighbour.
	if int(config.cell)!=8: return
	var start := (EXTENT.position*1024 - Vector2i(config.bounds[0],config.bounds[1])) / 8
	var source: Image = load(DIR+"horizon.res")
	target.blit_rect_mask(source,source.get_meta("mask"),Rect2i(Vector2i.ZERO,source.get_size()),start)

static func revision() -> String:
	# Keep navigation cache keys sensitive to replacement tiles.
	var version := FileAccess.get_md5("res://world/cantertown/ground.gd")
	for z in range(EXTENT.position.y,EXTENT.end.y):
		for x in range(EXTENT.position.x,EXTENT.end.x):
			version += str(FileAccess.get_modified_time(DIR+"%d_%d.res" % [x,z])) + "/"
	for file in ["plots.json","supports.scn"]:
		version += str(FileAccess.get_modified_time("res://world/cantertown/"+file)) + "/"
	# Pack timestamps can be shared. Every imported landmark carries its own
	# collision fingerprint in this short index, including the maze walls.
	version += FileAccess.get_md5("res://world/cantertown/civic/index.json")
	# The indoor survey is stamped with the baked wall and fixture hashes.
	if FileAccess.file_exists("res://world/cantertown/venues/index.json"):
		version += FileAccess.get_md5("res://world/cantertown/venues/index.json")
	return ":mount-canter:"+version.sha256_text()
