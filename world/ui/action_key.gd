extends RefCounted
## Compact version of the light keycaps used by the on-screen control hints.
## A drawing primitive keeps the desktop card and its physical copies identical.
const STYLE := preload("res://world/ui/menu_style.gd")
const INK := Color("f4f1ff")
const SHADE := Color("1a1624")
static var _frames := {}

static func draw(canvas: Control, key: String, at: Vector2, height := 32) -> float:
	var compact := height < 30
	var font_size := roundi(height * .56)
	var span := maxf(height+1,ceilf(STYLE.BOLD.get_string_size(key,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x)+height*.47)
	if not _frames.has(height):
		var cap := STYLE.box(INK,SHADE,2,5 if compact else 7,0,0)
		cap.border_width_bottom = 3 if compact else 4
		_frames[height] = cap
	canvas.draw_style_box(_frames[height],Rect2(at,Vector2(span,height)))
	var y := roundf((height+STYLE.BOLD.get_ascent(font_size)-STYLE.BOLD.get_descent(font_size))*.5)-1
	canvas.draw_string(STYLE.BOLD,at+Vector2(0,y),key,HORIZONTAL_ALIGNMENT_CENTER,span,font_size,SHADE)
	return span
