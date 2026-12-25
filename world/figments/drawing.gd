extends RefCounted
## What a figment is made of: a short list of simple shapes on a page of 100 by 100, x to the right
## and y down. A stroke of the player's and a shape of the AI's are the same kind of thing. An
## answer of the AI is read as data: known words, clamped numbers, counted points. Nothing in it is
## ever run, and an answer that does not hold is dropped as a whole.
const CRAFT:=preload("res://world/figments/craft.gd")
const SIDE:=100.
## Pixels along one side of the page. The page is painted in real pixels, as it was in 1992.
const PIXELS:=192
const PX:=PIXELS/SIDE
const PAGE_SHAPES:=1200
const REPLY_SHAPES:=90
const REPLY_POINTS:=140
const HAND_POINTS:=1500
const REPLY_BYTES:=65536
const THIN:=.55
const FAT:=20.
## Bytes of the page that go along with a wish.
const TELL_BYTES:=20000

## One shape as the page keeps it: points of its line, colour of the line (clear for none), colour
## inside, thickness, whether the line closes. rub: takes colour away instead.
static func shape(points:PackedVector2Array,ink:Color,width:float,fill:=Color.TRANSPARENT,closed:=false,rub:=false,by:="hand")->Dictionary:
	return {"id":0,"by":by,"points":points,"ink":ink,"width":clampf(width,THIN,FAT),"fill":fill,"closed":closed,"rub":rub}

static func number(raw:Variant,fallback:float)->float:
	return float(raw) if typeof(raw) in [TYPE_INT,TYPE_FLOAT] and is_finite(float(raw)) else fallback

static func _colour(raw:Variant)->Color:
	if not raw is String or raw.length()>24 or raw.to_lower() in ["","none","transparent"]:return Color.TRANSPARENT
	var found:=Color.from_string(raw,Color.TRANSPARENT)
	if found.a>0.:found.a=1.
	return found

static func _pair(raw:Variant,fallback:Vector2)->Vector2:
	if not raw is Array or raw.size()!=2:return fallback
	return Vector2(number(raw[0],fallback.x),number(raw[1],fallback.y))

static func read_points(raw:Variant,most:int)->PackedVector2Array:
	var found:=PackedVector2Array()
	if not raw is Array:return found
	var flat:Array=[]
	for one:Variant in raw:
		if one is Array:flat.append_array(one)
		else:flat.append(one)
		if flat.size()>most*2+2:return PackedVector2Array()
	if flat.size()%2!=0:return found
	for i:int in range(0,flat.size(),2):
		var p:=Vector2(number(flat[i],INF),number(flat[i+1],INF))
		if not p.is_finite():return PackedVector2Array()
		found.append(p.clampf(-25.,125.))
	return found

## A soft line through the points.
static func _soft(points:PackedVector2Array,closed:bool)->PackedVector2Array:
	var n:=points.size()
	if n<3:return points
	var found:=PackedVector2Array()
	for i:int in (n if closed else n-1):
		var a:=points[posmod(i-1,n)] if closed or i>0 else points[i]
		var b:=points[i]
		var c:=points[(i+1)%n]
		var d:=points[(i+2)%n] if closed or i+2<n else c
		for step:int in 6:found.append(b.cubic_interpolate(c,a,d,step/6.))
	if not closed:found.append(points[n-1])
	return found

static func _shape_of(raw:Variant)->Dictionary:
	if not raw is Dictionary:return {}
	var ink:=_colour(raw.get("ink"))
	var fill:=_colour(raw.get("fill"))
	if ink.a==0. and fill.a==0.:return {}
	var width:=number(raw.get("w"),1.6)
	var points:=PackedVector2Array()
	var closed:=true
	var turn:=deg_to_rad(number(raw.get("turn"),0.))
	match str(raw.get("k","")):
		"path":
			closed=raw.get("closed")==true or ink.a==0.
			points=read_points(raw.get("p"),REPLY_POINTS)
			if raw.get("soft")==true:points=_soft(points,closed)
		"oval":
			var middle:=_pair(raw.get("at"),Vector2.INF)
			var reach:=_pair(raw.get("r"),Vector2.ONE*number(raw.get("r"),0.)).clampf(0.,70.)
			if not middle.is_finite() or reach.x<=0. or reach.y<=0.:return {}
			middle=middle.clampf(-25.,125.)
			for i:int in 40:points.append(middle+(Vector2.from_angle(TAU*i/40.)*reach).rotated(turn))
		"box":
			var middle:=_pair(raw.get("at"),Vector2.INF)
			var size:=_pair(raw.get("size"),Vector2.ZERO).clampf(0.,140.)
			if not middle.is_finite() or size.x<=0. or size.y<=0.:return {}
			middle=middle.clampf(-25.,125.)
			for corner:Vector2 in [Vector2(-.5,-.5),Vector2(.5,-.5),Vector2(.5,.5),Vector2(-.5,.5)]:points.append(middle+(corner*size).rotated(turn))
	if points.is_empty():return {}
	return shape(points,ink,width,fill,closed,false,"ai")

## The answer to a wish. {"error":words} or {"shapes":[],"remove":[ids],"about":{}}. An error, and a
## drawing whose function is no good ("trouble"), carries "wrong": what to tell the AI about it.
## `there` holds the shapes the AI was told about: it can take away only those.
static func read_reply(text:String,there:PackedInt32Array)->Dictionary:
	if text.length()>REPLY_BYTES:return _no("That answer was too long.","The answer was too long. Use fewer shapes and points.")
	var from:=text.find("{")
	var to:=text.rfind("}")
	if from<0 or to<=from:return _no("That answer held no drawing.","There was no JSON object in the answer.")
	var parser:=JSON.new()
	if parser.parse(text.substr(from,to-from+1))!=OK or not parser.data is Dictionary:
		return _no("That drawing came out garbled.","The JSON could not be read. %s in line %d."%[parser.get_error_message().trim_suffix("."),parser.get_error_line()+1],"json")
	var raw:Dictionary=parser.data
	var does:Variant=raw.get("does")
	var list:Variant=raw.get("shapes",[] if raw.has("does") else null)
	if not list is Array:return _no("That answer held no drawing.","The answer had neither a list \"shapes\" nor \"does\".")
	if list.size()>REPLY_SHAPES:return _no("That drawing had too many parts.","There were %d shapes. At most %d fit into one answer."%[list.size(),REPLY_SHAPES],"parts")
	var shapes:Array[Dictionary]=[]
	for one:Variant in list:
		var made:=_shape_of(one)
		if made.is_empty():return _no("That drawing came out garbled.","Shape %d could not be read: %s"%[shapes.size()+1,JSON.stringify(one).left(160)],"shape")
		shapes.append(made)
	var remove:=PackedInt32Array()
	if raw.get("remove") is Array:
		for one:Variant in raw.remove.slice(0,PAGE_SHAPES):
			var id:=int(number(one,-1.))
			if id in there and id not in remove:remove.append(id)
	var reply:={"shapes":shapes,"remove":remove,"about":about_of(raw)}
	if does is Dictionary:
		var made:=CRAFT.read(does)
		if made.has("error"):
			reply.trouble=made.error
			reply.wrong=CRAFT.trouble(made,does)
		else:reply.about.does=made.does
	elif does is bool and not does:reply.about.does={}
	if shapes.is_empty() and remove.is_empty() and not reply.about.has("does"):
		if reply.has("trouble"):return {"error":"What it should do came out garbled.","wrong":reply.wrong}
		return _no("That answer changed nothing.","The answer changed nothing: no shapes, nothing to remove and no \"does\".")
	return reply

static func _no(words:String,told:String,same:="")->Dictionary:
	return {"error":words,"wrong":{"told":told,"why":told,"same":words if same.is_empty() else same}}

## What the thing is: a name, its real size in centimetres and where a hand holds it.
static func about_of(raw:Dictionary)->Dictionary:
	var found:={}
	if raw.get("name") is String:
		var name_:=str(raw.name).replace("\n"," ").strip_edges().left(28)
		if not name_.is_empty():found.name=name_
	var size:=_pair(raw.get("cm"),Vector2.ZERO)
	if size.x>0. and size.y>0.:found.cm=size.clampf(1.,1000.)
	var grip:=_pair(raw.get("grip"),Vector2.INF)
	if grip.is_finite():found.grip=grip.clampf(0.,SIDE)
	return found

## Fewer points on the same line, for telling the AI about a stroke.
static func thin(points:PackedVector2Array,off:float)->PackedVector2Array:
	if points.size()<3:return points
	var keep:=PackedByteArray()
	keep.resize(points.size())
	keep[0]=1
	keep[-1]=1
	var spans:=[[0,points.size()-1]]
	while not spans.is_empty():
		var span:Array=spans.pop_back()
		var far:=off
		var at:=-1
		for i:int in range(span[0]+1,span[1]):
			var away:=points[i].distance_to(Geometry2D.get_closest_point_to_segment(points[i],points[span[0]],points[span[1]]))
			if away>far:
				far=away
				at=i
		if at>0:
			keep[at]=1
			spans.append([span[0],at])
			spans.append([at,span[1]])
	var found:=PackedVector2Array()
	for i:int in points.size():
		if keep[i]:found.append(points[i])
	return found

## The page in the AI's own words, the newest shapes first when there is no room for all.
static func tell(shapes:Array[Dictionary])->Dictionary:
	var rows:Array=[]
	var ids:=PackedInt32Array()
	var room:=TELL_BYTES
	for i:int in range(shapes.size()-1,-1,-1):
		var one:=shapes[i]
		var flat:=[]
		for p:Vector2 in thin(one.points,.7):
			flat.append(roundi(p.x))
			flat.append(roundi(p.y))
		var row:={"id":one.id,"k":"rubbed" if one.rub else "path","w":snappedf(one.width,.1),"p":flat}
		if not one.rub:
			row.ink="#"+one.ink.to_html(false) if one.ink.a>0. else "none"
			if one.fill.a>0.:row.fill="#"+one.fill.to_html(false)
			if one.closed:row.closed=true
		room-=JSON.stringify(row).length()
		if room<0:break
		rows.push_front(row)
		if not one.rub:ids.append(one.id)
	return {"rows":rows,"ids":ids,"left_out":shapes.size()-rows.size()}

# ---- painting ----

static var _discs:={}
static var _paints:={}

static func _disc(wide:int)->Image:
	if not _discs.has(wide):
		var made:=Image.create_empty(wide,wide,false,Image.FORMAT_RGBA8)
		for y:int in wide:
			for x:int in wide:
				if Vector2(x+.5-wide*.5,y+.5-wide*.5).length()<=wide*.5+(.05 if wide<4 else -.1):made.set_pixel(x,y,Color.WHITE)
		_discs[wide]=made
	return _discs[wide]

## A block of one colour, as wide as the brush it goes through.
static func _paint(colour:Color,wide:int)->Image:
	var key:=colour.to_rgba32()*64+wide
	if not _paints.has(key):
		if _paints.size()>200:_paints.clear()
		var made:=Image.create_empty(wide,wide,false,Image.FORMAT_RGBA8)
		made.fill(colour)
		_paints[key]=made
	return _paints[key]

## The pixels a line goes through, one after the other.
static func track(one:Dictionary)->PackedVector2Array:
	var points:PackedVector2Array=one.points
	var found:=PackedVector2Array()
	var n:=points.size()
	var last:=Vector2.INF
	for i:int in (n if one.closed or n==1 else n-1):
		var a:=points[i]*PX
		var b:=points[(i+1)%n]*PX
		var steps:=maxi(1,ceili(maxf(absf(b.x-a.x),absf(b.y-a.y))))
		for step:int in steps+1:
			var p:=a.lerp(b,float(step)/steps).floor()
			if p!=last:found.append(p)
			last=p
	return found

static func dab(picture:Image,one:Dictionary,pixels:PackedVector2Array,from:int,to:int)->void:
	if one.ink.a==0. and not one.rub:return
	var disc:=_disc(clampi(roundi(one.width*PX),1,48))
	var paint:=_paint(Color.TRANSPARENT if one.rub else one.ink,disc.get_width())
	var box:=Rect2i(Vector2i.ZERO,disc.get_size())
	var half:=disc.get_size()/2
	for i:int in range(from,mini(to,pixels.size())):picture.blit_rect_mask(paint,disc,box,Vector2i(pixels[i])-half)

## Everything inside the line, row by row. A line that crosses itself still fills whole.
static func flood(picture:Image,one:Dictionary)->void:
	if one.fill.a==0. or one.rub or one.points.size()<3:return
	var n:int=one.points.size()
	for y:int in PIXELS:
		var level:=y+.5
		var cuts:Array[Vector2]=[]
		for i:int in n:
			var a:Vector2=one.points[i]*PX
			var b:Vector2=one.points[(i+1)%n]*PX
			if (a.y<=level)!=(b.y<=level):cuts.append(Vector2(lerpf(a.x,b.x,(level-a.y)/(b.y-a.y)),1. if a.y<b.y else -1.))
		if cuts.is_empty():continue
		cuts.sort_custom(func(p:Vector2,q:Vector2)->bool:return p.x<q.x)
		var turns:=0
		for i:int in cuts.size()-1:
			turns+=int(cuts[i].y)
			if turns==0:continue
			var left:=clampi(ceili(cuts[i].x-.5),0,PIXELS)
			var right:=clampi(ceili(cuts[i+1].x-.5),0,PIXELS)
			if right>left:picture.fill_rect(Rect2i(left,y,right-left,1),one.fill)

static func paint(picture:Image,one:Dictionary)->void:
	flood(picture,one)
	var pixels:=track(one)
	dab(picture,one,pixels,0,pixels.size())

## The whole thing with nothing round it: this is what an item in the world would show.
static func picture_of(shapes:Array[Dictionary])->Image:
	var made:=blank()
	for one:Dictionary in shapes:paint(made,one)
	return made

static func blank()->Image:
	var made:=Image.create_empty(PIXELS,PIXELS,false,Image.FORMAT_RGBA8)
	made.fill(Color.TRANSPARENT)
	return made
