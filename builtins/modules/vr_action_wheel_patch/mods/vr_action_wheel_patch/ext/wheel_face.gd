extends "res://mods/vr_action_wheel/wheel_face.gd"
## The parent owns slot observation, action labels and stick math. Draw the
## same sectors, counter-clockwise to the left of the twelve o'clock mark.
const STYLE := preload("res://world/ui/menu_style.gd")
const SYMBOL := preload("res://world/ui/menu_icon.gd")
const MARKS := {
	"Briefcase":"archive","Quick slots":"pockets","Wardrobe":"hanger",
	"Ponies":"pony","Map":"map","Saved games":"save","Mod actions":"potion",
	"Back":"back","More":"forward","Inspect":"search","Pick up":"access",
	"Bridal carry":"support","Put down":"ground"
}
const HUES := [STYLE.PINK,STYLE.SKY,STYLE.PEACH,STYLE.PERIWINKLE,STYLE.MINT,STYLE.BUTTER,STYLE.PINK,STYLE.SKY]
const TOP := -PI*.5
const EDGE := 300.
const HUB := 116.

func _word(label: String, centre: Vector2, face: Font, size_px: int, ink: Color, width: float) -> void:
	var line := TextLine.new()
	line.add_string(label,face,size_px)
	line.width=width
	line.alignment=HORIZONTAL_ALIGNMENT_CENTER
	line.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	var pos := (centre-Vector2(width,line.get_size().y)*.5).round()
	if ink!=STYLE.INK: line.draw(get_canvas_item(),pos+Vector2(0,1.7),Color("170d2dba"))
	line.draw(get_canvas_item(),pos,ink)

func _label(text: String, centre: Vector2, width: float, points: int, ink: Color) -> void:
	var p := TextParagraph.new()
	p.alignment=HORIZONTAL_ALIGNMENT_CENTER
	p.width=width
	p.max_lines_visible=2
	p.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	p.add_string(text,STYLE.BOLD,points)
	p.draw(get_canvas_item(),(centre-Vector2(width,p.get_size().y)*.5).round(),ink)

func _stroke(points: Array, at: Vector2, k: float, ink: Color, w := 2.) -> void:
	var verts := PackedVector2Array()
	for p: Vector2 in points: verts.append(at+p*k)
	draw_polyline(verts,ink,k*w,true)

func _emblem(kind: String, at: Vector2, size_px: float, ink: Color) -> void:
	var k := size_px/24.
	match kind:
		"hanger":
			draw_arc(at+Vector2(0,-6)*k,k*3.2,PI,PI*2.5,14,ink,k*2.,true)
			_stroke([Vector2(0,-2.8),Vector2(0,-1.7),Vector2(-10,5),Vector2(-10,7),
				Vector2(10,7),Vector2(10,5),Vector2(0,-1.7)],at,k,ink)
		"pockets":
			_stroke([Vector2(-10,-7),Vector2(10,-7),Vector2(10,4),Vector2(0,10),
				Vector2(-10,4),Vector2(-10,-7)],at,k,ink)
			draw_line(at+Vector2(-10,-2)*k,at+Vector2(10,-2)*k,ink,1.8*k,true)
			for x in [-5,0,5]: draw_circle(at+Vector2(x,2)*k,1.1*k,ink,true,-1.,true)
		"support":
			draw_arc(at+Vector2(0,0)*k,k*9,0.,PI,24,ink,2.2*k,true)
			draw_arc(at+Vector2(0,-2)*k,k*5.5,.25,PI-.25,16,ink,2.*k,true)
			SYMBOL.paint(get_canvas_item(),Rect2(at-Vector2(5,11)*k,Vector2(10,10)*k),"sparkle",ink)
		"ground":
			_stroke([Vector2(-6,-1),Vector2(0,5),Vector2(6,-1)],at,k,ink)
			draw_line(at-Vector2(0,10)*k,at+Vector2(0,5)*k,ink,2.*k,true)
			draw_line(at+Vector2(-9,9)*k,at+Vector2(9,9)*k,ink,2.*k,true)
		_:
			SYMBOL.paint(get_canvas_item(),Rect2(at-Vector2.ONE*size_px*.5,Vector2.ONE*size_px),kind,ink,1.8)

func _sector(angle: float, half: float, outer: float, inner: float) -> PackedVector2Array:
	# Ease into the ends so the separator is a consistent width at both rims.
	var pts := PackedVector2Array()
	for j in 41:
		var a := angle+lerpf(-half+8./outer,half-8./outer,j/40.)
		pts.append(CENTRE+Vector2.from_angle(a)*outer)
	for t in [Vector2(outer-4.,3.),Vector2(outer-9.,2.),Vector2(inner+6.,2.),Vector2(inner+2.,4.)]:
		pts.append(CENTRE+Vector2.from_angle(angle+half-t.y/t.x)*t.x)
	for j in 41:
		var a := angle+lerpf(half-8./inner,-half+8./inner,j/40.)
		pts.append(CENTRE+Vector2.from_angle(a)*inner)
	for t in [Vector2(inner+2.,4.),Vector2(inner+6.,2.),Vector2(outer-9.,2.),Vector2(outer-4.,3.)]:
		pts.append(CENTRE+Vector2.from_angle(angle-half+t.y/t.x)*t.x)
	return pts

func _petal(index: int, angle: float, step: float) -> void:
	var lit := index==selected
	var hue: Color = HUES[index%HUES.size()]
	var ink := STYLE.INK if lit else STYLE.CREAM
	var rim := EDGE if not lit else EDGE+7.
	var inner := HUB+2. if not lit else HUB
	var edge := _sector(angle,step*.5,rim,inner)
	var bg := STYLE.DUSK.lerp(Color("211336"),(.5+.5*sin(angle))*.84)
	if lit: bg=STYLE.ROSE.lerp(STYLE.PINK,.58)
	draw_colored_polygon(edge,bg)
	var glass := Color(hue,.084 if not lit else .27)
	draw_colored_polygon(_sector(angle,step*.5,rim-4.,inner+6.),glass)
	edge.append(edge[0])
	draw_polyline(edge,STYLE.CREAM if lit else Color(hue,.47),2.5 if lit else 1.5,true)
	var ray := Vector2.from_angle(angle)
	var mid := CENTRE+ray*(211. if not lit else 214.)
	var label := str(labels[index])
	var max_width := minf(152.,2.*199.*sin(step*.5)-10.)
	if index<items.size():
		var row: Dictionary = items[index]
		var icon := row.icon as Texture2D
		var centre := mid-Vector2(0,16)
		if icon!=null:
			var s := icon.get_size()
			var span := s*minf(70./s.x,70./s.y)
			draw_circle(centre,33.,Color(STYLE.INK,.23),true,-1.,true)
			draw_texture_rect(icon,Rect2(centre-span*.5,span),false)
		else:
			_emblem("plus",centre,32.,ink if lit else STYLE.MUTED)
		var badge := mid-Vector2(38,38)
		draw_circle(badge,13.,STYLE.INK if lit else hue,true,-1.,true)
		_word(str(index+1),badge,STYLE.BOLD,18,STYLE.CREAM if lit else STYLE.INK,22.)
		if row.count>1:
			_word("×%d"%int(row.count),mid+Vector2(44,0),STYLE.BOLD,18,ink,50.)
		_label(label,mid+Vector2(0,36),max_width,19,ink)
	else:
		var emblem := str(MARKS.get(label,"sparkle"))
		_emblem(emblem,mid-Vector2(0,19),39.,STYLE.INK if lit else hue)
		_label(label,mid+Vector2(0,24),max_width,21 if labels.size()>7 else 22,ink)
	if lit:
		var tangent := Vector2(-ray.y,ray.x)
		var p := CENTRE+ray*(inner+10.)
		draw_colored_polygon(PackedVector2Array([p+ray*6.,p+tangent*4.,p-ray*6.,p-tangent*4.]),STYLE.INK)
	else:
		for j in 3:
			var pos: Vector2 = CENTRE+Vector2.from_angle(angle+(j-1)*.091)*[281.,271.,286.][j]
			_emblem("sparkle",pos,12.-2.*j,Color(hue,.46))

func _medallion() -> void:
	draw_circle(CENTRE,113.,STYLE.INK,true,-1.,true)
	draw_circle(CENTRE,108.,STYLE.DUSK,true,-1.,true)
	draw_arc(CENTRE,111.,0,TAU,140,STYLE.PERIWINKLE,2.,true)
	draw_arc(CENTRE,105.,0,TAU,140,Color(STYLE.PINK,.33),1.3,true)
	_emblem("sparkle",CENTRE-Vector2(0,84),20.,STYLE.BUTTER)
	for s in [-1,1]:
		_emblem("sparkle",CENTRE+Vector2(s*39.,-76.),10.,STYLE.PINK)
	var page := heading if heading!="Actions" else "Equestria"
	if page=="No mod actions": page="Mod actions"
	_word(page,CENTRE-Vector2(0,50),STYLE.HEADING,34 if page.length()<10 else 29,STYLE.PINK,183.)
	_word(clock_text,CENTRE-Vector2(0,13),STYLE.BOLD,20,STYLE.CREAM,198.)
	_word(weekday,CENTRE+Vector2(0,12),STYLE.REGULAR,18,STYLE.PERIWINKLE,188.)
	draw_line(CENTRE+Vector2(-54,33),CENTRE+Vector2(54,33),Color(STYLE.LILAC,.5),1.5,true)
	if heading=="No mod actions" and selected<0:
		_label("None available",CENTRE+Vector2(0,58),151.,17,STYLE.MUTED)
	else:
		var tip := "Tilt to choose" if selected<0 and hint=="Tilt, then centre" else hint
		if selected>=0 and hint=="Tilt, then centre": tip="Release to use"
		_label(tip,CENTRE+Vector2(0,58),149.,17,STYLE.BUTTER if selected>=0 else STYLE.CREAM)

func _draw() -> void:
	if labels.is_empty(): return
	for ring in 5:
		draw_circle(CENTRE,319.-ring*3.,Color(STYLE.VIOLET,.047+ring*.017),true,-1.,true)
	draw_circle(CENTRE,305.,Color("150c25fc"),true,-1.,true)
	var step := TAU/labels.size()
	for i in labels.size(): _petal(i,TOP+step*i,step)
	_medallion()
