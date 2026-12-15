extends RefCounted
## Cars move before the user's locomotion step. Carry the point on the
## floor, keep gravity and the horizon upright, and preserve room-scale walk.
var body:CharacterBody3D
var camera:Camera3D
var xr:=false
var mount:Node3D
var train:int=-1
var previous:=Vector3.INF
var offset:=Vector3.INF
var old_floor:=0
var from_frame:Transform3D
var old_anchor:=Vector3.INF
var old_exit:=Vector3.INF
var relative_exit:=Vector3.INF
var previous_seat:Node3D
var on_chair:=false
var avatar:Node3D
var form:Node
var slide_reset:=false

func setup(player:CharacterBody3D, view:Camera3D, tracked:bool)->void:
	body=player
	camera=view
	xr=tracked

func feet() -> Vector3:
	if not is_instance_valid(body):return Vector3.INF
	if not xr or not is_instance_valid(camera):return body.global_position
	var head:=camera.global_position
	return Vector3(head.x,body.global_position.y,head.z)

func current_seat() -> Node3D:
	if not is_instance_valid(body):return null
	var seat:=body.get("seat") as Node3D
	return seat if is_instance_valid(seat) else null

func hitch(vehicles:Array) -> void:
	var position:=feet()
	if not position.is_finite() or body.get("flying")==true:
		let_go()
		return
	var seat:=current_seat()
	for vehicle:Node3D in vehicles:
		var floor_node:Node3D=vehicle.aboard(position,seat)
		if not floor_node:continue
		if seat!=null and not floor_node.is_ancestor_of(seat):continue
		board(vehicle.id,floor_node,position,seat)
		return
	let_go()

func board(service:int, floor_node:Node3D, position:Vector3, seat:Node3D=null) -> void:
	if train<0:
		var rig:Node=body.get_parent() if xr and body.get_parent() else body
		form=body.get("form_driver") as Node
		if form and not form.has_method("rail_mount"):form=null
		avatar=rig.find_child("AnonBody",true,false) as Node3D
		if avatar and not avatar.has_method("carry_footing"):avatar=null
		old_floor=body.platform_floor_layers
		body.platform_floor_layers=0
	if mount!=floor_node:
		body.set_meta(&"rail_floor",floor_node)
		if is_instance_valid(form):form.rail_mount(floor_node)
	slide_reset=slide_reset or train<0 or previous_seat!=seat
	train=service
	on_chair=seat!=null
	var basis:=floor_node.global_basis.transposed()
	# Recomputing inverse(world) * feet tens of thousands of times near a
	# summit slowly slides a stationary rider. Accumulate only voluntary changes.
	from_frame=floor_node.global_transform
	old_anchor=position
	if mount==floor_node and previous.is_finite() and previous_seat==seat:
		offset+=basis*(position-previous)
	else:
		offset=basis*(position-from_frame.origin)
	mount=floor_node
	if seat!=null and "_seat_return" in body:
		var return_point:Vector3=body._seat_return
		if previous_seat!=seat or return_point!=old_exit or not old_exit.is_finite():
			relative_exit=basis*(return_point-from_frame.origin)
	else:
		relative_exit=Vector3.INF
	previous_seat=seat

func carry(cut:=false) -> void:
	if train<0 or not is_instance_valid(mount) or not old_anchor.is_finite():return
	var frame:=mount.global_transform
	var course:=heading(from_frame.basis,frame.basis)
	var tilt:=Basis(Vector3.UP,course)
	var next:=frame*offset
	var at:=body.global_transform
	at.origin=next+tilt*(at.origin-old_anchor)
	if absf(course)>.0000001:
		# Preserve any deliberate rig scale. Only yaw follows the car.
		at.basis=tilt*at.basis
		body.velocity=tilt*body.velocity
	if not at.is_finite():
		let_go()
		return
	if is_instance_valid(form):form.rail_carry(next-old_anchor,cut)
	if is_instance_valid(avatar):
		avatar.carry_footing(old_anchor,next,tilt,course,cut or on_chair or slide_reset)
	slide_reset=false
	if not body.global_transform.is_equal_approx(at) or body.global_position!=at.origin:
		body.global_transform=at
	if relative_exit.is_finite() and "_seat_return" in body:
		old_exit=frame*relative_exit
		body._seat_return=old_exit
	previous=feet()
	if cut:
		body.velocity=Vector3.ZERO
		body.reset_physics_interpolation()

static func heading(a:Basis,b:Basis)->float:
	var z0:=Vector3(a.z.x,0.,a.z.z)
	var z1:=Vector3(b.z.x,0.,b.z.z)
	if z0.length_squared()<.001 or z1.length_squared()<.001:return .0
	return z0.signed_angle_to(z1,Vector3.UP)

func let_go() -> void:
	if train>=0 and is_instance_valid(body):
		body.platform_floor_layers=old_floor
		if body.has_meta(&"rail_floor"):body.remove_meta(&"rail_floor")
	if is_instance_valid(form):form.rail_mount(null)
	form=null
	avatar=null
	slide_reset=false
	train=-1
	mount=null
	previous=Vector3.INF
	previous_seat=null
	on_chair=false
	old_anchor=Vector3.INF
	relative_exit=Vector3.INF
	old_exit=Vector3.INF

func place(where:Vector3,facing:=Vector3.ZERO) -> bool:
	if not where.is_finite() or not is_instance_valid(body):return false
	if current_seat():
		if body.has_method("force_stand_up"): body.force_stand_up()
		else:body.stand_up()
		if current_seat():return false
	let_go()
	if xr:
		if not camera.global_transform.is_finite():return false
		if body.has_method("teleport"):body.teleport(where+(body.global_position-feet()))
		else:body.global_position+=where-feet()
	else:
		if facing.length_squared()>.001:body.rotation.y=atan2(-facing.x,-facing.z)
		body.global_position=where
	body.velocity=Vector3.ZERO
	body.reset_physics_interpolation()
	return true
