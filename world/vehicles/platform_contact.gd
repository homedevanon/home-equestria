extends RefCounted
## Confirm that a broad-phase candidate belongs to this deck. A landing
## surface on another carrier inside the same bounds never grants a ride.
const RIDER:=preload("res://world/vehicles/platform_rider.gd")


static func belongs(root:Node3D,contact:Node)->bool:
	return is_instance_valid(contact) and not contact.is_queued_for_deletion() and (contact==root or root.is_ancestor_of(contact))


static func supported(root:Node3D,rider:Node3D,at:Vector3,gap:=.22,mask:=1,anchor:RIDER=null)->bool:
	if not is_instance_valid(root) or not root.is_inside_tree() or not at.is_finite() or not is_finite(gap) or gap<0.:return false
	if not is_instance_valid(rider) or not rider.is_inside_tree() or rider.is_queued_for_deletion() or RIDER.airborne(rider):return false
	if belongs(root,rider):return false
	var seat:Variant=rider.get("seat")
	if is_instance_valid(seat) and seat is Node3D:return belongs(root,seat)
	if rider is CharacterBody3D:
		var up:float=(rider as CharacterBody3D).velocity.y
		if not is_finite(up):return false
		var projected:=anchor.deck_point(anchor.mount,at) if anchor!=null and anchor.body==rider else at
		if projected!=at:at=projected
		elif up>.42 or up< -1.4:return false
		if rider.get("sleeping")==true or rider.get_meta("seated",false)==true:gap=maxf(gap,1.)
	elif rider is RigidBody3D:
		var item:=rider as RigidBody3D
		if not item.sleeping and item.linear_velocity.length_squared()>1.96:return false
	# Cloud decks grant support only to bodies that can physically touch them.
	if rider is CollisionObject3D:mask|=rider.collision_mask & (1<<18)
	var ray:=PhysicsRayQueryParameters3D.create(at+Vector3.UP*.12,at-Vector3.UP*gap,mask)
	if rider is CollisionObject3D:ray.exclude=[rider.get_rid()]
	var floor_hit:=root.get_world_3d().direct_space_state.intersect_ray(ray)
	return not floor_hit.is_empty() and floor_hit.normal.y>.45 and belongs(root,floor_hit.collider)


## The caller owns the physical item and confirms contact *before* moving
## the support. Reuse the local pose on a sleeping body, with no accumulated
## roundoff. Never parent a world prop under a moving carrier.
static func transfer_prop(item:RigidBody3D,previous:Transform3D,current:Transform3D,cache:Dictionary)->void:
	if not is_instance_valid(item) or not item.is_inside_tree() or previous==current:return
	if not RIDER.valid_pose(previous) or not RIDER.valid_pose(current):return
	var rid:=item.get_rid()
	var at:Transform3D=PhysicsServer3D.body_get_state(rid,PhysicsServer3D.BODY_STATE_TRANSFORM)
	if not RIDER.valid_pose(at):return
	var asleep:bool=PhysicsServer3D.body_get_state(rid,PhysicsServer3D.BODY_STATE_SLEEPING)
	var last:Dictionary=cache.get(rid,{})
	var local:Transform3D=last.local if asleep and last.get("world")==at and last.get("support")==previous else previous.affine_inverse()*at
	var next:=current*local
	if not next.is_finite():return
	PhysicsServer3D.body_set_state(rid,PhysicsServer3D.BODY_STATE_TRANSFORM,next)
	if asleep:
		PhysicsServer3D.body_set_state(rid,PhysicsServer3D.BODY_STATE_SLEEPING,true)
		cache[rid]={"world":next,"local":local,"support":current}
	else:cache.erase(rid)
