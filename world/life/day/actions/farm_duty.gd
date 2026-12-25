extends "res://world/life/day/day_action.gd"
## The family has a reason to be here even if no player ever comes by.
## DayRunner owns the route. Both loaded and distant outcomes change the
## same farm record, with no quest, reward or dialogue grant.
const GROW := preload("res://world/mechanics/farm/growing.gd")
var yard: Node3D
var board: Node3D
var at := Vector3.INF
var phase := ""
var next := 0.
var last := Vector3.INF
var delay := 0.
var tries := 0
var repaired := false
var gesture := Vector3.INF


func start(ctx: Dictionary) -> bool:
	yard = ctx.tree.get_first_node_in_group("community_garden")
	if yard == null or not yard.playable(): return false
	claim(ctx)
	return _next(ctx)


func _next(ctx: Dictionary) -> bool:
	_drop(ctx)
	var i: int = yard.available_board(ctx.actor.global_position)
	if i < 0: return false
	board = yard.boards[i]
	at = yard.stance(board)
	if not at.is_finite(): return false
	phase = "walking"
	last = ctx.actor.global_position
	delay = seconds
	tries = 0
	ctx.nav.face_point = Vector3.INF
	ctx.nav.command_destination(at,"trot" if last.distance_to(at)>5. else "walk")
	return true


func tick(ctx: Dictionary,delta: float) -> String:
	if not is_instance_valid(yard) or not is_instance_valid(board) or not yard.playable(): return "failed"
	if ctx.runner.clock.day != ctx.day or ctx.runner.clock.hours >= ctx.step.until:
		return "done" if repaired else "failed"
	if ctx.population.live.get(ctx.id,{}).get("actor") != ctx.actor: return "failed"
	seconds += delta
	var standing: Vector3 = ctx.actor.global_position
	if yard.state().rails[board.index] == GROW.GOOD or board.supported() not in ["",ctx.id]:
		if phase in ["support","hammer"] and yard.state().rails[board.index] == GROW.GOOD: repaired = true
		if board.busy(): return "running"
		if _next(ctx): return "running"
		return "done" if repaired else "failed"
	if phase == "walking":
		if standing.distance_to(at) <= .43:
			ctx.nav.stay()
			ctx.nav.face_point = board.to_global(Vector3(.47,0,0))
			phase = "look"
			next = seconds+1.5
			return "running"
		if standing.distance_to(last)>.4:
			last = standing
			delay = seconds
			tries = 0
		if ctx.nav.has_method("route_pending") and ctx.nav.route_pending() and seconds-delay<35.: return "running"
		if seconds-delay>8. or (not ctx.nav._has_target and seconds-delay>1.5):
			tries += 1
			if tries>3: return "failed"
			ctx.nav.command_destination(at,"walk",true)
			delay = seconds
		return "running"
	if standing.distance_to(at)>.76: return "failed"
	if seconds<next or board.busy(): return "running"
	if phase == "look":
		if ctx.actor.get("hoof_hold") != null and ctx.actor.hoof_hold.push_door(0,ctx.nav.face_point,8.):
			gesture = ctx.actor.hoof_hold.target
		board.support(ctx.id)
		phase = "support"
		next = seconds+5.
	elif phase == "support" and board.supported() == ctx.id:
		board.drive(ctx.id)
		phase = "hammer"
		next = seconds+3.
	elif phase == "hammer":
		return "failed"
	return "running"


func _drop(ctx: Dictionary) -> void:
	if is_instance_valid(board) and board.supported() == ctx.id: board.support("")
	if gesture.is_finite() and is_instance_valid(ctx.get("actor")):
		var hold: Variant = ctx.actor.get("hoof_hold")
		if is_instance_valid(hold) and hold.gesture_left>0. and hold.target == gesture and hold.active(): hold.release()
	gesture = Vector3.INF


func release(ctx: Dictionary) -> void:
	_drop(ctx)
	super.release(ctx)


func offscreen(ctx: Dictionary) -> void:
	var garden: Node = ctx.tree.get_first_node_in_group("community_garden")
	if garden == null or not garden.playable() or ctx.day != garden.state().day: return
	for span: Node3D in garden.boards:
		if span.busy() or not span.supported().is_empty(): continue
		if GROW.fix(garden.state(),span.index,ctx.id):
			span.show_state(garden.state(),false)
			garden.changed()
