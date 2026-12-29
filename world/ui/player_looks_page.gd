extends ScrollContainer
## Settings > Your looks: the player's lasting looks and manner, and the passing note of the running
## world (world/ai/player_persona.gd). Each has its count, Save and Clear. The chat commands /persona
## and /look change the same two texts. Plain controls, so mouse, stick focus and the VR ray work.
const LOOKS := preload("res://world/ai/player_persona.gd")
const STYLE := preload("res://world/ui/menu_style.gd")
var page: Control
var controls: Array[Control] = []
## "persona" / "look" -> {edit, count, save, clear, limit}
var fields := {}
var _status: Label
var _size := 18


func setup(host: Control) -> void:
	page = host
	_size = clampi(page.font_size - 2, 15, 22)
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED; follow_focus = true
	get_v_scroll_bar().value_changed.connect(func(_v: float) -> void: page._redraw())
	var box := VBoxContainer.new(); box.add_theme_constant_override("separation", 8)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL; add_child(box)
	_field(box, "persona", "Lasting looks and manner", LOOKS.PERSONA_MAX, 150,
		"Height, build, hair, clothes you always wear, how you carry yourself. Kept for every world.",
		"Tall and thin, messy brown hair, a crooked nose, speaks softly")
	_field(box, "look", "On you right now", LOOKS.NOTE_MAX, 70,
		"Something passing. Kept with this world only, until you clear it. In the chat box: /look TEXT, /look clear.",
		"Covered in flour")
	_label(box, "Every pony who talks with you sees both. They cost tokens with every request, so keep them short. Your body and the clothes from the wardrobe stay as they are in the game.", "Muted")
	_status = _label(box, "", "Muted")
	hide()


func _label(box: Node, text: String, variation := "") -> Label:
	var label := STYLE.label(text, variation, _size + 2 if variation == "Subheading" else _size - 1)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(label)
	return label


func _field(box: Node, which: String, title: String, limit: int, height: float, about: String, hint: String) -> void:
	_label(box, title, "Subheading")
	_label(box, about, "Muted")
	var edit := TextEdit.new(); edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	edit.placeholder_text = hint; edit.custom_minimum_size.y = height
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.add_theme_font_size_override("font_size", _size)
	box.add_child(edit); controls.append(edit)
	var line := HBoxContainer.new(); line.add_theme_constant_override("separation", 8); box.add_child(line)
	var count := _label(line, "")
	var save: Button = page._button(line, "Save", _save.bind(which))
	var clear: Button = page._button(line, "Clear", _clear.bind(which))
	for button: Button in [save, clear]:
		button.custom_minimum_size = Vector2(110, 42); controls.append(button)
	fields[which] = {"edit": edit, "count": count, "save": save, "clear": clear, "limit": limit}
	edit.text_changed.connect(_typed.bind(which))


func _world() -> Node:
	return LOOKS.world_of(get_tree().get_first_node_in_group("conversation_director")) if is_inside_tree() else null


func _held(which: String) -> String:
	return LOOKS.persona(get_tree()) if which == "persona" else LOOKS.note(_world())


func open() -> void:
	_status.text = ""
	for which: String in fields:
		(fields[which].edit as TextEdit).text = _held(which)
		_count(which)
	show()


## Typing past the limit is refused: the text is cut and the caret stays.
func _typed(which: String) -> void:
	var edit: TextEdit = fields[which].edit
	var limit := int(fields[which].limit)
	if edit.text.length() > limit:
		var row := edit.get_caret_line(); var column := edit.get_caret_column()
		edit.text = edit.text.left(limit)
		edit.set_caret_line(mini(row, edit.get_line_count() - 1)); edit.set_caret_column(column)
	_count(which)


func _count(which: String) -> void:
	var row: Dictionary = fields[which]
	var written: String = (row.edit as TextEdit).text
	var ready_world := which == "persona" or _world() != null
	var kept := LOOKS.clean(written, int(row.limit)) == _held(which)
	(row.edit as TextEdit).editable = ready_world
	(row.save as Button).disabled = kept or not ready_world
	(row.clear as Button).disabled = (written.is_empty() and kept) or not ready_world
	(row.count as Label).text = "Load a world to write one." if not ready_world else "%d of %d characters%s" % [written.length(), int(row.limit), "" if kept else "  ·  not saved yet"]
	page._redraw()


func _save(which: String) -> void:
	var text: String = (fields[which].edit as TextEdit).text
	var problem := LOOKS.set_persona(get_tree(), text) if which == "persona" else LOOKS.set_note(_world(), text)
	_status.text = problem if not problem.is_empty() else "Saved. The next request uses it."
	if problem.is_empty(): (fields[which].edit as TextEdit).text = _held(which)
	_count(which)


func _clear(which: String) -> void:
	(fields[which].edit as TextEdit).text = ""
	_save(which)
	if _held(which).is_empty(): _status.text = "Cleared."
	page._redraw()
