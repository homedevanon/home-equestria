extends Control
## Where a sleepy grey blob gets its colour: every hue across, white at the top and black at the
## bottom, and a strip from grey to strong. The blob changes as the hand moves.
const ART:=preload("res://world/figments/art.gd")
const WORD:=preload("res://world/figments/word_button.gd")
const BOX:=Vector2(114,130)
const FIELD:=Rect2(5,5,104,64)
const STRIP:=Rect2(5,74,104,10)
const CELL:=4.
signal mixed(colour:Color)
## The hand let go: this is the colour.
signal settled
signal emptied
signal finished
var colour:=Color("ff4b4b")
var pose:=0:
	set(value):
		pose=value
		done.pose=value
		drop.pose=value
		queue_redraw()
var done:WORD
var drop:WORD
## Hue, lightness and strength, each from 0 to 1.
var _at:=Vector3(0,.5,1)
var _held:=0

func _init()->void:
	size=BOX
	mouse_filter=Control.MOUSE_FILTER_STOP
	visible=false
	done=WORD.new("Done",Rect2(52,92,56,14))
	drop=WORD.new("Empty it",Rect2(52,111,56,14),"Make this blob grey again")
	add_child(done)
	add_child(drop)
	done.pressed.connect(func()->void:finished.emit())
	drop.pressed.connect(func()->void:emptied.emit())

func open(from:Color,filled:bool)->void:
	drop.disabled=not filled
	if filled:
		colour=from
		_at=_of(from)
	visible=true
	queue_redraw()

static func tone(at:Vector3)->Color:
	var bright:=at.y+at.z*minf(at.y,1.-at.y)
	return Color.from_hsv(at.x,0. if bright<=0. else 2.*(1.-at.y/bright),bright)

static func _of(given:Color)->Vector3:
	var light:=given.v*(1.-given.s*.5)
	var most:=minf(light,1.-light)
	return Vector3(given.h,light,0. if most<=0. else clampf((given.v-light)/most,0.,1.))

func _gui_input(event:InputEvent)->void:
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		if not event.pressed and _held!=0:settled.emit()
		_held=0
		if event.pressed:_held=1 if FIELD.grow(3).has_point(event.position) else 2 if STRIP.grow(3).has_point(event.position) else 0
	elif not event is InputEventMouseMotion:return
	accept_event()
	if _held==1:
		var p:Vector2=((event.position-FIELD.position)/FIELD.size).clampf(0.,1.)
		_at=Vector3(minf(p.x,.999),1.-p.y,_at.z)
	elif _held==2:_at.z=clampf((event.position.x-STRIP.position.x)/STRIP.size.x,0.,1.)
	else:return
	# As the paper stores it, so the blob and the line are the same colour.
	colour=Color.html(tone(_at).to_html(false))
	drop.disabled=false
	mixed.emit(colour)
	queue_redraw()

func _draw()->void:
	draw_rect(Rect2(Vector2(3,3),size),Color("d9c98a"))
	draw_rect(Rect2(Vector2.ZERO,size),Color("fbf4d6"))
	draw_rect(Rect2(Vector2(.5,.5),size-Vector2.ONE),ART.INK,false,1.)
	for y:int in int(FIELD.size.y/CELL):
		for x:int in int(FIELD.size.x/CELL):
			var at:=Vector3((x+.5)*CELL/FIELD.size.x,1.-(y+.5)*CELL/FIELD.size.y,_at.z)
			draw_rect(Rect2(FIELD.position+Vector2(x,y)*CELL,Vector2.ONE*CELL),tone(at))
	for x:int in int(STRIP.size.x/CELL):
		draw_rect(Rect2(STRIP.position+Vector2(x*CELL,0),Vector2(CELL,STRIP.size.y)),tone(Vector3(_at.x,_at.y,(x+.5)*CELL/STRIP.size.x)))
	draw_rect(FIELD.grow(.5),ART.INK,false,1.)
	draw_rect(STRIP.grow(.5),ART.INK,false,1.)
	var spot:=(FIELD.position+Vector2(_at.x,1.-_at.y)*FIELD.size).floor()
	draw_rect(Rect2(spot-Vector2(3,3),Vector2(7,7)),ART.INK,false,1.)
	draw_rect(Rect2(spot-Vector2(2,2),Vector2(5,5)),Color.WHITE,false,1.)
	var slide:=floorf(STRIP.position.x+_at.z*STRIP.size.x)
	draw_rect(Rect2(slide-2,STRIP.position.y-2,4,STRIP.size.y+4),ART.INK,false,1.)
	var blob:=ART.sprite("happy",pose,colour)
	draw_texture_rect(blob,Rect2(Vector2(8,95),blob.get_size()*2.),false)
