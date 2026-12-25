extends Node3D
## The physical reader. The spine runs along -X, the front faces +Y, and
## the printed page starts at -Z. Both desktop and XR sample ink on the
## page meshes so paper and type always share one pose and depth test.
const BINDING := preload("res://world/books/binding.res")
const JACKETS := preload("res://world/books/book_jackets.gd")

const SFX := preload("res://world/audio/interaction_sounds.gd")
const LIBRARY := preload("res://world/books/book_library.gd")
const SIZE := LIBRARY.BOUND_SIZE
@export var item_id := ""

var _closed: MeshInstance3D
var _open: Node3D
var _typesetter: Node
var _book_id := -1
var opened := false
# A reopened volume never inherits a page turn from a prior reading.
var opening := 0
var page := 0                 # left page of the open spread (even); page + 1 on the right
var _swipe: Array = []        # [time, x] of the other hand's fingertip over the pages
var _tween: Tween
var _pending_turn := 0
var _session := -1
var _mark := {}
var _page_owner := ""
var _personal := true
var _printed := -1
const PAPYRUS := preload("res://world/books/papyrus.gd")
var is_scroll := false
const OPEN_BOOK := preload("res://world/books/open_book.gd")
const TYPESETTER := preload("res://world/books/book_typesetter.gd")

func _ready() -> void:
	if item_id.is_empty():
		var parent := get_parent()
		if parent != null and parent.has_meta("item_id"): item_id = str(parent.get_meta("item_id"))
	_closed = build(self, item_id, SIZE)
	_book_id = LIBRARY.id_of(item_id)
	is_scroll = LIBRARY.is_scroll(_book_id)
	var settings := get_node_or_null("/root/Settings")
	if settings != null: settings.changed.connect(func(key: String):
		if key.begins_with("reading/") and opened: _repaginate.call_deferred())

# --- reading: the book opens in the hand and its pages carry the text ------------------------

func open_book(anchor := {}, personal := true) -> bool:
	if opened or _book_id < 0: return opened
	opening += 1
	_session = LIBRARY.reading_session
	if is_scroll:
		if _open==null:
			_open = PAPYRUS.new()
			_open.name = "Scroll"
			add_child(_open)
		if not _open.prepare(_book_id): return false
		opened = true
		_closed.hide()
		_open.show()
		SFX.play_at(self,"cover")
		_animate_open(1.)
		return true
	_typesetter = TYPESETTER.get_instance(get_tree())
	if not _typesetter.use_book(_book_id): return false
	_typesetter.retain(_book_id)
	if not _typesetter.page_ready.is_connected(_on_page_ready): _typesetter.page_ready.connect(_on_page_ready)
	if _open == null:
		_open = OPEN_BOOK.new()
		_open.name = "Open"
		add_child(_open)
		_open.build(_closed.material_override)
		_open.flipped.connect(_turned)
	_personal = personal
	_mark = LIBRARY.progress(_book_id) if personal and anchor.is_empty() else anchor.duplicate(true)
	page = _typesetter.resume_page(_book_id, _mark)
	# Keep the saved passage even when it falls on the right-hand page
	# in the current font. Only a deliberate turn moves the bookmark.
	if not _mark.has("chapter") or not _mark.has("at"):
		_mark = _typesetter.bookmark(_book_id, page)
	_mark.page = page
	SFX.play_at(self, "cover")
	opened = true
	_closed.visible = false
	_open.visible = true
	_refresh()
	_animate_open(1.0)
	return true

func close_book() -> void:
	if not opened: return
	SFX.play_at(self, "cover")
	opened = false
	_page_owner = ""
	_printed = -1
	if is_scroll:
		_open.finish()
		_animate_open(0.,func():
			if not opened:
				_open.queue_free()
				_open = null
				_closed.show())
		return
	_open.cancel_flip()
	_swipe.clear()
	_pending_turn = 0
	_typesetter.release(_book_id)
	_animate_open(0.0, func():
		if not opened:
			_open.visible = false
			_closed.visible = true)

func _animate_open(to: float, done := Callable()) -> void:
	if _tween != null: _tween.kill()
	_tween = create_tween()
	_tween.tween_property(_open, "open_amount", to, 0.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if done.is_valid(): _tween.tween_callback(done)

## Turn one leaf: +1 forward, -1 back. False at either end of the book.
func turn(dir: int, by := "") -> bool:
	if by!=_page_owner: return false
	if _session != LIBRARY.reading_session: return false
	if is_scroll: return opened and dir!=0 and _open.turn(dir)
	if not opened or dir == 0 or not _typesetter.use_book(_book_id): return false
	var next := page + 2 * signi(dir)
	if next < 0 or _typesetter.locate(next).x == -2: return false
	if _open.flipping():
		# Ignore wheel bursts beyond the next deliberate leaf.
		_pending_turn = signi(dir)
		return true
	SFX.play_at(self, "page")
	if dir > 0:
		var from: Texture2D = _typesetter.texture(_book_id, page + 1)
		var to: Texture2D = _typesetter.texture(_book_id, next)
		page = next
		_open.set_pages(_typesetter.texture(_book_id, page - 2), _typesetter.texture(_book_id, page + 1))
		_open.flip(1, from, to)
	else:
		var from: Texture2D = _typesetter.texture(_book_id, page)
		var to: Texture2D = _typesetter.texture(_book_id, next + 1)
		page = next
		_open.set_pages(_typesetter.texture(_book_id, page), _typesetter.texture(_book_id, page + 3))
		_open.flip(-1, from, to)
	_prefetch()
	_mark = _typesetter.bookmark(_book_id, page)
	_mark.page = page
	if _personal and not LIBRARY.save_page(_book_id, page, _mark, true): push_warning("Could not save the reading position")
	return true

## Local control only. Never serialize a controller or a partly turned leaf.
func page_control(by: String) -> void:
	_pending_turn = 0
	_swipe.clear()
	_page_owner = by

func printed() -> bool:
	return opened and not is_scroll and _session==LIBRARY.reading_session and _printed==page and not _open.flipping() and _open.open_amount>.96

func passage_mark() -> Dictionary:
	return _mark.duplicate(true) if printed() else {}

func show_passage(anchor: Dictionary) -> bool:
	if not opened or is_scroll or _session!=LIBRARY.reading_session or _open.flipping(): return false
	_mark = anchor.duplicate(true)
	_repaginate()
	_mark.page = page
	return true

func inscription() -> bool:
	return is_scroll and opened and _open.rare

func toggle_script() -> bool:
	return inscription() and _open.toggle_script()

func roll_sheet(dir: int,full := false) -> bool:
	return is_scroll and opened and _open.turn(dir,full)

func jump_to_end(bottom: bool) -> bool:
	return is_scroll and opened and _open.scroll(1.e10 if bottom else -1.e10)

## The other hand's fingertip sweeping across the pages turns them (right to left: forward).
func swipe(tip: Vector3, now: float) -> bool:
	if is_scroll: return opened and _open.swipe(tip,now)
	if not opened or _open.flipping() or not tip.is_finite() or not is_finite(now): _swipe.clear(); return false
	var p := _open.to_local(tip)
	if absf(p.y) > 0.06 or absf(p.z) > OPEN_BOOK.H * 0.55 or absf(p.x) > OPEN_BOOK.W * 1.1:
		_swipe.clear(); return false
	_swipe.append([now, p.x])
	while not _swipe.is_empty() and now - float(_swipe[0][0]) > 0.4: _swipe.pop_front()
	if _swipe.size() < 3: return false
	var dx: float = float(_swipe[-1][1]) - float(_swipe[0][1])
	if absf(dx) < 0.08: return false
	_swipe.clear()
	return turn(1 if dx < 0.0 else -1)

func _turned() -> void:
	if not opened: return
	var next := _pending_turn
	_pending_turn = 0
	_refresh()
	if next != 0: turn(next)

func _repaginate() -> void:
	if not opened or not is_inside_tree(): return
	if is_scroll:
		_open.reset_type()
		return
	_open.cancel_flip()
	_pending_turn = 0
	page = _typesetter.resume_page(_book_id, _mark)
	_printed = -1
	_refresh()

func _refresh() -> void:
	if not opened or _open.flipping(): return
	var left: Texture2D = _typesetter.texture(_book_id, page)
	var right: Texture2D = _typesetter.texture(_book_id, page + 1)
	if left != null and right != null:
		_open.set_pages(left, right)
		_printed = page
	_prefetch()

func _prefetch() -> void:
	if not _typesetter.use_book(_book_id): return
	for first: int in [page, page + 2, page - 2]:
		if first < 0 or _typesetter.locate(first).x == -2: continue
		_typesetter.request(_book_id, first)
		_typesetter.request(_book_id, first + 1)

func _on_page_ready(book: int, n: int) -> void:
	if book == _book_id and opened and (n == page or n == page + 1): _refresh()

func _exit_tree() -> void:
	# Turns save immediately. A retiring world must never write into the next one.
	if opened and is_instance_valid(_typesetter): _typesetter.release(_book_id)

## Item ID and geometry are shared by hands, loose loans and case stock.
static func build(parent: Node3D, id: Variant, size: Vector3, cover_tree: SceneTree = null) -> MeshInstance3D:
	var shelf := parent.has_meta("shelf_book") or cover_tree != null
	if LIBRARY.is_scroll(id):
		var index := LIBRARY.id_of(str(id)) if id is String else int(id)
		var roll := PAPYRUS.closed(index,parent.has_meta("shelf_book") and not parent.has_meta("book_stack"),size)
		if shelf: roll.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(roll)
		return roll
	var volume := MeshInstance3D.new()
	volume.name = "Book"
	volume.mesh = BINDING.get_item_mesh(0)
	volume.scale = size / SIZE
	var upright := parent.has_meta("shelf_book") and not parent.has_meta("book_stack")
	volume.material_override = JACKETS.binding(id,shelf,Engine.get_main_loop() as SceneTree,upright)
	if shelf: volume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(volume)
	return volume
