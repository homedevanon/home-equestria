extends Control
## What does it do? One question first: say it in your own words. What comes back is a strip read from
## left to right: what sets it off, how it looks then, what happens. Every part of the strip can be
## pressed and changed. The HoofScript behind it stays out of sight until somebody asks for it.
## Nothing is kept unless the game's own checker accepts it.
const ART:=preload("res://world/figments/art.gd")
const WORD:=preload("res://world/figments/word_button.gd")
const THUMB:=preload("res://world/figments/thumb.gd")
const BUTTON:=preload("res://world/figments/pixel_button.gd")
const ROW:=preload("res://world/figments/picture_row.gd")
const CRAFT:=preload("res://world/figments/craft.gd")
const CLOTH:=Color("efe3af")
const SHEET:=Color("fbf4d6")
const LINE:=Rect2(48,15,394,19)
const WHEN:=Rect2(12,74,104,110)
const LOOK:=Rect2(148,74,96,96)
const THEN:=Rect2(276,74,176,126)
const TRIGGERS:=[["wave","waved"],["use","used"],["touch","stepped on"]]
const LASTS:=[{"hours":1.},{"hours":3.},{"hours":12.},{"until":"morning"},{"until":"undone"}]
const BACKS:=[1.,2.,5.,15.,0.]
## Only to show that anything goes. Pressed, one is put in the line and can be changed there.
## "Try again" and "Show why" stand at the end of the note's line.
const NOTE:=400.
const FILLER:=["the","and","are","has","have","had","can","cant","cannot","could","only","they","them","their","get","gets","got","very","with","must","will","wont","that","this","for","from","who","whoever","feels","thinks","keeps","starts","goes","becomes","does","not","always","never","really","turns","into","any","all","every"]
const IDEAS:=["whoever steps on it gets stuck","it gives them loud hiccups for an hour","they can only talk in rhyme until morning","it flings them into the sky"]
var menu:Control
var pose:=0:
	set(value):
		pose=value
		for one:Node in get_children()+_strip.get_children()+_script.get_children():
			if "pose" in one:one.pose=pose
		queue_redraw()
		_strip.queue_redraw()
var question:Label
var wish:LineEdit
var send:BUTTON
var note:Label
var choice:Array[WORD]=[]
var ideas:Array[WORD]=[]
var by_hand:WORD
var still:THUMB
var triggers:Array[ROW]=[]
var goes:THUMB
var draw_it:WORD
var back:WORD
var add:LineEdit
var code:TextEdit
var verdict:Label
var see:WORD
var try_it:WORD
## The working copy. It reaches the figment only when it passes.
var draft:={}
var good:=false
var _strip:=Control.new()
var _script:=Control.new()
var _open:=false
var _picked:=false
var _editing:=""
var _rows:Array[Control]=[]
var _check_in:=-1.
var _filling:=false
var _clock:=0.

func _init(menu_:Control)->void:
	menu=menu_
	position=Vector2(0,56)
	size=Vector2(464,242)
	mouse_filter=Control.MOUSE_FILTER_STOP
	visible=false
	question=_word(self,"",Rect2(48,1,400,11))
	send=BUTTON.new(menu.small_arrows(),Vector2(35,24),"Tell the AI",Vector2(4,4))
	send.star=false
	send.pressed.connect(_send)
	add_child(send)
	wish=ART.writing(LineEdit.new(),Rect2(LINE.position+Vector2(5,0),LINE.size-Vector2(10,0)),"")
	wish.max_length=300
	wish.text_submitted.connect(func(_text:String)->void:_send())
	add_child(wish)
	wish.position.y=floorf(LINE.get_center().y-wish.size.y*.5)
	note=_word(self,"",Rect2(48,38,400,11))
	choice=menu.retry_words(self,Vector2(330,36))
	# ---- nothing yet: a few ideas ----
	for i:int in IDEAS.size():
		var one:=WORD.new("\""+IDEAS[i]+"\"",Rect2(48+[0,14,6,20][i],76+i*21,264,16),"Put this in the line")
		one.pressed.connect(func()->void:
			menu.noises.play("press")
			wish.text=IDEAS[i]
			wish.grab_focus()
			wish.caret_column=wish.text.length())
		ideas.append(one)
		add_child(one)
	by_hand=WORD.new("or build it myself",Rect2(334,206,118,16),"Without the AI")
	by_hand.pressed.connect(func()->void:
		menu.noises.play("press")
		_open=true
		_fill())
	add_child(by_hand)
	still=THUMB.new(menu.pages[0],Rect2(352,76,84,84),"Back to drawing")
	still.pressed.connect(func()->void:menu.show_draw(0))
	add_child(still)
	# ---- the strip ----
	_strip.size=size
	_strip.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_strip.draw.connect(_draw_strip)
	add_child(_strip)
	_word(_strip,"When it gets...",Rect2(WHEN.position.x,60,110,11))
	for i:int in TRIGGERS.size():
		var one:=ROW.new(TRIGGERS[i][0],TRIGGERS[i][1],Rect2(WHEN.position+Vector2(0,i*37),Vector2(WHEN.size.x,34)))
		one.pressed.connect(_on_trigger.bind(TRIGGERS[i][0]))
		triggers.append(one)
		_strip.add_child(one)
	_word(_strip,"it looks like this",Rect2(LOOK.position.x,60,110,11))
	goes=THUMB.new(menu.pages[1],LOOK,"Press to draw how it looks when it goes off")
	goes.pressed.connect(func()->void:menu.show_draw(1))
	_strip.add_child(goes)
	draw_it=WORD.new("Draw it!",Rect2(LOOK.position.x+20,LOOK.position.y+66,56,16),"How it looks when it goes off")
	draw_it.pressed.connect(func()->void:menu.show_draw(1))
	_strip.add_child(draw_it)
	back=WORD.new("",Rect2(LOOK.position.x,LOOK.end.y+7,LOOK.size.x,15),"How long it looks like that. Press to change")
	back.pressed.connect(_on_back)
	_strip.add_child(back)
	_word(_strip,"and this happens",Rect2(THEN.position.x,60,160,11))
	add=ART.writing(LineEdit.new(),Rect2(THEN.position.x+4,THEN.end.y-17,THEN.size.x-8,14),"+ type one more")
	add.max_length=200
	add.tooltip_text="What is so about them from then on? Press Enter"
	add.text_submitted.connect(_on_add)
	_strip.add_child(add)
	add.position.y=floorf(THEN.end.y-8.5-add.size.y*.5)
	# ---- the HoofScript, for who wants to see it ----
	_script.position=Vector2(134,56)
	_script.size=Vector2(322,146)
	_script.mouse_filter=Control.MOUSE_FILTER_STOP
	_script.visible=false
	_script.draw.connect(_draw_script)
	add_child(_script)
	_word(_script,"The HoofScript the game runs",Rect2(8,5,250,11))
	code=ART.writing(TextEdit.new(),Rect2(10,21,302,88),"affect(struck(),with=hiccups)")
	code.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
	code.text_changed.connect(func()->void:
		if not _filling:_check_in=.4)
	_script.add_child(code)
	verdict=_word(_script,"",Rect2(8,116,236,24),true)
	var shut_it:=WORD.new("Close",Rect2(256,122,56,15))
	shut_it.pressed.connect(_show_script.bind(false))
	_script.add_child(shut_it)
	# ---- where to go from here ----
	var leave:=WORD.new("Back to drawing",Rect2(12,206,104,16))
	leave.pressed.connect(func()->void:menu.show_draw(0))
	add_child(leave)
	see=WORD.new("See HoofScript",Rect2(148,206,96,16),"The little program behind it")
	see.pressed.connect(func()->void:_show_script(not _script.visible))
	add_child(see)
	try_it=WORD.new("Try it!",Rect2(332,204,120,20),"On straw dummies")
	try_it.pressed.connect(func()->void:menu.show_try())
	add_child(try_it)
	menu.pages[0].changed.connect(func()->void:
		if visible and menu.pages[0].about.get("does",{})!=(draft if good else {}):_load())
	menu.pages[1].changed.connect(func()->void:draw_it.visible=menu.pages[1].shapes.is_empty())

func _word(on:Control,text:String,where:Rect2,wrap:=false)->Label:
	var made:=ART.label(where,wrap)
	made.text=text
	on.add_child(made)
	return made

func _draw()->void:
	draw_rect(Rect2(0,-5,size.x,size.y+5),CLOTH)
	draw_rect(LINE,SHEET)
	draw_rect(Rect2(LINE.position+Vector2(.5,.5),LINE.size-Vector2.ONE),ART.INK,false,1.)
	if not _open:draw_string(ART.font(),Vector2(48,70),"For example:",HORIZONTAL_ALIGNMENT_LEFT,-1,ART.LETTER,Color(ART.INK,.6))

func _draw_strip()->void:
	# One panel leads to the next.
	for x:float in [WHEN.end.x+16,LOOK.end.x+16]:
		var at:=Vector2(x+pose,LOOK.get_center().y)
		_strip.draw_polyline(PackedVector2Array([at+Vector2(-5,-8),at+Vector2(4,0),at+Vector2(-5,8)]),ART.INK,2.)
	_strip.draw_rect(Rect2(THEN.position+Vector2(2,2),THEN.size),Color("d9c98a"))
	_strip.draw_rect(THEN,SHEET)
	_strip.draw_rect(Rect2(THEN.position+Vector2(.5,.5),THEN.size-Vector2.ONE),ART.INK,false,1.)
	var y:=THEN.end.y-18.5
	_strip.draw_dashed_line(Vector2(THEN.position.x+4,y),Vector2(THEN.end.x-4,y),Color(ART.INK,.4),1.,3.)

func _draw_script()->void:
	_script.draw_rect(Rect2(Vector2(3,3),_script.size),Color("d9c98a"))
	_script.draw_rect(Rect2(Vector2.ZERO,_script.size),SHEET)
	_script.draw_rect(Rect2(Vector2(.5,.5),_script.size-Vector2.ONE),ART.INK,false,1.)
	_script.draw_rect(Rect2(7,18,308,94),Color.WHITE)
	_script.draw_rect(Rect2(7.5,18.5,307,93),ART.INK,false,1.)

# ---- what is on the page ----

func open()->void:
	visible=true
	_picked=false
	_show_script(false)
	_load()

## What the figment does right now, also after a step back.
func _load()->void:
	var does:Dictionary=menu.pages[0].about.get("does",{})
	draft=does.duplicate(true) if not does.is_empty() else {"about":"","on":"wave","effects":{},"code":"","back":2.,"looks":""}
	good=not does.is_empty()
	_open=good or not menu.artist.able() or (_open and _script.visible)
	_editing=""
	add.clear()
	verdict.text="The game understands this." if good else "Empty: it does nothing yet."
	# The strip says it already, unless the AI put it in words of its own.
	note.text=draft.about if good and draft.about!=told(draft) else ""
	_fill()

func _show_script(yes:bool)->void:
	_script.visible=yes
	see.chosen=yes
	if yes:menu.noises.play("press")

func _named()->String:
	var name_:=str(menu.pages[0].about.get("name",""))
	return "it" if name_.is_empty() else "the "+name_.to_lower()

func _fill()->void:
	_filling=true
	if code.text.strip_edges()!=draft.code:code.text=draft.code
	_filling=false
	question.text="Want something changed? Just say it." if good else "What does %s do? Say it in your own words."%_named()
	wish.placeholder_text="make it last all day" if good else "when you step on it, it snaps shut and you are stuck"
	_strip.visible=_open
	see.visible=_open
	try_it.visible=_open
	by_hand.visible=not _open
	still.visible=not _open
	for one:WORD in ideas:one.visible=not _open
	for i:int in triggers.size():triggers[i].chosen=TRIGGERS[i][0]==draft.on
	draw_it.visible=menu.pages[1].shapes.is_empty()
	goes.tooltip_text="Draw it: "+draft.looks if not str(draft.looks).is_empty() else "Press to draw how it looks when it goes off"
	back.text="and stays so" if draft.back==0. else "for %d second%s"%[roundi(draft.back),"" if roundi(draft.back)==1 else "s"]
	try_it.disabled=not good
	# One next step stands out: the missing drawing, then the try.
	draw_it.chosen=good
	try_it.chosen=good and not menu.pages[1].shapes.is_empty()
	add.placeholder_text="type what happens" if draft.effects.is_empty() else "+ type one more"
	_cards()
	queue_redraw()

## Each one reads as a sentence: who, and what is so for them from then on.
func _cards()->void:
	for one:Control in _rows:one.queue_free()
	_rows.clear()
	var at:=THEN.position+Vector2(5,4)
	var wide:=THEN.size.x-10
	var high:=ceilf(ART.font().get_height(ART.LETTER))
	# The fewer there are, the more room each has for its words.
	var most:int=[1,5,2,1,1][mini(draft.effects.size(),4)]
	for name_:String in draft.effects:
		var one:Dictionary=draft.effects[name_]
		var who:=ART.label(Rect2(at,Vector2(82,high)))
		who.text=whom(draft,name_)
		who.modulate.a=.65
		var time:=WORD.new(lasting(one),Rect2(at+Vector2(wide-88,0),Vector2(74,12)),"How long. Press to change")
		time.pressed.connect(_on_lasts.bind(name_))
		var out:=BUTTON.new([ART.sprite("cross")],Vector2(THEN.end.x-9,at.y+6),"Take it out",Vector2(4,4))
		out.star=false
		out.pressed.connect(_on_out.bind(name_))
		var lines:=clampi(roundi(ART.font().get_multiline_string_size(str(one.text),HORIZONTAL_ALIGNMENT_LEFT,wide,ART.LETTER).y/ART.font().get_height(ART.LETTER)),1,most)
		var words:=ART.label(Rect2(at+Vector2(0,13),Vector2(wide,lines*high+1)),lines>1)
		words.text=str(one.text)
		words.max_lines_visible=lines
		words.mouse_filter=Control.MOUSE_FILTER_STOP
		words.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
		words.tooltip_text=str(one.text)+"\nPress to change the words"
		words.gui_input.connect(func(event:InputEvent)->void:
			if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:_edit(name_))
		_lay([who,time,out,words])
		at.y+=13.+(lines*high if draft.effects.size()<3 else 13.)+(3. if draft.effects.size()<3 else 0.)
	for row:Array in [["launch(","flies off"],["relieve(","is free of it again"]]:
		if not row[0] in draft.code or at.y>THEN.end.y-32.:continue
		var words:=ART.label(Rect2(at,Vector2(wide,high)))
		words.text=("who steps on it " if draft.on=="touch" else "who you aim at ")+row[1]
		_lay([words])
		at.y+=high

func _lay(all:Array)->void:
	for made:Control in all:
		_strip.add_child(made)
		_rows.append(made)

## Whom an effect reaches, read off the program.
static func whom(does:Dictionary,name_:String)->String:
	var found:=RegEx.create_from_string("affect\\(\\s*(\\w+)[^;}]*=\\s*%s\\b"%name_).search(does.code)
	match found.get_string(1) if found!=null else "":
		"struck":return "who steps on it" if does.on=="touch" else "who you aim at"
		"wielder":return "who holds it"
		"everyone":return "everybody"
		"":return "nobody yet"
	return "all close by"

static func lasting(one:Dictionary)->String:
	if one.get("until")=="morning":return "till morning"
	if one.get("until")=="undone":return "till undone"
	var hours:float=one.get("hours",1.)
	return "%d minutes"%roundi(hours*60.) if hours<1. else "1 hour" if is_equal_approx(hours,1.) else "%s hours"%str(snappedf(hours,.5)).trim_suffix(".0")

# ---- changes by hand ----

func _on_trigger(which:String)->void:
	menu.noises.play("press")
	draft.on=which
	_picked=true
	_check()

func _on_back()->void:
	menu.noises.play("tick")
	draft.back=BACKS[(BACKS.find(float(draft.back))+1)%BACKS.size()]
	_check()

func _on_lasts(name_:String)->void:
	menu.noises.play("tick")
	var one:Dictionary=draft.effects[name_]
	var at:=LASTS.find_custom(func(row:Dictionary)->bool:return row.get("until")==one.get("until") and row.get("hours")==one.get("hours"))
	draft.effects[name_]={"text":one.text}.merged(LASTS[(at+1)%LASTS.size()])
	_check()

## Out of the list and out of the program. A program that cannot do without it is written anew from
## what is left.
func _on_out(name_:String)->void:
	menu.noises.play("drop")
	var left:PackedStringArray=[]
	for other:String in draft.effects:
		if other!=name_:left.append("affect(%s,with=%s)"%[{"who holds it":"wielder()","everybody":"everyone()"}.get(whom(draft,other),"struck()"),other])
	draft.effects.erase(name_)
	var cut:=RegEx.create_from_string("(affect|relieve)\\(\\s*\\w+(\\(\\))?\\s*,[^;}\\n]*=\\s*%s\\b[^;}\\n]*\\)\\s*;?\\s*"%name_).sub(draft.code,"",true).strip_edges().trim_suffix(";")
	var trial:=draft.duplicate(true)
	trial.code=cut
	trial.about="x"
	if "launch(" in draft.code and left.is_empty():left.append("launch(struck(),speed=12)")
	draft.code=cut if cut.is_empty() or CRAFT.read(trial).has("does") else ";\n".join(left)
	_check()

func _edit(name_:String)->void:
	_editing=name_
	add.text=draft.effects[name_].text
	add.grab_focus()
	add.caret_column=add.text.length()

func _on_add(text:String)->void:
	var said:=text.strip_edges()
	if said.is_empty():
		_editing=""
		return
	if draft.effects.has(_editing):draft.effects[_editing].text=said
	elif draft.effects.size()>=CRAFT.MOST:
		menu.noises.play("empty")
		note.text="Four at most. Take one out first."
		return
	else:
		var name_:=_name_for(said)
		draft.effects[name_]={"text":said,"hours":1.}
		draft.code=(str(draft.code).strip_edges().trim_suffix(";")+";\n" if not str(draft.code).strip_edges().is_empty() else "")+"affect(struck(),with=%s)"%name_
	_editing=""
	add.clear()
	menu.noises.play("tick")
	_check()

## The program calls an effect by the first word that says something.
func _name_for(said:String)->String:
	var best:=""
	for raw:String in said.to_lower().split(" ",false):
		var word:=RegEx.create_from_string("[^a-z]").sub(raw,"",true)
		if word.length()<3 or word in FILLER or not CRAFT.VM.identifier(word):continue
		best=word
		break
	if best.length()<3:best="effect"
	var made:=best.left(16)
	var i:=2
	while draft.effects.has(made) or made in ["struck","wielder","everyone","nearby","affect","relieve","launch","delay","with","each","else","affected"]:
		made=best.left(14)+str(i)
		i+=1
	return made

func _process(delta:float)->void:
	if not visible:return
	_clock+=delta
	if menu.artist.waiting() and menu._for<0:note.text=menu.artist.counted()+"Thinking it over"+".".repeat(1+int(_clock*2.)%3)
	if _check_in<0.:return
	_check_in-=delta
	if _check_in<0.:
		draft.code=code.text
		_check()

## Kept on the figment as soon as it passes, and one step back undoes it like any stroke.
func _check()->void:
	draft.about=told(draft)
	if draft.code.strip_edges().is_empty():
		good=false
		verdict.text="Empty: it does nothing yet."
		note.text="It does nothing yet."
		if menu.pages[0].about.has("does"):menu.pages[0].change([] as Array[Dictionary],PackedInt32Array(),{"does":{}})
		_fill()
		return
	var made:=CRAFT.read(draft)
	good=made.has("does")
	if good:
		draft=made.does
		verdict.text="The game understands this."
		note.text=""
		if menu.pages[0].about.get("does",{})!=draft:menu.pages[0].change([] as Array[Dictionary],PackedInt32Array(),{"does":draft.duplicate(true)})
	else:
		verdict.text=plain(made.error)
		note.text=verdict.text
	_fill()

## In plain words, from the parts themselves, once a hand has changed them.
static func told(does:Dictionary)->String:
	var then:PackedStringArray=[]
	for name_:String in does.effects:
		if whom(does,name_)!="nobody yet":then.append("%s %s"%[whom(does,name_),does.effects[name_].text])
	if "launch(" in does.code:then.append(("who steps on it" if does.on=="touch" else "who you aim at")+" flies off")
	if "relieve(" in does.code:then.append("it ends what it did")
	return ({"wave":"Waved: ","use":"Used: ","touch":"Stepped on: "}[does.on]+(", ".join(then) if not then.is_empty() else "nothing yet")).left(118)+"."

static func plain(why:String)->String:
	if why=="no program":return "It does nothing yet."
	if "effect" in why:return "It names an effect that is not in the list."
	if why in ["unknown_block","expected_action"]:return "One of these words is not one a figment knows."
	return "The game cannot read this yet (%s)."%why.replace("_"," ")

# ---- the AI writes it ----

func _send()->void:
	var artist:Node=menu.artist
	if artist.waiting():
		artist.stop()
		menu.noises.play("stop")
		menu._rest()
		note.text="Stopped. Nothing changed."
	elif wish.text.strip_edges().is_empty():
		wish.grab_focus()
		send.jump()
		menu.noises.play("empty")
		note.text="Type what should happen, then press the arrow."
	elif not artist.able():note.text="No AI is connected. You can build it below."
	elif artist.ask_works(wish.text.strip_edges(),menu.pages[0].about,draft.on if _picked else ""):
		menu._for=-1
		menu.noises.play("send")
		menu.busy()

func busy()->void:
	send.poses=menu.small_stops()
	send.tooltip_text="Stop"
	send.queue_redraw()

func rest()->void:
	send.poses=menu.small_arrows()
	send.tooltip_text="Tell the AI"
	send.queue_redraw()

## The artist hands on only what the game can read.
func answer(reply:Dictionary)->void:
	menu.noises.play("arrive")
	menu.pages[0].change([] as Array[Dictionary],PackedInt32Array(),{"does":reply.about.does})
	wish.clear()
	open()
	if not good:note.text="Now it does nothing."
	_reveal()

## The strip comes in one panel after the other, the way one reads it.
func _reveal()->void:
	if not _open:return
	var parts:=[Array(triggers),[goes,draw_it,back],Array(_rows)+[add]]
	for i:int in parts.size():
		for one:Variant in parts[i]:
			if not is_instance_valid(one):continue
			one.modulate.a=0.
			var way:Tween=one.create_tween()
			way.tween_interval(.3*i)
			way.tween_property(one,"modulate:a",1.,.01)
