extends VBoxContainer
## The Story Summary page inside Settings.
##
## Sub-tabs: Events (events_view.gd), Word around town and Luna (later stages),
## and Settings.

const STYLE := preload("res://world/ui/menu_style.gd")
const EVENTS_VIEW := preload("res://mods/story_summary/ui/events_view.gd")
const GOSSIP_VIEW := preload("res://mods/story_summary/ui/gossip_view.gd")
const LUNA_VIEW := preload("res://mods/story_summary/ui/luna_view.gd")
const CHRONICLE_VIEW := preload("res://mods/story_summary/ui/chronicle_view.gd")
const SUBTABS := ["Events", "Word around town", "Luna", "Chronicle", "Settings"]

## Settings shown on the Settings sub-tab: [key, label, help].
const TOGGLES := [
	["notify_icon", "Event icon", "Show a small book icon when a new event is written."],
	["gossip", "Gossip spreads", "Ponies pass what they know to friends they spend time with."],
	["gossip_journal", "Gossip in the journal", "Write a short journal line when gossip is passed on."],
	["luna_ledger", "Luna learns from dreams", "Each night, Luna learns what sleeping ponies know."],
	["luna_profile", "Luna's picture of Anon", "Luna keeps a short profile of Anon, updated at bedtime."],
	["debug", "Debug logging", "Print Story Summary details to the game's log (needs the game's debug mode: Settings > Updates, five presses)."],
]
const REVIEW_LABELS := {"on": "Always", "unreviewed": "Only with unreviewed events", "off": "Never"}

var font_size := 20
var controls: Array = []

var _surface: Node
var _status: Label
var _pages: Array[Control] = []
var _tab_buttons: Array[Button] = []
var _events: VBoxContainer
var _gossip: VBoxContainer
var _luna: VBoxContainer
var _chronicle: VBoxContainer
var _toggles := {}
var _review: OptionButton
var _usage: Label
var _current := 0


func setup(surface: Node) -> void:
	_surface = surface
	font_size = int(surface.get("font_size")) if surface != null and surface.get("font_size") != null else 20
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)

	add_child(_label("Notes on what happened in this world, who knows about it, and what is going around town.", "Muted", font_size - 4))

	var tabs_row := HBoxContainer.new()
	tabs_row.add_theme_constant_override("separation", 6)
	add_child(tabs_row)
	var group := ButtonGroup.new()
	for i in SUBTABS.size():
		var b := Button.new()
		b.text = SUBTABS[i]
		b.toggle_mode = true
		b.button_group = group
		b.theme_type_variation = "Tab"
		b.add_theme_font_size_override("font_size", font_size - 3)
		b.custom_minimum_size = Vector2(0, font_size * 1.8)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_show.bind(i))
		tabs_row.add_child(b)
		_tab_buttons.append(b)
		controls.append(b)

	_status = _label("", "Muted", font_size - 4)
	add_child(_status)

	_events = EVENTS_VIEW.new()
	_events.setup(font_size)
	_pages.append(_events)
	_gossip = GOSSIP_VIEW.new()
	_gossip.setup(font_size)
	_pages.append(_gossip)
	_luna = LUNA_VIEW.new()
	_luna.setup(font_size)
	_pages.append(_luna)
	_chronicle = CHRONICLE_VIEW.new()
	_chronicle.setup(font_size)
	_pages.append(_chronicle)
	_pages.append(_build_settings())
	for page in _pages:
		add_child(page)

	var mod := _mod()
	if mod != null and mod.has_signal("changed") and not mod.changed.is_connected(refresh):
		mod.changed.connect(refresh)
	_show(0)


func refresh() -> void:
	if not is_instance_valid(_status):
		return
	var mod := _mod()
	if mod == null:
		_status.text = "Story Summary is not running. Check that it is switched on under Mods."
		_events.show_info(null, {})
		return
	if not mod.changed.is_connected(refresh):
		mod.changed.connect(refresh)
	var info: Dictionary = mod.call("panel_state")
	var line := str(info.get("status", ""))
	if bool(info.get("has_world", false)):
		line += "  Day %d. Events: %d. Conversations: %d (%d ongoing)." % [int(info.get("day", 0)), int(info.get("event_count", 0)), int(info.get("chain_count", 0)), int(info.get("open_count", 0))]
	_status.text = line + "  (v%s)" % str(info.get("version", ""))
	if _current == 0:
		_events.show_info(mod, info)
	elif _current == 1:
		_gossip.show_info(mod, info)
	elif _current == 2:
		_luna.show_info(mod, info)
	elif _current == 3:
		_chronicle.show_info(mod, info)
	_sync_settings(mod, info)


func _show(index: int) -> void:
	_current = index
	for i in _pages.size():
		_pages[i].visible = i == index
		_tab_buttons[i].set_pressed_no_signal(i == index)
	refresh()


func _build_placeholder(text: String) -> Control:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(_label(text + "\n\n(Coming in a later build.)", "Muted", font_size - 3))
	return box


# --- Settings ------------------------------------------------------------------

func _build_settings() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	_usage = _label("", "Muted", font_size - 4)
	box.add_child(_usage)

	for row: Array in TOGGLES:
		var key := str(row[0])
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 10)
		var texts := VBoxContainer.new()
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.add_child(_label(str(row[1]), "", font_size - 2))
		texts.add_child(_label(str(row[2]), "Muted", font_size - 5))
		line.add_child(texts)
		var check := CheckButton.new()
		check.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		check.toggled.connect(_on_toggle.bind(key))
		line.add_child(check)
		box.add_child(line)
		_toggles[key] = check
		controls.append(check)

	var review_line := HBoxContainer.new()
	review_line.add_theme_constant_override("separation", 10)
	var review_texts := VBoxContainer.new()
	review_texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	review_texts.add_child(_label("Review before sleep", "", font_size - 2))
	review_texts.add_child(_label("Show the day's events before the wake-time picker.", "Muted", font_size - 5))
	review_line.add_child(review_texts)
	_review = OptionButton.new()
	_review.add_theme_font_size_override("font_size", font_size - 3)
	for key: String in REVIEW_LABELS:
		_review.add_item(str(REVIEW_LABELS[key]))
		_review.set_item_metadata(_review.item_count - 1, key)
	_review.item_selected.connect(_on_review)
	review_line.add_child(_review)
	box.add_child(review_line)
	controls.append(_review)

	var reset := Button.new()
	reset.text = "Reset Story Summary settings"
	reset.add_theme_font_size_override("font_size", font_size - 4)
	reset.custom_minimum_size = Vector2(0, font_size * 1.6)
	reset.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	reset.pressed.connect(_on_reset)
	box.add_child(reset)
	controls.append(reset)

	box.add_child(_label("More settings (timings, budgets, dream length) will be added as their features are built.", "Muted", font_size - 5))
	return box


func _sync_settings(mod: Node, info: Dictionary) -> void:
	var settings: Variant = mod.get("settings")
	if settings == null:
		return
	for key: String in _toggles:
		(_toggles[key] as CheckButton).set_pressed_no_signal(bool(settings.get_value(key)))
	if is_instance_valid(_review):
		var want := str(settings.get_value("review_window"))
		for i in _review.item_count:
			if str(_review.get_item_metadata(i)) == want:
				_review.select(i)
	if is_instance_valid(_usage):
		var usage: Dictionary = (info.get("stats", {}) as Dictionary).get("usage", {})
		var all: Dictionary = usage.get("events", {})
		var today: Dictionary = usage.get("day_%d" % int(info.get("day", 0)), {})
		if all.is_empty():
			_usage.text = "AI use in this world: none yet."
		else:
			_usage.text = "AI use in this world (write-ups): today %d request%s, %s in / %s out tokens; all time %d requests, %s in / %s out." % [
				int(today.get("calls", 0)), "" if int(today.get("calls", 0)) == 1 else "s",
				_thousands(int(today.get("input", 0))), _thousands(int(today.get("output", 0))),
				int(all.get("calls", 0)), _thousands(int(all.get("input", 0))), _thousands(int(all.get("output", 0)))]
		for pair in [["chronicle", "Chronicle"], ["luna", "Luna's notes"]]:
			var row: Dictionary = usage.get(pair[0], {})
			if not row.is_empty():
				_usage.text += "\n%s: %d request%s, %s in / %s out." % [pair[1], int(row.calls), "" if int(row.calls) == 1 else "s", _thousands(int(row.input)), _thousands(int(row.output))]


func _on_toggle(on: bool, key: String) -> void:
	var settings := _settings()
	if settings != null:
		settings.set_value(key, on)


func _on_review(index: int) -> void:
	var settings := _settings()
	if settings != null:
		settings.set_value("review_window", str(_review.get_item_metadata(index)))


func _on_reset() -> void:
	var settings := _settings()
	if settings != null:
		settings.reset()


# --- Helpers -------------------------------------------------------------------

func _mod() -> Node:
	if not is_inside_tree():
		return null
	return get_tree().get_first_node_in_group("story_summary_mod")


func _settings() -> RefCounted:
	var mod := _mod()
	return mod.get("settings") as RefCounted if mod != null else null


func _label(text: String, variation: String, size: int) -> Label:
	var l := STYLE.label(text, variation, size)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


static func _thousands(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return s + out
