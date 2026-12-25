extends RefCounted
## One player anchor for a mod platform, a house or a vehicle.
## The carrier decides when the body has contact. Call capture() before
## moving the carrier and carry() afterwards. An attached child supersedes
## its parent. Unrelated carriers must wait for an explicit release.
const OWNER:=&"_eq_platform_rider"
var body:CharacterBody3D
var camera:Camera3D
var xr:=false
var mount:Node3D
var previous:=Vector3.INF
var offset:=Vector3.INF
var old_floor:=0
var from_frame:=Transform3D.IDENTITY
var old_anchor:=Vector3.INF
var old_exit:=Vector3.INF
var relative_exit:=Vector3.INF
var previous_seat:Node3D
var on_chair:=false
var avatar:Node3D
var form:Node
var slide_reset:=false
# The balloon already drives AnonPony's separate deck adapter.
var carry_form:=true

# A jump starts on this support. Only the contact query uses the old floor
# height. The real feet, vertical velocity and steering stay with the motor.
var _floor_tick:=-1
var _deck_y:=.0
var _jumping:=false
const MAX_HOP_SECONDS:=2.
const MAX_HOP_RISE:=2.5


func setup(player:CharacterBody3D,view:Camera3D,tracked:bool)->void:
	if body!=player:let_go()
	body=player
	camera=view
	xr=tracked


static func owner_of(rider:Node)->RefCounted:
	if not is_instance_valid(rider) or not rider.has_meta(OWNER):return null
	var mark:Variant=rider.get_meta(OWNER)
	return mark.get_ref() as RefCounted if mark is WeakRef else null


static func valid_pose(pose:Transform3D)->bool:
	return pose.is_finite() and absf(pose.basis.determinant())>.000001


static func airborne(rider:Node)->bool:
	if not is_instance_valid(rider):return true
	if rider.get("flying")==true or rider.get("_held")==true:return true
	for property:String in ["wing_flight","flight","thrown"]:
		var state:Variant=rider.get(property)
		if not (state is Object and is_instance_valid(state)):continue
		if state.has_method("active"):
			if state.active():return true
		elif state.get("active")==true:return true
	var driver:Variant=rider.get("form_driver")
	return is_instance_valid(driver) and driver.has_method("_piloting") and driver._piloting()


func feet()->Vector3:
	if not is_instance_valid(body):return Vector3.INF
	if not xr:return body.global_position
	if not is_instance_valid(camera) or not camera.global_transform.is_finite():return Vector3.INF
	var head:=camera.global_position
	return Vector3(head.x,body.global_position.y,head.z)


func current_seat()->Node3D:
	if not is_instance_valid(body):return null
	var seat:=body.get("seat") as Node3D
	return seat if is_instance_valid(seat) else null


## A rider already on a moving deck may jump without losing its motion.
## Keep checking the footprint at the current X/Z so walking off still releases.
## The first tick can be queried before capture(), or after it by the pilot.
func deck_point(frame:Node3D,at:Vector3)->Vector3:
	if _floor_tick<0 or mount!=frame or not is_instance_valid(frame) or not is_instance_valid(body):return at
	if body.is_on_floor() or owner_of(body)!=self or airborne(body):return at
	var age:=Engine.get_physics_frames()-_floor_tick
	if age>Engine.physics_ticks_per_second*MAX_HOP_SECONDS:return at
	if not _jumping and (age>1 or body.velocity.y<=.0):return at
	var local:=frame.to_local(at)
	var rise:=local.y-_deck_y
	if rise<=.0 or rise>MAX_HOP_RISE:return at
	local.y=_deck_y
	return frame.to_global(local)


func _gone()->void:
	let_go()


func _forget_frame()->void:
	if is_instance_valid(mount) and mount.tree_exiting.is_connected(_gone):
		mount.tree_exiting.disconnect(_gone)
	mount=null
	_floor_tick=-1
	_jumping=false


func capture(floor_node:Node3D,position:Vector3,seat:Node3D=null)->bool:
	if not is_instance_valid(body) or not body.is_inside_tree() or body.is_queued_for_deletion():return false
	if not is_instance_valid(floor_node) or not floor_node.is_inside_tree() or floor_node.is_queued_for_deletion():return false
	if body==floor_node or body.is_ancestor_of(floor_node) or floor_node.is_ancestor_of(body):return false
	if not position.is_finite() or not body.global_transform.is_finite() or not feet().is_finite():return false
	if seat!=null and (not is_instance_valid(seat) or not floor_node.is_ancestor_of(seat)):return false
	var frame:=floor_node.global_transform
	if not valid_pose(frame):return false
	var owner:=owner_of(body)
	if owner!=null and owner!=self:
		if not is_instance_valid(owner.mount) or not owner.mount.is_ancestor_of(floor_node):return false
		owner.let_go()
	if not is_instance_valid(mount):
		var rig:Node=body.get_parent() if xr and body.get_parent() else body
		form=body.get("form_driver") as Node if carry_form else null
		if form and (not form.has_method("rail_mount") or not form.has_method("rail_carry")):form=null
		avatar=rig.find_child("AnonBody",true,false) as Node3D
		if avatar and not avatar.has_method("carry_footing"):avatar=null
		old_floor=body.platform_floor_layers
		body.platform_floor_layers=0
		body.set_meta(OWNER,weakref(self))
		if not body.tree_exiting.is_connected(_gone):body.tree_exiting.connect(_gone)
	var switched:=mount!=floor_node
	if switched:
		_forget_frame()
		mount=floor_node
		mount.tree_exiting.connect(_gone)
		if is_instance_valid(form):form.rail_mount(mount)
	slide_reset=slide_reset or switched or previous_seat!=seat
	on_chair=seat!=null
	var inverse:=frame.basis.inverse()
	# Reintegrate only the wearer's own movement. Round-tripping the entire
	# point through world coordinates every tick slowly moves a still rider.
	if not switched and previous.is_finite() and previous_seat==seat and from_frame==frame:
		offset+=inverse*(position-previous)
	else:
		offset=inverse*(position-frame.origin)
	if seat!=null:
		_floor_tick=-1
		_jumping=false
	elif body.is_on_floor():
		_floor_tick=Engine.get_physics_frames()
		_deck_y=offset.y
		_jumping=false
	elif _floor_tick>=0 and not _jumping:
		_jumping=Engine.get_physics_frames()-_floor_tick<=1 and body.velocity.y>.0
		if not _jumping:_floor_tick=-1
	from_frame=frame
	old_anchor=position
	previous=position
	if seat!=null and "_seat_return" in body:
		var return_point:Vector3=body._seat_return
		if switched or previous_seat!=seat or return_point!=old_exit or not old_exit.is_finite():
			relative_exit=inverse*(return_point-frame.origin) if return_point.is_finite() else Vector3.INF
	else:
		relative_exit=Vector3.INF
	previous_seat=seat
	return true


func carry(cut:=false)->void:
	if not is_instance_valid(mount) or owner_of(body)!=self or not old_anchor.is_finite():return
	var frame:=mount.global_transform
	if frame==from_frame and not cut:return
	if not valid_pose(frame) or not feet().is_finite():
		let_go()
		return
	var course:=heading(from_frame.basis,frame.basis)
	var tilt:=Basis(Vector3.UP,course)
	var next:=frame*offset
	var at:=body.global_transform
	at.origin=next+tilt*(at.origin-old_anchor)
	if absf(course)>.0000001:at.basis=tilt*at.basis
	if not at.is_finite():
		let_go()
		return
	if absf(course)>.0000001:body.velocity=tilt*body.velocity
	if is_instance_valid(form):form.rail_carry(next-old_anchor,cut)
	if is_instance_valid(avatar):
		avatar.carry_footing(old_anchor,next,tilt,course,cut or on_chair or slide_reset)
	slide_reset=false
	if body.global_transform!=at:body.global_transform=at
	if relative_exit.is_finite() and "_seat_return" in body:
		old_exit=frame*relative_exit
		body._seat_return=old_exit
	from_frame=frame
	previous=feet()
	old_anchor=previous
	if cut:
		_floor_tick=-1
		_jumping=false
		body.velocity=Vector3.ZERO
		body.reset_physics_interpolation()


static func heading(a:Basis,b:Basis)->float:
	var z0:=Vector3(a.z.x,0.,a.z.z)
	var z1:=Vector3(b.z.x,0.,b.z.z)
	if z0.length_squared()<.001 or z1.length_squared()<.001:return .0
	return z0.signed_angle_to(z1,Vector3.UP)


func let_go()->void:
	if is_instance_valid(body):
		if body.tree_exiting.is_connected(_gone):body.tree_exiting.disconnect(_gone)
		if owner_of(body)==self:
			body.platform_floor_layers=old_floor
			body.remove_meta(OWNER)
			if is_instance_valid(form):form.rail_mount(null)
	_forget_frame()
	form=null
	avatar=null
	slide_reset=false
	previous=Vector3.INF
	offset=Vector3.INF
	previous_seat=null
	on_chair=false
	old_anchor=Vector3.INF
	relative_exit=Vector3.INF
	old_exit=Vector3.INF


## Persist coordinates only. A host must resolve a fresh support ID, check
## access and validate the returned point with its ordinary floor test.
func checkpoint(key:String)->Dictionary:
	if key.is_empty() or owner_of(body)!=self or not is_instance_valid(mount):return {}
	var point:=feet()
	if not valid_pose(mount.global_transform) or not point.is_finite():return {}
	var local:=mount.to_local(point)
	return {"version":1,"support":key,"point":[local.x,local.y,local.z]}


static func restored_point(record:Dictionary,key:String,frame:Node3D)->Vector3:
	if key.is_empty() or record.get("version")!=1 or record.get("support")!=key:return Vector3.INF
	if not is_instance_valid(frame) or not frame.is_inside_tree() or frame.is_queued_for_deletion() or not valid_pose(frame.global_transform):return Vector3.INF
	var p:Variant=record.get("point")
	if not p is Array or p.size()!=3:return Vector3.INF
	for value:Variant in p:
		if not (value is int or value is float) or not is_finite(float(value)):return Vector3.INF
	var restored:=frame.to_global(Vector3(p[0],p[1],p[2]))
	return restored if restored.is_finite() else Vector3.INF
