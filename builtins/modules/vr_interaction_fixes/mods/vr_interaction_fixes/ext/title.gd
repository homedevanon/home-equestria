extends "res://world/ui/title_screen.gd"

const LAYOUT := preload("res://mods/vr_interaction_fixes/panel_layout.gd")

func _lay_out() -> void:
	super()
	if not xr_active or seated or not (_settings_open() or _load_open()): return
	panel.resize(LAYOUT.SIZE)
	_menu_card.size = LAYOUT.SIZE
	if _load_open():
		_load_page.size = LAYOUT.SIZE
		_browser.relayout(Vector2(LAYOUT.SIZE) - Vector2(72, 64))
	else:
		_settings_page.size = LAYOUT.SIZE
		_settings_ui._scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		_settings_ui.relayout(Vector2(LAYOUT.SIZE) - Vector2(80, 50))
