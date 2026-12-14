extends Node
## Output Console: Alt+X toggles a simple read-only log window.
## Shows print(), printerr(), push_warning(), push_error() and script errors,
## each with the script (file:line function) that emitted it, when known.
## Uses Godot 4.5's Logger class; only captures from the moment this mod loads.

const MAX_ENTRIES := 2000

const COLORS := [
	Color(0.85, 0.85, 0.85),  # 0 = print
	Color(1.0, 0.85, 0.35),   # 1 = warning
	Color(1.0, 0.4, 0.4),     # 2 = error
]
const TAGS := ["", "[WARN] ", "[ERROR] "]


## The logger may run on worker threads. It owns the last MAX_ENTRIES
## records, even with the panel closed. UI reads immutable snapshots.
## (Levels as literals: 0 = print, 1 = warning, 2 = error)
class CaptureLogger extends Logger:
	## Frames from this mod's own folder are skipped when looking for the origin.
	const OWN_DIR := "res://mods/output_console/"

	var mutex := Mutex.new()
	var rows: Array = []
	var sequence := 0
	var _second := -1
	var _timestamp := ""
	var _stacks := OS.is_debug_build() or bool(ProjectSettings.get_setting("debug/gdscript/always_track_call_stacks", false))

	func _log_message(message: String, error: bool) -> void:
		# print() gives no source info, so look at the script call stack.
		# This only works when call stacks are tracked (editor / debug builds).
		var origin := ""
		for frame: Dictionary in get_stack() if _stacks else []:
			var source: String = frame.get("source", "")
			if source != "" and not source.begins_with(OWN_DIR):
				origin = "%s:%d %s()" % [source, int(frame.get("line", 0)), str(frame.get("function", ""))]
				break
		_push(2 if error else 0, message.strip_edges(false, true), origin)

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
		var level := 1 if error_type == Logger.ERROR_TYPE_WARNING else 2
		var text := code
		if code == "":
			text = rationale
		elif rationale != "":
			text = code + " : " + rationale

		# Prefer the first script frame (push_error/push_warning report an engine
		# location otherwise); fall back to the reported file:line.
		var origin := ""
		for bt in script_backtraces:
			if bt == null:
				continue
			for i in bt.get_frame_count():
				var frame_file := bt.get_frame_file(i)
				if frame_file != "" and not frame_file.begins_with(OWN_DIR):
					origin = "%s:%d %s()" % [frame_file, bt.get_frame_line(i), bt.get_frame_function(i)]
					break
			if origin != "":
				break
		if origin == "":
			origin = "%s:%d %s()" % [file, line, function]
		_push(level, text, origin)

	func _push(level: int, text: String, origin: String) -> void:
		mutex.lock()
		var second := int(Time.get_unix_time_from_system())
		if second != _second:
			_second = second
			_timestamp = Time.get_time_string_from_system()
		var entry := {"level": level, "text": text, "origin": origin, "time": _timestamp}
		if sequence < MAX_ENTRIES:
			rows.append(entry)
		else:
			rows[sequence % MAX_ENTRIES] = entry
		sequence += 1
		mutex.unlock()

	## A negative cursor requests the full visible history. Copy references
	## under the lock, then release it before doing any UI work.
	func read_since(cursor: int, out: Array) -> int:
		mutex.lock()
		var end := sequence
		var start := maxi(cursor, end - rows.size())
		for i in range(start, end): out.append(rows[i % MAX_ENTRIES])
		mutex.unlock()
		return end


var _logger := CaptureLogger.new()
var _cursor := 0
var _next_update := 0

var _layer: CanvasLayer
var _panel: PanelContainer
var _label: RichTextLabel
var _close_btn: Button
var _mouse_down := false

var _prev_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE
var _shortcut_down := false
var _esc_down := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 100000  # run after all game scripts so our mouse mode wins
	OS.add_logger(_logger)
	_build_ui()
	print("[Output Console] ready - Alt+X toggles the console")


func _exit_tree() -> void:
	# Mod was switched off: give everything back.
	OS.remove_logger(_logger)
	if _panel != null and _panel.visible:
		Input.mouse_mode = _prev_mouse_mode
	# _layer is a child of this node and is freed with it.


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return

	if key.keycode == KEY_X and key.alt_pressed and not key.ctrl_pressed and not key.shift_pressed and not key.meta_pressed:
		_shortcut_down = true  # so the polling in _process doesn't toggle twice
		if _try_toggle():
			get_viewport().set_input_as_handled()
	elif key.keycode == KEY_ESCAPE and _panel.visible:
		_esc_down = true
		_set_open(false)
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	_poll_keys()
	if not _panel.visible: return
	_poll_mouse()
	if not _panel.visible: return
	if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# Coalesce bursts only in the viewer. Capture is immediate and bounded.
	var now := Time.get_ticks_msec()
	if now < _next_update: return
	_next_update = now + 80
	var batch: Array = []
	var end := _logger.read_since(_cursor, batch)
	if end == _cursor: return
	if end > MAX_ENTRIES:
		_rebuild()
		_next_update = now + 250
		return
	_cursor = end
	for e: Dictionary in batch: _append_entry(e)


# --- Open / close ------------------------------------------------------------

## Toggles unless the user is typing into a game text field.
func _try_toggle() -> bool:
	if not _panel.visible:
		var focus := get_viewport().gui_get_focus_owner()
		if focus is LineEdit or focus is TextEdit:
			return false
	_set_open(not _panel.visible)
	return true


## Fallback: poll keys directly on the Input singleton, independent of whether
## the game swallows key events before they reach this mod.
func _poll_keys() -> void:
	var down := Input.is_key_pressed(KEY_X) and Input.is_key_pressed(KEY_ALT) \
			and not Input.is_key_pressed(KEY_CTRL) and not Input.is_key_pressed(KEY_SHIFT)
	if down and not _shortcut_down:
		_try_toggle()
	_shortcut_down = down

	var esc := Input.is_key_pressed(KEY_ESCAPE)
	if esc and not _esc_down and _panel.visible:
		_set_open(false)
	_esc_down = esc


## Fallback for the X button: check the left mouse button and cursor position
## directly, independent of whether the game lets GUI mouse events through.
func _poll_mouse() -> void:
	var down := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	if down and not _mouse_down and _panel.visible:
		var pos := get_viewport().get_mouse_position()
		if _close_btn.get_global_rect().has_point(pos):
			_set_open(false)
	_mouse_down = down


func _set_open(open: bool) -> void:
	if open == _panel.visible:
		return
	_panel.visible = open
	if open:
		var focus := get_viewport().gui_get_focus_owner()
		if focus != null:
			focus.release_focus()  # e.g. a chat text field of the game
		_prev_mouse_mode = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_rebuild()
		_next_update = 0
	else:
		Input.mouse_mode = _prev_mouse_mode


# --- Display -----------------------------------------------------------------

func _append_entry(e: Dictionary) -> void:
	var level: int = e.level
	var origin: String = e.origin
	var text: String = "%s  %s" % [e.time, TAGS[level]]
	if origin != "":
		text += "[%s]  " % origin
	text += String(e.text)
	_label.push_color(COLORS[level])
	_label.add_text(text)
	_label.pop()
	_label.newline()


func _rebuild() -> void:
	_label.clear()
	var batch: Array = []
	_cursor = _logger.read_since(-1, batch)
	for e: Dictionary in batch: _append_entry(e)


# --- UI construction ---------------------------------------------------------

func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 128
	add_child(_layer)

	_panel = PanelContainer.new()
	_panel.visible = false
	_panel.anchor_left = 0.02
	_panel.anchor_top = 0.02
	_panel.anchor_right = 0.80
	_panel.anchor_bottom = 0.62
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.04, 0.07, 0.90)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 6
	sb.content_margin_bottom = 8
	_panel.add_theme_stylebox_override("panel", sb)
	_layer.add_child(_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	_panel.add_child(vbox)

	var bar := HBoxContainer.new()
	vbox.add_child(bar)

	var title := Label.new()
	title.text = "Output"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(title)

	_close_btn = Button.new()
	_close_btn.text = "X"
	_close_btn.focus_mode = Control.FOCUS_NONE
	_close_btn.custom_minimum_size = Vector2(36, 28)
	_close_btn.pressed.connect(func() -> void: _set_open(false))
	bar.add_child(_close_btn)

	_label = RichTextLabel.new()
	_label.bbcode_enabled = false
	_label.selection_enabled = true
	_label.scroll_following = true
	_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label.add_theme_font_size_override("normal_font_size", 14)
	vbox.add_child(_label)
