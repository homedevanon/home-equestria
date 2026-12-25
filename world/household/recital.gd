extends RefCounted
## The practice book and the instruments play the same individual notes.
const MUSIC := preload("res://world/household/instrument.gd")
const LESSON:=[60,64,67,72,71,69,67,64,65,69,76,72,67,64,60]
const SONG:=[48,55,60,62,64,67,69,67,64,60,59,55,57,60,64,72]
const NOTES:=[55,60,64,67,69,72,69,67,64,60,57,55]
const MOVE:=preload("res://world/household/motion.gd")

static func play(r:Node3D,key:String)->void:
	if r.rows[key].has("lesson"):
		preload("res://world/household/echo_lesson.gd").new().offer(r,key)
		return
	var desk:Node3D=r.items[key]
	var name:="Rehearsal"
	if desk.has_meta(name):
		var last:Tween=desk.get_meta(name)
		if last!=null and last.is_valid():
			last.kill()
			desk.remove_meta(name)
			r.notice(key,"Rest.")
			return
	var score:Node3D
	var distance:=1.e6
	for k:String in r.instruments:
		var near:float=desk.global_position.distance_to(r.items[k].global_position)
		if near<distance:
			distance=near
			score=r.instruments[k]
	if not is_instance_valid(score):return
	var tune:=SONG if score.harp else LESSON
	var t:=desk.create_tween()
	desk.set_meta(name,t)
	for i in tune.size():
		var midi:int=tune[i]
		t.tween_callback(Callable(score,"play").bind(midi,.81 if i%4==0 else .58))
		if i%4==0 and midi>=60:
			t.tween_callback(Callable(score,"play").bind(midi-12,.379))
		t.tween_interval(.329 if i%4==3 else .209)
	t.tween_callback(func()->void:desk.remove_meta(name))
	r.notice(key,"Glass bells" if score.harp else "A lesson in C")

static func bell(at:Node3D,note:int,gain:float)->void:
	var v:=AudioStreamPlayer3D.new()
	var sample:=clampi(6*roundi(note/6.),48,72)
	v.stream=load("res://world/household/sounds/harp%d.res"%sample)
	v.volume_db=gain
	v.max_distance=12.
	v.pitch_scale=pow(2.,(note-sample)/12.)
	if AudioServer.get_bus_index("SFX")>=0:v.bus="SFX"
	at.add_child(v)
	v.finished.connect(v.queue_free)
	v.play()

static func ring(r:Node3D,key:String,point:Vector3)->void:
	var body:Node3D=r.items[key]
	if Time.get_ticks_msec()<int(r.flash.get(key,0)):return
	r.flash[key]=Time.get_ticks_msec()+265
	for p:Dictionary in r.parts[key]:
		if p.get("action")!="bell":continue
		var m:Node3D=p.node
		var rest:Transform3D=p.rest
		var old:Tween=m.get_meta("swing") if m.has_meta("swing") else null
		if old and old.is_valid():old.kill()
		var q:=m.create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		m.set_meta("swing",q)
		for i in 6:
			var angle:float=.082*pow(-.631,i)
			q.tween_property(m,"transform",MOVE.pose(rest,Vector3.ZERO,Vector3.FORWARD,angle),.182)
		q.tween_property(m,"transform",rest,.16)
	var j:=clampi(floori((body.to_local(point).y+.68)*3.18),0,7)
	var t:=body.create_tween()
	for i in range(3):
		var offset:=5 if key.ends_with("east") else 0
		t.tween_callback(bell.bind(body,int(NOTES[j+i])+offset,-18.-i*3.))
		t.tween_interval(.128)

