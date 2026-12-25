extends RefCounted
## One use of a figment, from the gesture to the last step of its program. Who holds it and whom it
## met are settled when the gesture ends and never looked up again. A new holder, a stop or a lost
## target ends it. Nothing here asks the AI.
const CRAFT:=preload("res://world/figments/craft.gd")
const EFFECTS:=preload("res://world/figments/effects.gd")
const STEPS:=48
var figment:Dictionary
var state:="ready"
var why:=""
## What happened, for the player: {"did":"affect","who":…,"effect":…} in order.
var tale:Array[Dictionary]=[]
var _vm:=CRAFT.VM.new()
var _effects:EFFECTS
var _people:={}
var _near:Array=[]
var _wait:=0.
var _launch:Callable
var _alive:Callable

## holder and target: {"id","name","young"}; an empty target is a miss. near: such rows, the nearest
## first. launch(id,speed) -> "" or a reason, only where a body can take it. alive(id) -> bool.
func start(figment_:Dictionary,effects:EFFECTS,holder:Dictionary,target:Dictionary,near:Array,launch:=Callable(),alive:=Callable(),known:={})->String:
	if state!="ready":return "busy"
	figment=figment_
	_effects=effects
	_launch=launch
	_alive=alive
	var made:=CRAFT.build(figment.does,known)
	if made.has("error"):return _over("failed",made.error)
	_people={"wielder":holder}
	if not target.is_empty():_people.struck=target
	for one:Dictionary in near.slice(0,8):
		_near.append("near%d"%_near.size())
		_people[_near[-1]]=one
	_people.everyone={"id":EFFECTS.ALL,"name":"everyone","young":true}
	why=_vm.start(made.program,CRAFT.menu_for(figment.does.effects),CRAFT.FACTS,{},_people.keys(),CRAFT.RESULTS)
	if not why.is_empty():return _over("failed",why)
	state="running"
	advance(0.)
	return why

func running()->bool:return state=="running"

## The holder let go, somebody else took it, or the player stopped it. What was done stays done.
func stop(reason:="cancelled")->void:
	if running():_over("stopped",reason)

func _over(how:String,reason:String)->String:
	state=how
	why=reason
	return reason

func _facts()->Dictionary:
	var met:Dictionary=_people.get("struck",{})
	return {"hit":not met.is_empty(),"hit_player":met.get("id")==EFFECTS.PLAYER,"hit_wielder":not met.is_empty() and met.id==_people.wielder.id,
		"affected":not met.is_empty() and _effects.about(met.id).any(func(row:Dictionary)->bool:return row.figment==figment.id)}

func advance(delta:float)->void:
	if not running():return
	if _wait>0.:
		_wait-=delta
		if _wait>0.:return
		_vm.receive({"status":"ok"})
	for i:int in STEPS:
		var next:Dictionary=_vm.next(_facts())
		if next.has("return"):
			_over("done" if next["return"]=="done" else "failed","" if next["return"]=="done" else next["return"])
			return
		if next.has("wait"):return
		if next.tool=="delay":
			_wait=float(next.args.seconds)
			return
		_vm.receive(_do(next.tool,next.args))
	_over("failed","limit")

func _do(tool:String,args:Dictionary)->Dictionary:
	match tool:
		"struck":return _good("struck") if _people.has("struck") else _bad("none_seen")
		"wielder","everyone":return _good(tool)
		"nearby":return _good(_near.duplicate())
	var who:Dictionary=_people.get(args.get("target",""),{})
	if who.is_empty():return _bad("none_seen")
	if who.id!=EFFECTS.ALL and _alive.is_valid() and not _alive.call(who.id):return _bad("unloaded_actor")
	var reason:=""
	match tool:
		"affect":
			var one:Dictionary=figment.does.effects[args.effect]
			reason=_effects.apply(figment,args.effect,one.text,who,{"hours":args.hours} if args.has("hours") else one)
		"relieve":
			if _effects.undo(figment.id,who.id,args.get("effect",""))==0:reason="unavailable"
		"launch":
			reason="unavailable" if who.id==EFFECTS.ALL or not _launch.is_valid() else str(_launch.call(who.id,float(args.speed)))
		_:reason="permission_revoked"
	tale.append({"did":tool,"who":who.name,"id":who.id,"effect":args.get("effect",""),"why":reason})
	return _good(null) if reason.is_empty() else _bad(reason)

static func _good(value:Variant)->Dictionary:return {"status":"ok","value":value}
static func _bad(reason:String)->Dictionary:return {"status":"failed","reason":reason}
