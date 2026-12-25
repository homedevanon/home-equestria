extends Control
## The till sits beside the actual tabletop. Products and register rows share
## the same stable reference, even if another customer takes an item.
const STYLE:=preload("res://world/ui/menu_style.gd")
const CARD:=preload("res://world/ui/menu_card.gd")
const KEY:=preload("res://world/ui/action_key.gd")
const ICON:=preload("res://world/ui/menu_icon.gd")
const COIN:=preload("res://world/ui/currency.gd")
const PAGE:=8
const WIDTH:=364.
const HEIGHT:=822.
const CLOSE:=Rect2(297,25,41,41)
const PREV:=Rect2(40,646,47,42)
const NEXT:=Rect2(279,646,47,42)
const BUY:=Rect2(34,704,296,55)
var nameplate:=""
var clerk:=""
var rows:Array[Dictionary]=[]
var focus:=-1
var hover:=-1
var balance:=0
var page:=0
var message:=""
var success:=false
var _boxes:={}
var _factor:=1.
var _origin:=Vector2.ZERO
var _background: Control
var _notice: Control

func setup() -> void:
	mouse_filter=MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for panel in 2:
		var card:=CARD.new()
		card.show_behind_parent=true
		card.inset=10
		add_child(card)
		if panel==0:_background=card
		else:_notice=card
	_notice.hide()
	resized.connect(fit)
	fit()

func fit() -> void:
	if _background==null:return
	_factor=minf(size.y/(HEIGHT+30.),size.x/1110.)
	_origin=Vector2(size.x-(WIDTH+12.)*_factor,(size.y-HEIGHT*_factor)*.5).round()
	_background.position=_origin
	_background.size=Vector2(WIDTH,HEIGHT)*_factor
	_notice.position=Vector2(_origin.x*.5-214*_factor,size.y-99*_factor)
	_notice.size=Vector2(428,91)*_factor
	queue_redraw()

func normal(pixel: Vector2) -> Vector2:
	return (pixel-_origin)/_factor

func row_box(i: int) -> Rect2:
	return Rect2(29,166+59*(i%PAGE),306,52)

func command(pixel: Vector2) -> int:
	var m:=normal(pixel)
	if CLOSE.has_point(m):return -2
	if PREV.has_point(m) and page>0:return -3
	if NEXT.has_point(m) and (page+1)*PAGE<rows.size():return -4
	if BUY.has_point(m):return -5
	for i in range(page*PAGE,mini(rows.size(),(page+1)*PAGE)):
		if row_box(i).has_point(m):return i
	return -6 if m.x>0 else -1

func box(r:Rect2,bg:Color,edge:Color,radius:=12) -> void:
	var key:=[bg,edge,radius]
	if not _boxes.has(key):_boxes[key]=STYLE.box(bg,edge,1,radius,0,0)
	draw_style_box(_boxes[key],r)

func icon(kind:String,at:Vector2,span:int,ink:Color) -> void:
	ICON.paint(get_canvas_item(),Rect2(at,Vector2.ONE*span),kind,ink)

## Long titles must be distinguishable before pressing Buy. Try a balanced
## pair while leaving the price column and controller hit targets untouched.
func row_title(title:String,at:Vector2,ink:Color)->void:
	var font:Font=STYLE.BOLD
	const WIDTH_TITLE:=184.
	if font.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x>WIDTH_TITLE:
		var words:=title.split(" ",false)
		var width:=INF
		var first:=""
		var second:=""
		for i in range(1,words.size()):
			var a:=" ".join(words.slice(0,i))
			var b:=" ".join(words.slice(i))
			var extent:=maxf(font.get_string_size(a,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x,
				font.get_string_size(b,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x)
			if extent<width:
				width=extent
				first=a
				second=b
		if width<=WIDTH_TITLE:
			var size:=mini(17,floori(14.*WIDTH_TITLE/maxf(width,1.)))
			line(first,at+Vector2(29,22),size,ink,WIDTH_TITLE)
			line(second,at+Vector2(29,41),size,ink,WIDTH_TITLE)
			return
	line(title,at+Vector2(29,33),20,ink,WIDTH_TITLE)

func line(text:String,at:Vector2,sz:int,ink:Color,w:float,align:=HORIZONTAL_ALIGNMENT_LEFT,face:Font=STYLE.BOLD) -> void:
	while sz>14 and face.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,sz).x>w:sz-=1
	while text.length()>1 and face.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,sz).x>w:
		text=text.left(-2)+"…"
	draw_string(face,at,text,align,w,sz,ink)

func _draw() -> void:
	if _background==null:return
	_notice.visible=not message.is_empty()
	if _notice.visible:
		draw_set_transform(_notice.position,0,Vector2.ONE*_factor)
		icon("check" if success else "info",Vector2(31,31),28,STYLE.MINT if success else STYLE.BUTTER)
		line(message,Vector2(71,53),21,STYLE.CREAM,327)
	draw_set_transform(_origin,0,Vector2.ONE*_factor)
	icon("sparkle",Vector2(33,32),26,STYLE.PINK)
	line(nameplate,Vector2(66,57),33,STYLE.PINK,224,HORIZONTAL_ALIGNMENT_LEFT,STYLE.HEADING)
	box(CLOSE,STYLE.VIOLET if hover==-2 else STYLE.DUSK,STYLE.FAINT,20)
	icon("close",CLOSE.position+Vector2(10,10),21,STYLE.CREAM)
	icon("clock" if clerk.is_empty() else "pony",Vector2(36,83),20,STYLE.LILAC)
	line("Self service" if clerk.is_empty() else clerk+" is serving",Vector2(66,100),19,STYLE.CREAM,260)
	line("In your purse",Vector2(35,142),18,STYLE.MUTED,133)
	line(COIN.amount(balance),Vector2(185,143),23,STYLE.BUTTER,141,HORIZONTAL_ALIGNMENT_RIGHT,COIN.font(STYLE.BOLD))
	for i in range(page*PAGE,mini(rows.size(),(page+1)*PAGE)):
		var r:=row_box(i)
		var row:=rows[i]
		var hot:=i==focus
		var off:bool=row.sold or row.owned
		box(r,Color(STYLE.VIOLET,.46) if hot else Color(STYLE.INK,.44),STYLE.PINK if hot else Color(STYLE.LILAC,.24))
		if hot:icon("sparkle",r.position+Vector2(10,17),18,STYLE.BUTTER)
		var price:String="Owned" if row.owned else "Sold" if row.sold else COIN.amount(row.price)
		row_title(row.title,r.position,STYLE.FAINT if off else STYLE.CREAM)
		line(price,r.position+Vector2(214,33),19,STYLE.FAINT if off else STYLE.BUTTER if balance>=int(row.price) else STYLE.CORAL,78,HORIZONTAL_ALIGNMENT_RIGHT,COIN.font(STYLE.BOLD) if not off else STYLE.BOLD)
	if rows.size()>PAGE:
		for button in [PREV,NEXT]:
			var left:bool=button==PREV
			var enabled:bool=page>0 if left else (page+1)*PAGE<rows.size()
			if enabled:
				box(button,STYLE.DUSK,STYLE.FAINT,20)
				icon("back" if left else "forward",button.position+Vector2(13,10),21,STYLE.PINK)
		line("%d  /  %d"%[page+1,ceili(float(rows.size())/PAGE)],Vector2(99,673),19,STYLE.MUTED,165,HORIZONTAL_ALIGNMENT_CENTER)
	else:
		line("Click an item or its name",Vector2(26,674),18,STYLE.MUTED,312,HORIZONTAL_ALIGNMENT_CENTER,STYLE.REGULAR)
	var ready:bool=focus>=0 and focus<rows.size() and not rows[focus].owned and not rows[focus].sold
	var text:="Choose an item"
	if ready:
		text="Buy for wardrobe" if rows[focus].wardrobe else "Buy for briefcase"
		if balance<int(rows[focus].price):
			text="Need %d more bits"%(int(rows[focus].price)-balance)
			ready=false
	elif focus>=0 and focus<rows.size():text="In your wardrobe" if rows[focus].owned else "Sold out"
	box(BUY,STYLE.PINK if ready else Color(STYLE.DUSK,.88),STYLE.PINK if ready else Color(STYLE.LILAC,.44),24)
	line(text,BUY.position+Vector2(10,36),21,STYLE.INK if ready else STYLE.MUTED,276,HORIZONTAL_ALIGNMENT_CENTER)
	KEY.draw(self,"Esc",Vector2(37,770),24)
	line("Leave",Vector2(82,789),17,STYLE.MUTED,64)
	KEY.draw(self,"Enter",Vector2(187,770),24)
	line("Buy",Vector2(244,789),17,STYLE.MUTED,78)
