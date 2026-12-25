extends "res://world/life/day/actions/sky_visit.gd"
## Work and training in the sky city (sky_day.gd DUTIES, PRACTICE and SHOW). A clerk stands at the
## service place the art gives her stall and signs in at its real counter. A weather pony takes her
## place at the rainbow line, where the crew's own shift (world/cloudsdale/life.gd) counts her only
## while she is really there. A flier trains over the stadium with her ordinary flight.
const AT_POST:=.6
## What each flier likes to show (world/characters/locomotion/pony_flight.gd SHOW_MOVES).
const FIGURES:={
	"spitfire":["flyby","immelmann","split_s","barrel_roll"],
	"soarin":["loop","barrel_roll","flyby"],
	"fleetfoot":["aileron_roll","dive","flyby"],
	"lightning_dust":["spiral_climb","dive","hammerhead","loop"],
	"thunderlane":["barrel_roll","backflip","loop"],
}
var flights:=0
var signed:=false
var _post:={}
var _counter:Node3D
var _station:=""
var _next:=.0
var _over:=false

func start(ctx:Dictionary)->bool:
	key=SKY.key_of(str(ctx.step.target))
	var life:=SKY.life()
	if life==null or not SKY.SPOTS.has(key):return _no("The city is not here")
	if not _flier(ctx.actor):return _no("Only a pony with wings can work up here")
	match str(ctx.step.action):
		"sky_counter":
			if not SKY.due(str(ctx.id),int(ctx.day),key):return _no("Her day off")
			_post=SKY.service(key)
		"sky_shift":
			if not SKY.due(str(ctx.id),int(ctx.day),key):return _no("Her day off")
			_post={"at":life.reached(key),"face":Vector3.ZERO}
		_:
			if life.storm(ctx.actor.global_position):return _no("No flying in this weather")
			# The way in lies under an arch. She trains from the open stands.
			_post={"at":life.stand_for(str(ctx.id)),"face":Vector3.ZERO}
			if not _post.at.is_finite():_post.at=life.place_for(str(ctx.id),key)
	if _post.is_empty() or not _post.at.is_finite():return _no("No place to work")
	claim(ctx)
	if ctx.nav.command_owner!="day:"+str(ctx.id):return _no("Somebody else has her")
	ctx.actor.set_meta("unloaded_errand",weakref(self))
	head(ctx,_post.at)
	# A flier comes to her training on the wing, unless she is there already.
	if str(ctx.step.action) in ["sky_practice","sky_show"] and ctx.actor.global_position.distance_to(_post.at)>3. and ctx.actor.request_flight(_post.at,0.,true):ctx.nav.stay()
	return true

## A meeting agreed with Anon comes before the rest of a shift. The runner never touches a running
## step, so she looks at her own card.
func _expected(ctx:Dictionary)->bool:
	var card:Dictionary=ctx.runner.cards.get(ctx.id,{})
	var steps:Array=card.get("steps",[])
	var next:=int(card.get("index",0))+1
	return next<steps.size() and steps[next].has("appointment_id") and float(steps[next].start)<=float(ctx.runner._card_hours())

func _finished(ctx:Dictionary)->bool:
	return ctx.runner._day_key()!=int(ctx.day) or ctx.runner._card_hours()>=float(ctx.step.until) or _expected(ctx)

func tick(ctx:Dictionary,delta:float)->String:
	seconds+=delta
	var life:=SKY.life()
	if life==null or not is_instance_valid(ctx.actor):return "failed"
	if ctx.nav.command_owner!="day:"+str(ctx.id):return "failed"
	if not _over and _finished(ctx):
		_over=true
		if str(ctx.step.action) in ["sky_counter","sky_shift"]:return "done" if _phase!="travel" else "failed"
	match str(ctx.step.action):
		"sky_counter":return _tend(ctx)
		"sky_shift":return _pour(ctx,life)
	return _train(ctx,life)

# ---- behind a counter ----

func _tend(ctx:Dictionary)->String:
	var way:=under_way(ctx,AT_POST)
	if way!="there":
		# She was pushed away from her place, or is still on her way to it.
		if signed and way=="failed":_sign_out(ctx)
		return "failed" if way=="failed" else "running"
	_phase="work"
	_left=seconds
	_tries=0
	if not signed and ctx.runner._card_hours()>=float(SKY.DUTIES[ctx.id][1]):
		if not is_instance_valid(_counter):_counter=counter_of(ctx.tree,shelves(str(ctx.step.target)))
		if is_instance_valid(_counter):signed=_counter.attend(ctx.actor,str(ctx.id),_post.at,int(ctx.day))
	ctx.nav.face_point=_counter.facing() if signed and is_instance_valid(_counter) else ctx.actor.global_position+_post.face*3.
	return "running"

func _sign_out(ctx:Dictionary)->void:
	if signed and is_instance_valid(_counter) and is_instance_valid(ctx.get("actor")):_counter.sign_out(ctx.actor)
	signed=false

# ---- at the rainbow line ----

func _pour(ctx:Dictionary,life:Node)->String:
	if _phase=="travel":
		match under_way(ctx,2.):
			"failed":return "failed"
			"going":return "running"
		_phase="work"
	if not life.clock_in(str(ctx.id),ctx.actor):
		# Before the doors open she waits in the hall.
		return "running"
	var job:Dictionary=life.task(str(ctx.id))
	if job.is_empty():return "running"
	if job.key!=_station:
		_station=job.key
		head(ctx,job.at)
	match under_way(ctx,AT_POST):
		"failed":return "failed"
		"there":
			_left=seconds
			_tries=0
			ctx.nav.face_point=job.face
	return "running"

# ---- over the stadium ----

func _train(ctx:Dictionary,life:Node)->String:
	if flying(ctx.actor):return "running"
	if _phase=="travel":
		match under_way(ctx,3.):
			"failed":return "failed"
			"going":return "running"
		_phase="stay"
		_next=seconds+3.
	if _phase=="back":
		var way:=under_way(ctx,3.)
		return "running" if way=="going" else "done"
	if _over or life.storm(ctx.actor.global_position):
		_phase="back"
		head(ctx,_post.at)
		return "running"
	if seconds>=_next:
		_next=seconds+20.+float(posmod(hash("%s/%d"%[ctx.id,flights]),16))
		ctx.nav.stay()
		var moves:Array=FIGURES.get(ctx.id,["loop","flyby"])
		var middle:Vector3=life.arena()
		var up:bool=ctx.actor.has_method("request_show") and (ctx.actor.request_show(moves,middle,_post.at) or ctx.actor.request_show(moves))
		if up or ctx.actor.request_fun_flight():flights+=1
	return "running"

func release(ctx:Dictionary)->void:
	_sign_out(ctx)
	var life:=SKY.life()
	if life!=null:life.clock_out(str(ctx.id))
	super.release(ctx)
