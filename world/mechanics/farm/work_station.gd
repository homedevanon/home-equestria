extends Node3D
## Only the three real fence spans and plants answer the shared desktop/XR
## station router. A free hand at the wood, tool or soil is a complete action.
const HELD := preload("res://world/mechanics/stations/held_items.gd")
const RULES := preload("res://world/mechanics/farm/growing.gd")
const SOUND := preload("res://world/audio/interaction_sounds.gd")
var yard: Node3D
var kind := ""
var index := 0
var beam: Node3D
var pin: Node3D
var hammer: Node3D
var hanging := Vector3.ZERO
var length := 0.
var soil: MeshInstance3D
var stem: MeshInstance3D
var _motion: Tween
var jack: Node3D
var fork: Node3D
var lever: Node3D
var pedal: Node3D
var _idle := Vector3.ZERO
var _contact: Tween
var _stage := -1
var _locked := false
var _worker := ""
var _tool := preload("res://world/mechanics/farm/tool_use.gd").new()


func _part(part: String, at := Vector3.ZERO, parent: Node = self) -> MeshInstance3D:
	var obj := MeshInstance3D.new()
	obj.name = part
	obj.mesh = yard.meshes[part]
	obj.position = at
	if part != "Rail":
		obj.visibility_range_end = 65.
		obj.visibility_range_end_margin = 6.
	parent.add_child(obj)
	return obj


func _solid(size: Vector3, at: Vector3) -> void:
	var body := StaticBody3D.new()
	body.name = "Stand"
	body.collision_mask = 0
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	body.position = at
	add_child(body)


func build(part: String, number: int, span := 0.) -> void:
	kind = part
	index = number
	add_to_group("mechanics_station_nodes")
	match kind:
		"rail":
			length = span
			beam = Node3D.new()
			add_child(beam)
			beam.position.x = -.5 * length
			var bar := _part("Rail",Vector3.RIGHT*length*.5,beam)
			bar.scale.x = length/2.5
			pin = _part("Pin",Vector3(length-.028,0,.116),beam)
			var hook := Vector3(length*.5-.01,-.163,-.029)
			_part("Hook",hook)
			hanging = hook + Vector3(0,-.273,.049)
			hammer = _part("Hammer",hanging)
			# The hoof presses a low lever. The metal ram lifts the beam.
			jack = _part("Jack",Vector3(.436,-.255,.04))
			var ground: Vector3 = yard.farm._ground(jack.global_position+global_basis.z*.12)
			if ground.is_finite(): jack.position.y = to_local(ground).y+.636
			fork = _part("Fork",Vector3(.436,0,.04))
			lever = _part("Lever")
			pedal = _part("Pedal")
			_idle = jack.position+Vector3(.0,-.374,.49)
			_push(_idle)
		"plant":
			_part("Box")
			_solid(Vector3(.83,.30,.81),Vector3(0,.128,0))
			soil = _part("Earth")
			stem = _part("Shoot",Vector3.UP*.277)
			stem.name = "Growth"
		"pump":
			_part("Pump")
			_solid(Vector3(.46,.62,.46),Vector3(-.12,.24,0))
			_solid(Vector3(1.,.1,.46),Vector3(0,.545,0))
			_solid(Vector3(.19,.45,.19),Vector3(-.16,.775,0))
			yard.can = _part("Can",Vector3(.275,.595,0))
			yard.shower = _part("Shower")
			yard.shower.hide()


func _push(to: Vector3) -> void:
	var start := jack.position + Vector3(0,-.444,.141)
	var end := to-Vector3.UP*.02
	var d := end-start
	if not d.is_finite() or d.z <= .05: return
	pedal.position = to
	lever.transform = Transform3D(Basis.looking_at(-d,Vector3.UP)*Basis.from_scale(Vector3(1,1,d.length())),start)


## The horse's own production gesture owns the bones. Adjust the loose
## pedal to the actual supported foot while it rises and settles.
func hoof_point() -> Vector3:
	if _worker.is_empty() or not is_instance_valid(yard) or not is_instance_valid(yard.service): return Vector3.INF
	var actor: Node3D = yard.service.actor(_worker)
	if actor == null or actor.get("profile") == null: return Vector3.INF
	var hold: Variant = actor.get("hoof_hold")
	if not is_instance_valid(hold) or not hold.has_method("globals") or not hold.active() or hold.gesture_left <= 0.: return Vector3.INF
	var leg: Dictionary = actor.profile.legs[hold.leg_index]
	var foot: Transform3D = hold.globals()[leg.end]
	return to_local(foot.origin)


func _press_hoof(_t: float) -> void:
	var at := hoof_point()
	if not at.is_finite() or at.z < .26 or at.z > 1.04 or absf(at.x-.436)>.65: return
	_push(at-Vector3.UP*.042)


func _rest() -> void:
	if _contact != null: _contact.kill()
	_push(_idle)


func _exit_tree() -> void:
	_tool.clear()


func reset() -> void:
	_tool.clear()
	if _motion != null: _motion.kill()
	_stage = -1
	_locked = false
	_worker = ""
	if kind == "rail":
		_rest()
		hammer.position = hanging
		hammer.rotation = Vector3.ZERO


func show_state(row: Dictionary, instant: bool) -> void:
	if instant: reset()
	if kind == "plant":
		stem.mesh = yard.meshes[RULES.growth(row,index)]
		soil.mesh = yard.meshes["Wet" if row.wet[index] else "Earth"]
		return
	if kind != "rail" or _locked: return
	var stage := int(row.rails[index])
	if stage == RULES.LOOSE and not _worker.is_empty(): stage = RULES.READY
	if _stage == stage: return
	_stage = stage
	pin.position.z = .051 if stage == RULES.GOOD else .119
	for obj: Node3D in [jack,fork,pedal,lever]:
		obj.visible = stage != RULES.GOOD
	if stage == RULES.GOOD: _rest()
	var tilt := -.136 if stage == RULES.LOOSE else 0.
	if _motion != null: _motion.kill()
	var lift := tan(tilt)*(jack.position.x+length*.5)
	if instant:
		beam.rotation.z = tilt
		fork.position.y = lift
	else:
		_motion = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
		_motion.tween_property(beam,"rotation:z",tilt,.36)
		_motion.parallel().tween_property(fork,"position:y",lift,.36)


func after_lift(then: Callable) -> void:
	if _motion != null and _motion.is_running(): _motion.tween_callback(then)


func support(id: String) -> void:
	_worker = id
	_rest()
	if not id.is_empty():
		_contact = create_tween()
		_contact.tween_method(_press_hoof,0.,1.,1.1)
	show_state(yard.state(),false)


func supported() -> String:
	return _worker


func busy() -> bool:
	return _locked


func _impact() -> void:
	SOUND.play_at(self,"impact",pin.global_position)


func drive(who: String) -> void:
	if _locked: return
	_locked = true
	_tool.show(yard,hammer,Vector3.ZERO,who,1.62)
	if _motion != null: _motion.kill()
	_motion = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	_motion.tween_property(beam,"rotation:z",0.,.18)
	_motion.parallel().tween_property(fork,"position:y",0.,.18)
	var contact := Vector3(length*.5-.028,-.275,.225)
	_motion.tween_property(hammer,"position",contact+Vector3(0,.094,.21),.4)
	_motion.parallel().tween_property(hammer,"rotation:x",.69,.34)
	for i in 2:
		contact.z -= .034
		_motion.tween_property(hammer,"position",contact,.13).set_ease(Tween.EASE_IN)
		_motion.parallel().tween_property(hammer,"rotation:x",0.,.13).set_ease(Tween.EASE_IN)
		_motion.parallel().tween_property(pin,"position:z",contact.z-.106,.038).set_delay(.092)
		_motion.tween_callback(_impact)
		_motion.tween_property(hammer,"rotation:x",.66,.21)
		_motion.parallel().tween_property(hammer,"position",contact+Vector3(0,.05,.12),.21)
	_motion.tween_callback(yard.finish.bind(index,who,self))
	_motion.tween_property(hammer,"position",hanging,.39)
	_motion.parallel().tween_property(hammer,"rotation",Vector3.ZERO,.39)
	_motion.tween_callback(_hung)


func _hung() -> void:
	_tool.clear()
	_locked = false
	_worker = ""
	_stage = -1
	show_state(yard.state(),false)


func focus_point() -> Vector3:
	match kind:
		"rail": return beam.to_global(Vector3(length*.53,0,.026))
		"pump": return to_global(Vector3(.19,.724,0))
	return to_global(Vector3.UP*.37)


func _hit(ui: Node, side: String, point: Vector3, radius: float) -> bool:
	if side == "desktop": return HELD.looking_at(ui,point,radius,2.85)
	var at := HELD.point(ui,side)
	return at.is_finite() and at.distance_squared_to(point) <= pow(radius+.095,2.)


## One station can expose several independently visible objects.
## No item inside a closed cupboard or hidden in the scene is returned.
func station_entries(actor:String)->Array:
	if _locked or not is_instance_valid(yard) or not yard.playable():return []
	var row:Dictionary=yard.state()
	var front:Vector3=yard.stance(self)
	if kind=="plant":
		var thirsty:=RULES.needs_water(row,index)
		var weather:Variant=yard.rain_observed()
		var facts:={"type":RULES.NAMES[index].to_lower(),"owner":"community","wet":row.wet[index],
			"ready":row.progress[index]>=RULES.RIPE,"thirsty":thirsty,"state":RULES.growth(row,index).to_lower()}
		if weather is bool:facts.raining=weather
		return [{"key":"bed_"+str(index),"kind":"plant","front":front,"point":focus_point(),"facts":facts,
			"choices":[{"action":"water","mode":"local","with":"watering_can","available":thirsty and weather==false}]}]
	if kind!="pump":return []
	var ready:=RULES.source_ready(row)
	var output:=[{"key":"pump","kind":"water_source","front":front,"point":focus_point(),
		"facts":{"owner":"community","type":"pump","available":ready,"state":"working" if ready else "dry"},"choices":[]}]
	if not is_instance_valid(yard.can) or not yard.can.is_visible_in_tree():return output
	var own:bool=actor!="" and actor==yard.borrower
	var open:bool=yard.can_lend() and yard.borrower==""
	var amount:=int(row.get("water_left",RULES.DOSES))
	output.append({"key":"can","kind":"watering_can","node":yard.can,"front":front,"point":yard.can.global_position+Vector3.UP*.17,
		"facts":{"owner":"community","type":"watering_can","held":own,"available":open,"empty":amount==0,"count":amount,"capacity":RULES.DOSES},
		"choices":[{"action":"borrow","mode":"local","available":open},
			{"action":"fill","mode":"local","available":own and amount<RULES.DOSES and ready,"with":"water_source"},
			{"action":"return_tool","mode":"local","available":own}]})
	return output


func station_hint(ui: Node, side: String) -> Dictionary:
	if _locked or not is_instance_valid(yard) or not yard.playable(): return {}
	if ui.has_method("hand_busy") and ui.hand_busy(side): return {}
	var row: Dictionary = yard.state()
	var point := focus_point()
	var outline: Node3D
	var text := ""
	var how := "Click" if side == "desktop" else "Grip"
	match kind:
		"rail":
			if row.rails[index] == RULES.GOOD: return {}
			if not _hit(ui,side,hammer.global_position+global_basis.y*.185,.23) and not _hit(ui,side,pedal.global_position,.16):
				var aimed := false
				for i in 9:
					point = beam.to_global(Vector3((float(i)+.5)*length/9.,0,.036))
					if _hit(ui,side,point,.19):
						aimed = true
						break
				if not aimed: return {}
			else: point = hammer.global_position+global_basis.y*.15
			var loose: bool = row.rails[index] == RULES.LOOSE and _worker.is_empty()
			text = how+(" · Lift the loose rail" if loose else " · Hammer the pin home")
			outline = beam if loose else hammer
		"plant":
			if not _hit(ui,side,point,.366) and not _hit(ui,side,point+Vector3.UP*.27,.246): return {}
			outline = stem
			var plant: String = RULES.NAMES[index]
			if row.progress[index] >= RULES.RIPE: text = how+" · Pick a "+plant.to_lower()+" posy"
			elif row.frost: text = plant+" · Resting until spring"
			elif row.wet[index]:
				text = plant+" · Watered today"
				if row.progress[index]+RULES.watered_growth(row,index)>=RULES.RIPE:text+=" · Blooms tomorrow"
			elif yard.pouring() or yard.borrower!="" or not yard.can_lend():return {}
			elif int(row.get("water_left",RULES.DOSES))==0 and not RULES.source_ready(row):text="The pump is dry"
			else: text = how+" · Water the "+plant.to_lower()
		"pump":
			if yard.pouring() or yard.borrower!="" or not yard.can_lend() or not _hit(ui,side,point,.43): return {}
			outline = yard.can
			if row.frost: text = "The beds are resting until spring"
			elif int(row.get("water_left",RULES.DOSES))==0 and not RULES.source_ready(row):text="The pump is dry"
			elif yard.thirsty() < 0: text = "The flowers have enough water"
			else: text = how+" · Water the next plant"
	if text.is_empty(): return {}
	return {"target":self,"point":point+Vector3.UP*.22,"text":text,"outline":outline}


func station_use(ui: Node, side: String, down: bool) -> bool:
	if not down: return true
	if station_hint(ui,side).is_empty():return false
	match kind:
		"rail": yard.mend(index)
		"plant":
			if yard.state().progress[index] >= RULES.RIPE: yard.pick(index,side)
			else: yard.pour(index,"player")
		"pump": yard.pour(yard.thirsty(),"player")
	if side != "desktop" and ui.has_method("_haptic"):ui._haptic(side)
	return true
