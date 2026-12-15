extends Control
## The selected resident's own coat and mark. Uses the existing atlas only as a fallback.
const STYLE := preload("res://world/ui/menu_style.gd")
const ICON := preload("res://world/ui/menu_icon.gd")
const MAP := preload("res://world/ui/pony_map_data.gd")
var _coat := STYLE.LILAC
var _mark: Texture2D
var _initial := ""
var _id := ""

func _init() -> void:
	custom_minimum_size = Vector2(102, 98)
	size_flags_vertical = SIZE_SHRINK_CENTER
	mouse_filter = MOUSE_FILTER_IGNORE

func select(id: String, identity: Resource, title: String) -> void:
	if _id == id and _initial == title.left(1): return
	_id = id
	_initial = title.left(1)
	_mark = identity.get("flank_mark") as Texture2D if identity != null else null
	var colour: Variant = identity.get("coat_fill") if identity != null else null
	_coat = colour if colour is Color else STYLE.LILAC
	if _mark == null:
		MAP.load_icons()
		var icon: Dictionary = MAP.icons.get(id, {})
		if not icon.is_empty() and MAP.atlas != null and not icon.get("blank", false):
			var strip: Array = icon.rect
			var region := AtlasTexture.new()
			region.atlas = MAP.atlas
			region.region = Rect2(strip[0], strip[1], strip[2], strip[3])
			_mark = region
	queue_redraw()

func _draw() -> void:
	var centre := size * .5
	draw_circle(centre, 47., Color(STYLE.INK, .8))
	draw_arc(centre, 46., -PI, 0., 45, STYLE.PINK, 3., true)
	draw_arc(centre, 46., 0., PI, 45, STYLE.SKY, 3., true)
	draw_circle(centre, 41., _coat, true, -1., true)
	if _mark != null:
		var dims := _mark.get_size()
		dims *= 58.0 / maxf(dims.x, dims.y)
		draw_texture_rect(_mark, Rect2(centre - dims * .5, dims), false)
	else:
		var ink := STYLE.INK if _coat.get_luminance() > .45 else STYLE.CREAM
		draw_string(STYLE.HEADING, centre + Vector2(-41, 18), _initial, HORIZONTAL_ALIGNMENT_CENTER, 82., 49, ink)
	ICON.paint(get_canvas_item(), Rect2(76, 3, 25, 25), "sparkle", STYLE.BUTTER)
	ICON.paint(get_canvas_item(), Rect2(1, 65, 18, 18), "sparkle", STYLE.CREAM)
