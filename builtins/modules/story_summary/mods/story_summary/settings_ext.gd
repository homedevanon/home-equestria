extends "res://world/ui/settings_page.gd"
## Adds a "Story Summary" tab to the Settings sidebar (under "More").
##
## Same synthetic-tab pattern the game's own setup uses: one extra list in _lists,
## one extra button in _tabs/_tab_order, both appended after the built-in tabs.
## Other mods (e.g. Marefection) extend this page too, so every name here is
## prefixed ss_ / SS_ to avoid clashing in the extension chain.

const SS_TAB_NAME := "Story Summary"
const SS_ICON := "book"
const SS_PANEL := "res://mods/story_summary/ui/story_panel.gd"

var _ss_tab_index := -1
var _ss_panel: Control


func setup(page_size: Vector2, text_size: int, back_text: String, in_xr: = false) -> void:
	# Earlier extensions in the chain add their tabs during super.setup(), so the
	# index is taken afterwards from the real list count.
	super.setup(page_size, text_size, back_text, in_xr)
	_ss_tab_index = _lists.size()
	_ss_install_tab()


func _fill_list(index: int, list: VBoxContainer) -> void:
	if index == _ss_tab_index and _ss_tab_index >= 0:
		_ss_build_tab(list)
	else:
		super._fill_list(index, list)


func current_tab() -> String:
	if _tab == _ss_tab_index and _ss_tab_index >= 0:
		return SS_TAB_NAME
	return super.current_tab()


func show_tab(title: String) -> void:
	if title == SS_TAB_NAME and _ss_tab_index >= 0:
		_show_tab(_ss_tab_index)
	else:
		super.show_tab(title)


func _show_tab(index: int) -> void:
	super._show_tab(index)
	if index == _ss_tab_index and is_instance_valid(_ss_panel) and _ss_panel.has_method("refresh"):
		_ss_panel.call("refresh")


func _ss_install_tab() -> void:
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.hide()
	_lists[0].get_parent().add_child(list)
	_lists.append(list)
	_fill_list(_ss_tab_index, list)

	var sidebar := _side_scroll.get_child(0) as VBoxContainer
	if sidebar == null:
		push_warning("[story_summary] could not find the Settings sidebar; tab not added")
		return
	var button := _button(sidebar, SS_TAB_NAME, _show_tab.bind(_ss_tab_index))
	button.theme_type_variation = "Tab"
	button.toggle_mode = true
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.clip_text = true
	button.custom_minimum_size = Vector2(0, font_size * 2.05)
	button.add_theme_font_size_override("font_size", font_size - 2)
	button.icon = _icon_texture(SS_ICON)
	button.expand_icon = false
	button.set_meta("icon_kind", SS_ICON)
	button.set_meta("no_sparkle", true)
	_tabs.append(button)
	_tab_order.append(button)
	_redraw()


func _ss_build_tab(list: VBoxContainer) -> void:
	var script := load(SS_PANEL) as GDScript
	if script == null:
		var error := STYLE.label("The Story Summary page could not be loaded.", "Muted", font_size)
		error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(error)
		return
	_ss_panel = script.new() as Control
	if _ss_panel == null:
		return
	_ss_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_child(_ss_panel)
	if _ss_panel.has_method("setup"):
		_ss_panel.call("setup", self)
