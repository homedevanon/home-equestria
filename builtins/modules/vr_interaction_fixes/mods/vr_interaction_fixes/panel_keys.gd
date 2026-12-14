extends Node

# On builds predating the room-scale typing fix the host handles gameplay
# shortcuts in _input. A child receives the key before the host does.
func _ready() -> void:
	var panel := get_parent()
	panel.viewport.gui_focus_changed.connect(_sync_focus.unbind(1))
	panel.visibility_changed.connect(_sync_focus)

func _sync_focus() -> void:
	var panel := get_parent()
	if not panel.is_visible_in_tree(): panel.viewport.gui_release_focus()
	var owner: Control = panel.viewport.gui_get_focus_owner()
	var guard: Node = get_node("/root/Settings").get("typing_guard")
	if not is_instance_valid(guard): return
	if owner is LineEdit or owner is TextEdit:
		panel.set_meta("vr_fixes_typing", true)
		if not owner.focus_exited.is_connected(_sync_focus):
			owner.focus_exited.connect(_sync_focus, CONNECT_ONE_SHOT | CONNECT_DEFERRED)
		guard._on_focus(owner)
	elif panel.has_meta("vr_fixes_typing"):
		panel.remove_meta("vr_fixes_typing")
		guard._on_focus(get_viewport().gui_get_focus_owner())

func _input(event: InputEvent) -> void:
	var panel := get_parent()
	if not event is InputEventKey or not panel.is_visible_in_tree(): return
	var owner: Control = panel.viewport.gui_get_focus_owner()
	if owner is LineEdit or owner is TextEdit:
		get_viewport().set_input_as_handled()
		panel.send_key(event)
