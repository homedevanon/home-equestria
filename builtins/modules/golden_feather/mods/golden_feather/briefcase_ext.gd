extends "res://world/inventory/briefcase_inventory.gd"
## Right-clicking the Changeling Amulet in the open briefcase (desktop) opens its menu (amulet_form.gd). The game does
## nothing with a right click in the open case, so every other click is the game's own.

const _GF_ITEM := "wear:changeling-amulet:0"


func _input(event: InputEvent) -> void:
	if _gf_amulet_click(event):
		get_viewport().set_input_as_handled()
		return
	super(event)


func _gf_amulet_click(event: InputEvent) -> bool:
	var button := event as InputEventMouseButton
	if button == null or not button.pressed or button.button_index != MOUSE_BUTTON_RIGHT: return false
	if not _desktop or case == null or not case.visible or held.has("desktop"): return false
	var panel := _mouse_panel(button.position)
	if not panel.is_finite(): return false
	var index: int = case.ui.slot_at(Vector2(panel.x, panel.y))
	if index < 0 or str(gf_slot_id(index)) != _GF_ITEM: return false
	var amulet: Node = get_tree().get_first_node_in_group("golden_feather_amulet")
	var form: Node = amulet.get_node_or_null("Form") if amulet != null else null
	if form == null: return false
	form.call("open_menu")
	return true


func gf_slot_id(index: int) -> String:
	var slots: Variant = inventory.get("slots") if inventory != null else null
	if not slots is Array or index < 0 or index >= (slots as Array).size(): return ""
	var slot: Variant = (slots as Array)[index]
	return str((slot as Dictionary).get("id", "")) if slot is Dictionary else ""
