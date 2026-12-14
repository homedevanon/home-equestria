extends Node
## The mod's tab in Settings: "Your size" (the game's own size up to x1.25, a step at the game's stallion size), "Crouch
## depth", "Carry glow" (subtle, full or off), "Carry wording" (by your race, always hooves or always magic), "Throw a
## carried pony" (off or on), "Shift along with WASD" (on or off), "Crouch key" and "Third-person key" (click, then press
## a key; Escape keeps the old one), the player's for every world (settings.gd). The game's Controls page lists its keys
## from a constant, so these keys are rebound here. The game's tab list is a constant, so the tab is added to each
## settings page as it appears: the pause menu's, the settings menu's and the
## title's pages each get a copy, shown and hidden without its button, so its control is brought up to date while the
## tab is on screen (as its list comes into view and twice a second, paused or not), and the page is redrawn after a
## change. Kept off the page's own lists (`_lists`, `_tabs`): the page's relayout rebuilds those by index.

const NAME := "Pony Player Interactions"
const PAGE := "res://world/ui/settings_page.gd"
const STYLE := preload("res://world/ui/menu_style.gd")
const ICON_KIND := "horseshoe"
const TAB_GROUP := "mod_settings_tab"
const REFRESH_SECONDS := 0.5
## [key, title, caption, values, words].
const GLOW := ["carry_glow", "Carry glow", "The glow on a pony you carry in your magic. Subtle: a flash as you lift and set her down, a faint rim between. Full: the game's magic aura the whole time.",
	["subtle", "full", "off"], ["Subtle", "Full", "Off"]]
const WORDING := ["carry_words", "Carry wording", "How the ponies are told you carry them. By your race: a unicorn in her magic, every other race in the forelegs. Always hooves: in your forelegs. Always magic: in your magic.",
	["race", "hooves", "magic"], ["By your race", "Always hooves", "Always magic"]]
const THROW := ["carry_throw", "Throw a carried pony (hold G, release)", "With a pony in your magic, hold G and let go to throw her, harder the longer you hold (a quick tap still sets her down). Off: G sets her down at once.",
	["off", "on"], ["Off", "On"]]
const SIZE := ["your_size", "Your size", "Your pony's size against the game's own (set by its Pony size preset). The game draws its grown stallions bigger than mares, but your pony at the mare size; \"Like other stallions\" is the game's own stallion size. Grown ponies only; mares may use it too. The ponies are told how you compare with them.",
	["1.0", "1.05", "1.1", "1.15", "stallion", "1.25"], ["Game's own", "×1.05", "×1.10", "×1.15", "Like other stallions", "×1.25"]]
const DEPTH := ["crouch_depth", "Crouch depth", "How low the crouch key takes you (it already goes with your size).",
	["0.6", "1.0", "1.4", "1.8"], ["Shallow", "Normal", "Deep", "Deepest"]]
const SHIFT := ["shuffle", "Shift along with WASD", "While you sit or lie on the ground, or lie in a bed or on a couch, WASD moves you slowly without getting up. Z, X or Q gets you up.",
	["on", "off"], ["On", "Off"]]
const ROWS := [SIZE, GLOW, WORDING, THROW, DEPTH, SHIFT]
const CROUCH_KEY := ["crouch_key", "Crouch key", "Hold it to crouch as a pony: your legs bend, your view drops, and you walk slowly. Click, then press a key (Escape keeps the old one)."]
const VIEW_KEY := ["third_person_key", "Third-person key", "Press it to play with the camera behind your pony, and again to go back. The mouse turns her, the crosshair aims everything, the wheel zooms, hold Alt to look round her. Click, then press a key (Escape keeps the old one)."]
const KEY_ROWS := [CROUCH_KEY, VIEW_KEY]

var settings: Object
## Each page we're on, and its parts: {"button", "list", and per setting "slider_KEY", "shown_KEY" or "key_button_KEY"}.
var _pages := {}
var _odd_page_said := false
var _refresh_in := 0.0
## The page whose key button waits for a key, or null, and which setting it sets.
var _capturing: Variant = null
var _capturing_key := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Mods.on_node(PAGE, func(page: Node) -> void: _add.call_deferred(page))


func _process(delta: float) -> void:
	if _pages.is_empty():
		return
	_refresh_in -= delta
	if _refresh_in > 0.0:
		return
	_refresh_in = REFRESH_SECONDS
	for page: Variant in _pages.keys():
		if is_instance_valid(page):
			_refresh(page)


func _input(event: InputEvent) -> void:
	if _capturing == null or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key := event as InputEventKey
	var code := int(key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode)
	var page: Variant = _capturing
	var setting := _capturing_key if not _capturing_key.is_empty() else str(CROUCH_KEY[0])
	_capturing = null
	_capturing_key = ""
	get_viewport().set_input_as_handled()
	if code != KEY_ESCAPE and code != KEY_NONE and settings != null:
		settings.call("set_value", setting, code)
	for other: Variant in _pages.keys():
		_show_key(other)
	if is_instance_valid(page): (page as Node).call("_redraw")


func _key_text(setting: String) -> String:
	var code := int(settings.call("get_value", setting)) if settings != null else 0
	return "(none)" if code <= 0 else OS.get_keycode_string(code)


func _show_key(page: Variant) -> void:
	if not is_instance_valid(page): return
	for row: Array in KEY_ROWS:
		var button: Variant = (_pages.get(page, {}) as Dictionary).get("key_button_" + str(row[0]))
		if button is Button and is_instance_valid(button):
			(button as Button).text = "Press a key…" if _capturing == page and _capturing_key == str(row[0]) else _key_text(str(row[0]))


func _exit_tree() -> void:
	for page: Variant in _pages.keys():
		if not is_instance_valid(page):
			continue
		var built: Dictionary = _pages[page]
		var order: Variant = (page as Node).get("_tab_order")
		if order is Array:
			(order as Array).erase(built.button)
		for part: String in ["list", "button"]:
			if is_instance_valid(built.get(part)):
				(built.get(part) as Node).queue_free()
	_pages.clear()


func _index(row: Array) -> float:
	var value: String = str(settings.call("get_value", row[0])) if settings != null else ""
	return float(maxi((row[3] as Array).find(value), 0))


func _add(page: Node) -> void:
	if not is_instance_valid(page) or _pages.has(page):
		return
	if not _page_known(page):
		_odd_page()
		return
	var lists: Array = page.get("_lists")
	if lists.is_empty():
		await get_tree().process_frame
		if not is_instance_valid(page) or _pages.has(page):
			return
		if lists.is_empty():
			_add.call_deferred(page)
			return
	if not _page_built(page):
		_odd_page()
		return
	var side := (page.get("_side_scroll") as Node).get_child(0) as Control
	var button: Button = page.call("_button", side, NAME, func() -> void: pass)
	var size: int = page.get("font_size")
	var tabs: Array = page.get("_tabs")
	var at := int(page.call("_tab_index", "Updates"))
	var after: Variant = tabs[at] if at >= 0 and at < tabs.size() else null
	if after is Button and is_instance_valid(after):
		side.move_child(button, (after as Button).get_index() + 1)
	button.theme_type_variation = "Tab"
	button.toggle_mode = true
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.clip_text = true
	button.custom_minimum_size = Vector2(0, size * 2.05)
	button.add_theme_font_size_override("font_size", size - 2)
	button.icon = page.call("_icon_texture", ICON_KIND)
	button.expand_icon = false
	button.set_meta("icon_kind", ICON_KIND)
	button.set_meta("no_sparkle", true)
	var list := VBoxContainer.new()
	list.name = "PonyPlayerInteractionsTab"
	list.add_theme_constant_override("separation", 6)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.hide()
	(lists[0] as Node).get_parent().add_child(list)
	list.add_to_group(TAB_GROUP)
	list.set_meta("tab_button", button)
	(page.get("_tab_order") as Array).append(button)
	for other: Variant in lists:
		if other is Control and is_instance_valid(other):
			(other as Control).visibility_changed.connect(_on_page_list.bind(other, list, button))
	_pages[page] = {"button": button, "list": list}
	page.tree_exiting.connect(func() -> void: _pages.erase(page))
	button.pressed.connect(_open.bind(page))
	list.visibility_changed.connect(_refresh.bind(page))
	_fill(page)


static func _page_known(page: Node) -> bool:
	for part: String in ["_lists", "_tabs", "_tab_order", "_side_scroll", "_scroll", "_tab_title", "_tab_icon", "_row_idle", "_row_hover",
			"font_size", "provider", "prompts", "feedback_notes", "controls_map"]:
		if not part in page:
			return false
	for method: String in ["_button", "_tab_index", "_icon_texture", "refresh", "_redraw"]:
		if not page.has_method(method):
			return false
	return page.get("_lists") is Array


static func _page_built(page: Node) -> bool:
	for part: String in ["_tabs", "_tab_order"]:
		if not page.get(part) is Array:
			return false
	for part: String in ["provider", "prompts", "feedback_notes", "controls_map", "_tab_icon"]:
		if not page.get(part) is Control:
			return false
	for part: String in ["_row_idle", "_row_hover"]:
		if not page.get(part) is StyleBox:
			return false
	var lists: Array = page.get("_lists")
	var side: Variant = page.get("_side_scroll")
	return not lists.is_empty() and lists[0] is Control and (lists[0] as Control).get_parent() != null \
		and side is Node and (side as Node).get_child_count() > 0 and (side as Node).get_child(0) is Control \
		and page.get("_scroll") is ScrollContainer and page.get("_tab_title") is Label and page.get("font_size") is int


func _odd_page() -> void:
	if _odd_page_said:
		return
	_odd_page_said = true
	push_warning("[pony_player_interactions] the settings page isn't as this knows it: no tab on it")


func _on_page_list(shown: Control, list: Control, button: Button) -> void:
	if not shown.visible or not is_instance_valid(list):
		return
	list.hide()
	if is_instance_valid(button):
		button.set_pressed_no_signal(false)


func _open(page: Node) -> void:
	var built: Dictionary = _pages[page]
	var lists: Array = page.get("_lists")
	var tabs: Array = page.get("_tabs")
	for i in lists.size():
		(lists[i] as Control).visible = false
		if i < tabs.size() and tabs[i] != null:
			(tabs[i] as Button).set_pressed_no_signal(false)
	for other: Node in get_tree().get_nodes_in_group(TAB_GROUP):
		if other == built.list or not page.is_ancestor_of(other):
			continue
		(other as Control).visible = false
		var other_button: Variant = other.get_meta("tab_button", null)
		if other_button is Button and is_instance_valid(other_button):
			(other_button as Button).set_pressed_no_signal(false)
	(built.list as Control).visible = true
	(built.button as Button).set_pressed_no_signal(true)
	for part: String in ["provider", "prompts", "feedback_notes", "controls_map"]:
		(page.get(part) as Control).hide()
	var scroll := page.get("_scroll") as ScrollContainer
	scroll.show()
	scroll.scroll_vertical = 0
	(page.get("_tab_title") as Label).text = NAME
	page.get("_tab_icon").set("kind", ICON_KIND)
	_refresh(page)
	page.call("refresh")


## The control as the setting stands now (a change on another page's copy of the tab shows here too), while the tab is
## on screen.
func _refresh(page: Variant) -> void:
	if not is_instance_valid(page):
		return
	var built: Dictionary = _pages.get(page, {})
	var list: Variant = built.get("list")
	if not (list is Control and is_instance_valid(list) and (list as Control).is_visible_in_tree()):
		return
	var redraw := false
	for row: Array in ROWS:
		var slider: Variant = built.get("slider_" + str(row[0]))
		if not (slider is HSlider and is_instance_valid(slider)):
			continue
		var at := _index(row)
		if is_equal_approx((slider as HSlider).value, at):
			continue
		(slider as HSlider).set_value_no_signal(at)
		var shown: Variant = built.get("shown_" + str(row[0]))
		if shown is Label and is_instance_valid(shown):
			(shown as Label).text = str((row[4] as Array)[int(at)])
		redraw = true
	for row: Array in KEY_ROWS:
		var key_button: Variant = built.get("key_button_" + str(row[0]))
		if key_button is Button and is_instance_valid(key_button) and _capturing != page and (key_button as Button).text != _key_text(str(row[0])):
			(key_button as Button).text = _key_text(str(row[0]))
			redraw = true
	if redraw: (page as Node).call("_redraw")


func _fill(page: Node) -> void:
	var built: Dictionary = _pages[page]
	var list: VBoxContainer = built.list
	var size: int = page.get("font_size")
	list.add_child(STYLE.label(NAME, "Muted", size - 2))
	var keys := STYLE.label("As a pony: click a pony's nose to boop it, hold click to stroke, E on her foreleg to hold her hoof, right click her flank to smack it, C beside her (both sitting or lying) to cuddle, click an apple tree's trunk to strike it, G to lift a pony in your magic (hold G: the bridal carry; G again sets her down, or with the throw setting on, hold G and let go to throw her), the wheel on a pony in reach to switch between your hoof and your tongue (with the tongue, click her nose to lick it, hold click anywhere on her coat to lick along it), hold the crouch key to crouch, X to lie down (Ctrl on a bed or couch), held for your side, on open grass hold Space to sleep, WASD while you sit or lie to shift along, the third-person key for the camera behind you (the crosshair aims, Alt looks round).", "Faint", size - 5)
	keys.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	list.add_child(keys)
	for row: Array in ROWS + KEY_ROWS:
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", page.get("_row_idle"))
		card.mouse_filter = Control.MOUSE_FILTER_PASS
		card.mouse_entered.connect(func() -> void:
			card.add_theme_stylebox_override("panel", page.get("_row_hover"))
			page.call("_redraw"))
		card.mouse_exited.connect(func() -> void:
			card.add_theme_stylebox_override("panel", page.get("_row_idle"))
			page.call("_redraw"))
		list.add_child(card)
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 12)
		card.add_child(line)
		var texts := VBoxContainer.new()
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.alignment = BoxContainer.ALIGNMENT_CENTER
		texts.add_theme_constant_override("separation", 1)
		line.add_child(texts)
		var title := STYLE.label(str(row[1]), "", size)
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		texts.add_child(title)
		var caption := STYLE.label(str(row[2]), "Faint", size - 5)
		caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		texts.add_child(caption)
		if row in KEY_ROWS:
			var setting := str(row[0])
			var bind: Button = page.call("_button", line, _key_text(setting), func() -> void:
				_capturing = page
				_capturing_key = setting
				_show_key(page)
				page.call("_redraw"))
			bind.name = str(row[0])
			bind.theme_type_variation = "Key"
			bind.focus_mode = Control.FOCUS_NONE
			bind.custom_minimum_size = Vector2(size * 7.0, size * 2.0)
			bind.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			built["key_button_" + setting] = bind
			continue
		var values: Array = row[3]
		var words: Array = row[4]
		var slider := HSlider.new()
		slider.name = str(row[0])
		slider.min_value = 0.0
		slider.max_value = float(values.size() - 1)
		slider.step = 1.0
		slider.value = _index(row)
		slider.scrollable = false
		slider.focus_mode = Control.FOCUS_ALL
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slider.custom_minimum_size = Vector2(size * 7.0, size * 1.6)
		line.add_child(slider)
		var shown := Label.new()
		shown.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		shown.add_theme_font_override("font", STYLE.BOLD)
		shown.add_theme_font_size_override("font_size", size - 1)
		shown.custom_minimum_size.x = ceilf(STYLE.BOLD.get_string_size("Like other stallions", HORIZONTAL_ALIGNMENT_LEFT, -1, size - 1).x + 8.0)
		shown.text = str(words[int(slider.value)])
		line.add_child(shown)
		built["slider_" + str(row[0])] = slider
		built["shown_" + str(row[0])] = shown
		slider.value_changed.connect(func(at: float) -> void:
			var index := clampi(roundi(at), 0, values.size() - 1)
			if settings != null: settings.call("set_value", str(row[0]), str(values[index]))
			shown.text = str(words[index])
			page.call("_redraw"))
		slider.mouse_entered.connect(func() -> void: page.call("_redraw"))
		slider.mouse_exited.connect(func() -> void: page.call("_redraw"))
