extends "res://world/ui/interaction_hints.gd"

func _available() -> bool:
	if not xr or not is_instance_valid(inventory) or not inventory.case.visible: return super()
	if not is_instance_valid(camera) or not inventory.grab_router.available(): return false
	if is_instance_valid(interactor) and is_instance_valid(interactor.get("held")): return false
	for key: String in ["save_menu", "settings_menu", "pause_menu"]:
		var panel: Node = game.get(key)
		if is_instance_valid(panel) and panel.get("opened") == true: return false
	var focus := get_viewport().gui_get_focus_owner()
	return not (focus is LineEdit or focus is TextEdit)

func selection() -> Dictionary:
	if not xr or not is_instance_valid(inventory) or not inventory.case.visible: return super()
	for side: String in ["right", "left"]:
		var offer: Dictionary = inventory.grab_router.offer(side)
		if offer.get("provider") == inventory:
			var target: Node3D = offer.target
			var hint := _item_hint(target, "Grip", target.global_position)
			hint.visible_pick = true
			return hint
	return {}
