extends Control
## Settings → Names lists only changed display names and pre-existing
## player overrides. Unchanged residents still participate in validation.
## A row shows the name in that pony's colours: a chip in her coat colour with a
## rim in her mane colour, and the text in her mane colour when it reads on the coat (contrast
## MIN_CONTRAST), else her mane colour moved toward dark or light until it reads. Mane colours come
## from the identity resources, loaded on worker threads the first time the tab opens.
## Choosing a character shows her picture beside the list: the still portrait of "Who lives where"
## (world/ui/population/pictures.gd). It is an image, so nothing renders per frame, also on the
## standalone Quest. Enter or Save saves the name in the field through world/names/names.gd to
## user://names.json only; name tags, labels, prompts and the voice follow at once (Names.changed).
## Mouse, keyboard focus, gamepad focus (settings_page.gd
## focusables) and the VR ray with the on-panel keyboard (settings_menu.gd) all use plain controls.

const NAMES := preload("res://world/names/names.gd")
const ROSTER := preload("res://world/names/name_roster.gd")
const PICTURES := preload("res://world/ui/population/pictures.gd")
const STYLE := preload("res://world/ui/menu_style.gd")
const ICON := preload("res://world/ui/menu_icon.gd")
## Loaded at run time, not preloaded: the Horseville Overhaul pack replaces them.
const CHOICES := "res://world/population/population_choices.gd"
## The longest name a player may give. The longest name in the game has 19 characters; name tags,
## cards and captions trim longer text.
const MAX_LENGTH := 24
## The text-to-chip contrast a name keeps (WCAG AA for normal text).
const MIN_CONTRAST := 4.5
## Characters a name may not hold: the AI's action tags and the table's {key} slots use them.
const REFUSED := "[]{}<>|\\\""
## The pony whose colours pony_identity.gd has as its defaults.
const DEFAULTS_OWNER := "blue_fast"
## id -> [coat, mane] from her identity resource, kept for the session (alpha 0: not known).
static var _colours: Dictionary = {}

## The settings page (world/ui/settings_page.gd): font_size, _button() and _redraw().
var page: Control
var font_size := 20
## Stick focus order (settings_page.gd focusables): the search, the rows shown, then the editor.
var controls: Array[Control]:
	get = _focus_order
var _search: LineEdit
var _scroll: ScrollContainer
var _list: VBoxContainer
var _headings: Array[Label] = []
var _picture: TextureRect
var _chip: PanelContainer
var _name: Label
var _note: Label
var _field: LineEdit
var _apply: Button
var _reset: Button
var _reset_all: Button
var _confirm: VBoxContainer
var _yes: Button
var _no: Button
var _status: Label
var _empty: Label
var _preset: Button
## One row each: {key, kind, fallback (the game's name), coat, mane, row, chip, label, mark}.
var _entries: Array[Dictionary] = []
var _by_key: Dictionary = {}
var _selected := ""
## Identity path -> the ids that wait for its colours (ResourceLoader threaded requests).
var _loading: Dictionary = {}


func setup(surface: Control) -> void:
	page = surface
	var size_value: Variant = surface.get("font_size")
	if size_value is int: font_size = size_value
	theme = STYLE.theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)
	var box := VBoxContainer.new(); box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.add_theme_constant_override("separation", 8); add_child(box)
	var about := STYLE.label("Choose a name to edit. Your changes apply to labels and dialogue.", "Muted", font_size - 4)
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; box.add_child(about)
	_search = LineEdit.new(); _search.placeholder_text = "Find a name or nickname"; _search.clear_button_enabled = true
	_search.right_icon = ICON.texture("search", font_size)
	_search.custom_minimum_size.y = font_size * 2.0; _search.add_theme_font_size_override("font_size", font_size - 1)
	_search.text_changed.connect(func(_text: String) -> void: _filter())
	_search.text_submitted.connect(func(_text: String) -> void:
		if _field.editable: _field.grab_focus())
	_watch(_search); box.add_child(_search)
	var body := HBoxContainer.new(); body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14); box.add_child(body)
	_scroll = ScrollContainer.new(); _scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED; _scroll.follow_focus = true
	_scroll.get_v_scroll_bar().value_changed.connect(func(_value: float) -> void: _redraw())
	body.add_child(_scroll)
	var holder := MarginContainer.new(); holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side: Array in [["left", 6], ["right", 12], ["top", 4], ["bottom", 4]]: holder.add_theme_constant_override("margin_" + str(side[0]), int(side[1]))
	_scroll.add_child(holder)
	_list = VBoxContainer.new(); _list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 1); holder.add_child(_list)
	_build_detail(body, clampf((surface.size.x - 250.0) * 0.38, 240.0, 362.0))
	hide()


## The column beside the list: picture, name chip, the field, the buttons and the status line.
func _build_detail(body: HBoxContainer, width: float) -> void:
	var side := ScrollContainer.new(); side.custom_minimum_size.x = width
	side.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED; side.follow_focus = true
	side.get_v_scroll_bar().value_changed.connect(func(_value: float) -> void: _redraw())
	# The VR keyboard shortens the page after the field takes focus: the field stays in sight.
	side.resized.connect(func() -> void:
		if is_instance_valid(_picture):
			_picture.custom_minimum_size = Vector2.ONE * (48.0 if side.size.y < 320.0 else 162.0)
		if is_instance_valid(_field) and _field.has_focus(): side.ensure_control_visible.call_deferred(_field))
	body.add_child(side)
	var detail := VBoxContainer.new(); detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.add_theme_constant_override("separation", 8); side.add_child(detail)
	_picture = TextureRect.new(); _picture.custom_minimum_size = Vector2.ONE * 162.0
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; _picture.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	detail.add_child(_picture)
	_chip = PanelContainer.new(); _chip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER; detail.add_child(_chip)
	_name = Label.new(); _name.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_name.add_theme_font_override("font", STYLE.BOLD); _name.add_theme_font_size_override("font_size", font_size + 4)
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; _chip.add_child(_name)
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name.custom_minimum_size.x = width - 72.0
	_note = STYLE.label("", "Muted", font_size - 4); _note.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; _note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	detail.add_child(_note)
	_field = LineEdit.new(); _field.max_length = MAX_LENGTH; _field.placeholder_text = "Type a new name"
	_field.clear_button_enabled = true
	_field.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_field.select_all_on_focus = true
	_field.text_changed.connect(func(_text: String) -> void:
		_status.text = ""
		_cancel_reset_all()
		_redraw())
	_field.custom_minimum_size.y = font_size * 2.0; _field.add_theme_font_size_override("font_size", font_size)
	_field.text_submitted.connect(func(_text: String) -> void: _apply_name())
	_watch(_field); detail.add_child(_field)
	var buttons := HBoxContainer.new(); buttons.add_theme_constant_override("separation", 8); detail.add_child(buttons)
	_apply = _button(buttons, "Save", _apply_name, "check")
	_apply.theme_type_variation = "Primary"
	_reset = _button(buttons, "Reset", _reset_one, "refresh")
	for button: Button in [_apply, _reset]: button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status = STYLE.label("", "Muted", font_size - 4); _status.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; detail.add_child(_status)
	_preset = _button(detail, "", _use_alias, "")
	_preset.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_preset.theme_type_variation = "Ghost"
	_preset.clip_text = true
	_preset.hide()
	var gap := Control.new(); gap.custom_minimum_size.y = font_size * 0.5; detail.add_child(gap)
	_reset_all = _button(detail, "Reset all names", _ask_reset_all, "trash")
	_confirm = VBoxContainer.new(); _confirm.add_theme_constant_override("separation", 6); detail.add_child(_confirm)
	var question := STYLE.label("Reset all your custom names?", "Warn", font_size - 3)
	question.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; _confirm.add_child(question)
	var answers := HBoxContainer.new(); answers.add_theme_constant_override("separation", 8); _confirm.add_child(answers)
	_yes = _button(answers, "Reset all", _reset_every, "")
	_yes.theme_type_variation = "Danger"
	_no = _button(answers, "Cancel", _cancel_reset_all, "")
	for button: Button in [_yes, _no]: button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_confirm.hide()


## The page's own button (redraws a SubViewport panel on hover and focus), with a picture.
func _button(parent: Node, text: String, callback: Callable, icon_kind: String) -> Button:
	var button: Button = page.call("_button", parent, text, callback) if page != null and page.has_method("_button") else null
	if button == null:
		button = Button.new(); button.text = text; button.pressed.connect(callback); parent.add_child(button)
	button.custom_minimum_size.y = font_size * 1.9
	button.add_theme_font_size_override("font_size", font_size - 2)
	if not icon_kind.is_empty(): button.icon = ICON.texture(icon_kind, font_size)
	return button


func _watch(control: Control) -> void:
	control.focus_entered.connect(_redraw); control.mouse_entered.connect(_redraw); control.mouse_exited.connect(_redraw)


func _enter_tree() -> void:
	var names := get_node_or_null("/root/Names")
	if names != null and not names.is_connected("changed", _on_names_changed): names.connect("changed", _on_names_changed)


func _exit_tree() -> void:
	var names := get_node_or_null("/root/Names")
	if names != null and names.is_connected("changed", _on_names_changed): names.disconnect("changed", _on_names_changed)
	# No load stays open when the page goes: each threaded request is collected.
	for path: String in _loading.keys(): ResourceLoader.load_threaded_get(path)
	_loading.clear()
	set_process(false)


## The active names table is the complete edit list. A mod may restore
## the original labels, but the same records remain editable in that case.
func open() -> void:
	_search.text = ""
	_fill()
	show()
	_scroll.scroll_vertical = 0
	_redraw()


func _fill() -> void:
	for child in _list.get_children():
		_list.remove_child(child); child.queue_free()
	_entries.clear(); _by_key.clear(); _headings.clear()
	var ponies: Array[Dictionary] = []
	var others: Array[Dictionary] = []
	for key: String in NAMES.keys():
		if NAMES.display_name(key).is_empty(): continue
		var kind := NAMES.kind(key)
		if kind == "character": ponies.append(_entry(key, kind))
		else: others.append(_entry(key, kind))
	ponies.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _shown(a).naturalnocasecmp_to(_shown(b)) < 0)
	others.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.kind != b.kind: return a.kind == "place"
		return a.key < b.key)
	if not others.is_empty():
		_heading("Places and words")
		for entry: Dictionary in others: _add_row(entry)
	if not ponies.is_empty():
		_heading("Ponies")
		for entry: Dictionary in ponies: _add_row(entry)
	_empty = STYLE.label("No matching names", "Muted", font_size - 2)
	_list.add_child(_empty)
	_request_colours()
	_filter(true)
	_update_reset_all()


func _entry(key: String, kind: String) -> Dictionary:
	# The game's name: the table's (with mods), else her own name in the roster.
	var fallback := NAMES.default_name(key)
	if fallback.is_empty():
		var originals := ROSTER.originals(key)
		fallback = originals[0] if not originals.is_empty() else key
	var colours: Array = _colours.get(key, [ROSTER.coat(key), Color(0, 0, 0, 0)])
	return {"key": key, "kind": kind, "fallback": fallback, "coat": colours[0], "mane": colours[1]}


func _shown(entry: Dictionary) -> String:
	return NAMES.display_name(str(entry.key), str(entry.fallback))


func _heading(text: String) -> void:
	var label := STYLE.label(text.to_upper(), "Faint", font_size - 6)
	if not _headings.is_empty():
		var gap := Control.new(); gap.custom_minimum_size.y = font_size * 0.5; _list.add_child(gap)
		label.set_meta("gap", gap)
	_list.add_child(label); _headings.append(label)


func _add_row(entry: Dictionary) -> void:
	var key := str(entry.key)
	var row := Button.new(); row.theme_type_variation = "Tab"; row.toggle_mode = true
	row.focus_mode = Control.FOCUS_ALL; row.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	row.custom_minimum_size = Vector2(0, font_size * (2.1 if page.size.x < 1000.0 else 1.82)); row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.set_meta("no_sparkle", true); row.set_meta("section", _headings.size() - 1)
	row.pressed.connect(_select.bind(key))
	_watch(row)
	var line := HBoxContainer.new(); line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 12; line.offset_right = -10
	line.add_theme_constant_override("separation", 10); row.add_child(line)
	var chip := PanelContainer.new(); chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER; line.add_child(chip)
	var label := Label.new(); label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.add_theme_font_override("font", STYLE.BOLD); label.add_theme_font_size_override("font_size", font_size)
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	chip.add_child(label)
	var mark := STYLE.label("", "Faint", font_size - 6); mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	mark.clip_text = true
	mark.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER; line.add_child(mark)
	line.resized.connect(_fit_label.bind(label, line))
	_list.add_child(row)
	entry.merge({"row": row, "chip": chip, "label": label, "mark": mark})
	_entries.append(entry); _by_key[key] = entry
	_paint(entry)


func _fit_label(label: Label, line: HBoxContainer) -> void:
	var width := label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	label.custom_minimum_size.x = clampf(ceilf(width) + 3.0, 0.0, maxf(40.0, line.size.x - 48.0))


## One row's name in its colours, and "your name" beside it when the player gave it.
func _paint(entry: Dictionary) -> void:
	var label: Label = entry.label
	if not is_instance_valid(label): return
	label.text = _shown(entry)
	_fit_label(label, (entry.chip as Control).get_parent() as HBoxContainer)
	var look := _look(entry)
	(entry.chip as PanelContainer).add_theme_stylebox_override("panel", STYLE.rounded(STYLE.box(look.fill, look.rim, 2, 99, 14, 2)))
	label.add_theme_color_override("font_color", look.ink)
	(entry.mark as Label).text = "your name" if NAMES.has_user_name(str(entry.key)) else ""


## {fill, rim, ink}: her coat, her mane and readable text; places and words get a quiet chip.
func _look(entry: Dictionary) -> Dictionary:
	var coat: Color = entry.coat
	var mane: Color = entry.mane
	if entry.kind != "character" or coat.a <= 0.0:
		var rim := STYLE.SKY if entry.kind == "place" else (STYLE.BUTTER if entry.kind == "term" else STYLE.FAINT)
		return {"fill": Color(1, 1, 1, 0.08), "rim": Color(rim, 0.7), "ink": STYLE.CREAM}
	return {"fill": coat, "rim": mane if mane.a > 0.0 else coat.darkened(0.35), "ink": ink_for(coat, mane)}


## The text colour for a name on her coat: her mane colour when it reads (MIN_CONTRAST), else that
## colour moved step by step toward the darker or lighter end, whichever reads better on the coat.
static func ink_for(coat: Color, mane: Color) -> Color:
	coat = Color(coat, 1.0)
	var toward := STYLE.INK if contrast(STYLE.INK, coat) >= contrast(Color.WHITE, coat) else Color.WHITE
	if mane.a > 0.0:
		for step in 9:
			var ink := Color(mane, 1.0).lerp(toward, step / 8.0)
			if contrast(ink, coat) >= MIN_CONTRAST: return ink
	return toward


## WCAG contrast ratio of two colours, 1 to 21.
static func contrast(a: Color, b: Color) -> float:
	var la := _luminance(a)
	var lb := _luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


static func _luminance(colour: Color) -> float:
	var linear := colour.srgb_to_linear()
	return 0.2126 * linear.r + 0.7152 * linear.g + 0.0722 * linear.b


## Mane and coat colours from the identity resources, on worker threads (first open only).
func _request_colours() -> void:
	for entry: Dictionary in _entries:
		var key := str(entry.key)
		if entry.kind != "character" or _colours.has(key): continue
		var path := ROSTER.identity_path(key)
		if path.is_empty():
			# A mod's resident: the identity her scene carries (read once per session).
			_colours[key] = _identity_colours((load(CHOICES) as GDScript).call("scene_identity", key), entry.coat)
			_recolour(key)
			continue
		if not _loading.has(path):
			if ResourceLoader.load_threaded_request(path) != OK: continue
			_loading[path] = []
		if key not in _loading[path]: (_loading[path] as Array).append(key)
	set_process(not _loading.is_empty())


func _process(_delta: float) -> void:
	for path: String in _loading.keys():
		var state := ResourceLoader.load_threaded_get_status(path)
		if state == ResourceLoader.THREAD_LOAD_IN_PROGRESS: continue
		var identity: Resource = ResourceLoader.load_threaded_get(path) if state == ResourceLoader.THREAD_LOAD_LOADED else null
		for key: String in _loading[path]:
			_colours[key] = _identity_colours(identity, ROSTER.coat(key))
			_recolour(key)
		_loading.erase(path)
	if _loading.is_empty():
		set_process(false)
		_redraw()


static func _identity_colours(identity: Resource, coat: Color) -> Array:
	var mane := Color(0, 0, 0, 0)
	if identity != null:
		var fill: Variant = _own_colour(identity, "coat_fill")
		if fill is Color: coat = fill
		var line: Variant = _own_colour(identity, "mane_line")
		if line is Color: mane = line
		# Her texture uses a blue band rather than the default mane_line field.
		elif str(identity.get("id")) == "celeste": mane = Color("45b7dd")
	return [coat, mane]


## An identity's colour, or null when she leaves it at the script's default: pony_identity.gd's
## defaults are DEFAULTS_OWNER's colours, which are not hers (the princesses' and Zecora's manes,
## Spike).
static func _own_colour(identity: Resource, field: String) -> Variant:
	var value: Variant = identity.get(field)
	if not value is Color: return null
	var script := identity.get_script() as Script
	if str(identity.get("id")) != DEFAULTS_OWNER and script != null and script.get_property_default_value(field) == value: return null
	return Color(value, 1.0)


func _recolour(key: String) -> void:
	var entry: Dictionary = _by_key.get(key, {})
	if entry.is_empty(): return
	entry.coat = _colours[key][0]; entry.mane = _colours[key][1]
	_paint(entry)
	if key == _selected: _show_detail(false)


## Rows whose shown name, game name or id holds the search words.
func _filter(reload := false) -> void:
	var needle := _search.text.strip_edges().to_lower().replace("_", " ")
	var first := ""
	var selected_visible := false
	var shown_in: Array[bool] = []
	shown_in.resize(_headings.size())
	for entry: Dictionary in _entries:
		var row: Button = entry.row
		var hay := " ".join([_shown(entry), entry.fallback, str(entry.key).replace("_", " "),
			NAMES.original_name(entry.key), " ".join(NAMES.aliases(entry.key))])
		row.visible = needle.is_empty() or hay.to_lower().contains(needle) or NAMES.key_for(needle) == entry.key
		if row.visible and first.is_empty(): first = entry.key
		if row.visible and entry.key == _selected: selected_visible = true
		var section := int(row.get_meta("section", 0))
		if row.visible and section >= 0 and section < shown_in.size(): shown_in[section] = true
	for i in _headings.size():
		_headings[i].visible = shown_in[i]
		if _headings[i].has_meta("gap"): (_headings[i].get_meta("gap") as Control).visible = shown_in[i]
	_empty.visible = first.is_empty()
	if reload or not selected_visible: _select(_selected if selected_visible else first)
	if _search.has_focus(): _scroll.scroll_vertical = 0
	_redraw()


func _select(key: String) -> void:
	if not key.is_empty() and not _by_key.has(key): return
	_selected = key
	for entry: Dictionary in _entries: (entry.row as Button).set_pressed_no_signal(entry.key == key)
	_cancel_reset_all()
	_status.text = ""
	_show_detail(true)
	_redraw()


## The chosen name beside the list; `fill_field` puts its name in the field (not while typing).
func _show_detail(fill_field: bool) -> void:
	var entry: Dictionary = _by_key.get(_selected, {})
	var empty := entry.is_empty()
	_field.editable = not empty; _apply.disabled = empty
	_picture.visible = not empty
	_chip.visible = not empty
	_preset.hide()
	if empty:
		_field.text = ""
		_picture.texture = null; _name.text = ""; _note.text = ""; _reset.disabled = true
		return
	var key := str(entry.key)
	if entry.kind == "character":
		_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_picture.texture = PICTURES.card_texture(key)
	else:
		_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_picture.texture = ICON.texture("globe" if entry.kind == "place" else "tag", 96)
	var look := _look(entry)
	_chip.add_theme_stylebox_override("panel", STYLE.rounded(STYLE.box(look.fill, look.rim, 3, 99, 18, 4)))
	_name.text = _shown(entry)
	_name.add_theme_color_override("font_color", look.ink)
	var own := NAMES.has_user_name(key)
	_note.text = "Default · %s" % entry.fallback if own else "Display name"
	_note.show()
	var history := NAMES.aliases(key)
	if not history.is_empty() and history[0] != entry.fallback and history[0] != _shown(entry):
		_preset.text = "Use " + history[0]
		_preset.show()
	_reset.disabled = not own
	if fill_field: _field.text = _shown(entry)


## A name as the player typed it, made safe: no control characters or brackets, one space between
## words, at most MAX_LENGTH characters.
static func clean(text: String) -> String:
	var kept := ""
	for c: String in text:
		if c.unicode_at(0) < 32 or REFUSED.contains(c): kept += " "
		else: kept += c
	return " ".join(kept.split(" ", false)).left(MAX_LENGTH).strip_edges()


## Why a name cannot be used for `key`, or "".
func _problem(key: String, wanted: String) -> String:
	if wanted.is_empty() or RegEx.create_from_string("[\\p{L}\\p{N}]").search(wanted) == null: return "Enter at least one letter or number."
	var holder := NAMES.key_for(wanted)
	if (not holder.is_empty() and holder != key) or ROSTER.in_use(wanted, key): return "Another name already uses \"%s\"." % wanted
	for entry: Dictionary in _entries:
		if entry.key != key and _shown(entry).to_lower() == wanted.to_lower(): return "Another name already uses \"%s\"." % wanted
	return ""


func _use_alias() -> void:
	var history := NAMES.aliases(_selected)
	if history.is_empty(): return
	_field.text = history[0]
	_apply_name()


func _save_failed() -> void:
	_say("Couldn’t save. Your previous name is still in use.")


func _apply_name() -> void:
	var entry: Dictionary = _by_key.get(_selected, {})
	if entry.is_empty(): return
	var key := str(entry.key)
	var wanted := clean(_field.text)
	var problem := _problem(key, wanted)
	if not problem.is_empty():
		_say(problem); return
	_field.text = wanted; _field.caret_column = wanted.length()
	if wanted == _shown(entry):
		_say("No change."); return
	if not NAMES.set_display_name(key, "" if wanted == str(entry.fallback) else wanted):
		_save_failed()
		return
	_after_change(key)
	_field.release_focus()
	_say("Saved “%s”." % wanted)


func _reset_one() -> void:
	var entry: Dictionary = _by_key.get(_selected, {})
	if entry.is_empty() or not NAMES.has_user_name(str(entry.key)): return
	var key := str(entry.key)
	if not NAMES.reset_display_name(key):
		_save_failed()
		return
	_after_change(key)
	_say("Restored “%s”." % entry.fallback)


func _ask_reset_all() -> void:
	_reset_all.hide(); _confirm.show(); _status.text = ""
	if _reset_all.has_focus() or get_viewport().gui_get_focus_owner() == null: _no.grab_focus()
	_redraw()


func _cancel_reset_all() -> void:
	if _confirm == null or not _confirm.visible: return
	var had_focus := _yes.has_focus() or _no.has_focus()
	_confirm.hide(); _reset_all.show()
	if had_focus: _reset_all.grab_focus()
	_redraw()


func _reset_every() -> void:
	if not NAMES.reset_all():
		_save_failed()
		return
	_after_change("")
	_cancel_reset_all()
	_say("All custom names reset.")


## Without the Names autoload (a bare test) the rows follow here; with it, its changed signal does.
func _after_change(key: String) -> void:
	if get_node_or_null("/root/Names") == null: _on_names_changed(key)


func _on_names_changed(key: String) -> void:
	if _empty == null: return
	if _by_key.size() != NAMES.keys().size() or (not key.is_empty() and not _by_key.has(key)):
		_search.text = ""
		_fill()
		return
	for entry: Dictionary in _entries:
		if key.is_empty() or entry.key == key: _paint(entry)
	if key.is_empty() or key == _selected: _show_detail(true)
	if not _search.text.is_empty() and not _search.has_focus():
		_search.text = ""
		_filter()
		if _by_key.has(_selected): _scroll.ensure_control_visible.call_deferred(_by_key[_selected].row)
	_update_reset_all()
	_redraw()


func _update_reset_all() -> void:
	var any := false
	for entry: Dictionary in _entries: any = any or NAMES.has_user_name(str(entry.key))
	_reset_all.disabled = not any


func _say(text: String) -> void:
	_status.text = text
	_redraw()


func _focus_order() -> Array[Control]:
	var out: Array[Control] = []
	out.append(_search)
	for entry: Dictionary in _entries:
		var row: Button = entry.row
		if is_instance_valid(row) and row.visible: out.append(row)
	out.append_array([_field, _apply, _reset])
	if _preset.visible: out.append(_preset)
	if _confirm.visible: out.append_array([_yes, _no])
	else: out.append(_reset_all)
	return out


func _redraw() -> void:
	if is_instance_valid(page) and page.has_method("_redraw"): page.call("_redraw")
