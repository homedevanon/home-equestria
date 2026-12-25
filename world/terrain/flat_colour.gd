extends RefCounted
## Each ground region carries a colour map of 1024 x 1024 texels with its smaller copies, 5.3 MB. All 288 hold one plain
## white (checked byte by byte, 24 December 2026): 1.5 GB of main memory and 1.5 GB on the card for one colour. While every
## resident map is plain, the regions share one picture, the card keeps one texel and the ground shader takes the colour
## itself. A painted map brings the full maps back. Whole world: drop(). Tiers with a ground window: share(), then shrink().
const TRY := preload("res://world/perf/try_switch.gd")
const QUEST := preload("res://world/performance/quest_profile.gd")
const FLAG := "flat_colour"
const READS := ["textureLod(_color_maps, region_uv, region_mip)", "texelFetch(_color_maps, index[0], 0)", "texelFetch(_color_maps, index[1], 0)",
	"texelFetch(_color_maps, index[2], 0)", "texelFetch(_color_maps, index[3], 0)", "textureLod(_color_maps, q_ruv, max(log2(scale * _vertex_density), 0.0))"]
const HEAD := "varying vec3 v_vertex;"
const SIDE := 64   # the smaller copy that is compared: 16 m a texel
static var small := false   # the card holds one texel in place of the maps
static var _one: Image
static var _plain: PackedByteArray

## The ground shader with a switch for the plain colour, off until the maps were looked at.
static func edit(source: String) -> String:
	if source.contains(FLAG) or source.count(HEAD) != 1: return source
	var known := 0
	for read: String in READS: known += source.count(read)
	if known == 0 or known != source.count("(_color_maps,"): return source   # another reader: leave it alone
	# 127 of 255 as stored, not the .5 of an empty place.
	for read: String in READS: source = source.replace(read, "(flat_colour ? vec4(1.0, 1.0, 1.0, 127.0 / 255.0) : %s)" % read)
	return source.replace(HEAD, "uniform bool flat_colour = false;\n" + HEAD)

## Puts the switch into the ground shader the terrain wears now. Before the maps are looked at.
static func wear(terrain: Object) -> void:
	if QUEST.active() or RenderingServer.get_current_rendering_method() != "forward_plus" or TRY.off("flat_colour"): return
	var old: Shader = terrain.material.shader_override
	if old == null or not terrain.has_meta(&"gaea_paint"): return
	var code := edit(old.code)
	if code == old.code: return
	var shader := Shader.new()
	shader.code = code
	terrain.material.shader_override = shader

static func _ready_for(terrain: Object) -> bool:
	var shader: Shader = terrain.material.shader_override
	return shader != null and shader.code.contains("uniform bool " + FLAG)

## Give these regions the shared picture. False when one of them, or one that was there before, is painted.
static func share(terrain: Object, cells: Array) -> bool:
	if not _ready_for(terrain): return false
	var data: Object = terrain.data
	for cell: Vector2i in cells:
		var region: Object = data.get_region(cell)
		if region == null: continue
		var map: Image = region.get_color_map()
		if map == _one or not _is_plain(map): continue
		if _one == null or _one.get_size() != map.get_size(): _one = map
		else:
			var edited: bool = region.is_edited()
			region.set_color_map(_one)
			if region.is_edited() != edited: region.set_edited(edited)
	for region: Object in data.get_regions_all().values():
		if region != null and not region.is_deleted() and region.get_color_map() != _one: return false
	return _one != null

## After the plugin made its textures: one texel in place of the plain maps, or the maps when `plain` is false.
static func shrink(terrain: Object, plain := true) -> void:
	var id: RID = terrain.data.get_color_maps_rid()
	small = plain and id.is_valid() and _ready_for(terrain)
	if small and RenderingServer.get_rendering_device() != null:
		var layers: Array[Image] = [Image.create_from_data(1, 1, false, Image.FORMAT_RGBA8, PackedByteArray([255, 255, 255, 127]))]
		RenderingServer.texture_replace(id, RenderingServer.texture_2d_layered_create(layers, RenderingServer.TEXTURE_LAYERED_2D_ARRAY))
	if _ready_for(terrain): terrain.material.set_shader_param(FLAG, small)

## Call it when the whole world is resident and its textures were made. True when the memory was given back.
static func drop(terrain: Object) -> bool:
	var data: Object = terrain.data
	var sheet: Array = data.get_color_maps()
	var plain: bool = not sheet.is_empty() and sheet.size() == data.get_region_count() and not sheet.is_read_only() and is_same(sheet, data.get_color_maps()) \
		and share(terrain, data.get_region_locations())
	if plain:
		for i: int in sheet.size(): sheet[i] = _one   # the plugin's own list holds the old pictures too
	shrink(terrain, plain)
	return small

static func _is_plain(map: Image) -> bool:
	if map == null or map.get_format() != Image.FORMAT_RGBA8 or not map.has_mipmaps() or map.get_width() < SIDE or map.get_width() != map.get_height(): return false
	if _plain.is_empty():
		var texels := PackedInt32Array()
		texels.resize(SIDE * SIDE)
		texels.fill(0x7fffffff)
		_plain = texels.to_byte_array()
	var level := 0
	while map.get_width() >> level > SIDE: level += 1
	var at := map.get_mipmap_offset(level)
	return map.get_data().slice(at, at + _plain.size()) == _plain
