extends "res://world/ui/save_menu.gd"

const LAYOUT := preload("res://mods/vr_interaction_fixes/panel_layout.gd")

func _build(card_size: Vector2) -> bool:
	if not is_instance_valid(panel): return super(card_size)
	if panel.pixels != LAYOUT.SIZE: panel.resize(LAYOUT.SIZE)
	return super(Vector2(LAYOUT.SIZE))

func _process(delta: float) -> void:
	var was_open := opened
	super(delta)
	if not was_open or not is_instance_valid(panel): return
	if opened:
		LAYOUT.scroll_pointed_list(panel, ui, delta)
	elif is_instance_valid(pointer):
		# Stock can aim the ray again after a button synchronously closed its panel.
		pointer.hide()
