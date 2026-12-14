extends "res://world/ui/save_browser.gd"

func _show_save(entry: Dictionary) -> void:
	super(entry)
	# Stock queues focus on Load after creating the rename editor.
	if _editing != "rename_save" or not is_instance_valid(panel) or panel.has_method("forward_text_key"): return
	for field: LineEdit in _detail.find_children("*", "LineEdit", true, false):
		field.grab_focus.call_deferred()
		return
