extends Control
## Four straw dummies to try a figment on. The figment, its program and its story effects are the real
## ones. Who it meets here is pretend, and nothing leaves this room: the town, its people and the save
## never hear of it.
const ART:=preload("res://world/figments/art.gd")
const WORD:=preload("res://world/figments/word_button.gd")
const BUTTON:=preload("res://world/figments/pixel_button.gd")
const DRAWING:=preload("res://world/figments/drawing.gd")
const EFFECTS:=preload("res://world/figments/effects.gd")
const SPELL:=preload("res://world/figments/spell.gd")
const GESTURE:=preload("res://world/figments/gesture.gd")
const DUMMIES:=[["pony","Pretend pony"],["griffon","Pretend griffon"],["dragon","Pretend dragon"],["you","You"]]
const BIG:=64
const FLOOR:=Vector2(232,170)
var menu:Control
var pose:=0:
	set(value):
		pose=value
		for one:Node in get_children():
			if "pose" in one:one.pose=pose
		queue_redraw()
var hours:=10.
var effects:=EFFECTS.new(func()->float:return hours)
var spell:SPELL
var holder:=3
var gone_off:=false
var spots:Array[Vector2]=[]
var fly:Array[float]=[0.,0.,0.,0.]
var hand:=Vector2(232,120)
var hold:WORD
var told:Label
var _figment:={}
var _looks:Array[ImageTexture]=[]
var _grip:=Vector2.ZERO
var _wave:=GESTURE.new(9.)
var _back_in:=-1.
var _drag:=-1
var _on_it:=-1
var _shake:=0.
var _time:=0.
var _rows:Array[Control]=[]

func _init(menu_:Control)->void:
	menu=menu_
	position=Vector2(0,56)
	size=Vector2(464,242)
	mouse_filter=Control.MOUSE_FILTER_STOP
	visible=false
	for i:int in 4:spots.append(_home(i))
	told=ART.label(Rect2(12,2,440,11))
	add_child(told)
	hold=WORD.new("",Rect2(12,206,120,15),"Hand it over")
	hold.pressed.connect(_hand_over)
	add_child(hold)
	for row:Array in [["An hour later",140,84,_later],["Clear all",230,62,_clear],["What it does",300,76,func()->void:menu.show_works()],["Draw it",382,66,func()->void:menu.show_draw(0)]]:
		var one:=WORD.new(row[0],Rect2(row[1],206,row[2],15))
		one.pressed.connect(row[3])
		add_child(one)
	effects.changed.connect(func()->void:_list.call_deferred())

static func _home(i:int)->Vector2:return Vector2(62+i*113,40)
static func who(i:int)->Dictionary:return {"id":EFFECTS.PLAYER if i==3 else "pretend_"+DUMMIES[i][0],"name":DUMMIES[i][1],"young":false}
func _touch()->bool:return _figment.does["on"]=="touch"

func open()->void:
	visible=true
	var about:Dictionary=menu.pages[0].about
	_figment={"id":about.get("id","figment"),"name":about.get("name","Your figment"),"does":about.does}
	_looks.clear()
	for page:RefCounted in menu.pages:
		_looks.append(ImageTexture.create_from_image(ART.small(DRAWING.picture_of(page.shapes if not page.shapes.is_empty() else menu.pages[0].shapes),BIG)))
	_grip=Vector2(about.get("grip",Vector2(50,80)))/DRAWING.SIDE*BIG
	gone_off=false
	_back_in=-1.
	_wave.reset()
	_say_hold()
	told.text={"wave":"Wave it at a dummy.","use":"Press on a dummy, or on nobody, to use it.","touch":"Drag a dummy onto it."}[_figment.does["on"]]+"  Only straw: nothing here is the real town."
	_list()

func shut()->void:
	visible=false
	if spell!=null:spell.stop("cancelled")

func _say_hold()->void:hold.text=DUMMIES[holder][1]+(" hold it" if holder==3 else " holds it")

# ---- setting it off ----

## `met` is the dummy it was pointed at or that stepped on it, -1 for nobody. Never the nearest one.
func set_off(met:int)->void:
	if spell!=null and spell.running():return
	# A thing that stayed as it was goes back first.
	if gone_off and _figment.does.back==0.:
		gone_off=false
		menu.noises.play("press")
		menu.say("It is set again.")
		queue_redraw()
		return
	gone_off=true
	_shake=.3
	_back_in=_figment.does.back if _figment.does.back>0. else -1.
	var near:=[]
	for i:int in 3:near.append(who(i))
	spell=SPELL.new()
	spell.start(_figment,effects,who(holder),who(met) if met>=0 else {},near,_launch)
	_report()

func _launch(id:String,speed:float)->String:
	for i:int in 4:
		if who(i).id!=id:continue
		if i==3:return "unavailable"
		fly[i]=clampf(speed/12.,.5,3.)
		return ""
	return "none_seen"

func _report()->void:
	if spell.running():
		menu.say("It is still going...")
		return
	var said:PackedStringArray=[]
	for row:Dictionary in spell.tale:
		if not row.why.is_empty():continue
		match row.did:
			"affect":said.append("%s: %s"%[row.who,row.effect])
			"relieve":said.append("%s is as before"%row.who)
			"launch":said.append("%s flies off (pretend)"%row.who)
	if not said.is_empty():
		menu.noises.play("fly" if spell.tale.any(func(row:Dictionary)->bool:return row.did=="launch" and row.why.is_empty()) else "hit")
		menu.say(". ".join(said)+".")
	elif spell.why=="none_seen":
		menu.noises.play("miss")
		menu.say("It met nobody.")
	elif spell.state=="stopped":menu.say("It stopped half way.")
	elif spell.why=="not_for_children":menu.say("Not for children.")
	else:menu.say("Nothing happened." if spell.why.is_empty() else "Nothing happened (%s)."%spell.why.replace("_"," "))

# ---- the row of buttons ----

## Whoever takes it takes it whole: what the last holder set going stops.
func _hand_over()->void:
	menu.noises.play("press")
	if spell!=null:spell.stop("changed_holder")
	holder=(holder+1)%4
	_wave.reset()
	_say_hold()

func _later()->void:
	menu.noises.play("tick")
	hours+=1.
	menu.say("It is %02d:00."%(int(hours)%24))
	_list()

func _clear()->void:
	menu.noises.play("drop")
	if spell!=null:spell.stop("cancelled")
	effects.restore({})
	menu.say("All as before.")

func _list()->void:
	for one:Control in _rows:one.queue_free()
	_rows.clear()
	for i:int in 4:
		var x:=_home(i).x-54.
		var name_:=ART.label(Rect2(x,88,108,11))
		name_.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		name_.text=DUMMIES[i][1]
		add_child(name_)
		_rows.append(name_)
		var y:=100.
		for row:Dictionary in effects.about(who(i).id).slice(0,3 if not _is_trap() else 2):
			var words:=ART.label(Rect2(x+2,y,92,22),true)
			words.text=row.effect.replace("_"," ")+", "+effects.left(row).trim_prefix("for ").replace("about ","").replace(" more","").replace("until it is undone","till undone")
			words.mouse_filter=Control.MOUSE_FILTER_PASS
			words.tooltip_text=effects.frame(who(i).id)
			var out:=BUTTON.new([ART.sprite("cross")],Vector2(x+100,y+6),"End this one",Vector2(4,4))
			out.star=false
			out.pressed.connect(func()->void:
				menu.noises.play("drop")
				effects.end(row.key,who(i).id))
			for made:Control in [words,out]:
				add_child(made)
				_rows.append(made)
			y+=24.
	queue_redraw()

func _is_trap()->bool:return not _figment.is_empty() and _touch()

# ---- the hand ----

func at_dummy(at:Vector2)->int:
	for i:int in 4:
		if Rect2(spots[i]-Vector2(20,26),Vector2(40,74)).has_point(at):return i
	return -1

func _gui_input(event:InputEvent)->void:
	if not event is InputEventMouse or _figment.is_empty():return
	hand=event.position
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		if _touch():
			_drag=at_dummy(hand) if event.pressed else -1
			if not event.pressed:_on_it=-1
			elif _drag<0 and _trap().has_point(hand):set_off(-1)
		elif event.pressed and _figment.does["on"]=="use":set_off(at_dummy(hand))
	accept_event()
	queue_redraw()

func _trap()->Rect2:return Rect2(FLOOR-Vector2(BIG,BIG)*.5,Vector2(BIG,BIG)).grow(-10)

func _process(delta:float)->void:
	if not visible or _figment.is_empty():return
	_time+=delta
	var busy:=spell!=null and spell.running()
	if busy:
		spell.advance(delta)
		if not spell.running():_report()
	if _back_in>=0.:
		_back_in-=delta
		if _back_in<0.:
			gone_off=false
			queue_redraw()
	if _shake>0.:
		_shake-=delta
		queue_redraw()
	if _figment.does["on"]=="wave" and _wave.feed(Vector3(hand.x,hand.y,0),_time,delta):set_off(at_dummy(hand))
	for i:int in 4:
		var to:=_home(i)
		if fly[i]>0.:
			# Off the top and back down. A pretend flight, drawn only.
			fly[i]-=delta
			to=_home(i)-Vector2(0,260)
			spots[i]=spots[i].move_toward(to,delta*420.)
			queue_redraw()
		elif i==_drag:
			spots[i]=hand
			var there:=_trap().has_point(hand+Vector2(0,22))
			if there and _on_it!=i:
				_on_it=i
				set_off(i)
			elif not there:_on_it=-1
			queue_redraw()
		elif spots[i]!=to:
			spots[i]=spots[i].move_toward(to,delta*300.)
			queue_redraw()

func _draw()->void:
	draw_rect(Rect2(0,-5,size.x,size.y-13),Color("efe3af"))
	if _looks.is_empty():return
	var look:=_looks[1 if gone_off else 0]
	var jolt:=Vector2(roundf(sin(_shake*90.)*3.),0) if _shake>0. else Vector2.ZERO
	if _touch():draw_texture(look,(FLOOR-Vector2(BIG,BIG)*.5+jolt).floor())
	for i:int in 4:
		var one:=ART.sprite("dummy_"+DUMMIES[i][0],pose)
		draw_texture(one,(spots[i]-Vector2(one.get_width()*.5,22)).floor())
	if not _touch():draw_texture(look,(hand-_grip+jolt).floor())
