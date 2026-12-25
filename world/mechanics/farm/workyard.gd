extends Node3D
## Lives with the farm stations. No work polls on the frame loop. The garden
## and the orchard reuse the same seasons, clock and weather.
const RULES := preload("res://world/mechanics/farm/growing.gd")
const KIT := preload("res://world/props/farm/farm_kit.scn")
const SITE := preload("res://world/mechanics/farm/work_station.gd")
const TX := preload("res://world/companions/transactions.gd")
const HAND := preload("res://world/mechanics/hand_over.gd")
const SOUND := preload("res://world/audio/interaction_sounds.gd")
const HOME := Vector3(.275,.595,0)
const GROUP := "community_garden"
const KEY := "workyard"
var hub: Node
var farm: Node3D
var service: Node
var meshes := {}
var boards: Array[Node3D] = []
var boxes: Array[Node3D] = []
var pump: Node3D
var can: Node3D
var shower: Node3D
var _batch: MultiMesh
var _swapped := {}
var _epoch := -1
var _day := -1
var _ready_to_use := false
var _appearance := preload("res://world/mechanics/farm/tool_use.gd").new()
var _pouring: Tween
var _pour_owner := ""
var _rain := false
# The tool stays with its station. A reservation applies to this one
# running use only and is deliberately absent from checkpoints.
var carry:=preload("res://world/mechanics/farm/can_carry.gd").new(self)
var borrower:=""
var _loan_key:=""
var _pour_result:=""
var _manual_supply:=false
var _tries := 0
var _next_duty := 0
var _duty_tried := -1


func _ready()->void:
	process_priority=230
	set_process(false)


func _process(delta:float)->void:carry.step(delta)


func setup(owner: Node) -> void:
	hub = owner
	if not hub.stations.ticked.is_connected(_tick): hub.stations.ticked.connect(_tick)


func state() -> Dictionary:
	return service.transfers.records.get(KEY,{}) if is_instance_valid(service) else {}


func playable() -> bool:
	if not _ready_to_use or not is_instance_valid(service) or service.epoch != _epoch: return false
	var game: Node = hub.game
	var ctx: Node = game.get("world_context")
	var saves: Node = game.get("saves")
	return is_instance_valid(ctx) and ctx.get("_read_only") != true and is_instance_valid(saves) and not saves.busy and not saves.restoring


func rain_observed()->Variant:
	# wet_day() is a forecast, not visible precipitation. Do not give
	# a dry morning credit for tonight's weather.
	var weather:=get_tree().get_first_node_in_group("weather")
	if not is_instance_valid(weather) or not weather.get("params") is Dictionary:return null
	var amount:Variant=weather.params.get("rain")
	if (amount is int or amount is float) and is_finite(float(amount)) and weather.has_method("precipitation_at") and not boxes.is_empty() and is_instance_valid(boxes[0]):
		var local: Vector3 = weather.precipitation_at(boxes[0].global_position)
		amount = local.x
	return float(amount)>.02 if (amount is float or amount is int) and is_finite(float(amount)) else null


func _tick(_hours: float) -> void:
	if not is_instance_valid(hub) or not is_instance_valid(hub.game): return
	if not is_instance_valid(service):
		service = hub.game.get("companions")
		if not is_instance_valid(service): return
	if not is_instance_valid(farm):
		if _tries >= 4: return
		var site := get_tree().get_first_node_in_group("apple_orchards") as Node3D
		if site == null or site.get("_built") != true or not site.has_method("_ground"): return
		_tries += 1
		if not _place(site): return
		farm = site
		add_to_group(GROUP)
	var reopened: bool = _epoch != service.epoch
	var today := int(hub.day())
	if reopened:
		_epoch = service.epoch
		_day = -1
		_reset()
		if not service.transfers.records.has(KEY): service.transfers.records[KEY] = RULES.seed(today)
		_ready_to_use = RULES.valid(state())
		if not _ready_to_use:
			# Leave unknown future records intact. No grant or daily write.
			push_warning("Sweet Apple Acres could not recognise this garden record.")
			_refresh(true)
			return
	if not playable():return
	var wet:bool=rain_observed()==true
	var season:String=hub.stations.season()
	var frost:=season=="winter"
	if reopened or _day != today or wet!=_rain or frost!=state().frost or state().get("season","")!=season:
		_day = today
		_rain = wet
		RULES.advance(state(),today,frost,wet,season,hub.get("calendar"))
		_refresh(reopened)
		changed()
	_duties()


func _reset() -> void:
	carry.reset()
	borrower=""
	_loan_key=""
	_pour_owner=""
	_manual_supply=false
	_pour_result=""
	_appearance.clear()
	_next_duty = 0
	_duty_tried = -1
	for board in boards: board.reset()
	if _pouring != null: _pouring.kill()
	if is_instance_valid(can):
		can.position = HOME
		can.rotation = Vector3.ZERO
	if is_instance_valid(shower): shower.hide()


func _place(site: Node3D) -> bool:
	var bars := site.get_node_or_null("FarmFenceRails") as MultiMeshInstance3D
	if bars == null or bars.multimesh == null or bars.multimesh.instance_count < 6: return false
	var batch := bars.multimesh
	# Older scenery supplies the transforms through its original MultiMesh.
	# Use one consistent snapshot for the search and for restoring the rails.
	var rails:Array=batch.get_meta("farm_rails",[])
	if rails.size()!=batch.instance_count:
		rails=[]
		for i in batch.instance_count:rails.append(batch.get_instance_transform(i))
	var close:bool=(bars.global_transform*Transform3D(rails[1])).origin.z > -100.
	var aim := Vector3(-28.85,0,22.7) if close else Vector3(50.30,0,-368.)
	var along := Vector3(.986,0,-.16).normalized() if close else Vector3.LEFT
	var plate := Vector3(-36.4,0,26.8) if close else Vector3(44.1,0,-368.)
	var front := Vector3(.69,0,.73).normalized() if close else Vector3.FORWARD
	var axis := Vector3.UP.cross(front)
	var facing := Basis(axis,Vector3.UP,front)
	var spans := []
	for i in range(1,batch.instance_count,2):
		var rail:Transform3D = bars.global_transform * rails[i]
		var gap := (rail.origin - aim) * Vector3(1,0,1)
		if gap.length_squared() > 11. or rail.basis.z.length() < 2.: continue
		var x := rail.basis.z.normalized()
		if absf(x.dot(along)) < .96: continue
		if x.dot(along) < 0: x = -x
		var z := x.cross(Vector3.UP).normalized()
		spans.append({"id":i,"key":gap.dot(along),"length":rail.basis.z.length()-.1,
			"place":Transform3D(Basis(x,z.cross(x),z),rail.origin+z*.102)})
	if spans.size() != RULES.N: return false
	spans.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.key < b.key)
	var garden := []
	for i in RULES.N+1:
		var x := (i-1)*.915 if i < RULES.N else 1.97
		var p: Vector3 = site._ground(plate+axis*x+front*1.14)
		if not p.is_finite(): return false
		garden.append(Transform3D(facing,p-Vector3.UP*.01))
	var kit := KIT.instantiate()
	for obj: MeshInstance3D in kit.find_children("*","MeshInstance3D",true,false):
		meshes[str(obj.name)] = obj.mesh
	kit.free()
	_batch = batch
	farm = site
	for i in RULES.N:
		var span: Dictionary = spans[i]
		var original:Transform3D = rails[span.id]
		_swapped[span.id] = original
		var hidden := original
		hidden.basis = hidden.basis.scaled(Vector3.ONE*.0001)
		batch.set_instance_transform(span.id,hidden)
		boards.append(_station("rail",i,span.place,span.length))
		boxes.append(_station("plant",i,garden[i]))
	pump = _station("pump",0,garden.back())
	return true


func _station(kind: String, n: int, placement: Transform3D, length := 0.) -> Node3D:
	var station := SITE.new()
	station.name = kind.capitalize()+str(n)
	station.yard = self
	add_child(station)
	station.global_transform = placement
	station.build(kind,n,length)
	return station


func _exit_tree() -> void:
	_appearance.clear()
	if _batch != null:
		for id: int in _swapped: _batch.set_instance_transform(id,_swapped[id])


func _refresh(instant := false) -> void:
	var row := state() if _ready_to_use else RULES.seed(0)
	for board in boards: board.show_state(row,instant)
	for box in boxes: box.show_state(row,instant)


func changed() -> void:
	var context: Node = hub.context()
	if is_instance_valid(context) and context.has_method("_changed"): context._changed()


func thirsty() -> int:
	if not playable():return -1
	var row := state()
	if not row.frost:
		for i in RULES.N:
			if not row.wet[i] and row.progress[i] < RULES.RIPE: return i
	return -1


func pouring() -> bool:
	return _pouring != null and _pouring.is_running()


func end_pour(key: String) -> void:
	if _pour_owner != key or key.is_empty(): return
	_pour_owner = ""
	_manual_supply=false
	_appearance.clear()
	if _pouring != null: _pouring.kill()
	if carry.active:
		carry.tilt=0.
		carry.target=Vector3.INF
		shower.hide()
		return
	can.position = HOME
	can.rotation = Vector3.ZERO
	shower.hide()


func can_lend()->bool:
	return playable() and state().get("can_shared",true) and is_instance_valid(can) and can.is_visible_in_tree() and not pouring()


func reserve_can(who:String,run_key:String)->bool:
	if not can_lend() or not borrower.is_empty() or run_key=="" or who=="":return false
	borrower=who
	_loan_key=run_key
	return true


func has_can(who:String,run_key:String)->bool:
	return run_key!="" and who!="" and borrower==who and _loan_key==run_key


func return_can(who:String,run_key:String)->void:
	if not has_can(who,run_key):return
	if _manual_supply:end_pour(_pour_owner)
	if carry.active:carry.reset()
	borrower=""
	_loan_key=""


func show_fill()->void:
	_refill_stream()
	var refill:=create_tween()
	refill.tween_interval(.35)
	refill.tween_callback(_finish_refill)


func _finish_refill()->void:
	if not pouring():shower.hide()


func pour(index: int, who: String, owner_key := "", run_key:="") -> bool:
	if not playable() or index < 0 or index >= boxes.size() or pouring(): return false
	var row := state()
	if not RULES.needs_water(row,index) or rain_observed()==true:return false
	if run_key!="":
		if not has_can(who,run_key) or not can_lend() or int(row.get("water_left",RULES.DOSES))<1:return false
	elif not borrower.is_empty() or not can_lend():return false
	elif int(row.get("water_left",RULES.DOSES))<1:
		if not RULES.fill(row):return false
		changed()
	_manual_supply=run_key!=""
	_pour_result="pending"
	_pour_owner = owner_key
	if _manual_supply:
		if not carry.active or carry.placing or carry.weight<.99:return false
		_pouring=carry.pour(index,who)
		return true
	_appearance.show(self,can,Vector3(0,.342,0),who,1.53)
	var tip := Vector3(.365,.226,0)
	var angle := -1.02
	var top := pump.to_local(boxes[index].global_position) + Vector3(-.082,.788,.112)
	var target := top - Basis(Vector3.BACK,angle)*tip
	var lift := HOME + Vector3(.015,.083,.438)
	shower.scale = Vector3.ONE
	shower.position = top
	_pouring = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	_pouring.tween_property(can,"position",lift,.16)
	_pouring.tween_property(can,"position",target,.39)
	_pouring.parallel().tween_property(can,"rotation:z",angle,.39)
	_pouring.tween_callback(shower.show)
	_pouring.tween_callback(SOUND.play_at.bind(self,"splash",boxes[index].global_position))
	_pouring.tween_interval(.2)
	_pouring.tween_callback(_water.bind(index,who))
	_pouring.tween_interval(.28)
	_pouring.tween_callback(shower.hide)
	_pouring.tween_property(can,"position",lift,.34)
	_pouring.parallel().tween_property(can,"rotation:z",0.,.34)
	_pouring.tween_property(can,"position",HOME,.18)
	_pouring.tween_callback(_appearance.clear)
	if not _manual_supply:_pouring.tween_callback(_refill)
	_pouring.tween_interval(.29)
	_pouring.tween_callback(shower.hide)
	return true


func _refill() -> void:
	if not playable() or not RULES.fill(state()):return
	changed()
	_refill_stream()


func _refill_stream()->void:
	shower.position = Vector3(.251,.852,-.067)
	shower.scale = Vector3(.18,.132,.13)
	shower.show()


func _water(index: int,who: String) -> void:
	if who != "player" and not _still_working(who,boxes[index],_pour_owner): return
	if not playable():_pour_result="busy";return
	if rain_observed()==true:
		_pour_result="rain"
		RULES.advance(state(),int(hub.day()),state().frost,true)
		_refresh()
		changed()
		return
	if _manual_supply:
		if not carry.active or not has_can(who,_loan_key) or not state().get("can_shared",true):_pour_result="permission_revoked";return
		if not carry.ready_to_water(index):_pour_result="out_of_reach";return
		var active:RefCounted=service.runs.get(who)
		if active==null or not service.allowed("garden"):_pour_result="permission_revoked";return
		_pour_result=service.adapters.garden.complete_pour(active,self,index)
	else:
		_pour_result="" if RULES.pour(state(),index,who) else "target_changed"
	if _pour_result=="":
		boxes[index].show_state(state(),false)
		changed()


func pick(index: int,side: String) -> String:
	if not playable() or index < 0 or index >= boxes.size(): return "unavailable"
	var slot := {}
	var harvest := func(records: Dictionary,_context: Dictionary,store: RefCounted) -> String:
		var row: Dictionary = records.get(KEY,{})
		if not RULES.valid(row) or not RULES.pick(row,index): return "still_growing"
		# A picked blossom leaves fresh shoots. Rain already falling
		# on the new shoot need not stop and restart to reach it.
		if rain_observed()==true:RULES.water(row,index,"weather")
		slot.number = store.grant(RULES.ITEMS[index])
		return "no_space" if slot.number < 0 else ""
	var error: String = service.transfers.commit(TX.key(),"picked",harvest)
	if not error.is_empty():
		service.hint.emit("","Your briefcase is full. The flowers are still here." if error == "no_space" else "The flowers are still here.")
		return error
	boxes[index].show_state(state(),false)
	return HAND.take_granted(hub.game.inventory,slot.number,side)


func mend(index: int) -> void:
	if not playable() or index < 0 or index >= boards.size(): return
	var board := boards[index]
	if board.busy() or state().rails[index] == RULES.GOOD: return
	if state().rails[index] == RULES.LOOSE and board.supported().is_empty():
		state().rails[index] = RULES.READY
		board.show_state(state(),false)
		SOUND.play_at(self,"cover",board.global_position)
		changed()
		# Wait for the lift to settle before a companion takes the hammer.
		# No incoming command is interrupted during the reach.
		if service.allowed("garden") and not service.members.is_empty():
			var friends := {}
			for id: String in service.members:
				friends[id] = service.revision(id)
			board.after_lift(_ask_helper.bind(index,board,_epoch,friends))
	else:
		board.drive("player")


func _ask_helper(index: int,board: Node3D, epoch: int, friends: Dictionary) -> void:
	if not playable() or epoch != _epoch or not service.allowed("garden"): return
	if board.busy() or not board.supported().is_empty() or state().rails[index] != RULES.READY: return
	service.adapters.garden.spare_hand(board,friends)


func finish(index: int, who: String, board: Node3D) -> void:
	if not playable() or board != boards[index]: return
	if who != "player" and (board.supported() != who or not _still_working(who,board)): return
	var by := who
	if who == "player" and _still_working(board.supported(),board): by += "+"+board.supported()
	if RULES.fix(state(),index,by):
		changed()


func _still_working(id: String, spot: Node3D, key := "") -> bool:
	if id.is_empty() or not playable(): return false
	var pony: Node3D = service.actor(id)
	if pony == null or service.interrupted(id,pony): return false
	var nav := pony.get_node_or_null("Navigator")
	if nav == null or pony.global_position.distance_to(stance(spot)) > .82: return false
	if nav.command_owner == "day:"+id and key.is_empty():
		var runner := get_tree().get_first_node_in_group("day_runner")
		if runner == null: return false
		var card: Dictionary = runner.cards.get(id,{})
		return card.get("action") != null and card.action.get("board") == spot and card.day == hub.day() and runner._card_hours() < card.ctx.step.until
	var run: RefCounted = service.runs.get(id)
	if run == null or not run.op.has("station") or run.op.station.get_ref() != spot: return false
	if not key.is_empty() and run.op.key != key:return false
	return run.op.get("day") == hub.day() and run.op.key == nav.command_owner and service.permitted(run,run.op)


func available_board(near: Vector3) -> int:
	if not playable(): return -1
	var best := -1
	var distance := INF
	var row := state()
	for i in boards.size():
		var board := boards[i]
		if board.busy() or row.rails[i] == RULES.GOOD or not board.supported().is_empty(): continue
		var gap := board.global_position.distance_squared_to(near)
		if gap < distance:
			distance = gap
			best = i
	return best


func stance(site: Node3D) -> Vector3:
	var stand := Vector3(.49,0,.625) if site.kind == "rail" else Vector3(0,0,1.)
	return farm._ground(site.to_global(stand))


func _duties() -> void:
	var now := Time.get_ticks_msec()
	if now < _next_duty or _duty_tried == _day or RULES.complete(state()): return
	_next_duty = now+4500
	var runner := get_tree().get_first_node_in_group("day_runner")
	if runner == null or not runner.has_method("inject_now") or not is_instance_valid(runner.get("clock")): return
	var hour: float = runner._card_hours()
	if hour < 8. or hour >= 11.75: return
	var id := "applesack"
	if service.paired(id) or service.runs.has(id) or service.offers.has(id): return
	if not runner.can_inject(id,true) or runner._talking(id): return
	if runner.population.config.assignments.get(id) != "horseville":return
	var actor: Node3D = service.actor(id)
	if actor != null and (service.interrupted(id,actor) or actor.has_meta("seating") or actor.has_meta("spa_client")): return
	var card: Dictionary = runner.cards[id]
	var before := minf(hour+2.75,12.)
	for i in range(int(card.index),card.steps.size()):
		var step: Dictionary = card.steps[i]
		if not step.get("fixed",false) or step.until <= hour: continue
		before = minf(before,float(step.start)-.4)
	if before-hour < .5: return
	# Keep open meeting times free. An interrupted duty gets a single
	# chance on a fresh load if any boards still need doing.
	var entry := {"action":"farm_duty","handler":"farm_duty","target":"orchard_fence",
		"phrase":"straighten the loose rails at Sweet Apple Acres","minutes":30.,"hours":before-hour}
	if runner.inject_now(id,entry):
		_duty_tried = _day
		state().last_duty = _day
		changed()
