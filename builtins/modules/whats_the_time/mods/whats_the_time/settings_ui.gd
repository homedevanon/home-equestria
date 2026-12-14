extends RefCounted
## Settings > "What's the time?": the mod's own page in the settings sidebar, just under Updates
## (the approach of modChad's Milky Way and Flowing Manes pages), built with the settings page's
## own pieces so it looks like the game's. Two collapsible sections, PC and VR, each with its own
## copy of every setting; the one for the way you are playing starts open. Every change shows at
## once and is saved per player (main.gd set_setting).
## The game's tabs are a fixed list, so the page lives inside the Updates tab's list: showing it
## shows the Updates tab with only these rows visible and the title changed. The page's internals
## are read with get()/has_method(); if a game update changes them the page is simply not added
## and the mod keeps its saved settings.

const STYLE := preload("res://world/ui/menu_style.gd")
const ICON := preload("res://world/ui/menu_icon.gd")
const PICKER := preload("res://world/ui/menu_picker.gd")
const HOST_TAB := "Updates"
const TITLE := "What's the time?"
const HID := "wtt_hid"
const ON_OFF := [[false, "Off"], [true, "On"]]
const CORNERS := [["tl", "Top left"], ["tr", "Top right"], ["bl", "Bottom left"], ["br", "Bottom right"]]
const HOURS := [["24", "24-hour"], ["12", "12-hour"]]
const DATES := [["short", "Sun · Day 43"], ["long", "Sunday (Day 43)"], ["weekday", "Sunday"], ["day", "Day 43"], ["none", "No date"]]
## Rows of a section: [kind, key without its pc_/vr_ prefix, name, caption, options or slider range].
const SHARED := [
	["choice", "corner", "Corner", "Which corner the clock sits in. On the map it keeps clear of the N badge and the scale bar", CORNERS],
	["slider", "size", "Size", "How big the clock is", [0.6, 1.6, 0.05]],
	["slider", "opacity", "Background", "How solid the box behind the clock is. Lower shows more of the map", [0.0, 1.0, 0.05]],
	["choice", "icon", "Sun and moon", "A sun by day and a moon at night beside the time", ON_OFF],
	["choice", "hours", "Hours", "14:30 or 2:30 PM", HOURS],
	["choice", "date", "Date", "The line under the time", DATES],
]
const SECTIONS := [
	{"prefix": "pc", "title": "PC", "rows": [
		["choice", "on", "Show the clock", "The clock on the desktop map", ON_OFF],
		["choice", "mini", "On the mini map", "The small map in the corner of the screen", ON_OFF],
		["choice", "expanded", "On the expanded map", "The big map (M)", ON_OFF]]},
	{"prefix": "vr", "title": "VR (untested)", "rows": [
		["choice", "on", "Show the clock", "The clock in a headset", ON_OFF],
		["choice", "map", "On the map", "On the map you open with the left controller", ON_OFF],
		["choice", "wrist", "Wrist watch", "Floats over your left hand while you raise it into view", ON_OFF],
		["choice", "head", "In the corner of your view", "Always in sight, in the corner chosen below", ON_OFF]]},
]

var host: Node
## page -> {root, button, showing, pills, pickers, sliders, cards, heads: {prefix: [Button, body]}}
var _built: Dictionary = {}
## Which sections are open, kept while the game runs: prefix -> bool.
var _open: Dictionary = {}


func _init(owner: Node) -> void:
	host = owner


## Mods.on_node: a settings page appeared. It is often set up after it enters the tree, so the
## page is added once its sidebar and tab lists exist (and again if the page rebuilds them).
func attach(page: Node) -> void:
	if not page is Control: return
	var patch := _patch.bind(page)
	if not (page as Control).visibility_changed.is_connected(patch): (page as Control).visibility_changed.connect(patch)
	if not (page as Control).resized.is_connected(patch): (page as Control).resized.connect(patch)
	page.tree_exiting.connect(func() -> void: _built.erase(page), CONNECT_ONE_SHOT)
	patch.call_deferred()


func detach_all() -> void:
	for page: Variant in _built.keys():
		if is_instance_valid(page) and bool(_built[page].get("showing")): _leave(page)
		var row: Dictionary = _built[page]
		for key: String in ["root", "button"]:
			if is_instance_valid(row.get(key)): (row[key] as Node).queue_free()
		if is_instance_valid(page):
			var order: Variant = page.get("_tab_order")
			if order is Array and row.get("button") in order: (order as Array).erase(row.button)
	_built.clear()


func _host_index(page: Node) -> int:
	if not is_instance_valid(page) or not page.has_method("_tab_index") or not page.has_method("_show_tab"): return -1
	if page.get("_lists") == null or page.get("_tabs") == null or page.get("_tab_title") == null: return -1
	var index: int = page.call("_tab_index", HOST_TAB)
	var lists: Array = page.get("_lists"); var tabs: Array = page.get("_tabs")
	if index < 0 or index >= lists.size() or index >= tabs.size() or not tabs[index] is Button: return -1
	return index


func _patch(page: Node) -> void:
	var index := _host_index(page)
	if index < 0: return
	if not (page.has_method("_button") and page.get("_row_idle") != null and page.get("font_size") != null): return
	var list: VBoxContainer = (page.get("_lists") as Array)[index]
	var row: Dictionary = _built.get(page, {})
	# A relayout empties the tab lists: the rows are built again, the sidebar button stays.
	if is_instance_valid(row.get("root")) and (row.root as Node).get_parent() == list: return
	var showing := bool(row.get("showing", false))
	var built := _build(page, list)
	built.button = row.get("button") if is_instance_valid(row.get("button")) else _add_button(page, index)
	built.showing = false
	_built[page] = built
	(built.root as Control).visible = false
	if showing: _enter(page)
	_refresh(page)
	_redraw(page)


## The sidebar button, right under Updates.
func _add_button(page: Node, index: int) -> Button:
	var updates: Button = (page.get("_tabs") as Array)[index]
	var side := updates.get_parent()
	var button: Button = page.call("_button", side, TITLE, _enter.bind(page))
	button.theme_type_variation = updates.theme_type_variation; button.toggle_mode = true
	button.alignment = updates.alignment; button.clip_text = true
	button.custom_minimum_size = updates.custom_minimum_size
	button.add_theme_font_size_override("font_size", int(page.get("font_size")) - 2)
	if page.has_method("_icon_texture"): button.icon = page.call("_icon_texture", "clock")
	button.expand_icon = false
	button.set_meta("icon_kind", "clock"); button.set_meta("no_sparkle", true)
	side.move_child(button, updates.get_index() + 1)
	var order: Variant = page.get("_tab_order")
	if order is Array:
		var at := (order as Array).find(updates)
		(order as Array).insert(at + 1 if at >= 0 else (order as Array).size(), button)
	# Any of the game's tabs leaves this page.
	for tab: Variant in page.get("_tabs"):
		if tab is Button: (tab as Button).pressed.connect(func() -> void: if bool(_built.get(page, {}).get("showing")): _leave(page))
	return button


## Shows the page: the Updates tab, with only these rows and its own title and lit button.
func _enter(page: Node) -> void:
	var row: Dictionary = _built.get(page, {})
	var index := _host_index(page)
	if row.is_empty() or index < 0: return
	page.call("_show_tab", index)
	var list: VBoxContainer = (page.get("_lists") as Array)[index]
	for child: Node in list.get_children():
		if child == row.root or not child is CanvasItem: continue
		if (child as CanvasItem).visible: child.set_meta(HID, true); (child as CanvasItem).visible = false
	(row.root as Control).visible = true
	row.showing = true
	((page.get("_tabs") as Array)[index] as Button).set_pressed_no_signal(false)
	(row.button as Button).set_pressed_no_signal(true)
	(page.get("_tab_title") as Label).text = TITLE
	var icon: Variant = page.get("_tab_icon")
	if icon != null: icon.set("kind", "clock")
	_refresh(page)
	_redraw(page)


## Back to the game's own tabs: the Updates rows return, these hide.
func _leave(page: Node) -> void:
	var row: Dictionary = _built.get(page, {})
	if row.is_empty(): return
	row.showing = false
	if is_instance_valid(row.get("button")): (row.button as Button).set_pressed_no_signal(false)
	if not is_instance_valid(row.get("root")): return
	(row.root as Control).visible = false
	for child: Node in (row.root as Node).get_parent().get_children():
		if child.has_meta(HID): child.remove_meta(HID); (child as CanvasItem).visible = true
	_redraw(page)


func _build(page: Node, list: VBoxContainer) -> Dictionary:
	var fs: int = page.get("font_size")
	var root := VBoxContainer.new()
	root.name = "WhatsTheTimeSettings"
	root.add_theme_constant_override("separation", 10)
	list.add_child(root)
	var built := {"root": root, "pills": {}, "pickers": {}, "sliders": {}, "cards": {}, "heads": {}}
	# The section for the way you are playing starts open, the other closed.
	var in_vr := bool(page.get("xr"))
	for section: Dictionary in SECTIONS:
		var prefix: String = section.prefix
		if not _open.has(prefix): _open[prefix] = (prefix == "vr") == in_vr
		var head := _heading(str(section.title), fs)
		root.add_child(head)
		var body := VBoxContainer.new()
		body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		body.add_theme_constant_override("separation", 6)
		root.add_child(body)
		built.heads[prefix] = [head, body]
		head.toggled.connect(func(on: bool) -> void:
			_open[prefix] = on
			_show_section(head, body, on, fs)
			_redraw(page))
		head.set_pressed_no_signal(bool(_open[prefix]))
		_show_section(head, body, bool(_open[prefix]), fs)
		for row: Array in (section.rows as Array) + SHARED:
			var key := "%s_%s" % [prefix, row[1]]
			if str(row[0]) == "slider": _slider(page, body, built, key, row)
			else: _choice(page, body, built, key, row)
	var reset: Button = page.call("_button", root, "Reset What's the time? to defaults", _reset.bind(page))
	reset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset.alignment = HORIZONTAL_ALIGNMENT_LEFT
	reset.icon = ICON.texture("refresh", fs)
	if page.has_method("_note"): page.call("_note", root, "Changes show at once. Saved for you on this computer, for every world. PC and VR keep their own settings.")
	return built


## A collapsible section heading: a wide toggle with a chevron, down while open.
func _heading(text: String, fs: int) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.theme_type_variation = "Tab"
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.clip_text = true
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", fs)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return button


func _show_section(head: Button, body: Control, open: bool, fs: int) -> void:
	body.visible = open
	head.icon = STYLE.icon("chevron_down") if open else ICON.texture("forward", maxi(12, fs - 4))
	head.tooltip_text = "Hide these settings" if open else "Show these settings"


## A row card like the game's: name (and a faint caption) on the left, the control on the right;
## an unfolding list (a long choice) goes under the line, in the same card.
func _card(page: Node, parent: Control, built: Dictionary, key: String, title: String, caption: String) -> Array:
	var fs: int = page.get("font_size")
	var idle: StyleBox = page.get("_row_idle")
	var hover: StyleBox = page.get("_row_hover")
	var card := PanelContainer.new(); card.add_theme_stylebox_override("panel", idle)
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	card.mouse_entered.connect(func() -> void: card.add_theme_stylebox_override("panel", hover if hover != null else idle); _redraw(page))
	card.mouse_exited.connect(func() -> void: card.add_theme_stylebox_override("panel", idle); _redraw(page))
	parent.add_child(card)
	built.cards[key] = card
	var stack := VBoxContainer.new(); stack.add_theme_constant_override("separation", 4); card.add_child(stack)
	var line := HBoxContainer.new(); line.add_theme_constant_override("separation", 12); stack.add_child(line)
	var texts := VBoxContainer.new(); texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.alignment = BoxContainer.ALIGNMENT_CENTER; texts.add_theme_constant_override("separation", 1); line.add_child(texts)
	var name_label := STYLE.label(title, "", fs); name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.custom_minimum_size.x = fs * 6; texts.add_child(name_label)
	if not caption.is_empty():
		# Wrapped: an unwrapped caption's full width would push the row past the panel's edge.
		var cap := STYLE.label(caption, "Faint", fs - 5)
		cap.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cap.custom_minimum_size.x = fs * 8
		texts.add_child(cap)
	return [stack, line]


func _room(page: Node) -> float:
	var fs: int = page.get("font_size")
	return float(page.get("_room")) if page.get("_room") != null else fs * 14.0


## A few short choices stand side by side as pills (the game's own rule, settings_page.gd
## _segments_fit); longer sets fold into the game's in-page dropdown.
func _choice(page: Node, parent: Control, built: Dictionary, key: String, row: Array) -> void:
	var fs: int = page.get("font_size")
	var options: Array = row[4]
	var parts := _card(page, parent, built, key, str(row[2]), str(row[3]))
	var width := 10.0 + 4.0 * (options.size() - 1)
	for option: Array in options: width += STYLE.BOLD.get_string_size(str(option[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 3).x + 30.0
	if width <= _room(page):
		var track := PanelContainer.new(); track.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		track.add_theme_stylebox_override("panel", STYLE.rounded(STYLE.box(Color(0.05, 0.02, 0.09, 0.4), Color(1, 1, 1, 0.1), 1, 99, 4, 4)))
		(parts[1] as Control).add_child(track)
		var pills := HBoxContainer.new(); pills.add_theme_constant_override("separation", 4); track.add_child(pills)
		for option: Array in options:
			var pill: Button = page.call("_button", pills, str(option[1]), _choose.bind(page, key, option[0]))
			pill.theme_type_variation = "Segment"; pill.toggle_mode = true
			pill.custom_minimum_size = Vector2(0, fs * 1.75)
			pill.add_theme_font_size_override("font_size", fs - 3)
			pill.set_meta("value", option[0])
		built.pills[key] = pills
		return
	var picker: Control = PICKER.new()
	picker.set("font_size", fs - 2); picker.set("redraw", _redraw.bind(page)); picker.set("list_height", fs * 15.0)
	var widest := 0.0
	for option: Array in options:
		picker.call("add_item", str(option[1])); picker.call("set_item_metadata", int(picker.get("item_count")) - 1, option[0])
		widest = maxf(widest, STYLE.BOLD.get_string_size(str(option[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 2).x)
	picker.connect("item_selected", func(index: int) -> void: _choose(page, key, picker.call("get_item_metadata", index)))
	(parts[0] as Control).add_child(picker)
	picker.call("detach_head", parts[1])
	var face: Button = picker.call("head")
	face.theme_type_variation = "Drop"; face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	face.custom_minimum_size = Vector2(minf(_room(page), widest + 64.0), fs * 1.9)
	face.focus_entered.connect(_redraw.bind(page))
	built.pickers[key] = picker


func _slider(page: Node, parent: Control, built: Dictionary, key: String, row: Array) -> void:
	var fs: int = page.get("font_size")
	var spec: Array = row[4]
	var line: HBoxContainer = _card(page, parent, built, key, str(row[2]), str(row[3]))[1]
	var box := HBoxContainer.new(); box.add_theme_constant_override("separation", 14)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER; line.add_child(box)
	var slider := HSlider.new(); slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.scrollable = false; slider.focus_mode = Control.FOCUS_ALL
	slider.min_value = float(spec[0]); slider.max_value = float(spec[1]); slider.step = float(spec[2])
	var value := Label.new(); value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.add_theme_font_override("font", STYLE.BOLD); value.add_theme_font_size_override("font_size", fs - 1)
	var widest := STYLE.BOLD.get_string_size("200%", HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 1).x
	value.custom_minimum_size.x = widest + 4.0
	slider.custom_minimum_size = Vector2(clampf(_room(page) - widest - 14.0, fs * 7.0, fs * 14.0), fs * 1.6)
	slider.value_changed.connect(func(at: float) -> void:
		value.text = "%d%%" % roundi(at * 100.0)
		host.call("set_setting", key, snappedf(at, 0.01)))
	slider.mouse_entered.connect(_redraw.bind(page)); slider.mouse_exited.connect(_redraw.bind(page))
	slider.focus_entered.connect(_redraw.bind(page))
	box.add_child(slider); box.add_child(value)
	built.sliders[key] = [slider, value]


func _choose(page: Node, key: String, value: Variant) -> void:
	host.call("set_setting", key, value)
	_refresh(page)
	_redraw(page)


func _reset(page: Node) -> void:
	var defaults: Dictionary = host.call("defaults")
	for key: String in defaults: host.call("set_setting", key, defaults[key])
	_refresh(page)
	_redraw(page)


## Shows the saved values: the lit pill, each dropdown's choice, each slider's position and
## percent. A section's other rows grey out while its clock is off.
func _refresh(page: Node) -> void:
	var built: Dictionary = _built.get(page, {})
	if built.is_empty(): return
	var config: Dictionary = host.get("config")
	for key: String in built.pills:
		for pill: Node in (built.pills[key] as Node).get_children():
			(pill as Button).set_pressed_no_signal(pill.get_meta("value") == config.get(key))
	for key: String in built.pickers:
		var picker: Control = built.pickers[key]
		for index: int in int(picker.get("item_count")):
			if picker.call("get_item_metadata", index) == config.get(key): picker.call("select", index)
	for key: String in built.sliders:
		var pair: Array = built.sliders[key]
		(pair[0] as HSlider).set_value_no_signal(float(config.get(key, 1.0)))
		(pair[1] as Label).text = "%d%%" % roundi(float(config.get(key, 1.0)) * 100.0)
	for key: String in built.cards:
		var prefix := key.left(2)
		var card := built.cards[key] as Control
		if card != null and key != prefix + "_on": card.modulate.a = 1.0 if bool(config.get(prefix + "_on", true)) else 0.45


func _redraw(page: Node) -> void:
	if is_instance_valid(page) and page.has_method("_redraw"): page.call("_redraw")
