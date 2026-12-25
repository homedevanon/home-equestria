extends TextureRect
## The sheet one draws on. Strokes go down pixel by pixel under the hand. What the AI draws appears
## line by line, as if somebody were drawing it. The page itself has everything at once, so undo,
## a new stroke or closing the menu never waits for the show.
const DRAWING:=preload("res://world/figments/drawing.gd")
const PAGE:=preload("res://world/figments/page.gd")
## Longest show for one answer, in seconds.
const SHOW:=3.5
signal started
signal finished
var page:PAGE
var ink:=Color("33303a")
var width:=3./DRAWING.PX
var rubbing:=false
var sheet:Image
var _stroke:PackedVector2Array=[]
var _live:={}
var _down:=0
var _seen:PackedInt32Array=[]
## Shapes still being shown: [shape, pixels, done].
var _show:Array[Array]=[]
var _pace:=0.
var _dirty:=false
## The newest shape ever laid. One that comes back with redo is not shown a second time.
var _top:=0

func _init(page_:PAGE)->void:
	page=page_
	sheet=DRAWING.blank()
	texture=ImageTexture.create_from_image(sheet)
	custom_minimum_size=Vector2.ONE*DRAWING.PIXELS
	texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter=Control.MOUSE_FILTER_STOP
	page.changed.connect(_follow)

func drawing()->bool:return _down!=0
## Another drawing on the same paper. What is already on it is simply there, without a show.
func turn(to:PAGE)->void:
	lift()
	if page==to:return
	page.changed.disconnect(_follow)
	page=to
	page.changed.connect(_follow)
	_top=page.shapes[-1].id if not page.shapes.is_empty() else 0
	_seen=PackedInt32Array([-1])
	_follow()

func rubs()->bool:return _down==MOUSE_BUTTON_RIGHT
func showing()->bool:return not _show.is_empty()

func _follow()->void:
	var ids:=PackedInt32Array()
	for one:Dictionary in page.shapes:ids.append(one.id)
	var grown:=ids.size()>=_seen.size() and ids.slice(0,_seen.size())==_seen
	if not grown:
		sheet.fill(Color.TRANSPARENT)
		_show.clear()
	var fresh:Array[Dictionary]=page.shapes.slice(_seen.size() if grown else 0)
	var length:=0
	for one:Dictionary in fresh:
		if one.by=="ai" and one.id>_top:
			var pixels:=DRAWING.track(one)
			_show.append([one,pixels,0])
			length+=pixels.size()+20
		elif _show.is_empty():DRAWING.paint(sheet,one)
		else:_show.append([one,DRAWING.track(one),0])
	if length>0:_pace=maxf(length/SHOW,260.)
	_seen=ids
	_top=maxi(_top,ids[-1] if not ids.is_empty() else 0)
	_dirty=true

## Puts down at once what is still being shown.
func hurry()->void:
	for row:Array in _show:DRAWING.paint(sheet,row[0])
	_show.clear()
	_dirty=true

func _process(delta:float)->void:
	var room:=_pace*delta
	while room>0. and not _show.is_empty():
		var row:Array=_show[0]
		var step:=ceili(room)
		DRAWING.dab(sheet,row[0],row[1],row[2],row[2]+step)
		room-=mini(step,row[1].size()-row[2])+4.
		row[2]+=step
		_dirty=true
		if row[2]>=row[1].size():
			DRAWING.paint(sheet,row[0])
			_show.pop_front()
	if _dirty:
		_dirty=false
		(texture as ImageTexture).update(sheet)

func _spot(at:Vector2)->Vector2:
	return (at*DRAWING.SIDE/size).clampf(-3.,DRAWING.SIDE+3.)

func _gui_input(event:InputEvent)->void:
	if event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
		if event.pressed and _down==0:
			hurry()
			_down=event.button_index
			_stroke=[]
			_live=DRAWING.shape(_stroke,ink,width,Color.TRANSPARENT,false,rubbing or _down==MOUSE_BUTTON_RIGHT)
			started.emit()
			_go(_spot(event.position))
		elif not event.pressed and event.button_index==_down:lift()
		accept_event()
	elif event is InputEventMouseMotion and _down!=0:
		_go(_spot(event.position))
		accept_event()

func _go(to:Vector2)->void:
	to=((to*DRAWING.PX).floor()+Vector2.ONE*.5)/DRAWING.PX
	if not _stroke.is_empty() and _stroke[-1].is_equal_approx(to):return
	var piece:=_live.duplicate()
	piece.points=PackedVector2Array([to]) if _stroke.is_empty() else PackedVector2Array([_stroke[-1],to])
	DRAWING.paint(sheet,piece)
	_stroke.append(to)
	_dirty=true
	if _stroke.size()>=DRAWING.HAND_POINTS:
		var button:=_down
		lift()
		_down=button
		_live=_live.duplicate()
		_stroke=PackedVector2Array([to])

## Ends the stroke and puts it on the page.
func lift()->void:
	if _down==0:return
	_down=0
	if not _stroke.is_empty():
		_live.points=_stroke
		_stroke=PackedVector2Array()
		if not page.change([_live] as Array[Dictionary]):
			# A full page keeps what it had.
			_seen=PackedInt32Array([-1])
			_follow()
	finished.emit()

func _notification(what:int)->void:
	if what==NOTIFICATION_WM_WINDOW_FOCUS_OUT or what==NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():lift()
