extends Control
## Paper, ribbon, painted sprigs and little pieces of brass. Everything is drawn in
## logical page pixels so the same pages stay sharp on the flat screen and in a headset.
const BODY:=preload("res://world/books/fonts/AtkinsonHyperlegible-Regular.ttf")
const STRONG:=preload("res://world/books/fonts/AtkinsonHyperlegible-Bold.ttf")
const HEAD:=preload("res://world/ui/fonts/CelestiaMediumRedux.ttf")
const ITALIC:=preload("res://world/books/fonts/Literata-Italic.ttf")
const SCRIPT:=preload("res://world/ui/fonts/CelestiaMediumRedux.ttf")
const INK:=Color("503947")
const SUB:=Color("805856")
const LEAF:=Color("215f55")
const HERB:=Color("358273")
const MINT:=Color("d2ebd9")
const HONEY:=Color("d59139")
const BERRY:=Color("a34155")
const PEONY:=Color("e57476")
const FAWN:=Color("debb91")
const MAPLE:=Color("f8deba")
const IVORY:=Color("fffaf0")
const PAPER:=Color("fff4dd")
const PENCIL:=Color("8c6763")
const RULE:=Color("e2c8a0")
const ROSE:=Color("fbe2da")
const SHADE:=Color("5126392e")
var _boxes:={}
var _polka=PackedVector2Array()
var _icons:={}
var _vein:=Color("70a87c")

func _box(r:Rect2,c:Color,rad:int=12,edge:=Color.TRANSPARENT,border:=0)->void:
	var id:=[c,rad,edge,border]
	if not _boxes.has(id):
		var style:=StyleBoxFlat.new()
		style.bg_color=c
		style.corner_detail=10
		style.set_corner_radius_all(rad)
		style.border_color=edge
		style.set_border_width_all(border)
		_boxes[id]=style
	draw_style_box(_boxes[id],r)

func _word(s:String,at:Vector2,w:float,sz:int,f:Font=BODY,c:=INK,alignment:=HORIZONTAL_ALIGNMENT_LEFT)->void:
	while sz>12 and f.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,sz).x>w:sz-=1
	draw_string(f,at.round(),s,alignment,w,sz,c)

func _center(s:String,x:float,y:float,w:float,sz:int,f:Font=BODY,c:=INK)->void:
	_word(s,Vector2(x-w*.5,y),w,sz,f,c,HORIZONTAL_ALIGNMENT_CENTER)

func _polygon(points:Array,tone:Color)->void:
	draw_colored_polygon(PackedVector2Array(points),tone)

func _circle(p:Vector2,r:float,c:Color)->void:
	draw_circle(p,r,c,true,-1.,true)

func _oval(p:Vector2,w:float,h:float,c:Color,rot:=0.)->void:
	var a:=PackedVector2Array()
	for i in 28:
		var phase:=float(i)*TAU/28.
		a.append(p+Vector2(w*cos(phase),h*sin(phase)).rotated(rot))
	draw_colored_polygon(a,c)

func _sprout(p:Vector2,d:Vector2,tone:Color,w:=5.)->void:
	var v:=d.normalized().orthogonal()*w
	var a:=PackedVector2Array()
	for i in 9:a.append(p.bezier_interpolate(p+v*.793,p+d*.58+v,p+d,i/8.))
	for i in range(1,8):a.append((p+d).bezier_interpolate(p+.524*d-v*1.038,p-v*.49,p,i/8.))
	draw_colored_polygon(a,tone)

func _posy(p:Vector2,r:float,c:Color,h:=0.)->void:
	for j in 5:
		var a:=h+tau5(j)
		_oval(p+Vector2.from_angle(a)*r*.631,r*.571,r*.419,c,a)
	_circle(p,r*.303,Color("ffdd7e"))
	_circle(p+Vector2(-.079,-.069)*r,r*.131,IVORY)

func tau5(i:int)->float:return float(i)*TAU/5.

func _branch(p:Vector2,s:float,face:float,short:=false)->void:
	var q:=[]
	for j in range(11):
		var u:=float(j)/10.
		q.append(p+Vector2(face*65.*u,-86.*u+19.*sin(u*PI))*s)
	draw_polyline(PackedVector2Array(q),Color("59896c"),s*2.36,true)
	for i in [1,4,7,9]:
		var start:Vector2=q[i]
		_sprout(start,start.direction_to(q[i+1]).rotated(-.753*face)*19.*s,_vein if i%2 else LEAF,6.5*s)
		_sprout(start,start.direction_to(q[i+1]).rotated(.992*face)*21.*s,Color("86ac75"),6.2*s)
	if not short:
		_posy(q[8]+Vector2(18*face,-12.)*s,10.7*s,PEONY,.26)
		_posy(q[4]+Vector2(-7*face,-9.)*s,8.66*s,IVORY,.68)
		_posy(q[10],6.65*s,Color("edb350"))

func _star(p:Vector2,r:float,c:=HONEY)->void:
	var a:=[]
	for i in 8:a.append(p+Vector2.from_angle(i*PI/4.)*r*(1. if i%2==0 else .278))
	_polygon(a,c)

func _check(p:Vector2,c:=LEAF,s:=1.)->void:
	draw_polyline(PackedVector2Array([p+Vector2(-6,-.35)*s,p+Vector2(-1.65,4.19)*s,p+Vector2(7.42,-5.591)*s]),c,2.89*s,true)

func _heart(p:Vector2,r:float,color:Color)->void:
	var q:=PackedVector2Array()
	for i in range(36):
		var t:=float(i)*TAU/36.
		q.append(p+Vector2(16.*sin(t)*sin(t)*sin(t),-13.*cos(t)+5.*cos(2*t)+2.*cos(3*t)+cos(4*t))*r/17.)
	draw_colored_polygon(q,color)

func _apple(p:Vector2,r:float,c:=BERRY)->void:
	_oval(p+Vector2(-.26,.06)*r,.653*r,.795*r,c,-.35)
	_oval(p+Vector2(.29,.057)*r,.668*r,.804*r,c,.362)
	_sprout(p+Vector2(.07,-.659)*r,Vector2(.724,-.443)*r,LEAF,.279*r)
	draw_line(p+Vector2(0,-.57)*r,p+Vector2(-.16,-1.171)*r,INK,r*.134,true)
	_oval(p+Vector2(-.514,-.294)*r,.11*r,.205*r,Color("ffd1ab"),.56)

func _book()->void:
	# Padded cover and reveal of the fore edge.
	for j in range(6,0,-1):_box(Rect2(24-j,35+j*2,1232+j*2,722+j),Color(.061,.027,.064,.072),40)
	_box(Rect2(23,25,1234,732),Color("164442"),37)
	_box(Rect2(23,20,1234,728),Color("337969"),37,Color("174f4a"),3)
	_box(Rect2(33,30,1214,707),Color("377d69"),29,Color("dcb673"),2)
	for x in [44.,647.]:
		_box(Rect2(x,52,586,676),Color("c3946c"),22)
		_box(Rect2(x,48,587,675),MAPLE,22,Color("c9a278"),2)
		_box(Rect2(x+4,44,583,672),Color("f6e4c2"),20,FAWN,1)
		_box(Rect2(x+6,40,580,669),Color("fff1d5"),17)
	_box(Rect2(56,37,594,669),PAPER,23)
	_box(Rect2(632,37,595,669),Color("fff5df"),23)
	# Warm paper texture, always in the same place when the book reopens.
	if _polka.is_empty():
		var rng:=RandomNumberGenerator.new()
		rng.seed=13258
		for i in 977:_polka.append(Vector2(rng.randf_range(71,1213),rng.randf_range(57,689)))
	for p in _polka:draw_line(p,p+Vector2(1.4,.38),Color(.69,.406,.251,.11),1.3,true)
	for j in range(38):
		var a:=pow(1.-float(j)/38.,2.234)
		draw_rect(Rect2(639-j,39,1.19,663),Color(.365,.154,.079,a*.18))
		draw_rect(Rect2(640+j,39,1.19,663),Color(.365,.174,.059,a*.147))
	# Three pairs of brass stitches on a linen hinge.
	draw_line(Vector2(640,37),Vector2(640,707),Color("be916a"),2.,true)
	for y in [119,159,351,391,580,620]:
		for x in [630,650]:
			_circle(Vector2(x,y),5.16,Color("ae7959"))
			_circle(Vector2(x,y+1.),3.012,Color("724946"))
		var line0:=PackedVector2Array()
		for j in 11:line0.append(Vector2(630+j*2,y-3.78*sin(j*PI*.1)))
		draw_polyline(line0,Color("97714b"),5.1,true)
		draw_polyline(line0,Color("ebbc77"),3.29,true)
	# Ribbon slips out below the gutter.
	_polygon([Vector2(665,709),Vector2(702,709),Vector2(705,788),Vector2(686,773),Vector2(667,789)],BERRY)
	draw_line(Vector2(672,710),Vector2(673,772),PEONY,2.,true)
	draw_line(Vector2(696,710),Vector2(698,773),PEONY,2.,true)

func _photo(slug:String,p:Vector2,diameter:float,shadow:=true)->void:
	if not _icons.has(slug):_icons[slug]=load("res://world/cooking/portraits/"+slug+".res")
	var tex:Texture2D=_icons[slug]
	if not tex:return
	if shadow:
		var ratio:=.266 if slug in ["banana-nut-muffin","orchard-cup","strawberry-cinnamon-cilantro-cupcake"] else .439
		for j in range(3,0,-1):
			_oval(p+Vector2(0,diameter*ratio*.888),diameter*(.194+.018*j),diameter*(.039+.006*j),Color(.376,.194,.077,.071))
	draw_texture_rect(tex,Rect2(p-Vector2.ONE*diameter*.5,Vector2.ONE*diameter),false)

