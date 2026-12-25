extends Control
## Create a Figment: a small paint page, a row of colours and a line to ask the AI for a drawing.
## The whole page is drawn on a screen of 464 by 298 pixels and blown up in whole steps, so every
## line, letter and icon has the same fat pixels. The titles are the developer's own two, and
## everything changes between its two poses once a second.
## Nothing opens this page in the normal game yet.
const ART:=preload("res://world/figments/art.gd")
const DRAWING:=preload("res://world/figments/drawing.gd")
const PAGE:=preload("res://world/figments/page.gd")
const PAPER:=preload("res://world/figments/paper.gd")
const ARTIST:=preload("res://world/figments/artist.gd")
const BUTTON:=preload("res://world/figments/pixel_button.gd")
const NOISES:=preload("res://world/figments/noises.gd")
const MIXER:=preload("res://world/figments/mixer.gd")
const THUMB:=preload("res://world/figments/thumb.gd")
const WORD:=preload("res://world/figments/word_button.gd")
const WORKS:=preload("res://world/figments/works_page.gd")
const TRY:=preload("res://world/figments/try_room.gd")
const SHEET:=preload("res://world/figments/why_sheet.gd")
const STAGE:=Vector2(464,298)
const CLOTH:=Color("efe3af")
const SHADE:=Color("d9c98a")
const LEAD:=Color("33303a")
const BEAT:=1.
const PAPER_AT:=Vector2(94,58)
const LINE:=Rect2(93,257,196,19)
const SAYS:=360.
const COLOURS:=[["Red","f0322f"],["Orange","ff8a1f"],["Yellow","ffd91f"],["Green","3cc24f"],["Sky blue","4cc7f2"],["Blue","3b62e0"],
	["Purple","9a4fe0"],["Pink","ff7ac0"],["Brown","8a5a34"],["Black","33303a"],["Grey","96939e"],["White","ffffff"]]
const SIZES:=[1,3,8]
## Room for colours of one's own.
const OWN:=12
const ASLEEP:=Color("d8d2c4")
signal closed
## The drawing is to become a thing (world/figments/studio.gd). Only offered inside the game.
signal make_it
## The thing as it is, and the same thing going off. What it is and does stays with the first.
var pages:Array[PAGE]=[PAGE.new(),PAGE.new()]
var page:=pages[0]
var works:WORKS
var room:TRY
var looks:Array[THUMB]=[]
var works_button:WORD
var make_button:WORD
var copy_button:WORD
var paper:PAPER
var artist:ARTIST
var wish:LineEdit
var says:Label
## "Try again" and "Show why", after an answer that was no good.
var choice:Array[WORD]=[]
var why_sheet:SHEET
var tag:Label
var send_button:BUTTON
var undo_button:BUTTON
var redo_button:BUTTON
var eraser:BUTTON
var colours:Array[BUTTON]=[]
var sizes:Array[BUTTON]=[]
var own:Array[BUTTON]=[]
var own_colours:Array[Color]=[]
var rainbow:BUTTON
var mixer:MIXER
var noises:NOISES
var words:Array[BUTTON]=[]
var stage:SubViewport
var pose:=0
var _keep:=""
var _sounds:=""
## The blob whose colour is being mixed, or -1.
var _mixing:=-1
var _ai:={}
var _screen:SubViewportContainer
var _board:Control
var _mark:Control
var _pencil:TextureRect
var _reply:={}
## The page the AI was asked for, -1 when it writes what the thing does, or -2 when it writes that once
## more for a drawing that is laid down already.
var _for:=0
## Both drawings were put away together, so they come back together.
var _both:=false
var _ghost:ImageTexture
var _clock:=0.
var _save_in:=-1.
var _arrows:Array=[]
var _stops:Array=[]
var _borders:Array=[]
var _crumbs:PackedVector2Array=[]

## ai: the "llm" section of the game's settings, or {} to draw alone. keep: where the sheet stays.
static func make(ai:Dictionary,keep:="user://figments/page.json",sounds:="")->Control:
	var menu:Control=(load("res://world/figments/draw_menu.gd") as GDScript).new()
	menu._ai=ai
	menu._keep=keep
	menu._sounds=sounds
	return menu

func _ready()->void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	noises=NOISES.new(_sounds)
	add_child(noises)
	artist=ARTIST.new(_ai)
	add_child(artist)
	artist.answered.connect(_on_answer)
	artist.failed.connect(_on_failure)
	_screen=SubViewportContainer.new()
	_screen.stretch=true
	_screen.texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_screen)
	stage=SubViewport.new()
	stage.disable_3d=true
	stage.snap_2d_transforms_to_pixel=true
	stage.canvas_item_default_texture_filter=Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	_screen.add_child(stage)
	# The page hands the keys in itself (_input), once. In focus this box would hand them in as well.
	_screen.focus_mode=Control.FOCUS_NONE
	_screen.set_process_input(false)
	_screen.set_process_unhandled_input(false)
	_board=Control.new()
	_board.size=STAGE
	_board.mouse_filter=Control.MOUSE_FILTER_PASS
	_board.draw.connect(_draw_board)
	stage.add_child(_board)
	var dice:=RandomNumberGenerator.new()
	dice.seed=1992
	for i:int in 150:_crumbs.append(Vector2(dice.randi_range(0,463),dice.randi_range(0,297)))
	for i:int in 2:_borders.append([_scribble(Rect2(PAPER_AT-Vector2(2,2),Vector2(196,196)),40+i),_scribble(LINE,60+i)])
	_arrows=_marks([Vector2(4,3),Vector2(12,8),Vector2(23,15),Vector2(12,20),Vector2(2,24)],false,Color("22b14c"))
	_stops=_marks([Vector2(5,5),Vector2(21,6),Vector2(22,21),Vector2(6,21)],true,Color("f0322f"))
	var x:=53.
	for row:Array in [["create",29.],["a",35.],["figment",28.]]:
		var pictures:=[ART.word(row[0],0),ART.word(row[0],1)]
		var one:=_button(pictures,Vector2(x+pictures[0].get_width()*.5,row[1]),"",func()->void:noises.play(row[0]))
		one.star=false
		words.append(one)
		x+=pictures[0].get_width()+12.
	pages[0].open(_keep)
	pages[1].open(_second())
	paper=PAPER.new(page)
	paper.position=PAPER_AT
	paper.size=Vector2.ONE*DRAWING.PIXELS
	_board.add_child(paper)
	paper.started.connect(func()->void:
		wish.release_focus()
		_mix_done())
	paper.finished.connect(_lay_down)
	paper.mouse_entered.connect(func()->void:_screen.mouse_default_cursor_shape=Control.CURSOR_CROSS)
	paper.mouse_exited.connect(func()->void:_screen.mouse_default_cursor_shape=Control.CURSOR_ARROW)
	_mark=Control.new()
	_mark.position=PAPER_AT
	_mark.size=paper.size
	_mark.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_mark.visible=false
	_mark.draw.connect(_draw_grip)
	_board.add_child(_mark)
	for i:int in COLOURS.size():
		var colour:=Color(COLOURS[i][1])
		var one:=_button([ART.sprite("blob",0,colour),ART.sprite("blob",1,colour)],Vector2(330+[0,5,-2,3,-3,4,0,-4,3,-1,2,-2][i],66+i*16),COLOURS[i][0],_choose_colour.bind(i))
		one.chosen_poses=[ART.sprite("happy",0,colour),ART.sprite("happy",1,colour)]
		colours.append(one)
	rainbow=_button(_poses("rainbow"),Vector2(360,66),"Mix a colour of your own",_on_rainbow)
	_label(Rect2(372,61,90,12)).text="Your own colours"
	for i:int in OWN:
		own_colours.append(Color.TRANSPARENT)
		own.append(_button(_poses("sleepy"),Vector2(360+(i%4)*26+[0,3,-2,1][(i+i/4)%4],86+(i/4)*17),"Empty. Press to give it a colour",_on_own.bind(i)))
		own[i].gui_input.connect(func(event:InputEvent)->void:
			if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_RIGHT:_mix(i))
	_open_own()
	for i:int in SIZES.size():
		sizes.append(_button(_blots(SIZES[i],LEAD),Vector2([17,37,64][i],74),["Thin","Medium","Fat"][i],_choose_size.bind(i),Vector2(6,8)))
	eraser=_button(_poses("eraser"),Vector2(44,110),"Eraser",_choose_eraser)
	undo_button=_button(_poses("undo"),Vector2(30,146),"Undo",_undo)
	redo_button=_button(_poses("redo"),Vector2(58,146),"Redo",_redo)
	_button(_poses("page"),Vector2(44,186),"New page",func()->void:
		noises.play("new")
		_fresh())
	send_button=_button(_arrows,Vector2(74,266),"Draw it",_send)
	wish=LineEdit.new()
	wish.position=LINE.position+Vector2(6,2)
	wish.size=LINE.size-Vector2(10,4)
	wish.max_length=300
	wish.placeholder_text="What should I draw?"
	wish.caret_blink=true
	wish.context_menu_enabled=false
	wish.add_theme_font_override("font",ART.font())
	wish.add_theme_font_size_override("font_size",ART.LETTER)
	wish.add_theme_constant_override("minimum_character_width",0)
	for state:String in ["normal","focus","read_only"]:wish.add_theme_stylebox_override(state,StyleBoxEmpty.new())
	for row:Array in [["font_color",ART.INK],["caret_color",Color("22b14c")],["font_placeholder_color",Color("a8966a")],["selection_color",Color("ffd23f")],["font_selected_color",ART.INK]]:
		wish.add_theme_color_override(row[0],row[1])
	wish.text_submitted.connect(func(_text:String)->void:_send())
	_board.add_child(wish)
	# The line is as high as its theme wants. The letters belong in the middle of the box.
	wish.position.y=floorf(LINE.get_center().y-wish.size.y*.5)
	says=_label(Rect2(94,281,SAYS,13))
	choice=retry_words(_board,Vector2(342,281))
	tag=_label(Rect2(300,258,160,24))
	tag.mouse_filter=Control.MOUSE_FILTER_STOP
	tag.mouse_entered.connect(func()->void:_mark.visible=pages[0].about.has("grip"))
	tag.mouse_exited.connect(func()->void:_mark.visible=false)
	_pencil=TextureRect.new()
	_pencil.texture=ART.sprite("pencil")
	_pencil.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_pencil.visible=false
	_board.add_child(_pencil)
	var asks:=["How it looks. Press to draw on it","How it looks when it goes off. Press to draw it"]
	for i:int in 2:
		_label(Rect2(352+i*56,142,56,11)).text=["Still","Goes off"][i]
		looks.append(THUMB.new(pages[i],Rect2(352+i*56,154,44,44),asks[i]))
		looks[i].pressed.connect(show_draw.bind(i))
		_board.add_child(looks[i])
	works_button=WORD.new("What does it do?",Rect2(352,206,104,16),"Say it in your own words")
	works_button.pressed.connect(show_works)
	_board.add_child(works_button)
	make_button=WORD.new("Make it!",Rect2(352,225,104,16),"Turn it into a real thing and take it in your hand")
	make_button.visible=false
	make_button.pressed.connect(func()->void:
		noises.play("figment")
		make_it.emit())
	_board.add_child(make_button)
	copy_button=WORD.new("Copy the still one",Rect2(352,243,104,14),"Start from the first drawing and change it")
	copy_button.pressed.connect(_copy)
	_board.add_child(copy_button)
	mixer=MIXER.new()
	mixer.position=Vector2(345,137)
	mixer.mixed.connect(_on_mixed)
	mixer.settled.connect(func()->void:noises.play("mixed"))
	mixer.emptied.connect(_on_emptied)
	mixer.finished.connect(_mix_done.bind(true))
	_board.add_child(mixer)
	var keys:=_Keys.new()
	keys.menu=self
	_board.add_child(keys)
	works=WORKS.new(self)
	_board.add_child(works)
	room=TRY.new(self)
	_board.add_child(room)
	why_sheet=SHEET.new()
	_board.add_child(why_sheet)
	for one:PAGE in pages:one.changed.connect(_on_change)
	resized.connect(_fit)
	sizes[1].chosen=true
	_take(Color(COLOURS[0][1]),colours[0])
	looks[0].chosen=true
	_on_change()
	_save_in=-1.
	paper._follow()
	_fit()
	for i:int in words.size():
		words[i].hop=60.
		var way:=words[i].create_tween()
		way.tween_interval(.12*i)
		way.tween_property(words[i],"hop",0.,.55).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	say("Pick a colour and draw, or ask the AI below." if artist.able() else "No AI is connected. You can still draw.")

func _exit_tree()->void:
	if artist!=null and artist.waiting():artist.stop()
	if _save_in>=0.:_save()
	if _mixing>=0:_keep_own()
	Input.set_custom_mouse_cursor(null,Input.CURSOR_CROSS)

func _fit()->void:
	var big:=maxi(1,floori(minf(size.x/STAGE.x,size.y/STAGE.y)))
	_screen.stretch_shrink=big
	_screen.size=STAGE*big
	_screen.position=((size-_screen.size)*.5).floor()
	queue_redraw()
	_point()

## The crayon under the hand, in the chosen colour and as big as everything else.
func _point()->void:
	if not is_inside_tree():return
	var big:=_screen.stretch_shrink
	var picture:=ART.picture("eraser" if paper.rubbing else "pencil",0,paper.ink,big)
	Input.set_custom_mouse_cursor(ImageTexture.create_from_image(picture),Input.CURSOR_CROSS,Vector2(2,8 if paper.rubbing else 12)*big)

func _draw()->void:draw_rect(Rect2(Vector2.ZERO,size),CLOTH)

## Every key belongs to this page while it is open and goes straight to the small screen inside. That
## screen's text line is out of sight for others: a mod that looks for a line in use on the main
## screen finds none and would take its letter out of the wish.
func _input(event:InputEvent)->void:
	if not event is InputEventKey or not is_visible_in_tree():return
	stage.push_input(event)
	get_viewport().set_input_as_handled()

func _process(delta:float)->void:
	_clock+=delta
	var now:=int(_clock/BEAT)%2
	if now!=pose:
		pose=now
		for one:Node in _board.get_children():
			if "pose" in one:one.pose=pose
		_board.queue_redraw()
	if _pencil.visible:
		var step:=int(_clock*6.)
		_pencil.position=PAPER_AT+Vector2(166+[0,3,6,3][step%4],166+[0,2,0,-2][step%4])
		says.text=artist.counted()+"Thinking it over"+".".repeat(1+int(_clock*2.)%3)+"  Keep drawing if you like."
	if _save_in>=0.:
		_save_in-=delta
		if _save_in<0. and not _save():say("This page could not be saved.")

# ---- looks ----

func _button(poses:Array,middle:Vector2,tip:String,does:Callable,room:=Vector2(4,4))->BUTTON:
	var made:=BUTTON.new(poses,middle,tip,room)
	made.pressed.connect(does)
	_board.add_child(made)
	return made

func _label(where:Rect2)->Label:
	var made:=Label.new()
	made.position=where.position
	made.size=where.size
	made.clip_text=true
	made.mouse_filter=Control.MOUSE_FILTER_IGNORE
	made.add_theme_font_override("font",ART.font())
	made.add_theme_font_size_override("font_size",ART.LETTER)
	made.add_theme_color_override("font_color",ART.INK)
	made.add_theme_constant_override("line_spacing",0)
	_board.add_child(made)
	return made

static func _poses(name_:String)->Array:return [ART.sprite(name_,0),ART.sprite(name_,1)]

## Somebody going round a box with a crayon, twice.
static func _scribble(box:Rect2,seed_:int)->Array:
	var dice:=RandomNumberGenerator.new()
	dice.seed=seed_
	var found:=[]
	for lap:int in 2:
		var line:=PackedVector2Array()
		var corners:=[box.position,Vector2(box.end.x,box.position.y),box.end,Vector2(box.position.x,box.end.y)]
		for side:int in 4:
			var a:Vector2=corners[side]
			var b:Vector2=corners[(side+1)%4]
			var parts:=maxi(2,int(a.distance_to(b)/24.))
			for i:int in parts:line.append(a.lerp(b,float(i)/parts)+Vector2(dice.randf_range(-1.6,1.6),dice.randf_range(-1.6,1.6)))
		line.append(line[0]+Vector2(dice.randf_range(2.,7.),dice.randf_range(-2.,2.)))
		found.append(line)
	return found

## A fat mark in two poses, scribbled the way the sketch has its arrow.
static func _marks(points:Array,closed:bool,colour:Color,big:=30)->Array:
	var made:=[]
	var dice:=RandomNumberGenerator.new()
	dice.seed=7
	for pose_:int in 2:
		var line:=PackedVector2Array()
		for p:Vector2 in points:line.append((p+Vector2(dice.randf_range(-1.,1.),dice.randf_range(-1.,1.))+Vector2.ONE)/DRAWING.PX)
		var picture:=DRAWING.blank()
		DRAWING.paint(picture,DRAWING.shape(line,ART.INK,6./DRAWING.PX,Color.TRANSPARENT,closed))
		DRAWING.paint(picture,DRAWING.shape(line,colour,4./DRAWING.PX,colour if closed else Color.TRANSPARENT,closed))
		made.append(ImageTexture.create_from_image(picture.get_region(Rect2i(0,0,big,big))))
	return made

## Drops of the chosen colour, as thick as the line they stand for.
static func _blots(wide:int,colour:Color)->Array:
	var made:=[]
	for pose_:int in 2:
		var across:=wide+ (8 if wide>6 else 4)
		var picture:=Image.create_empty(across+2,across+2,false,Image.FORMAT_RGBA8)
		for row:Array in [[across+2,ART.INK],[across,colour]]:
			var disc:=DRAWING._disc(row[0])
			picture.blit_rect_mask(DRAWING._paint(row[1],row[0]),disc,Rect2i(Vector2i.ZERO,disc.get_size()),Vector2i.ONE*(0 if row[0]>across else 1))
		if across>6:
			var eye:=Color.WHITE if colour.get_luminance()<.35 else ART.INK
			var y:=across/2+pose_
			for side:int in [-1,1]:
				for tall:int in (2 if across>10 else 1):picture.set_pixel(across/2+(1 if side>0 else 0)+side*(across/6+1),y+tall,eye)
		made.append(ImageTexture.create_from_image(picture))
	return made

func _draw_board()->void:
	_board.draw_rect(Rect2(Vector2.ZERO,STAGE),CLOTH)
	for crumb:Vector2 in _crumbs:_board.draw_rect(Rect2(crumb,Vector2.ONE),SHADE)
	_board.draw_rect(Rect2(PAPER_AT+Vector2(4,4),paper.size),SHADE)
	_board.draw_rect(Rect2(PAPER_AT-Vector2.ONE,paper.size+Vector2.ONE*2),Color.WHITE)
	# Going off, one draws over a faint look at the thing as it was.
	if page==pages[1] and _ghost!=null:_board.draw_texture(_ghost,PAPER_AT,Color(1,1,1,.2))
	_board.draw_rect(LINE,Color("fbf4d6"))
	for border:Array in _borders[pose]:
		for line:PackedVector2Array in border:_board.draw_polyline(line,ART.INK,1.)

func _draw_grip()->void:
	var at:Vector2=(Vector2(pages[0].about.get("grip",Vector2.ZERO))*DRAWING.PX).floor()
	for row:Array in [[5.,ART.INK],[3.,Color("ff4b4b")]]:
		for way:Vector2 in [Vector2.ONE,Vector2(1,-1)]:_mark.draw_line(at-way*5.,at+way*5.,row[1],row[0])

# ---- what the hand does ----

func _choose_colour(which:int)->void:
	noises.play("colour")
	_mix_done()
	_take(Color(COLOURS[which][1]),colours[which])

## The crayon gets this colour, and the blob it came from wears the star.
func _take(ink:Color,from:BUTTON)->void:
	paper.ink=ink
	paper.rubbing=false
	eraser.chosen=false
	for one:BUTTON in colours+own:one.chosen=one==from
	for i:int in sizes.size():sizes[i].poses=_blots(SIZES[i],ink)
	_use_size(sizes.find_custom(func(one:BUTTON)->bool:return one.chosen))

func _choose_size(which:int)->void:
	noises.play("size")
	_use_size(which)

func _use_size(which:int)->void:
	paper.width=SIZES[which]/DRAWING.PX
	for i:int in sizes.size():sizes[i].chosen=i==which
	_point()

func _choose_eraser()->void:
	noises.play("eraser")
	_mix_done()
	paper.rubbing=true
	eraser.chosen=true
	for one:BUTTON in colours+own:one.chosen=false
	_point()

func _undo()->void:
	if works.visible or room.visible:
		if works.visible:pages[0].undo()
		return
	if page.can_undo():noises.play("undo")
	var fresh:=_both and page==pages[0] and page.shapes.is_empty() and page.about.is_empty()
	page.undo()
	if fresh and pages[1].shapes.is_empty():pages[1].undo()
	_both=false

func _redo()->void:
	if works.visible or room.visible:
		if works.visible:pages[0].redo()
		return
	if page.can_redo():noises.play("redo")
	page.redo()

# ---- colours of one's own ----

## A sleepy blob wakes up in the mixer. One with a colour is a crayon like the others, and pressed
## again it goes back into the mixer.
func _on_own(which:int)->void:
	if own_colours[which].a==0. or own[which].chosen and _mixing!=which:_mix(which)
	elif _mixing==which:_mix_done(true)
	else:
		noises.play("colour")
		_mix_done()
		_take(own_colours[which],own[which])

## The rainbow takes the next sleepy blob, or the one in use when all are awake.
func _on_rainbow()->void:
	if _mixing>=0:
		_mix_done(true)
		return
	var next:=own_colours.find_custom(func(one:Color)->bool:return one.a==0.)
	if next<0:next=maxi(0,own.find_custom(func(one:BUTTON)->bool:return one.chosen))
	_mix(next)

func _mix(which:int)->void:
	_mixing=which
	noises.play("press")
	own[which].jump()
	var awake:=own_colours[which].a>0.
	if awake:_take(own_colours[which],own[which])
	mixer.open(own_colours[which] if awake else paper.ink,awake)
	tag.visible=false
	say("Drag over the colours. The blob takes the one you stop on.")

func _on_mixed(colour:Color)->void:
	if _mixing<0:return
	own_colours[_mixing]=colour
	_dress(_mixing)
	_take(colour,own[_mixing])

func _on_emptied()->void:
	if _mixing<0:return
	noises.play("drop")
	own_colours[_mixing]=Color.TRANSPARENT
	_dress(_mixing)
	_mix_done()
	_take(Color(COLOURS[0][1]),colours[0])

func _mix_done(cheer:=false)->void:
	if _mixing<0:return
	if cheer:noises.play("press")
	_mixing=-1
	mixer.visible=false
	tag.visible=true
	say("")
	_keep_own()

func _dress(which:int)->void:
	var colour:=own_colours[which]
	var asleep:=colour.a==0.
	own[which].poses=[ART.sprite("sleepy" if asleep else "blob",0,ASLEEP if asleep else colour),ART.sprite("sleepy" if asleep else "blob",1,ASLEEP if asleep else colour)]
	own[which].chosen_poses=[] if asleep else [ART.sprite("happy",0,colour),ART.sprite("happy",1,colour)]
	own[which].tooltip_text="Empty. Press to give it a colour" if asleep else "Yours. Press it again to change it"
	own[which].queue_redraw()

func _own_path()->String:return _keep.get_base_dir().path_join("colours.json")

func _keep_own()->void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_keep.get_base_dir()))
	var file:=FileAccess.open(_own_path(),FileAccess.WRITE)
	if file!=null:file.store_string(JSON.stringify(own_colours.map(func(one:Color)->String:return "" if one.a==0. else one.to_html(false))))

func _open_own()->void:
	var raw:Variant=JSON.parse_string(FileAccess.get_file_as_string(_own_path())) if FileAccess.file_exists(_own_path()) else []
	for i:int in OWN:
		if raw is Array and i<raw.size() and raw[i] is String and Color.html_is_valid(raw[i]):own_colours[i]=Color.html(raw[i])
		_dress(i)

func say(text:String)->void:says.text=text

func _on_change()->void:
	undo_button.disabled=not page.can_undo()
	redo_button.disabled=not page.can_redo()
	var about:=pages[0].about
	tag.text=str(about.get("name",""))
	if about.has("cm"):tag.text+="\n%d × %d cm"%[roundi(about.cm.x),roundi(about.cm.y)]
	works_button.chosen=about.has("does")
	copy_button.visible=page==pages[1] and page.shapes.is_empty() and not pages[0].shapes.is_empty()
	make_button.disabled=pages[0].shapes.is_empty()
	make_button.chosen=not make_button.disabled
	_mark.queue_redraw()
	_save_in=.6
	if not _reply.is_empty():_lay_down.call_deferred()

# ---- the AI ----

func _send()->void:
	if not _reply.is_empty():_lay_down(true)
	elif artist.waiting():
		artist.stop()
		_rest()
		noises.play("stop")
		say("Stopped. Nothing changed.")
	elif _wanted().is_empty():
		wish.grab_focus()
		send_button.jump()
		noises.play("empty")
		say("Type what you want drawn first.")
	elif not artist.able():say("No AI is connected. You can still draw.")
	elif artist.ask(_wanted(),page.shapes,pages[0].about,_at_rest()):
		_for=pages.find(page)
		noises.play("send")
		busy()

## The AI is at work: the arrow is a stop sign until it answers.
func busy()->void:
	offer_retry(false)
	if _for==-1:
		works.busy()
		return
	_pencil.visible=true
	send_button.poses=_stops
	send_button.tooltip_text="Stop"
	send_button.queue_redraw()

## The first drawing, when the AI is asked for the other one.
func _at_rest()->Array[Dictionary]:
	if page==pages[1]:return pages[0].shapes
	var none:Array[Dictionary]=[]
	return none

## The wish as typed. For the thing going off, what the AI said it would look like will do.
func _wanted()->String:
	var typed:=wish.text.strip_edges()
	return typed if not typed.is_empty() or page==pages[0] else str(pages[0].about.get("does",{}).get("looks",""))

func _rest()->void:
	works.rest()
	_pencil.visible=false
	send_button.poses=_arrows
	send_button.tooltip_text="Draw it"
	send_button.queue_redraw()

func _on_failure(words_:String)->void:
	_rest()
	_no_good(words_+" Nothing changed.")

## Every wish and drawing stays as it is. The next try is on its way, or the player decides.
func _no_good(words_:String,quiet:=false)->void:
	if artist.goes_on() and _again(false):return
	if not quiet:noises.play("fail")
	say(words_)
	works.note.text=words_
	offer_retry(artist.offers())

func _again(by_hand:=true)->bool:
	if not artist.again(pages[maxi(_for,0)].shapes,by_hand):return false
	if by_hand:noises.play("send")
	if _for>=0 and artist.only_works():_for=-2
	busy()
	return true

## The two words that follow a bad answer, on this page and on the one for what it does.
func retry_words(on:Control,at:Vector2)->Array[WORD]:
	var made:Array[WORD]=[WORD.new("Try again",Rect2(at,Vector2(58,14)),"Ask the AI once more and tell it what was wrong. One more request"),
		WORD.new("Show why",Rect2(at+Vector2(62,0),Vector2(56,14)),"What was wrong with the answer")]
	made[0].pressed.connect(func()->void:_again())
	made[1].pressed.connect(func()->void:
		noises.play("press")
		why_sheet.open(artist.wrong))
	for one:WORD in made:
		one.visible=false
		on.add_child(one)
	return made

func offer_retry(yes:bool)->void:
	why_sheet.hide()
	for one:WORD in choice+works.choice:one.visible=yes
	says.size.x=choice[0].position.x-says.position.x-4. if yes else SAYS
	works.note.size.x=works.choice[0].position.x-works.note.position.x-4. if yes else works.NOTE

func _on_answer(reply:Dictionary)->void:
	_rest()
	if _for==-1:
		works.answer(reply)
		return
	if _for==-2:
		pages[0].change([] as Array[Dictionary],PackedInt32Array(),{"does":reply.about.does})
		noises.play("arrive")
		wish.clear()
		_here_it_is(reply)
		return
	_reply=reply
	_lay_down()

## An answer never cuts into a stroke and never throws away steps one could still redo. Then it
## waits for the arrow.
func _lay_down(asked:=false)->void:
	if _reply.is_empty() or paper.drawing():return
	var to:=pages[_for]
	if to.can_redo() and not asked:
		say("Your drawing is ready. Press the arrow to lay it down.")
		send_button.jump()
		return
	var reply:=_reply
	_reply={}
	var about:Dictionary=reply.about
	# The name, the size and what it does belong to the thing, not to one of its drawings.
	if to==pages[1]:
		if about.has("does"):pages[0].change([] as Array[Dictionary],PackedInt32Array(),{"does":about.does})
		about={}
	if not to.change(reply.shapes,reply.remove,about):
		say("The page is full. Nothing changed.")
		return
	noises.play("arrive")
	if reply.has("trouble"):
		# The words stay in the line until what they ask for is there as well.
		_no_good("Here it is! "+artist.wrong.words,true)
		return
	wish.clear()
	_here_it_is(reply)

func _here_it_is(reply:Dictionary)->void:
	if not reply.about.get("does",{}).is_empty() and pages[1].shapes.is_empty():
		looks[1].chosen=false
		say("Here it is, and it does something! Press Goes off to draw that.")
	else:say("Here it is! Draw on it, or ask for a change.")

## The figment as an item could use it: its picture with nothing round it, and what it is.
func figment()->Dictionary:
	return {"picture":DRAWING.picture_of(pages[0].shapes),"off":DRAWING.picture_of(pages[1].shapes if not pages[1].shapes.is_empty() else pages[0].shapes),"about":pages[0].about.duplicate(true)}

# ---- from one screen to the other ----

func _second()->String:return _keep.get_basename()+"-off."+_keep.get_extension()
func _save()->bool:
	var good:=pages[0].save(_keep)
	return pages[1].save(_second()) and good

func show_draw(which:int)->void:
	noises.play("press")
	offer_retry(false)
	works.visible=false
	room.shut()
	_mix_done()
	page=pages[which]
	paper.turn(page)
	for i:int in 2:looks[i].chosen=i==which
	var named:=str(pages[0].about.get("name","it")).to_lower()
	var hint:=str(pages[0].about.get("does",{}).get("looks",""))
	_ghost=ImageTexture.create_from_image(DRAWING.picture_of(pages[0].shapes)) if which==1 and not pages[0].shapes.is_empty() else null
	wish.placeholder_text="What should I draw?" if which==0 else hint if not hint.is_empty() else "How does it look when it goes off?"
	if which==0:say("")
	elif hint.is_empty():say("Draw %s at the moment it goes off."%("it" if named=="it" else "the "+named))
	else:say("Draw it now: %s."%hint)
	_on_change()
	_save_in=-1. if _save_in<0. else _save_in
	_board.queue_redraw()

## There is a hand to put it in. The page says openly that this part of the game is still being tried out.
func offer()->void:
	make_button.visible=true
	var note:=_label(Rect2(372,50,84,11))
	note.text="experimental"
	note.modulate.a=.55

## One step out: from the mixer or another screen to the paper, from the paper back to the game.
func back()->void:
	if why_sheet.visible:why_sheet.hide()
	elif mixer.visible:_mix_done()
	elif works.visible or room.visible:show_draw(0)
	else:closed.emit()

func show_works()->void:
	noises.play("press")
	offer_retry(false)
	paper.lift()
	_mix_done()
	wish.release_focus()
	room.shut()
	works.open()

func show_try()->void:
	if pages[0].about.get("does",{}).is_empty():return
	noises.play("press")
	works.visible=false
	say("")
	room.open()

func _copy()->void:
	noises.play("redo")
	var more:Array[Dictionary]=[]
	for one:Dictionary in pages[0].shapes:
		var twin:=one.duplicate()
		twin.by="hand"
		more.append(twin)
	pages[1].change(more)
	say("Now change what is different when it goes off.")

## A new page for a new thing. Going off, only that drawing starts again.
func _fresh()->void:
	offer_retry(false)
	if page==pages[1]:
		page.clear()
		return
	_both=not pages[1].shapes.is_empty()
	pages[1].clear()
	page.clear()

func small_arrows()->Array:return _marks([Vector2(3,3),Vector2(8,6),Vector2(14,9),Vector2(8,12),Vector2(2,15)],false,Color("22b14c"),18)
func small_stops()->Array:return _marks([Vector2(4,4),Vector2(13,4),Vector2(14,13),Vector2(4,13)],true,Color("f0322f"),18)

class _Keys extends Node:
	var menu:Control
	func _unhandled_key_input(event:InputEvent)->void:
		if not event.is_pressed():return
		# A key held down undoes many steps. It sounds once.
		menu.noises.hush=event.is_echo()
		_take(event)
		menu.noises.hush=false
	func _take(event:InputEvent)->void:
		if event.is_action_pressed("ui_redo") or event.is_match(_key(KEY_Z,true)):menu._redo()
		elif event.is_match(_key(KEY_Z)):menu._undo()
		elif event.keycode==KEY_ESCAPE and not event.is_echo():
			menu.back()
		else:return
		get_viewport().set_input_as_handled()
	static func _key(code:Key,shift:=false)->InputEventKey:
		var made:=InputEventKey.new()
		made.keycode=code
		made.ctrl_pressed=true
		made.shift_pressed=shift
		return made
