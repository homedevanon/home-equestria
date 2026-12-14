extends "res://world/ui/panel_keyboard.gd"

func setup(surface: Node, width: float, font: int) -> void:
	super(surface, width, font)
	if has_method("_show_file_controls"): return
	for button: Button in find_children("*", "Button", true, false):
		if button.text == "Load key file":
			var update := _update_key_file_controls.bind(button, get_child(0))
			surface.viewport.gui_focus_changed.connect(update)
			update.call(surface.viewport.gui_get_focus_owner())
			break

func _update_key_file_controls(owner: Control, button: Button, hint: Control) -> void:
	var secret := owner is LineEdit and (owner as LineEdit).secret
	button.visible = secret
	hint.visible = secret
	status.visible = secret
	status.text = ""
