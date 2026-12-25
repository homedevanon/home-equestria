extends Node
## Typesets the pages of the physical books (dev 2026-09-26: "the book should literally open up,
## per page, and have the text, on the page"). One offscreen SubViewport lays out a page
## (paper, fonts and size from Settings > Reading) and bakes it into a texture; books paste those
## textures on their paper. Pages are made one per frame, on request, and cached.
##
## A book is a stream of pages: 0 is the title page (cover art, title, author, credit), then every
## chapter's pages in order. An open book shows page n on the left and n + 1 on the right, n even.

signal page_ready(book_id: int, n: int)
const LIBRARY := preload("res://world/books/book_library.gd")
const SHUTDOWN := preload("res://world/shutdown_waits.gd")
const NAMES := preload("res://world/names/names.gd")
## The page's shape (open_book.gd W:H) at a resolution sharp at reading distance in a headset.
const PAGE_PX := Vector2i(932, 1080)
## Match the printed em to the visible height of the spread in the hand.
const SIZE_SCALE := 1080.0 / 750.0
const MARGIN := 58.0
const HEADER := 62.0
const FOOTER := 64.0
const CACHE_PAGES := 16
const PAPERS := {
	"white": {"paper": Color("fbfaf6"), "ink": Color("100e14"), "soft": Color("523b32")},
	"cream": {"paper": Color("f4ecd8"), "ink": Color("161019"), "soft": Color("543b2c")},
	"sepia": {"paper": Color("e8d5ae"), "ink": Color("160e0c"), "soft": Color("543319")},
	"grey": {"paper": Color("d8d8d4"), "ink": Color("10111a"), "soft": Color("373843")},
	"night": {"paper": Color("171620"), "ink": Color("fff1d0"), "soft": Color("dfcea2")},
}
const FONTS := {
	# The show's lettering as an option only: book pages keep a normal reading font by default
	# (dev 2026-09-30: "book need normal text for reading"). One weight: italics slant it,
	# bold emboldens it (_font below).
	"celeste": ["res://world/ui/fonts/CelestiaMediumRedux.ttf", "res://world/ui/fonts/CelestiaMediumRedux.ttf", ""],
	"literata": ["res://world/books/fonts/Literata.ttf", "res://world/books/fonts/Literata-Italic.ttf", ""],
	"atkinson": ["res://world/books/fonts/AtkinsonHyperlegible-Regular.ttf", "res://world/books/fonts/AtkinsonHyperlegible-Italic.ttf", "res://world/books/fonts/AtkinsonHyperlegible-Bold.ttf"],
	"dyslexic": ["res://world/books/fonts/OpenDyslexic-Regular.otf", "res://world/books/fonts/OpenDyslexic-Italic.otf", "res://world/books/fonts/OpenDyslexic-Bold.otf"],
}

var viewport: SubViewport
var _paper: ColorRect
var _gutter: TextureRect
var _clip: Control
var _body: RichTextLabel
var _header: Label
var _footer: Label
var _title: Control
var _book := -1
var _meta := {}
var _doc := {}
var _layouts := {}         # chapter -> {"starts": [line], "heights": [px]}
var _counts := PackedInt32Array()
var _counts_path := ""
var _counts_dirty := false
var _laid_chapter := -2    # chapter whose text is in the label now
var _queue: Array = []     # [book id, page]
var _cache := {}           # "style|book|page" -> Texture2D
var _order: Array = []
var _busy := false
var _rendering := ""
var _edition := -1
var _readers := {}
var _fonts := {}

# A stand can be in another room or town. Share one low-rate check across
# unopened displays. Don't pull a whole chapter through the text renderer
# on a flyover. Prioritise real readers and a single nearby stand at a time.
const STAND_DISTANCE := 3.25
var _stands: Array[Node3D] = []
var _stand_poll: Timer
var _stand_candidate: Node3D

func wait_for_view(stand: Node3D) -> void:
	if not is_instance_valid(_stand_poll):
		_stand_poll=Timer.new()
		_stand_poll.wait_time=.25
		_stand_poll.process_callback=Timer.TIMER_PROCESS_PHYSICS
		_stand_poll.timeout.connect(_near_stand)
		add_child(_stand_poll)
	if not _stands.has(stand): _stands.append(stand)
	if _stand_poll.is_stopped(): _stand_poll.start()

func forget_stand(stand: Node3D) -> void:
	_stands.erase(stand)
	if _stand_candidate==stand: _stand_candidate=null
	if _stands.is_empty() and is_instance_valid(_stand_poll): _stand_poll.stop()

func _near_stand() -> void:
	if _busy or not _queue.is_empty(): return
	var camera := preload("res://world/player_view.gd").camera(self)
	if not is_instance_valid(camera):
		_stand_candidate=null
		return
	var nearest: Node3D
	var best := STAND_DISTANCE*STAND_DISTANCE
	for item: Node3D in _stands:
		if not is_instance_valid(item) or item.is_queued_for_deletion() or not item.is_visible_in_tree(): continue
		var d := item.global_position.distance_squared_to(camera.global_position)
		if d<best and camera.is_position_in_frustum(item.global_position):
			best=d
			nearest=item
	if nearest==null or nearest!=_stand_candidate:
		_stand_candidate=nearest
		return
	var at:=nearest.global_position
	var space:=nearest.get_world_3d().direct_space_state
	var ray:=PhysicsRayQueryParameters3D.create(camera.global_position,at,1)
	var hit:=space.intersect_ray(ray)
	if not hit.is_empty() and (hit.position as Vector3).distance_squared_to(at)>.09: return
	forget_stand(nearest)
	nearest.print_pages()


## The one typesetter, made on first use under the scene root.
static func get_instance(tree: SceneTree) -> Node:
	var existing := tree.root.get_node_or_null("BookTypesetter")
	if existing != null: return existing
	var made: Node = load("res://world/books/book_typesetter.gd").new()
	made.name = "BookTypesetter"
	tree.root.add_child(made)
	return made

func _ready() -> void:
	set_process(false)
	viewport = SubViewport.new()
	viewport.size = PAGE_PX
	viewport.disable_3d = true
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	_paper = ColorRect.new()
	_paper.size = Vector2(PAGE_PX)
	viewport.add_child(_paper)
	# A shallow shadow at the sewn fold, behind the ink. The flat text
	# surface keeps a line of print in focus all the way across the page.
	_gutter = TextureRect.new()
	var wash := GradientTexture2D.new()
	wash.width = 128
	wash.height = 1
	wash.gradient = Gradient.new()
	wash.gradient.offsets = PackedFloat32Array([0., .17, .55, 1.])
	wash.gradient.colors = PackedColorArray([Color(.17,.09,.08,.31), Color(.2,.11,.09,.13), Color(.28,.17,.12,.035), Color(.36,.21,.12,0.)])
	_gutter.texture = wash
	_gutter.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_gutter.size = Vector2(115, PAGE_PX.y)
	viewport.add_child(_gutter)
	_clip = Control.new()
	_clip.clip_contents = true
	_clip.position = Vector2(MARGIN, HEADER)
	_clip.size = Vector2(PAGE_PX.x - MARGIN * 2, _page_height())
	viewport.add_child(_clip)
	_body = RichTextLabel.new()
	_body.bbcode_enabled = true
	_body.scroll_active = false
	_body.fit_content = true
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.size = Vector2(_clip.size.x, 10)
	_body.custom_minimum_size.x = _clip.size.x
	_clip.add_child(_body)
	_header = _label(Vector2(MARGIN, 16), Vector2(PAGE_PX.x - MARGIN * 2, 42), 26)
	_footer = _label(Vector2(MARGIN, PAGE_PX.y - FOOTER + 10), Vector2(PAGE_PX.x - MARGIN * 2, 42), 26)
	_title = Control.new()
	_title.size = Vector2(PAGE_PX)
	viewport.add_child(_title)
	var settings := get_node_or_null("/root/Settings")
	if settings != null: settings.changed.connect(func(key: String):
		if key.begins_with("reading/"): _restyle())
	_restyle()

func _page_height() -> float: return PAGE_PX.y - HEADER - FOOTER

# --- the page stream -----------------------------------------------------------------------

func use_book(id: int) -> bool:
	if id == _book and _edition == LIBRARY.revision: return not _doc.get("chapters", []).is_empty()
	_store_counts()
	_book = id
	_meta = LIBRARY.book(id)
	_edition = LIBRARY.revision
	_doc = LIBRARY.text(id)
	_load_counts()
	_layouts.clear()
	_laid_chapter = -2
	return not _doc.is_empty() and not _doc.get("chapters", []).is_empty()

# Only keep page counts for previous chapters. The printed surfaces stay
# in the bounded texture cache. A missing index simply rebuilds on demand.
func _load_counts() -> void:
	_counts = PackedInt32Array()
	_counts.resize(chapter_count())
	_counts_path = ""
	if chapter_count()<2: return
	var key := "%s %s %s %s %s" % [_doc.hash(),_setting("reading/font","literata"),_size(),PAGE_PX,Engine.get_version_info().hex]
	_counts_path = "user://book-layout-cache/%d-%s.bin" % [_book,key.sha256_text().left(16)]
	if not FileAccess.file_exists(_counts_path): return
	var file := FileAccess.open(_counts_path,FileAccess.READ)
	if not file or file.get_length()!=_counts.size()*4+32: return
	var data := file.get_buffer(_counts.size()*4)
	if data.hex_encode().sha256_buffer()!=file.get_buffer(32): return
	_counts = data.to_int32_array()

func _store_counts() -> void:
	if not _counts_dirty: return
	_counts_dirty = false
	if _counts_path.is_empty(): return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_counts_path.get_base_dir()))
	var out := FileAccess.open(_counts_path,FileAccess.WRITE)
	if out:
		var data := _counts.to_byte_array()
		out.store_buffer(data)
		out.store_buffer(data.hex_encode().sha256_buffer())
		out.close()

func _count(c: int) -> int:
	if _counts[c]>0: return _counts[c]
	return _layout(c).starts.size()

func _exit_tree() -> void: _store_counts()

## (chapter, page) of page n in the current book: chapter -1 = title page, -2 = past the end.
func locate(n: int) -> Vector2i:
	if n <= 0: return Vector2i(-1, 0)
	var rest := n - 1
	for c in _doc.get("chapters", []).size():
		var count := _count(c)
		if rest < count: return Vector2i(c, rest)
		rest -= count
	return Vector2i(-2, 0)

## The page stream index of chapter c's first page.
func chapter_start(c: int) -> int:
	var n := 1
	for i in mini(c, _doc.get("chapters", []).size()):
		n += _count(i)
	return n

func chapter_count() -> int: return _doc.get("chapters", []).size()

## Preserve a point in the chapter as well as the legacy even page number.
## Pagination changes with reading settings, the text itself stays the same.
func bookmark(id: int, page: int) -> Dictionary:
	if page == 0 or not use_book(id): return {}
	var pos := locate(page)
	if pos.x < 0: return {}
	var layout := _layout(pos.x)
	return {"chapter":pos.x, "at":float(layout.offsets[pos.y]) / maxi(1, int(layout.characters))}

func resume_page(id: int, saved: Dictionary) -> int:
	if not use_book(id): return 0
	var page := maxi(0, int(saved.get("page", 0)))
	if saved.has("chapter") and saved.has("at"):
		var c := clampi(int(saved.chapter), 0, chapter_count() - 1)
		var layout := _layout(c)
		var offset := roundi(clampf(float(saved.at), 0., 1.) * int(layout.characters))
		page = chapter_start(c)
		for start: int in layout.offsets.slice(1):
			if start > offset: break
			page += 1
	elif locate(page).x == -2:
		page = maxi(0, chapter_start(chapter_count()) - 1)
	return page - page % 2

func retain(id: int) -> void:
	_readers[id] = int(_readers.get(id, 0)) + 1

func release(id: int) -> void:
	if int(_readers.get(id, 0)) > 1:
		_readers[id] -= 1
		return
	_readers.erase(id)
	for j in range(_queue.size() - 1, -1, -1):
		if _queue[j][0] == id: _queue.remove_at(j)
	if _queue.is_empty(): set_process(false)

## The page's texture, or null while it is being made (page_ready tells when).
func texture(book: int, n: int) -> Texture2D:
	var key := _key(book, n)
	if _cache.has(key): return _cache[key]
	request(book, n)
	return null

func request(book: int, n: int) -> void:
	if n < 0 or DisplayServer.get_name() == "headless": return
	var key := _key(book, n)
	if key == _rendering or _cache.has(key): return
	for q: Array in _queue:
		if q[0] == book and q[1] == n: return
	_queue.append([book, n])
	set_process(true)

func _key(book: int, n: int) -> String: return "%d|%s|%d|%d" % [LIBRARY.revision, _style_key(), book, n]

func _style_key() -> String:
	return "%s/%s/%d" % [_setting("reading/paper", "cream"), _setting("reading/font", "literata"), _size()]

func _process(_delta: float) -> void:
	if _busy or _queue.is_empty(): return
	var job: Array = _queue.pop_front()
	_busy = true
	_rendering = _key(int(job[0]), int(job[1]))
	await _render(int(job[0]), int(job[1]))
	_rendering = ""
	_busy = false
	if _queue.is_empty(): set_process(false)

func _render(book: int, n: int) -> void:
	if not use_book(book): return
	var at := locate(n)
	if at.x == -2 and (n % 2 == 0 or locate(n - 1).x < 0): return
	var colours: Dictionary = PAPERS.get(_setting("reading/paper", "cream"), PAPERS.cream)
	_gutter.flip_h = n % 2 == 0
	_gutter.position.x = PAGE_PX.x - _gutter.size.x if _gutter.flip_h else 0.
	_title.visible = at.x == -1
	_clip.visible = at.x >= 0
	_header.text = ""
	_footer.text = ""
	if at.x == -1:
		_build_title(colours)
	elif at.x >= 0:
		_show_chapter_page(at.x, at.y)
		if at.y > 0:
			_header.text = str(_meta.get("title", "")) if n % 2 == 0 else str(_doc.chapters[at.x].get("title", ""))
		_footer.text = str(n)
	else:
		_header.text = "The End"
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	if not await SHUTDOWN.rendered_frame(self): return
	if _key(book, n) != _rendering: return
	var image := viewport.get_texture().get_image()
	if image == null: return
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	texture.set_meta("title_leaf",at.x==-1)
	texture.set_meta("reverse_ink",colours.ink.get_luminance()>colours.paper.get_luminance())
	var key := _key(book, n)
	_cache[key] = texture
	_order.append(key)
	while _order.size() > CACHE_PAGES: _cache.erase(_order.pop_front())
	page_ready.emit(book, n)

# --- layout --------------------------------------------------------------------------------

func _chapter_text(c: int) -> String:
	var ch: Dictionary = _doc.chapters[c]
	var parts := PackedStringArray()
	parts.append("[center][font_size=%d]%s[/font_size][/center]" % [int(_size() * 1.35), str(ch.get("title", "")).replace("[", "[lb]")])
	parts.append("")
	for p: String in ch.get("paragraphs", []):
		parts.append(p)
		parts.append("")
	return "\n".join(parts)

func _set_chapter(c: int) -> void:
	if _laid_chapter == c: return
	_body.text = _chapter_text(c)
	_body.size.x = _clip.size.x
	_laid_chapter = c

## Page breaks fall before the first line whose bottom would pass the page.
func _layout(c: int) -> Dictionary:
	if _layouts.has(c): return _layouts[c]
	_set_chapter(c)
	var starts: Array[int] = [0]
	var heights: Array[float] = []
	var height := _page_height()
	var lines := _body.get_line_count()
	var content := _body.get_content_height()
	var start_y := 0.0
	for line in lines:
		var top := _body.get_line_offset(line)
		var bottom: float = _body.get_line_offset(line + 1) if line + 1 < lines else float(content)
		if bottom - start_y > height and line > starts[-1]:
			heights.append(top - start_y)
			starts.append(line)
			start_y = top
	heights.append(maxf(content - start_y, 1.0))
	var offsets: Array[int] = []
	for start: int in starts:
		offsets.append(_body.get_line_range(start).x if lines > 0 else 0)
	if not _counts_path.is_empty() and _counts[c]!=starts.size():
		_counts[c] = starts.size()
		if not _counts_dirty:
			_counts_dirty = true
			_store_counts.call_deferred()
	_layouts[c] = {"starts": starts, "heights": heights, "offsets":offsets, "characters":_body.get_total_character_count()}
	return _layouts[c]

## A reader can describe only the ink on a witnessed spread. Use the
## stored line breaks of this typesetting, including across chapters.
func passage(id: int, page: int, limit := 120) -> String:
	if not use_book(id) or page<0 or limit<=0: return ""
	var text := ""
	for i in [page,page+1]:
		var pos := locate(i)
		if pos.x<0: continue
		var layout := _layout(pos.x)
		_set_chapter(pos.x)
		var start: int = layout.offsets[pos.y]
		var stop: int = layout.offsets[pos.y+1] if pos.y+1<layout.offsets.size() else layout.characters
		text += _body.get_parsed_text().substr(start,maxi(0,stop-start)).strip_edges()+" "
		if text.length() >= limit: break
	return text.strip_edges().left(limit)

func _show_chapter_page(c: int, p: int) -> void:
	var layout := _layout(c)
	_set_chapter(c)
	p = clampi(p, 0, layout.starts.size() - 1)
	_body.position.y = -_body.get_line_offset(layout.starts[p])
	_clip.size.y = minf(layout.heights[p], _page_height())

func _build_title(colours: Dictionary) -> void:
	for child in _title.get_children():
		_title.remove_child(child)
		child.queue_free()
	var y := 57.0
	var art: Texture2D = LIBRARY.cover_texture(_book)
	if art != null:
		var frame := TextureRect.new()
		frame.texture = art
		frame.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		frame.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		frame.position = Vector2(MARGIN, y)
		frame.size = Vector2(PAGE_PX.x - MARGIN * 2, 340)
		_title.add_child(frame)
		y += 345
	else:
		var print := preload("res://world/books/jacket_art.gd").new()
		print.meta = _meta
		print.color = LIBRARY.cover_color(_book)
		print.plate_only = true
		print.scale = Vector2(.73,.73)
		print.position = Vector2(PAGE_PX.x * .5, y + 138) - Vector2(450,624) * print.scale
		_title.add_child(print)
		y += 291
	# Measured before the label shows it, so the display names go in first (world/names/names.gd).
	# The chapter pages need nothing: the body RichTextLabel lays out its own translated text.
	var heading := NAMES.rename_text(str(_meta.get("title", "")).strip_edges())
	var span := PAGE_PX.x - MARGIN * 2
	var font := _font(0)
	var size := 48
	var extent := font.get_multiline_string_size(heading,HORIZONTAL_ALIGNMENT_CENTER,span,size)
	while extent.y > 166 and size > 23:
		size -= 2
		extent = font.get_multiline_string_size(heading,HORIZONTAL_ALIGNMENT_CENTER,span,size)
	var height := minf(185.,extent.y + 16.)
	var title := _label(Vector2(MARGIN, y), Vector2(span, height), size, _title)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.text = heading
	title.add_theme_font_override("font", font)
	title.add_theme_color_override("font_color", colours.ink)
	y += height + 9.
	var by := _label(Vector2(MARGIN, y), Vector2(PAGE_PX.x - MARGIN * 2, 42), 30, _title)
	by.text = "by " + str(_meta.get("author", ""))
	by.add_theme_font_override("font", _font(1))
	by.add_theme_color_override("font_color", colours.ink)
	y += 66
	var blurb := RichTextLabel.new()
	blurb.bbcode_enabled = true
	blurb.scroll_active = false
	blurb.position = Vector2(MARGIN + 10, y)
	blurb.size = Vector2(PAGE_PX.x - MARGIN * 2 - 20, PAGE_PX.y - y - 200)
	blurb.add_theme_font_override("normal_font", _font(1))
	blurb.add_theme_font_size_override("normal_font_size", 27)
	blurb.add_theme_color_override("default_color", colours.ink)
	blurb.text = "[center]%s[/center]" % str(_meta.get("short", "")).replace("[", "[lb]")
	_title.add_child(blurb)
	var credit := _label(Vector2(MARGIN, PAGE_PX.y - 190), Vector2(PAGE_PX.x - MARGIN * 2, 168), 22, _title)
	credit.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	credit.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	credit.add_theme_font_override("font", _font(0))
	credit.add_theme_color_override("font_color", colours.soft.lerp(colours.ink,.4))
	# House books (book_library.gd HOUSE_LIBRARY) were written for the game and carry their own line.
	if _meta.has("credit"): credit.text = str(_meta.credit); return
	credit.text = "Written by %s. All rights belong to the author; cover art as shown on the story's page.\nRead, favourite and thank the author at\n%s\n%s words · rated %s · %s" % [
		str(_meta.get("author", "")), str(_meta.get("url", "")), _thousands(int(_meta.get("words", 0))),
		str(_meta.get("rating", "")).capitalize(), str(_meta.get("source", ""))]

# --- look ----------------------------------------------------------------------------------

func _restyle() -> void:
	_store_counts()
	_load_counts()
	_queue.clear()
	set_process(false)
	var colours: Dictionary = PAPERS.get(_setting("reading/paper", "cream"), PAPERS.cream)
	_paper.color = colours.paper
	var size_px := _size()
	_body.add_theme_font_override("normal_font", _font(0))
	_body.add_theme_font_override("italics_font", _font(1))
	_body.add_theme_font_override("bold_font", _font(2))
	_body.add_theme_font_override("bold_italics_font", _font(3))
	for slot in ["normal_font_size", "italics_font_size", "bold_font_size", "bold_italics_font_size"]:
		_body.add_theme_font_size_override(slot, size_px)
	_body.add_theme_color_override("default_color", colours.ink)
	_body.add_theme_constant_override("line_separation", int(size_px * 0.28))
	for l: Label in [_header, _footer]:
		l.add_theme_color_override("font_color", colours.soft)
		l.add_theme_font_override("font", _font(1))
	_layouts.clear()
	_laid_chapter = -2

func _setting(key: String, fallback: Variant) -> Variant:
	var settings := get_node_or_null("/root/Settings")
	return settings.get_value(key) if settings != null else fallback

func _size() -> int: return int(round(clampi(int(_setting("reading/size", 26)), 16, 44) * SIZE_SCALE))

func _font(style: int) -> Font:
	var family := str(_setting("reading/font", "literata"))
	var key := "%s_%d" % [family, style]
	if _fonts.has(key): return _fonts[key]
	var paths: Array = FONTS.get(family, FONTS.literata)
	var font: Font
	var wght := TextServerManager.get_primary_interface().name_to_tag("wght")
	match style:
		0:
			font = load(paths[0])
		1:
			font = load(paths[1])
			if family == "celeste":
				var slant := FontVariation.new(); slant.base_font = font
				slant.variation_transform = Transform2D(Vector2(1, 0), Vector2(0.22, 1), Vector2.ZERO); font = slant
		2:
			if str(paths[2]).is_empty():
				var v := FontVariation.new(); v.base_font = load(paths[0])
				if family == "celeste": v.variation_embolden = 0.6
				else: v.variation_opentype = {wght: 680}
				font = v
			else:
				font = load(paths[2])
		_:
			var v := FontVariation.new(); v.base_font = load(paths[1])
			if family == "literata": v.variation_opentype = {wght: 680}
			elif family == "celeste":
				v.variation_embolden = 0.6
				v.variation_transform = Transform2D(Vector2(1, 0), Vector2(0.22, 1), Vector2.ZERO)
			else: v.variation_embolden = 0.6
			font = v
	if family=="literata" and style<2:
		var reading := FontVariation.new()
		reading.base_font = font
		reading.variation_opentype = {wght:545}
		font = reading
	_fonts[key] = font
	return font

func _label(at: Vector2, extent: Vector2, font_size: int, parent: Node = null) -> Label:
	var l := Label.new()
	l.position = at
	l.size = extent
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.add_theme_font_size_override("font_size", font_size)
	(parent if parent != null else viewport).add_child(l)
	return l

static func _thousands(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out
