extends Node3D
## The pen follows each line of the open book. The ceremony owns time
## and consent. This visual has no timer, callback or durable state.
const INK := Vector3(.556,1.120621,-.743)
const LEFT := Vector3(-.216,1.090,-.479)
const RIGHT := Vector3(.216,1.090,-.479)
const WRITE := 1.04
const TURN := .54
const ARRIVE := .79
const LAST := ARRIVE + WRITE + TURN
const RETURN := LAST + WRITE
const COMPLETE := RETURN + .64
var _sheets: Array = []

func _ready()->void:
	name="SelfWritingPen"
	var quill:=MeshInstance3D.new()
	quill.mesh=preload("res://world/relationships/registry/quill_mesh.res")
	quill.visibility_range_end=12.
	add_child(quill)
	quill.position=-INK
	park()

func begin(labels:Array[Label3D])->void:
	_sheets.clear()
	for label in labels:
		var name_text:=label.text
		var width:=label.font.get_string_size(name_text,HORIZONTAL_ALIGNMENT_LEFT,-1.,label.font_size).x*label.pixel_size
		var centre:=LEFT if _sheets.is_empty() else RIGHT
		var first:=centre.x-width*.5
		label.position=Vector3(first,centre.y,centre.z)
		label.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT
		_sheets.append({"sign":label,"text":name_text,"width":width,"at":label.position,"printed":0})
		label.text=""

func park()->void:
	for i in _sheets.size():
		var sign:Label3D=_sheets[i].sign
		sign.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		sign.position=LEFT if i==0 else RIGHT
	_sheets.clear()
	position=INK
	rotation=Vector3.ZERO

func _travel(a:Vector3,b:Vector3,f:float,arc:float)->void:
	var t:=smoothstep(0.,1.,f)
	var h:=sin(PI*clampf(f,0.,1.))
	# Rise vertically out of the ink, then accelerate along the arc.
	position=a.lerp(b,t)+Vector3(0.,arc*h,-.057*h)
	rotation=Vector3(-.19*h,.09*h,.22*h*signf(b.x-a.x))

func _word(sheet:Dictionary,t:float)->void:
	var u:=clampf(t,0.,1.)
	var text:String=sheet.text
	var letters:=text.length()
	if not letters:return
	var n:=mini(letters,int(floor(u*letters+.48)))
	if n!=sheet.printed:
		sheet.printed=n
		sheet.sign.text=text.left(n)
	var stroke:=u*minf(float(letters),10.)*TAU
	var fraction:=sin(u*PI)
	var sway:=.012*sin(stroke)*fraction
	var nib:Vector3=sheet.at
	position=nib+Vector3(sheet.width*u+sway*.18,.0003+.0027*maxf(0.,cos(stroke))*fraction,sway)
	rotation=Vector3(-.094*absf(sin(stroke)),.04*sin(stroke),fraction*(.132+.045*cos(stroke)))

func pose(seconds:float)->void:
	if _sheets.size()!=2:return
	var a:Dictionary=_sheets[0]
	var b:Dictionary=_sheets[1]
	if seconds<ARRIVE:
		_travel(INK,a.at,seconds/ARRIVE,.238)
		return
	_word(a,(seconds-ARRIVE)/WRITE)
	if seconds<=ARRIVE+WRITE:return
	if seconds<LAST:
		_travel(a.at+Vector3.RIGHT*a.width,b.at,(seconds-ARRIVE-WRITE)/TURN,.116)
		return
	_word(b,(seconds-LAST)/WRITE)
	if seconds>RETURN:
		_travel(b.at+Vector3.RIGHT*b.width,INK,(seconds-RETURN)/(COMPLETE-RETURN),.211)
