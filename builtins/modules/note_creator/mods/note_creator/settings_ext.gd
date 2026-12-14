extends "res://world/ui/settings_page.gd"
## Installs the note-authoring panel through the Settings page instead of replacing the game's
## feedback_notes.gd. The Saved notes screen preloads that script, so extending it directly does
## not reliably change the instance the settings page actually creates.

var _note_creator_panel: Control


func _show_tab(index: int) -> void:
	super._show_tab(index)
	if current_tab() != "Saved notes":
		if is_instance_valid(_note_creator_panel): _note_creator_panel.hide()
		return
	if not is_instance_valid(feedback_notes): return
	_panel().use_store(feedback_notes.store)
	feedback_notes.hide()
	_note_creator_panel.show()


func focusables() -> Array:
	var out: Array = super.focusables()
	if current_tab() != "Saved notes" or not is_instance_valid(_note_creator_panel): return out
	for control: Control in feedback_notes.controls: out.erase(control)
	for control: Control in _note_creator_panel.controls: out.append(control)
	return out


func _panel() -> Control:
	if is_instance_valid(_note_creator_panel): return _note_creator_panel
	var script: GDScript = load("res://mods/note_creator/feedback_notes_ext.gd") as GDScript
	if script == null:
		push_warning("[note_creator] Could not load the Saved notes panel.")
		return Control.new()
	_note_creator_panel = script.new() as Control
	_content.add_child(_note_creator_panel)
	_note_creator_panel.setup(self, true)
	_note_creator_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_note_creator_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return _note_creator_panel
