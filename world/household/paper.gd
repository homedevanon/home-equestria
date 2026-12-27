extends "res://world/cooking/book_art.gd"
## A loose sheet travelling between desks, plus the owner's illustrated marginalia.
## A framed copy becomes an ordinary painting, using the existing easel registry.
signal dismiss
const SFX:=preload("res://world/audio/interaction_sounds.gd")
const SURFACE:=preload("res://world/household/work_surface.gd")
const PAINT:=preload("res://world/painting/core/paint_session.gd")
const INDEX:=preload("res://world/painting/painting_registry.gd")
const FX:=preload("res://world/inventory/exchange.gd")
const SIZE:=Vector2i(270,438)
const PAD:=Rect2(812,106,292,474)
const ACCENT:=Color("50436a")
const NIGHT:=Color("47416d")
const TITLES:={"journal":"Field notes","puzzlebook":"The pear puzzle","sketch":"Studio sketchbook","night_chart":"Observing log","notes":"Notes for the house"}
const PAGE:={
	"journal":[
		["First blossom","The first blossoms opened on the warm side of the wall. I took a cutting for the kitchen window. It’s already putting out two little green leaves."],
		["After the rain","Picked just enough fruit for the morning. The rest can ripen on the tree. The herb pots still need a drink before the sun catches them."]],
	"puzzlebook":[
		["Nine little squares","A pear tree ran out of room in its frame, so I cut it into nine pieces. The little gold leaves show which way the branches should go."],
		["How the branches meet","Turn a tile until its gold leaf lies on the left. Work your way round the edge, then match the centre. Turn the centre again to start over."]],
	"sketch":[
		["A study in colour","The shadow under the eaves turns quite blue in the late afternoon. Try a little amber on the roof trim before the sun goes down."],
		["From the window","For the round ends of the roof, keep one side of the brush quite dry. Leave the paper bare where the light catches."]],
	"night_chart":[
		["The watch","The brightest bead on the orrery goes around twice before I finish a cup of tea. I keep a chart by the telescope and carry it down to compare."],
		["The western roof","One little star keeps slipping behind the vane. A change of seats does it. Mark the angle of the lens before coming downstairs."]],
	"notes":[
		["The two lamps","One chain is for the front step. The other lights the reading window. Leave that one on for me if the train is late."],
		["On the sill","I left the key under the blue dish. There’s a seat by the little window if you want to watch the lights come on across the valley."]]}
var ui:Node
var origin:Node3D
var home:Node3D
var kind:=""
var title:=""
var byline:=""
var pages:Array=[]
var drawing:RefCounted
var sheet:ImageTexture
var journal:=0
var pigment:=5
var tool:=&"brush"
var held:=""
var regions:={}
var note:=""
var traced:=false
var saved:=false
var dragging:=false
var uid:=""
var accent:Color

static func open(inventory:Node,desk:Node3D,room:Node3D,tag:String)->bool:
	if not is_instance_valid(inventory) or inventory.has_node("WorkSurface"):return false
	var screen:Control=load("res://world/household/paper.gd").new()
	screen.ui=inventory
	screen.origin=desk
	screen.home=room
	screen.kind=room.rows[tag].action
	return SURFACE.present(inventory,desk,screen)!=null

func _select_copy()->void:
	title=TITLES[kind]
	byline=home.doc.get("name",str(home.doc.get("id","")).trim_prefix("court_").capitalize())
	pages=PAGE[kind]
	var local:Variant=home.doc.get("readings",{})
	if not local is Dictionary:return
	var custom:Variant=local.get(kind)
	if not custom is Array or custom.size()!=3 or not custom[0] is String or custom[0].strip_edges().is_empty():return
	for i:int in [1,2]:
		var leaf:Variant=custom[i]
		if not leaf is Array or leaf.size()!=2 or not leaf[0] is String or not leaf[1] is String:return
		if leaf[0].strip_edges().is_empty() or leaf[1].strip_edges().is_empty():return
	title=custom[0]
	pages=custom.slice(1)


func mounted()->void:
	var seasons:=get_tree().get_first_node_in_group("season_state")
	if seasons!=null and seasons.has_signal("day_stepped"):seasons.connect("day_stepped",queue_redraw.unbind(1))
	_select_copy()
	drawing=PAINT.new(SIZE.x,SIZE.y)
	drawing.name_dips=false
	drawing.brush_size=3
	drawing.sponge_size=6
	var saved_id:=str(home.state.get("sheet/"+kind,""))
	if INDEX.valid_art_id(saved_id):
		var path:=INDEX.path("wip_"+saved_id+".png")
		if not path.is_empty() and FileAccess.file_exists(path):
			var old:=Image.load_from_file(path)
			if old and old.get_size()==SIZE:drawing.load_image(old)
	uid=saved_id
	sheet=ImageTexture.create_from_image(drawing.canvas.get_image())
	accent=NIGHT if kind=="night_chart" else LEAF
	_dip(int(home.state.get("#ink",5 if kind!="night_chart" else 2)))
	journal=posmod(int(home.state.get("page/"+kind,0)),2)
	SFX.play_at(origin,"page")

func _dip(colour:int)->void:
	pigment=posmod(colour,drawing.palette_count())
	drawing.rinse()
	for i in PAINT.PigmentBrush.LOAD_UP_RUN:drawing.dip(pigment)
	tool=&"brush"
	home.state["#ink"]=pigment

func _store()->bool:
	if not traced:return true
	var id:=Crypto.new().generate_random_bytes(12).hex_encode()
	var file:=INDEX.path("wip_"+id+".png")
	if file.is_empty() or DirAccess.make_dir_recursive_absolute(file.get_base_dir())!=OK:return false
	var fresh:=file+".tmp"
	var writer:=FileAccess.open(fresh,FileAccess.WRITE)
	if not writer:return false
	writer.store_buffer(drawing.canvas.get_image().save_png_to_buffer())
	writer.flush()
	var ok:=writer.get_error()==OK
	writer.close()
	if not ok or DirAccess.rename_absolute(fresh,file)!=OK:return false
	uid=id
	home.state["sheet/"+kind]=id
	traced=false
	return true

func leaving()->void:
	if drawing:
		drawing.end_all_touches()
		if traced and is_instance_valid(home):_store()

func _frame_page()->void:
	if saved:return
	drawing.end_all_touches()
	if not drawing.canvas.get_image().get_used_rect().has_area():
		note="Make a mark on your page first."
		return
	if FX.have(ui.inventory,"goods:canvas")<1:
		note="A blank canvas from the market makes one print."
		return
	if INDEX.snapshot().art.size()>=INDEX.MAX_ENTRIES:
		note="Your gallery is full."
		return
	if not _store() or uid.is_empty():
		note="Couldn’t save the page."
		return
	var id:=Crypto.new().generate_random_bytes(12).hex_encode()
	var path:=INDEX.art_path(id)
	var paper:Image=drawing.canvas.get_image_copy()
	if kind=="night_chart":
		var sky:=Image.create_empty(SIZE.x,SIZE.y,false,Image.FORMAT_RGBA8)
		sky.fill(NIGHT)
		sky.blend_rect(paper,Rect2i(Vector2i.ZERO,SIZE),Vector2i.ZERO)
		paper=sky
	if path.is_empty() or INDEX.flatten(paper).save_png(path)!=OK:
		note="Couldn’t frame the page."
		return
	var result:=FX.swap(ui.inventory,["goods:canvas"],"art:"+id)
	if result.has("error"):
		note="Make room for your print first."
		return
	INDEX.add_art(id,"P",byline+" · "+title)
	saved=true
	note="One framed copy is in the briefcase."
	SFX.play_at(origin,"stow")

func _button(id:String,r:Rect2,label:String,bold:=false,points:=18)->void:
	regions[id]=r
	var color:=accent if bold else MAPLE
	_box(r,color.darkened(.1) if held==id else color,16)
	_center(label,r.get_center().x,r.get_center().y+.32*points,r.size.x-16,points,STRONG,IVORY if bold else INK)

func _planetarium(c:Vector2)->void:
	_circle(c,97.,NIGHT)
	for r in [24.,47.,70.,93.]:draw_arc(c,r,0,TAU,80,Color("9489b6"),1.,true)
	var sky:=home.get_node_or_null("/root/TimeOfDay")
	var t:=.0 if sky==null else float(sky.hours)*(PI/12.)
	for i in 5:
		var a:=t/(i+1)+i*1.91+.31*journal
		var p:=c+Vector2(cos(a),sin(a))*(22.+i*16)
		_circle(p,5.-i*.4,PEONY if i%2 else MINT)
	for j in 8:
		var a:=j*TAU/8.
		var n:=Vector2(sin(a),cos(a))
		draw_line(c+94*n,c+101*n,FAWN,1.5,true)
	_star(c,13.,Color("fcd785"))
	for j in 18:
		var n:=Vector2(cos(j*3.21),sin(j*3.21))
		_circle(c+n*(22.+fposmod(j*14.47,64.)),1.34,IVORY)

func _orchard(c:Vector2)->void:
	_oval(c+Vector2(0,45),145,36,Color("e1e7cc"),.04)
	for n in [-1,1]:
		draw_polyline(PackedVector2Array([c+Vector2(0,48),c+Vector2(-3,1),c+Vector2(n*52,-39)]),Color("9c6b52"),8.,true)
	for j in 8:
		var a:=float(j)/8.*TAU
		var p:=c+Vector2(cos(a)*61.,sin(a)*45.-32.)
		_oval(p,48.,37.,[Color("6f9b6a"),Color("8fb479"),HERB][j%3],a)
	_oval(c+Vector2(0,-36),47,49,Color("98be7d"))
	for j in 7:
		var a:=float(j)/7.*TAU
		var p:=c+Vector2(cos(a)*67.,sin(a)*41.-32.)
		if journal==0 and kind=="journal":_posy(p,12.,IVORY)
		else:_apple(p,11.,Color("dfe989") if home.doc.id=="07" else Color("f9ad54"))
	for side in [-1,1]:_branch(c+Vector2(side*76,55),.644,side)

func _date_line()->String:
	var day:=preload("res://world/life/world_days.gd").player_day()
	return "Day %d    ·    %d of 2"%[day,journal+1]

func _draw()->void:
	if not drawing:return
	regions.clear()
	_book()
	_center(title,346,117,488,34,HEAD,INK)
	_center(byline,346,154,450,19,ITALIC,SUB)
	if kind=="night_chart":_planetarium(Vector2(345,281))
	elif kind in ["journal","puzzlebook"]:_orchard(Vector2(345,300))
	else:
		for j in range(2):
			_branch(Vector2(326,358),1.1,1.-2*j)
			_posy(Vector2(345+(1.-2*j)*63,289),37.,HONEY if j==0 else PEONY)
		_posy(Vector2(332,236),31.,BERRY)
		_star(Vector2(399,225),12.)
	var row:Array=pages[journal]
	_center(row[0],344,416,492,25,HEAD,INK)
	draw_multiline_string(BODY,Vector2(115,464),row[1],HORIZONTAL_ALIGNMENT_LEFT,454,20,5,SUB)
	_button("flip",Rect2(142,612,388,54),"Next entry" if journal==0 else "Previous entry")
	_center(_date_line(),345,693,473,16,STRONG,PENCIL)
	_center("A page for you",960,86,328,24,HEAD,INK)
	_box(PAD.grow(4.),RULE,5)
	_box(PAD,NIGHT if kind=="night_chart" else IVORY,4)
	draw_texture_rect(sheet,PAD,false)
	regions["draw"]=PAD
	for i in 10:
		var p:=Vector2(746.,142.+42.*i)
		regions[str(i)]=Rect2(p-Vector2(22,20),Vector2(44,41))
		_circle(p,18.5,accent if pigment==i and tool==&"brush" else RULE)
		_circle(p,16.,IVORY)
		_circle(p,14.,drawing.palette_color(i))
	_button("exit",Rect2(1160,59,55,44),"×",false,27)
	_button("rub",Rect2(698,536,94,48),"Eraser",tool==&"sponge",16)
	_button("pen",Rect2(698,596,94,43),"Pencil",tool==&"pencil",16)
	_button("undo",Rect2(808,596,101,43),"Undo")
	_button("redo",Rect2(914,596,101,43),"Redo")
	_button("frame",Rect2(1021,596,168,43),"Packed" if saved else "Frame a copy",true,17)
	var line:=note
	if line=="":line="Your marks stay in the book. One blank canvas makes a print."
	_center(line,942,677,512,16,ITALIC,SUB)

func _which(p:Vector2)->String:
	for k:String in regions:
		if regions[k].has_point(p):return k
	return ""

func _draw_at(p:Vector2)->void:
	var cell:=Vector2i(((p-PAD.position)/PAD.size)*Vector2(SIZE))
	var changed:int=drawing.touch_move(tool,cell) if dragging else drawing.touch_begin(tool,cell)
	dragging=true
	if changed>0:_upload()

func _upload()->void:
	sheet.update(drawing.canvas.get_image())
	traced=true
	saved=false
	note=""
	queue_redraw()

func _end()->void:
	if not dragging:return
	dragging=false
	drawing.touch_end(tool)

func request_exit()->void:
	_end()
	if _store():dismiss.emit()
	else:
		note="Couldn’t save this page. Try closing again."
		queue_redraw()

func key(code:int)->void:
	match code:
		KEY_Z:_activate("undo")
		KEY_Y:_activate("redo")
		KEY_RIGHT,KEY_LEFT:_activate("flip")

func _activate(s:String)->void:
	_end()
	if s.is_valid_int():_dip(int(s))
	match s:
		"flip":
			journal=1-journal
			home.state["page/"+kind]=journal
			SFX.play_at(origin,"page")
		"rub":tool=&"sponge"
		"pen":tool=&"pencil"
		"undo","redo":
			var ok:bool=drawing.undo() if s=="undo" else drawing.redo()
			if ok:_upload()
		"exit":request_exit()
		"frame":_frame_page()
	queue_redraw()

func _gui_input(event:InputEvent)->void:
	if event is InputEventMouseMotion:
		if held=="draw" and PAD.has_point(event.position):_draw_at(event.position)
		elif dragging:_end()
		mouse_default_cursor_shape=CURSOR_CROSS if PAD.has_point(event.position) else CURSOR_POINTING_HAND if _which(event.position)!="" else CURSOR_ARROW
		return
	if not event is InputEventMouseButton:return
	accept_event()
	if event.button_index!=MOUSE_BUTTON_LEFT:return
	var which:=_which(event.position)
	if event.pressed:
		held=which
		if which=="draw":_draw_at(event.position)
	else:
		_end()
		if held==which:_activate(which)
		held=""
	queue_redraw()

