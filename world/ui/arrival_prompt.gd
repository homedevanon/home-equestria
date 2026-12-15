extends PanelContainer
## One instruction, shared by the desktop HUD and a redraw-on-change VR panel.
const CARD := preload("res://world/ui/menu_card.gd")
const STYLE := preload("res://world/ui/menu_style.gd")
const KEY := preload("res://world/ui/action_key.gd")
var title := Label.new()
var copy := Label.new()
var _caps := Control.new()
var _key := ""

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var card := CARD.new()
	card.radius = 19.0
	card.inset = 8.0
	add_child(card)
	var padding := MarginContainer.new()
	padding.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for edge: String in ["top", "bottom", "left", "right"]:
		padding.add_theme_constant_override("margin_" + edge, 26 if edge in ["left","right"] else 18)
	add_child(padding)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 16)
	padding.add_child(row)
	_caps.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_caps.draw.connect(_draw_keys)
	row.add_child(_caps)
	var words := VBoxContainer.new()
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", -2)
	row.add_child(words)
	for label: Label in [title, copy]:
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_font_override("font", STYLE.HEADING if label == title else STYLE.REGULAR)
		label.add_theme_font_size_override("font_size", 29 if label == title else 21)
		label.add_theme_color_override("font_color", STYLE.BUTTER if label == title else STYLE.CREAM)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		words.add_child(label)

func display(heading: String, action: String, key: String) -> bool:
	if heading == title.text and action == copy.text and _key == key: return false
	title.text = heading
	copy.text = action
	_key = key
	_caps.visible = not key.is_empty()
	var span := ceilf(STYLE.BOLD.get_string_size(key,HORIZONTAL_ALIGNMENT_LEFT,-1,18).x) + 16
	_caps.custom_minimum_size = Vector2(92,60) if key == "WASD" else Vector2(maxf(34,span),32)
	_caps.queue_redraw()
	return true

func _draw_keys() -> void:
	if _key == "WASD":
		var origin := Vector2(1, floorf((_caps.size.y - 60.0) * 0.5))
		KEY.draw(_caps, "W", origin + Vector2(31,0), 28)
		for i in 3: KEY.draw(_caps, "ASD"[i], origin + Vector2(i * 31,31), 28)
	elif not _key.is_empty():
		KEY.draw(_caps, _key, Vector2(0, floorf((_caps.size.y - 32.0) * 0.5)), 32)
