extends "res://world/life/day/day_action.gd"
## The shift ends on the world clock, including after a time skip. Like any
## other day step it yields to sleep, an invitation or a player command.
const BOUTIQUE:=preload("res://world/life/day/actions/tailoring.gd")
const ESSENCE := preload("res://world/life/essence.gd")
var _desk: Node3D
var _working := false
var _retries := 0
var _point:=Vector3.INF

func start(ctx: Dictionary) -> bool:
	for desk: Node in ctx.tree.get_nodes_in_group("shop_counters"):
		if desk.primary==ctx.step.counter_id:
			_desk=desk
			break
	if not is_instance_valid(_desk) or not _desk.post.is_finite():return false
	if ctx.runner.clock.hours>=_desk.CLOSE or ctx.runner.clock.hours<_desk.OPEN-.5:return false
	claim(ctx)
	_point=_desk.post
	ctx.nav.go_to(_point,ctx.nav.Gait.TROT if _point.distance_to(ctx.actor.global_position)>15. else ctx.nav.Gait.WALK)
	return true

func tick(ctx: Dictionary, delta: float) -> String:
	if not is_instance_valid(_desk) or not _desk.is_inside_tree():return "failed"
	var hour:=float(ctx.runner.clock.hours)
	if hour>=_desk.CLOSE or hour<_desk.OPEN-.5 or int(ctx.runner.clock.day)!=int(ctx.day):return "done"
	var nav: Node=ctx.nav
	seconds+=delta
	if _working:
		if ctx.actor.global_position.distance_squared_to(_desk.post)>2.25:return "failed"
		nav.face_point=_desk.facing()
		return "running"
	if ctx.actor.global_position.distance_squared_to(_desk.post)<1.3:
		if not _desk.sign_in(ctx.actor,ctx.id):return "failed"
		nav.stay()
		nav.face_point=_desk.facing()
		ctx.actor.request_posture("stand")
		_working=true
		return "running"
	if nav.state in [nav.State.UNREACHABLE,nav.State.BLOCKED] or (not nav._has_target and seconds>4.):
		_retries+=1
		if _retries>3:return "failed"
		_point=_desk.post+Basis(Vector3.UP,_desk.global_rotation.y)*Vector3(0,0,.22*_retries)
		nav.go_to(_point,nav.Gait.WALK)
	return "running"

func release(ctx: Dictionary) -> void:
	if is_instance_valid(_desk) and is_instance_valid(ctx.get("actor")):_desk.sign_out(ctx.actor)
	super.release(ctx)

static func _available(desk: Node3D,runner: Node, id: String, nearby: bool) -> bool:
	if not runner.can_inject(id,true):return false
	var population: Node=runner.population
	if str(population.config.assignments.get(id,""))!="horseville":return false
	var actor: Variant=population.live.get(id,{}).get("actor")
	if is_instance_valid(actor) and actor is Node3D:
		if not actor.is_inside_tree() or actor.is_queued_for_deletion():return false
		if nearby and actor.global_position.distance_squared_to(desk.post)>125.*125.:return false
		if runner._talking(id):return false
	else:
		if nearby or not ESSENCE.unloaded(population,id):return false
		var resident:=ESSENCE.record(population,id)
		if resident.is_empty() or resident.get("asleep",false):return false
		if ESSENCE.position(resident).distance_squared_to(desk.post)>325.*325.:return false
	var card:Dictionary=runner.cards[id]
	for index in range(int(card.index),card.steps.size()):
		var step:Dictionary=card.steps[index]
		if step.get("fixed",false) and float(step.start)<desk.CLOSE and float(step.until)>float(runner.clock.hours):return false
	return true

## Called by ShopWorld's existing once-a-second stock pass. An actual resident
## takes a normal day action. No second body or permanent population pin.
static func assign(counters: Dictionary, runner: Node) -> void:
	if not is_instance_valid(runner) or not is_instance_valid(runner.clock):return
	for desk: Variant in counters.values():
		if not is_instance_valid(desk):continue
		if desk.primary==BOUTIQUE.FIT.SPOT.SHOP:BOUTIQUE.assign(desk,runner)
		else:duty(desk,runner)

static func duty(desk: Node3D,runner: Node) -> void:
	if not desk.PLAN.has(desk.primary) or not is_instance_valid(runner) or not is_instance_valid(runner.clock):return
	var day:=int(runner.clock.day)
	var hour:=float(runner.clock.hours)
	if day!=desk._day_serial:
		desk._day_serial=day
		desk._clerk_id=""
		desk._attendance.clear()
		desk._next_try=0
	if hour<desk.OPEN-.5 or hour>=desk.CLOSE or is_instance_valid(desk.clerk) or Time.get_ticks_msec()<desk._next_try:return
	desk._next_try=Time.get_ticks_msec()+6000
	if not desk._clerk_id.is_empty() and desk._assigned_day==day:
		var card: Dictionary=runner.cards.get(desk._clerk_id,{})
		if not card.is_empty() and int(card.index)<card.steps.size() and card.steps[card.index].get("counter_id","")==desk.primary:return
	var choices:Array=desk.PLAN[desk.primary][3]
	var lead:=posmod(hash(desk.primary)+day,choices.size())
	for offset in choices.size()*2:
		var id:String=choices[(lead+offset)%choices.size()]
		if desk._attendance.get(id,0)>=2 or not _available(desk,runner,id,offset<choices.size()):continue
		var target:="landmark:horseville_market"
		if desk.primary.begins_with("horseville:fair:"):target="landmark:kiosk_01_01" if desk.primary.ends_with("regional") else "landmark:kiosk_02_01"
		var entry:={"handler":"staff_counter","action":"staff_counter","target":target,"counter_id":desk.primary,
			"phrase":"take orders at "+desk.title,"posture":"stand","hours":desk.CLOSE-hour,"minutes":maxf(1.,(desk.CLOSE-hour)*60.)}
		if runner.inject_now(id,entry):
			# inject_now limits ordinary errands to a four-hour start window.
			# Streaming this resident back at 14:30 must resume the same shift.
			var shift:Dictionary=runner.cards[id]
			shift.steps[shift.index].until=desk.CLOSE
			desk._clerk_id=id
			desk._assigned_day=day
			desk._attendance[id]=int(desk._attendance.get(id,0))+1
			return
