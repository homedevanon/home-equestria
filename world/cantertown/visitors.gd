extends Area3D
## Only characters that actually approach a public doorway or occupy
## the room should keep it live. Loose props use the same physics layer.
## Overlap signals update membership. The room owner performs scene
## changes later during focus, outside physics query callbacks.
signal changed(key:String,present:bool)
var key:=""
var inside:Dictionary={}
## Residents on a day visit. Beyond the near range a pony walks without a
## physics capsule, so this sensor cannot see her come. She says so herself.
## id -> null during the visit, or a weak reference to a pony who was sent
## elsewhere while she was still in the room.
var bookings:Dictionary={}
## Where each of them stands (id -> local feet), and who is between the
## street and the room just now (id -> true on the way in).
var places:Dictionary={}
var crossing:Dictionary={}


## One pony at a time: the door and its steps are as wide as she is. Two on the
## same steps stopped each other even when both were on their way in.
func cross(id:String,inward:bool)->bool:
	if opposed(id):return false
	crossing[id]=inward
	return true


func opposed(id:String,_inward:=true)->bool:
	for other:String in crossing:
		if other!=id:return true
	return false


## True while a visitor needs the room, wherever the player is.
func awaited(room:Callable)->bool:
	for id:String in bookings.keys():
		var row:Variant=bookings[id]
		if row==null:continue
		var pony:=row.get_ref() as Node3D
		if not is_instance_valid(pony) or not pony.is_inside_tree() or not room.call(pony.global_position):bookings.erase(id)
	return not bookings.is_empty()


func install(parent:Node3D,id:String,bounds:AABB,doors:Array,notify:Callable)->void:
	key=id
	name="Visitors"
	collision_layer=0
	collision_mask=2
	monitorable=false
	var inner:=bounds.grow(-.12)
	if inner.has_volume():_box(Transform3D(Basis.IDENTITY,inner.get_center()),inner.size)
	for door:Node3D in doors:
		if not door.automatic:continue
		var frame:=door.transform.translated_local(Vector3(0.,door.height*.45,0.))
		_box(frame,Vector3(door.width*2.+1.14,door.height,7.32))
		# Some approaches start on the next terrace, beyond the
		# automatic sensor. Announce arrivals while there is still
		# time to prepare the room. The gate tests its own range.
		var anchor := parent.get_node_or_null("NavigationAnchor") as Node3D
		if is_instance_valid(anchor):
			var toe: Vector3 = door.transform.affine_inverse()*anchor.position
			if toe.z > 3.5 and absf(toe.x) < 1.0:
				var size := Vector3(door.width*2.+.85,door.height + absf(toe.y)+.44,toe.z+1.4)
				var origin := Vector3(toe.x*.5,door.height*.44+toe.y*.5,toe.z*.5)
				_box(door.transform.translated_local(origin),size)
	body_entered.connect(_arrived)
	body_exited.connect(_left)
	changed.connect(notify)
	parent.add_child(self)


func _box(frame:Transform3D,span:Vector3)->void:
	var piece:=CollisionShape3D.new()
	var volume:=BoxShape3D.new()
	volume.size=span
	piece.shape=volume
	piece.transform=frame
	add_child(piece)


func _arrived(body:Node3D)->void:
	if body is CharacterBody3D:
		inside[body.get_instance_id()]=body
		if inside.size()==1:changed.emit(key,true)


func _left(body:Node3D)->void:
	if is_instance_valid(body) and inside.erase(body.get_instance_id()) and inside.is_empty():
		changed.emit(key,false)
