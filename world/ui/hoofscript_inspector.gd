extends CanvasLayer
## Non-modal. The player can speak, move, pet and watch a running program.
## While captured, use the navigation keys. No press goes to the quick-load
## key, the debug console, a focused field or an interaction owner.
## "Show why" (world/ui/retry_notice.gd) opens it at the reply that failed, with the reason in plain
## words on top. In a headset that message hangs it up as a page (`in_page`), with buttons for the keys.
const TABS := ["Raw reply", "HoofScript", "Compiler", "Execution", "Stats", "API"]
const NAMES := preload("res://world/names/names.gd")
## Where the panel begins, as a share of the window (world/ui/retry_notice.gd keeps clear of it).
const LEFT := .515
var history: RefCounted
var _title: Label
var _status: Label
var _tabs: Label
var _body: RichTextLabel
var _root: PanelContainer
var _serial := -1
var _page := 0
var _notice: Label
## The reply "Show why" asked about and what it said there in plain words.
var _why := -1
var _why_words := ""
var in_page := false


func attach(source: RefCounted) -> void:
	history = source
	layer = 116 # Above the map and shortcut strip, below a modal fitting screen.
	visible = false
	set_process(false)
	history.changed.connect(_refresh)


func _label(parent: Control, value: String, size: int, color: String) -> Label:
	var label := Label.new()
	parent.add_child(label)
	label.text = value
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size",size)
	label.add_theme_color_override("font_color",Color(color))
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.clip_text = true
	return label


func _build() -> void:
	_root = PanelContainer.new()
	add_child(_root)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if in_page: _root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	else:
		_root.anchor_left = LEFT
		_root.anchor_right = .988
		_root.anchor_top = .065
		_root.anchor_bottom = .717
	var box := StyleBoxFlat.new()
	box.bg_color = Color("101a23f2")
	box.border_color = Color("44736e")
	box.set_border_width_all(1)
	box.set_corner_radius_all(10)
	for edge in [SIDE_LEFT,SIDE_TOP,SIDE_RIGHT,SIDE_BOTTOM]: box.set_content_margin(edge,15.)
	_root.add_theme_stylebox_override("panel",box)
	var column := VBoxContainer.new()
	_root.add_child(column)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation",9)
	var top := HBoxContainer.new()
	column.add_child(top)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title = _label(top,"HoofScript",18,"f4ead8")
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not in_page:
		# For a free mouse. With the mouse in the game Esc does the same (player issue #30).
		var close := Button.new()
		top.add_child(close)
		close.name = "Close"
		close.text = "Close (Esc)"
		close.focus_mode = Control.FOCUS_NONE
		close.add_theme_font_size_override("font_size",15)
		close.pressed.connect(hide)
	_notice = _label(column,"",20,"fff5fb")
	_notice.clip_text = false
	_notice.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.hide()
	_status = _label(column,"",16,"a0e1d1")
	_tabs = _label(column,"",15,"e9c786")
	# A clipped, wrapping Label in a ScrollContainer can have zero
	# minimum height. Give this single, plain-text view all free space.
	_body = RichTextLabel.new()
	column.add_child(_body)
	_body.bbcode_enabled = false
	_body.context_menu_enabled = false
	_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.get_v_scroll_bar().mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_theme_font_size_override("normal_font_size",17)
	_body.add_theme_color_override("default_color",Color("eff6f6"))
	_body.add_theme_constant_override("line_separation",4)
	if in_page:
		var row := HBoxContainer.new()
		column.add_child(row)
		row.add_theme_constant_override("separation",10)
		for part: Array in [["View",turn.bind(1)],["Scroll up",_scroll.bind(-1)],["Scroll down",_scroll.bind(1)],["Close",hide]]:
			var button := Button.new()
			row.add_child(button)
			button.text = part[0]
			button.focus_mode = Control.FOCUS_NONE
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.pressed.connect(part[1])
		return
	_label(column,"← →  View     PgUp / PgDn  Reply     ↑ ↓  Scroll     End  Live     Esc  Close",14,"b7c6ce")
	_label(column,"Ctrl+Home  Hide     ·     Session only     ·     Ctrl+Delete  Clear",14,"99b3b4")


func toggle() -> void:
	if not is_instance_valid(_root): _build()
	visible = not visible
	if visible:
		_page = 0
		_serial = -1
		_why = -1
		_refresh()


## Opens at one reply, on the page that says why: what the compiler refused, or what happened in the
## world when the program itself was fine.
func open_at(serial: int, notice: String) -> void:
	if not is_instance_valid(_root): _build()
	visible = true
	_serial = serial
	_why = serial
	_why_words = notice
	_page = 2 if _row().get("events",[]).is_empty() else 3
	_refresh()


## Whether "Show why" for this reply is what the player is looking at.
func shows(serial: int) -> bool:
	return visible and _why == serial and _serial == serial


func turn(way: int) -> void:
	_page = posmod(_page+way,TABS.size())
	_refresh()


func _scroll(way: int) -> void:
	_body.get_v_scroll_bar().value += 65. * way


func _row() -> Dictionary:
	for entry: Dictionary in history.entries:
		if entry.serial == _serial: return entry
	_serial = -1
	return history.entries.back() if not history.entries.is_empty() else {}


func _refresh() -> void:
	if not visible or not is_instance_valid(_body): return
	var row := _row()
	_notice.visible = not row.is_empty() and row.serial == _why and not _why_words.is_empty()
	_notice.text = _why_words
	_title.text = "HoofScript   /   " + ("Live" if _serial < 0 else "History")
	var tabs := PackedStringArray()
	for i in TABS.size(): tabs.append("["+TABS[i]+"]" if i == _page else TABS[i])
	_tabs.text = "  ".join(tabs)
	_tabs.add_theme_font_size_override("font_size",14 if get_viewport().get_visible_rect().size.x<1120. else 15)
	if _page==4:
		_status.text="Current session · Local results"
		_status.tooltip_text=_status.text
		var report:String=history.lines({},4)
		if _body.text!=report:
			_body.text=report
			_body.get_v_scroll_bar().set_deferred("value",0.)
		return
	if row.is_empty():
		_status.text = "Waiting for a reply"
		_body.text = "Open chat to speak, or look at one pony and use Shift+Enter to direct the next in-character reply.\n\nEach reply and retry gets its own entry. This panel never asks the AI for an answer."
		return
	_title.text += "   ·   " + NAMES.display_name(row.actor,row.actor) + "   ·   " + row.channel + "   ·   Turn %s / %s" % [row.turn,row.attempt]
	_status.text = row.status
	_status.tooltip_text = row.status
	var now: String = history.lines(row, _page)
	if _body.text != now:
		_body.text = now
		_body.get_v_scroll_bar().set_deferred("value",100000. if _page == 3 else 0.)


func handle_key(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or get_tree().paused: return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit: return
	var key: Key = event.keycode if event.keycode != KEY_NONE else event.physical_keycode
	if key == KEY_HOME and event.ctrl_pressed and not event.echo:
		toggle()
	elif visible and key == KEY_ESCAPE and not event.echo:
		hide()   # before the pause menu, which takes the next Esc
	elif not visible or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	elif key == KEY_DELETE and event.ctrl_pressed and not event.echo:
		history.clear()
	elif key in [KEY_LEFT,KEY_RIGHT] and not event.echo:
		turn(1 if key==KEY_RIGHT else -1)
	elif key in [KEY_PAGEUP,KEY_PAGEDOWN] and not history.entries.is_empty():
		var at: int = history.entries.find(_row()) + (1 if key == KEY_PAGEDOWN else -1)
		_serial = -1 if at >= history.entries.size() else history.entries[maxi(at,0)].serial
		_refresh()
	elif key == KEY_END:
		_serial = -1
		_refresh()
	elif key in [KEY_UP,KEY_DOWN]:
		_scroll(1 if key == KEY_DOWN else -1)
	else: return
	get_viewport().set_input_as_handled()
