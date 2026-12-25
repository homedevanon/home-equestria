extends Control
## "Show why": what was wrong with the AI's last answer, in plain words, and the answer as it came.
## It only shows. The drawing and what it does stay as they are.
const ART:=preload("res://world/figments/art.gd")
const WORD:=preload("res://world/figments/word_button.gd")
const SHEET:=Color("fbf4d6")
const SHOWN:=6000
var pose:=0:
	set(value):
		pose=value
		if shut_it!=null:shut_it.pose=pose
var why:Label
var answer:TextEdit
var shut_it:WORD

func _init()->void:
	position=Vector2(84,62)
	size=Vector2(300,190)
	mouse_filter=Control.MOUSE_FILTER_STOP
	visible=false
	var title:=ART.label(Rect2(8,5,280,11))
	title.text="What was wrong with the answer"
	add_child(title)
	why=ART.label(Rect2(8,19,284,46),true)
	add_child(why)
	answer=ART.writing(TextEdit.new(),Rect2(10,71,280,92),"")
	answer.editable=false
	answer.focus_mode=Control.FOCUS_NONE
	answer.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
	answer.add_theme_color_override("font_readonly_color",ART.INK)
	add_child(answer)
	shut_it=WORD.new("Close",Rect2(236,169,56,15))
	shut_it.pressed.connect(hide)
	add_child(shut_it)

func open(wrong:Dictionary)->void:
	why.text=str(wrong.get("why",""))
	var came:=str(wrong.get("answer","")).strip_edges()
	answer.text=came.left(SHOWN) if not came.is_empty() else "No answer came."
	answer.scroll_vertical=0
	show()

func _draw()->void:
	draw_rect(Rect2(Vector2(3,3),size),Color("d9c98a"))
	draw_rect(Rect2(Vector2.ZERO,size),SHEET)
	draw_rect(Rect2(Vector2(.5,.5),size-Vector2.ONE),ART.INK,false,1.)
	draw_rect(Rect2(7,68,286,98),Color.WHITE)
	draw_rect(Rect2(7.5,68.5,285,97),ART.INK,false,1.)
