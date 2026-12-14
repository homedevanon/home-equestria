extends ConfirmationDialog
## Cost warning shown every time several conversations are written up at once.
## "Cancel" has focus; "Write up" stays disabled for LOCK_SECONDS with a countdown.

signal accepted_batch(chain_ids: Array)

const STYLE := preload("res://world/ui/menu_style.gd")
const LOCK_SECONDS := 5

var _ids: Array = []
var _left := 0.0
var _body: Label
var _heading: Label
var _scroll: ScrollContainer


func _init() -> void:
	title = "Story Summary: write up conversations"
	exclusive = true
	unresizable = false
	ok_button_text = "Write up"
	cancel_button_text = "Cancel"
	# Fixed size: with wrap_controls on, the first layout measures the wrapped
	# text at almost no width and the window grows far past the screen.
	wrap_controls = false
	min_size = Vector2i(480, 300)
	confirmed.connect(_on_confirmed)
	canceled.connect(func () -> void: _ids = [])


func open(preview: Dictionary, chain_ids: Array, font_size: int) -> void:
	_ids = chain_ids.duplicate()
	theme = STYLE.theme()
	var want := _fit_to_screen()
	if _body == null:
		_scroll = ScrollContainer.new()
		_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 12)
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_heading = STYLE.label("This can use a lot of AI credit.", "Subheading", font_size + 2)
		_heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(_heading)
		_body = STYLE.label("", "", font_size - 2)
		_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(_body)
		_scroll.add_child(box)
		add_child(_scroll)
	# Give the text a definite width before the first layout.
	var text_width := float(want.x - 64)
	_heading.custom_minimum_size = Vector2(text_width, 0)
	_body.custom_minimum_size = Vector2(text_width, 0)
	var model := str(preview.get("model", "unknown model"))
	var tokens := int(preview.get("tokens", 0))
	var text := "Every conversation is sent to your AI provider and written up as an event, one request each. With a high-tier model, a large batch can use up a big part of your account's credit.\n\n"
	text += "This batch: %d conversation%s over %d day%s, about %s tokens (an estimate; merges and long replies can change it).\n" % [
		int(preview.get("chains", 0)), "" if int(preview.get("chains", 0)) == 1 else "s",
		int(preview.get("days", 0)), "" if int(preview.get("days", 0)) == 1 else "s", _thousands(tokens)]
	text += "Model: %s\n\n" % model
	text += "To keep costs down, switch to a low-cost model in Settings > AI Settings before writing up, or write up only the last few days. You can stop the batch at any time; conversations not yet sent stay on the board."
	if not str(preview.get("not_ready", "")).is_empty():
		text += "\n\nNote: " + str(preview.not_ready) + " The batch will wait until that is fixed."
	_body.text = text
	_left = float(LOCK_SECONDS)
	_update_button()
	# The popup applies min_size as the size, so min_size is the wanted size
	# (already limited to the screen); with wrap_controls off it cannot grow.
	min_size = want
	# popup_centered() falls back to min_size here, so place it explicitly.
	var screen := _screen()
	popup(Rect2i(Vector2i((screen - Vector2(want)) / 2.0), want))
	_scroll.scroll_vertical = 0
	get_cancel_button().grab_focus()


## About 760 x 480, but never more than 90% x 85% of the visible screen.
func _fit_to_screen() -> Vector2i:
	var screen := _screen()
	var w := mini(760, int(screen.x * 0.9))
	var h := mini(480, int(screen.y * 0.85))
	return Vector2i(maxi(w, 320), maxi(h, 240))


func _screen() -> Vector2:
	var parent := get_parent()
	if parent != null and parent.get_viewport() != null:
		return parent.get_viewport().get_visible_rect().size
	return Vector2(1280, 720)


func _process(delta: float) -> void:
	if not visible or _left <= 0.0:
		return
	_left = maxf(0.0, _left - delta)
	_update_button()


func _update_button() -> void:
	var ok := get_ok_button()
	if _left > 0.0:
		ok.disabled = true
		ok.text = "Write up (%d)" % ceili(_left)
	else:
		ok.disabled = false
		ok.text = "Write up"


func _on_confirmed() -> void:
	if _left > 0.0 or _ids.is_empty():
		return
	accepted_batch.emit(_ids.duplicate())
	_ids = []


static func _thousands(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return s + out
