extends BaseButton
## A word in a scribbled box that can be pressed.
const ART:=preload("res://world/figments/art.gd")
var text:="":
	set(value):
		text=value
		queue_redraw()
var chosen:=false:
	set(value):
		chosen=value
		queue_redraw()
var pose:=0:
	set(value):
		pose=value
		queue_redraw()
var tone:=Color("fbf4d6")
var _boxes:=[]

func _init(text_:String,box:Rect2,tip:="")->void:
	text=text_
	position=box.position
	size=box.size
	tooltip_text=tip
	focus_mode=Control.FOCUS_NONE
	for lap:int in 2:
		var dice:=RandomNumberGenerator.new()
		dice.seed=hash(text_)+lap
		var line:=PackedVector2Array()
		for p:Vector2 in [Vector2.ZERO,Vector2(size.x*.5,0),Vector2(size.x,0),size,Vector2(size.x*.45,size.y),Vector2(0,size.y),Vector2.ZERO]:
			line.append(p+Vector2(dice.randf_range(-1.2,1.2),dice.randf_range(-1.2,1.2)))
		_boxes.append(line)

func _draw()->void:
	var over:=is_hovered() and not disabled
	draw_rect(Rect2(Vector2.ONE,size-Vector2.ONE*2),Color("ffd23f") if chosen else Color.WHITE if over else tone)
	var way:=Vector2(0,1) if is_pressed() else Vector2.ZERO
	var ink:=Color(ART.INK,.4) if disabled else ART.INK
	draw_polyline(_boxes[pose%2],ink,1.)
	var font:=ART.font()
	var wide:=font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,ART.LETTER).x
	draw_string(font,(Vector2((size.x-wide)*.5,size.y*.5+3.5)+way).floor(),text,HORIZONTAL_ALIGNMENT_LEFT,-1,ART.LETTER,ink)
