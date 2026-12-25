extends "res://world/books/open_book.gd"
## On a reading stand the loan itself lies open, complete with its own title
## page. Never open a reader or advance a bookmark just to decorate a room.
const PRESS := preload("res://world/books/book_typesetter.gd")
var _press: Node
var _story := -1

func present(id: int, board: Material) -> void:
	_story = id
	build(board)
	open_amount = 1.0

func _ready() -> void:
	if DisplayServer.get_name() == "headless": return
	# Finish inserting the room before asking the root for a shared press.
	_print_stand.call_deferred()

func _print_stand() -> void:
	if not is_inside_tree() or is_queued_for_deletion(): return
	_press = PRESS.get_instance(get_tree())
	_press.wait_for_view(self)

func print_pages() -> void:
	if not is_inside_tree() or is_queued_for_deletion() or not is_instance_valid(_press):return
	if not _press.use_book(_story): return
	_press.retain(_story)
	_press.page_ready.connect(_printed)
	_printed(_story,0)

func _printed(id: int, n: int) -> void:
	if id != _story or n > 1: return
	var a: Texture2D = _press.texture(id,0)
	var b: Texture2D = _press.texture(id,1)
	if a != null and b != null:
		set_pages(a,b)
		_disconnect()

func _disconnect() -> void:
	if is_instance_valid(_press) and _press.page_ready.is_connected(_printed):
		_press.page_ready.disconnect(_printed)
		_press.release(_story)

func _exit_tree() -> void:
	if is_instance_valid(_press): _press.forget_stand(self)
	_disconnect()
