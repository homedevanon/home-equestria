extends "res://world/cooking/book_art.gd"
## Rainwell glazing bench. Drawn hit areas and the one interactive viewport line up
## with the same 1280 x 800 sheet in desktop and spatial modes.
const CODE:=preload("res://world/pottery/vase_code.gd")
const STAGE:=preload("res://world/pottery/turntable.gd")
const LILAC:=Color("6d557f")
const DARK:=Color("40314d")
const HEATHER:=Color("eedeea")
const PALE:=Color("faf3e2")
const BRASS:=Color("eeb764")
const FEATURES:=["Foot","Belly","Neck","Lip","Height"]
const TOOLS:=["Brush","Pencil","Scraper"]
const INTRO:="Pull a handle to shape the clay. Drag the vase to turn."
const BURN:="Your vase is in your case."
const GLAZE:="Decorate the clay. Turn the wheel to reach the back."
var stage:SubViewport
var painting:RefCounted
var values:Array
var template:=0
var angle:=.0
var selected:=1
var mixing:=false
var spinning:=false
var status:=""
var hit:Dictionary={}
var hover:=""
var held:=""
var editing:=false
var fired:=false
var changed_since:=false
var from_wheel:=false
var page:=0
var variants:Array[String]=[]
var confirm:=""
var original:=""
var partner_name := ""
var partner_shapes := true

func rect(id:String,r:Rect2,tone:Color,edge:=Color.TRANSPARENT,radius:=18,stroke:=0)->void:
	hit[id]=r
	_box(r,tone.darkened(.08) if held==id else (tone.lightened(.085) if hover==id else tone),radius,edge,stroke)

func button(id:String,r:Rect2,text:String,strong:=false,fs:=20,rose:=false)->void:
	var shade:=(BERRY if rose else HERB) if strong else HEATHER
	_box(Rect2(r.position+Vector2(0,4),r.size),shade.darkened(.196),int(r.size.y*.39))
	rect(id,r,shade,Color.TRANSPARENT,int(r.size.y*.39))
	_center(text,r.get_center().x,r.get_center().y+fs*.305,r.size.x-18,fs,STRONG,PALE if strong else DARK)

func _draw()->void:
	if not is_instance_valid(stage):return
	hit.clear()
	_box(Rect2(31,47,1218,722),SHADE,44)
	_box(Rect2(31,32,1218,722),DARK,44)
	_box(Rect2(39,38,1202,703),LILAC,40,BRASS,2)
	_box(Rect2(653,55,568,670),PAPER,32)
	_alcove()
	if editing:_paint_controls()
	else:_wheel_controls()
	draw_texture_rect(stage.get_texture(),STAGE.RECT,false)
	button("leave",Rect2(1134,82,55,46),"×",false,32)
	_center(status if status!="" else (GLAZE if editing else (BURN if fired else INTRO)),925,611,502,18,STRONG,(BERRY if status!="" else SUB))
	if confirm!="":
		button("remain",Rect2(684,636,241,61),"Keep working")
		button("discard",Rect2(939,636,247,61),"Discard changes",true,21,true)
	elif editing:
		button("finish",Rect2(875,636,310,59),"Save my painting",true,23)
		button("unpaint",Rect2(684,636,175,59),"Rinse all")
	elif fired:
		button("more",Rect2(684,636,231,59),"Make another")
		button("paint",Rect2(930,636,257,59),"Paint this vase",true,22)
	else:
		if partner_name!="":button("swap",Rect2(684,636,163,59),"Swap roles")
		else:button("reset",Rect2(684,636,163,59),"Reset")
		button("fire",Rect2(860,636,322,59),"Fire and pack",true,22)

func _alcove()->void:
	_box(Rect2(78,58,548,648),Color("553e63"),180,Color("95759a"),2)
	_box(Rect2(87,67,530,633),Color("594569"),178,Color("796182"),1)
	for i in 12:
		var ratio:=i/12.
		_oval(Vector2(349,413),267.-i*11,288.-i*11,Color("674e76").lerp(Color("a36985"),ratio))
	for i in 16:
		var a:=lerpf(-2.8,-.341,i/15.)
		var c:=Vector2(352+249*cos(a),330+245*sin(a))
		if i in [4,11]:continue
		if i in [1,14]:_star(c,11 if i in [1,14] else 8,BRASS)
		else:_circle(c,2.8,Color("efc899"))
	_center("R A I N W E L L    ·    P O T T E R Y",352,136,401,18,STRONG,PALE)
	var base:Vector2=STAGE.RECT.position+stage.lens.unproject_position(Vector3.ZERO)
	var x:=base.x
	var y:=base.y
	for j in range(12):
		_oval(Vector2(x,y+13.-j*1.37),209,37.4,(Color("61415c") if j<3 else Color("bc7859") if j<8 else Color("e1a45e")))
	_oval(base+Vector2(0,-2),204.,36.,Color("ffdb8b"))
	_oval(base+Vector2(0,-2),192.,33.,Color("ebb36e"))
	_oval(base+Vector2(0,-2),184.,31.5,Color("f8c377"))
	for i in 18:
		var a:=angle+TAU*float(i)/18.
		var p:=base+Vector2(195.*sin(a),33.*cos(a)-2)
		_oval(p,5.,1.63,Color("c68152"))
	_oval(base+Vector2(4,0),stage.vase.bounds.size.x*511.,stage.vase.bounds.size.x*91.,Color("723f5455"))
	_star(Vector2(143,313),12.,Color("b68ba6"))
	_star(Vector2(545,235),8.3,Color("eec291"))
	_star(Vector2(176,466),7.,Color("b68ba6"))
	_star(Vector2(562,419),11.,Color("e0a784"))
	button("left",Rect2(150,652,89,48),"‹",false,34)
	if partner_name!="" and not partner_shapes and not editing and not fired:
		_center("Turning for you",362,683,209,19,STRONG,PALE)
	else:button("spin",Rect2(253,652,220,48),"Stop" if spinning else "Turn the wheel",spinning)
	button("right",Rect2(487,652,89,48),"›",false,34)
	hit.canvas=STAGE.RECT

func _title(text:String,detail:String)->void:
	_word(text,Vector2(691,118),421,34,HEAD,DARK)
	_word(detail,Vector2(692,154),472,18,ITALIC,SUB)
	draw_line(Vector2(689,173),Vector2(1181,173),RULE,1.6,true)

func _wheel_controls()->void:
	if partner_name!="" and not fired:
		_title("On the wheel",("You turn · %s shapes" if partner_shapes else "%s turns · You shape")%partner_name.left(28))
	else:_title("On the wheel","Choose a form to start with, then shape it your way.")
	for i in CODE.NAMES.size():
		var r:=Rect2(685+101*i,190,95,49)
		button("t"+str(i),r,CODE.NAMES[i],template==i and not changed_since,17)
	var order:=[3,2,1,0,4]
	for i in order.size():
		var idx:int=order[i]
		var y:=285+52*i
		var is_on:=idx==selected and not fired
		var tint:=LILAC if not is_on else HERB
		var x:=822+float(values[idx])*276.
		hit["s"+str(idx)]=Rect2(682,y-22,501,46)
		_word(FEATURES[idx],Vector2(694,y+7),114,21,STRONG,tint)
		_box(Rect2(822,y-5,276,10),Color("e8d3bd"),5)
		_box(Rect2(822,y-5,maxf(11.,x-822),10),tint,5)
		if is_on:_circle(Vector2(x,y),18.,MINT)
		_circle(Vector2(x,y),13.,tint)
		_circle(Vector2(x,y),7.6,IVORY)
		var distance:float=CODE.height(values)*100.
		if idx!=4:
			var j:int=[1,11,20,27][idx]
			distance=200.*float(stage.vase.profile[j].x)
		_center("%.1f cm"%distance,1149,y+6,82,16,STRONG,SUB)
	draw_line(Vector2(688,525),Vector2(1178,525),RULE,1.,true)
	_word(CODE.GROUND[values[5]],Vector2(691,563),135,19,STRONG,INK)
	for i in CODE.COLOURS.size():_chip("c"+str(i),Vector2(844+52*i,555),CODE.COLOURS[i],i==values[5],18.3)

func _chip(id:String,at:Vector2,c:Color,marked:bool,r:float)->void:
	hit[id]=Rect2(at-Vector2.ONE*(r+5.),Vector2.ONE*(r+5.)*2.)
	_circle(at+Vector2(0,3),r+2.,Color("dfc8b4"))
	_circle(at,r+4.1,HERB if marked else (HONEY if hover==id else Color("e5caac")))
	_circle(at,r+1.6,IVORY)
	_circle(at,r,c)
	_oval(at+Vector2(-r*.28,-r*.39),r*.298,r*.133,Color("ffffff8c"),-.56)

func _paint_controls()->void:
	_title("At the easel","Dip once for colour, or mix two on the brush.")
	for i in 3:button("tool"+str(i),Rect2(688+168*i,193,158,48),TOOLS[i],painting.tool==painting.TOOLS[i])
	var current:Color=painting.colour()
	_word("Pigments",Vector2(694,292),124,22,STRONG,INK)
	button("blend",Rect2(973,258,205,44),"Mix on brush" if mixing else "Pure colour",mixing,18)
	for i in painting.session.palette_count():
		_chip("well"+str(i),Vector2(716+(i%5)*64,342+62*floori(i/5.)),painting.session.palette_color(i),
			i==painting.source and painting.tool==&"brush" and not painting.mixed,23.5)
	_oval(Vector2(1101,370),62.,54.,Color("debb96"))
	_oval(Vector2(1101,364),61.,53.,IVORY)
	_oval(Vector2(1101,364),51.,46.,Color("ebd8ce"))
	_oval(Vector2(1101,365),46.,41.,current)
	_oval(Vector2(1091,345),14.,6.,Color("ffffff64"),-.41)
	var ink:String=painting.session.palette_name(painting.source)
	if painting.mixed:ink="Mixed pigment"
	if painting.tool!=&"brush":ink="Graphite" if painting.tool==&"pencil" else "Bare clay"
	_center(ink,1101,442,184,16,STRONG,SUB)
	_word("Width",Vector2(694,489),102,19,STRONG,LILAC)
	for i in 4:
		var p:=Vector2(833+i*52,482)
		_chip("w"+str(i+1),p,IVORY,painting.thickness==i+1,17.)
		_circle(p,3.1+i*2.8,current.darkened(.2))
	button("undo",Rect2(1026,462,76,41),"Undo",false,16)
	button("redo",Rect2(1110,462,76,41),"Redo",false,16)
	if variants.size()>1:
		button("prev",Rect2(690,525,77,45),"‹",false,31)
		_center("Vase %d of %d"%[page+1,variants.size()],933,555,278,20,STRONG,DARK)
		button("next",Rect2(1106,525,77,45),"›",false,31)
	else:
		_center("Hold the brush still as the wheel turns to paint a band.",942,551,480,17,ITALIC,SUB)

