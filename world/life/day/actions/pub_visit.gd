extends "res://world/life/day/day_action.gd"
## An unhurried visit to the Public House (docs/DAY_PLANS.md): in by the front door, one drink
## from her own purse if she can and wants to, a free seat, a few sips, and home. A pony who came
## for darts, or whom the player asks, plays at the board. Anything missing (no seat, no bits, no
## game) only shortens the visit; nopony is made to stay, drink or play.
const STOCK := preload("res://world/companions/provisions.gd")
const SALE := preload("res://world/mechanics/stations/station_sale.gd")
const CHOICE := preload("res://world/mechanics/stations/station_choices.gd")
const FOOD := preload("res://world/food/food_catalog.gd")
const MOUTH := preload("res://world/life/day/pony_snack.gd")
const SOUND := preload("res://world/audio/interaction_sounds.gd")
const SIPS := 4
const FOOT := .085
const STALL := 9.
const PATIENCE := 75.
## However far she walked, she stays long enough for her drink.
const LEAST := 80.
## How long she waits for a taken tap before she sits down without a drink. On a full evening
## several ponies may be served before her.
const QUEUE := 140.
var pub: Node3D
var board: Node3D
var seat: Node3D
var phase := ""
## The day runner's own word for the time spent at the place (day_runner.gd _body_to_essence).
var _phase: String:
	get: return "stay" if phase in ["queue","buying","sitting","standing","stay","wait_turn","oche","throw","fetch","stow"] else phase
var item := ""
var goal := Vector3.INF
var _until := INF
var _since := 0.
var _tries := 0
var _sips := 0
var _next_sip := 0.
var _tap: Node3D
var _front := Vector3.INF
var _wishes: Array = []
var _queued := INF
var _holder: Node3D
var _cup: Node3D
var _rim := Vector3.ZERO
var _dart := {}
var _aimed := 0.
var _beaten := false
var _score := ""
var _mine: Node3D
var _look := 0.
var _rng := RandomNumberGenerator.new()


static func house(tree: SceneTree) -> Node3D:
	for node: Node in tree.get_nodes_in_group("public_houses"):
		if node is Node3D and node.is_inside_tree() and not node.is_queued_for_deletion() and node.get("business_open")==true: return node
	return null


func start(ctx: Dictionary) -> bool:
	pub = house(ctx.tree)
	if pub==null or not str(ctx.nav.reserved_by).is_empty(): return false
	board = pub.get("darts")
	_rng.seed = hash("pub/%s/%s"%[ctx.id,ctx.get("day",0)])
	claim(ctx)
	if ctx.nav.command_owner!="day:"+str(ctx.id): return false
	item = str(ctx.step.get("pub_item",""))
	if pub.contains(ctx.actor.global_position): _inside(ctx)
	else: _go(ctx,"enter",pub.to_global(pub.get_meta("inside_stop")))
	return true


func _service(ctx: Dictionary) -> Node: return ctx.tree.get_first_node_in_group("pony_companions")
func _seating(ctx: Dictionary) -> Node: return ctx.tree.get_first_node_in_group("pony_seating")


func _go(ctx: Dictionary, stage: String, point: Vector3) -> void:
	phase = stage
	goal = point
	_since = seconds
	_tries = 0
	_send(ctx)


func _send(ctx: Dictionary) -> void:
	ctx.nav.face_point = Vector3.INF
	ctx.nav.go_to(goal,ctx.nav.Gait.TROT if goal.distance_to(ctx.actor.global_position)>40. else ctx.nav.Gait.WALK)


## "there", "" while walking, "stuck" after three honest tries.
func _walk(ctx: Dictionary, reach: float) -> String:
	var here: Vector3 = ctx.actor.global_position
	if Vector2(here.x-goal.x,here.z-goal.z).length()<=reach and absf(here.y-goal.y)<.6 and not ctx.nav.house_travel.active(): return "there"
	var nav: Node = ctx.nav
	if nav.state in [nav.State.UNREACHABLE,nav.State.BLOCKED] or (not nav._has_target and seconds-_since>2.):
		_tries += 1
		if _tries>3: return "stuck"
		_since = seconds
		_send(ctx)
	return "stuck" if seconds-_since>300. else ""


func _asked(ctx: Dictionary) -> bool: return is_instance_valid(board) and board.asked==str(ctx.id)


func _inside(ctx: Dictionary) -> void:
	ctx.step.pub_in = true
	if _until==INF: _until = seconds+_time_here(ctx)
	if (ctx.step.action=="pub_darts" or _asked(ctx)) and _join(ctx): return
	if ctx.step.get("pub_paid",false) or not _order(ctx): _find_seat(ctx)


## The time her card gives the visit counts from the door, as long as it leaves her the walk home
## before bed.
func _time_here(ctx: Dictionary) -> float:
	var stay := duration(float(ctx.step.minutes))
	if ctx.step.has("pub_bed") and is_instance_valid(ctx.get("runner")):
		stay = minf(stay,(float(ctx.step.pub_bed)-.4-ctx.runner._card_hours())*duration(600.)/10.)
	return maxf(LEAST,stay)


# --- The bar ------------------------------------------------------------------------------------

## Her own taste, her own purse and the tap's own rule about who may have the strong one.
func _order(ctx: Dictionary) -> bool:
	var s := _service(ctx)
	if not is_instance_valid(s) or s.transfers==null: return false
	var purse: int = SALE.CASH.balance(s.game,str(ctx.id))
	if _wishes.is_empty(): _wishes = [1,0] if s.hour()<17. else ([1,2,0] if _rng.randf()<.35 else [2,1,0])
	var taken := false
	for index: int in _wishes:
		# She would sooner wait for her cider than take the water.
		if index>=pub.taps.size() or (index==0 and taken): continue
		var tap: Node3D = pub.taps[index]
		var row := _offer(tap,str(ctx.id))
		if row.is_empty() or int(row.deal.price)>purse or not row.entry.has("front"): continue
		if not STOCK.room_for(STOCK.read(s.transfers.records,str(ctx.id)),row.deal.product): continue
		# One pony at a tap. Two on the same spot stop everypony behind them.
		if pub.standing.get(-1-index,ctx.id)!=ctx.id:
			taken = true
			continue
		_give_place(ctx)
		pub.standing[-1-index] = ctx.id
		_tap = tap
		_front = row.entry.front
		_go(ctx,"bar",_front)
		return true
	return taken and _queue(ctx)


## Her turn at the tap comes later: she waits at one of the standing places, out of the aisles.
func _queue(ctx: Dictionary) -> bool:
	if phase=="queue": return seconds-_queued<QUEUE and seconds<_until
	_queued = seconds
	_look = seconds+1.
	return _take_place(ctx,"queue")


## The tap is free again once she has stepped away from it, or sits with her drink.
func _free_tap(ctx: Dictionary) -> void:
	if _tap==null or phase in ["bar","buying"]: return
	if phase!="stay" and Vector2(ctx.actor.global_position.x-_front.x,ctx.actor.global_position.z-_front.z).length()<1.1: return
	for n: int in pub.standing.keys():
		if n<0 and pub.standing[n]==ctx.id: pub.standing.erase(n)
	_tap = null


static func _offer(tap: Node3D, id: String) -> Dictionary:
	if not is_instance_valid(tap): return {}
	for row: Dictionary in CHOICE.entries(tap,id):
		var deal: Dictionary = CHOICE.select(row,"buy")
		if not deal.is_empty() and deal.available and deal.allowed: return {"entry":row,"deal":deal}
	return {}


func _buy(ctx: Dictionary) -> bool:
	var row := _offer(_tap,str(ctx.id))
	if row.is_empty(): return false
	var s := _service(ctx)
	var result: String = SALE.purchase(s,str(ctx.id),row.entry,row.deal,1,row.deal.price,SALE.TX.key())
	if result=="busy": return seconds-_since<6.
	if not result.is_empty(): return false
	item = row.deal.product
	ctx.step.pub_paid = true
	ctx.step.pub_item = item
	# A save from here on must not buy the drink again (day_runner.gd checkpoint).
	if not ctx.step.get("injected",false): ctx.step.city_paid = true
	return false


# --- A seat and a drink -------------------------------------------------------------------------

func _open_chairs(ctx: Dictionary) -> Array[Node3D]:
	var seating := _seating(ctx)
	var found: Array[Node3D] = []
	for chair: Node3D in pub.chairs:
		if is_instance_valid(chair) and chair.get_meta("pub_group","") in ["bar","quiet"] and seating!=null and seating._free(chair,ctx.actor): found.append(chair)
	return found


func _find_seat(ctx: Dictionary) -> void:
	var seating := _seating(ctx)
	var wanted := _open_chairs(ctx)
	if not wanted.is_empty():
		var likes: String = ["bar","quiet"][absi(hash("pub seat/"+str(ctx.id)))%2]
		if str(ctx.id)=="berry_punch": likes = "bar"
		var near: Array[Node3D] = wanted.filter(func(chair: Node3D) -> bool: return chair.get_meta("pub_group","")==likes)
		if not near.is_empty(): wanted = near
		var pick := wanted[_rng.randi_range(0,wanted.size()-1)]
		# Her cup still stands where she sat before the game.
		if _mine in wanted: pick = _mine
		if seating.sit(ctx.actor,40.,pick):
			seat = pick
			_mine = pick
			phase = "sitting"
			_since = seconds
			return
	_stand_about(ctx)


## A full house: she stands a while with her cup, or goes when there is no room for that either.
func _stand_about(ctx: Dictionary) -> void:
	if not _take_place(ctx,"standing"): _leave(ctx)


func _take_place(ctx: Dictionary, stage: String) -> bool:
	var spots: Array[Vector3] = pub.slots()
	var from := _rng.randi_range(0,spots.size()-1)
	for i in spots.size():
		var n := (from+i)%spots.size()
		if pub.standing.get(n,ctx.id)!=ctx.id: continue
		pub.standing[n] = ctx.id
		_go(ctx,stage,spots[n])
		return true
	return false


func _give_place(ctx: Dictionary) -> void:
	if not is_instance_valid(pub): return
	for n: int in pub.standing.keys():
		if pub.standing[n]==ctx.id: pub.standing.erase(n)


func _settle(ctx: Dictionary) -> void:
	phase = "stay"
	_look = seconds+12.
	_since = seconds
	_next_sip = seconds+_rng.randf_range(3.,7.)
	if not item.is_empty(): _set_down(ctx)


## Her cup waits on the counter or table in front of her when there is one within reach.
func _set_down(ctx: Dictionary) -> void:
	if is_instance_valid(_cup):
		if _cup.visible and _cup.global_position.distance_to(ctx.actor.global_position)<1.6: return
		_drop_cup()
	_cup = FOOD.scene(item).instantiate()
	pub.add_child(_cup)
	if not _cup.prepare():
		_drop_cup()
		return
	_rim = _cup.mouth_local()
	_cup.visible = false
	var ahead: Vector3 = -ctx.actor.global_basis.z.normalized()
	for reach: float in [.95,.88,.8,.72,.64,.56]:
		var over: Vector3 = ctx.actor.global_position+ahead*reach
		var spot := _surface(over)
		if not spot.is_finite(): continue
		# The whole foot of the cup has to stand on it, clear of the edge and of what else is there.
		var level := true
		for way: Vector3 in [Vector3.LEFT,Vector3.RIGHT,Vector3.FORWARD,Vector3.BACK]:
			var side := _surface(over+way*FOOT)
			if not side.is_finite() or absf(side.y-spot.y)>.012: level = false
		if not level: continue
		_cup.global_transform = Transform3D(pub.global_basis.orthonormalized(),spot)
		_cup.visible = true
		return


## The top of a table or counter under this point, or INF.
func _surface(over: Vector3) -> Vector3:
	var top: float = pub.to_global(Vector3(0.,1.35,0.)).y
	var hit := pub.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(over.x,top,over.z),Vector3(over.x,top-.85,over.z),1))
	if hit.is_empty() or hit.normal.y<.9: return Vector3.INF
	return hit.position


func _drop_cup() -> void:
	if is_instance_valid(_cup): _cup.queue_free()
	_cup = null


func _raise(ctx: Dictionary) -> void:
	if ctx.actor.has_node("PonyCarry") or ctx.actor.has_node("PonySnack") or not is_instance_valid(_cup): return
	_holder = MOUTH.hold(ctx.actor,FOOD.scene(item),Transform3D.IDENTITY)
	if not is_instance_valid(_holder) or not is_instance_valid(_holder._visual) or not _holder._visual.prepare():
		_lower()
		return
	var tilt := Basis(Vector3.RIGHT,deg_to_rad(-34.))
	_holder.offset = Transform3D(tilt,Vector3(0.,-.014,-.056)-tilt*_rim)
	_holder._follow_mouth()
	var from := Transform3D(Basis.IDENTITY,Vector3(.05,-.21,-.13)-_rim)
	if _cup.visible: from = _holder.global_transform.affine_inverse()*_cup.global_transform
	_holder.glide_from(from,.5)
	_cup.set_meta("table",_cup.visible)
	_cup.visible = false


func _lower() -> void:
	if is_instance_valid(_holder): _holder.queue_free()
	_holder = null
	if is_instance_valid(_cup): _cup.visible = bool(_cup.get_meta("table",false))


func _sip(ctx: Dictionary) -> void:
	if item.is_empty() or _sips>=SIPS: return
	if is_instance_valid(_holder):
		if seconds<_next_sip: return
		_lower()
		_sips += 1
		_next_sip = seconds+_rng.randf_range(7.,16.)
		if _sips>=SIPS: _finish(ctx)
	elif seconds>=_next_sip:
		_raise(ctx)
		_next_sip = seconds+(2.5 if is_instance_valid(_holder) else 6.)
		if is_instance_valid(_holder): SOUND.play_event(ctx.actor,"prop_sip",{"intensity":.6},ctx.actor.global_position+Vector3.UP*.75)


## The last sip is when it counts: her supply loses the drink and keeps the cup.
func _finish(ctx: Dictionary) -> void:
	var s := _service(ctx)
	if not is_instance_valid(s) or item.is_empty(): return
	var drink := item
	var who := str(ctx.id)
	var now: float = s.day()*24.+s.hour()
	var take := func(records: Dictionary, _state: Dictionary, _bag: RefCounted) -> String:
		return STOCK.finish_cup(STOCK.edit(records,who),drink,now)
	var result: String = s.transfers.commit(SALE.TX.key(),"pub_drink",take)
	if result=="busy":
		_sips = SIPS-1
		_next_sip = seconds+1.
		return
	item = ""
	ctx.step.pub_item = ""
	if is_instance_valid(_cup): _cup.show_empty()


# --- Darts --------------------------------------------------------------------------------------

func _join(ctx: Dictionary) -> bool:
	if not is_instance_valid(board): return false
	var id := str(ctx.id)
	var invited := _asked(ctx)
	if invited:
		if not board.would(id):
			board.answer(id,false)
			return false
		board.answer(id,true)
	else: board.join(id)
	if board.seated(id)<0: return false
	# Table talk with the player goes on while they play, as with a move she chose herself.
	ctx.step.ai = true
	_lower()
	_give_place(ctx)
	_stand(ctx)
	phase = "wait_turn"
	goal = Vector3.INF
	_since = seconds
	return true


func _stand(ctx: Dictionary) -> void:
	if ctx.actor.get_meta("seating",false) or ctx.actor.get_meta("seated",false): ctx.actor.request_posture("stand")
	seat = null


func _up(ctx: Dictionary) -> bool:
	return not ctx.actor.get_meta("seated",false) and ctx.actor.posture_status().kind=="stand"


func _darts(ctx: Dictionary) -> void:
	var id := str(ctx.id)
	if not is_instance_valid(board) or board.seated(id)<0:
		_put_back()
		_after_game(ctx)
		return
	if not _up(ctx):
		if ctx.actor.get_meta("seated",false): ctx.actor.request_posture("stand")
		return
	if board.phase=="over":
		if not _beaten:
			_beaten = true
			_since = seconds
			ctx.nav.stay()
		elif seconds-_since>7.:
			board.leave(id)
			_after_game(ctx)
		return
	match phase:
		"wait_turn":
			var score: String = "%s/%s/%s"%[board.phase,board.game.turn,board.game.thrown]
			if score!=_score:
				_score = score
				_since = seconds
			if seconds>=_until and board.seated(board.PLAYER)<0 and not board.collectable(id):
				board.leave(id)
				_after_game(ctx)
			elif board.collectable(id): _go(ctx,"fetch",board.at(board.PICK))
			elif board.ready_for(id): _go(ctx,"oche",board.mark())
			else:
				if not goal.is_equal_approx(board.at(board.WAIT)): _go(ctx,"wait_turn",board.at(board.WAIT))
				elif _walk(ctx,.5)=="there" and ctx.nav._has_target: ctx.nav.stay()
				if not ctx.nav._has_target: ctx.nav.face_point = board.at(board.FACE)
				if board.solo() or seconds-_since>PATIENCE:
					board.leave(id)
					_after_game(ctx)
		"oche":
			match _walk(ctx,.3):
				"there":
					ctx.nav.stay()
					ctx.nav.face_point = board.at(board.FACE)
					phase = "throw"
					_aimed = 0.
				"stuck":
					board.leave(id)
					_after_game(ctx)
		"throw": _throw(ctx)
		"fetch":
			match _walk(ctx,.55):
				"there":
					ctx.nav.stay()
					var mesh: Mesh = board.darts[board.seated(id)*3].node.mesh
					board.collect(id)
					_holder = MOUTH.hold(ctx.actor,_packed(mesh),Transform3D(Basis.IDENTITY,Vector3(0.,-.012,-.19)))
					_go(ctx,"stow",board.at(board.STOW))
					_aimed = seconds+14.
				"stuck":
					# The way to the board is taken. The darts still come back.
					board.collect(id)
					_stowed(ctx)
		"stow":
			if not _walk(ctx,.45).is_empty() or seconds>_aimed: _stowed(ctx)


func _stowed(ctx: Dictionary) -> void:
	ctx.nav.stay()
	_lower()
	board.lay(str(ctx.id))
	phase = "wait_turn"
	goal = Vector3.INF
	_since = seconds


func _throw(ctx: Dictionary) -> void:
	var id := str(ctx.id)
	if board.phase!="throw" or board.turn_of()!=id:
		_put_back()
		phase = "wait_turn"
		_since = seconds
		return
	if not board.ready_for(id): return
	if _dart.is_empty():
		var facing: Vector3 = board.at(board.FACE)-ctx.actor.global_position
		facing.y = 0.
		if (-ctx.actor.global_basis.z.normalized()).dot(facing.normalized())<.97:
			ctx.nav.face_point = board.at(board.FACE)
			return
		_dart = board.give(id)
		if _dart.is_empty(): return
		_holder = MOUTH.hold(ctx.actor,_packed(_dart.node.mesh),Transform3D(Basis.IDENTITY,Vector3(0.,-.012,-.19)))
		_aimed = seconds+_rng.randf_range(1.,2.2)
		if ctx.actor.has_method("cast_magic"): ctx.actor.cast_magic(2.5)
		return
	if seconds<_aimed: return
	if not board.lane_clear(_service(ctx),id):
		# Somepony stands in the way. She waits a good while, then lets the game go.
		if seconds-_aimed>PATIENCE:
			_put_back()
			board.leave(id)
			_after_game(ctx)
		return
	var from: Vector3 = board.at(board.STAND)+Vector3.UP*1.05
	if is_instance_valid(_holder) and is_instance_valid(_holder._visual): from = _holder._visual.global_position
	var s := _service(ctx)
	var level := STOCK.drunk(STOCK.read(s.transfers.records,id),s.day()*24.+s.hour()) if is_instance_valid(s) and s.transfers!=null else 0.
	board.throw_for(id,_dart,from,board.steadiness(id,level),[ctx.actor],_rng)
	_dart = {}
	_lower()


static var _scenes := {}
static func _packed(mesh: Mesh) -> PackedScene:
	if not _scenes.has(mesh):
		var node := MeshInstance3D.new()
		node.name = "Dart"
		node.mesh = mesh
		var scene := PackedScene.new()
		scene.pack(node)
		node.free()
		_scenes[mesh] = scene
	return _scenes[mesh]


func _put_back() -> void:
	if not _dart.is_empty():
		if is_instance_valid(board): board.give_back(_dart)
		_dart = {}
		_lower()


func _after_game(ctx: Dictionary) -> void:
	_beaten = false
	_lower()
	ctx.step.ai = ctx.step.get("injected",false)
	if seconds<_until: _find_seat(ctx)
	else: _leave(ctx)


# --- The visit ----------------------------------------------------------------------------------

func _leave(ctx: Dictionary) -> void:
	_put_back()
	_lower()
	_drop_cup()
	_give_place(ctx)
	_stand(ctx)
	phase = "rising"
	_since = seconds


func tick(ctx: Dictionary, delta: float) -> String:
	seconds += delta
	if not is_instance_valid(pub) or not pub.is_inside_tree(): return "failed"
	var actor: Node3D = ctx.actor
	if phase!="enter" and phase!="outside" and not pub.contains(actor.global_position) and not actor.get_meta("seated",false):
		if seconds-_since>4.: return "failed"
	if _asked(ctx):
		if phase in ["rising","outside"]: board.answer(str(ctx.id),false)
		elif phase in ["queue","bar","sitting","standing","stay"] and _join(ctx): return "running"
	_free_tap(ctx)
	match phase:
		"enter":
			match _walk(ctx,.7):
				"there": _inside(ctx)
				"stuck": return "failed"
		"queue":
			if not _walk(ctx,.6).is_empty() and ctx.nav._has_target: ctx.nav.stay()
			if seconds>=_look:
				_look = seconds+1.
				if not _order(ctx):
					_give_place(ctx)
					_find_seat(ctx)
		"bar":
			match _walk(ctx,.45):
				"there":
					ctx.nav.stay()
					ctx.nav.face_point = _tap.global_position
					_since = seconds
					phase = "buying"
				"stuck": _find_seat(ctx)
		"buying":
			if seconds-_since>=1.5 and not _buy(ctx): _find_seat(ctx)
		"sitting":
			var stage: String = _seating(ctx).phase(actor) if is_instance_valid(_seating(ctx)) else ""
			if stage=="seated": _settle(ctx)
			elif stage.is_empty():
				seat = null
				_stand_about(ctx)
		"standing":
			if not _walk(ctx,.6).is_empty():
				ctx.nav.stay()
				_settle(ctx)
		"stay":
			_sip(ctx)
			if not is_instance_valid(seat) and not is_instance_valid(_holder) and seconds>=_look and seconds<_until-15.:
				# On her feet in a full house: she takes a chair as soon as one comes free.
				_look = seconds+12.
				if not _open_chairs(ctx).is_empty():
					_give_place(ctx)
					_find_seat(ctx)
					return "running"
			# She finishes her drink before she goes.
			if not is_instance_valid(_holder) and seconds>=_until+(0. if item.is_empty() else LEAST): _leave(ctx)
		"wait_turn","oche","throw","fetch","stow": _darts(ctx)
		"rising":
			if _up(ctx): _go(ctx,"outside",pub.to_global(pub.approach))
			elif seconds-_since>12.: return "done"
			elif actor.get_meta("seated",false): actor.request_posture("stand")
		"outside":
			match _walk(ctx,.9):
				"there","stuck": return "done"
	return "running"


func stop(ctx: Dictionary) -> void:
	release(ctx)


func release(ctx: Dictionary) -> void:
	_put_back()
	_lower()
	_drop_cup()
	_give_place(ctx)
	if is_instance_valid(board):
		if board.asked==str(ctx.id): board.answer(str(ctx.id),false)
		board.leave(str(ctx.id))
	if is_instance_valid(ctx.get("actor")): _stand(ctx)
	super.release(ctx)
