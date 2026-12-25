extends Control
## One click map for the desktop, a fingertip and the controller ray.
## The full margin at the right is the live, draggable avatar.
signal dirty
signal finish
signal palette
signal zoom
signal browse
signal fitted
const FONT:=preload("res://world/ui/menu_style.gd")
const RACK:=preload("res://world/customization/thread/wardrobe.gd")
const CUT:=preload("res://world/customization/thread/piece.gd")
const SW:=preload("res://world/customization/thread/swatch.gd")
const GOLD:=Color("fadd9a")
const PAPER:=Color("fff2da")
const INK:=Color("321d45")
const PANEL:=Color("442954")
const EDGE:=Color("876089")
const LILAC:=Color("e1bde1")
const PINK:=Color("ffb9d8")
const MINT:=Color("aee2cb")
const HUSH:=Color("574065")
const SIZE:=Vector2(1200,760)
var profile:RefCounted
var store:RefCounted
var client:Node
var height_available:=false
var message:=""
var issue:=false
var targets:={}
var boxes:={}
var limited:=false


func setup(ui:Node)->void:
	client=ui
	profile=ui.clothing
	store=ui.inventory
	size=SIZE
	mouse_filter=Control.MOUSE_FILTER_IGNORE


func refresh()->void:
	queue_redraw()
	dirty.emit()


func note(line:String,bad:=false)->void:
	message=line
	issue=bad
	refresh()


func report(error:String,ok:String)->void:
	note(ok if error.is_empty() else error,not error.is_empty())


func fit_text(line:String,r:Rect2,px:int,col:Color,face:Font=FONT.BOLD,center:=false)->void:
	var chars:=line
	var width:=r.size.x-8.
	while px>17 and face.get_string_size(chars,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>width:px-=1
	if face.get_string_size(chars,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>width:
		while chars.length()>1 and face.get_string_size(chars+"…",HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>width:chars=chars.left(-1)
		chars+="…"
	var top:=r.position+Vector2(4,(r.size.y+face.get_ascent(px)-face.get_descent(px))*.5)
	draw_string(face,top.round(),chars,HORIZONTAL_ALIGNMENT_CENTER if center else HORIZONTAL_ALIGNMENT_LEFT,width,px,col)


func panel(r:Rect2,fill:Color,border:=Color.TRANSPARENT,rad:=12,stroke:=1)->void:
	var key:=[fill,border,rad,stroke]
	if not boxes.has(key):
		var box:=StyleBoxFlat.new()
		box.bg_color=fill
		box.border_color=border
		box.set_corner_radius_all(rad)
		if border.a>0.:box.set_border_width_all(stroke)
		boxes[key]=box
	draw_style_box(boxes[key],r)


func button(tag:String,r:Rect2,line:String,on:=false,enabled:=true,tone:=PINK,px:=22)->void:
	panel(r,tone if on else HUSH if enabled else PANEL,tone if on else EDGE if enabled else HUSH,11)
	fit_text(line,r,px,INK if on else PAPER if enabled else FONT.FAINT,FONT.BOLD,true)
	if enabled:targets[tag]=r


func choice(r:Rect2,accent:Color,alight:=false)->void:
	panel(r,accent,PAPER if alight else Color("976785"),10,3 if alight else 1)
	if alight:
		var p:=r.get_center().round()
		draw_circle(p,10,INK)
		draw_polyline(PackedVector2Array([p+Vector2(-5,0),p+Vector2(-1,4),p+Vector2(6,-4)]),Color.WHITE,2.7,true)


func _frame(title:String,small:String,preview:String)->void:
	targets.clear()
	panel(Rect2(0,0,1200,760),INK,EDGE,23,3)
	panel(Rect2(649,21,528,719),PANEL,EDGE,17,2)
	# Double line of stitching, like the button samples on the counter.
	for y in [14,746]:draw_dashed_line(Vector2(27,y),Vector2(625,y),EDGE,1.4,7.)
	fit_text(title,Rect2(28,21,400,65),47,PAPER,FONT.HEADING)
	fit_text(small,Rect2(433,27,186,48),23,GOLD,FONT.BOLD,true)
	fit_text(preview,Rect2(672,32,480,46),26,LILAC,FONT.BOLD,true)
	panel(Rect2(668,89,488,584),INK,EDGE,5,2)
	button("left",Rect2(680,682,72,47),"‹",false,true,PINK,32)
	button("front",Rect2(766,682,99,47),"Front")
	button("right",Rect2(879,682,72,47),"›",false,true,PINK,32)
	if height_available:
		button("height",Rect2(966,682,192,47),"Calibrate height")
	else:button("zoom",Rect2(966,682,184,47),"Whole view" if limited else "Close up")


func status_line(hint:String)->void:
	fit_text(hint if message=="" else message,Rect2(29,624,598,45),21,FONT.CORAL if issue else GOLD,FONT.REGULAR)


func choose(point:Vector2)->bool:
	if not point.is_finite():return false
	for tag:String in targets:
		if not targets[tag].has_point(point):continue
		if tag=="exit":finish.emit()
		elif tag=="zoom":zoom.emit()
		else:act(tag)
		return true
	return false


func act(_tag:String)->void:pass
