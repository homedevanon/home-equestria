extends "res://world/vehicles/platform_rider.gd"
## The railway owns car selection, tickets and station placement. The
## common platform anchor carries the player, tracked origin and feet.
var train:int=-1


func hitch(vehicles:Array) -> void:
	var position:=feet()
	if not position.is_finite() or airborne(body):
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

func board(service:int,floor_node:Node3D,position:Vector3,seat:Node3D=null)->void:
	if service<0 or not capture(floor_node,position,seat):return
	train=service
	if not body.has_meta(&"rail_floor") or body.get_meta(&"rail_floor")!=floor_node:
		body.set_meta(&"rail_floor",floor_node)


func let_go()->void:
	if train>=0 and is_instance_valid(body) and owner_of(body)==self and body.has_meta(&"rail_floor"):
		body.remove_meta(&"rail_floor")
	super.let_go()
	train=-1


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
