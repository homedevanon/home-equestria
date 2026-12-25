extends RefCounted
## Temporary view of the original checkout during a witnessed levitation.
## No collision or player input. The transaction still owns the only copy.
const BOOK:=preload("res://world/books/book_item.gd")
const MAGIC:=preload("res://world/characters/magic/unicorn_magic.gd")
const DURATION:=1.1
var _volume:Node3D
var _source:WeakRef
var _receiver:WeakRef
var _serial:=""
var _aura:=[]
var _flight:Tween
var arrived:=false
var interrupted:=false


func begin(session:Node,source:Node3D,receiver:Node3D,record:Dictionary)->bool:
	var camera:Node3D=session.player()
	if camera==null or source.global_position.distance_squared_to(camera.global_position)>225.:return false
	if not source.has_method("listen_point") or not receiver.has_method("listen_point"):return false
	var caster:Node3D
	for actor:Node3D in [source,receiver]:
		if actor.has_method("cast_magic") and is_instance_valid(actor.get("magic")) and actor.cast_magic(DURATION):
			caster=actor
			break
	if caster==null:return false
	_source=weakref(source)
	_receiver=weakref(receiver)
	_serial=record.copy
	_volume=Node3D.new()
	_volume.name="BookHandoff"
	session.game.add_child(_volume)
	var visual:=BOOK.build(_volume,record.item,BOOK.SIZE)
	visual.position=-visual.get_aabb().get_center()
	_aura=caster.magic.glow_object(_volume,.52)
	_position(0.)
	_volume.reset_physics_interpolation()
	for actor:Node3D in [source,receiver]:
		if actor.has_method("set_action_gaze") and not is_instance_valid(actor.get("action_gaze_target")):actor.set_action_gaze(_volume)
	_flight=_volume.create_tween()
	_flight.tween_method(_position,0.,1.,DURATION)
	return true


func _position(fraction:float)->void:
	var giver:Node3D=_source.get_ref()
	var taker:Node3D=_receiver.get_ref()
	if not is_instance_valid(_volume) or giver==null or taker==null or not giver.is_inside_tree() or not taker.is_inside_tree():
		interrupted=true
		return
	var a:=giver.global_position
	var b:=taker.global_position
	var along:Vector3=(b-a).slide(Vector3.UP)
	if along.length_squared()<.18 or a.distance_to(b)>2.2:
		interrupted=true
		return
	var facing:=along.normalized()
	var up_a:float=clampf(giver.listen_point().y-a.y-.26,.44,1.25)
	var up_b:float=clampf(taker.listen_point().y-b.y-.26,.44,1.25)
	var reach:=minf(.38,along.length()*.28)
	var first:=a+facing*reach+Vector3.UP*up_a
	var last:=b-facing*reach+Vector3.UP*up_b
	var t:=smoothstep(0.,1.,fraction)
	var point:=first.lerp(last,t)+Vector3.UP*.14*sin(PI*t)
	var rotation:=Basis.looking_at(facing,Vector3.UP)*Basis(Vector3.RIGHT,.28)*Basis(Vector3.FORWARD,.48-.96*t)
	_volume.global_transform=Transform3D(rotation,point)
	arrived=fraction>=.9999


func valid(a:Node3D,b:Node3D,serial:String)->bool:
	return not interrupted and is_instance_valid(_volume) and _volume.is_inside_tree() and _serial==serial and _source.get_ref()==a and _receiver.get_ref()==b


func release()->void:
	if _flight!=null and _flight.is_valid():_flight.kill()
	_flight=null
	for anchor:WeakRef in [_source,_receiver]:
		var pony:Node3D=anchor.get_ref()
		if is_instance_valid(pony) and is_instance_valid(_volume) and pony.get("action_gaze_target")==_volume:pony.set_action_gaze(null)
	MAGIC.unglow_object(_aura)
	_aura.clear()
	if is_instance_valid(_volume):
		_volume.hide()
		_volume.queue_free()
	_volume=null
