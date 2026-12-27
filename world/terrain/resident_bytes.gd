extends RefCounted
## Whole-world presets load hundreds of 4 MiB RF planes. Reuse identical
## bytes after the overlays finish. Each region keeps its own Image and
## any write detaches the shared bytes through Godot's copy-on-write.
const TRY := preload("res://world/perf/try_switch.gd")
const OWNER := &"PonyTerrainOverlay"
const SHARE := &"share_image_bytes"

## Only for newly installed regions, on the same thread that submits maps.
## No callbacks or awaits while inspecting images. Do not scan or change an
## existing live window when a preset expands the coverage.
static func share(data: Object, installed: Array) -> void:
	if installed.size() < 2 or Engine.is_editor_hint(): return
	if OS.get_thread_caller_id() != OS.get_main_thread_id() or not RenderingServer.is_on_render_thread(): return
	if TRY.off("field_memory") or "--terrain-overlays=script" in OS.get_cmdline_user_args(): return
	if not ClassDB.class_exists(OWNER) or not ClassDB.class_has_method(OWNER, SHARE): return
	if not data.is_class(&"Terrain3DData"): return
	var total: int = data.get_region_count()
	var heights: Array = data.get_height_maps()
	var controls: Array = data.get_control_maps()
	if total < installed.size() or heights.size() != total or controls.size() != total: return
	var height_planes: Array[Image] = []
	var control_planes: Array[Image] = []
	for cell: Vector2i in installed:
		var id: int = data.get_region_id(cell)
		if id < 0 or id >= total: return
		var region: Object = data.get_region(cell)
		if region == null or region.is_deleted(): return
		var side: int = region.get_region_size()
		if side != 512 and side != 1024: continue
		var height: Image = region.get_height_map()
		var control: Image = region.get_control_map()
		# A replacement image may differ from the plugin's earlier bank.
		# Leave an older snapshot and the replacement entirely alone.
		if height == heights[id] and _eligible(height, side): height_planes.append(height)
		if control == controls[id] and _eligible(control, side): control_planes.append(control)
	if height_planes.size() > 1: ClassDB.class_call_static(OWNER, SHARE, height_planes, true)
	if control_planes.size() > 1: ClassDB.class_call_static(OWNER, SHARE, control_planes, true)

static func _eligible(image: Image, side: int) -> bool:
	return image != null and image.get_format() == Image.FORMAT_RF and not image.has_mipmaps() \
			and image.get_size() == Vector2i(side, side) and image.get_script() == null
