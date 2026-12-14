extends Node

## Voice Changer: the "Voice Changer" tab in Settings. Two pages, Base Game and Modded, with one row per pony that has a profile, in the world or not:
## a box for a voice id or speaker number, a list to borrow another pony's voice, and a button to put its own back.
## A change is used from the pony's next line on.

const STYLE := preload("res://world/ui/menu_style.gd")
const VOICES := preload("res://mods/voice_changer/store.gd")
const PAGE := "res://world/ui/settings_page.gd"
const TAB_GROUP := "mod_settings_tab"
const TITLE := "Voice Changer"
const ICON_KIND := "music"

var _pages := {}


func _ready() -> void:
	Mods.on_node(PAGE, _attach)


func _exit_tree() -> void:
	for page: Variant in _pages:
		var row: Dictionary = _pages[page]
		if is_instance_valid(page) and page.get("_tab_order") is Array:
			(page.get("_tab_order") as Array).erase(row.button)
		if is_instance_valid(row.get("list")): row.list.queue_free()
		if is_instance_valid(row.get("button")): row.button.queue_free()
	_pages.clear()


func _attach(page: Node) -> void:
	_add.call_deferred(page)


func _add(page: Node) -> void:
	for attempt in 120:
		if not is_instance_valid(page) or not page.is_inside_tree() or _pages.has(page):
			return
		if page.get("_lists") is Array and not (page.get("_lists") as Array).is_empty():
			break
		await get_tree().process_frame
		if not is_inside_tree(): return
	if not is_instance_valid(page) or not page.is_inside_tree() or _pages.has(page):
		return
	if not _page_ready(page):
		push_warning("[voice_changer] settings page is incompatible; the Voice Changer tab was not added")
		return
	var lists: Array = page.get("_lists")
	var tabs: Array = page.get("_tabs")
	var side := (page.get("_side_scroll") as Node).get_child(0) as Control
	var button: Button = page.call("_button", side, TITLE, _open.bind(page))
	var size: int = page.get("font_size")
	button.theme_type_variation = "Tab"
	button.toggle_mode = true
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.clip_text = true
	button.custom_minimum_size = Vector2(0, size * 2.05)
	button.add_theme_font_size_override("font_size", size - 2)
	button.icon = page.call("_icon_texture", ICON_KIND)
	button.set_meta("icon_kind", ICON_KIND)
	button.set_meta("no_sparkle", true)
	var updates := int(page.call("_tab_index", "Updates"))
	if updates >= 0 and updates < tabs.size() and tabs[updates] is Button:
		side.move_child(button, (tabs[updates] as Button).get_index() + 1)
	var list := VBoxContainer.new()
	list.name = "VoiceChangerSettings"
	list.add_theme_constant_override("separation", 6)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.hide()
	(lists[0] as Node).get_parent().add_child(list)
	list.add_to_group(TAB_GROUP)
	list.set_meta("tab_button", button)
	(page.get("_tab_order") as Array).append(button)
	for other: Variant in lists:
		if other is Control:
			(other as Control).visibility_changed.connect(_base_tab_shown.bind(other, list, button))
	_pages[page] = {"button": button, "list": list, "rows": {}, "ids": [], "status": null, "modded": false, "search": "", "tabs": [], "empty": null}
	page.tree_exiting.connect(func() -> void: _pages.erase(page), CONNECT_ONE_SHOT)
	list.visibility_changed.connect(_refresh.bind(page))


func _page_ready(page: Node) -> bool:
	for property: String in ["_lists", "_tabs", "_tab_order", "_side_scroll", "_scroll", "_tab_title", "_tab_icon", "_row_idle", "font_size", "provider", "prompts", "feedback_notes", "controls_map"]:
		if not property in page: return false
	for method: String in ["_button", "_tab_index", "_icon_texture", "refresh", "_redraw"]:
		if not page.has_method(method): return false
	var lists: Variant = page.get("_lists")
	var side: Variant = page.get("_side_scroll")
	return lists is Array and not lists.is_empty() and lists[0] is Control \
		and is_instance_valid((lists[0] as Node).get_parent()) \
		and page.get("_tabs") is Array and page.get("_tab_order") is Array \
		and side is Node and side.get_child_count() > 0 and side.get_child(0) is Control \
		and page.get("_scroll") is ScrollContainer and page.get("_tab_title") is Label \
		and page.get("_tab_icon") is Control


func _base_tab_shown(shown: Control, list: Control, button: Button) -> void:
	if shown.visible and is_instance_valid(list):
		list.hide()
		if is_instance_valid(button): button.set_pressed_no_signal(false)


func _open(page: Node) -> void:
	if not _pages.has(page): return
	var built: Dictionary = _pages[page]
	var lists: Array = page.get("_lists")
	var tabs: Array = page.get("_tabs")
	for i in lists.size():
		(lists[i] as Control).hide()
		if i < tabs.size() and tabs[i] is Button: (tabs[i] as Button).set_pressed_no_signal(false)
	for other: Node in get_tree().get_nodes_in_group(TAB_GROUP):
		if other == built.list or not page.is_ancestor_of(other): continue
		if other is Control: (other as Control).hide()
		var other_button: Variant = other.get_meta("tab_button", null)
		if other_button is Button: (other_button as Button).set_pressed_no_signal(false)
	for property: String in ["provider", "prompts", "feedback_notes", "controls_map"]:
		var control: Variant = page.get(property)
		if control is Control: (control as Control).hide()
	var warning: Variant = page.get("_mods_warning")
	if warning is Control: (warning as Control).hide()
	(page.get("_scroll") as ScrollContainer).show()
	(page.get("_scroll") as ScrollContainer).scroll_vertical = 0
	(page.get("_tab_title") as Label).text = TITLE
	page.get("_tab_icon").set("kind", ICON_KIND)
	(built.list as Control).show()
	(built.button as Button).set_pressed_no_signal(true)
	_refresh(page)
	page.call("refresh")
	page.call("_redraw")


## The ponies to list: id -> {"name", "own", "modded", "present"}. Every pony with a profile, in the world or not,
## then any with a saved voice that has none.
func _ponies() -> Dictionary:
	var found := {}
	var known := VOICES.listed_ponies(self)
	for id: String in known:
		var profile: Dictionary = known[id].profile
		found[id] = {"name": str(profile.get("name", id)), "own": _own_voice(profile), "modded": bool(known[id].modded),
			"present": bool(known[id].present), "voiced": _own_voice(profile) != "Ponese"}
	for id: String in VOICES.voices:
		if not found.has(id): found[id] = {"name": id.capitalize(), "own": "unknown", "modded": true, "present": false, "voiced": false}
	return found


func _own_voice(profile: Dictionary) -> String:
	var own := str(profile.get("tts_character_id", ""))
	if not own.is_empty(): return own
	if str(profile.get("voice_mode", "")) == "ponese" or int(profile.get("tts_speaker_id", -1)) < 0:
		return str(profile.get("openai_voice", "Ponese"))
	return "speaker %d" % int(profile.get("tts_speaker_id", -1))


func _refresh(page: Variant) -> void:
	if not is_instance_valid(page) or not _pages.has(page): return
	var built: Dictionary = _pages[page]
	if not is_instance_valid(built.list) or not (built.list as Control).visible: return
	var ponies := _ponies()
	var ids: Array = ponies.keys()
	ids.sort_custom(func(a: String, b: String) -> bool:
		var first := str(ponies[a].name).to_lower()
		var second := str(ponies[b].name).to_lower()
		return first < second if first != second else a < b)
	if ids != built.ids: _build(page, ponies, ids)
	for id: String in built.rows:
		var edit: LineEdit = built.rows[id].edit
		if not edit.has_focus(): edit.text = str(VOICES.voices.get(id, ""))
	_show_rows(page)
	page.call("_redraw")


func _build(page: Node, ponies: Dictionary, ids: Array) -> void:
	var built: Dictionary = _pages[page]
	var list: VBoxContainer = built.list
	for child: Node in list.get_children():
		list.remove_child(child)
		child.queue_free()
	built.rows = {}
	built.ids = ids
	var size: int = page.get("font_size")
	var intro := STYLE.label("Give a pony another voice. Type a voice ID from your voice server or a speaker number, or borrow another pony's voice. The pony's next line uses it.", "Faint", size - 4)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	list.add_child(intro)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	list.add_child(bar)
	var group := ButtonGroup.new()
	built.tabs = []
	for modded: bool in [false, true]:
		var count := 0
		for id: String in ids:
			if bool(ponies[id].modded) == modded: count += 1
		var tab := Button.new()
		tab.name = "page_modded" if modded else "page_base"
		tab.text = "%s (%d)" % ["Modded" if modded else "Base Game", count]
		tab.toggle_mode = true
		tab.button_group = group
		tab.set_pressed_no_signal(modded == bool(built.modded))
		tab.add_theme_font_size_override("font_size", size - 2)
		bar.add_child(tab)
		tab.pressed.connect(_page_picked.bind(page, modded))
		built.tabs.append(tab)
	var search := LineEdit.new()
	search.name = "search"
	search.placeholder_text = "Search"
	search.text = str(built.search)
	search.clear_button_enabled = true
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.custom_minimum_size.y = size * 1.8
	search.add_theme_font_size_override("font_size", size - 3)
	bar.add_child(search)
	search.text_changed.connect(_searched.bind(page))
	for id: String in ids:
		var note := "%s  ·  own voice: %s" % [id, str(ponies[id].own)]
		if not bool(ponies[id].present): note += "  ·  not in the world now"
		var line := _card(page, list, str(ponies[id].name), note)
		var edit := LineEdit.new()
		edit.name = "voice_" + id
		edit.placeholder_text = "Own voice"
		edit.max_length = VOICES.LONGEST
		edit.select_all_on_focus = true
		edit.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		edit.custom_minimum_size = Vector2(size * 9.5, size * 1.8)
		edit.add_theme_font_size_override("font_size", size - 3)
		line.add_child(edit)
		edit.text_submitted.connect(_chosen.bind(page, id))
		edit.focus_exited.connect(func() -> void:
			if is_instance_valid(edit): _chosen(edit.text, page, id))
		var pick := OptionButton.new()
		pick.name = "borrow_" + id
		pick.fit_to_longest_item = false
		pick.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pick.custom_minimum_size = Vector2(size * 5.5, size * 1.8)
		pick.add_theme_font_size_override("font_size", size - 3)
		pick.add_item("Borrow…")
		line.add_child(pick)
		# The list of every voiced pony is long, so each row's is only filled when it is opened.
		pick.get_popup().about_to_popup.connect(_fill_borrow.bind(pick, page, id))
		pick.item_selected.connect(_borrowed.bind(pick, page, id))
		var reset := Button.new()
		reset.name = "reset_" + id
		reset.text = "Reset"
		reset.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		reset.add_theme_font_size_override("font_size", size - 3)
		line.add_child(reset)
		reset.pressed.connect(_chosen.bind("", page, id))
		built.rows[id] = {"edit": edit, "card": line.get_parent(), "modded": bool(ponies[id].modded),
			"find": (str(ponies[id].name) + " " + id).to_lower(), "name": str(ponies[id].name), "voiced": bool(ponies[id].voiced)}
	var empty := STYLE.label("", "Faint", size - 3)
	empty.name = "empty"
	list.add_child(empty)
	built.empty = empty
	var status := STYLE.label("", "Faint", size - 4)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	list.add_child(status)
	built.status = status


## Shows the rows of the chosen page (Base Game or Modded) that match the search.
func _show_rows(page: Node) -> void:
	var built: Dictionary = _pages[page]
	var wanted := str(built.search).strip_edges().to_lower()
	var shown := 0
	for id: String in built.rows:
		var row: Dictionary = built.rows[id]
		var visible := bool(row.modded) == bool(built.modded) and (wanted.is_empty() or str(row.find).contains(wanted))
		(row.card as Control).visible = visible
		if visible: shown += 1
	for i in (built.tabs as Array).size():
		(built.tabs[i] as Button).set_pressed_no_signal((i == 1) == bool(built.modded))
	if is_instance_valid(built.empty):
		(built.empty as Label).text = "" if shown > 0 else ("No pony matches the search." if not wanted.is_empty() \
			else ("No modded ponies found." if bool(built.modded) else "No ponies found."))


func _page_picked(page: Node, modded: bool) -> void:
	if not _pages.has(page): return
	_pages[page].modded = modded
	(page.get("_scroll") as ScrollContainer).scroll_vertical = 0
	_show_rows(page)
	page.call("_redraw")


func _searched(text: String, page: Node) -> void:
	if not _pages.has(page): return
	_pages[page].search = text
	_show_rows(page)


func _fill_borrow(pick: OptionButton, page: Node, id: String) -> void:
	if not _pages.has(page) or pick.item_count > 1: return
	var built: Dictionary = _pages[page]
	for other: String in built.ids:
		if other == id or not built.rows.has(other) or not bool(built.rows[other].voiced): continue
		pick.add_item(str(built.rows[other].name))
		pick.set_item_metadata(pick.item_count - 1, other)


func _card(page: Node, list: Node, title: String, description: String) -> HBoxContainer:
	var size: int = page.get("font_size")
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", page.get("_row_idle"))
	list.add_child(card)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	card.add_child(line)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(text)
	var label := STYLE.label(title, "", size)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_child(label)
	var note := STYLE.label(description, "Faint", size - 5)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_child(note)
	return line


func _borrowed(index: int, pick: OptionButton, page: Node, id: String) -> void:
	var other: Variant = pick.get_item_metadata(index)
	pick.select(0)
	if other is String: _chosen(other, page, id)


func _chosen(voice: String, page: Node, id: String) -> void:
	voice = voice.strip_edges()
	if voice == str(VOICES.voices.get(id, "")):
		_refresh(page)
		return
	var saved := VOICES.set_voice(id, voice)
	if _pages.has(page) and is_instance_valid(_pages[page].status):
		(_pages[page].status as Label).text = "" if saved else "Could not save the voice choice. Check the game log."
	if _pages.has(page) and _pages[page].rows.has(id): (_pages[page].rows[id].edit as LineEdit).text = str(VOICES.voices.get(id, ""))
	for other: Variant in _pages.keys():
		_refresh(other)