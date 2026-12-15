extends Node2D
## Typeset once when unrolled or resized. Draw only the visible lines, even
## for long stories. Personal text never goes through a BBCode interpreter.
const FACE := preload("res://world/books/fonts/Fondamento.res")
const BARD := preload("res://world/books/shakespearean.gd")
const CUNEIFORM := preload("res://world/books/cuneiform.gd")
const NAMES := preload("res://world/names/names.gd")
var face: Font = FACE
const AREA := Vector2i(1152,1806)
const LEFT := 91.
const SPAN := AREA.x - 2.*LEFT
const TOP := 178.
var lines: Array = []
var anchors := PackedFloat32Array()
var end := 0.
var em := 52
var offset := 0.
var limit := 0.

func _line(text: String, size_px: int, centre: bool, margin: float=0.) -> void:
	if text.is_empty():
		end += em*.6
		return
	var para := TextParagraph.new()
	para.width = SPAN - margin
	para.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
	para.add_string(text,face,size_px)
	for i in para.get_line_count():
		var span := para.get_line_range(i)
		var part := text.substr(span.x,span.y-span.x).strip_edges()
		lines.append([end+face.get_ascent(size_px),part,size_px,centre,0. if i==0 else margin])
		end += ceilf(face.get_height(size_px)*1.05)

func _rule() -> void:
	lines.append([end+18.,"",0,true,0.])
	end += 58.

func typeset(meta: Dictionary, paragraphs: Array, size_px: int, ancient := false, bard := false) -> void:
	face = FACE
	em = clampi(size_px,40,108)
	lines.clear()
	anchors.clear()
	end = TOP
	anchors.append(0.)
	# Shaped by hand, so not translated: the display names go in here (world/names/names.gd).
	var title := NAMES.rename_text(str(meta.title))
	var byline := "by "+NAMES.rename_text(str(meta.author))
	if ancient:
		face = load("res://world/books/fonts/NotoSansOldPersian.res") as Font
		title = CUNEIFORM.render(title)
		byline = CUNEIFORM.render(byline)
	_line(title,roundi(em*(1.16 if ancient else 1.4)),true)
	_line(byline,roundi(em*.82),true)
	end += 18.
	_rule()
	for p: String in paragraphs:
		anchors.append(end-TOP)
		var text := NAMES.rename_text(p.replace("\t","    "))
		if ancient: text = CUNEIFORM.render(text)
		elif bard: text = BARD.render(text)
		_line(text,em,false,em*.62 if p.begins_with(">") else 0.)
		end += em*.08
	_rule()
	limit = maxf(0.,end+TOP-AREA.y)
	anchors.append(end)
	queue_redraw()

func mark(at: float) -> Dictionary:
	var index := clampi(anchors.bsearch(at,false)-1,0,anchors.size()-2)
	var fraction := inverse_lerp(anchors[index],anchors[index+1],at)
	return {"chapter":index,"at":clampf(fraction,0.,1.)}

func resume(saved: Dictionary) -> float:
	if not saved.has("chapter") or not saved.has("at"):
		return clampf(float(saved.get("page",0)),0.,limit)
	var line := clampi(int(saved.get("chapter",0)),0,anchors.size()-2)
	return clampf(lerpf(anchors[line],anchors[line+1],float(saved.get("at",0.))),0.,limit)

func _draw() -> void:
	var lo := 0
	var hi := lines.size()
	while lo<hi:
		var mid := (lo+hi)>>1
		if float(lines[mid][0]) < offset-em: lo = mid+1
		else: hi = mid
	for i in range(lo,lines.size()):
		var row: Array = lines[i]
		var y := float(row[0])-offset
		if y>AREA.y + em*2: break
		if int(row[2])==0:
			_ornament(y)
			continue
		var x := float(row[4])
		# Alpha contains the pressed outline, red carries the green fill.
		# Render both masks into the same texture so they stay registered.
		var origin := Vector2(LEFT+x,y)
		var alignment := HORIZONTAL_ALIGNMENT_CENTER if row[3] else HORIZONTAL_ALIGNMENT_LEFT
		var stroke := clampi(roundi(float(row[2])*.032),1,3)
		draw_string_outline(face,origin,row[1],alignment,SPAN-x,row[2],stroke,Color.BLACK)
		draw_string(face,origin,row[1],alignment,SPAN-x,row[2],Color.WHITE)

func _ornament(y: float) -> void:
	var centre := Vector2(AREA.x*.5,y)
	var ink := Color(1,1,1,.86)
	for s in [-1,1]:
		draw_line(centre+Vector2(s*43,0),centre+Vector2(s*293,0),ink,3.,true)
		draw_circle(centre+Vector2(s*301,0),6.,ink)
		draw_circle(centre+Vector2(s*59,0),6.,ink)
	var points := PackedVector2Array()
	for i in 8:
		var dir := Vector2.from_angle(i*PI*.25)
		points.append(centre + dir*Vector2(28,17)*(1. if i%2==0 else .34))
	draw_colored_polygon(points,ink)
