extends Node2D
## Original foil stamps and landscape illustrations for books without an
## image. User-supplied covers retain their original aspect ratio and colour.
const HEAD := preload("res://world/books/fonts/Literata.ttf")
const DETAIL := preload("res://world/books/fonts/Literata-Italic.ttf")
const TYPE := preload("res://world/books/fonts/AtkinsonHyperlegible-Bold.ttf")
const NAMES := preload("res://world/names/names.gd")
const GOLD := Color("f6ce7b")
const MILK := Color("fff3d4")
const TEAL := Color("27505d")
const ROSE := Color("d26457")
const BLUE := Color("84c5c7")
const PRINTS := 6
var meta: Dictionary
var color: Color
var picture: Texture2D
var plate_only := false
var spine_only := false
var ink: Color
var binding: Color

func _draw() -> void:
	var id := int(meta.get("id",0))
	# Drawn by hand, so not translated: the display names go in here (world/names/names.gd).
	var title := _clean(NAMES.rename_text(str(meta.get("title","A Missing Volume"))))
	var author := _clean(NAMES.rename_text(str(meta.get("author",""))))
	binding = color.lerp(Color("39243d"), .25 + .34 * color.get_luminance())
	ink = binding.darkened(.44)
	if plate_only:
		_illustration(posmod(id-1900000001,PRINTS))
		return
	if spine_only:
		_spine(title)
		return
	draw_rect(Rect2(0,0,1024,1024), binding)
	for x in range(3,880,8):
		draw_line(Vector2(x,0),Vector2(x,1024),Color(1,1,.9,.025),2)
	# Shadowed hinge and double-rule front board.
	draw_rect(Rect2(10,0,28,1024), Color(ink,.64))
	draw_rect(Rect2(39,0,4,1024), Color(MILK,.23))
	draw_rect(Rect2(71,54,758,916),GOLD,false,5,true)
	draw_rect(Rect2(86,68,728,888),Color(GOLD,.7),false,2,true)
	for x: int in [86,814]:
		for y: int in [68,956]:
			draw_circle(Vector2(x,y),34,binding)
			_star(Vector2(x,y),27,GOLD)
			draw_circle(Vector2(x,y),5,ink)
	_rule(103,147)
	var font_size := 79 if title.length() < 26 else 69
	_text(title,HEAD,Vector2(451,260),654,248,font_size,3,MILK)
	_rule(420,274)
	if picture != null:
		_picture()
	else:
		_illustration(posmod(id-1900000001,PRINTS))
	_rule(829,275)
	_text(author,DETAIL,Vector2(450,889),659,95,40,2,MILK)
	_spine(title)

func _spine(title: String) -> void:
	# Top-to-bottom spine type with a coloured headband and raised gold rules.
	draw_rect(Rect2(878,0,146,1024),binding.darkened(.16))
	draw_rect(Rect2(892,0,12,1024),Color(ink,.56))
	draw_rect(Rect2(982,0,8,1024),Color(MILK,.105))
	for y: int in [43,75,930,969]:
		draw_rect(Rect2(884,y,125,10),GOLD)
		draw_rect(Rect2(884,y+10,125,4),Color(ink,.8))
	_star(Vector2(946,133),31,GOLD)
	draw_set_transform(Vector2(946,543),PI*.5)
	_text(title,TYPE,Vector2.ZERO,724,86,56,2,MILK)
	draw_set_transform(Vector2.ZERO)

func _clean(s: String) -> String:
	return " ".join(s.replace("\n"," ").replace("\t"," ").split(" ",false)).left(220)

## Fit without stretching the font. Very long names use a typographic
## ellipsis only when they will not fit at the minimum readable size.
func _text(text: String,font: Font,center: Vector2,width: float,height: float,em: int,lines: int,tint: Color) -> void:
	if text.is_empty(): return
	var words := text.split(" ",false)
	var parts := PackedStringArray()
	var size := em
	while size >= 19:
		parts.clear()
		var row := ""
		var fits := true
		for word: String in words:
			var test := (row + " " + word).strip_edges()
			if font.get_string_size(test,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x > width:
				if row.is_empty(): fits = false; break
				parts.append(row)
				row = word
			else: row = test
		parts.append(row)
		if fits and parts.size() <= lines and (parts.size() - .05) * size * 1.18 <= height:
			var valid := true
			for line: String in parts:
				if font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x > width: valid = false
			if valid: break
		size -= 2
	if size < 19:
		size = 20
		parts.clear()
		var rest := text
		for i in lines:
			var n := mini(rest.length(),90)
			while n > 1 and font.get_string_size(rest.left(n)+"…",HORIZONTAL_ALIGNMENT_LEFT,-1,size).x>width: n-=1
			parts.append(rest.left(n) + ("…" if i+1 == lines and n < rest.length() else ""))
			rest = rest.substr(n)
			if rest.is_empty(): break
	var at := center + Vector2(-width*.5, size*(.35-.59*(parts.size()-1)))
	for line: String in parts:
		draw_string(font,at+Vector2(1,3),line,HORIZONTAL_ALIGNMENT_CENTER,width,size,Color(ink,.73))
		draw_string(font,at,line,HORIZONTAL_ALIGNMENT_CENTER,width,size,tint)
		at.y += size*1.18

func _star(c: Vector2, r: float, paint: Color) -> void:
	var points := PackedVector2Array()
	for i in 8:
		var d := Vector2.from_angle(i*PI*.25)
		points.append(c + d * r * (1.0 if i%2==0 else .29))
	draw_colored_polygon(points,paint)

func _rule(y: float, width: float) -> void:
	for s in [-1.,1.]:
		draw_line(Vector2(450+29*s,y),Vector2(450+width*s,y),GOLD,3,true)
		draw_circle(Vector2(451+width*s,y),5,GOLD)
	_star(Vector2(450,y),15,GOLD)

func _picture() -> void:
	var size := picture.get_size()
	size *= minf(622./size.x,366./size.y)
	var rect := Rect2(Vector2(450,624)-size*.5,size)
	draw_rect(rect.grow(14),ink)
	draw_rect(rect.grow(9),GOLD)
	draw_texture_rect(picture,rect,false)
	for x: float in [rect.position.x,rect.end.x]:
		for y: float in [rect.position.y,rect.end.y]:
			_star(Vector2(x,y),17,GOLD)

func _poly(points: Array,paint: Color) -> void:
	var path := PackedVector2Array()
	for p: Array in points: path.append(Vector2(p[0],p[1]))
	draw_colored_polygon(path,paint)

func _cloud(p: Vector2, s: float, c: Color) -> void:
	for k: Vector3 in [Vector3(-48,4,23),Vector3(-17,-6,36),Vector3(20,-3,31),Vector3(51,7,17)]:
		draw_circle(p+Vector2(k.x,k.y)*s,k.z*s,c)
	draw_rect(Rect2(p+Vector2(-49,3)*s,Vector2(99,20)*s),c)

func _illustration(theme: int) -> void:
	# The oval is an independent bookplate, not a scaled screenshot.
	draw_set_transform(Vector2(450,624),0,Vector2(1.54,1))
	draw_circle(Vector2.ZERO,182,ink)
	draw_circle(Vector2.ZERO,176,GOLD)
	draw_circle(Vector2.ZERO,169,TEAL if theme in [2,5] else BLUE)
	draw_set_transform(Vector2.ZERO)
	draw_circle(Vector2(542,555),59,GOLD)
	for pt in [Vector2(310,579),Vector2(561,669),Vector2(486,503),Vector2(630,593),Vector2(379,674)]:
		_star(pt,14,MILK)
	if theme in [0,4]: _cloud(Vector2(345,565),.96,MILK)
	_poly([[228,705],[328,593],[386,639],[463,553],[589,677],[647,627],[705,661],[677,706]],TEAL.lightened(.18))
	_poly([[423,596],[463,553],[505,597],[470,582],[457,596],[450,581]],MILK)
	_poly([[195,661],[318,643],[511,709],[648,653],[706,663],[662,722],[556,772],[450,789],[332,769],[231,714]],Color("b4c76d"))
	_poly([[241,710],[356,676],[533,703],[675,690],[652,727],[538,773],[450,784],[342,769]],Color("517957"))
	if theme == 0:
		_poly([[357,709],[359,608],[439,538],[531,605],[536,709]],MILK)
		_poly([[319,626],[438,511],[573,625],[529,615],[439,553],[356,623]],ROSE)
		draw_rect(Rect2(422,645,47,64),TEAL)
		draw_circle(Vector2(445,646),24,TEAL)
		for x in [378,486]: draw_rect(Rect2(x,635,25,33),GOLD)
		draw_circle(Vector2(442,594),18,ROSE)
		_star(Vector2(442,594),13,GOLD)
	elif theme == 1:
		for v: Vector3 in [Vector3(401,551,44),Vector3(499,551,44),Vector3(347,604,40),Vector3(553,604,40)]:
			draw_circle(Vector2(v.x,v.y),v.z,Color("9d6e4f"))
		draw_circle(Vector2(450,681),71,Color("845c48"))
		draw_circle(Vector2(451,657),49,Color("dda678"))
		_star(Vector2(451,660),34,MILK)
	elif theme == 2:
		draw_arc(Vector2(450,568),44,PI,TAU,24,GOLD,11,true)
		_poly([[376,584],[524,584],[505,708],[395,708]],Color("ffb74c"))
		_poly([[355,591],[391,551],[509,551],[546,591]],ink)
		_poly([[370,711],[528,711],[512,737],[388,737]],ink)
		draw_rect(Rect2(395,604,109,90),GOLD)
		_star(Vector2(450,648),46,MILK)
	elif theme == 3:
		draw_line(Vector2(436,620),Vector2(460,526),ink,18,true)
		_poly([[454,554],[508,510],[557,522],[515,559]],Color("55834a"))
		for x in [408,478]:
			draw_circle(Vector2(x,655),76,ROSE)
			draw_circle(Vector2(x,622),65,Color("ae3441"))
		draw_circle(Vector2(388,606),19,Color("ffaea2"))
	elif theme == 4:
		_cloud(Vector2(448,576),1.75,MILK)
		_poly([[437,580],[509,580],[456,649],[496,649],[396,750],[431,670],[393,670]],GOLD)
	else:
		_poly([[353,676],[330,565],[413,613],[453,515],[497,611],[573,557],[548,676]],GOLD)
		draw_rect(Rect2(352,690,197,20),GOLD)
		_star(Vector2(451,630),42,ROSE)
		for x in [383,521]: draw_circle(Vector2(x,643),12,TEAL)
	for s in [-1.,1.]:
		var base := Vector2(450+297*s,625)
		_star(base,29,GOLD)
		for z in [-1.,1.]:
			for j in 3:
				draw_circle(base+Vector2(-s*(j*j*10),z*(49+j*28)),7-j,GOLD)
