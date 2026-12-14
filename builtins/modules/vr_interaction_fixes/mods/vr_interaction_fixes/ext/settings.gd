extends "res://world/ui/settings_menu.gd"

const LAYOUT := preload("res://mods/vr_interaction_fixes/panel_layout.gd")

func _rebuild() -> void:
	if is_instance_valid(panel):
		_card_size = Vector2(LAYOUT.SIZE)
		panel.resize(LAYOUT.SIZE)
	super()
	if is_instance_valid(panel):
		page._scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	if is_instance_valid(panel) and keyboard == null:
		keyboard = preload("res://world/ui/panel_keyboard.gd").new()
		keyboard.setup(panel, 880, 20)
		keyboard.position.y = 500
		content.add_child(keyboard)
		keyboard.hide()
	if is_instance_valid(panel) and is_instance_valid(keyboard):
		keyboard.position.x = (LAYOUT.SIZE.x - 880.0) * 0.5

func _process(delta: float) -> void:
	var was_open := opened
	super(delta)
	if not was_open or not is_instance_valid(panel): return
	if opened:
		if not panel.has_method("forward_text_key"): _tend_keyboard()
		LAYOUT.scroll_pointed_list(panel, ui, delta)
	elif is_instance_valid(pointer):
		# Stock can aim the ray again after a button synchronously closed its panel.
		pointer.hide()


func _tend_keyboard() -> void:
	if not is_instance_valid(panel) or panel.has_method("forward_text_key"):
		super()
		return
	if not is_instance_valid(keyboard) or not is_instance_valid(page): return
	var owner: Control = panel.viewport.gui_get_focus_owner()
	var editing := (owner is LineEdit or owner is TextEdit) and page.is_ancestor_of(owner) and owner.is_visible_in_tree()
	var height: float = 470.0 if editing else _card_size.y - 56.0
	if keyboard.visible == editing and page.custom_minimum_size.y == height: return
	keyboard.visible = editing
	page.custom_minimum_size.y = height
	page.size.y = height
	_refresh()
	if editing: _scroll_to_edit(owner)

func _scroll_to_edit(field: Control) -> void:
	await get_tree().process_frame
	if not is_instance_valid(field) or not field.has_focus(): return
	var ancestor := field.get_parent()
	while ancestor != null and not ancestor is ScrollContainer:
		ancestor = ancestor.get_parent()
	if ancestor is ScrollContainer:
		ancestor.ensure_control_visible(field)
		panel.refresh()
