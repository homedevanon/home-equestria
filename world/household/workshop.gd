extends RefCounted
## Repeatable household mechanisms. Their durable values live on the address,
## detached from the streamed visuals. No timers run in an unloaded house.
const MOTION:=preload("res://world/household/motion.gd")
const DISPLAY:=preload("res://world/household/display.gd")
const RECITAL:=preload("res://world/household/recital.gd")
const AUDIO:=preload("res://world/audio/interaction_sounds.gd")
const FABRIC:=[Color.TRANSPARENT,Color("c54b74"),Color("63c5c3"),Color("fbab54"),Color("7784ca"),Color("76be83"),Color("c389c9")]
const NAMES:=["Original","Rose","Kingfisher","Marigold","Wisteria","Pear leaf","Lilac"]
const WASHES:=["plant","trellis"]
const DYES:=["dye","barrel","cut","patterns","linen_press","rug","pigment","wash_brush","picture"]
const LEAVES:=["journal","notes","puzzlebook","sketch","night_chart"]
const PATTERN:=[2,0,1,2,2,0,2,1,0]
const BLOCK:=0x155
const PAINT:="res://world/household/paper.gd"
const TONES:=[Color("f87576"),Color("ff9862"),Color("ffdf71"),Color("7ad971"),Color("5ce3da"),Color("7596e7"),Color("c38af3")]

static func installed(room:Node3D,key:String)->void:
	var kind:String=room.rows[key].action
	var state:Dictionary=room.state
	if kind in DYES and int(state.get("$"+key,0))>0:_dye(room,key,int(state["$"+key]))
	if kind=="picture" and state.has("@"+key):DISPLAY.print_on_wall(room,key)
	if kind=="puzzle":_puzzle_pose(room,key,false)
	if kind in ["ground_lens","optical","prism"]:_optics(room,key,false)
	if kind in WASHES and int(state.get("water/"+key,-1))==room.day():_grow(room,key,false)

static func _dye(room:Node3D,key:String,index:int)->void:
	var color:Color=FABRIC[posmod(index,FABRIC.size())]
	for p:Dictionary in room.parts[key]:
		p.node.set_instance_shader_parameter("dye",color)

static func _step(r:Node3D,key:String)->int:
	var index:=posmod(int(r.state.get("$"+key,0))+1,FABRIC.size())
	r.state["$"+key]=index
	_dye(r,key,index)
	return index

static func _grow(room:Node3D,key:String,live:bool)->void:
	var watered:bool=int(room.state.get("water/"+key,-1))==room.day()
	for p:Dictionary in room.parts[key]:
		if p.get("action")!="leaves":continue
		p.node.set_instance_shader_parameter("highlight",.173 if watered else .0)
		var amount:=1. if not watered else (1.105 if room.rows[key].has("fixture") else 1.025)
		MOTION.play(p.node,MOTION.pose(p.rest,Vector3.ZERO,Vector3.UP,0.,Vector3(1.,amount,1.)),.818 if live else 0.)

static func _plant(r:Node3D,key:String)->void:
	var now:int=r.day()
	if int(r.state.get("water/"+key,-1))==now:
		r.notice(key,"Watered today.")
		return
	r.state["water/"+key]=now
	_grow(r,key,true)
	var bed:StaticBody3D=r.items[key]
	MOTION.water(bed,true)
	bed.create_tween().tween_interval(.858).finished.connect(func()->void:
		if is_instance_valid(bed):MOTION.water(bed,false))
	if r.rows[key].action=="trellis" and r.rows[key].get("crop")=="apricot":
		r._inventory(key,"food:apricot","Apricot")
	elif r.state.has("#sown") and int(r.state["#sown"])<now:
		if r._inventory(key,"food:spices","Culinary herbs"):r.state.erase("#sown")
	else:r.notice(key,"The leaves perk up.")

static func _fold(r:Node3D,key:String)->void:
	var kind:String=r.rows[key].action
	var index:=_step(r,key)
	var body:Node3D=r.items[key]
	match kind:
		"rug":
			var chosen:=int(r.state.get("#dye",0))
			if chosen>0 and int(r.state.get("#applied/"+key,0))!=chosen:
				index=chosen
				r.state["$"+key]=index
				r.state["#applied/"+key]=index
				_dye(r,key,index)
		"dye","barrel","patterns","pigment":
			r.state["#dye"]=index
			for other:String in r.rows:
				if r.rows[other].action in ["dye","barrel","patterns","cut","linen_press","wash_brush","pigment"]:
					r.state["$"+other]=index
					_dye(r,other,index)
		"cut","linen_press":
			MOTION.parts(r.parts[key],r._toggle(key),true,"swatch")
		"wash_brush":
			r.state["#dye"]=0
			r.state["$"+key]=0
			MOTION.water(body,true)
			body.create_tween().tween_interval(.767).finished.connect(func()->void:
				if is_instance_valid(body):
					MOTION.water(body,false)
					_dye(r,key,0))
			r.notice(key,"The brush is clean.")
			return
	for p:Dictionary in r.parts[key]:
		if p.get("action")=="vat":
			p.node.create_tween().tween_property(p.node,"rotation:y",TAU,.855).as_relative()
		elif p.get("action")=="pages":
			var item:Node3D=p.node
			var t:=item.create_tween()
			t.tween_property(item,"transform",MOTION.pose(p.rest,Vector3.UP*.017,Vector3.RIGHT,.145),.166)
			t.tween_property(item,"transform",p.rest,.22)
	AUDIO.play_at(body,"page" if kind=="patterns" else "stow")
	r.notice(key,"Pattern  ·  "+NAMES[index] if kind=="patterns" else NAMES[index])

static func _puzzle_pose(r:Node3D,key:String,live:bool)->void:
	var data:=int(r.state.get("bits/"+key,BLOCK))
	for p:Dictionary in r.parts[key]:
		if p.get("action")!="tile":continue
		var i:=int(p.tile)
		var flipped:bool=(data & (1<<i))!=0
		var delta:=Vector3(.0,.006 if flipped else .0,.0)
		# A half turn keeps the rectangular inlay in its own socket.
		var to:=MOTION.pose(p.rest,delta,Vector3.UP,(PI if flipped else .0))
		var m:MeshInstance3D=p.node
		if live and not m.transform.is_equal_approx(to):
			var t:=m.create_tween()
			t.tween_property(m,"transform",MOTION.pose(m.transform,Vector3.UP*.059,Vector3.UP,0.,Vector3(.6,1.,.61)),.093)
			t.tween_property(m,"transform",MOTION.pose(to,Vector3.UP*.059,Vector3.UP,.0,Vector3(.6,1.,.61)),.231)
			t.tween_property(m,"transform",to,.104)
		else:m.transform=to
		m.set_instance_shader_parameter("highlight",.423 if not data else .0)

static func _puzzle(r:Node3D,key:String,point:Vector3)->void:
	var node:Node3D=r.items[key]
	var p:=node.to_local(point)
	var ix:=clampi(roundi(p.x/.153)+1,0,2)
	var iy:=clampi(roundi(-p.z/.117)+1,0,2)
	var i:=ix+3*iy
	var now:=Time.get_ticks_msec()
	if now<int(r.flash.get(key,0)):return
	r.flash[key]=now+446
	var data:=int(r.state.get("bits/"+key,BLOCK))
	if data==0:
		if i!=4:
			r.notice(key,"Lift the centre to start again.")
			return
		data=BLOCK
	else:data^=(1<<i)
	r.state["bits/"+key]=data
	_puzzle_pose(r,key,true)
	if data:
		AUDIO.play_at(node,"cover")
		r.notice(key,"Turn the tiles to join the branches.")
	else:
		r.notice(key,"The pear tree is whole again.")
		var t:=node.create_tween()
		for note in [60,64,67,72]:
			t.tween_callback(RECITAL.bell.bind(node,note,-16.))
			t.tween_interval(.143)

static func _optics(r:Node3D,key:String,live:bool)->void:
	var kind:String=r.rows[key].action
	var angle:=int(r.state.get("#angle",0))
	var shine:=int(r.state.get("#polish",0))
	var hue:Color=TONES[posmod(angle,TONES.size())]
	for p:Dictionary in r.parts[key]:
		if p.get("action")!="prism":continue
		var to:=MOTION.pose(p.rest,Vector3.ZERO,Vector3.UP,angle*TAU/7.)
		MOTION.play(p.node,to,.497 if live else 0.)
		p.node.set_instance_shader_parameter("dye",hue)
		p.node.set_instance_shader_parameter("highlight",.211*shine)
	if kind=="ground_lens":return
	var source:Node3D=r.items[key]
	var beam:=source.get_node_or_null("Beam") as SpotLight3D
	if not beam and DisplayServer.get_name()!="headless":
		beam=SpotLight3D.new()
		beam.name="Beam"
		beam.spot_angle=11.
		beam.spot_range=3.59
		beam.position=Vector3(float(r.rows[key].width)*.16,.805,.074)
		source.add_child(beam)
	if beam:
		beam.light_color=hue
		beam.light_energy=.618+float(shine)*.967
		beam.rotation=Vector3(-.238,-.402*(angle-3.),0.)
		beam.visible=shine>0 or r.state.has("#angle")

static func adjust_glass(r:Node3D,key:String,notify:=true)->void:
	var kind:String=r.rows[key].action
	if kind=="ground_lens":
		r.state["#polish"]=mini(3,int(r.state.get("#polish",0))+1)
		if notify:r.notice(key,["","Coarse polish","Fine polish","Lens clear"][int(r.state["#polish"])])
	else:
		r.state["#angle"]=posmod(int(r.state.get("#angle",0))+1,7)
		if notify:r.notice(key,["Red","Amber","Gold","Green","Blue-green","Blue","Violet"][int(r.state["#angle"])])
	AUDIO.play_at(r.items[key],"select")
	for other:String in r.rows:
		if r.rows[other].action in ["ground_lens","optical","prism"]:_optics(r,other,true)

static func use_fitting(r:Node3D,key:String,ui:Node,side:String,point:Vector3)->bool:
	var action:String=r.rows[key].action
	var body:Node3D=r.items[key]
	if action in WASHES:_plant(r,key)
	elif action=="picture":
		if DISPLAY.owned_prints(ui).is_empty():_fold(r,key)
		else:DISPLAY.print_on_wall(r,key,true)
	elif action in DYES:_fold(r,key)
	elif action in ["prism","ground_lens","optical"]:adjust_glass(r,key)
	elif action in LEAVES:
		return bool(load(PAINT).open(ui,body,r,key))
	else:
		match action:
			"round","tea","table","vent","blanket_chest":
				MOTION.parts(r.parts[key],r._toggle(key))
				AUDIO.play_at(body,"cover")
			"seed":
				if r.state.has("#sown"):r.notice(key,"Water your plants tomorrow to gather herbs.")
				else:
					r.state["#sown"]=r.day()
					MOTION.parts(r.parts[key],true,true,"swatch")
					AUDIO.play_at(body,"stow")
					r.notice(key,"Herbs sown. Water them tomorrow.")
			"bookcase","book_bins":return DISPLAY.book(r,key,ui,side)
			"pot_shelf":return DISPLAY.show_vase(r,key,ui)
			"score","music":RECITAL.play(r,key)
			"rain_chain":RECITAL.ring(r,key,point)
			"puzzle":_puzzle(r,key,point)
			_:return false
	return true

