extends Node

func _ready() -> void:
	get_parent().on_node("res://world/ui/spatial_menu_panel.gd", _setup_panel)

func _setup_panel(panel: Node) -> void:
	var host := panel.get_parent()
	if get_parent().matches(host, "res://world/props/town_chest/chest_menu.gd") and host.game.get("seated") != true:
		panel.add_child(preload("res://mods/vr_interaction_fixes/chest_panel.gd").new())
	# Older spatial panels need physical keys routed into their SubViewport.
	if panel.has_method("forward_text_key") or not panel.has_method("send_key"): return
	# The title also uses a spatial panel for its desktop window.
	if "xr_active" in host and (not host.xr_active or host.get("seated") == true): return
	var router := preload("res://mods/vr_interaction_fixes/panel_keys.gd").new()
	panel.add_child(router)
