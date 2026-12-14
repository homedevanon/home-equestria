extends CanvasLayer
## A small book icon that fades in at the top-right corner for about two seconds
## when an event is written, like a save icon. Desktop only.

const ICON := preload("res://world/ui/menu_icon.gd")
const SIZE := 44
const MARGIN := 24

var _icon: TextureRect
var _tween: Tween


func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	_icon = TextureRect.new()
	_icon.texture = ICON.texture("book", SIZE)
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon.anchor_left = 1.0
	_icon.anchor_right = 1.0
	_icon.offset_left = -SIZE - MARGIN
	_icon.offset_right = -MARGIN
	_icon.offset_top = MARGIN
	_icon.offset_bottom = MARGIN + SIZE
	_icon.modulate = Color(1, 1, 1, 0)
	add_child(_icon)


func flash() -> void:
	if _icon == null:
		return
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_icon.modulate.a = 0.0
	_tween = create_tween()
	_tween.tween_property(_icon, "modulate:a", 0.9, 0.25)
	_tween.tween_interval(1.5)
	_tween.tween_property(_icon, "modulate:a", 0.0, 0.5)


func visible_now() -> bool:
	return _icon != null and _icon.modulate.a > 0.01
