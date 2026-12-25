extends "res://world/life/day/actions/pub_visit.gd"
## A turn on the Public House stage, or listening to one (world/buildings/public_house/stage.gd
## keeps the turn itself). It borrows a few minutes of a visit that is already under way, and the
## visit goes on afterwards. Being picked up, spoken to, called away or sent to bed ends or pauses
## only the pony it happened to.
const GATHER := 16.
const SIT_BACK := 1e9
var stage: Node3D
var role := ""
var _place := Vector3.INF
var _lie := -1.
var _turned := 0.
var _halted := 0.
var _stood := Vector3.INF


func on_stage_business() -> bool: return true


func start(ctx: Dictionary) -> bool:
	pub = house(ctx.tree)
	stage = pub.get("stage") if pub!=null else null
	role = str(ctx.step.get("stage_role",""))
	if not is_instance_valid(stage) or not str(ctx.nav.reserved_by).is_empty(): return false
	if role=="turn" and stage.performer!=str(ctx.id) or role=="watch" and not stage.watchers.has(str(ctx.id)) or role not in ["turn","watch"]: return false
	claim(ctx)
	if ctx.nav.command_owner!="day:"+str(ctx.id): return false
	_rng.seed = hash("pub show/%s/%s"%[ctx.id,ctx.get("day",0)])
	_place = pub.to_global(stage.SPOT if role=="turn" else stage.PLACES[stage.watchers[str(ctx.id)].spot])
	# The room does not get up as one pony.
	_until = 0. if role=="turn" else _rng.randf_range(.5,5.)
	phase = "rising"
	return true


func tick(ctx: Dictionary, delta: float) -> String:
	seconds += delta
	if not is_instance_valid(pub) or not pub.is_inside_tree() or not is_instance_valid(stage): return "failed"
	# In somepony's arms there is no act to go on with, and no audience to be.
	if ctx.actor.get("_held")==true: return "failed"
	return _turn(ctx,delta) if role=="turn" else _listen(ctx,delta)


## Nopony keeps a room waiting: across the floor at a trot, the last steps at a walk.
func _send(ctx: Dictionary) -> void:
	ctx.nav.face_point = Vector3.INF
	ctx.nav.go_to(goal,ctx.nav.Gait.TROT if goal.distance_to(ctx.actor.global_position)>4. else ctx.nav.Gait.WALK)


## Stopped a step short because somepony is in the way is near enough to listen or talk from.
func _walk(ctx: Dictionary, reach: float) -> String:
	var here: Vector3 = ctx.actor.global_position
	_halted = _halted+.5 if here.distance_to(_stood)<.05 else 0.
	_stood = here
	if _halted>=2. and Vector2(here.x-goal.x,here.z-goal.z).length()<.75 and absf(here.y-goal.y)<.1: return "there"
	return super(ctx,reach)


func _rise(ctx: Dictionary, next: String, goal_point: Vector3) -> void:
	if _up(ctx): _go(ctx,next,goal_point)
	elif ctx.actor.get_meta("seated",false) or ctx.actor.posture_status().requested!="stand": ctx.actor.request_posture("stand")


func _turn(ctx: Dictionary, delta: float) -> String:
	if phase not in ["off"] and stage.performer!=str(ctx.id): return "failed"
	match phase:
		"rising": _rise(ctx,"walking",_place)
		"walking":
			match _walk(ctx,.28):
				"there":
					ctx.nav.stay()
					ctx.nav.face_point = pub.to_global(stage.LOOK)
					phase = "waiting"
					_since = seconds
				"stuck": return "failed"
		"waiting":
			if seconds-_since>=2.5 and (stage.gathered() or seconds-_since>GATHER):
				stage.open()
				phase = "on"
		"on":
			if not stage.perform(delta):
				stage.leave(str(ctx.id))
				_go(ctx,"off",pub.to_global(stage.OFF))
		"off":
			# All four hooves clear of the step, or she has no footing to turn on.
			if not _walk(ctx,.35).is_empty(): return "made"
	return "running"


func _listen(ctx: Dictionary, _delta: float) -> String:
	var id := str(ctx.id)
	var mine: Dictionary = stage.watchers.get(id,{})
	if mine.is_empty() and phase!="done":
		# It is over, or she has had enough.
		_settle_back(ctx)
		phase = "done"
		_since = seconds
	match phase:
		"rising":
			if seconds>=_until: _rise(ctx,"walking",_place)
		"walking":
			match _walk(ctx,.45):
				"there":
					ctx.nav.stay()
					ctx.nav.face_point = pub.to_global(stage.SPOT)
					phase = "turning"
					_turned = seconds
				"stuck": stage.leave(id)
		"turning":
			var way: Vector3 = pub.to_global(stage.SPOT)-ctx.actor.global_position
			way.y = 0.
			if (-ctx.actor.global_basis.z.normalized()).dot(way.normalized())<.95 and seconds-_turned<8.: return "running"
			mine.here = true
			phase = "listening"
			# Some like to stand at the back of their own legs; most sit down on the boards.
			if absi(hash("stage sit/"+id))%10<6 and ctx.actor.request_posture("sit"):
				var posture: Variant = ctx.actor.get("posture")
				if posture is RefCounted and "lie_after_seconds" in posture:
					_lie = float(posture.lie_after_seconds)
					posture.lie_after_seconds = SIT_BACK
			var teller: Node3D = stage._actor(stage.performer)
			if is_instance_valid(teller) and ctx.actor.has_method("set_action_gaze"): ctx.actor.set_action_gaze(teller)
		"listening":
			# Two bits that did nothing for her are enough for some.
			if int(mine.heard)>=2 and float(mine.sum)/float(mine.heard)<.24 and absi(hash("stage patience/"+id))%10<5: stage.leave(id)
		"done":
			if _up(ctx) or seconds-_since>8.: return "made"
	return "running"


func _settle_back(ctx: Dictionary) -> void:
	if not is_instance_valid(ctx.actor): return
	if ctx.actor.has_method("set_action_gaze"): ctx.actor.set_action_gaze(null)
	var posture: Variant = ctx.actor.get("posture")
	if _lie>=0. and posture is RefCounted: posture.lie_after_seconds = _lie
	_lie = -1.
	if role=="watch" and not ctx.actor.get_meta("seated",false) and ctx.actor.posture_status().requested!="stand": ctx.actor.request_posture("stand")


func release(ctx: Dictionary) -> void:
	_settle_back(ctx)
	if is_instance_valid(stage): stage.leave(str(ctx.id))
	super.release(ctx)
