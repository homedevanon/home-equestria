extends RefCounted
## The easel's wet pigment mixing, pencil, scraper, and undo history in a curved UV.
const SESSION:=preload("res://world/painting/core/paint_session.gd")
const CODE:=preload("res://world/pottery/vase_code.gd")
const STORE:=preload("res://world/pottery/vase_store.gd")
const TOOLS:=[&"brush",&"pencil",&"sponge"]
var session:RefCounted
var canvas:Image
var previous:=Vector2i(-1500,-1500)
var index:=0
var active:=false
var dirty:=false
var mixed:=false
var source:=1
var thickness:=3
var tool:=&"brush"
var missing:=false

func begin(id:String)->void:
	session=SESSION.new(CODE.DIMS.x,CODE.DIMS.y)
	session.name_dips=false
	var layer:=STORE.read(id)
	missing=layer==null and not CODE.glaze(id).is_empty()
	if layer:session.load_image(layer)
	canvas=session.canvas.get_image()
	dip(3)
	weight(3)
	dirty=false

func dip(i:int,blend:=false)->void:
	release()
	if blend:session.dip(i)
	else:
		session.rinse()
		for n in SESSION.PigmentBrush.LOAD_UP_RUN:session.dip(i)
	source=i
	mixed=blend
	tool=&"brush"

func weight(v:int)->void:
	release()
	thickness=clampi(v,1,4)
	session.brush_size=thickness
	session.sponge_size=thickness+2

func colour()->Color:
	match tool:
		&"sponge":return Color("ebd8ca")
		&"pencil":return SESSION.PENCIL_COLOR
	return session.brush.color()

func release()->void:
	if session!=null and active:session.touch_end(tool)
	active=false
	previous=Vector2i(-1500,-1500)

func stroke(uv:Vector2)->bool:
	var cell:=Vector2i(uv*Vector2(CODE.DIMS)).clamp(Vector2i.ZERO,CODE.DIMS-Vector2i.ONE)
	if active and cell==previous:return false
	var count:=0
	if active and absi(cell.x-previous.x)>CODE.DIMS.x/2:
		# The back seam is a neighbour, never a line through the front.
		var left:=previous.x<cell.x
		var border:=0 if left else CODE.DIMS.x-1
		var y:=roundi((cell.y+previous.y)*.5)
		count+=session.touch_move(tool,Vector2i(border,y))
		session.touch_break(tool)
		count+=session.touch_move(tool,Vector2i(CODE.DIMS.x-1-border,y))
	if active:count+=session.touch_move(tool,cell)
	else:count+=session.touch_begin(tool,cell)
	previous=cell
	active=true
	if count>0:dirty=true
	return count>0

func history(forward:bool)->bool:
	release()
	var changed:bool=session.redo() if forward else session.undo()
	canvas=session.canvas.get_image()
	if changed:dirty=true
	return changed

