extends Node3D
## The same physical keys answer touch, a grip, a mouse hit and the chromatic keyboard.
## A hand crossing several strings in one tick plucks them in travel order.
const OWNER := preload("res://player/desktop_action_owner.gd")
const GUARD := preload("res://world/food/banana_boxes.gd")
const KEYS := [KEY_A,KEY_W,KEY_S,KEY_E,KEY_D,KEY_F,KEY_T,KEY_G,KEY_Y,KEY_H,KEY_U,KEY_J,KEY_K]
const SCALE := [0,2,4,5,7,9,11]
const VOICES := 12
var ui: Node
var frame: Node3D
var harp := false
var keys := {}
var voices: Array[AudioStreamPlayer3D]=[]
var samples := {}
var held := {}
var touches := {}
var pressed := {}
var practice:RefCounted
var ensemble:RefCounted
var music_mode := false
var octave:=1
var which:=0
var strikes:=0
var unlock:=false
var label:Label
var next_check:=0.

func setup(body: Node3D, family: String, pieces: Array, inventory: Node) -> void:
	frame=body
	harp=family=="harp"
	for part: Dictionary in pieces:
		if not part.has("note"): continue
		var n:int=part.note
		keys[n]=part
	samples=load_notes(harp)
	set_process_input(false)
	bind_inventory(inventory)

# One sound every sixth semitone. Pitch shifts stay within a minor third.
static func load_notes(strings: bool) -> Dictionary:
	var notes:={}
	for note in range(48,73 if strings else 85,6):
		notes[note]=load("res://world/household/sounds/"+("harp" if strings else "piano")+str(note)+".res")
	return notes

func bind_inventory(inventory: Node) -> void:
	if music_mode and ui != inventory: cancel_desktop_activity()
	touches.clear()
	next_check = 0.
	ui = inventory
	set_physics_process(music_mode or (is_instance_valid(ui) and ui.get("_desktop") == false))

func play(note:int, speed:=1.) -> bool:
	if not keys.has(note):return false
	var p:Dictionary=keys[note]
	if not is_instance_valid(p.node):return false
	var sample:=clampi(6*roundi(note/6.),48,72 if harp else 84)
	var stream:AudioStream=samples[sample]
	if not stream:return false
	var volume:=clampf(speed,.286,1.18)
	var voice:AudioStreamPlayer3D
	if voices.size()<VOICES:
		voice=AudioStreamPlayer3D.new()
		voice.bus="SFX" if AudioServer.get_bus_index("SFX")>=0 else "Master"
		voice.max_distance=15.
		voice.unit_size=2.3
		voice.attenuation_filter_cutoff_hz=11800.
		voices.append(voice)
		add_child(voice)
	else:
		voice=voices[which]
		which=(which+1)%voices.size()
		voice.stop()
	voice.stream=stream
	voice.volume_db=-14.2+linear_to_db(volume)
	voice.pitch_scale=pow(2.,(note-sample)/12.)
	voice.position=Vector3.ZERO
	voice.play()
	if is_instance_valid(frame) and frame.is_inside_tree() and p.node.is_inside_tree():
		preload("res://world/ai/awareness_events/audible.gd").publish(frame,"music",p.node.global_position+Vector3.UP*.09)
	press(p,note)
	strikes+=1
	return true

func press(p:Dictionary,note:int) -> void:
	var mesh:MeshInstance3D=p.node
	if pressed.has(note) and pressed[note].is_valid():pressed[note].kill()
	var t:=create_tween()
	pressed[note]=t
	var rest:Transform3D=p.rest
	var pos:Vector3=rest.origin
	mesh.set_instance_shader_parameter("flash",1.0)
	var dir:=Vector3.RIGHT if harp else Vector3.DOWN
	var offset:=.014 if harp else .022
	t.tween_property(mesh,"position",pos+dir*offset,.021)
	if harp:
		t.tween_property(mesh,"position",pos-dir*.009,.034)
		t.tween_property(mesh,"position",pos+dir*.006,.036)
	t.tween_property(mesh,"position",pos,.092)
	t.tween_callback(func()->void:
		if is_instance_valid(mesh):mesh.set_instance_shader_parameter("flash",.0)
		pressed.erase(note))

func note_at(pos:Vector3,strict:bool) -> int:
	var nearest:=-1
	var best:=INF
	for note:int in keys:
		var q:Dictionary=keys[note]
		var delta:Vector3=pos-Vector3(q.rest.origin)
		if harp:
			if strict and (absf(delta.x)>.027 or absf(delta.z)>.054 or delta.y<.015 or delta.y>float(q.length)+.032):continue
			var gap:=absf(delta.x)
			if gap<best:nearest=note;best=gap
		else:
			var extent: Array=q.extent
			var length:float=extent[1]
			if strict and (absf(delta.x)>float(extent[0])*.529 or delta.z<-.033 or delta.z>length+.012 or delta.y<-.043 or delta.y>.063):continue
			var black:bool=q.black
			if black and delta.z>length:continue
			var score:=absf(delta.x)+(0. if black else .017)
			if score<best:best=score;nearest=note
	return nearest

func _physics_process(delta:float) -> void:
	if not is_instance_valid(ui) or not is_instance_valid(ui.player_body):
		if music_mode: cancel_desktop_activity()
		touches.clear()
		return
	if not music_mode:
		next_check-=delta
		if next_check>0.:return
		if ui._desktop or not is_instance_valid(ui.camera) or frame.global_position.distance_squared_to(ui.camera.global_position)>8.42:
			next_check=.169
			touches.clear()
			return
		if not GUARD.allowed(ui):
			touches.clear()
			return
		for side:String in ["left","right"]:
			var hand:Dictionary=ui.hand_sample(side)
			var at:Vector3=hand.get("tip",Vector3.INF)
			if not hand.get("active",false) or not at.is_finite() or ui.hand_busy(side):
				touches.erase(side)
				continue
			if touch(side,frame.to_local(at)):ui._haptic(side)
	elif not is_instance_valid(ui.camera) or not is_instance_valid(frame) or frame.global_position.distance_squared_to(ui.camera.global_position)>10.24 or OWNER.current(ui)!=self:
		cancel_desktop_activity()

func _strike(note:int,velocity:=1.)->bool:
	if is_instance_valid(ensemble) and keys.has(note):ensemble.stop()
	if not play(note,velocity):return false
	if is_instance_valid(practice):practice.answer(note)
	return true


func touch(side:String,pos:Vector3)->bool:
	if not pos.is_finite():
		touches.erase(side)
		return false
	var previous:Dictionary=touches.get(side,{})
	var start:Vector3=previous.get("position",pos)
	var note:=note_at(pos,true)
	touches[side]={"position":pos,"note":note}
	if previous.is_empty() or start.distance_to(pos)>.38:return false
	var old:int=previous.note
	if harp and absf(pos.x-start.x)>.036 and absf(pos.z)<.075 and absf(start.z)<.075:
		var used:=false
		var idx:Array=keys.keys()
		idx.sort()
		if pos.x<start.x:idx.reverse()
		for n:int in idx:
			if n==old:continue
			var part:Dictionary=keys[n]
			var p:Vector3=part.rest.origin
			var t:float=(p.x-start.x)/(pos.x-start.x)
			if t<0. or t>1.:continue
			var q:=start.lerp(pos,t)
			if q.y>=p.y-.01 and q.y<=p.y+float(part.length) and absf(q.z-p.z)<.051:used=_strike(n,.78) or used
		return used
	if note<0 or note==old:return false
	if not harp and start.y<pos.y and old==-1:return false
	return _strike(note,clampf(.58+pos.distance_to(start)*6.,.52,1.))

func use(controller:Node,side:String,point:Vector3)->bool:
	if ui != controller: bind_inventory(controller)
	var n:=note_at(frame.to_local(point),false)
	if n>=0:
		# Choosing desktop focus may land on a key. Start scoring
		# only when actually playing. VR grips are direct strikes.
		if side=="desktop" and not music_mode:
			if is_instance_valid(ensemble):ensemble.stop()
			play(n,.84)
		else:_strike(n,.84)
	if side!="desktop":return n>=0
	if music_mode:return true
	if not is_instance_valid(ui) or not is_instance_valid(ui.player_body) or not OWNER.claim(ui,self):return false
	if is_instance_valid(ensemble):ensemble.stop()
	music_mode=true
	unlock=not ui.player_body.controls_locked
	ui.player_body.controls_locked=true
	label=Label.new()
	var overlay:=CanvasLayer.new()
	overlay.layer=73
	overlay.name="Keys"
	add_child(overlay)
	overlay.add_child(label)
	label.mouse_filter=Control.MOUSE_FILTER_IGNORE
	# The hotbar occupies the last 86 px and its feedback uses
	# another 40. Grow upward when a small window wraps a phrase.
	label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	label.offset_left=12
	label.offset_right=-12
	label.offset_top=-211
	label.offset_bottom=-138
	label.grow_vertical=Control.GROW_DIRECTION_BEGIN
	label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size",18)
	label.add_theme_constant_override("outline_size",4)
	label.add_theme_color_override("font_outline_color",Color("36264b"))
	label.add_theme_color_override("font_color",Color("ffeabd"))
	_guide()
	set_physics_process(true)
	set_process_input(true)
	return true

func _guide() -> void:
	if not is_instance_valid(label):return
	var scale:="A S D F G H J K" if harp else "A S D F G H J K    •    W E T Y U   sharps"
	label.text=scale+"       Z / X   octave "+str(3+octave)+"       Esc   leave"
	if is_instance_valid(practice):label.text=practice.guide(true)+"\n"+label.text

func key(code:int,down:bool) -> bool:
	if code==KEY_ESCAPE:
		if down:cancel_desktop_activity()
		return true
	if code in [KEY_X,KEY_Z]:
		if down:
			octave=clampi(octave+(1 if code==KEY_X else -1),0,1 if harp else 2)
			_guide()
		return true
	var index:=KEYS.find(code)
	if index<0:return false
	if not down:
		held.erase(code)
		return true
	if held.has(code):return true
	var note:=48+12*octave+index
	held[code]=note
	_strike(note)
	return true

func _input(event:InputEvent) -> void:
	if not music_mode:return
	if event is InputEventKey:
		var code:int=event.physical_keycode if event.physical_keycode else event.keycode
		if not event.echo:key(code,event.pressed)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_RIGHT:
		cancel_desktop_activity()
		get_viewport().set_input_as_handled()

func cancel_desktop_activity()->void:
	if not music_mode:return
	music_mode=false
	if is_instance_valid(practice):practice.finish()
	held.clear()
	OWNER.release(ui,self)
	if unlock and is_instance_valid(ui) and is_instance_valid(ui.player_body):ui.player_body.controls_locked=false
	if is_instance_valid(label):label.get_parent().queue_free()
	label=null
	set_physics_process(is_instance_valid(ui) and ui.get("_desktop") == false)
	set_process_input(false)

func _exit_tree() -> void:
	if is_instance_valid(ensemble):ensemble.stop()
	if is_instance_valid(practice):practice.finish()
	cancel_desktop_activity()

