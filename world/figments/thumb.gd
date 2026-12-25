extends BaseButton
## A small look at one drawing of the figment: still, or going off. Pressed, it goes on the paper.
const ART:=preload("res://world/figments/art.gd")
const DRAWING:=preload("res://world/figments/drawing.gd")
const PAGE:=preload("res://world/figments/page.gd")
var chosen:=false:
	set(value):
		chosen=value
		queue_redraw()
var pose:=0:
	set(value):
		pose=value
		queue_redraw()
var page:PAGE
var _picture:=ImageTexture.new()
var _empty:=true
var _due:=0.

func _init(page_:PAGE,box:Rect2,tip:String)->void:
	page=page_
	position=box.position
	size=box.size
	tooltip_text=tip
	focus_mode=Control.FOCUS_NONE
	texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	page.changed.connect(func()->void:_due=.15)
	look()

func look()->void:
	_empty=page.shapes.is_empty()
	_picture=ImageTexture.create_from_image(ART.small(DRAWING.picture_of(page.shapes),int(size.x)-4))
	queue_redraw()

func _process(delta:float)->void:
	if _due<=0.:return
	_due-=delta
	if _due<=0.:look()

func _draw()->void:
	draw_rect(Rect2(Vector2(2,2),size),Color("d9c98a"))
	draw_rect(Rect2(Vector2.ZERO,size),Color.WHITE)
	if _empty:
		var way:=pose if not chosen else 0
		draw_string(ART.font(),Vector2(size.x*.5-2,size.y*.5+3-way),"?",HORIZONTAL_ALIGNMENT_LEFT,-1,ART.LETTER,Color("a8966a"))
	else:draw_texture(_picture,Vector2(2,2))
	draw_rect(Rect2(Vector2(.5,.5),size-Vector2.ONE),Color("22b14c") if chosen else ART.INK,false,2. if chosen or is_hovered() else 1.)
	if chosen:draw_texture(ART.sprite("star"),Vector2(size.x-6,-2+pose%2))
