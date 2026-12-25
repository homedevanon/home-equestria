extends "res://world/life/day/day_action.gd"
## Free time in the sky city (world/cloudsdale/sky_day.gd): a walk to a place, a rest on a real seat,
## a bite or a purchase at a real counter, the open practice from the stands. The navigator and her
## own wings do the travelling. Nopony is moved, and nothing is paid for that she did not get.
const SKY:=preload("res://world/cloudsdale/sky_day.gd")
const MARKET:=preload("res://world/mechanics/market/market.gd")
const FOOD:=preload("res://world/food/food_catalog.gd")
const MOUTH:=preload("res://world/life/day/pony_snack.gd")
const NEAR:=.75
## She comes down on the stands on her wings, and no street runs between the rows: the same row will do.
const ROW:=2.2
const MAX_TRAVEL:=420.
const MAX_SETTLE:=70.
var key:=""
var purchase:={}
var _phase:="travel"
var _goal:=Vector3.INF
var _look:=Vector3.INF
var _stay:=60.
var _left:=.0
var _asked:=.0
var _tries:=0
var _detour:=false
var _seat:Node3D
var _seating:Node
var _snack:Node3D
var _basket:=false
var reason:=""

func start(ctx:Dictionary)->bool:
	key=SKY.key_of(str(ctx.step.target))
	var life:=SKY.life()
	if life==null or not SKY.SPOTS.has(key):return _no("The city is not here")
	if not _flier(ctx.actor):return _no("Only a pony with wings can walk up here")
	if not SKY.SPOTS[key].roof and life.storm(ctx.actor.global_position):return _no("Bad weather")
	_stay=duration(float(ctx.step.minutes))
	_seating=ctx.tree.get_first_node_in_group("pony_seating")
	claim(ctx)
	if ctx.nav.command_owner!="day:"+str(ctx.id):return _no("Somebody else has her")
	if ctx.step.action=="sky_watch":
		var stand:Vector3=life.stand_for(str(ctx.id))
		if stand.is_finite() and ctx.actor.request_flight(stand,0.,true):
			ctx.actor.set_meta("unloaded_errand",weakref(self))
			_look=(life.arena()-stand).slide(Vector3.UP).normalized()
			_goal=stand
			_asked=seconds
			ctx.nav.stay()
			return true
	if str(ctx.step.get("posture",""))=="sit" and _seating!=null or key=="pie" and ctx.step.action=="sky_snack":
		_seat=life.seat_for(str(ctx.id),ctx.actor,key)
	var to:Vector3=life.front_of(_seat) if _seat!=null else life.place_for(str(ctx.id),key)
	if not to.is_finite():return _no("No room there")
	_look=life.look_from(str(ctx.id),key)
	ctx.actor.set_meta("unloaded_errand",weakref(self))
	head(ctx,to)
	return true

func _no(why:String)->bool:
	reason=why
	return false

static func _flier(actor:Node3D)->bool:
	var identity:Variant=actor.get("identity")
	return identity!=null and identity.has_method("has_wings") and identity.has_wings() and identity.get("can_fly")!=false

static func flying(actor:Node3D)->bool:
	var wings:Variant=actor.get("flight")
	return wings!=null and wings.active()

# ---- the way there ----

func head(ctx:Dictionary,to:Vector3)->void:
	_goal=to
	_left=seconds
	_tries=0
	_detour=false
	_ask(ctx,to)

func _ask(ctx:Dictionary,to:Vector3)->void:
	_asked=seconds
	ctx.nav.face_point=Vector3.INF
	ctx.nav.go_to(to,ctx.nav.Gait.TROT if ctx.actor.global_position.distance_to(to)>40. else ctx.nav.Gait.WALK)

## "there", "going" or "failed". Without a route she flies to the nearest open street and walks on.
func under_way(ctx:Dictionary,radius:=NEAR)->String:
	if flying(ctx.actor):return "going"
	if arrived(ctx,_goal,radius):
		ctx.nav.stay()
		return "there"
	if seconds-_left>MAX_TRAVEL:return "failed"
	var nav:Node=ctx.nav
	if _detour:
		_detour=false
		_ask(ctx,_goal)
	elif nav.state in [nav.State.UNREACHABLE,nav.State.BLOCKED] or not nav._has_target and seconds-_asked>3.:
		_tries+=1
		if _tries>4:return "failed"
		if _tries%2==0:
			var life:=SKY.life()
			var street:Vector3=life.street(_goal) if life!=null else Vector3.INF
			if street.is_finite() and ctx.actor.global_position.distance_to(street)>6.:
				nav.stay()
				if ctx.actor.request_flight(street,0.,true):
					_detour=true
					return "going"
		_ask(ctx,_goal)
	return "going"

# ---- there ----

func tick(ctx:Dictionary,delta:float)->String:
	seconds+=delta
	if SKY.life()==null or not is_instance_valid(ctx.actor):return "failed"
	if ctx.nav.command_owner!="day:"+str(ctx.id):return "failed"
	match _phase:
		"travel":
			match under_way(ctx,ROW if ctx.step.action=="sky_watch" else NEAR):
				"failed":return "failed"
				"there":_arrive(ctx)
		"settle":
			var phase:String=_seating.phase(ctx.actor)
			if phase=="seated":_begin_stay(ctx)
			elif phase.is_empty() or seconds>MAX_SETTLE:
				# The seat did not work out. She stays on her hooves.
				_seat=null
				_begin_stay(ctx)
		"stay":return _linger(ctx)
	return "running"

func _arrive(ctx:Dictionary)->void:
	seconds=0.
	if is_instance_valid(_seat) and _seating!=null and _seating.sit(ctx.actor,1.6,_seat,{"owner":"day:"+str(ctx.id),"front":_goal}):
		_phase="settle"
		return
	_seat=null
	_begin_stay(ctx)

func _begin_stay(ctx:Dictionary)->void:
	_phase="stay"
	seconds=0.
	if _seat!=null:return
	if _look.is_finite():ctx.nav.face_point=ctx.actor.global_position+_look*6.
	var posture:=str(ctx.step.get("posture","stand"))
	if posture!="stand" and not SKY.SPOTS[key].has("shop"):ctx.actor.request_posture(posture)

func _linger(ctx:Dictionary)->String:
	var life:=SKY.life()
	if _seat!=null and _seating.phase(ctx.actor)!="seated":return "failed"
	if not SKY.SPOTS[key].roof and life.storm(ctx.actor.global_position):return "failed"
	if ctx.step.action=="sky_watch":return "done" if ctx.runner._card_hours()>=float(ctx.step.until) else "running"
	if ctx.step.action in ["sky_snack","sky_browse"] and purchase.is_empty() and seconds>=2.5 and not ctx.step.get("city_paid",false):
		_buy(ctx)
		# One look at the counter is enough. She does not try again every half second.
		if purchase.is_empty() and seconds>=20.:return "done"
	if seconds<_stay:return "running"
	return "done"

# ---- the counter ----

## The shelves of this shop: named by the shops' owner, else by the town's shop list.
static func shelves(target:String)->Array:
	var row:=SKY.venue(SKY.key_of(target))
	for field:String in ["displays","shelves"]:
		if row.get(field) is Array and not row[field].is_empty():return row[field]
	if row.get("display") is String:return [row.display]
	var listed:Variant=MARKET.shops().landmarks.get(target,[])
	return listed if listed is Array else []

func _buy(ctx:Dictionary)->void:
	var open:=SKY.hours(key)
	var hour:float=ctx.runner._card_hours()
	if hour<open[0] or hour>=open[1]:return
	var market:Node=MARKET.of(ctx.tree)
	var rows:=shelves(str(ctx.step.target))
	if market==null or rows.is_empty():return
	var seen:Array=[str(ctx.id)]
	var counter:=counter_of(ctx.tree,rows)
	if counter!=null and counter.serving():
		var clerk:=str(counter.get("_clerk_id"))
		if clerk!="" and clerk!=str(ctx.id):seen.append(clerk)
	purchase=market.pony_buy(str(ctx.id),rows,false,seen,SKY.label(str(ctx.step.target)))
	if purchase.is_empty():return
	# A save between here and the end of the step must not charge her twice.
	ctx.step.city_paid=true
	if counter!=null and counter.serving():counter.greet(ctx.actor.global_position)
	if FOOD.definition(str(purchase.item)).get("consume",false):_snack=MOUTH.serve(ctx.actor,str(purchase.item))
	else:_basket=true

## The counter that carries one of these shelves (world/shop/counter_stand.gd), or null.
static func counter_of(tree:SceneTree,rows:Array)->Node3D:
	for counter:Node in tree.get_nodes_in_group("shop_counters"):
		if counter is Node3D and not counter.is_queued_for_deletion() and counter.get("primary") in rows:return counter as Node3D
	return null

func stop(ctx:Dictionary)->void:
	if is_instance_valid(_snack):_snack.queue_free()
	super.stop(ctx)

func release(ctx:Dictionary)->void:
	var life:=SKY.life()
	if life!=null:life.leave(str(ctx.id))
	if is_instance_valid(ctx.get("actor")) and ctx.actor.has_meta("unloaded_errand"):
		var mine:Variant=ctx.actor.get_meta("unloaded_errand")
		if mine is WeakRef and mine.get_ref()==self:ctx.actor.remove_meta("unloaded_errand")
	var nav:Node=ctx.nav if is_instance_valid(ctx.get("nav")) else null
	if nav!=null and str(nav.command_owner)=="day:"+str(ctx.id) and is_instance_valid(ctx.get("actor")):
		if _phase!="travel":ctx.actor.request_posture("stand")
		if _basket:MOUTH.carry_basket(ctx.actor)
	_basket=false
	super.release(ctx)
