extends RefCounted
## Store just the latest contact, never scan for listeners on a hoofbeat.
## Only an entrance or a direct social call can consume it. No general
## town sound bus and no route/planner information in the listener's note.
var last:={}
var _connections:={}


func watch(id:String,actor:Node3D)->void:
	if not actor.has_signal(&"hoof_planted") or _connections.has(id):return
	var callback:=_plant.bind(id)
	_connections[id]={"actor":weakref(actor),"callback":callback}
	actor.connect(&"hoof_planted",callback)


func forget(id:String)->void:
	last.erase(id)
	if not _connections.has(id):return
	var slot:Dictionary=_connections[id]
	_connections.erase(id)
	var node:Node=slot.actor.get_ref()
	if is_instance_valid(node) and node.is_connected(&"hoof_planted",slot.callback):
		node.disconnect(&"hoof_planted",slot.callback)


func clear()->void:
	for id:String in _connections.keys():forget(id)


func _plant(point:Vector3,id:String)->void:
	var actor:Node3D=_connections[id].actor.get_ref()
	if not is_instance_valid(actor) or actor.has_meta(&"soft_steps") or not point.is_finite():return
	if actor.has_meta(&"express_passenger") or actor.has_meta(&"balloon_passenger"):return
	last[id]={"at":point,"when":Time.get_ticks_msec()}


func source(id:String,body:Node3D)->Vector3:
	var row:Dictionary=last.get(id,{})
	if row.is_empty() or body.has_meta(&"soft_steps") or Time.get_ticks_msec()-row.when>820:return Vector3.INF
	if body.global_position.distance_squared_to(row.at)>2.25:return Vector3.INF
	return row.at+Vector3.UP*.24
