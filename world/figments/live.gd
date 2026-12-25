extends Node
## What a figment does out in the world. The one who holds it and the one it meets are real: whoever
## the player is looking at, or whoever steps on it. Nobody there is a miss and nothing happens.
## Effects go to the story conditions of this world (world/companions/adapters/figments.gd). They
## reach that character's next ordinary talk, and nobody is made to say or do anything.
const SPELL:=preload("res://world/figments/spell.gd")
const GESTURE:=preload("res://world/figments/gesture.gd")
const SHELF:=preload("res://world/figments/shelf.gd")
const EFFECTS:=preload("res://world/figments/effects.gd")
const WORKS:=preload("res://world/figments/works_page.gd")
const YOU:={"id":"player","name":"You","young":false}
const CLOSE:=6.
const STEP_EVERY:=.12
var item:RigidBody3D
var looks:Node3D
var host:Node3D
var about:={}
var does:={}
var spell:SPELL
## What happened last, for tests and for the line on the hotbar.
var last:Array[Dictionary]=[]
var _gesture:=GESTURE.new(.07)
var _side:=""
var _back:=-1.
var _time:=0.
var _look_in:=0.
## Whoever stands on it now. They have to step off before it goes off under them again.
var _on:={}

func setup(body:RigidBody3D,looks_:Node3D,about_:Dictionary)->void:
	item=body
	looks=looks_
	about=about_
	does=about.does
	# A click on the desktop also waves it. In a headset only a wave is a wave.
	if does.on in ["use","wave"]:item.set_meta("figment_use",use)

## Switch synchronously. queue_free alone leaves a callable and a physics
## tick alive until the end of the frame, even after a rapid off/on switch.
func deactivate()->void:
	set_physics_process(false)
	if spell!=null:spell.stop("disabled")
	if is_instance_valid(item) and item.get_meta("figment_use",Callable())==use:
		item.remove_meta("figment_use")
	host=null

func _service()->Node:return get_tree().get_first_node_in_group("pony_companions")
func _allowed()->bool:
	var service:=_service()
	return service!=null and service.has_method("allowed") and service.allowed("figments")
func _say(text:String)->void:
	if host!=null and host.get("hotbar")!=null:host.hotbar.set_message(text)

func _holder()->String:
	if host==null:
		var up:=item.get_parent()
		if up!=null and "held" in up:host=up
	if host==null:return ""
	for side:String in host.held:
		if host.held[side]==item:return side
	return ""

func _physics_process(delta:float)->void:
	_time+=delta
	var side:=_holder()
	if side!=_side:
		_side=side
		_gesture.reset()
		if spell!=null:spell.stop("changed")
		if side.is_empty():
			# It lies there from now on. Whoever let go of it is standing right by it.
			for id:String in _around():_on[id]=true
		else:
			_on.clear()
			_back=-1.
			looks.show_off(false)
			if side=="desktop":_say({"wave":"Click to wave it, or shake the mouse. Shift+click gives it away.","use":"Click to use it. Shift+click gives it away.","touch":"Shift+Q puts it down. Then somebody has to step on it."}[does.on])
	if spell!=null and spell.running():spell.advance(delta)
	if _back>0.:
		_back-=delta
		if _back<=0.:looks.show_off(false)
	match str(does.on):
		"wave":
			if side.is_empty() or not is_instance_valid(host.player_body):return
			if _gesture.feed(item.global_position-(host.player_body as Node3D).global_position,_time,delta):go(_aimed())
		"touch":
			if not side.is_empty() or not item.is_visible_in_tree():return
			_look_in-=delta
			if _look_in>0.:return
			_look_in=STEP_EVERY
			_feet()

func use()->void:
	if is_queued_for_deletion() or not _allowed():return
	var side:=_holder()
	if side.is_empty() or does.on=="wave" and side!="desktop":return
	go(_aimed())

## The pony in the middle of the view, never the one who happens to stand nearest.
func _aimed()->Dictionary:
	var service:=_service()
	if service==null or service.controls._interactor()==null:return {}
	var id:String=service.controls.resident(service.controls.reach._looking_at_pony())
	return {} if id.is_empty() else service.adapters.figments.subject(id)

func _actors()->Dictionary:
	var service:=_service()
	var found:={}
	if service==null or not is_instance_valid(service.game) or service.game.get("population")==null:return found
	for id:String in service.game.population.live:
		var actor:Node3D=service.actor(id)
		if actor!=null and actor.is_visible_in_tree():found[id]=actor
	return found

## Who stands on it.
func _around()->Array:
	var found:=[]
	var middle:=item.global_transform*(looks.bounds as AABB).get_center()
	var wide:float=clampf(maxf(looks.bounds.size.x,looks.bounds.size.y)*.5,.12,.6)+.16
	var there:=_actors()
	if host!=null and is_instance_valid(host.player_body):there[EFFECTS.PLAYER]=host.player_body
	for id:String in there:
		var off:Vector3=there[id].global_position-middle
		if Vector2(off.x,off.z).length()<wide and absf(off.y)<.6:found.append(id)
	return found

func _feet()->void:
	if item.linear_velocity.length()>.6:return
	var now:=_around()
	for id:String in _on.keys():
		if id not in now:_on.erase(id)
	for id:String in now:
		if _on.has(id):continue
		_on[id]=true
		if looks.gone_off or spell!=null and spell.running():continue
		go(YOU if id==EFFECTS.PLAYER else _service().adapters.figments.subject(id))
		return

func go(target:Dictionary)->String:
	if is_queued_for_deletion():return "unavailable"
	if spell!=null and spell.running():return "busy"
	if not _allowed():
		_say("Story tools are switched off in the settings.")
		return "unavailable"
	var service:=_service()
	var here:Vector3=(host.player_body as Node3D).global_position if host!=null and is_instance_valid(host.player_body) else item.global_position
	var there:=_actors()
	var ids:=there.keys().filter(func(id:String)->bool:return there[id].global_position.distance_to(here)<CLOSE and id!=target.get("id",""))
	ids.sort_custom(func(a:String,b:String)->bool:return there[a].global_position.distance_squared_to(here)<there[b].global_position.distance_squared_to(here))
	var near:=[]
	for id:String in ids.slice(0,8):
		var who:Dictionary=service.adapters.figments.subject(id)
		if not who.is_empty():near.append(who)
	looks.show_off(true)
	_back=float(does.get("back",2.))
	spell=SPELL.new()
	var why:=spell.start({"id":about.id,"name":SHELF.name_of(SHELF.PREFIX+str(about.id)),"does":does},service.adapters.figments.effects,YOU,target,near,_launch,_alive)
	last=spell.tale
	_tell(target,why)
	return why

func _alive(id:String)->bool:return id==EFFECTS.PLAYER or _service().actor(id)!=null

## Only a body that can be thrown is thrown, and never the player.
func _launch(id:String,speed:float)->String:
	var actor:Node3D=_service().actor(id) if id!=EFFECTS.PLAYER else null
	if actor==null or not actor.has_method("fling_pony"):return "unavailable"
	var from:Vector3=item.global_position if _side.is_empty() else (host.player_body as Node3D).global_position
	var away:=(actor.global_position-from).slide(Vector3.UP)
	away=away.normalized() if away.length()>.05 else actor.global_basis.z.slide(Vector3.UP).normalized()
	return "" if actor.fling_pony((away*.72+Vector3.UP*.69)*speed) else "unavailable"

func _tell(target:Dictionary,why:String)->void:
	if last.is_empty():
		_say("It hits nobody." if target.is_empty() else "Nothing happens.")
		return
	var said:PackedStringArray=[]
	for row:Dictionary in last:
		var line:String={"launch":"flies off","relieve":"is free of it again"}.get(row.did,"")
		if row.did=="affect":line=str(does.effects[row.effect].text)
		if row.why=="not_for_children":line="is too young for this"
		elif not row.why.is_empty():line="does not feel a thing"
		said.append("%s %s"%[row.who,line])
	_say(", ".join(said.slice(0,2)).left(110)+".")
