extends PanelContainer
## What's the time? (modChad): the clock tag. The time in the heading font with a sun or moon
## beside it, the date small underneath, on a see-through ink box with a pale rim (the look of
## the map's own place tags). Fonts are set here, not taken from a theme, so the tag looks the
## same on the desktop map, in the VR map's SubViewport and in its own SubViewport.
const STYLE := preload("res://world/ui/menu_style.gd")
const ICON := preload("res://world/ui/menu_icon.gd")
## Sizes at 100%.
const TIME_SIZE := 22.0
const DATE_SIZE := 12.0
const ICON_SIZE := 18.0

var _picture: TextureRect
var _time: Label
var _date: Label
var _scale := 1.0
var _night := false
var _shown := ""


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var column := VBoxContainer.new(); column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", -3); add_child(column)
	var top := HBoxContainer.new(); top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_constant_override("separation", 5); column.add_child(top)
	_picture = TextureRect.new(); _picture.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE; _picture.modulate = STYLE.BUTTER; top.add_child(_picture)
	_time = _label(STYLE.HEADING, STYLE.BUTTER); top.add_child(_time)
	_date = _label(STYLE.REGULAR, STYLE.CREAM); column.add_child(_date)
	look(1.0, 0.45, true)


func _label(font: Font, color: Color) -> Label:
	var label := Label.new(); label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", font)
	label.add_theme_color_override("font_color", color)
	# A dark edge keeps the words readable on a see-through background.
	label.add_theme_color_override("font_outline_color", Color(STYLE.INK, 0.9))
	return label


## Size (1.0 = 100%), how solid the background is (0..1) and whether the sun/moon shows.
func look(scale_by: float, solid: float, with_icon: bool) -> void:
	_scale = clampf(scale_by, 0.3, 4.0)
	var box := STYLE.box(Color(STYLE.INK, clampf(solid, 0.0, 1.0)), Color(1, 1, 1, 0.9 * minf(1.0, solid + 0.25)),
		maxi(1, roundi(_scale)), roundi(7.0 * _scale), roundi(8.0 * _scale), roundi(3.0 * _scale))
	add_theme_stylebox_override("panel", box)
	_time.add_theme_font_size_override("font_size", roundi(TIME_SIZE * _scale))
	_date.add_theme_font_size_override("font_size", roundi(DATE_SIZE * _scale))
	for label: Label in [_time, _date]: label.add_theme_constant_override("outline_size", roundi(4.0 * _scale))
	(_time.get_parent() as HBoxContainer).add_theme_constant_override("separation", roundi(5.0 * _scale))
	(_date.get_parent() as VBoxContainer).add_theme_constant_override("separation", -roundi(3.0 * _scale))
	_picture.visible = with_icon
	_picture.texture = ICON.texture("moon" if _night else "sun", roundi(ICON_SIZE * _scale))
	_shown = ""
	_fit()


## Shows a time and date ("" for no date line). True when what is drawn changed.
func tell(time: String, date: String, night: bool) -> bool:
	var key := "%s|%s|%s" % [time, date, night]
	if key == _shown: return false
	_shown = key
	_time.text = time
	_date.text = date; _date.visible = not date.is_empty()
	if night != _night or _picture.texture == null:
		_night = night
		_picture.texture = ICON.texture("moon" if night else "sun", roundi(ICON_SIZE * _scale))
	_fit()
	return true


## The tag stands free (no container sizes it): it is always exactly as big as its words.
func _fit() -> void:
	size = get_combined_minimum_size()
