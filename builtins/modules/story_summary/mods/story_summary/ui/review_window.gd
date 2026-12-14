extends CanvasLayer
## The review before sleep: today's events, editable in place, shown after Anon
## lies down and before the wake-time picker. There is no way to back out of
## sleep here; "Done" continues to the picker (and Luna, if chosen).

signal finished

const STYLE := preload("res://world/ui/menu_style.gd")
const EVENTS_VIEW := preload("res://mods/story_summary/ui/events_view.gd")

var _mod: Node
var _view: VBoxContainer
var _mouse := Input.MOUSE_MODE_VISIBLE
var _done := false


func open(mod: Node, day: int, font_size := 20) -> void:
	_mod = mod
	layer = 95
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.theme = STYLE.theme()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	var dim := ColorRect.new()
	dim.color = Color(0.05, 0.03, 0.1, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)

	var screen := root.get_viewport_rect().size
	var size := Vector2(minf(900.0, screen.x * 0.9), minf(680.0, screen.y * 0.88))
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", STYLE.box(Color(STYLE.INK, 0.96), Color(STYLE.PINK, 0.35), 1, 18, 22, 16))
	panel.position = (screen - size) / 2.0
	panel.size = size
	root.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	box.add_child(_label("Before you sleep: today's events", "Subheading", font_size + 6))
	box.add_child(_label("These are the notes the ponies will remember from today. Fix anything that is wrong, ask for a new write-up, or delete what should not be remembered. Then go to sleep.", "Muted", font_size - 4))

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)
	_view = EVENTS_VIEW.new()
	_view.setup(font_size, day)
	_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_view)

	var done := Button.new()
	done.text = "Done — go to sleep"
	done.add_theme_font_size_override("font_size", font_size)
	done.custom_minimum_size = Vector2(0, font_size * 2.0)
	done.pressed.connect(_finish)
	box.add_child(done)

	_mouse = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if mod.has_signal("changed"):
		mod.changed.connect(_refresh)
	_refresh()
	done.grab_focus()


func _refresh() -> void:
	if _done or not is_instance_valid(_view) or _mod == null:
		return
	_view.show_info(_mod, _mod.call("panel_state"))


func _finish() -> void:
	if _done:
		return
	_done = true
	if _mod != null and _mod.changed.is_connected(_refresh):
		_mod.changed.disconnect(_refresh)
	Input.mouse_mode = _mouse
	finished.emit()
	queue_free()


func _label(text: String, variation: String, size: int) -> Label:
	var l := STYLE.label(text, variation, size)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l
