extends RefCounted
## A personal edition takes precedence over a bundled one with the same ID.
## Only the catalogue stays resident. Open a title or a jacket directly
## from its archive on demand, without extracting anything to the profile.
##
## Inventory ids are "book:<id>"; one id per story, so copies of the same story stack.

const DIR := "user://books/"
const STORIES := "res://world/books/editions/stories.zip"
const SHUTDOWN := preload("res://world/shutdown_waits.gd")
const JACKETS := "res://world/books/editions/jackets.zip"
static var _stories: ZIPReader
static var _jackets: ZIPReader
static var _edition_index := {}
const SAVE_FILE = preload("res://world/save_file.gd")
static var _state_path := ""
static var world_key := ""
## Stale hand callbacks from a retiring world cannot mark the new one.
static var reading_session := 0
static var _state := {"progress": {}, "shelves": {}}

# One write in flight, plus the current in-memory snapshot. A burst of
# wheel events needs only the last destination for each title.
class PageWrite:
	var task := -1
	var error := OK

	func run(path: String, doc: Dictionary, done: Callable) -> void:
		error = SAVE_FILE.write(path,doc)
		done.call_deferred(self)

static var _writer: PageWrite
static var _pending := false

## Texts/covers are shared content; reading and shelf ownership belong to one world.
static func open_world(directory: String) -> void:
	flush_pages()
	reading_session += 1
	world_key = directory.trim_suffix("/").get_file()
	_state_path = directory.path_join("books.json") if not directory.is_empty() else ""
	_state = {"progress": {}, "shelves": {}}
	if _state_path.is_empty(): return
	var checked := SAVE_FILE.read_checked(_state_path,0,func(doc: Variant) -> String:
		return "" if valid_state(doc) else "invalid book data")
	if not str(checked.message).is_empty(): push_warning(checked.message)
	if checked.doc is Dictionary:
		_state = {"progress":checked.doc.get("progress", {}), "shelves":checked.doc.get("shelves", {})}

static func snapshot() -> Dictionary:
	return _state.duplicate(true)

static func valid_state(value: Variant) -> bool:
	if not value is Dictionary or not value.get("progress", {}) is Dictionary or not value.get("shelves", {}) is Dictionary: return false
	for row: Variant in value.get("progress", {}).values():
		if not row is Dictionary: return false
		for key: String in row:
			if key not in ["page", "chapter", "at"]: return false
			var number: Variant = row[key]
			if not (number is float or number is int) or not is_finite(float(number)) or number < 0: return false
	for item: Variant in value.get("shelves", {}).values():
		if not (item is bool or item is String): return false
	return true

static func restore(value: Dictionary) -> bool:
	if not valid_state(value): return false
	# Recover any missing bookmarks from the checkpoint. A local reader
	# may have read on or deliberately gone back since the town was saved.
	# Loans, on the other hand, must match the checkpoint's inventory.
	var progress_by_title: Dictionary = value.get("progress", {}).duplicate(true)
	progress_by_title.merge(_state.progress,true)
	# An unsuccessful loan also rolls back here. Leave the other hand's
	# open reader alive until open_world actually switches sessions.
	return _publish({"progress":progress_by_title,"shelves":value.get("shelves",{}).duplicate(true)})

## Used after the whole-world writer commits a shelf and its matching
## borrower together. A failed mirror write may be retried, never mistaken
## for a second available copy in the live library.
static func publish_checkout(value: Dictionary) -> void:
	if not valid_state(value): return
	var next := {"progress":_state.progress,"shelves":value.shelves.duplicate(true)}
	if not _publish(next):
		_state = next
		_pending = true
		push_warning("Book checkout saved in the world. Will refresh the shelf file on the next write.")

static func _queue_pages() -> void:
	if _writer != null or not _pending: return
	_pending = false
	_writer = PageWrite.new()
	# No live state is ever read by the worker.
	var work := _writer.run.bind(_state_path,_state.duplicate(true),_page_complete)
	_writer.task = WorkerThreadPool.add_task(work,false,"Book position")

static func _join_writer() -> Error:
	if _writer == null: return OK
	WorkerThreadPool.wait_for_task_completion(_writer.task)
	var error := _writer.error
	_writer = null
	return error

static func _page_complete(job: PageWrite) -> void:
	# A handoff to a different world or a shelf operation may have
	# already joined this worker and published a newer snapshot.
	if job != _writer: return
	var result := _join_writer()
	if result != OK:
		push_warning("Could not save the reading position. Will retry on the next change.")
		_pending = true
		return
	_queue_pages()

static func flush_pages() -> void:
	var result := _join_writer()
	if _pending or result != OK:
		if SAVE_FILE.write(_state_path,_state) != OK:
			push_warning("Could not save the last reading position.")
		_pending = false

static func _publish(next: Dictionary) -> bool:
	# Shelf transfers are synchronous transactions. They include every
	# pending bookmark and cannot race an older write to the same file.
	var result := _join_writer()
	if not _state_path.is_empty() and SAVE_FILE.write(_state_path, next) != OK:
		_pending = _pending or result != OK
		return false
	_pending = false
	_state = next
	return true

const SCROLL_FIRST_ID := 1800000000
static var _scrolls: Array = []
static var _books: Array = []
static var _by_id := {}
static var _loaded_at: Array[int] = []
static var _sources := {}
static var _original_count := 0

## Additional collections are read-only siblings of the game profile. No world
## data lives under these paths. XDG_DATA_HOME also isolates them during tests.
static func collection(name: String) -> String:
	return OS.get_data_dir().path_join("home-equestria-library").path_join(name) + "/"
static var _check_after := 0
static var revision := 0
static var _texts := {}      # id -> book document (chapters), a few kept
static var _icons := {}

static func _load(force := false) -> void:
	# A title may be requested every hover tick and for several hundred
	# neighbouring spines on entry. Check the shared catalogue at most once
	# a second, and whenever a new shelf requests its stock.
	var now := Time.get_ticks_msec()
	if not force and now < _check_after: return
	_check_after = now + 1000
	var roots := [DIR,collection("fimfiction"),collection("scrolls")]
	var stamps: Array[int] = []
	for folder: String in roots:
		var path := folder + "library.json"
		stamps.append(FileAccess.get_modified_time(path) if FileAccess.file_exists(path) else 0)
	if stamps == _loaded_at: return
	_loaded_at = stamps
	revision += 1
	_covers.clear()
	_shelf_covers.clear()
	_texts.clear()
	_icons.clear()
	_books = []
	_scrolls = []
	_by_id = {}
	_sources = {}
	for index in roots.size():
		if stamps[index] != 0: _read_catalogue(roots[index],index==2)
		if index == 0: _original_count = _books.size()
	# Keep the original six at the same indices for legacy seeded slots.
	if _books.is_empty() and HOUSE_LIBRARY:
		_load_house()
		_books.append_array(_house)
		_original_count = _books.size()
	_read_editions()

static func _read_editions() -> void:
	if _edition_index.is_empty():
		_stories = ZIPReader.new()
		if _stories.open(STORIES) != OK:
			push_warning("[books] Could not open the bundled collection")
			return
		var doc: Variant = JSON.parse_string(_stories.read_file("library.json").get_string_from_utf8())
		if not doc is Dictionary or doc.get("version") != 1 or not doc.get("books") is Array or not doc.get("scrolls") is Array:
			push_warning("[books] Invalid bundled catalogue")
			return
		_edition_index = doc
	for section: String in ["books", "scrolls"]:
		var items := _scrolls if section == "scrolls" else _books
		for entry: Dictionary in _edition_index[section]:
			var id := int(entry.id)
			if _by_id.has(id): continue
			entry.id = id
			items.append(entry)
			_by_id[id] = entry
			_sources[id] = STORIES

static func _read_catalogue(folder: String, rolls: bool) -> void:
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(folder + "library.json"))
	if not doc is Dictionary or not doc.get("books") is Array: return
	for entry: Variant in doc.books:
		if not entry is Dictionary or not str(entry.get("id","")).is_valid_float(): continue
		var number := float(entry.id)
		if not is_finite(number) or number < 0 or number >= HOUSE_FIRST_ID or number != floorf(number): continue
		var id := int(number)
		if _by_id.has(id) or (rolls and (id<SCROLL_FIRST_ID or id>=1900000000)): continue
		var text_file := _below(folder,str(entry.get("text","text/%d.json" % id)))
		# A broken explicit import must not displace a readable bundled edition.
		# Legacy catalogues may also contain cover-only rows without a text key.
		if text_file.is_empty() or ((folder != DIR or entry.has("text")) and not FileAccess.file_exists(text_file)): continue
		entry.id = id
		entry.erase("house")
		if rolls:
			entry.kind = "scroll"
			_scrolls.append(entry)
		else:
			entry.erase("kind")
			_books.append(entry)
		_by_id[id] = entry
		_sources[id] = folder

static func scrolls() -> Array:
	_load()
	return _scrolls

static func is_scroll(which: Variant) -> bool:
	var id := id_of(which) if which is String else int(which)
	return id>=SCROLL_FIRST_ID and id<1900000000 and book(id).get("kind","")=="scroll"

## Keep the range of old random draws stable when additions are mounted.
static func original_count() -> int:
	return _original_count if _original_count > 0 else _books.size()

static func expanded() -> bool:
	return _books.size() > _original_count

## Refresh personal catalogue stamps when a shelf requests stock.
static func books() -> Array:
	_load(true)
	return _books

# --- the house library (thread 43711408, 2026-11-19) ------------------------------------------
## The six original books keep their own ID range. A borrowed original
## remains readable even after installing a personal collection.
const HOUSE_LIBRARY := true
const COPY_VALUE := 12
const BOUND_SIZE := Vector3(.28,.036,.32)
const HOUSE_FILE := "res://world/books/house_library.json"
const HOUSE_FIRST_ID := 1900000001
static var _house: Array = []
static var _house_by_id := {}
static var _house_texts := {}
static var _house_loaded := false

static func _load_house() -> void:
	if _house_loaded: return
	_house_loaded = true
	if not HOUSE_LIBRARY or not FileAccess.file_exists(HOUSE_FILE): return
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(HOUSE_FILE))
	if not doc is Dictionary: push_warning("[books] %s is not valid JSON" % HOUSE_FILE); return
	for entry: Variant in (doc as Dictionary).get("books", []):
		if not entry is Dictionary or not (entry as Dictionary).has("id"): continue
		var row: Dictionary = (entry as Dictionary).duplicate()
		var id := int(row.id)
		if id < HOUSE_FIRST_ID or _house_by_id.has(id): continue
		row.id = id
		row["house"] = true
		_house_texts[id] = {"id": id, "chapters": row.get("chapters", [])}
		row.erase("chapters")
		_house.append(row)
		_house_by_id[id] = row

## Market stock is drawn exclusively from the shipped archive. A private
## copy may have the same numeric ID. In that case local reading wins and
## this ID is withheld from commerce. Older purchases remain readable.
static func in_print(item: String) -> bool:
	if not item.begins_with("book:"):return false
	var id:=id_of(item)
	if id<0 or id>=HOUSE_FIRST_ID or item_id(id)!=item:return false
	_load()
	return _sources.get(id,"")==STORIES and _by_id.has(id)


static func public_editions(rolls:bool)->PackedStringArray:
	_load()
	var ids:=PackedStringArray()
	for row:Dictionary in _edition_index.get("scrolls" if rolls else "books",[]):
		var id:=int(row.id)
		if _sources.get(id,"")==STORIES and (row.get("kind","")=="scroll")==rolls:
			ids.append(item_id(id))
	return ids

static func item_id(id: int) -> String: return "book:%d" % id

static func id_of(item: String) -> int:
	if not item.begins_with("book:"): return -1
	var digits := item.substr(5)
	return int(digits) if digits.is_valid_int() else -1

## Metadata of a book by story id or item id ({} when unknown).
static func book(which: Variant) -> Dictionary:
	_load()
	var id: int = id_of(which) if which is String else int(which)
	if _by_id.has(id) or not HOUSE_LIBRARY or id < HOUSE_FIRST_ID: return _by_id.get(id, {})
	_load_house()
	return _house_by_id.get(id, {})

## The book's chapters: {"chapters": [{"title", "paragraphs"}], ...}. Cached, a few at a time.
static func text(id: int) -> Dictionary:
	var meta := book(id)
	if _texts.has(id): return _texts[id]
	if bool(meta.get("house", false)): return _house_texts.get(id, {})
	var relative := str(meta.get("text", "text/%d.json" % id))
	var doc: Variant
	if _sources.get(id) == STORIES:
		doc = JSON.parse_string(_stories.read_file(relative).get_string_from_utf8())
	else:
		var path := _library_path(id,relative)
		if path.is_empty() or not FileAccess.file_exists(path): return {}
		doc = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not doc is Dictionary or not doc.get("chapters") is Array: return {}
	for chapter: Variant in doc.chapters:
		if not chapter is Dictionary or not chapter.get("paragraphs") is Array: return {}
	if _texts.size() >= 4: _texts.erase(_texts.keys()[0])
	_texts[id] = doc
	return doc

static func cover_color(which: Variant) -> Color:
	var hex := str(book(which).get("color", "8a6d4b"))
	return Color.html(hex) if Color.html_is_valid(hex) else Color("8a6d4b")

## A small book icon in the story's colour, for the inventory and the wrist hotbar.
static func icon(which: Variant) -> Texture2D:
	var id: int = id_of(which) if which is String else int(which)
	if _icons.has(id): return _icons[id]
	var colour := cover_color(id)
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var dark := colour.darkened(0.35)
	if is_scroll(id):
		img.fill_rect(Rect2i(10,11,44,41),Color("efd8a3"))
		for y in [8,46]:
			img.fill_rect(Rect2i(3,y+3,58,5),Color("895331"))
			img.fill_rect(Rect2i(8,y,48,11),Color("c89651"))
			img.fill_rect(Rect2i(8,y+2,48,5),Color("ffe8b2"))
		for y in [23,29,35]:
			img.fill_rect(Rect2i(17,y,30 if y!=35 else 18,2),Color("245840"))
		_icons[id] = ImageTexture.create_from_image(img)
		return _icons[id]
	img.fill_rect(Rect2i(14, 8, 38, 50), Color(0.93, 0.9, 0.82))        # pages
	img.fill_rect(Rect2i(10, 6, 38, 50), colour)                          # cover
	img.fill_rect(Rect2i(10, 6, 6, 50), dark)                             # spine
	img.fill_rect(Rect2i(20, 16, 22, 3), colour.lightened(0.45))          # title lines
	img.fill_rect(Rect2i(20, 22, 16, 2), colour.lightened(0.45))
	var texture := ImageTexture.create_from_image(img)
	_icons[id] = texture
	return texture

static var _covers := {}
static var _shelf_covers := {}
const SHELF_COVER_MAX := 256
const COVER_MAX := 1024
const COVERS := 3         # full covers kept
const SHELF_COVERS := 12

static func _below(root: String, relative: String) -> String:
	if relative.is_empty() or relative.is_absolute_path() or relative.contains("\\"): return ""
	var path := (root + relative).simplify_path()
	return path if path.begins_with(root) else ""

static func _library_path(id: int, relative: String) -> String:
	return _below(_sources.get(id, DIR),relative)

## Full jacket art is needed only in the hand. A missing local cover still
## gets the illustrated type binding. Neither cache grows with the library.
static func _art(which: Variant, limit: int, cache: Dictionary, capacity: int) -> Texture2D:
	var meta := book(which)
	if not meta.has("cover"): return null
	var id: int = int(meta.id)
	if cache.has(id): return cache[id]
	var source := _cover_source(id, meta)
	if source.is_empty(): return null
	return _keep_cover(id, _shrunk(source, limit), cache, capacity)

## Synchronous reader for direct requests only. The print queue never shares
## this ZIP cursor across threads.
static func _cover_source(id: int, meta: Dictionary) -> Dictionary:
	var relative := str(meta.cover)
	if _sources.get(id) != STORIES:
		var path := _library_path(id,relative)
		if path.is_empty() or not FileAccess.file_exists(path): return {}
		return {"path": ProjectSettings.globalize_path(path)}
	if _jackets == null:
		_jackets = ZIPReader.new()
		if _jackets.open(JACKETS) != OK:
			_jackets = null
			return {}
	return {"bytes": _jackets.read_file(relative), "png": relative.ends_with(".png")}

## Unpacked, shrunk and with mipmaps; null when it cannot be read. Shares nothing, so a worker may run it.
static func _shrunk(source: Dictionary, limit: int) -> Image:
	var img := Image.new()
	var loaded: Error
	if source.has("path"): loaded = img.load(str(source.path))
	elif bool(source.png): loaded = img.load_png_from_buffer(source.bytes)
	else: loaded = img.load_jpg_from_buffer(source.bytes)
	if loaded != OK or img.is_empty(): return null
	var factor := float(limit) / maxi(img.get_width(), img.get_height())
	if factor < 1.0:
		img.resize(maxi(1, roundi(img.get_width() * factor)), maxi(1, roundi(img.get_height() * factor)), Image.INTERPOLATE_LANCZOS)
	img.generate_mipmaps()
	return img

static func _keep_cover(id: int, img: Image, cache: Dictionary, capacity: int) -> Texture2D:
	var texture: Texture2D = null
	if img != null: texture = ImageTexture.create_from_image(img)
	if cache.size() >= capacity: cache.erase(cache.keys()[0])
	cache[id] = texture
	return texture

## The worker owns its reader for the whole seek and decode. Even looking up
## a small jacket in the archive can otherwise hold a busy frame for 40 ms.
static func _read_cover(entry: String, archived: bool, limit: int) -> Image:
	if not archived:
		if not FileAccess.file_exists(entry): return null
		return _shrunk({"path":entry}, limit)
	var reader := ZIPReader.new()
	if reader.open(JACKETS) != OK: return null
	var picture := reader.read_file(entry)
	reader.close()
	if picture.is_empty(): return null
	return _shrunk({"bytes":picture, "png":entry.ends_with(".png")},limit)

## Select the edition on the main thread. A personal title keeps precedence
## even without art. Publish only to the same library and only while the owner lives.
static func fetch_cover(which: Variant, shelf: bool, owner: Node) -> bool:
	var cache := _shelf_covers if shelf else _covers
	var meta := book(which)
	if not meta.has("cover") or cache.has(int(meta.id)): return true
	var id: int = int(meta.id)
	var archived: bool = _sources.get(id) == STORIES
	var entry := str(meta.cover)
	if not archived:
		var path := _library_path(id, entry)
		if path.is_empty(): return true
		entry = ProjectSettings.globalize_path(path)
	var edition := revision
	var limit := SHELF_COVER_MAX if shelf else COVER_MAX
	var box := {"image": null}
	var task := WorkerThreadPool.add_task(func() -> void: box.image = _read_cover(entry, archived, limit), false, "Book cover")
	var here := true
	while here and not WorkerThreadPool.is_task_completed(task):
		here = await SHUTDOWN.frame(owner)
	WorkerThreadPool.wait_for_task_completion(task)
	# Another world's library may have come meanwhile: its book of this number is not this one.
	if here and edition == revision and not cache.has(id):
		_keep_cover(id, box.image as Image, cache, SHELF_COVERS if shelf else COVERS)
	return here

static func cover_texture(which: Variant) -> Texture2D:
	return _art(which, COVER_MAX, _covers, COVERS)

static func shelf_cover_texture(which: Variant) -> Texture2D:
	return _art(which, SHELF_COVER_MAX, _shelf_covers, SHELF_COVERS)


# --- reading position -------------------------------------------------------------------------

static func progress(id: int) -> Dictionary:
	var row: Dictionary = _state.progress.get(str(id), {"chapter": 0, "at": 0.0})
	return row.duplicate(true)

## The open book's left page (the typesetter's page stream index).
static func save_page(id: int, page: int, anchor: Dictionary = {}, background := false) -> bool:
	if id<0: return false
	var mark := {"page": maxi(page, 0)}
	if anchor.has("chapter") and anchor.has("at"):
		if not is_finite(float(anchor.at)) or int(anchor.chapter)<0: return false
		mark.chapter = int(anchor.chapter)
		mark.at = clampf(float(anchor.at), 0.0, 1.0)
	if _state.progress.get(str(id)) == mark: return true
	var all: Dictionary = _state.progress.duplicate()
	all[str(id)] = mark
	if not background or _state_path.is_empty(): return _write_section("progress", all)
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or not tree.root.is_inside_tree(): return _write_section("progress", all)
	if not tree.root.tree_exiting.is_connected(flush_pages):
		tree.root.tree_exiting.connect(flush_pages)
	_state.progress = all
	_pending = true
	_queue_pages()
	return true

# --- books taken off house shelves (so a shelf does not refill on the next load) ---------------

## Legacy true entries mean empty; string entries persist a book placed in that slot.
static func _shelf_state() -> Dictionary:
	return _state.shelves

static func taken(key: String) -> bool:
	var value: Variant = _shelf_state().get(key, false)
	return value is bool and value

static func shelf_item(key: String, initial_item: String) -> String:
	var value: Variant = _shelf_state().get(key, initial_item)
	if value is bool: return "" if value else initial_item
	return str(value) if value is String and id_of(value) >= 0 else initial_item

static func set_shelf_item(key: String, item: String) -> bool:
	if key.is_empty() or (not item.is_empty() and id_of(item) < 0): return false
	var all: Dictionary = _state.shelves.duplicate(true)
	all[key] = true if item.is_empty() else item
	return _write_section("shelves", all)

static func mark_taken(key: String) -> bool:
	return set_taken(key, true)

static func set_taken(key: String, value: bool) -> bool:
	var all: Dictionary = _state.shelves.duplicate(true)
	if value: all[key] = true
	else: all.erase(key)
	return _write_section("shelves", all)

static func _write_section(section: String, value: Dictionary) -> bool:
	# Both writers supply private copies. A checkpoint gets a deep copy
	# from snapshot() so worker saves cannot observe a later page turn.
	var next := _state.duplicate()
	next[section] = value
	return _publish(next)
