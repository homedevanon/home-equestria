extends RefCounted
## The catalogue contains IDs, not baked-in story art. Print only the editions
## seen in this session, once each, and release them with the last visible copy.
## One shared material per sheet lets MultiMesh draw several titles in one call.
const LIBRARY := preload("res://world/books/book_library.gd")
const COVER := preload("res://world/books/jacket_art.gd")
const INK := preload("res://world/books/binding.gdshader")
const SHUTDOWN := preload("res://world/shutdown_waits.gd")
const TRY := preload("res://world/perf/try_switch.gd")
const SHELF_SIZE := Vector2i(192,320)
const HAND_SIZE := Vector2i(768,864)
const SET_SIZE := 16
const SPINE_SIZE := Vector2i(40,320)
const SPINES_PER_SET := 64
const PRINT_RUN := 12
static var _queue: Array[Dictionary] = []
static var _running := false
static var _pool := {}
static var _packs := {}   # only a binding or a MultiMesh should keep a sheet alive
static var _next := {}
static var _painted := 0
static var _reading := 0   # prints on their way back from the card

## The binding shader reads RGB only. Keep hand jackets uncompressed. On shelves use the
## same codec in the editor and exports, and keep each layer in its sheet's initial format.
static func _ink(image: Image, packed: bool, opaque := false) -> Image:
	if packed and not opaque:
		# The native codec needs alpha 255 everywhere. Even 254 (opaque to detect_alpha)
		# would make one BC3 layer incompatible with its BC1 sheet.
		image.convert(Image.FORMAT_RGB8)
		image.convert(Image.FORMAT_RGBA8)
	image.generate_mipmaps()
	if packed:
		var compressed: Image = ClassDB.class_call_static("PonyTextureCodec","compress",image)
		if compressed != null and compressed.get_format() == Image.FORMAT_DXT1: return compressed
	return image

static func _paper(size: Vector2i, color: Color, packed: bool) -> Image:
	var img := Image.create(size.x,size.y,false,Image.FORMAT_RGBA8)
	img.fill(Color(color,1.0))
	return _ink(img,packed,true)

static func _sheet(size: Vector2i, layers: int) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = INK
	if DisplayServer.get_name() != "headless":
		var pages: Array[Image] = []
		pages.resize(layers)
		var packed := layers > 1 and not OS.has_feature("android") and not TRY.off("shelf_bc") \
			and RenderingServer.has_os_feature("s3tc") and ClassDB.class_exists("PonyTextureCodec")
		pages.fill(_paper(size,Color("573350"),packed))
		var atlas := Texture2DArray.new()
		var error := atlas.create_from_images(pages)
		assert(error == OK)
		material.set_shader_parameter("sheets",atlas)
	return material

static func binding(which: Variant, shelf: bool, tree: SceneTree, upright := false) -> ShaderMaterial:
	var id := LIBRARY.id_of(str(which)) if which is String else int(which)
	var meta := LIBRARY.book(id)
	var strip := shelf and upright and LIBRARY.expanded()
	var key := "%d:%d:%d:%d" % [LIBRARY.revision,id,int(shelf),int(strip)]
	if _pool.has(key):
		var existing := _pool[key].get_ref() as ShaderMaterial
		if existing != null: return existing
	var batch: ShaderMaterial
	var index := 0
	var size := SPINE_SIZE if strip else (SHELF_SIZE if shelf else HAND_SIZE)
	if shelf:
		var count := SPINES_PER_SET if strip else SET_SIZE
		index = _next.get(strip,count)
		if index < count: batch = _packs[strip].get_ref() as ShaderMaterial
		if batch == null:
			batch = _sheet(size,count)
			batch.set_shader_parameter("spine_only",strip)
			_packs[strip] = weakref(batch)
			index = 0
			for old: String in _pool.keys():
				if _pool[old].get_ref() == null: _pool.erase(old)
		_next[strip] = index + 1
	else:
		batch = _sheet(size,1)
	var material := ShaderMaterial.new()
	material.shader = INK
	material.set_shader_parameter("plate",float(index))
	material.set_shader_parameter("spine_only",strip)
	material.set_meta("press",batch)
	material.set_meta("title",str(meta.get("title","Missing story")))
	_pool[key] = weakref(material)
	if DisplayServer.get_name() == "headless": return material
	var sheets: Texture2DArray = batch.get_shader_parameter("sheets")
	material.set_shader_parameter("sheets",sheets)
	var color := LIBRARY.cover_color(id)
	sheets.update_layer(_paper(size,color,sheets.get_format() == Image.FORMAT_DXT1),index)
	var job := {"target":weakref(material), "id":id, "meta":meta, "color":color,
		"pitch":size, "index":index, "shelf":shelf, "strip":strip}
	if shelf: _queue.append(job)
	else: _queue.push_front(job)
	if not _running:
		_running = true
		tree.process_frame.connect(_print_next.bind(tree), CONNECT_ONE_SHOT)
	return material

static func pending() -> bool:
	return _running or not _queue.is_empty() or _reading > 0

static func _print_next(tree: SceneTree) -> void:
	while not _queue.is_empty():
		var job: Dictionary = _queue.pop_front()
		if job.target.get_ref() == null: continue
		# One small readback for a row of spines. Covers and held books stay
		# separate so a player opening a book jumps ahead of the shelves.
		var jobs: Array[Dictionary] = [job]
		while job.strip and jobs.size() < PRINT_RUN and not _queue.is_empty() and _queue[0].strip:
			var other: Dictionary = _queue.pop_front()
			if other.target.get_ref() != null: jobs.append(other)
		if not job.strip:
			if not await LIBRARY.fetch_cover(job.id, job.shelf, tree.root):
				_running = false
				_queue.clear()
				return
			if job.target.get_ref() == null: continue
		preload("res://world/debug/hitch_monitor.gd").mark("book print")
		var vp := SubViewport.new()
		vp.name = "BookPress"
		var pitch: Vector2i = job.pitch
		vp.size = Vector2i(pitch.x * jobs.size(),pitch.y)
		vp.disable_3d = true
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		for index in jobs.size():
			var source: Dictionary = jobs[index]
			var art := COVER.new()
			art.meta = source.meta
			art.color = source.color
			if source.strip:
				art.spine_only = true
				art.scale = Vector2(pitch) / Vector2(146,1024)
				art.position.x = index * pitch.x - 878. * art.scale.x
			else:
				art.picture = LIBRARY.shelf_cover_texture(source.id) if source.shelf else LIBRARY.cover_texture(source.id)
				art.scale = Vector2(pitch) / 1024.0
			vp.add_child(art)
		tree.root.add_child(vp)
		if not await SHUTDOWN.rendered_frame(vp):
			_running = false
			_queue.clear()
			if is_instance_valid(vp): vp.queue_free()
			return
		_bind(vp, jobs, pitch)   # not awaited: the next print starts while the card hands this one back

		if not _queue.is_empty():
			tree.process_frame.connect(_print_next.bind(tree), CONNECT_ONE_SHOT)
			return
		break
	_running = false

## Takes one finished print off the card and puts each piece in its place on the sheet. Asking for the picture and
## waiting for it stopped the frame until the card had finished all its work.
static func _bind(vp: SubViewport, jobs: Array[Dictionary], pitch: Vector2i) -> void:
	# The reader of the far ponies' pictures: false where the card cannot do it, then the old way.
	var reader: Variant = load("res://world/characters/hybrid_mare/pony_impostors.gd")
	var shot := [null, null]
	var left := [0]
	if reader._read_async(vp, shot, left):
		_reading += 1
		var frames := 0
		var here := true
		while here and int(left[0]) > 0 and frames < 30:
			frames += 1
			here = await SHUTDOWN.frame(vp)
		_reading -= 1
		if not here:
			if is_instance_valid(vp): vp.queue_free()
			return
	var image: Image = shot[1]
	if image == null: image = vp.get_texture().get_image()
	vp.queue_free()
	if image == null or image.is_empty(): return
	if image.get_format() != Image.FORMAT_RGBA8: image.convert(Image.FORMAT_RGBA8)
	for index in jobs.size():
		var piece: Dictionary = jobs[index]
		var material := piece.target.get_ref() as ShaderMaterial
		if material == null: continue
		var layer := image if jobs.size() == 1 else image.get_region(Rect2i(Vector2i(index * pitch.x,0),pitch))
		var sheets: Texture2DArray = material.get_shader_parameter("sheets")
		sheets.update_layer(_ink(layer,sheets.get_format() == Image.FORMAT_DXT1),piece.index)
		material.set_meta("printed",true)
		_painted += 1
