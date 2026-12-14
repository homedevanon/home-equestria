extends "res://world/ui/feedback_notes.gd"
## Direct authoring controls, loaded by settings_ext.gd when Saved notes opens.
##
## The note is saved through the game's own dialogue-feedback store, so it has exactly the same
## scope, persistence and prompt behaviour as a style note produced by spoken feedback. No
## character prompt, persona file, memory file or global prompt override is changed.

const NEW_NOTE_LIMIT := 2000

var _new_note_box: VBoxContainer
var _new_note_text: LineEdit
var _new_note_button: Button


func setup(surface: Node, in_tab: = true) -> void:
	super.setup(surface, in_tab)
	var box: VBoxContainer = _find_box(_scroll)
	if box == null:
		push_warning("[note_creator] Saved notes layout changed; Create style note was not added.")
		return

	_new_note_box = VBoxContainer.new()
	_new_note_box.name = "NoteCreator"
	_new_note_box.add_theme_constant_override("separation", 8)
	box.add_child(_new_note_box)

	var heading: = Label.new()
	heading.text = "Create a style note"
	heading.add_theme_font_size_override("font_size", 18)
	_new_note_box.add_child(heading)

	var row: = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_new_note_box.add_child(row)

	_new_note_text = LineEdit.new()
	_new_note_text.name = "NewNoteText"
	_new_note_text.placeholder_text = "Type a lasting style note..."
	_new_note_text.max_length = NEW_NOTE_LIMIT
	_new_note_text.custom_minimum_size.y = 44
	_new_note_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_new_note_text.text_changed.connect(_on_new_note_text_changed)
	row.add_child(_new_note_text)

	_new_note_button = Button.new()
	_new_note_button.name = "CreateStyleNote"
	_new_note_button.text = "Create note"
	_new_note_button.custom_minimum_size.y = 44
	_new_note_button.pressed.connect(_create_style_note)
	row.add_child(_new_note_button)

	var hint: = Label.new()
	hint.text = "Uses the Applies to picker below. New notes last until deleted; newer notes win."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 15)
	_new_note_box.add_child(hint)

	# Put the authoring controls above the read-only list/detail panes so they are visible immediately.
	box.move_child(_new_note_box, mini(2, box.get_child_count() - 1))

	_update_buttons()
	_order_controls()


func _find_box(node: Node) -> VBoxContainer:
	if node == null: return null
	for child: Node in node.get_children():
		if child is VBoxContainer: return child as VBoxContainer
		var found: VBoxContainer = _find_box(child)
		if found != null: return found
	return null


func _order_controls() -> void:
	super._order_controls()
	if is_instance_valid(_new_note_text): controls.append(_new_note_text)
	if is_instance_valid(_new_note_button): controls.append(_new_note_button)


func _update_buttons() -> void:
	super._update_buttons()
	if not is_instance_valid(_new_note_button): return
	var writable: bool = store != null and store.load_error() == OK
	var has_text: bool = is_instance_valid(_new_note_text) and not _new_note_text.text.strip_edges().is_empty()
	_new_note_button.disabled = not writable or not has_text


func _on_new_note_text_changed() -> void:
	_update_buttons()
	_redraw()


func _create_style_note() -> void:
	if store == null or store.load_error() != OK:
		_say("Saved notes could not be read. Nothing was overwritten.")
		return
	var text: String = _new_note_text.text.strip_edges()
	if text.is_empty():
		_say("Write the note first.")
		return
	if text.length() > NEW_NOTE_LIMIT:
		_say("A style note can be at most %d characters." % NEW_NOTE_LIMIT)
		return

	var scope: String = "*"
	var selected: int = _scope.selected
	if selected >= 0:
		var chosen: String = str(_scope.get_item_metadata(selected))
		if not chosen.is_empty(): scope = chosen

	var result: Error = store.add_style(text, scope)
	if result != OK:
		_say("Could not create note (%s)." % error_string(result))
		return

	var scope_label: String = "all ponies"
	if scope != "*" and selected >= 0:
		scope_label = str(_scope.get_item_text(selected)).to_lower()
	_new_note_text.text = ""
	_update_buttons()
	_say("Style note created for %s." % scope_label)
	_reload()
	if not _shown.is_empty():
		var last: int = _shown.size() - 1
		_list.select(last)
		_pick(last)
	_redraw()


func _say(message: String) -> void:
	if is_instance_valid(_status): _status.text = message
	_redraw()
