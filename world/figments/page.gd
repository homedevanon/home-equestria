extends RefCounted
## One page: its shapes in the order they were laid, what the thing is, and the way back. Every
## change goes through change(), so a stroke, an answer of the AI and a fresh page all undo alike.
const DRAWING:=preload("res://world/figments/drawing.gd")
const STEPS:=300
signal changed
var shapes:Array[Dictionary]=[]
var about:={}
var _past:Array[Array]=[]
var _ahead:Array[Array]=[]
var _next:=1

func change(more:Array[Dictionary],remove:=PackedInt32Array(),about_:={})->bool:
	var kept:Array[Dictionary]=shapes.filter(func(one:Dictionary)->bool:return one.id not in remove)
	if kept.size()+more.size()>DRAWING.PAGE_SHAPES:return false
	_past.append([shapes,about])
	if _past.size()>STEPS:_past.pop_front()
	_ahead.clear()
	for one:Dictionary in more:
		one.id=_next
		_next+=1
		kept.append(one)
	shapes=kept
	about=about.merged(about_,true)
	if about_.has("does") and about.does.is_empty():about.erase("does")
	# The thing keeps one identity through every touch-up, so what it did can be undone by it alone.
	if not about.has("id"):about.id="fig_%x%x"%[int(Time.get_unix_time_from_system()),randi()%65536]
	changed.emit()
	return true

## A fresh sheet. The old one is one step back.
func clear()->void:
	if shapes.is_empty() and about.is_empty():return
	_past.append([shapes,about])
	_ahead.clear()
	shapes=[] as Array[Dictionary]
	about={}
	changed.emit()

func can_undo()->bool:return not _past.is_empty()
func can_redo()->bool:return not _ahead.is_empty()

func undo()->void:_step(_past,_ahead)
func redo()->void:_step(_ahead,_past)

func _step(from:Array[Array],to:Array[Array])->void:
	if from.is_empty():return
	to.append([shapes,about])
	var row:Array=from.pop_back()
	shapes=row[0]
	about=row[1]
	changed.emit()

# ---- the sheet on disk ----

func save(path:String)->bool:
	var rows:=[]
	for one:Dictionary in shapes:
		var flat:=[]
		for p:Vector2 in one.points:
			flat.append(p.x)
			flat.append(p.y)
		rows.append({"by":one.by,"p":flat,"ink":one.ink.to_html(),"fill":one.fill.to_html(),"w":one.width,"closed":one.closed,"rub":one.rub})
	var tale:={"version":1,"shapes":rows}
	if about.has("name"):tale.name=about.name
	if about.has("cm"):tale.cm=[about.cm.x,about.cm.y]
	if about.has("id"):tale.id=about.id
	if not about.get("does",{}).is_empty():tale.does=about.does
	if about.has("grip"):tale.grip=[about.grip.x,about.grip.y]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var file:=FileAccess.open(path+".new",FileAccess.WRITE)
	if file==null:return false
	# Every digit, or a line can come back one pixel off.
	file.store_string(JSON.stringify(tale,"",true,true))
	file.close()
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(path+".new"),ProjectSettings.globalize_path(path))==OK

## The last sheet, or nothing. A file that cannot be read stays beside the new one.
func open(path:String)->bool:
	if not FileAccess.file_exists(path):return false
	var parser:=JSON.new()
	var good:=parser.parse(FileAccess.get_file_as_string(path))==OK and parser.data is Dictionary and parser.data.get("shapes") is Array
	var found:Array[Dictionary]=[]
	if good:
		for row:Variant in parser.data.shapes.slice(0,DRAWING.PAGE_SHAPES):
			if not row is Dictionary:continue
			var points:=DRAWING.read_points(row.get("p"),DRAWING.HAND_POINTS)
			if points.is_empty():continue
			var one:=DRAWING.shape(points,Color.from_string(str(row.get("ink")),Color.TRANSPARENT),DRAWING.number(row.get("w"),1.),Color.from_string(str(row.get("fill")),Color.TRANSPARENT),row.get("closed")==true,row.get("rub")==true,"ai" if row.get("by")=="ai" else "hand")
			one.id=_next
			_next+=1
			found.append(one)
	else:DirAccess.rename_absolute(ProjectSettings.globalize_path(path),ProjectSettings.globalize_path(path+".unreadable"))
	shapes=found
	about=DRAWING.about_of(parser.data) if good else {}
	if good:
		if str(parser.data.get("id","")).is_valid_identifier():about.id=str(parser.data.id).left(40)
		# Read again by today's rules. A program that no longer passes is left out, the drawing stays.
		if parser.data.get("does") is Dictionary:
			var made:=DRAWING.CRAFT.read(parser.data.does)
			if made.has("does"):about.does=made.does
	changed.emit()
	return good
