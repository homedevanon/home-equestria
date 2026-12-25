extends BaseButton
## A small picture with a word beside it, to be picked from a few.
const ART:=preload("res://world/figments/art.gd")
var icon:=""
var text:=""
var chosen:=false:
	set(value):
		chosen=value
		queue_redraw()
var pose:=0:
	set(value):
		pose=value
		queue_redraw()

func _init(icon_:String,text_:String,box:Rect2,tip:="")->void:
	icon=icon_
	text=text_
	position=box.position
	size=box.size
	tooltip_text=tip
	focus_mode=Control.FOCUS_NONE

func _draw()->void:
	if chosen or is_hovered():
		draw_rect(Rect2(Vector2.ONE,size-Vector2.ONE*2),Color("ffd23f") if chosen else Color("fbf4d6"))
		draw_rect(Rect2(Vector2(.5,.5),size-Vector2.ONE),ART.INK,false,1.)
	var picture:=ART.sprite(icon,pose if chosen or is_hovered() else 0)
	draw_texture(picture,Vector2(3,floorf((size.y-picture.get_height())*.5)),Color.WHITE if chosen or is_hovered() else Color(1,1,1,.55))
	draw_string(ART.font(),Vector2(36,floorf(size.y*.5)+4),text,HORIZONTAL_ALIGNMENT_LEFT,-1,ART.LETTER,ART.INK if chosen or is_hovered() else Color(ART.INK,.6))
